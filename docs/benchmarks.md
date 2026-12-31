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
```

It builds `st` (`--no-build` skips it), launches one process per benchmark × implementation × run,
and writes to `target/bench-compare/` (`-o DIR`):

- `results.csv`: one row per iteration (benchmark, implementation, run, iteration, inner
  iterations, microseconds, VM instructions, process seconds, peak RSS in KB);
- `summary.csv`: one row per benchmark × implementation;
- `report.md`: the tables below, with the machine, its load average and the commit.

The default matrix takes about 1.5 minutes at `-n 12`. Keep local runs under about 2 minutes:
select benchmarks with `-b` rather than running everything at high iteration counts.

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
cache. Other languages (CPython, Node, Java, Pharo…) come with step 3 of the epic.

## Benchmarks

`bench/awfy/` holds ports of the [Are We Fast Yet](https://github.com/smarr/are-we-fast-yet)
benchmarks (Marr, Daloze, Mössenböck, DLS 2016) from their SOM versions; licences in
`bench/awfy/LICENSE`. `harness.st` defines `AwfyBenchmark` (`benchmark`, `verifyResult:`,
`innerBenchmarkLoop:`), `AwfyRandom` (AWFY's generator) and `AwfyRun`, which prints one line per
iteration:

```
awfy-iteration AwfyBounce 3 10306 19829124      # name, iteration, microseconds, VM instructions
awfy-done AwfyBounce                           # or awfy-failed when a result does not verify
```

A benchmark that does not verify its result fails the cell (exit status 1, message on stderr).
Every class has the `Awfy` prefix so that no kernel class is replaced. The files are not under
`bench/*.st`, so `bench/run.sh` and the CI ratchet do not see them; they are loaded as scripts
(no kernel regeneration).

Porting rules, from AWFY: the same algorithm in every language, only the core language and the
benchmark's own small classes; differences from SOM are noted in the file (SOM's
`Array new: n withAll: aBlock` evaluates the block per element and is written as a loop; SOM's
`//` on floats is `/`; `downTo:do:` is `to:by:do:` with -1; the literal array of Permute is copied
because literals are frozen here).

To add a benchmark: write `bench/awfy/NAME.st` with an `AwfyNAME` subclass of `AwfyBenchmark`,
then add it to `BENCHMARKS` in `compare.py` with an inner iteration count that makes one
iteration last tens of milliseconds in `st-interp`.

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
