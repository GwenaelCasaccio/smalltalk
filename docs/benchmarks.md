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
```

`-b` takes benchmark names and groups: `awfy` (the default: every AWFY benchmark but Havlak),
`micro` and `system`. `--startup N` measures start-up instead (below).

It builds `st` (`--no-build` skips it), launches one process per benchmark × implementation × run,
and writes to `target/bench-compare/` (`-o DIR`):

- `results.csv`: one row per iteration (benchmark, implementation, run, iteration, inner
  iterations, microseconds, VM instructions, process seconds, peak RSS in KB);
- `summary.csv`: one row per benchmark × implementation;
- `report.md`: the tables below, with the machine, its load average and the commit.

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

Every run sets `ST_NO_WARMUP=1` (the image without the native display caches, as `bench/run.sh`).
Before the matrix, one uncounted launch per implementation fills the image cache and the native code
cache. Other languages come with step 3 of the epic; Pharo is the first one and the reference of
the cross-language table.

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
portable Smalltalk (no pragma, no kernel-specific selector) so that Pharo can run it in step 3.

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

The dev machine is often loaded by other work. Record the load average (the report header does),
prefer several runs, and trust the VM instruction counts when the wall times disagree.
