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
