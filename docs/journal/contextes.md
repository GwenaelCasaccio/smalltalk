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
