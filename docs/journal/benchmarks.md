# Benchmarks against other configurations and languages

Epic #654: measure the bytecode interpreter, the method JIT and the adaptive optimizer, compare them
with other implementations, and turn the gaps into optimization leads. Steps #644 to #653. Guide:
[docs/benchmarks.md](../benchmarks.md). Index: [README.md](README.md).

## What already existed (survey, 2026-12-31)

- `bench/*.st` + `bench/run.sh` / `bench/check.sh`: deterministic VM instructions per unit during
  the `Eval`s (`--profile-evals`), the CI ratchet `bench/baseline.txt` (3 %). They measure our own
  progress, never wall time, never another language.
- `bench/interp.sh` (interpreter cost by category, epic #105), `bench/cycles.sh` (`perf stat`, the
  interpreter alone), `bench/native.sh` (`perf record` with the JIT perf map), `--opstats`,
  `--profile-callgrind`, the Smalltalk profiler, `bench/realtime/*.st` (one-off wall-time scripts:
  `jitcost`, `optimizer`, `irlowering`, `speculation`…).
- Closed work this epic builds on and must not repeat: interpreter epic #105 (open, #110 left),
  JIT adaptatif #60, optimiseur rentable #69 (open; #493 "optimized versions slower than the JIT
  alone"), optimizer optimizations #413, SSA IR #437 and its passes #467, LIR #455, JIT follow-up
  #480, cheaper IR translation #489 (open), AOT #137 (closed; #138 open), #315 and #427 (JIT slower
  than the interpreter on a parser).
- Knobs: `--st-jit N` / `ST_JIT_THRESHOLD` (method JIT, 10 000 by default, 0 off), `--st-opt N` /
  `ST_OPT_THRESHOLD` (optimizer, 10 000 in the binary, 0 off), `--no-jit` / `VM_JIT=0` (no Cranelift
  JIT of the VM regions), `ST_NO_NATIVE_CACHE=1`, `st --warm`, `VM_JIT_STATS=1`, `ST_NO_WARMUP=1`.
- Nothing compared us with another language. `docs/jit.md` states that the benches "do not measure
  the JIT"; wall-time numbers were scattered in the journals.

## Step 0: decisions (#644)

**Suite.** Three layers:
1. **Are We Fast Yet** (AWFY; Marr, Daloze, Mössenböck, *Cross-Language Compiler Benchmarking: Are
   We Fast Yet?*, DLS 2016), the comparable core: 14 benchmarks written once per language under
   strict rules (same algorithm, core language only, a common small collection library). Micro:
   Bounce, List, Mandelbrot, NBody, Permute, Queens, Sieve, Storage, Towers. Macro: CD, DeltaBlue,
   Havlak, Json, Richards. It exists for SOM, Smalltalk (Pharo/Squeak, by loading the SOM sources),
   Java, JavaScript, Python, Ruby, Lua, Crystal, C++, C#. Steps 1-3.
2. **Mechanism micro-benchmarks** of our own (sends by polymorphism degree, blocks, non-local
   return, `ensure:`, exceptions, allocation, LargeInteger overflow, floats, dictionaries, strings),
   to explain AWFY gaps; portable Smalltalk so Pharo runs the same source. Step 4.
3. **System workloads** from our kernel (compiler, desktop frame, object database, start-up,
   warm-up), ours only except where Pharo has an equivalent. Step 5.

**Licensing.** AWFY is MIT (copyright "2001-2016, see AUTHORS.md"); Mandelbrot also carries the
Computer Language Benchmarks Game revised BSD notice (Brent Fulgham); Richards and DeltaBlue derive
from Mario Wolczko's Smalltalk sources (notice to reproduce in step 2). Decision: our **ports are
vendored** in `bench/awfy/` with `bench/awfy/LICENSE` (the MIT text, AWFY's author list, the BSD
text) and a one-line notice in each file; the **other languages' implementations are fetched** at
the pinned commit `18be3568b637d26f84fb6b2d2aa108436cd7cfb9` into `target/` by a script (step 3),
never vendored.

**Implementations.**
- Ours, as named configurations of `st` (table in the guide): `st-vm-interp`, `st-interp`, `st-jit`,
  `st-jit1`, `st-opt`, `st-opt1`, `st-jit-cold`. The default matrix is `st-interp, st-jit, st-opt`.
  The AOT native cache (`<fingerprint>.native`) is on in every configuration but `st-jit-cold`; one
  uncounted launch fills it.
- Others, by role: **Pharo / Squeak on OpenSmalltalk-VM** (Cog, and Sista when available): same
  language, mature JIT, the most relevant peer; **CPython** and **Ruby** (with and without YJIT):
  interpreter peers; **PyPy**, **LuaJIT**, **Node/V8**, **Java HotSpot**: the optimizing-JIT ceiling;
  **Lua 5.4**: a fast plain interpreter; optionally **C++ -O2** as the native floor.
- On the dev machine (2026-12-31): `python3` 3.14.4, `node` 26.13.1, `java` OpenJDK 17.0.17 are
  installed; Pharo, Squeak, PyPy, Lua, LuaJIT, Ruby, Crystal are not. `perf` and `taskset` are.
- CI: no new machine. A weekly workflow outside the verdict (step 7) installs what the runner image
  or a cached download gives (CPython, Node, Java, LuaJIT, PyPy, Pharo headless from
  get.pharo.org); the deterministic AWFY instruction counts may join the existing `bench` job.

**Metrics.**
- Wall time per iteration, AWFY style (iterations inside one process, `Delay clock` in µs, real time
  outside the test harnesses): steady state = median of the second half, minimum, spread
  (interquartile range / median), first iteration (warm-up and time to first result).
- Process time outside the iterations (start-up), peak RSS (`/usr/bin/time`).
- Ours only: VM instructions per iteration (`Fs sys: 74`), deterministic for a configuration, the
  number to trust on a loaded machine; later (step 6) JIT and optimizer time and counters
  (`VM_JIT_STATS`, translations, optimized versions), hardware counters by `perf stat`, and the
  interpreter categories of `bench/interp.sh`.
- Ratios against a reference implementation, geometric mean over benchmarks: `st-interp` for our
  own table, Node for the cross-language table (step 3).

**Noise protocol.** The dev machine is shared (load average 6 to 12 during step 1 on 16 threads,
i7-1260P with performance and efficiency cores). The report records the load average; cells can be
repeated (`-r`) and pinned (`--cpus`, two cores so the VM JIT thread has its own, as
`bench/cycles.sh` does); minima are shown beside medians; the VM instruction counts are the
tie-breaker. Decisions on optimizations use several runs; CI numbers are for trends only.

**Harness.** `bench/compare.py`, Python standard library only (run with `python3 -I`), one process
per cell, CSV + Markdown under `target/bench-compare/`. Python rather than `sh`+`awk` because of
the statistics and the matrix; no new dependency.

**Rule.** Leads respect the user's rule: no new acceleration primitives; generic mechanisms first
(inline caches, inlining, type feedback, compiler inlining, allocation and GC tuning).

**Open questions for the user.**
- Which languages to install on the dev machine (Pharo is the most useful; then PyPy and LuaJIT),
  and whether the weekly CI workflow may download Pharo and PyPy.
- Running AWFY's own implementations means executing fetched third-party code: an agent was refused
  that by auto mode during step 1; step 3 needs the user's approval (or a permission rule) once.
- The reference for normalization: Node (most common in AWFY papers) or Pharo (same language).

**User decisions (2026-12-31).** Pharo is the first other language and the reference of the
cross-language table; step 3 may download a pinned headless Pharo and AWFY's sources at the pinned
commit into `target/` (never committed) and run AWFY's Smalltalk code with Pharo. Other languages
(PyPy, LuaJIT, AWFY's Python or Node code) are not approved yet. The float fast path lead (below)
is approved and implemented separately (branch `float-fast-path`); `MicroFloat*` (step 4) measure
it.

## Step 1: AWFY micro benchmarks and the driver (#645)

**What.** `bench/awfy/harness.st` and eight of the nine AWFY micro benchmarks (NBody goes with
step 2): Bounce, List, Permute, Queens, Sieve, Storage,
Towers, Mandelbrot, each verifying its result as AWFY does. `bench/compare.py` runs them in our
configurations. Guide `docs/benchmarks.md`.

**Porting notes.** SOM `Array new: n withAll: aBlock` evaluates the block per element (Bounce,
Storage): written as loops. SOM `//` on floats is division: `/`. `downTo:do:` does not exist here:
`to:by:do:` with -1 (inlined by our compiler). `%` and `&`: `\\` and `bitAnd:`; `<<`: `bitShift:`.
Permute mutates its literal array, which is frozen here: `#(…) copy`. `ifNil:ifNotNil:` is kept
as in SOM; it is a real send in our compiler (Pharo inlines it), which is itself a finding.

**First table.** Commit 7bf44c29, i7-1260P, `python3 -I bench/compare.py --no-build -n 16 -r 2 -i st-interp,st-jit,st-opt`
(2 processes × 16 iterations per cell, steady = median of the last 8 of each), **load average 8 to
14 on 16 threads**: the wall times are noisy (spread up to 80 %), the VM instruction counts are
exact. Inner iterations: 5 (Sieve 10, Towers 3); Mandelbrot is one 50 × 50 image per iteration.

Wall time, ms per inner iteration (ratio to `st-interp`):

| benchmark | st-interp | st-jit | st-opt |
|---|---:|---:|---:|
| bounce | 20.5 | 11.0 (0.53×) | 22.6 (1.10×) |
| list | 40.5 | 15.5 (0.38×) | 7.6 (0.19×) |
| permute | 54.5 | 15.4 (0.28×) | 18.8 (0.35×) |
| queens | 50.7 | 13.2 (0.26×) | 14.8 (0.29×) |
| sieve | 8.6 | 1.18 (0.14×) | 1.10 (0.13×) |
| storage | 22.5 | 15.5 (0.69×) | 20.1 (0.89×) |
| towers | 46.4 | 26.7 (0.58×) | 36.2 (0.78×) |
| mandelbrot | 339 | 216 (0.64×) | 178 (0.52×) |
| geometric mean | 1.00× | 0.39× | 0.42× |

VM instructions per inner iteration, millions (deterministic; steady state):

| benchmark | st-interp | st-jit | st-opt | interp / jit | jit / opt |
|---|---:|---:|---:|---:|---:|
| bounce | 22.67 | 12.85 | 11.82 | 1.76 | 1.09 |
| list | 37.95 | 22.22 | 12.23 | 1.71 | 1.82 |
| permute | 45.26 | 21.29 | 12.45 | 2.13 | 1.71 |
| queens | 26.47 | 12.93 | 12.81 | 2.05 | 1.01 |
| sieve | 16.29 | 3.45 | 3.45 | 4.72 | 1.00 |
| storage | 31.08 | 18.59 | 14.77 | 1.67 | 1.26 |
| towers | 68.72 | 46.82 | 40.45 | 1.47 | 1.16 |
| mandelbrot | 545.70 | 386.45 | 386.45 | 1.41 | 1.00 |

Other configurations (same day, load 16, 6 iterations, Sieve and Queens): `st-vm-interp` (no
Cranelift JIT of the VM regions) is 15 to 20 times slower than `st-interp` (Sieve 411 ms, Queens
805 ms per inner iteration), with the same instruction counts. Start-up outside the iterations is
0.3 to 0.9 s; peak RSS 190 to 280 MB in every configuration.

**First observations** (to be checked in steps 6 and 8, not conclusions):
- **The interpreter runs about 0.5 to 1.9 billion VM instructions per second** (instructions / wall
  time above) and spends 16 to 70 million VM instructions on one AWFY iteration; one call of
  `benchFib` (a comparison, three arithmetic operations, two sends) costs 2 066 VM instructions
  (`bench/baseline.txt`). Where those instructions go (dispatch, sends, activation, returns, GC)
  is for step 8 (`bench/interp.sh`).
- **The method JIT gains 1.4 to 4.7× in instructions and 1.4 to 7× in time**, much less than a
  mature JIT gains over its interpreter: translated methods become VM instructions
  (LIR) that the VM's region JIT compiles again, and they keep the interpreter's heap contexts, so
  sends and returns stay expensive. Sieve (an inlined loop with
  `at:put:`) gains most, Towers and Mandelbrot least.
- **The optimizer does not pay in wall time on half of them.** It removes instructions on List,
  Permute, Storage, Towers (1.2 to 1.8×), nothing on Sieve, Queens, Mandelbrot, and yet Bounce,
  Storage and Towers are *slower* in wall time with it than with the JIT alone, with fewer VM
  instructions: the VM instruction count is not a proxy for time in optimized code (newly added
  code waiting for the Cranelift JIT of its regions, deoptimization, or code shape). Same family as
  #493; to explain in step 8.
- **At threshold 1 the optimizer's own work dwarfs the benchmark**: Bounce under `st-opt1` spends
  1.2 to 2.3 billion VM instructions in each of its first four iterations (63 million under
  `st-jit1`) before settling at 41 million; Queens' first iteration takes 956 ms (35 ms under
  `st-jit1`).
- **Floats are slow**: a SmallFloat64 arithmetic send costs about three times a SmallInteger one in
  the interpreter (3 float operations and a loop turn: 2 405 VM instructions, 786 for integers; a
  float comparison 1 073), because `SEND_ARITH`'s fast path (`arith-fast`) handles SmallIntegers
  only and floats go through a full send and primitive. Mandelbrot gains least from the JIT and
  nothing from the optimizer. A lead that must respect the rule against acceleration primitives
  (extending an existing sealed fast path is a decision for the user).
- **`ifNil:` / `ifNotNil:` / `isNil` are real sends** in our compiler (Pharo inlines them):
  List and Towers recurse through `ifNil:ifNotNil:` with blocks.
- The first iteration is often slower under the JIT than in the interpreter (Queens 86 ms vs
  39 ms, Storage 31 vs 22): translation work in the timed region; the default threshold (10 000)
  delays the gain on short programs.

**Not done in step 1.** Other languages (step 3; running fetched AWFY code was refused to the
agent by auto mode), NBody and the macro benchmarks (step 2), several runs on a quiet machine.

## Step 2: AWFY macro benchmarks and NBody on AWFY's core library (#646)

**What.** `bench/awfy/core.st`: AWFY's SOM core library (`Vector`, `Dictionary` with its
`DictEntry` chains and power-of-two resizing, `IdentityDictionary`, `Set` and `IdentitySet` on a
`Vector`) as `Awfy*` classes. The five macro benchmarks and NBody on it: `richards.st`,
`deltablue.st`, `json.st`, `cd.st` (with its red-black tree), `havlak.st`, `nbody.st`. All
fourteen AWFY benchmarks are in `bench/compare.py`; Havlak is marked heavy (only with `-b`, at
most 3 iterations, 600 s timeout). `bench/awfy/LICENSE` gained the notices of the sources AWFY
derives from, copied from the SOM files and AWFY's `LICENSE.md` at the pinned commit: Wolczko
(Richards, DeltaBlue), Benchmarks Game BSD (NBody), CDx BSD (CD), Apache 2.0 (Havlak),
minimal-json MIT (Json).

**How they were written.** First from the published algorithms (AWFY's Java versions), with
expected values checked against independent CPython re-implementations written for the purpose
(NBody energies, CD collision counts, Havlak loop counts: they reproduce AWFY's numbers exactly).
Once the user approved fetching AWFY's sources (step 3), each port was compared with the SOM
original at `18be3568` and aligned: `Vector new` allocates its storage at the first store (it had
50 slots eagerly), Json uses AWFY's real `RapBenchmarkMinified` document (25 820 characters; a
generated stand-in had been used) and its length-based name hash, Havlak's non-back predecessors
are a `Set` (equality) and block types are symbols, NBody verifies SOM's 13 sizes (plus 2000,
5000, 10000 computed by CPython). Remaining differences are listed in the guide.

**Verification.** All 14 benchmarks verify in `st-interp`, `st-jit`, `st-opt` and `st-opt1`
(`compare.py -n 2`; Havlak by hand, one iteration each), and under `ST_GC_VERIFY=1` (one
iteration, short sizes: Mandelbrot 30, NBody 1, DeltaBlue 20, CD 2, the others their default;
Havlak 1).

**Table.** Commit f958e4b3 + this step, `compare.py --no-build -n 6 -i st-interp,st-jit,st-opt`,
load average 11 to 13 on 16 threads: wall times are very noisy (spread up to 66 %), the
instruction counts exact. Per iteration: NBody 1000 steps, Richards one run, DeltaBlue 50
constraints, Json one parse, CD 2 aircraft over 200 frames, Havlak 1 (one iteration, separately).

| benchmark | st-interp ms | st-jit ms | st-opt ms | st-interp Minstr | st-jit Minstr | st-opt Minstr |
|---|---:|---:|---:|---:|---:|---:|
| nbody | 542 | 364 | 238 | 327.8 | 208.9 | 210.2 |
| richards | 842 | 1 201 | 1 027 | 877.8 | 643.7 | 690.2 |
| deltablue | 72 | 83 | 46 | 52.3 | 44.8 | 45.3 |
| json | 336 | 490 | 528 | 287.6 | 212.9 | 197.5 |
| cd | 345 | 447 | 272 | 204.6 | 188.9 | 192.5 |
| havlak | 93 600 | 54 400 to 71 500 | (78 400 under ST_GC_VERIFY) | 55 154 | 37 484 | 33 836 |

**Surprises.**
- **On the macro benchmarks the method JIT removes few VM instructions (1.1 to 1.4×) and is often
  slower in wall time than the interpreter** (Richards, Json, CD, DeltaBlue), the same family as
  step 1's Bounce and Storage under the optimizer. Fewer VM instructions and more time means the
  translated code is more expensive per VM instruction than the interpreter's own code: newly
  added code waiting for (or never getting) the Cranelift compilation of its region, or code
  shape. This is now the first thing to explain in step 6 (JIT statistics) and step 8.
- **The optimizer at threshold 1 is ruinous on first iterations**: the first iteration of NBody
  takes 23 s under `st-opt1` (0.4 s in `st-interp`), Json 11.7 s, CD 10 s, Mandelbrot 14 s; at
  `-n 2` the micro benchmarks run 30 to 100 times slower than `st-interp` in their second
  iteration too (Bounce 1.6 s per iteration, List 4.1 s), so the cost is not only warm-up.
- **The interpreter is about 45 times slower than CPython on Havlak**: our CPython re-implementation
  (same algorithm, plain lists and dicts instead of the AWFY library, so only indicative) runs the
  whole benchmark in 1.2 s; `st-interp` needs 94 s and 55 billion VM instructions (a send and its
  method cost several hundred VM instructions in the interpreter, see step 4). Nothing pathological: the cost is
  linear in the graph size (100 million VM instructions per 524-node loop search) and spread over
  allocation, dictionary lookups and sends.
- **CD is float- and allocation-bound**: a profile of `st-interp` puts 28 % of self time in
  `isInVoxel:motion:` (about 40 float operations, 18 000 VM instructions per call) and most of the
  rest in `Float` arithmetic sends and `Vector2D` allocation (`Class>>new` about 870 VM
  instructions per call). The float fast path will show here.
- The Profiler (`Profiler spyOn:`) does not finish on Havlak's loop search (deep recursion of
  `doDFS:`): its sampling walks the whole stack; not investigated.

## Step 4: mechanism micro-benchmarks (#648)

**What.** `bench/micro/micro.st`: 44 micro-benchmarks (`MicroBenchmark` subclasses, AWFY harness
form, portable Smalltalk) isolating sends by receiver-class count, `self`/`super` sends,
`perform:`, `doesNotUnderstand:`, blocks, non-local return, `ensure:`, `on:do:` with and without a
signal, allocation (small, arrays, `shallowCopy`, survivors, 32 KB), SmallInteger, bit operations,
LargeInteger overflow, floats (`float-arith`, `float-compare`, `float-mixed`: they measure the
float fast path being done on branch `float-fast-path`), collections, strings and the three ways
of testing nil. Each verifies a checksum. `bench/compare.py`: groups for `-b` (`awfy`, `micro`),
`awfy-ops` printed by the harness so that the report gives ns and VM instructions per operation,
`--st PATH` (run another build) and `--baseline DIR` (time and instruction ratios against an
earlier run's `summary.csv`), for before/after comparisons.

**Table.** Commit b02a3a32 + this step, `compare.py --no-build -n 4 -b micro -i
st-interp,st-jit,st-opt`, load average 8 to 13 on 16 threads: the times are only indicative (the
`loop` row went from 210 to 579 ns between two runs of the same build), the instructions exact.
Steady state, per operation, the loop turn included.

| mechanism | st-interp ns | st-jit ns | st-opt ns | st-interp instr | st-jit instr | st-opt instr | interp / jit instr |
|---|---:|---:|---:|---:|---:|---:|---:|
| loop | 579 | 57 | 57 | 576 | 71 | 71 | 8.13 |
| send-mono | 499 | 307 | 323 | 862 | 373 | 373 | 2.31 |
| send-poly2 | 1 252 | 580 | 698 | 1 271 | 608 | 764 | 2.09 |
| send-poly4 | 1 468 | 420 | 579 | 1 271 | 608 | 796 | 2.09 |
| send-mega16 | 808 | 529 | 970 | 1 271 | 608 | 708 | 2.09 |
| send-self | 2 162 | 1 066 | 860 | 1 681 | 1 101 | 931 | 1.53 |
| send-super | 1 102 | 1 264 | 875 | 1 687 | 1 095 | 1 131 | 1.54 |
| perform | 1 334 | 318 | 403 | 1 112 | 522 | 522 | 2.13 |
| dnu | 6 661 | 3 667 | 5 153 | 2 092 | 1 583 | 1 732 | 1.32 |
| block-value | 866 | 540 | 757 | 1 377 | 904 | 940 | 1.52 |
| block-value2 | 1 103 | 587 | 651 | 1 550 | 925 | 961 | 1.68 |
| block-create | 1 477 | 1 138 | 876 | 1 696 | 1 079 | 1 115 | 1.57 |
| block-outer-write | 946 | 592 | 736 | 1 535 | 925 | 961 | 1.66 |
| nlr | 2 028 | 1 865 | 511 | 2 927 | 2 400 | 848 | 1.22 |
| ensure | 3 204 | 3 069 | 2 507 | 4 234 | 3 009 | 3 117 | 1.41 |
| on-do | 3 955 | 2 361 | 3 094 | 4 195 | 2 926 | 3 034 | 1.43 |
| signal | 31 934 | 28 353 | 25 541 | 41 426 | 23 894 | 24 474 | 1.73 |
| alloc-small | 4 266 | 1 922 | 6 390 | 3 186 | 2 267 | 2 341 | 1.41 |
| alloc-array | 6 731 | 2 349 | 2 070 | 2 364 | 1 520 | 1 557 | 1.56 |
| shallow-copy | 5 932 | 4 001 | 1 643 | 1 757 | 974 | 974 | 1.80 |
| alloc-survivor | 5 280 | 4 331 | 4 761 | 4 273 | 2 670 | 2 745 | 1.60 |
| alloc-large | 5 384 | 14 376 | 10 195 | 2 462 | 2 429 | 2 468 | 1.01 |
| int-arith | 683 | 99 | 90 | 889 | 154 | 154 | 5.78 |
| bit-ops | 1 969 | 419 | 403 | 2 926 | 642 | 642 | 4.56 |
| large-int | 11 458 | 12 285 | 33 406 | 13 424 | 10 965 | 25 923 | 1.22 |
| float-arith | 3 892 | 1 065 | 1 088 | 1 762 | 1 022 | 1 022 | 1.72 |
| float-compare | 1 132 | 398 | 657 | 1 249 | 524 | 524 | 2.38 |
| float-mixed | 24 032 | 6 956 | 14 090 | 12 164 | 8 558 | 6 507 | 1.42 |
| array-at-put | 1 731 | 302 | 432 | 1 875 | 506 | 506 | 3.71 |
| ordered-coll | 4 109 | 2 902 | 2 058 | 5 727 | 3 201 | 2 724 | 1.79 |
| dict-symbol | 15 855 | 6 370 | 8 354 | 14 322 | 7 641 | 8 183 | 1.87 |
| dict-int | 11 338 | 10 125 | 16 259 | 11 574 | 5 730 | 8 504 | 2.02 |
| dict-string | 11 030 | 6 473 | 26 945 | 13 552 | 6 925 | 9 955 | 1.96 |
| set | 9 005 | 15 657 | 8 620 | 12 756 | 6 839 | 8 929 | 1.87 |
| inject | 3 027 | 1 518 | 2 317 | 2 841 | 1 837 | 1 910 | 1.55 |
| do-collect-select | 1 918 | 1 415 | 1 663 | 2 687 | 1 607 | 1 661 | 1.67 |
| string-concat | 5 983 | 4 550 | 3 410 | 6 600 | 4 295 | 3 123 | 1.54 |
| write-stream | 4 721 | 2 460 | 2 551 | 5 032 | 2 664 | 2 265 | 1.89 |
| print-string | 2 067 | 1 603 | 1 957 | 2 494 | 1 631 | 1 667 | 1.53 |
| as-symbol | 6 883 | 4 843 | 2 879 | 3 153 | 2 362 | 2 248 | 1.33 |
| string-compare | 2 086 | 738 | 451 | 1 220 | 501 | 501 | 2.43 |
| ifnil | 4 512 | 9 261 | 3 973 | 6 797 | 5 266 | 4 207 | 1.29 |
| isnil-iftrue | 701 | 801 | 758 | 1 436 | 710 | 710 | 2.02 |
| eqnil-iftrue | 2 006 | 280 | 124 | 1 034 | 158 | 158 | 6.55 |

**Where the method JIT gains least** (ratio of VM instructions, interpreter / JIT; the times agree
in direction but are noisy):
1. `alloc-large` 1.01: allocating a 32 KB array is the runtime's work (zeroing, old-space
   allocation), the JIT can only save the send; in wall time the JIT is even slower (noise or
   GC placement).
2. `large-int` 1.22: LargeInteger arithmetic is primitives and fallbacks written in Smalltalk
   (13 400 VM instructions for one overflowing addition and its way back).
3. `nlr` 1.22: a non-local return unwinds through heap contexts in the runtime, identical in
   both; the optimizer gains 2.8× when it inlines the block (`st-opt` 848).
4. `dnu` 1.32 and `signal` 1.73: `doesNotUnderstand:` builds a `Message` and does a second lookup;
   a signal walks the handler chain in Smalltalk (41 000 VM instructions, 32 µs per signal and
   handling).
5. `ifnil` 1.29: `ifNil:ifNotNil:` is a real send with two block arguments here (6 800 VM
   instructions against 1 436 for `isNil ifTrue:ifFalse:` and 1 034 for the inlined
   `== nil ifTrue:ifFalse:`); Pharo's compiler inlines it.
Also low: `ensure` 1.41, `on-do` 1.43, `as-symbol` 1.33, `alloc-small` 1.41 (`Class>>new`,
`basicNew`, `initialize` are sends the JIT keeps).

**Other observations.**
- **No polymorphic inline cache**: in the JIT a monomorphic send costs 373 VM instructions per
  turn and a send at 2, 4 or 16 receiver classes 608, the same for all three degrees (the
  interpreter: 862 against 1 271, again flat). The cost of polymorphism is a step, not a slope:
  the JIT's send site caches one class, and everything else goes to the global lookup cache.
- **The optimizer is worse than the JIT alone on several mechanisms**: `large-int` (25 923 VM
  instructions against 10 965), `dict-int` (8 504 against 5 730), `dict-string`, `set`, the
  polymorphic sends (764 to 796 against 608), `dnu`. Same family as #493 and step 2.
- **Mixed arithmetic is seven times dearer than float arithmetic**: `float-mixed` (`2 * f * 0.25
  + 1`) costs 12 164 VM instructions against 1 762 for `float-arith` (`f * 0.5 + 1.0`): an
  integer receiver with a float argument (and a float with an integer) fails the primitive and
  goes through the coercion fallback.
- `loop`: an inlined `1 to: n do: [sum := sum + 1]` turn costs 576 VM instructions in the
  interpreter and 71 in the JIT.

**Leads** (not implemented here):
- **Inline `ifNil:`, `ifNotNil:`, `ifNil:ifNotNil:`, `ifNotNil:ifNil:` in the compiler** when
  their arguments are literal blocks, as Pharo does (a compiler change, generic, no primitive):
  5× on the mechanism, and SOM-style code (AWFY's List, Towers, Havlak, CD) uses them in its
  inner loops. Semantic change to decide: a class that redefines `ifNil:` would no longer be
  called (Pharo accepts this).
- **Polymorphic inline caches in the method JIT** (a few classes per send site before falling
  back to the global cache): generic, the step from 373 to 608 VM instructions per send.
- **Mixed SmallInteger/Float arithmetic in the float fast path** (being implemented separately):
  `float-mixed` shows the coercion path is the dearest case.
- **The optimizer's regressions** on `large-int` and the dictionaries belong to #493 / #69.

## Step 5: system workloads, warm-up curves, start-up (#649)

**What.** `bench/compare.py`: `-b system` turns the last `Eval` of `bench/stcompile.st`,
`compile.st`, `desktop.st`, `windowmove.st`, `dbtree.st`, `dbcodec.st`, `grammar.st`, `sheet.st`
into the `#benchmark` of a generated AWFY benchmark (one iteration = one execution of the Eval),
so the CI ratchet's workloads are now also measured in wall time per configuration. Every report
gains a warm-up table (iteration k / steady time). `--startup N` measures `st` on a one-line script
in four scenarios (warm image and native cache, no native cache, cold image directory, directory
prepared by `st --warm`) in private image directories. No Pharo equivalent yet (step 3).

**System workloads.** Commit 2d3c272e (step 4), `-n 12 -b system -i st-interp,st-jit,st-opt`, load
average 11 on 16 threads (times noisy, instructions exact; the instruction counts agree with
`bench/baseline.txt`, e.g. `compile` 514 million in `st-interp` against 5.03 million × 100 units
at the default thresholds).

Time of one execution, ms (ratio to `st-interp`):

| benchmark | st-interp | st-jit | st-opt |
|---|---:|---:|---:|
| stcompile | 123.92 | 172.07 (1.39×) | 123.92 (1.00×) |
| compile | 780.04 | 1037.49 (1.33×) | 1160.41 (1.49×) |
| desktop | 368.81 | 333.81 (0.91×) | 301.35 (0.82×) |
| windowmove | 1392.37 | 2688.51 (1.93×) | 1422.29 (1.02×) |
| dbtree | 122.98 | 93.01 (0.76×) | 232.44 (1.89×) |
| dbcodec | 78.11 | 96.40 (1.23×) | 62.73 (0.80×) |
| grammar | 263.47 | 914.33 (3.47×) | 430.16 (1.63×) |
| sheet | 582.27 | 883.02 (1.52×) | 815.09 (1.40×) |
| geometric mean | 1.00× | 1.41× | 1.20× |


VM instructions per execution, millions:

| benchmark | st-interp | st-jit | st-opt |
|---|---:|---:|---:|
| stcompile | 51.25 | 45.84 (0.89×) | 46.61 (0.91×) |
| compile | 513.85 | 393.72 (0.77×) | 414.80 (0.81×) |
| desktop | 349.59 | 297.04 (0.85×) | 304.69 (0.87×) |
| windowmove | 1918.69 | 1187.07 (0.62×) | 1168.68 (0.61×) |
| dbtree | 125.77 | 94.51 (0.75×) | 103.73 (0.82×) |
| dbcodec | 87.52 | 64.68 (0.74×) | 66.05 (0.75×) |
| grammar | 355.38 | 253.76 (0.71×) | 264.86 (0.75×) |
| sheet | 332.89 | 240.13 (0.72×) | 249.57 (0.75×) |
| geometric mean | 1.00× | 0.75× | 0.78× |


**The method JIT and the optimizer do not pay on the system workloads**: they remove only 11 to
39 % of the VM instructions (geometric mean 0.75×, against 0.36× on the micro-benchmarks), and in
wall time `st-jit` is slower than `st-interp` on six of eight (geometric mean 1.41×; `grammar`
3.5×, `windowmove` 1.9×), `st-opt` on five (1.20×). Real code is large and polymorphic: much of
it never reaches the 10 000-entry threshold, and what is translated runs slower per VM
instruction than the interpreter's own code.

**Warm-up curves of the system workloads** (iteration k / steady time):

| benchmark | implementation | it 1 | it 2 | it 3 | it 4 | it 5 | it 7 | it 10 |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| stcompile | st-interp | 0.77 | 0.76 | 0.75 | 1.05 | 0.91 | 1.01 | 0.99 |
| stcompile | st-jit | 1.08 | 0.79 | 0.77 | 0.77 | 0.89 | 0.74 | 0.78 |
| stcompile | st-opt | 1.60 | 1.32 | 1.13 | 1.22 | 1.17 | 0.99 | 1.06 |
| compile | st-interp | 1.35 | 1.28 | 2.06 | 2.96 | 1.75 | 0.86 | 1.09 |
| compile | st-jit | 1.02 | 0.89 | 0.56 | 0.59 | 0.82 | 0.68 | 1.28 |
| compile | st-opt | 1.67 | 1.30 | 0.78 | 0.94 | 1.02 | 1.40 | 0.98 |
| desktop | st-interp | 1.82 | 1.60 | 0.99 | 1.25 | 0.85 | 1.01 | 0.93 |
| desktop | st-jit | 1.32 | 1.22 | 1.20 | 1.05 | 1.00 | 1.07 | 0.93 |
| desktop | st-opt | 1.96 | 1.79 | 1.90 | 1.92 | 1.43 | 1.00 | 0.98 |
| windowmove | st-interp | 3.44 | 2.54 | 2.75 | 1.04 | 1.50 | 0.99 | 1.00 |
| windowmove | st-jit | 1.01 | 0.63 | 0.43 | 0.44 | 0.73 | 1.09 | 0.98 |
| windowmove | st-opt | 2.21 | 1.12 | 1.14 | 1.09 | 1.22 | 0.94 | 1.17 |
| dbtree | st-interp | 1.17 | 0.99 | 0.99 | 0.99 | 1.02 | 1.01 | 1.00 |
| dbtree | st-jit | 1.50 | 2.32 | 1.90 | 1.33 | 1.11 | 1.05 | 0.99 |
| dbtree | st-opt | 0.99 | 1.22 | 1.12 | 1.04 | 0.88 | 1.07 | 0.99 |
| dbcodec | st-interp | 1.82 | 1.11 | 1.10 | 1.02 | 1.01 | 0.99 | 0.97 |
| dbcodec | st-jit | 0.85 | 0.84 | 1.28 | 2.39 | 1.51 | 0.98 | 1.02 |
| dbcodec | st-opt | 3.01 | 2.87 | 2.29 | 1.30 | 1.23 | 1.01 | 1.00 |
| grammar | st-interp | 1.03 | 1.03 | 1.02 | 1.00 | 1.12 | 1.12 | 0.97 |
| grammar | st-jit | 0.36 | 0.41 | 0.50 | 0.78 | 0.82 | 0.49 | 1.22 |
| grammar | st-opt | 1.13 | 0.65 | 0.79 | 1.04 | 1.40 | 0.84 | 1.14 |
| sheet | st-interp | 0.80 | 0.77 | 0.96 | 1.00 | 0.98 | 1.00 | 1.00 |
| sheet | st-jit | 0.41 | 0.37 | 0.41 | 0.48 | 0.41 | 0.36 | 1.25 |
| sheet | st-opt | 0.82 | 1.08 | 1.12 | 1.07 | 2.18 | 1.19 | 0.91 |


Under `st-jit`, `grammar`, `sheet` and `windowmove` run their first iterations **faster** than
their steady state (`sheet` 0.36 to 0.48 until iteration 7, then 1.25 and steady): the method
JIT's translations make the workload slower as they accumulate. With fewer VM instructions, the
likely cause is the VM's Cranelift JIT: every translation installs VM code (`CODE_PATCH`), and the
VM drops its native code on every `CODE_PATCH` (AGENTS.md), so a stream of translations keeps
sending the VM's own hot regions (the interpreter included) back to the Rust interpreter until they
are compiled again. Step 6 counts translations and VM regions per iteration to check it.

**AWFY warm-up** (`-n 15`, same day, load 9 to 11; steady times now 0.69× for `st-jit` in
geometric mean, so step 2's "JIT slower than the interpreter" on Richards and Json was mostly the
load of that run; CD stays slower under the JIT):

| benchmark | st-interp | st-jit | st-opt |
|---|---:|---:|---:|
| bounce | 24.62 | 15.56 (0.63×) | 20.31 (0.83×) |
| queens | 32.86 | 10.57 (0.32×) | 10.24 (0.31×) |
| nbody | 321.38 | 158.17 (0.49×) | 158.17 (0.49×) |
| richards | 583.78 | 441.22 (0.76×) | 406.11 (0.70×) |
| deltablue | 33.71 | 31.45 (0.93×) | 32.33 (0.96×) |
| json | 238.16 | 198.56 (0.83×) | 201.94 (0.85×) |
| cd | 177.91 | 225.20 (1.27×) | 209.64 (1.18×) |
| geometric mean | 1.00× | 0.69× | 0.70× |


| benchmark | implementation | it 1 | it 2 | it 3 | it 4 | it 5 | it 7 | it 10 | it 15 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| bounce | st-interp | 1.99 | 1.29 | 1.99 | 1.37 | 1.25 | 1.17 | 1.04 | 0.78 |
| bounce | st-jit | 1.41 | 1.50 | 1.08 | 0.93 | 1.12 | 1.24 | 0.89 | 1.47 |
| bounce | st-opt | 1.23 | 1.15 | 3.88 | 1.32 | 1.09 | 1.01 | 1.00 | 15.23 |
| queens | st-interp | 1.14 | 1.12 | 1.11 | 1.01 | 0.95 | 1.07 | 1.01 | 1.07 |
| queens | st-jit | 5.30 | 1.83 | 1.31 | 1.18 | 1.25 | 1.33 | 1.10 | 0.96 |
| queens | st-opt | 1.66 | 1.22 | 1.03 | 1.03 | 1.00 | 1.01 | 1.05 | 1.00 |
| nbody | st-interp | 1.40 | 1.27 | 1.28 | 1.20 | 1.07 | 1.08 | 0.97 | 1.01 |
| nbody | st-jit | 2.47 | 1.91 | 1.35 | 1.14 | 1.05 | 1.09 | 0.99 | 0.99 |
| nbody | st-opt | 1.64 | 1.18 | 1.08 | 1.02 | 0.99 | 1.00 | 1.00 | 1.20 |
| richards | st-interp | 1.10 | 0.97 | 0.94 | 0.99 | 0.97 | 1.09 | 0.92 | 1.00 |
| richards | st-jit | 1.58 | 1.12 | 1.01 | 1.04 | 1.03 | 1.01 | 1.00 | 1.02 |
| richards | st-opt | 1.60 | 1.31 | 1.50 | 1.41 | 1.26 | 1.02 | 1.01 | 0.98 |
| deltablue | st-interp | 0.97 | 0.96 | 0.99 | 0.98 | 1.01 | 1.01 | 0.99 | 1.09 |
| deltablue | st-jit | 1.08 | 1.72 | 0.99 | 0.94 | 1.09 | 1.03 | 1.14 | 1.12 |
| deltablue | st-opt | 1.13 | 1.17 | 0.96 | 0.95 | 0.98 | 0.92 | 1.54 | 0.97 |
| json | st-interp | 0.96 | 0.99 | 1.02 | 1.03 | 1.02 | 1.04 | 1.02 | 0.96 |
| json | st-jit | 1.47 | 1.14 | 1.07 | 1.15 | 1.11 | 1.02 | 1.13 | 1.02 |
| json | st-opt | 1.45 | 2.79 | 1.24 | 1.09 | 1.04 | 1.01 | 1.01 | 7.53 |
| cd | st-interp | 1.21 | 1.42 | 1.19 | 1.10 | 1.03 | 1.02 | 0.96 | 1.01 |
| cd | st-jit | 0.91 | 1.10 | 0.89 | 0.81 | 0.79 | 0.83 | 1.17 | 0.72 |
| cd | st-opt | 0.92 | 0.87 | 0.92 | 0.92 | 0.96 | 0.90 | 0.90 | 1.41 |


Late spikes under `st-opt` (Bounce iteration 15: 15× the steady time; Json 7.5×) are optimizer
events (new optimized versions, or deoptimization and reoptimization) long after warm-up; step 6
counts them.

**Start-up** (`--startup 3`, seconds, median (min)):

| implementation | warm | no-native-cache | cold-image | after-warm | st --warm itself |
|---|---:|---:|---:|---:|---:|
| st-interp | 0.28 (0.27) | 0.30 (0.28) | 6.64 (6.20) | 0.59 (0.52) | 13.5 |
| st-jit | 0.49 (0.48) | 0.43 (0.43) | 10.42 (8.77) | 0.44 (0.39) | 20.0 |
| st-opt | 0.64 (0.55) | 0.65 (0.64) | 15.16 (8.86) | 0.42 (0.40) | 24.4 |

- The usual start (`warm`) is 0.3 to 0.6 s; `st-opt` pays about 0.3 s more than `st-interp`
  (its image differs: the threshold settings are part of the image fingerprint).
- A cold image directory costs 6.6 to 15 s (kernel object load and image write): only the first
  start after an upgrade.
- `st --warm` itself takes 13 to 24 s and saves at most 0.2 s per start here (`st-opt`
  0.64 → 0.42 s; `st-interp` even got slower, 0.28 → 0.59 s: noise or a larger native file to map;
  not investigated).

**Leads.**
- **Do not drop all native code of the VM on each method-JIT translation** (or batch the
  translations): if step 6 confirms it, this is the main reason the JIT does not pay on real code.
  Generic, VM side (`CODE_PATCH` handling in `src/vm/jit.rs`), no primitive.
