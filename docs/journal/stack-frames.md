# Stack frames instead of heap contexts

Goal (user request, 2026-12-31): activations live in frames on a stack, as in Cog's StackInterpreter
(Eliot Miranda, "Under Cover Contexts and the Big Frame-Up"), and a `Context` object exists only when
something needs one. Issue #675. Parent epic: interpreter #105. Benchmarks:
[benchmarks.md](benchmarks.md) (epic #654).

## Where the cost of a send is today (measured, 2026-12-31)

`bench/fib.st` (`18 benchFib`), interpreter alone (`--st-jit 0 --st-opt 0`), `--profile-callgrind`,
own VM instructions per call of each runtime function (12 485 activations):

| function | own instructions | per call |
|---|---:|---:|
| `activate!` | 2 956 505 | 237 |
| `do-return!` | 1 966 827 | 157 |
| `send!` | 1 504 543 | 96 |
| `op-h-send` | 690 150 | 50 |
| `op-h-return-top` | 278 202 | 23 |

So about 560 VM instructions per send and return, the figure of the benchmark epic. Line by line
(`activate!`, per activation): saving `pc`/`sp` 22, the method JIT counter 16, sizes 25, **taking a
context from the free list, writing its header and filling it with nil 51**, the six fixed fields 55,
the argument copy 6, the interpreter registers 13, the method cache (`ip-code`, `ip-lits`, JIT and
stepping checks) 33. `do-return!`: **the recycling test (escaped, nursery, size, stepping) and the
push on the free list 61**, reloading the sender (pc, sp, code, literals, JIT checks) and pushing the
result 81.

What matters for the design: **contexts are already recycled LIFO** (`ctx-free`, epic #105). A
context that does not escape never costs an allocation nor a collection; the free list is already a
stack allocator. A frame removes only what is specific to heap objects: the free-list pop and push,
the recycling test, and (with a layout change) the argument copy. The rest of the 560 instructions is
the bookkeeping that any activation record needs in this VM (fixed fields, tagged `pc`/`sp`, JIT
counter, method cache), and the runtime's own interpretation cost (each `Lisp at:` is a load of a
global, each field access an address computation).

Expected gain before measuring: about 70 to 100 instructions per send (12 to 18 %), more on call-heavy
code without blocks, less (or a loss) where frames keep being turned into contexts.

## Design

**Frame layout.** A frame is a record with *exactly the layout of a `Context` object*: three header
words (`cls-context`, identity word, `meta = size << 8`), then `sender pc sp method receiver outer`,
the temporaries and the operand stack. Everything that addresses a context by `ip-ctx + 8 * (k + 3)`
(the inline bytecodes of `run-fast!`, the primitives' `arg!`/`push!`, the translated methods of the
method JIT, `st-backtrace`, the profiler) works on a frame unchanged. Hence no change of the
`Context` layout and no image contract bump at this stage. Cog's layout (arguments left in the
caller's stack below the frame pointer, no copy) would save the argument copy too, but every one of
those readers would change; it is a later step if the measurements ask for it.

**Stack region.** One region of runtime memory (`fr-base`, `fr-end`, 1 MB, `xmalloc`, allocated when
frames are first enabled), outside the object heap. Frames are allocated by bumping: the next frame
starts at the end of `ip-ctx` when `ip-ctx` is a frame, at `fr-base` otherwise. **The live frames are
exactly the records from `fr-base` to the end of `ip-ctx`**, each one's sender being the record just
below it, or a heap context for the lowest one. The first prototype recomputed the top from `ip-ctx`'s
header at each activation; the measured one keeps it in the cell at `fr-end` (set by `activate!`,
`do-return!` and `fr-flush!`), which saved 40 instructions per activation. A return to a heap
context, a non-local return to a heap home, an unwinding, a process switch: all leave `ip-ctx` on a
heap context, and the region is free again by definition.

**The invariant: no heap object points to a frame.** Frames point to heap objects (they are roots);
the reverse never holds. Whatever would store a frame address somewhere else first *flushes* the
frames (`fr-flush!`): every live frame, bottom up, is copied into a new heap context (`oop-alloc`,
which never collects and remembers an old object), the senders are linked, `ip-ctx` and the
`st-roots` entries that designated a frame are moved to the copies, and `gc-moves` is bumped (the
copies are "moved" contexts, like after a collection). A flushed frame keeps the address of its copy
in its second header word (`fr-fwd`), for the callers that held a frame address. This is Cog's
"divorce" applied to the whole stack at once; there is no married context (a context whose fields
live in a frame), which keeps every reader of `Context` fields as it is.

What flushes (the escape points):
- `PUSH_BLOCK` (`ctx-escape!`: the closure's outer context), `thisContext` and every
  `ctx-escape-chain!` caller (non-local return through an unwind frame, `cannotReturn:`, the
  deoptimization trap of a dead version);
- the creation of a heap context whose sender would be a frame (`new-context`: interrupts, stepping
  trampolines, `activate-from-array!`, `proxy-activate!`, `stjit-activate!`, and `activate!` itself
  when the callee does not get a frame);
- a process switch (`sched-switch!`, `sched-reset-main!`: the `Process` keeps its context);
- a nested run (`run-outer-push!`: `st-send`, `st-run-method`; the inner run would reuse the region);
- the method JIT: translated code never runs on a frame (`op-h-jit` flushes; `activate!` gives a frame
  only to a method without a translation), because it keeps the context in a register across calls;
- the debugger: `step-stop!` remembers a context by identity; no frame while stepping;
- a full region (1 MB): flush, then start again at `fr-base`.

**Collector.** The live frames are roots (`fr-map-roots!`, called by `roots-map!` instead of mapping
`ip-ctx`): every field but a sender frame, and the class word (the compaction moves `Context`). They
are scanned whole, as contexts are. This covers the minor collection (`mn-fwd`), the marking
(`gc-mark-val`, at the start and again at the remark, so a store into a frame during the marking
needs no barrier), the compaction (`cg-new`), and `rt-root`. Frames are never in the remembered set
(`ctx-cache!` and `do-return!` skip `rs-add!` for them) and never on the free list.

**Images, child VMs, snapshots.** Nothing to do at this stage: the heap never points to a frame, so a
heap image, a world clone or a snapshot holds only heap contexts; `ip-ctx` is a transient root of the
image. The saving process is suspended or flushed like any process switch.

**Deoptimization, optimizer, debugger, exceptions.** They all reach contexts through `thisContext`,
a `Process` or a primitive given a context, so they only ever see heap contexts. An exception
signal walks `thisContext sender`: flushed at `thisContext`.

## Steps

0. This design, the issue under #105.
1. Prototype behind a switch (`fr-enable!`, off by default; `Lisp call: 'fr-enable!' with: 1`):
   frames for the activations of `activate!` (methods and blocks, not translated, not stepping), the
   flush points above, the roots. Measure VM instructions per send/return and AWFY. **Stop here if
   the gain is not there.**
2. If it pays: tests under the switch on (runtime tests, VM programs, JIT oracle, contexts,
   processes, exceptions, debugger, deoptimization, optimizer, GC variants, images), then on by
   default.
3. Fewer flushes: frames for translated methods (the method JIT reloads its context register after a
   flush, `gc-moves` already tells it), heap contexts married to frames for blocks (Cog's married
   contexts) instead of flushing the whole stack at `PUSH_BLOCK`.
4. Cog's layout (arguments in the caller's frame, untagged `pc`/`sp`), with the image contract bump.
5. Remove the free list of contexts if nothing uses it any more.

## Risks

- A runtime function that keeps a frame address in a local across a call that flushes (the method
  JIT, `op-h-step`, `op-h-return-home` keep `ip-ctx` in locals). Mitigation: the flush points are few,
  `gc-moves` is bumped, `fr-fwd` answers the copy.
- A store with the write barrier into a frame (`oop-at-put!` on `ip-ctx`): the barrier would mark a
  card outside the heap. `perform:` (primitives 27-29) did that; it now uses `ctx-at-put!` on a frame.
- Flushing often (block-heavy code) costs an allocation and a copy per frame, more than the free list.
- Nested runs and process switches flush the whole stack; deep recursions pay at each switch.

## Step 0 and step 1 (#675): measured, stopped

Step 0 is this design. Step 1, the prototype, was built as designed (frames for the activations of
`activate!`, every flush point above, the frames as roots, `perform:` writing a frame without the
barrier) behind `fr-enable!`, off by default. It runs the AWFY ports and the `bench/` programs with the
same results. **The gain is not there, so the work stops at step 1** (the stop condition of the
issue); the prototype is not merged. It is kept on the branch `stack-frames-prototype` (commit
f30aa63c, on 61a87d3c), with its boot objects and two `bench/compare.py` configurations (`st-interp-frames`,
`st-jit-frames`, which load `bench/awfy/frames-on.st`).

**Per send and return** (`bench/fib.st`, interpreter alone, `--profile-callgrind`, own VM
instructions per call):

| | `activate!` | `do-return!` | sum |
|---|---:|---:|---:|
| master (61a87d3c) | 235 | 158 | 393 |
| prototype, frames off | 255 | 168 | 423 |
| prototype, frames on | 252 | 126 | 378 |

Frames on save 15 instructions per send and return against master, about 3 % of the 560 a send costs;
the expected 70 to 100 did not come. With frames off, the tests the prototype adds to the hot path
(`fr-on`, `fr?` on `ip-ctx`, on the context taken, on the returning context, on the sender) cost 30.

**`bench/` programs** (VM instructions per unit, `--st-jit 0 --st-opt 0 --profile-evals`):

| bench | master | frames off | frames on | on vs master |
|---|---:|---:|---:|---:|
| fib | 2058 | 2116 | 2013 | -2.2 % |
| accessors | 2100 | 2129 | 2083 | -0.8 % |
| blocks | 2397 | 2455 | 2364 | -1.4 % |
| collection | 3532 | 3542 | 3482 | -1.4 % |

**AWFY** (`bench/compare.py -i st-interp,st-interp-frames -n 3`, both on the prototype binary, so
`st-interp` is "frames off"; millions of VM instructions per run): bounce 22.91 to 22.14 (-3.4 %),
list 38.40 to 39.63 (+3.2 %), permute 45.47 to 44.36 (-2.4 %), queens 26.64 to 25.91 (-2.7 %), sieve
16.29 (same), storage 31.05 to 30.08 (-3.1 %), towers 69.80 to 73.98 (+6.0 %), mandelbrot 545.70
(same). Against master, subtract about 3 % from the frames-off column: frames on are between -6 % and
+3 %. List and towers lose: their blocks flush the whole stack at each `PUSH_BLOCK`, an allocation and
a copy per live frame. Wall times on the loaded machine were too noisy to say more (spread up to 59 %).

**Why so little.** The free list of contexts (`ctx-free`, #105) is already a LIFO stack allocator: a
context that does not escape never costs an allocation or a collection. A frame replaces only the
free-list pop and push and the recycling test (about 50 instructions), and its own bump allocation,
top cell and `fr?` tests cost most of that back (the frame allocation line costs 64 instructions,
the free-list one 51). What remains of a send, the six fixed fields, tagged `pc`/`sp`, the JIT
counter, the method cache and the sender reload (81 in `do-return!`), is the same with or without
frames, because the frame has the `Context` layout. Cog's gain comes from its layout (arguments left
in the caller's frame, untagged `pc`/`sp`, no `outer` or `method` word to fill for a method) and from
running in the machine stack; here, step 4 (Cog's layout, contract bump, changing every reader of
`ip-ctx + 8 * k`: `run-fast!` bytecodes, primitives, the method JIT, the backtrace, the profiler) would
be needed for that, and it is an epic of its own, not a step.

**What would pay better for the interpreter's sends** (from the same line counts): the fixed-field
stores and the sender reload are what is left. Writing `pc`/`sp`/`method` only when the frame is
looked at (lazy, as Cog does), and caching `ip-code`/`ip-lits` per method, attack them without frames.

Also learned: each runtime module is compiled against the running runtime, so the prototype needed
three regenerations (new globals alone; the new functions with their callers in the same module; the
callers in other modules). The rule is now in AGENTS.md.

## Follow-up: cheaper activation and return without frames (#678)

The two leads above, measured one change at a time on `bench/fib.st` (interpreter alone,
`--st-jit 0 --st-opt 0 --profile-evals --profile-callgrind`), as VM instructions per activation (12 485)
of `activate!` + `do-return!` + `send!` + `op-h-send` + `op-h-return-top` together:

| step | per send and return | change |
|---|---:|---:|
| master (9da2df42) | 592.4 | |
| 1. lazy pc/sp of the new context, JIT state read again only off the countdown, header kept, `do-return!` reordered, one `fetch16` for a send | 528.4 | -10.8 % |
| 2. free list ending with 1, `activate!` inlined in `send!`, `op-h-return-top` reads its value in place | 514.0 | -13.2 % |
| 3. closure 0 for a method, `ip-sp` written once per activation | 510.0 | -13.9 % |
| 4. `SysCompiler`: no zeroing of an inlined temporary assigned before any use | 502.0 | -15.3 % |

What each change is:

- **Lazy pc/sp (lead 1, as far as it goes here).** `activate!` no longer writes the pc and sp of the
  context it creates (16 instructions): while a context is the active one, `ip-pc` and `ip-sp` are its
  pc and sp, and `ctx-save!` writes them into it when it is left or seen. It was already written at
  every send, process switch, interrupt and nested run; it is now also written where the active context
  escapes without a send: `thisContext` (`op-h-push-context`), the first block of a context
  (`op-h-push-block`, while the context is not escaped yet), the primitive `objectContext` (125) and a
  debugger stop (`step-stop!`). So a context seen from Smalltalk always holds a pc and sp of its method,
  as before (they were already stale while it ran). The collector does not care: contexts are scanned
  whole, and the fields hold a SmallInteger or nil. What Cog also saves, the caller's pc and sp at a
  send (`ctx-save!`, 22 instructions), cannot go without a place to keep the return point; frames
  (above) did not pay either.
- **JIT state.** After a countdown (`mJit` odd and above 3) the state stays a counter, so the second
  read of `mJit` and its two tests are only done on the other path; on return the two tests (`< -1`
  translated, `= -1` dead version) became one `< 0` and a helper (`jit-state-enter!`).
- **Header of a recycled context.** `do-return!` recycles only a context whose meta is exactly
  `size << 8` (no escaped, frozen, marked, forwarded or watched bit), so the context taken from the free
  list keeps a right header and `activate!` no longer writes it (7).
- **Free list.** It ends with 1 (SmallInteger 0, a valid sender for anything that walks a dead
  context) instead of nil in the context and 0 in the head: the two conversions go (about 11 per send
  and return).
- **`do-return!`.** A nil sender is tested once, first; the result is stored in the sender with `sp`
  kept in a local.
- **Sends.** `op-h-send`, `op-h-super-send`, `op-h-send-special` and `op-h-send-arith` read their two
  operand bytes with one `fetch16` (9 instructions each); `send!` tests a missing (0) and a forwarded
  (-1) method with one comparison.
- **Inlining.** The body of `activate!` is an `<inline>` function used by `activate!` and by `send!`
  (a method activation from a send no longer pays a call); a method passes closure 0, a block its
  closure. `send!` now reads `inv-no-stepping` (declared in `SysRuntime invariantDependents`).
- **Compiler.** `SysCompiler>>assignsFirst:in:` skipped the zeroing of an inlined temporary only when
  the first statement assigned it; any top-level statement that assigns it, with no earlier statement
  naming it, now does (top-level statements run once, in order). Every inlined function gains from it.

**Lead 2, a per-method cache of `ip-code`/`ip-lits`: not done.** Setting them costs 14 instructions at
an activation and 14 at a return: two loads from the method and an add. A cache would still need two
loads (from a new place in the method, a layout and contract change), so it could save 2 to 4
instructions; not worth it.

**Benches** (`bench/run.sh`, VM instructions per unit, master then this change): fib 2058 → 1880
(-8.6 %), blocks 2322 → 2200 (-5.3 %), accessors 2100 → 2005 (-4.5 %), collection 2495 → 2423 (-2.9 %),
ocollection 1430 → 1396 (-2.4 %), dictionary 11711 → 11363 (-3.0 %), strings 5228 → 5053 (-3.3 %),
numbers 41987 → 40037 (-4.6 %), identity 10470 → 10112 (-3.4 %), loop 330 (same).

**AWFY** (`bench/compare.py -b awfy -i st-interp,st-jit1 -n 3`, millions of VM instructions per
iteration, master then this change):

| benchmark | st-interp | | | st-jit1 | | |
|---|---:|---:|---:|---:|---:|---:|
| bounce | 22.67 | 21.58 | -4.8 % | 12.59 | 12.26 | -2.6 % |
| list | 37.95 | 36.53 | -3.7 % | 22.18 | 22.11 | -0.3 % |
| permute | 45.26 | 43.66 | -3.5 % | 21.29 | 20.85 | -2.0 % |
| queens | 26.47 | 25.39 | -4.1 % | 12.87 | 12.58 | -2.2 % |
| sieve | 16.69 | 16.69 | 0.0 % | 3.84 | 3.84 | 0.0 % |
| storage | 31.14 | 29.58 | -5.0 % | 18.56 | 18.20 | -1.9 % |
| towers | 68.72 | 65.66 | -4.5 % | 46.80 | 46.22 | -1.2 % |
| mandelbrot | 545.70 | 537.55 | -1.5 % | 386.47 | 386.47 | 0.0 % |
| nbody | 328.84 | 320.09 | -2.7 % | 210.47 | 210.05 | -0.2 % |
| richards | 864.17 | 825.84 | -4.4 % | 643.98 | 632.16 | -1.8 % |
| deltablue | 51.95 | 48.71 | -6.2 % | 35.80 | 34.98 | -2.3 % |
| json | 289.13 | 271.64 | -6.0 % | 206.80 | 203.59 | -1.6 % |
| cd | 205.61 | 195.13 | -5.1 % | 174.78 | 171.03 | -2.1 % |

After the rebase on the AWFY ratchet (#671), `bench/compare.py --ratchet` shows every key at or below
its reference (richards st-interp -8.9 %, towers -7.9 %); `bench/awfy-baseline.txt` is rewritten with
`--update`. `bench/baseline.txt` is left as is: its local counts differ from the CI ones, and lower
counts pass.

The method JIT gains less: translated code activates through `stjit-activate!` and returns through
`do-return!`, so only the return side and the shared pieces apply. Wall times were not compared (loaded
machine).

What is left of a send and return (502): `ctx-save!` of the caller 22, the method cache probe about 32,
the receiver class 19, the JIT countdown 21, sizes 25, the free-list pop about 35, the four fixed fields
about 40, the recycling test about 52, reloading the sender about 60. Most of it is the runtime's own
cost per field (a global load, an address computation); fewer VM instructions per runtime operation
(the compiler, or fused instructions) would now pay more than another change of the protocol.
