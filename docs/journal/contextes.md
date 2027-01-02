# Cheaper sends: frames on stack pages and contexts created on demand (epic #702)

Epic #702, steps #693 to #701. Earlier work on the same question:
[stack-frames.md](stack-frames.md) (the frame prototype of #675/#677, about 3 %, and #678/#684, cheaper
activation and return without frames, -15 %). Benchmarks: [benchmarks.md](benchmarks.md).

## Step 0 (#693): design

### Baseline, measured again on master a0aa5c15 (after #684)

Micro benchmarks (100 000 iterations of `1 to: n do: [:i | o me]`, `me [ self ]` for a full activation,
`q [ ^self ]` for a quick method, minus the same loop around `o` alone), `st --profile-evals`, VM
instructions per send and return; wall time per send from 3 000 000 iterations (`Delay clock`,
loaded machine, three runs):

| | interpreter (`--st-jit 0 --st-opt 0`) | default (method JIT and optimizer) |
|---|---:|---:|
| full send and return | 632 instr, 260-320 ns | 725 instr, 270-390 ns |
| quick send (`^self`) | 232 instr, 70-150 ns | 238 instr, 32-58 ns |
| empty loop iteration | 446 instr | 88 instr |
| `bench/fib.st` per call | 1880 instr | |

The method JIT does not make a send cheaper: translated code sends through the same runtime functions
(`stjit-send!`, the same context machinery, then a re-check of the interpreter state).

Where the 632 instructions of an interpreted full send and return go (`--profile-callgrind`, per send):

| part | instr | what |
|---|---:|---|
| `run-fast!` around the two slow handlers | ≈ 172 | the `SEND` and `RETURN_SELF` bytecodes are not inline: each writes `ip-pc`/`ip-sp`, loads the handler from `op-table`, calls it, tests `run-break`, opens `Sti; Cli`, and reloads `ctx`, `code`, `p`, `s` from the globals; plus the callee's inline `PUSH_SELF`, `POP` |
| `op-h-send` | 39 | `gc-check!`, `fetch16!` through the globals, selector literal |
| `send!` without the activation | 70 | receiver and class through `ip-ctx`/`ip-sp`, method cache probe, primitive test |
| activation (inlined in `send!`) | ≈ 200 | JIT countdown, sizes, free-list pop and nil fill, caller pc/sp, four fixed fields, globals `ip-ctx`, `ip-pc`, `ip-sp`, `ip-code`, `ip-lits` |
| `do-return!` | 139 | recycling test 54, reloading the sender (pc, sp, code, literals, JIT state) 35, the rest |
| `op-h-return-self` | 12 | |

So about 40 % is the interpreter's own traffic through memory globals between the dispatch loop and
its handlers, about 45 % is the context protocol (fields, free list, recycling, sender reload), and
the rest is services (`gc-check!`, `Sti`/`Cli`, JIT counters).

### The plan, and why in this order

The frame prototype of #675 kept the `Context` layout and replaced only the allocation: the free list
is already a LIFO stack allocator, so it saved 15 instructions. Frames only pay if they remove
initialisation, copies and state round trips. Two of those three do not need frames at all:

1. **Step 1 (#694): state out of memory globals.** The common `SEND` (method cache hit, method without
   primitive, context on the free list, JIT counting down; or a quick `^self` or getter) and the
   common returns (`RETURN_TOP`, `RETURN_SELF`, `BLOCK_RETURN` to a young sender that is neither
   translated nor stepped) run inside `run-fast!`, on its registers `p`, `s`, `ctx`, `code`: no
   `op-table` call, no `fetch16!`, no `ip-pc`/`ip-sp` write or reload, one `gc-check!` test. Anything
   else falls back, before changing anything, to the handler exactly as before. The interrupt window
   after a send or return becomes `Sys interruptWanted` (the `IrqWanted` instruction, deterministic, two
   VM instructions) and only when it answers true are the registers written back for `Sti; Cli`.
   Target: at least 20 % of a send and return. Go/no-go: less than 10 % on the micro benchmark and
   fib, stop.
2. **Step 2 (#695): services off the send path.** `Sti`/`Cli` and `IrqWanted` under the Cranelift VM
   JIT (Rust calls), `stjit-loop!` at every back jump (29 instructions even with `--st-jit 0`), the JIT
   countdown. Measured per item; each one stays only if it pays.
3. **Steps 3 to 7: frames.** Only if what is left after steps 1 and 2 is mostly the context protocol,
   and the measured ceiling (below) is worth the size of the change. The decision goes back to the user
   with the numbers of steps 1 and 2.

### Frame design (steps 3 to 7)

**Layout.** Cog's StackInterpreter, adapted to a VM whose runtime addresses an activation by one
register:

- Stack pages live outside the heap, in runtime `xmalloc` memory: a pool of `N` pages (say 16 pages of
  64 KB), not one per process. A process owns a page while it runs; a page is taken from the least
  recently used process by spilling that process's frames to Contexts (Cog's page stealing). Thousands
  of processes and vats cost nothing until they run.
- A frame is `[receiver][arg 1..n][temp 1..m][saved caller frame][saved caller pc][method][flags][context or 0][stack...]`:
  the receiver and the arguments are those the caller pushed, left in place (no copy); the temps
  follow them (so temp `i` is at `fp + 8 (1 + i)` for arguments and temps alike, one addressing mode);
  the four header words follow the temps (their offset is `nargs + ntemps`, a constant of the method);
  the operand stack follows. No object header, no nil fill of the stack area, no `outer` word for a
  method (`flags` says whether a closure is in the receiver slot's shadow).
- pc and sp are untagged in frames; the saved pc is a byte index into the method's bytecodes.

**Married and widowed contexts.** A `Context` is created only when something needs an object:
`thisContext` (`PUSH_CONTEXT`), a block that captures its outer context (`PUSH_BLOCK`), the
debugger, exceptions (they start from `thisContext`), `Process>>ctx` read from Smalltalk, a process
switch when its page is stolen, image save and snapshots, world cloning. The Context created for a
live frame is *married*: its `sender`, `pc`, `sp`, temps and stack are read from the frame by the
primitives that read a Context (`Context>>at:`, `tempAt:`, `pc`, `sender`, `stackp`, and the runtime's
`oopAt:` on a context goes through `ctx-field`); a write from Smalltalk (the debugger changing a temp or
pc) goes to the frame. When the frame returns, the Context is *widowed*: its fields are written from
the frame once and it becomes a plain heap Context (Cog's "divorce"). When a page must be freed, all
its frames are divorced into Contexts, bottom up. The interpreter only ever runs frames: returning into
a Context (a widowed one, a Context from an image, one made by the debugger) first copies it into a new
frame on the current page (Cog's "return to a context").

**What Smalltalk code observes does not change:** the `Context` layout
`[sender][pc][sp][method][receiver][outer][temps][stack]`, `sender` chains, `thisContext` identity
(one Context per frame, kept in the frame's `context` word), the debugger, non-local return
(`RETURN_HOME` walks frames, then Contexts) and `ensure:`/`ifCurtailed:` unwinding (they find the
unwind marks through `thisContext sender`, which materializes).

**Impact list** (why this is a large change):

- every reader of `ip-ctx + 8 (k + 3)`: the inline bytecodes of `run-fast!`, every `op-h-*` handler,
  the primitives' `arg:i:`/`primReturn:v:`/`push:` (they address the active context's stack), the
  method JIT's translated code (`SysRtJit` keeps the context in a register and reads its fields), the
  optimizer's lowered versions and `DeoptMap`/`Context>>deoptimizeUncommon`, `st-backtrace`, the
  profiler's sampling, `step-prim!`;
- GC roots: stack pages are roots, scanned precisely up to each frame's stack top; young objects in
  frames are updated by the minor collection; frames need no write barrier, married Contexts still do;
  `become:`/`fwd-live` cover frames; `heap-verify` and `ST_GC_VERIFY=1` check them;
- processes: `Process>>ctx` is a field read at a fixed place by the runtime and by Smalltalk, so a
  suspended process keeps a married Context there (created at the switch only if its page is stolen);
- images, snapshots, world cloning and child VMs: everything is divorced first, so saved images keep
  plain Contexts and the contract does not change unless roots change;
- live runtime updates (`RuntimeUpdate`): the state transfer must handle frames of old code;
- wasm32 (no threads, `memory.grow`): pages come from `xmalloc` like the rest;
- a vat or child VM running out of pages spills to Contexts (it never fails), and a deep recursion is
  bounded by the heap as now (heap full trap, never a crash).

**Ceiling for frames,** to be measured again after steps 1 and 2: what a frame removes from today's
send and return is the free-list pop and nil fill (about 35), the recycling test (54), the argument
copy (6 to 10), and the `sender`/`outer` stores (about 10); what it adds is the frame header (four
stores, four loads at return), page-limit checks, and a `context` test wherever a frame may be married.
So about 100 of the 632 instructions, 15 % before step 1; after step 1 the same 100 instructions
would be a larger share. Against that, the change touches every reader above, the method JIT, the
optimizer and deoptimization, the GC and images.

### Go / no-go per step

| step | condition to go on |
|---|---|
| 1 | at least 10 % fewer VM instructions per send and return, fib and AWFY interpreter not worse |
| 2 | each item kept only if it removes its measured cost (wall time for the Rust-side items) |
| 3 to 7 | decided by the user with the numbers of steps 1 and 2 and the ceiling above |
| 8 | always: measurements, docs, follow-ups |

## Step 1 (#694): interpreter state out of memory globals on the send path

**What.** `run-fast!` runs the common sends and returns itself, on its registers `p`, `s`, `ctx`,
`code`, instead of writing `ip-pc`/`ip-sp`, calling the `op-table` handler (`op-h-send`, `fetch16!`,
`send!`, `do-return!`) and reloading everything:

- `SysRtInterp>>sendFast:s:ctx:code:` (inlined in the `SEND` arm and in the `SEND_SPECIAL` arm when
  its sealed fast path misses): a hit in the global method cache with no collection due, no profiler
  or stepping; a method without primitive whose JIT state counts down and whose context size has one on
  the free list is activated exactly as `activateInline:argc:closure:` does (caller pc/sp saved, free
  list pop and nil fill, fixed fields, arguments copied); a quick `^self` or getter is answered in
  place. Anything else answers minus the method, and `send-method!` (new, the end of `send!` once the
  method is known) finishes the send without a second cache probe; a miss falls back to the handler as
  before. Nothing is changed before the fallback.
- `SysRtInterp>>returnFast:ctx:` (the `RETURN_TOP`, `RETURN_SELF` and `BLOCK_RETURN` arm): `do-return!`
  for a young sender that is neither the bottom of a run nor translated or a dead optimized version, and
  no stepping; the same recycling test and `probe-context-refused!`.
- `ip-ctx`, `ip-code` and `ip-lits` stay current (traps, backtraces and the inline bytecodes read
  them); `ip-pc` and `ip-sp` are written only before a call, as the inline bytecodes already did.
- The interrupt window after a send or a return is `Sys interruptWanted` (new in the dialect: the
  `IrqWanted` instruction, deterministic, one instruction): only when it answers true are the registers
  written back, `Sti; Cli` opened, the registers read again and `run-break` tested. A recursion made
  of sends and returns only stays preemptible (`tests/stl/70-fast-sends.st`).
- `run-fast!`, `send-method!` and the two inline functions are declared in
  `SysRuntime invariantDependents` (`inv-no-profiler`, `inv-no-stepping`).

**Measurements** (same binary for before and after, VM instructions, `st --profile-evals`):

| | before | after | change |
|---|---:|---:|---:|
| full send and return, interpreter | 632 | 511 | -19.1 % |
| quick send, interpreter | 232 | 164 | -29.3 % |
| full send and return, default (method JIT) | 725 | 714 | -1.5 % |
| `bench/fib.st` interpreter, per call | 1880 | 1622 | -13.7 % |

`bench/run.sh` (default configuration, per unit): fib 1880 → 1622 (-13.7 %), accessors 2005 → 1850
(-7.7 %), blocks 2197 → 2121 (-3.5 %), collection 2421 → 2410 (-0.5 %), dictionary 11369 → 11215
(-1.4 %), numbers 38694 → 36823 (-4.8 %), strings 5053 → 4829 (-4.4 %). A first version that fell back
to the handler for every primitive found in the cache made blocks and collection 3 to 4 % worse (the
cache was probed twice): hence `send-method!`.

AWFY (`bench/compare.py --ratchet`, VM instructions per iteration, against `bench/awfy-baseline.txt`):
st-interp bounce -5.5 %, list -9.2 %, permute -5.3 %, queens -6.3 %, sieve 0.0 %, storage -4.6 %, towers
-5.8 %, mandelbrot 0.0 %, nbody -6.4 %, richards -7.8 %, deltablue -6.7 %, json -5.0 %, cd -9.1 %;
st-jit1 unchanged (translated code sends through `stjit-send!`) but cd -2.2 %.

Go/no-go: passed (more than 10 % per send and return, nothing worse).

Tests: `tests/stl/70-fast-sends.st` (quick methods, getters, arguments, primitives found in the cache,
`thisContext` and `sender`, non-local return, `ensure:`, a send-only recursion preempted by the timer),
the `sysruntime`, `runtimeinvariants`, `deoptimization`, `sendprofile`, `lispprobes`, `mustbeboolean`
and `sealedmethods` suites, the programs on contexts, exceptions, stepping, interrupts, the debugger,
the profiler, processes, non-local return, unwinding and blocks, one sixth of all programs, the fixed
points, and the GC and JIT variants (`ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_GC_STEP=200
ST_GC_YOUNG=65536`, `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`) on the context, exception, process,
interrupt, debugger and GC programs and the deoptimization suite.

## Step 1b (#704): dispatch function generated from marked handlers — measured, not done

The idea: handlers marked by a pragma, `SysCompiler` generating the dispatch function (one
`caseOf:` of the inlined handler bodies), so that an `op-table` dispatch becomes an indirect jump
instead of a call. Measured after step 1, before building it: what it would remove is the overhead of
an `op-table` dispatch (writing `ip-pc`/`ip-sp`, the call, `run-break`, `Sti; Cli`, the reload, about 25
to 30 VM instructions) for the handlers still behind the table. Step 1 already inlined the handlers
that carry the traffic, so what is left is small (interpreter, `--profile-evals`): AWFY json
`op-h-send-arith` on non-integers, about 137 000 dispatches, about 1.5 %; towers `op-h-push-block`,
about 0.8 %; richards `op-h-send` misses, under 0.1 %; `bench/blocks.st` `op-h-push-block` and
`op-h-store-outer`, about 2 %; collection, dictionary, strings under 1 %. Against that: a compiler
feature, per-arm debug ranges, `RuntimeUpdate` recompiling the generated function, and a `run-fast!`
already about 13 000 VM instructions long (Cranelift compile time, register pressure). Not worth it;
the decision went back to the user. The same profiles point at a better target: block activation
through the value primitive (`send-method!` → `do-prim!` → `activate!`, about 212 instructions per
block activation; richards makes 754 000 `send-method!` calls and 66 000 `activate!`).

## Step 2 (#695): services off the send path

Measured per item, kept only what paid:

- **`stjit-loop!` at every back jump: done.** The `JUMP` arm of `run-fast!` counts the JIT state of the
  method down itself (one load of the method, one of its `mJit`, a test, a store) and opens the
  interrupt window only when `Sys interruptWanted` says so; the call to `stjit-loop!`, the write-back
  and reload of the registers and `Sti; Cli` happen only when the count reaches its end (translation or
  optimizer sampling). An empty interpreted loop iteration: 446 → 404 VM instructions (-9.4 %); with the
  method JIT 88 → 84.
- **JIT counters in the activation:** already one load, one test and one store in `sendFast` (step 1);
  nothing left to take.
- **`IrqWanted` inlined in the Cranelift VM JIT: measured, dropped.** Native code reading
  `irq_key`, `pending` and `handled` from the VM instead of calling `jit_irq_wanted`: on 5 000 000 full
  sends (`perf stat`, user instructions, pinned to one core, two runs each) 27.4 G → 27.6-27.9 G native
  instructions and no fewer cycles or branch misses: the call was cheap, and the extra blocks in the
  region cost more. `Sti`/`Cli` pairs are already gone from sends and returns (step 1) and from counting
  back jumps (above), which is what mattered there.
- **`gc-check!`** keeps its semantics: `sendFast` tests `om-free <= om-mark` and falls back to the
  handler, which collects, when it fails.

`bench/run.sh` after step 2 (default configuration, per unit; step 1 in parentheses): fib 1622 (1622),
accessors 1808 (1850), blocks 2079 (2121), collection 2361 (2410), loop 310 (331), dictionary 11133
(11215), identity 9876 (9887), numbers 36415 (36823), strings 4787 (4829), ocollection 1391 (1396).

AWFY st-interp against `bench/awfy-baseline.txt` (master before the epic): bounce -6.5 %, list -11.3 %,
permute -5.8 %, queens -7.7 %, sieve -4.0 %, storage -5.5 %, towers -5.8 %, mandelbrot -1.4 %, nbody
-6.9 %, richards -9.0 %, deltablue -7.7 %, json -5.3 %, cd -9.0 %.

Tests: the step 1 suites and programs again, plus `73-delay`, `74-terminate` and the loop programs.

## Step 1b (#704), done at the user's request: generated dispatch

The user kept the mechanism despite the small measured gain (section above). What was built:

- **Pragmas.** `<op: k>` (one or more) marks a handler of bytecode `k`; `<opDispatch>` marks a
  dispatch function. In the `caseOf:otherwise:` of such a function, `SysCompiler` gives each bytecode
  that has a handler and no written case a case of its own (`opHandlersFor:keyed:`, sorted by
  bytecode). That case is the `otherwise` block, with its table dispatch
  (`fn := Memory at: table + (index * 8). fn value`) replaced by the index expression, run for its
  effect, and a direct `Call` of the handler. So the dispatch is a jump of the `JumpTable` and a `Call`
  instead of a `CallIndirect` through `op-table`.
- **Calls, not inlined bodies.** The handler is called, never inlined. Profiles and backtraces name it
  by itself, without per-arm debug ranges. A live update of it (its entry becomes a jump) is followed
  without recompiling `run-fast!`. Inlining the eleven bodies would have saved two VM instructions
  per dispatch (call and return) and made `run-fast!` much larger.
- **In `run-fast!`.** The eleven bytecodes that had no inline arm get a generated case: 11, 12, 16, 23,
  24, 25, 27, 29, 30, 31 and 32. The compiler's fingerprint of a dispatch function includes its
  module's handlers, and the callees of a dispatch function include them (tools, runtime updates).
- **`op-table` stays.** It is the table of the hooked mode (`run-hooked!`, profiler, stepping), which
  `run!` chooses whenever `op-hooked` or `prof-on` is set. The slow fallbacks inside the written arms
  (`SLOW`) still go through it.
- **The hand-written SEND and return arms stay.** They run on the registers of `run-fast!` without
  writing `ip-pc`/`ip-sp`, and that is where step 1's gain comes from. A handler is a function that
  reads and writes the globals, so turning those arms into marked handlers would give that gain back.

Measured (interpreter, VM instructions): send, return and loop unchanged, because none of those
bytecodes goes through the table any more. `bench/run.sh`, step 2 → 1b: blocks 2079 → 2072 (-0.3 %,
`PUSH_BLOCK`, `STORE_OUTER`), collection 2361 → 2359, others within ±0.1 %. Each generated dispatch
saves about 5 VM instructions (the `op-table` load and `CallIndirect` become a `Call`); the native gain
is of the same order. The AWFY st-interp ratchet (each build run against its own boot objects):
step 2 → 1b within ±0.3 % per benchmark, in both directions. For example, bounce goes from -6.5 % to
-6.3 % against master, list from -11.3 % to -11.7 %, json from -5.3 % to -5.0 % and cd from -9.0 % to
-9.5 %. That is the noise of heap layout and collection timing, not a cost of the change. Running both
boot objects on one binary (`ST_BOOT_DIR`) spreads the numbers even more, ±3 % either way.

VM JIT (Cranelift) compile time of `run-fast!`: 2684 → 3311 VM instructions. The function grows by
627 instructions, because each generated case repeats the tail of the `otherwise` block (`run-break`
test, `Sti; Cli`, reload of the registers). It still compiles as 14 regions, 25 913 → 26 274
instructions compiled (+1.4 %), at about 80 to 110 ms per region on this loaded machine (load average
about 14). That is about 1.1 to 1.5 s for the whole function in both versions; the per-run spread
(1.1 to 2.5 s) is larger than the difference. It is paid once, then served from the native code cache.

**Live updates of inlined functions.** `runtimeupdate`'s `testRecyclingEscapedContextsIsRefused`
failed since step 1. It mutates the recycle test of `do-return!`, but most returns now take the
inlined `returnFast:ctx:` in `run-fast!`, so the mutation no longer changed the replayed run. Fixed
in general:
- the test is one `<inline>` function, `ctx-recyclable?`, inlined by `do-return!` and (through
  `returnFast:ctx:`) by `run-fast!`;
- a `SysRuntimePatch` of a function now also recompiles and forwards every function of its module,
  with a Lisp name, that inlines it (`SysCompiler>>inlinersOf:in:program:`). Before, a patched
  `<inline>` function left its inlined copies on the old body.

The mutation now targets `ctx-recyclable?`.

Tests: `syscompile` (new `testOpDispatchCallsHandlersDirectly`, which fails without the generated
cases), `sysdialect`, `systypes`, `runtimeupdate`, the step 1 and 2 suites and programs, both fixed
points; the three variants (GC verify, GC step, JIT and optimizer at threshold 1) on the
context, process, interrupt, debugger and GC programs and the `deoptimization` suite.

## CI follow-up: a straight method lost in a full optimizer queue

`OptimizerSsaTest>>testStraightMethodTooBigForTheJitGoesThroughIr` timed out in the threshold-1
variant (`ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`, part `#0/3`). The cause is in the runtime, and it
depends on rhythm.

- **The single offer.** A straight method (no loop) too big for the method JIT is offered to the
  optimizer once, when its first translation is refused (`opt-enqueue!`). Then `stjit-fail!` sets its
  JIT state to 0 for good.
- **How it gets lost.** At threshold 1, every hot translation also waits in the runtime queue, which
  holds 64 methods (`opt-queue-max`). When the queue was full at that moment, the offer was dropped
  silently and the method stayed interpreted forever. The test then ran its 20 000 calls in about
  105 virtual seconds, too close to its 120 s timeout.
- **Measured.** I measured the queue length right after the first call in instrumented copies of the
  suite part: 53 on master and 37 with #710; both then succeed. Another instrumented run failed on
  master too, with the method never optimized after 20 000 calls. So the outcome depends only on how
  many translations get queued between `dropOptimizerQueue` and the first call.
- **Not a change of semantics.** #710 changes how much work fits in a time slice. It does not change
  when methods are queued or translated: the inline back-jump and activation countdowns take the same
  branch as `stjit-loop!` and `activate!`.
- **Fix.** When the queue is full at that moment, the straight path does not drop the method. It gives
  it a new JIT countdown, `stjitStraightRetry` (64 activations), so the method is offered again later.
  The generic fix for sampled translations (`opt-sample!`/`opt-enqueue!`, on another branch) cannot
  reach this path: `stjit-fail!` overwrites the JIT state right after `opt-enqueue!`. The two fixes
  are independent and compatible.

## Step 3 (#696): the ceiling of frames, measured before building — stopped, decision to the user

Before writing any frame code, the gain frames can bring was measured on the branch after steps 0 to 2
(`contexts-frames`, 4e65b807), as step 0 asked.

**Where a send and return stands** (`st --profile-evals`, 100 000 iterations of `o me`, minus the
loop alone; wall time unreliable on this machine, load average 23 to 26, so instruction counts only):

| | interpreter (`--st-jit 0 --st-opt 0`) | default (method JIT and optimizer) |
|---|---:|---:|
| full send and return (`me [ self ]`) | 515 | 720 |
| quick send (`^self`) | 164 | 230 |
| send of two arguments, two temps stored | 681 | 728 |
| empty loop iteration | 404 | 83 |
| `bench/fib.st`, per call | 1631 | |

**The ceiling, measured.** `bench/frames/ceiling.st` compiles, with the same `SysCompiler`, the part of
an activation and its return that depends on the record, and counts it in VM instructions (Sys op
74): the context work of `sendFast:s:ctx:code:` and `returnFast:ctx:` as they are (free-list pop, nil
fill, caller pc and sp, four fixed fields, argument copy; recycling test, free-list push, sender sp,
result store, sender pc), against the frame of the step 0 design (receiver and arguments left in
place, temps, a five-word header, a page-limit test at activation, a married-context test at return),
and against a record with the `Context` layout bump-allocated on a page (the #675 prototype without
its top cell). Everything else of a send (cache probe, `ip-*` writes, JIT countdown, dispatch) is the
same in all three and is left out. Per activation and return:

| record | no argument | two arguments |
|---|---:|---:|
| context (today) | 209 | 221 |
| frame (Cog layout, step 0 design) | 118 | 118 |
| `Context` layout on a page (#675) | 151 | 163 |

So frames remove at most **91 to 103 VM instructions** of a send and return: 18 to 20 % of today's
515 interpreted, about 13 % of the 720 with the method JIT (its record work is the same, in
`stjit-activate!` and `do-return!`). That is the step 0 estimate ("about 100"). Of it, about 58 is the
allocation and recycling (free list and recycling test), which a `Context`-layout record on a page
also removes; the rest, 33 to 45, is the layout: arguments not copied, no caller sp, no `outer`,
untagged pc. The #675 prototype got 15 of the 58 in practice: its top cell, four `fr?` tests on the
hot path and whole-stack flushes at `PUSH_BLOCK` took the rest back.

What the ceiling means for programs (upper bounds, before what frames add back: materialization at
`thisContext`, at blocks that capture their outer context, at process switches and for the debugger,
the married-context test on paths that read a context): `bench/fib.st` 1631 → about 1540 per call
(-5.6 %); AWFY richards interpreted, 666 307 returns per iteration of about 685 M instructions, at
most -9 %. Block-heavy code (list, towers) gains less, or loses where frames are materialized.

**What it would cost.** Every reader of the active context changes, because with arguments left in
place no frame can look like a `Context` (the `outer` word sits between the receiver and the temps):
in the runtime, 218 uses of `ip-ctx`, 163 of `ctxAtPut`, 69 of `cFixed`, 42 of `cSender` (the inline
bytecodes of `run-fast!`, every handler, the primitives' `arg!`/`push!`/`primReturn`, `st-backtrace`,
the profiler, stepping); the method JIT (`SysRtJit`: `stjit-send!`, `stjit-activate!` and the
translated code that keeps the context in a register) and the LIR; the optimizer's versions and
deoptimization (`DeoptMap`, `Context>>deoptimizeUncommon`); the GC (pages as roots, minor and major
collection, compaction, `become:`, `heap-verify`); processes, images, snapshots, world cloning. And
what Smalltalk observes must not change: a `Context`'s fields are read by quick getters and
`PUSH_IVAR` without any check, so a married `Context` whose fields live in a frame needs either a
check on those paths (a cost on every instance-variable read) or a divorce whenever Smalltalk can
reach the object (which is what made #675 lose on blocks).

**Cheaper wins found on the way, without frames** (from the compiled `run-fast!` in
`st/boot/runtime.sysobj`):
- **Zeroed inlined temporaries: 26 VM instructions per send and return (5 %).** `SysCompiler`
  resets to 0 each temporary of an inlined function unless its first statement assigns it
  (`assignsFirst:in:`). In `sendFast:s:ctx:code:` seven temporaries are first assigned inside a
  conditional (14 instructions), in `returnFast:ctx:` six (12). A definite-assignment test (no read
  on any path before an assignment) would drop them; `run-fast!` has 76 such pairs in all.
- **The recycling test materializes a boolean** since it became the inlined function
  `ctx-recyclable?` (#704): each `and:` pushes 0 and jumps, then the result is tested again.
- **The send of translated code costs 200 more than the interpreter's** (720 against 515):
  `stjit-send!` and `stjit-activate!` never got step 1's treatment (`gc-check!` and `ctx-save!`
  called, fields read through `oopAt:`, `ctx-touch!`, the state re-check after the call). That is
  twice the ceiling of frames for the JIT, without frames.

**Go / no-go.** The measured ceiling is the estimate of step 0; the cost is the rewrite described
above, across the interpreter, the JIT, the optimizer and the GC, with the Smalltalk view of contexts
unchanged. The work stops here, before any frame code, and the decision goes back to the user:
build frames (steps 3 to 7, several PRs' worth, for at most -18 to -20 % per interpreted send and
return and about -5 to -9 % on call-heavy programs), or first take the cheaper wins above.

## Step 3b (#713): the send of translated code as cheap as the interpreter's

The user chose the cheaper wins of step 3 over frames ("to be on par with the interpreter"). Three
items, one commit each, each measured before and after it. Send+return costs are VM instructions per
send and return with the loop subtracted (`--profile-evals`, 100 000 sends of a one-statement method,
`full`; `quick` a `^self`; `two` a send of two arguments), in the interpreter (`--st-jit 0 --st-opt 0`),
with the method JIT at threshold 1 (`--st-jit 1 --st-opt 0`, "jit1") and in the default configuration.

### Item 1: sends and returns of translated code

**What.** `stjit-send!` now starts with `stjitSendFast:pc:sp:ic:ej:` (inlined), step 1's treatment for
translated code: a hit in the site's inline cache with no collection due (`om-free <= om-mark`, so
`gc-check!` would do nothing), no profiler and no stepping (folded invariants, so the function is a
dependent of `inv-no-profiler` and `inv-no-stepping`), then
- a method without primitive, a context of its size on the free list, and a JIT state that is a
  translation or a countdown: the context is filled in place (no `ctx-save!`, no `ctx-touch!`, no
  `oopAt:`), the caller's pc and sp written, the callee's left as `sendFast:s:ctx:code:` leaves them,
  the `opt-hits` count of the optimizer inlined (`opt-sample!` runs only when a threshold is reached),
  and a translated callee called directly, nested, as before;
- a quick method (`^self`, getter, constant, setter of a receiver neither frozen nor watched) answered
  in place, a primitive run as the generic path runs it (`stjit-prim!`).
Anything else goes to the generic path, with the method when the cache hit (no second probe).
Returns of translated code call `stjit-return!` instead of `do-return!`: `returnFast:ctx:` (the
interpreter's, #694), which now also returns to a translated sender (it sets `ip-jit` and the trap
as `stjit-enter!` did) and to the old context `ctx-cache!` last remembered (`ctx-touched`: its
writes without barrier are covered already), with `ip-sp` set as `do-return!` sets it.

**Measurements** (base eaefa00f → item 1):

| configuration | full | quick | two |
|---|---:|---:|---:|
| interpreter | 515 → 519 | 164 → 164 | 700 → 704 |
| jit1 | 701 → 613 | 238 → 231 | 692 → 620 |
| default | 720 → 638 | 230 → 224 | 730 → 663 |

The raw count per iteration of the translated loop of `70-fast-jit-sends` (`sends:`, loop included)
goes from 741 to 686. `bench/run.sh` per unit (default configuration): fib 1631 → 1639, accessors
1792 → 1796, blocks 2078 → 2086, collection 2373 → 2371, strings 4735 → 4840 (+2.2 %), the others
within ±1 %. AWFY ratchet (second iteration, against the same run of the base binary): st-jit1
bounce -3.9 %, list -4.7 %, permute -6.4 %, queens -6.9 %, storage -3.8 %, towers -3.5 %, nbody
-1.5 %, richards -6.9 %, deltablue -3.6 %, cd -5.6 %, json +1.5 %, sieve and mandelbrot unchanged.
st-interp within ±0.5 % except cd -2.3 % and deltablue +5.0 %: the interpreter's code is unchanged
there (only `returnFast:ctx:`'s sender test), and a profile of deltablue interpreted shows the same
totals, so this is the image layout: the global method cache is indexed by class and selector
addresses, and a collision between two hot pairs moves such counts by several per cent from one
kernel object to the next (richards st-interp read +3.2 % in one intermediate build, with 46 000
more `send!`/`lookup` calls per iteration, and +0.2 % in the next).

The first version answered only activations and `^self`/getters in the fast path; in `bench/strings`
(+7.5 %) and AWFY json and nbody (+7 to +8 %) most sends of translated code are primitives and
setters, which then paid the fast path's checks and a second cache probe before the generic path.
Passing the method on, and answering primitives, constants and setters in the fast path, removed that.

Where a jit1 send and return still goes (about 613 in all): `stjit-send!` about 320 with 28 for
zeroed inlined temporaries (item 2), `stjit-return!` about 180 with 12 of them, the translated code
about 170.

**Tests.** New program `tests/stl/70-fast-jit-sends.st`: the probes of `70-fast-sends` run translated
(quick methods, getters, setters, constants, arguments, primitives, `thisContext` and sender chains, a
recursion deeper than the nesting limit, non-local return, `ensure:`, a preemption in a recursion
without a loop) and the cost of a send and return of translated code under 720 (741 before: it fails
on the base binary). Run: suites sysruntime, runtimeinvariants, deoptimization, sendprofile,
runtimeupdate, lispprobes, sealedmethods, mustbeboolean; programs 12-, 30-, 40-, 41-, 43-stjit, 57-,
59-, 70-, 71-, 80-thiscontext, 82-debugger; under `ST_GC_VERIFY=1 ST_GC_YOUNG=65536` and
`ST_GC_STEP=200 ST_GC_YOUNG=65536` the programs 70-, 43-stjit, 80-thiscontext and the deoptimization
suite; under `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1` also sendprofile, runtimeupdate, 41-, 59-,
82-debugger; `boot_object_is_a_fixed_point`, `tests/jit.rs` `the_smalltalk_runtime_compiles_for_aarch64`.

### Item 2: no useless zeroing of inlined temporaries

**What.** `SysCompiler` resets a temporary of an inlined function to 0 unless its first statement
assigned it (`assignsFirst:in:`). It now keeps the reset only when a read can come first, by a
definite-assignment analysis (`assigned:after:given:`, `readsBeforeAssigning:in:`): true when every
path to the end of a tree assigns the temporary (vacuously after `^`), false when some may not, nil
when a read can come before any assignment. It is conservative: the parts of a send are checked
each from the state before it, a block argument of a send that is not inlined may not run, a loop
body or a one-armed branch may not run, and an unknown node counts as a read. The reset matters
because an inlined function in a loop reuses its slots: without it, a temporary read before being
assigned sees the previous iteration's value.

**Measurements** (item 1 → item 2):

| configuration | full | quick | two |
|---|---:|---:|---:|
| interpreter | 519 → 497 | 164 → 152 | 704 → 682 |
| jit1 | 613 → 577 | 231 → 205 | 620 → 584 |
| default | 638 → 603 | 224 → 200 | 663 → 628 |

The translated loop of `70-fast-jit-sends` goes from 686 to 650 per iteration (its bound is now 700).
`bench/run.sh` per unit: fib 1639 → 1595 (-2.7 %), accessors 1796 → 1750, blocks 2086 → 2049,
collection 2371 → 2334, dictionary 11176 → 10860, identity 9731 → 9536, numbers 36397 → 35767,
ocollection 1394 → 1342, strings 4840 → 4696, loop unchanged. AWFY ratchet against item 1: st-interp
-1.0 to -2.9 % (sieve and mandelbrot unchanged), st-jit1 -2.5 to -5.6 %. The runtime object is 1.8 KB
smaller; the test modules (`tests/st`, `tests/vm`) are unchanged.

**Tests.** `tests/sunit/syscompile.st`: `testInlinedTemporaryAssignedFirstIsNotReset` (three inlined
functions that assign their temporary on every path first, in both arms, in a `whileTrue` condition,
in every case of `caseOf:otherwise:`: right results and no reset; it fails before the change) and
`testInlinedTemporaryReadFirstIsReset` (two inlined functions in a loop that may read their temporary
first: with the reset dropped, `picks` answers 5555 instead of 5050). Run: suites syscompile,
sysruntime, deoptimization, runtimeinvariants, lispmemory; programs 12-, 30-, 41-, 43-stjit, 59-, 70-,
80-thiscontext, 82-debugger; `runtime_tests`; under the two GC variants 70-, 43-stjit, 12-; under
`ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1` the deoptimization suite, 70-, 43-stjit, 82-debugger, 12-.
`st/boot/regen.sh` run twice: the second run leaves both objects unchanged.

### Item 3: inlined boolean functions as conditions

**What.** A general fix rather than one for `ctx-recyclable?`: when the condition of a jump
(`jumpIfFalse:to:`, `jumpIfTrue:to:`, so `ifTrue:`, `ifFalse:`, `and:`, `or:`, `not`, the loops) is a
call of a function inlined there whose body ends with `^e`, `SysCompiler` inlines it with `e`
compiled as the jump itself (`inlinedJump:ifTrue:to:`; `inline:args:value:expand:` takes
`{jumpIfTrue. label}` as its value argument). An `and:`, `or:` or comparison in `e` then jumps
directly instead of pushing 0 or 1 and testing it again. Inlinable functions return only at their
end, so no other `^` has to become a jump.

**Measurements** (item 2 → item 3): 4 VM instructions fewer per send and return in every
configuration (interpreter full 497 → 493, quick 152, two 682 → 678; jit1 577 → 573, 205, 584 → 580;
default 603 → 599, 200, 628 → 624). `bench/run.sh`: fib 1595 → 1587, blocks 2049 → 2038, collection
2334 → 2325, dictionary 10860 → 10810, identity 9536 → 9487, numbers 35767 → 35622, ocollection
1342 → 1335, strings 4696 → 4674, accessors 1750 → 1746, loop unchanged. AWFY ratchet against item 2:
-0.1 to -0.7 % everywhere (mandelbrot unchanged). The runtime object is 9 KB smaller.

**Tests.** `testInlinedConditionJumpsDirectly` in `tests/sunit/syscompile.st`: inlined `and:`, `or:`,
`not` of an inlined function, an inlined function in an `or:` and in a `whileFalse` condition, under
`ifTrue:`, `ifFalse:` and `ifTrue:ifFalse:`, with their results for the four combinations and no
`push 0`/`push 1` left in them (it fails before the change). Same runs as item 2; the two regens
reach a fixed point, the test modules are unchanged.

### Step 3b in all (base eaefa00f → item 3)

| configuration | full | quick | two |
|---|---:|---:|---:|
| interpreter | 515 → 493 (-4.3 %) | 164 → 152 | 700 → 678 |
| jit1 | 701 → 573 (-18 %) | 238 → 205 | 692 → 580 |
| default | 720 → 599 (-17 %) | 230 → 200 | 730 → 624 |

AWFY ratchet, base against item 3 (second iteration): st-jit1 bounce -8.3 %, list -7.4 %, permute
-10.2 %, queens -10.9 %, storage -7.7 %, towers -9.0 %, nbody -4.2 %, richards -12.3 %, deltablue
-8.6 %, json -4.7 %, cd -9.2 %, sieve -0.4 %, mandelbrot unchanged; st-interp -0.7 to -5.1 % except
deltablue +2.3 % (the method cache collision of item 1, image layout). `bench/run.sh`: fib 1631 →
1587 (-2.7 %), strings 4735 → 4674, dictionary 11188 → 10810, blocks 2078 → 2038.

A send and return of translated code (573) still costs more than an interpreted one (493), against
+186 before. What is left is mostly the two calls: `stjit-send!` and `stjit-return!` are runtime
functions called from translated code, with their arguments, and the translated callee is called
through `fn value` and nested; the interpreter's send stays inside `run-fast!`. Going further means
inlining the fast path into the translated code (LIR), which is larger work.

### Fix: the return of translated code keeps the interrupt window

CI on #736 (and the `ST_GC_STEP=200 ST_GC_YOUNG=65536` variant) found
`TlsStreamTest>>testReaderAndWriterInTwoProcesses` timing out, deterministically; it passes with the
method JIT off. Bisected by rebuilding the runtime: with `stjit-return!` reduced to `do-return!` the
test passes, so the cause is item 1's return path. Before #713 every return of translated code into a
translated sender went through `do-return!`, which sets `ip-code` to the sender's bytecodes, so the
nested `stjit-send!` saw `ip-code` change and the translated caller left to the interpreter: an
op-table handler, hence an interrupt window, at every return. `returnFast:ctx:` sets the JIT trap
instead and the caller goes on in native code, so a pending interrupt waited much longer, and the
test's reader and writer (each in its own process, with short time slices, serialized by `exclusive:`)
stalled. `stjit-return!` now takes the fast path only when `Sys interruptWanted` is false, as the
interpreter's return does since step 1; when an interrupt is wanted it runs `do-return!`, so the
caller leaves and the interpreter delivers it. Cost: one IrqWanted test per return (jit1 send and return
573 → 575 VM instructions, quick 205, two 580 → 582). I did not find a smaller reproduction: a socket reader and writer without TLS, a
translated loop or recursion preempted by a `Delay` or by time slices all pass without the fix; the
TLS test is the regression test (it fails without the fix, in the default run and under the
small-step variant). Runs: suites tls (default, `ST_GC_STEP=200 ST_GC_YOUNG=65536`,
`ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`), syscompile,
optimizerqueue; programs 70-fast-*, 43-stjit; `st/boot/regen.sh` to a fixed point.

## Step 8 (#701): measurements of the final state, documentation, follow-ups

Frames (steps 3 to 7, #696 to #700) stay on hold by the user's decision after step 3's measurement;
the epic closes without them. Its result is steps 1, 1b, 2 and 3b.

### How it was measured

- **Final state:** master 8bc43e71 (step 3b and its interrupt fix merged). **Starting point:**
  e7bb619a, master just before #684, rebuilt from that commit for this measurement. Both binaries ran
  on the same machine in the same session, with an empty image cache.
- **Send and return:** `1 to: n do: [:i | self me]` in a method (`me [ self ]`, full activation;
  `q [ ^self ]`, quick; `two: x and: y [ | a b | a := x. b := y ]`, two arguments and two temps
  stored), minus the same loop around `self` alone, after three warm-up calls. VM instructions are
  read with `Fs sys: 74` around 100 000 iterations: deterministic. The starting binary gives 717 and
  247, the figures the epic started from, so the probe matches the epic's own.
- **Time:** the machine was shared (load average 16 to 34 on 16 cores), so wall-clock figures
  swing by a factor of 2 from one run to the next and say nothing. Instead, `perf stat` user cycles
  and native instructions of 3 000 000 iterations, pinned to two cores, minus a run of the empty
  loop, median of three runs. Cycles still move by up to 40 % between two series; read them as a
  rough ratio between the two binaries, not as absolute time.
- **Programs:** `./bench/run.sh` (VM instructions per unit), in the default configuration and with
  `BENCH_ST_JIT=0 BENCH_ST_OPT=0` (interpreter) and `BENCH_ST_JIT=1 BENCH_ST_OPT=0` (jit1).
  `bench/desktop.st` is the desktop frame: one unit is one of 200 desktop actions (a keystroke in an
  editor with the active window redrawn, a window switch or a full redraw, 120×40 cells).

### Final numbers against the starting point

VM instructions per send and return:

| configuration | | start (e7bb619a) | final (8bc43e71) | change |
|---|---|---:|---:|---:|
| interpreter (`--st-jit 0 --st-opt 0`) | full | 717 | 493 | -31.2 % |
| | quick | 247 | 152 | -38.5 % |
| | two arguments | 886 | 659 | -25.6 % |
| jit1 (`--st-jit 1 --st-opt 0`) | full | 717 | 574 | -19.9 % |
| | quick | 237 | 204 | -13.9 % |
| | two arguments | 708 | 581 | -17.9 % |
| default | full | 753 | 607 | -19.4 % |
| | quick | 237 | 204 | -13.9 % |
| | two arguments | 744 | 614 | -17.5 % |

(The default configuration differs from jit1 by the optimizer's sampling, probably what moves it
with rhythm: step 3b read 599, plus 2 for its fix, this run 607.)

User cycles per send and return (`perf stat`, see the caveat above; two series for the interpreter):

| configuration | | start | final |
|---|---|---:|---:|
| interpreter | full | 2081-2337 | 1174-1871 |
| | quick | 747-766 | 309-626 |
| | two arguments | 2565-2680 | 1988-2251 |
| jit1 | full | 1985 | 1283 |
| | quick | 422 | 260 |
| | two arguments | 1882 | 1350 |
| default | full | 2059 | 1413 |
| | quick | 380 | 294 |
| | two arguments | 2065 | 1456 |

Native instructions per VM instruction on a full send and return: 3.8 to 5.8 interpreted (1874 to
2864 per 493), 4.6 translated (2622 per 574).

Programs, VM instructions per unit (`bench/run.sh`):

| bench | configuration | start | final | change |
|---|---|---:|---:|---:|
| `fib` (per call) | default (stays interpreted) | 2058 | 1587 | -22.9 % |
| `fib` | interpreter | 2058 | 1587 | -22.9 % |
| `fib` | jit1 | 1573 | 1288 | -18.1 % |
| `loop` | default | 331 | 310 | -6.3 % |
| `loop` | interpreter | 574 | 532 | -7.3 % |
| `loop` | jit1 | 78 | 78 | 0 |
| `accessors` | default | 2120 | 1764 | -16.8 % |
| `blocks` | default | 2323 | 2040 | -12.2 % |
| `desktop` (frame) | default | 1 711 989 | 1 464 017 | -14.5 % |

Final `desktop` is 1 521 444 interpreted and 1 789 008 at jit1 (where translating the desktop code
is counted too). The starting point is master before #684, so these deltas include #684 (cheaper
activation without frames, -15 % per send) and #659 (inline nil tests), merged between it and the
epic's first step; the per-step table below separates them.

**Start-up** (`st` on `Eval [ nil ]`, default configuration, warm image and native code caches, seven
interleaved runs each): 1038 to 2017 ms final, 1200 to 2590 ms start, medians 1502 and 2092 ms. The
spread is the machine's load; start-up loads an image and runs almost no sends, so the epic is not
expected to change it, and these runs do not show a difference that the noise could not explain.
The weekly `benchmarks.yml` workflow (start-up, AWFY and micro-benchmarks against Pharo, wall time
on a CI runner) was started by hand on master for the final state: run 53267790858. It has no
starting-point run to compare with (the workflow had never run), so its numbers are a reference for
later, not a before/after. Start-up, median of 3: warm 0.25 s (interpreter), 0.35 s (method JIT),
0.41 s (optimizer); cold image 5.4 to 6.0 s. Micro-benchmarks (`bench/micro`, steady state, per send
with its loop, runner marked busy): `send-mono` 278 ns and 826 VM instructions interpreted, 45 ns and
326 with the method JIT (Pharo 2.4 ns); `send-poly2` 441 ns interpreted, 180 ns with the method JIT;
`send-self` 452 ns and 136 ns; `send-super` 444 ns and 253 ns.

### Per step

VM instructions per send and return, from each step's own measurement (above in this file; each
step measured on its own branch, so columns can differ by a few instructions of build noise). The
step 2 row takes step 3's measurement of the same code (interpreter and default) and step 3b's base
(jit1):

| step | interpreter full | quick | jit1 full | default full | `fib` per call |
|---|---:|---:|---:|---:|---:|
| start: master before #684 (e7bb619a) | 717 | 247 | 717 | 753 | 2058 |
| #684, activation and return without frames (before the epic) | 632 | 232 | | 725 | 1880 |
| step 1 (#694): state out of memory globals | 511 | 164 | | 714 | 1622 |
| step 2 (#695): services off the send path (back jump 446 → 404) | 515 | 164 | 701 | 720 | 1622 |
| step 1b (#704): generated dispatch | unchanged | | | | unchanged |
| step 3 (#696): ceiling measured, frames on hold (same build as step 2) | 515 | 164 | | 720 | 1631 |
| step 3b item 1: translated sends and returns | 519 | 164 | 613 | 638 | 1639 |
| step 3b item 2: no useless zeroing of inlined temps | 497 | 152 | 577 | 603 | 1595 |
| step 3b item 3: inlined boolean conditions | 493 | 152 | 573 | 599 | 1587 |
| step 3b fix: `IrqWanted` test in `stjit-return!` | 493 | 152 | 575 | 601 | 1587 |
| final, measured here (8bc43e71) | 493 | 152 | 574 | 607 | 1587 |

### Benchmark ratchets and baselines

The CI `bench` job of master 8bc43e71 (run 53259255798) shows no regression against
`bench/baseline.txt`, and 29 benches improved past the 3 % threshold without the reference being
rewritten. `bench/baseline.txt` was last rewritten at #659; the improvements come from the epic's
steps and from the other changes merged since (all merged and accepted). In this step the
reference takes the CI values for the benches marked "improvement" (for example fib 2066 → 1587,
accessors 2106 → 1746, blocks 2405 → 2039, desktop 1 672 888 → 1 464 158, calendar -10.7 %, fonts
-10.0 %), and `typing`, which had no reference, is added (20 702 833). The benches within ±3 %
(archive, floats, gc +1.2 %, gcpause, strings) keep their reference: that small drift is not a
decided change.

The AWFY ratchet (`bench/compare.py --ratchet`, same run) shows only improvements, from -0.4 % to
-18.5 %: st-interp list -18.5 %, deltablue -15.7 %, richards -13.0 %, cd -10.3 %, towers -9.7 %;
st-jit1 richards -11.7 %, queens -10.2 %, permute -9.5 %, towers -8.4 %. The +2.3 % on deltablue
st-interp noted in step 3b was measured against step 3b's own base (it is the method cache collision
that moves with the image layout); against the reference it is -15.7 %. `bench/awfy-baseline.txt`
takes the CI values for the 34 entries marked "improvement"; sieve st-jit1 (-0.4 %) and mandelbrot
(-1.4 % to +0.02 %) keep theirs.

### Follow-up leads (not new epics)

- **Inline the send fast path into translated code, through the LIR.** A translated send and
  return costs 574 VM instructions against 493 interpreted (+16 %), a quick send 204 against 152
  (+34 %); only the two-argument send is cheaper translated (581 against 659; not analysed
  further). What is left is the two runtime calls
  (`stjit-send!` about 320 instructions, `stjit-return!` about 180 at step 3b) with their arguments,
  and the nested call of the callee; the interpreter's send stays inside `run-fast!`. Emitting the
  inline-cache check, the quick-method answers and the activation as LIR, and the return's
  recycling test, would remove the calls on the common path.
- **Level 1 → 0 (native code for the VM's own stack traffic).** A full send and return is 3.8 to 5.8
  native instructions per VM instruction interpreted and 4.6 translated, and by the estimate in #701
  about half of a send's VM instructions are VM stack traffic (pushes, pops, loads and stores of the
  runtime functions' arguments and temps). Register allocation of runtime locals in the Cranelift VM JIT, or
  emitting the fast paths directly as native code, is where the remaining factor lies.
- **Frames (steps 3 to 7, on hold).** Measured ceiling (step 3, `bench/frames/ceiling.st`): the
  record work of an activation and return is 209 to 221 VM instructions with contexts, 118 with a
  Cog-layout frame, 151 to 163 with a `Context`-layout record on a page. So frames remove at most 91
  to 103 instructions per send and return: 18 to 20 % of the 493 now interpreted (a larger share than
  at step 3, since the rest shrank), `fib` about -5.6 %, AWFY richards at most -9 %, less or worse on
  block-heavy code, against a rewrite of every reader of the active context, the method JIT, the
  optimizer, deoptimization and the GC.
- **Block activation through the value primitive.** About 212 VM instructions per block activation
  (`send-method!` → `do-prim!` → `activate!`, step 1b's profiles); richards makes 754 000
  `send-method!` calls per iteration. A fast path like `sendFast:` for `value`/`value:` of a closure
  would help `blocks` (2040 per unit) and the collection benches.
- **The global method cache depends on the image layout.** It is indexed by class and selector
  addresses, so a collision between two hot pairs moves an interpreter count by several per cent
  from one kernel object to the next (deltablue st-interp +5.0 % in step 3b item 1, richards +3.2 %
  in an intermediate build). A hash on identity hashes, or a two-way set, would make the ratchets
  steadier and remove the collisions themselves.
- **Threshold-1 desktop.** `bench/desktop.st` at jit1 counts 1 789 008 per unit against 1 521 444
  interpreted: at threshold 1, translation itself dominates a short desktop session. Nothing to do
  for the default threshold; a reminder that jit1 numbers include translation cost.

### Documentation

- `docs/jit.md`: a section on the send and return fast paths shared by the interpreter and translated
  code, and on the `IrqWanted` check that replaces `Sti; Cli` on those paths.
- `AGENTS.md`: the two-stage regeneration of the boot objects when two branches both change the
  runtime.
- `docs/memoire.md`: unchanged; the epic changed no memory layout (contexts, free list and heap are
  as before; the runtime object is about 11 KB smaller after step 3b).

Tests: none added (documentation and references only). The send probes were rerun on both binaries,
`./bench/run.sh` on fib, accessors, blocks, loop, collection, dictionary, strings and desktop
(default), fib, loop and desktop (interpreter and jit1), and fib, loop, accessors, blocks, desktop on
the starting binary.

## Step 3c (#756): send and return fast paths inline in the LIR of translations

**What.** #713 made the sends and returns of translated code cheap by calling `stjit-send!` (seven
arguments) and `stjit-return!`, whose first lines are the fast paths. #756 moves the parts that pay for
their size into the LIR of the translations (`SysRtJit slSend:x:argc:super:next:d:`, `slReturnTail`):
- **send** (a site with an inline cache, not super, not an arithmetic fallback): receiver tag and
  class, cache entry and epoch tested inline. On a hit:
  - without argument, `^self` and a getter are answered in place;
  - anything else calls the new runtime function `stjit-send-hit!` (method, pc and argc in one word,
    sp): the activation and nested call of a translated or counting-down callee, a primitive, a setter,
    without testing the cache again. It answers 0 (go on), 1 (leave to the interpreter) or 2 (not done:
    a collection due, no free context, an interpreted callee, a constant), and then the site calls
    `stjit-send!`, as on a miss.
  - The activation is one inline helper, `stjitActivateFast:ctx:argc:pc:sp:moves:`, shared with
    `stjitSendFast:pc:sp:ic:ej:`.
- **return**: each translation has one return tail. With no interrupt pending (the lesson of the #713
  fix: the interpreter must get the chance to deliver it) and a translated sender, it does what
  `returnFast:ctx:` does under the same conditions; otherwise it calls `stjit-return!`, as before.

Nothing Smalltalk observes changes: the contexts are the same objects, filled the same way. No layout,
root or opcode changes, so the image contract is unchanged. Adding a runtime function that the kernel
names needs two regenerations: first the function alone, then its callers.

**Measurements** (VM instructions per send and return, loop subtracted, master 46ef6030 to #756;
`body` is a method with one temporary and no argument, `quick` is `^self`):

| configuration | body | quick | two arguments | getter | setter |
|---|---:|---:|---:|---:|---:|
| interpreter (unchanged) | 552 | 186 | 693 | 202 | 394 |
| jit1 | 579 -> 524 | 204 -> 84 | 581 -> 550 | 92 -> 94 | 234 -> 205 |
| default | 612 -> 557 | 204 -> 85 | 614 -> 583 | 92 -> 94 | 234 -> 205 |

In jit1 a translated send and return now costs less than the interpreter's for every shape measured; in
the default configuration, where the optimizer's count is paid, `body` is about even (557 against 552).

AWFY, VM instructions per iteration (millions; first and last of 2 iterations in jit1, last of 8 in the
default configuration):

| benchmark | jit1, first | jit1, steady | default, steady |
|---|---:|---:|---:|
| Richards | 456.0 -> 430.7 | 451.0 -> 424.3 (-5.9 %) | 411.5 -> 394.1 (-4.2 %) |
| DeltaBlue | 50.3 -> 55.5 (+10.3 %) | 29.6 -> 28.1 (-5.1 %) | 36.0 -> 35.7 (-0.8 %) |
| Json | 196.0 -> 191.3 | 185.2 -> 177.6 (-4.1 %) | 169.9 -> 164.6 (-3.1 %) |
| Bounce | 58.1 -> 55.5 | 55.5 -> 52.3 (-5.8 %) | 53.1 -> 50.5 (-4.9 %) |
| Towers | 117.0 -> 113.4 | 114.7 -> 110.4 (-3.7 %) | 110.1 -> 107.9 (-2.0 %) |

Benches (`bench/*.st`, instructions per unit, translation included): fib 1555 -> 1555, accessors
1746 -> 1746, blocks 2038 -> 2041, loop 310 -> 311, desktop 1 457 841 -> 1 468 770 (+0.7 %), gc
841 -> 812 (-3.4 %), strings 4664 -> 4659, editor 69 998 -> 70 600 (+0.9 %), grammar 293 293 ->
293 236. The wall time was not measured: the machine was too loaded.

**Cost: code size and translation.** `bench/realtime/jitcost.st` (`--st-jit 1 --st-opt 0`): 65.8 M ->
88.9 M instructions to translate (+35 %), 175 k -> 265 k instructions of added code (+51 %). A whole AWFY
process at threshold 1 adds 1.01 M -> 1.33 M instructions of code (+32 %); in the default
configuration, where only hot methods are translated, 228 k -> 246 k (+8 %, Richards). DeltaBlue's first
iteration in jit1, which is mostly translation, is the one figure of the AWFY ratchet above 3 %.

**What was measured and not kept.** A first version also emitted the activation and the nested call
inline at every send (with two more LIR ops, `calli` and `fill`). On master a0f5cae1:

| variant | body, jit1 | added code, `jitcost` | translation, `jitcost` | AWFY DeltaBlue, first iteration, jit1 | AWFY Richards, steady, default |
|---|---:|---:|---:|---:|---:|
| master | 574 | 175 k | 65.9 M | 50.9 M | 412.0 M |
| cache test and quick methods inline | 547 | 200 k | 73.2 M | 53.4 M | 404.3 M |
| the same and the return tail (kept) | 524 | 271 k | 90.9 M | 56.7 M | 396.4 M |
| everything inline | 469 | 458 k | 135.8 M | 78.5 M | 379.9 M |

Everything inline runs the fastest once warm, but it multiplied the code that a whole system adds at
threshold 1 by 2.7 (0.96 M to 2.6 M VM instructions), all of it compiled again by Cranelift and never
given back, and it made `desktop` and `editor` slower. It could come back for optimized versions only,
which are few and hot.

**A trap in the LIR generator.** A temporary read twice, or a stack operand after one that is not on
the stack (the value of a `setg`, whose first operand is the global), breaks the generator's stack
order. It puts that register in a local and starts the pass again, one register per pass, up to 8
passes. One such temporary per send site took `jitcost` to 126 M instructions instead of 91 M, and five
in the return tail to 270 M. Such places use a declared local (`RV`).

**The TLS test and small time slices.** `TlsStreamTest>>testReaderAndWriterInTwoProcesses` passes with
this version. The fully inline one timed out at the test's slice of 2003. The cause was found later
(#777): when a process switch costs more instructions than the slice, the ready processes are switched
without running a bytecode, a livelock. The exchange already stops making progress at a slice of 1800 on
master a0f7751f. An earlier version of this entry said that master 8bc43e71 hangs at 1606: it was only
slow, the probe gave up too early. The timeout of the fully inline variant is probably this livelock;
that build was not analyzed.

**Tests.** `70-fast-jit-sends`: the cost of a send and return and of a `^self` have bounds that master
fails (653 and 245 with the loop, 625 and 180 allowed), an old receiver keeps the young values its
setter stores, and a higher-priority process stops a recursion within 200 turns (interrupts delivered
promptly).
