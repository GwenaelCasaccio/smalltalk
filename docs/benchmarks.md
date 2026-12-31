# Benchmarks against other configurations and languages

How fast is our Smalltalk, with the bytecode interpreter alone, with the method JIT, and with the
adaptive optimizer, and how does it compare with other implementations? This guide covers the
cross-configuration driver `bench/compare.py` and the Are We Fast Yet suite in `bench/awfy/`.
Decisions, measurements and leads are in [journal/benchmarks.md](journal/benchmarks.md).

The other benchmark tools are different: `bench/run.sh` and `bench/check.sh` count deterministic
VM instructions for the CI ratchet (`bench/baseline.txt`); `bench/interp.sh` splits the interpreter
cost by category; `bench/cycles.sh` and `bench/native.sh` use `perf`. `compare.py` measures **wall
time**, which is what other languages can be compared on, and records the VM instruction count
beside it.

## Running

```sh
./bench/compare.py --list                       # benchmarks and implementations
./bench/compare.py                              # every benchmark, st-interp, st-jit, st-opt, 20 iterations
./bench/compare.py -b bounce,sieve -i st-interp,st-jit1 -n 30 -r 3
./bench/compare.py --cpus 2,4                   # pin with taskset (also $BENCH_CPUS)
./bench/compare.py -b micro -n 4                # the mechanism micro-benchmarks (ns per operation)
./bench/compare.py --st OTHER/target/release/st -o target/after --baseline target/before
                                                # another build, compared with an earlier run
./bench/pharo-setup.sh                          # once: Pharo and AWFY's Smalltalk code into target/
./bench/compare.py -i pharo,st-interp,st-jit,st-opt   # against Pharo (the reference when present)
./bench/compare.py -b richards,sheet -r 3 --perf --jit-stats
                                                # interleaved runs, hardware counters, JIT work
```

`-b` takes benchmark names and groups: `awfy` (the default: every AWFY benchmark but Havlak),
`micro` and `system`. `--startup N` measures start-up instead (below).

It builds `st` (`--no-build` skips it), launches one process per benchmark × implementation × run,
and writes to `target/bench-compare/` (`-o DIR`):

- `results.csv`: one row per iteration (benchmark, implementation, run, iteration, inner
  iterations, microseconds, VM instructions, process seconds, peak RSS in KB, load average
  before and after the process);
- `summary.csv`: one row per benchmark × implementation;
- `results.json`: the machine, the arguments, and per cell the summary and every run (iterations,
  harness counters, perf counters), for other tools;
- `report.md`: the tables below, with the machine, its load average and the commit;
- `ratios.svg` (steady time / reference, log scale) and `warmup.svg` (iteration time / steady
  time per benchmark): plain SVG, no dependency.

The default matrix (13 benchmarks, three configurations) takes about 6 minutes at `-n 6`. Keep
local runs under about 2 minutes: select benchmarks with `-b` rather than running everything at high iteration counts.

## Implementations

| name | `st` options | what it measures |
|---|---|---|
| `st-vm-interp` | `--no-jit --st-jit 0 --st-opt 0` | nothing compiled: the Rust VM interprets the bytecode interpreter (slow) |
| `st-interp` | `--st-jit 0 --st-opt 0` | the bytecode interpreter, itself compiled by the VM's Cranelift JIT |
| `st-jit` | `--st-opt 0` | method JIT at its default threshold (10 000 entries), no optimizer |
| `st-jit1` | `--st-jit 1 --st-opt 0` | method JIT at threshold 1: nearly every method translated at its first entry |
| `st-opt` | (none) | the binary's defaults: method JIT and adaptive optimizer |
| `st-opt1` | `--st-jit 1 --st-opt 1` | method JIT and optimizer at threshold 1 |
| `st-jit-cold` | `--st-opt 0`, `ST_NO_NATIVE_CACHE=1` | `st-jit` without the native code cache of VM regions |
| `pharo` | `bench/pharo-setup.sh` | Pharo 12 on OpenSmalltalk-VM (Cog JIT): AWFY's own Smalltalk code, and our micro-benchmarks |

Every run sets `ST_NO_WARMUP=1` (the image without the native display caches, as `bench/run.sh`).
Before the matrix, one uncounted launch per implementation fills the image cache and the native code
cache.

**Pharo** is the first other language and the reference of the cross-language table: when `pharo`
is among the implementations, ratios divide by it (`--ref` overrides). `bench/pharo-setup.sh`
downloads into `target/pharo/` a headless Pharo 12 VM and image for Linux x86_64 (checked against
pinned SHA-256 sums; files.pharo.org's "stable" archives move, so the script stops when a sum
changes) and AWFY at the pinned commit into `target/awfy-src/`, then builds
`target/pharo/awfy/AWFY_Pharo.image` with AWFY's own `build-image-pharo.st` (its SomLoader loads
the SOM sources). Nothing of it is committed.

- AWFY benchmarks run AWFY's code with AWFY's harness (`run.st NAME ITERATIONS INNER`), with the
  same iteration and inner-iteration counts as ours, so the work per iteration is the same.
- Micro-benchmarks run our `bench/micro/micro.st`, translated by `bench/pharo_fileout.py` (bracket
  class syntax to a chunk-format script) and timed by a runner that prints our harness's lines.
- System workloads exist only for us; their tables stay relative to the first `st` configuration.
  Pharo has no VM instruction count: its cells show "—".

## Benchmarks

`bench/awfy/` holds ports of the [Are We Fast Yet](https://github.com/smarr/are-we-fast-yet)
benchmarks (Marr, Daloze, Mössenböck, DLS 2016) from their SOM versions at commit `18be3568`: the
nine micro benchmarks (Bounce, List, Mandelbrot, NBody, Permute, Queens, Sieve, Storage, Towers)
and the five macro benchmarks (CD, DeltaBlue, Havlak, Json, Richards). Licences in
`bench/awfy/LICENSE`: AWFY's MIT, and the notices of the sources AWFY derives from (Wolczko for
Richards and DeltaBlue, Benchmarks Game BSD for Mandelbrot and NBody, CDx BSD for CD, Apache 2.0
for Havlak, minimal-json MIT for Json). `harness.st` defines `AwfyBenchmark` (`benchmark`,
`verifyResult:`, `innerBenchmarkLoop:`), `AwfyRandom` (AWFY's generator) and `AwfyRun`, which
prints one line per iteration:

```
awfy-iteration AwfyBounce 3 10306 19829124      # name, iteration, microseconds, VM instructions
awfy-done AwfyBounce                           # or awfy-failed when a result does not verify
```

`core.st` is AWFY's small collection library (`AwfyVector`, `AwfyDictionary`,
`AwfyIdentityDictionary`, `AwfySet`, `AwfyIdentitySet`): AWFY's rule is that the macro benchmarks
use it and not the language's own collections, so that they measure the language. The driver loads
`harness.st`, `core.st`, then the benchmark.

A benchmark that does not verify its result fails the cell (exit status 1, message on stderr).
Every class has the `Awfy` prefix so that no kernel class is replaced. The files are not under
`bench/*.st`, so `bench/run.sh` and the CI ratchet do not see them; they are loaded as scripts
(no kernel regeneration).

For Mandelbrot, NBody, CD, DeltaBlue and Havlak the inner-iteration count is a problem size (image
size, steps, aircraft, constraints, dummy loops); Mandelbrot, NBody, CD and Havlak verify only the
sizes listed in their files. Their times are per iteration. **Havlak is heavy** (about a minute per
iteration in `st-interp`, 30 to 55 billion VM instructions): it is not in the default matrix, runs
only when named (`-b havlak`), with at most 3 iterations per process and a 600 s timeout.

Porting rules, from AWFY: the same algorithm in every language, only the core language and the
benchmark's own small classes; differences from SOM are noted in the file (SOM's
`Array new: n withAll: aBlock` evaluates the block per element and is written as a loop; SOM's
`//` on floats is `/`; `downTo:do:` is `to:by:do:` with -1; the literal array of Permute is copied
because literals are frozen here; SOM's one-character strings are Characters in Json; SOM's
`customHash` is `hash`; the red-black tree of CD answers its old value through an `Association`
instead of SOM's `InsertResult`). SOM's forms are kept where they are slow here (`ifNil:ifNotNil:`
is a real send in our compiler).

To add a benchmark: write `bench/awfy/NAME.st` with an `AwfyNAME` subclass of `AwfyBenchmark`,
then add it to `BENCHMARKS` in `compare.py` with an inner iteration count that makes one
iteration last tens of milliseconds in `st-interp`.

## Mechanism micro-benchmarks

`bench/micro/micro.st` (step 4 of the epic) holds 44 micro-benchmarks in the same harness, each
isolating one mechanism: sends by number of receiver classes (`send-mono`, `send-poly2`,
`send-poly4`, `send-mega16`), sends to `self` and `super`, `perform:`, `doesNotUnderstand:`;
blocks (`value`, `value:value:`, creation of a closure, a block writing an outer temporary,
non-local return, `ensure:`, `on:do:` without and with a signal); allocation (small objects,
arrays, `shallowCopy`, survivors of young collections, 32 KB arrays); arithmetic (SmallInteger,
bit operations, overflow to LargeInteger and back, floats, float comparison, mixed integer and
float); collections (`Array at:put:`, `OrderedCollection` as a queue, `Dictionary` with symbol,
integer and string keys, `Set`, `inject:into:`, `do:`/`collect:`/`select:`); strings
(concatenation, `WriteStream`, `printString`, `asSymbol`, comparison); and the nil tests
(`ifNil:ifNotNil:`, a real send in our compiler, against `isNil ifTrue:` and the inlined
`== nil ifTrue:`). `loop` is the empty loop of the same shape: subtract it by eye.

A micro-benchmark answers `ops`, its operations per inner iteration (10 000, or 1 000 for the
expensive ones); the harness prints it (`awfy-ops NAME N`) and the report gives **ns and VM
instructions per operation**, with a 5-inner-iteration default (`MICRO_INNER`). The source is
portable Smalltalk (no pragma, no kernel-specific selector), and Pharo runs the same source.

**Before and after a change** (for example the float fast path, which `float-arith`,
`float-compare`, `float-mixed`, `mandelbrot`, `nbody` and `cd` measure): run the old build into
one directory, the new into another with `--baseline`:

```sh
./bench/compare.py --st ../master/target/release/st -b micro,mandelbrot,nbody,cd -o target/before
./bench/compare.py -b micro,mandelbrot,nbody,cd -o target/after --baseline target/before
```

The report then has a table of time and instruction ratios per benchmark and implementation (the
instruction ratio is exact; the time ratio needs a quiet machine or several runs).

## System workloads, warm-up and start-up

`-b system` (step 5) runs whole-system workloads in wall time: the `Eval` of an existing
`bench/NAME.st` (whose VM instructions `bench/run.sh` already counts for the CI ratchet) becomes the
`#benchmark` method of a generated AWFY benchmark, so one iteration is one execution of that Eval:
`stcompile` (the Smalltalk compiler), `compile` (`Behavior>>compile:`), `desktop` (a cell desktop
with editors), `windowmove` (native GUI on a simulated display), `dbtree` and `dbcodec` (object
database), `grammar` (PEG parser), `sheet` (spreadsheet recalculation). What precedes the last `Eval`
(class definitions, earlier `Eval`s) is loaded once.

**Warm-up.** Every report has a warm-up table: the time of iterations 1, 2, 3, 4, 5, 7, 10, 15…
divided by the steady time (1.00: steady state reached). Run with enough iterations (`-n 15` or
more) to see the JIT and the optimizer settle.

**Start-up.** `./bench/compare.py --startup 3 -i st-interp,st-jit,st-opt` launches `st` on a
one-line script and reports the median and minimum wall time per implementation and scenario:
`warm` (image and native code cache written by an earlier launch: the usual start),
`no-native-cache` (`ST_NO_NATIVE_CACHE=1`), `cold-image` (empty image directory: the kernel object
is loaded and the image written) and `after-warm` (a directory prepared by `st --warm`, whose own
duration is reported too). Images go to private directories under the output directory
(`ST_IMAGE_DIR`), never `~/.st/images`, and are removed afterwards; `ST_NO_WARMUP` is not set (the
start a user gets). Output: `startup.md`, `startup.csv`. About 1 minute per implementation.

## Reading the report

- **steady**: median of the second half of the iterations, per inner iteration (per image for
  Mandelbrot), in ms. **min**: the fastest iteration of the second half. **first**: the first
  iteration (warm-up: JIT and optimizer work, cold caches).
- **spread**: interquartile range / median of the steady iterations. Above about 20 %, the machine
  was busy: rerun with more runs (`-r`), or compare minima.
- **Minstr**: VM instructions per inner iteration (steady median). It is deterministic for a given
  configuration and does not depend on load, so it is the reliable number on a busy machine. The
  Cranelift JIT of the VM does not change it; the method JIT and the optimizer do (a translated
  method executes fewer VM instructions), and their own translation work is counted when it
  happens.
- **start-up**: process time outside the iterations (VM start, image, loading the files, exit).
- **RSS**: peak resident memory of the process, from `/usr/bin/time`.
- The ratios divide by the reference implementation (`--ref`, default the first one); the last
  row is their geometric mean.

## Noise protocol

The dev machine is often loaded by other work (load average 6 to 14 on 16 threads while this
suite was written). The driver therefore:

- **interleaves** the runs: with `-r N`, run 1 of every implementation, then run 2 of every
  implementation…, so that a change of load hits all implementations of a benchmark alike (a
  burst of load during one implementation's runs was the main error of sequential runs);
- records the **load average** before and after each process, flags a cell above
  `BENCH_LOAD_WARN` × hardware threads (0.5 by default) as `BUSY` on the console, and counts the
  busy cells in the report's Noise section;
- reports **repeat**, the difference between the steady medians of the runs of a cell divided by
  their median (with `-r` ≥ 2);
- keeps the **VM instruction counts** as the arbiter: they do not depend on load, so when times
  and instructions disagree, trust the instructions, and compare times only as ratios between
  implementations measured interleaved in the same invocation.

Measured (journal, step 6): between two invocations an hour apart the absolute times moved by up
to 30 %, the ratios between implementations by up to 0.1, the instruction counts not at all.

**Counters.** The harness prints, before the first iteration and after each one, the method JIT's
translations and refusals, the optimizer's versions made and refused or failed, the VM code
added, minor collections and old-space marking cycles (`awfy-stats`, outside the timed region).
The report gives them for the first iteration and per steady iteration. `--jit-stats` sets
`VM_JIT_STATS=1` and reports the VM's Cranelift JIT for the whole process: regions, VM
instructions compiled, failures, flushes, compile time. `--perf` wraps each process in
`perf stat -x,` (cycles, instructions, branch misses, cache misses; on hybrid CPUs the core and
atom counts are summed; whole process, start-up included). It needs
`kernel.perf_event_paranoid` ≤ 2 for user-space counting.

## Continuous measurement

**Deterministic ratchet.** `./bench/compare.py --ratchet` runs the 13 AWFY benchmarks (not
Havlak) in `st-interp` and `st-jit1`, two iterations per process, and compares their VM
instruction counts with `bench/awfy-baseline.txt` (39 keys: `NAME/st-interp` and `NAME/st-jit1`,
the second iteration; `NAME/st-jit1/first`, the first iteration with its translation work). A key
above its reference by more than `BENCH_THRESHOLD` % (3) fails; `--update` rewrites the file after
an intended change. One uncounted launch per configuration writes a private image first (the
counts depend on the image, not on load or machine), then the processes run in parallel (`-j`,
one per thread). It is a step of the CI job `bench`, after `bench/check.sh`: about 20 to 30 s on
the dev machine, two cold images included. The step is informational and never blocks a PR
(`continue-on-error`): a key above its reference shows as a failed step and in the job summary,
while the job and the CI verdict stay green; `bench/check.sh` remains the blocking ratchet.

**Weekly workflow.** `.github/workflows/benchmarks.yml` (Saturday 03:00 UTC, and by hand with the
iteration and run counts as inputs) runs four jobs on `ubuntu-latest`, outside the CI verdict:
`awfy` (Pharo, `st-interp`, `st-jit`, `st-opt`, with `--jit-stats`), `micro` (the same four),
`system` (ours) and `startup`. Pharo comes from `bench/pharo-setup.sh` (pinned SHA-256; the
archives and AWFY's checkout are cached, keyed on the script). Each job uploads its
`target/bench-compare/` (`report.md`, `results.json`, CSV, SVG charts) as the artifact
`bench-compare-SUITE` (kept 90 days) and appends the report to the job page. Shared runners are
noisy and change from week to week: read the weekly numbers as trends and as ratios between
implementations of the same job, and use the dev machine protocol above and the instruction
counts for decisions.

## Profiling a gap

How step 8 found where the time goes (journal, "Step 8"), with a private warm image directory
(`ST_IMAGE_DIR=dir`, run once first: a cold image costs 10 s to minutes and skews the first run):

- `st --st-jit 1 --st-opt 0 --profile-evals FILES.st`: VM instructions per runtime function
  during the `Eval`s (sends, activations, returns, primitives, the method JIT's added code). Exact;
  compare `--st-jit 0` and `--st-jit 1` to see what the method JIT removes.
- `st --st-jit 0 --st-opt 0 --opstats FILES.st`: bytecodes and pairs executed.
- `LispEnvironment runtime swapGlobal: 'stjit-dump' with: 1` in an `Eval`: the LIR of each
  translation on standard output.
- `VM_JIT_DUMP=1 VM_JIT_SYNC=1 ST_NO_NATIVE_CACHE=1`: Cranelift IR of every VM region;
  `VM_JIT_STATS=1`: regions, exits to the interpreter by instruction, helper steps.
- `perf stat -x, -e instructions,cycles` on a run of N operations minus an empty run: machine
  instructions and cycles per VM instruction (the script prints its VM instruction count with
  `Fs sys: 74 a: '' b: nil`); `perf record` then `perf report --sort dso,sym`: share of native
  code (`[JIT]`), Rust helpers and start-up.

## Results (epic #654, 2026-12-31)

Machine: i7-1260P (4 performance and 8 efficiency cores, 16 threads), Linux, shared and loaded
(load average 5 to 20 during the runs). Pharo 12.0 on OpenSmalltalk-VM 10.3.13 (Cog JIT,
`StackToRegisterMappingCogit`). Ratios come from interleaved runs of one invocation; VM instruction
counts are exact. Details, every table and the method: [journal/benchmarks.md](journal/benchmarks.md).

**Cross-language, AWFY** (step 3, `-n 10 -r 2`, the 13 benchmarks in one invocation; steady time
divided by Pharo's, lower is faster):

| benchmark | Pharo (ms) | `st-interp` | `st-jit` | `st-opt` |
|---|---:|---:|---:|---:|
| Bounce | 0.15 | 86× | 58× | 69× |
| List | 0.28 | 73× | 58× | 36× |
| Permute | 0.42 | 76× | 34× | 29× |
| Queens | 0.15 | 97× | 44× | 53× |
| Sieve | 0.12 | 71× | 20× | 12× |
| Storage | 0.40 | 133× | 36× | 36× |
| Towers | 0.27 | 157× | 102× | 109× |
| Mandelbrot | 3.99 | 85× | 61× | 62× |
| NBody | 2.48 | 100× | 54× | 72× |
| Richards | 6.70 | 74× | 65× | 80× |
| DeltaBlue | 0.59 | 143× | 76× | 119× |
| Json | 14.61 | 50× | 34× | 43× |
| CD | 6.32 | 133× | 76× | 99× |
| **geometric mean** | 1× | **93×** | **51×** | **54×** |

A second invocation on step 8's commit (`-n 6` for the seven micro benchmarks with no busy
cell, `-n 5` for the six others on a busy machine, too few iterations for the method JIT to
settle on Richards and DeltaBlue) gives 106×, 43× and 36× for the first group and 63×, 76× and
59× for the second: **with the method JIT we are about 50 times slower than Pharo (36× to 76×
depending on the batch and the benchmark mix), about 60 to 100 times with the interpreter alone.** Chart of that run:
[benchmarks/awfy-ratios-2026-12-31.svg](benchmarks/awfy-ratios-2026-12-31.svg).

**Our configurations, VM instructions per AWFY iteration** (exact, `bench/awfy-baseline.txt`):
the method JIT at threshold 1 removes 1.2 to 4.3 times the instructions of the interpreter
(Sieve 167.7 → 39.3 million, Permute 226 → 106, Richards 899 → 645, CD 204 → 175, Mandelbrot
546 → 387). In wall time (step 6, interleaved) `st-jit` is 0.79 to 0.84 times `st-interp` on the
macro benchmarks and `st-opt` 0.76 to 0.77.

**Mechanisms** (step 3, ns per operation under `st-jit`, ratio to Pharo): closest — `alloc-large`
0.67×, `print-string` 4.4×, `int-arith` 4.6×, `send-mega16` 5×, `as-symbol` 6×, `nlr` 6.6×,
`dict-string` 7×, `signal` 9×; furthest — `ifnil` 790×, `on-do` 417×, `float-mixed` 327×,
`inject` 287×, `send-self` 214×, `alloc-array` 193×, `block-value` 156×, `ensure` 136×; the empty
loop turn 15×. Geometric mean over 44: `st-interp` 73×, `st-jit` 34×, `st-opt` 35×.

**System workloads** (step 6, interleaved, ratio to `st-interp`): `st-jit` 0.82 to 1.12 (geometric
mean 0.93), `st-opt` 0.93 to 1.05 (0.99) in wall time, for 0.70 to 0.75 times the VM instructions.

**Start-up and memory**: 0.3 to 0.6 s for `st` on a one-line script with a warm image (Pharo
0.1 s); 6 to 15 s with an empty image directory; peak RSS 186 MB for a one-line script and 190 to
430 MB on the benchmarks (Pharo 69 MB).

**Where the gap comes from** (step 8, per layer; journal for the numbers):
1. **Calls**: a send, an activation (a heap context) and a return cost 550 to 600 VM
   instructions, the same in the interpreter and the method JIT: 40 to 55 % of the VM instructions
   of system code, and the whole cost of `ensure:`, `on:do:`, blocks and `inject:into:`.
2. **Two interpretive layers**: the bytecode interpreter spends 36 to 38 VM instructions per
   bytecode, the method JIT about 4.3; Cranelift runs 7.5 to 11 machine instructions (1.8 to 2.9
   cycles) per VM instruction. The empty loop turn is about 6 400 machine instructions in the
   interpreter, 490 under the method JIT, about 25 in Pharo.
3. **The compiler** does not inline `ifNil:` and `isNil` (List −34 %, Richards −15 % when
   rewritten).
4. **The method JIT reaches system code late** (10 000-entry threshold) and its code has a lower IPC.
5. **Start-up hashes about 125 MB** (the executable two or three times, the image) with SHA-256.

**Follow-up issues** (ranked by expected gain / cost; none implemented in this epic):

| issue | lead | expected gain | epic |
|---|---|---|---|
| #659 | compiler: inline `ifNil:` family, `isNil`/`notNil` as `== nil` | List −34 %, Richards −15 %, `ifnil` −95 % | #105 |
| #660 | VM JIT: inline `IrqWanted` | about 5 % on loops | #105 |
| #661 | start-up without hashing the executable, image mapped | −0.1 s per start, −36 MB peak | — |
| #662 | allocation: no forwarding activation in `new:`/`new`, `runtime-made-class?` flag | `alloc-array` −40 % | #105 |
| #663 | marker primitives skip the primitive path | `ensure:`, `on:do:` −10 % | #105 |
| #664 | method JIT: cheap call path (inline cache check, block activation, returns) | system code −20 to −30 % VM instructions | with #110 |
| #665 | method JIT: loop temporaries in registers, fewer tag checks | loop turn 65 → about 35 VM instructions | with #489 |
| #666 | VM JIT: native code quality of regions | 1.5 to 2× on all native code | #105 |
| #667 | method JIT threshold: steady state sooner | system workloads settle in 1-3 iterations | #489 |
| #668 | interpreter superinstructions, no JIT hook when off | `run-fast!` −10 to −15 % | #105 |
| #669 | polymorphic inline caches | polymorphic sends −35 % | — |
| #670 | memory: smaller images and resident set | −30 to −50 MB RSS | — |
| #493 (comment) | the optimizer's regressions and rare inlining | — | #69 |

The float fast path (mixed arithmetic, Mandelbrot, NBody, CD) is done separately on branch
`float-fast-path`; measure it with `--baseline` as described above.
