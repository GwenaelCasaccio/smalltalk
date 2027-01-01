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
  List and Towers recurse through `ifNil:ifNotNil:` with blocks. Compiled inline since #659 (journal
  [compilateur](compilateur.md)).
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


(Step 6 corrects the time side of this paragraph and the next: measured interleaved, `st-jit` is
0.93× and `st-opt` 0.99× on three of these workloads, and the VM flushes its native code once per
process. The instruction ratios stand.)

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
- ~~Do not drop all native code of the VM on each method-JIT translation~~: refuted by step 6
  (translations append code; one flush per process).

## Step 6: noise protocol, counters, perf, JSON and charts (#650)

**What.** `bench/compare.py`:
- runs are **interleaved** (run r of every implementation before run r + 1 of any);
- the load average before and after each process goes into `results.csv`; cells above
  `BENCH_LOAD_WARN` × threads (0.5) are flagged `BUSY` and counted in a Noise section;
- `repeat` (difference between the steady medians of the runs / their median) per cell;
- the harness prints cumulative counters before the first iteration and after each one
  (`awfy-stats`: method JIT translations and refusals, optimizer versions and refusals or
  failures, VM code added, minor collections, old-space marking cycles; read outside the timed
  region, from runtime globals, `Optimizer stats` and `Fs sys: 63`), reported for the first and
  per steady iteration;
- `--jit-stats` (`VM_JIT_STATS=1`: the VM's Cranelift JIT, whole process) and `--perf`
  (`perf stat -x,`: cycles, instructions, branch and cache misses, hybrid core and atom counts
  summed);
- `results.json` (machine, arguments, per-cell summary and runs) and two plain SVG charts,
  `ratios.svg` and `warmup.svg`.

No new primitive; the counters already existed.

**Do two invocations agree?** Same commit, `-n 10 -r 3`, interleaved, load 10 to 12 on 16 threads
(every cell flagged busy), about an hour apart.

First invocation (with `--perf --jit-stats`), AWFY, ms:

| benchmark | st-interp | st-jit | st-opt |
|---|---:|---:|---:|
| richards | 624.89 | 546.91 (0.88×) | 509.61 (0.82×) |
| json | 326.98 | 266.46 (0.81×) | 220.94 (0.68×) |
| cd | 305.05 | 309.86 (1.02×) | 273.55 (0.90×) |
| nbody | 258.98 | 176.37 (0.68×) | 170.65 (0.66×) |
| geometric mean | 1.00× | 0.84× | 0.76× |


Second invocation, AWFY, ms:

| benchmark | st-interp | st-jit | st-opt |
|---|---:|---:|---:|
| richards | 534.22 | 479.72 (0.90×) | 523.39 (0.98×) |
| json | 244.47 | 184.99 (0.76×) | 157.32 (0.64×) |
| cd | 213.56 | 214.33 (1.00×) | 196.61 (0.92×) |
| nbody | 296.65 | 167.94 (0.57×) | 175.23 (0.59×) |
| geometric mean | 1.00× | 0.79× | 0.77× |


Second against first:

| benchmark | implementation | time now | time ratio | instr ratio |
|---|---|---:|---:|---:|
| richards | st-interp | 534.22 ms | 0.85 | 1.00 |
| richards | st-jit | 479.72 ms | 0.88 | 1.00 |
| richards | st-opt | 523.39 ms | 1.03 | 1.00 |
| json | st-interp | 244.47 ms | 0.75 | 1.00 |
| json | st-jit | 184.99 ms | 0.69 | 1.00 |
| json | st-opt | 157.32 ms | 0.71 | 1.00 |
| cd | st-interp | 213.56 ms | 0.70 | 1.00 |
| cd | st-jit | 214.33 ms | 0.69 | 1.00 |
| cd | st-opt | 196.61 ms | 0.72 | 1.00 |
| nbody | st-interp | 296.65 ms | 1.15 | 1.00 |
| nbody | st-jit | 167.94 ms | 0.95 | 1.00 |
| nbody | st-opt | 175.23 ms | 1.03 | 1.00 |


- Absolute times moved by up to 30 % (CD: 0.70 in every configuration, so the machine, not our
  code) while the instruction counts are identical (1.00 everywhere).
- The ratios between implementations measured in the same invocation held within about 0.1
  (`st-jit` / `st-interp` geometric mean 0.84 then 0.79; `st-opt` 0.76 then 0.77). One exception:
  NBody `st-jit` 0.68 then 0.57, because `st-interp` alone moved by 15 %.
- `repeat` within one invocation reached 20 to 50 % on a busy machine (Json `st-jit` 511 %: one
  of its three processes ran during a burst). So on this machine: compare ratios from one
  interleaved invocation, use `-r 3`, and settle disagreements with the instruction counts.

**Step 5 was wrong about wall time on system code.** Sequential runs (step 5) had `st-jit` at 1.41×
and `st-opt` at 1.20× `st-interp` on the system workloads. Interleaved, on three of them:


| benchmark | st-interp | st-jit | st-opt |
|---|---:|---:|---:|
| sheet | 333.92 | 272.65 (0.82×) | 309.59 (0.93×) |
| grammar | 195.02 | 218.18 (1.12×) | 191.19 (0.98×) |
| windowmove | 1137.20 | 1016.99 (0.89×) | 1197.84 (1.05×) |
| geometric mean | 1.00× | 0.93× | 0.99× |


The JIT and the optimizer are roughly neutral in wall time on system code (instructions: 0.70×),
not losing. The step-5 warm-up tables that showed `sheet` and `grammar` getting slower as
translations accumulated show nothing of the kind here (iteration 10 / steady 0.88 to 1.26).

**Method JIT, optimizer and GC work** (first iteration / per steady iteration):

| benchmark | implementation | translations | refusals | opt. versions | opt. refused | added code | minor GCs | old-space cycles |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| richards | st-interp | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 |
| richards | st-jit | 13 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 12172 / 0.0 | 0 / 0.0 | 0 / 0.0 |
| richards | st-opt | 16 / 1.0 | 0 / 0.0 | 3 / 0.4 | 0 / 0.8 | 18277 / 1219.0 | 0 / 0.4 | 0 / 0.0 |
| json | st-interp | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 1 / 0.2 | 0 / 0.0 |
| json | st-jit | 4 / 0.8 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 3821 / 199.0 | 1 / 0.2 | 0 / 0.0 |
| json | st-opt | 4 / 0.8 | 0 / 0.0 | 0 / 0.0 | 0 / 0.4 | 3821 / 199.0 | 1 / 0.2 | 0 / 0.0 |
| cd | st-interp | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 1 / 0.4 | 0 / 0.0 |
| cd | st-jit | 1 / 3.4 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 178 / 1795.6 | 1 / 0.4 | 0 / 0.0 |
| cd | st-opt | 1 / 3.8 | 0 / 0.0 | 0 / 0.2 | 0 / 0.2 | 178 / 2541.2 | 1 / 0.4 | 0 / 0.0 |
| nbody | st-interp | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.2 | 0 / 0.0 |
| nbody | st-jit | 2 / 0.2 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 6353 / 130.0 | 0 / 0.2 | 0 / 0.0 |
| nbody | st-opt | 2 / 0.2 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 6353 / 130.0 | 0 / 0.2 | 0 / 0.0 |
| sheet | st-interp | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 2 / 2.6 | 0 / 0.0 |
| sheet | st-jit | 5 / 5.2 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 3387 / 4608.4 | 2 / 2.6 | 0 / 0.0 |
| sheet | st-opt | 4 / 6.0 | 0 / 0.0 | 0 / 0.2 | 0 / 1.0 | 2578 / 5827.8 | 2 / 2.6 | 0 / 0.0 |
| grammar | st-interp | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 1 / 0.6 | 0 / 0.0 |
| grammar | st-jit | 2 / 2.6 | 0 / 0.8 | 0 / 0.0 | 0 / 0.0 | 6741 / 8933.0 | 1 / 0.6 | 0 / 0.0 |
| grammar | st-opt | 2 / 2.6 | 0 / 0.8 | 0 / 0.0 | 1 / 1.2 | 6218 / 8933.0 | 1 / 0.8 | 0 / 0.0 |
| windowmove | st-interp | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 22 / 18.6 | 0 / 0.2 |
| windowmove | st-jit | 34 / 9.6 | 0 / 0.0 | 0 / 0.0 | 0 / 0.0 | 47364 / 10412.2 | 22 / 18.6 | 0 / 0.2 |
| windowmove | st-opt | 35 / 11.2 | 0 / 0.0 | 0 / 0.8 | 5 / 2.0 | 46911 / 11640.0 | 22 / 19.0 | 0 / 0.2 |


- **Translations do not converge on system code or on CD**: in the steady half (iterations 6 to
  10), `windowmove` still makes about 10 translations and 10 000 VM instructions of code per
  iteration, `grammar` 2.6 and 9 000, `sheet` 5 to 6 and 5 000, CD 3.4 to 3.8 and 2 000. Richards
  and NBody settle (0 to 0.2 per iteration). The added code is never freed (AGENTS.md, "added VM
  code only grows"), and each translation is a Cranelift compilation for the VM JIT.
- The optimizer makes few versions (Richards 3 then 0.4 per iteration) and refuses about one per
  iteration on `sheet`, `grammar` and `windowmove` (reasons: `Optimizer reasons`).

**VM Cranelift JIT** (whole process):

| benchmark | implementation | regions | instructions | failed | flushes | compile ms |
|---|---|---:|---:|---:|---:|---:|
| richards | st-interp | 299 | 36583 | 0 | 1 | 72 |
| richards | st-jit | 455 | 85011 | 0 | 1 | 153 |
| richards | st-opt | 575 | 125193 | 0 | 1 | 213 |
| json | st-interp | 323 | 37832 | 0 | 1 | 87 |
| json | st-jit | 459 | 82597 | 0 | 1 | 306 |
| json | st-opt | 547 | 108123 | 0 | 1 | 302 |
| cd | st-interp | 324 | 38989 | 0 | 1 | 92 |
| cd | st-jit | 510 | 99518 | 0 | 1 | 178 |
| cd | st-opt | 565 | 125982 | 0 | 1 | 217 |
| nbody | st-interp | 331 | 40465 | 0 | 1 | 74 |
| nbody | st-jit | 463 | 84948 | 0 | 1 | 240 |
| nbody | st-opt | 508 | 107011 | 0 | 1 | 296 |
| sheet | st-interp | 319 | 38060 | 0 | 1 | 91 |
| sheet | st-jit | 528 | 123127 | 0 | 1 | 215 |
| sheet | st-opt | 586 | 148818 | 0 | 1 | 251 |
| grammar | st-interp | 319 | 38144 | 0 | 1 | 50 |
| grammar | st-jit | 550 | 156760 | 0 | 1 | 169 |
| grammar | st-opt | 595 | 175489 | 0 | 1 | 197 |
| windowmove | st-interp | 417 | 47221 | 0 | 1 | 73 |
| windowmove | st-jit | 793 | 284924 | 0 | 1 | 313 |
| windowmove | st-opt | 830 | 312553 | 0 | 1 | 291 |


One flush per process everywhere: installing a translation appends code and does not flush,
so the step-5 hypothesis is refuted. Compile time is 50 to 310 ms per process, at most a few
percent of these runs; the method JIT doubles to quadruples the VM instructions compiled
(`windowmove`: 47 000 to 285 000).

**Hardware counters** (whole process, 10 iterations plus start-up):

| benchmark | implementation | Gcycles | Ginstr | IPC | branch misses / kinstr | cache misses / kinstr |
|---|---|---:|---:|---:|---:|---:|
| richards | st-interp | 23.84 | 75.60 | 3.17 | 0.60 | 0.76 |
| richards | st-jit | 17.61 | 49.30 | 2.80 | 0.68 | 1.26 |
| richards | st-opt | 25.76 | 70.53 | 2.74 | 0.78 | 0.61 |
| json | st-interp | 13.51 | 33.63 | 2.49 | 0.87 | 0.83 |
| json | st-jit | 12.79 | 30.35 | 2.37 | 1.05 | 1.14 |
| json | st-opt | 12.68 | 29.23 | 2.31 | 1.16 | 1.22 |
| cd | st-interp | 10.17 | 25.21 | 2.48 | 1.18 | 1.03 |
| cd | st-jit | 13.34 | 33.11 | 2.48 | 1.06 | 1.24 |
| cd | st-opt | 12.54 | 29.21 | 2.33 | 1.18 | 0.98 |
| nbody | st-interp | 12.17 | 31.89 | 2.62 | 0.71 | 1.01 |
| nbody | st-jit | 10.55 | 26.84 | 2.55 | 1.08 | 1.20 |
| nbody | st-opt | 5.72 | 17.47 | 3.05 | 0.60 | 0.76 |
| sheet | st-interp | 14.12 | 37.69 | 2.67 | 0.90 | 1.33 |
| sheet | st-jit | 13.48 | 31.19 | 2.31 | 1.56 | 1.75 |
| sheet | st-opt | 16.34 | 35.53 | 2.17 | 1.22 | 1.81 |
| grammar | st-interp | 11.96 | 28.84 | 2.41 | 1.07 | 0.96 |
| grammar | st-jit | 12.88 | 29.12 | 2.26 | 1.87 | 1.27 |
| grammar | st-opt | 8.43 | 22.78 | 2.70 | 1.02 | 0.70 |
| windowmove | st-interp | 49.89 | 136.65 | 2.74 | 1.21 | 1.03 |
| windowmove | st-jit | 52.33 | 124.63 | 2.38 | 1.67 | 1.86 |
| windowmove | st-opt | 35.23 | 101.18 | 2.87 | 1.05 | 0.76 |


- `st-interp` runs at 2.4 to 3.2 machine instructions per cycle: the interpreter is not stalled,
  it executes too many instructions (Richards: 75.6 billion machine instructions for 8.8 billion
  VM instructions plus start-up, about 8 per VM instruction).
- The method JIT lowers IPC (2.3 to 2.8) and raises branch and cache misses per instruction:
  translated code is larger and less predictable. NBody `st-opt` is the exception (IPC 3.05,
  half the cycles of `st-interp`).

**Leads.**
- **Translation churn**: find why `windowmove`, `grammar`, `sheet` and CD keep translating after
  warm-up (methods reaching the threshold late, retranslations after invalidation, or blocks).
  The harness counters make it measurable per iteration; a cheap check is the share of
  retranslations of the same method. Not investigated further here.
- **Machine instructions per VM instruction** (about 8 in `st-interp`): the VM-level cost of the
  interpreter's dispatch, to compare with Pharo's interpreter in step 3.

## Step 3: Pharo, the reference (#647)

**What.** `bench/pharo-setup.sh` downloads into `target/` (nothing committed) a headless Pharo 12
for Linux x86_64 from files.pharo.org (VM `pharo-vm-Linux-x86_64-stable.zip`, v10.3.13, commit
b3d41c1 of 2026-11-24; image `pharoImage-x86_64.zip`, Pharo 12.0 build 7d5f14c), checked against
pinned SHA-256 sums, fetches AWFY at the pinned commit `18be3568`, and builds `AWFY_Pharo.image`
with AWFY's own `build-image-pharo.st` (AWFY's SomLoader tests pass, 0 failures). `compare.py`
gains the implementation `pharo`, the default reference when present:
- AWFY benchmarks: AWFY's Smalltalk code and harness (`run.st NAME ITERATIONS INNER`), same
  iteration and inner counts as ours, result verified by AWFY's harness;
- micro-benchmarks: our `bench/micro/micro.st` translated by `bench/pharo_fileout.py` (bracket
  syntax to chunk format, ~100 lines) with a runner printing our harness lines; all 44 compile
  and verify unchanged in Pharo, which confirms the portability goal of step 4;
- system workloads: ours only.
Only Pharo: PyPy, LuaJIT and AWFY's Python or JavaScript code are not approved.

**AWFY** (`-n 10 -r 2 -i pharo,st-interp,st-jit,st-opt`, interleaved, load 8 to 18 on 16 threads:
36 of 52 cells busy; ratios to Pharo, which the noise protocol makes comparable within an
invocation):

| benchmark | pharo | st-interp | st-jit | st-opt |
|---|---:|---:|---:|---:|
| bounce | 0.15 | 12.63 (85.82×) | 8.60 (58.41×) | 10.13 (68.84×) |
| list | 0.28 | 20.33 (72.72×) | 16.11 (57.60×) | 10.17 (36.37×) |
| permute | 0.42 | 31.97 (75.54×) | 14.30 (33.80×) | 12.13 (28.65×) |
| queens | 0.15 | 14.18 (97.35×) | 6.44 (44.19×) | 7.79 (53.48×) |
| sieve | 0.12 | 8.37 (71.09×) | 2.39 (20.25×) | 1.45 (12.30×) |
| storage | 0.40 | 53.25 (133.17×) | 14.37 (35.93×) | 14.34 (35.87×) |
| towers | 0.27 | 42.68 (156.54×) | 27.90 (102.32×) | 29.61 (108.61×) |
| mandelbrot | 3.99 | 340.63 (85.32×) | 243.18 (60.91×) | 247.75 (62.05×) |
| nbody | 2.48 | 248.39 (100.28×) | 133.60 (53.94×) | 177.12 (71.51×) |
| richards | 6.70 | 494.07 (73.79×) | 432.51 (64.60×) | 534.33 (79.80×) |
| deltablue | 0.59 | 84.84 (142.59×) | 45.51 (76.48×) | 71.09 (119.47×) |
| json | 14.61 | 727.44 (49.80×) | 491.93 (33.68×) | 625.17 (42.80×) |
| cd | 6.32 | 839.36 (132.91×) | 479.77 (75.97×) | 625.47 (99.04×) |
| geometric mean | 1.00× | 93.29× | 50.94× | 53.97× |


**We are about 50 times slower than Pharo** with the method JIT (geometric mean 51× `st-jit`,
54× `st-opt`) and about 90 times with the interpreter alone. Closest: Sieve (12× under
`st-opt`), Permute, Json, Storage (28 to 43×); furthest: Towers (102 to 109×), DeltaBlue and CD
(76 to 119×). Pharo starts in 0.1 s with 69 MB peak RSS; we start in 0.4 to 1.8 s (outside the
iterations) with 220 to 300 MB. Pharo's warm-up is short: its first iteration is within 1.4× of
steady except DeltaBlue (3.7×).

**Micro-benchmarks** (`-n 4 -b micro`, ns per operation including the loop turn, load up to 19.8:
every cell busy, so read factors, not digits):

| benchmark | pharo | st-interp | st-jit | st-opt |
|---|---:|---:|---:|---:|
| loop | 5.9 | 779.5 (132.80×) | 90.7 (15.45×) | 74.8 (12.75×) |
| send-mono | 12.2 | 1524.0 (125.12×) | 344.5 (28.28×) | 638.9 (52.46×) |
| send-poly2 | 31.1 | 2560.0 (82.37×) | 1106.7 (35.61×) | 1362.2 (43.83×) |
| send-poly4 | 30.8 | 2328.2 (75.49×) | 513.6 (16.66×) | 1396.7 (45.29×) |
| send-mega16 | 122.9 | 6852.4 (55.76×) | 616.8 (5.02×) | 687.4 (5.59×) |
| send-self | 9.9 | 9275.4 (935.96×) | 2120.7 (213.99×) | 935.5 (94.40×) |
| send-super | 16.3 | 1562.3 (95.67×) | 893.9 (54.74×) | 1043.2 (63.88×) |
| perform | 16.3 | 1060.2 (65.20×) | 518.6 (31.89×) | 471.6 (29.00×) |
| dnu | 103.4 | 5794.6 (56.04×) | 6421.5 (62.10×) | 2544.0 (24.60×) |
| block-value | 4.8 | 1221.0 (254.90×) | 749.0 (156.37×) | 624.4 (130.35×) |
| block-value2 | 21.6 | 1553.3 (72.05×) | 874.6 (40.57×) | 1367.9 (63.45×) |
| block-create | 91.2 | 2453.7 (26.90×) | 1428.4 (15.66×) | 1091.2 (11.96×) |
| block-outer-write | 9.2 | 2478.6 (269.42×) | 739.1 (80.34×) | 774.8 (84.21×) |
| nlr | 370.8 | 3238.3 (8.73×) | 2427.3 (6.55×) | 677.8 (1.83×) |
| ensure | 29.0 | 4976.2 (171.65×) | 3953.7 (136.38×) | 5975.5 (206.12×) |
| on-do | 10.3 | 3683.7 (357.99×) | 4286.7 (416.59×) | 3432.1 (333.54×) |
| signal | 3451.5 | 39290.7 (11.38×) | 32270.2 (9.35×) | 26238.4 (7.60×) |
| alloc-small | 38.5 | 5526.3 (143.50×) | 2488.1 (64.61×) | 2829.1 (73.46×) |
| alloc-array | 15.1 | 3172.5 (210.24×) | 2915.7 (193.22×) | 3826.1 (253.55×) |
| shallow-copy | 22.0 | 2306.9 (104.81×) | 1826.7 (82.99×) | 1187.9 (53.97×) |
| alloc-survivor | 32.3 | 8666.6 (268.15×) | 2768.7 (85.66×) | 2762.3 (85.47×) |
| alloc-large | 9458.8 | 5569.2 (0.59×) | 6373.0 (0.67×) | 6187.8 (0.65×) |
| int-arith | 21.3 | 697.4 (32.77×) | 96.9 (4.56×) | 102.6 (4.82×) |
| bit-ops | 18.4 | 2562.6 (139.12×) | 471.9 (25.62×) | 489.3 (26.56×) |
| large-int | 736.5 | 13233.2 (17.97×) | 11269.3 (15.30×) | 44990.6 (61.09×) |
| float-arith | 20.4 | 2033.6 (99.88×) | 1299.8 (63.84×) | 886.4 (43.53×) |
| float-compare | 14.9 | 1184.4 (79.28×) | 718.2 (48.07×) | 433.9 (29.04×) |
| float-mixed | 57.3 | 21730.9 (379.12×) | 18757.1 (327.23×) | 16745.6 (292.14×) |
| array-at-put | 16.0 | 1425.3 (88.86×) | 355.9 (22.19×) | 410.2 (25.58×) |
| ordered-coll | 117.3 | 7290.3 (62.17×) | 4136.8 (35.28×) | 2751.1 (23.46×) |
| dict-symbol | 722.3 | 16500.9 (22.85×) | 8607.0 (11.92×) | 11483.3 (15.90×) |
| dict-int | 203.7 | 13635.6 (66.96×) | 5381.1 (26.42×) | 18326.5 (89.99×) |
| dict-string | 1034.2 | 20590.5 (19.91×) | 7495.3 (7.25×) | 16188.8 (15.65×) |
| set | 151.5 | 14561.8 (96.11×) | 5732.3 (37.83×) | 29196.2 (192.70×) |
| inject | 18.6 | 5925.6 (318.07×) | 5339.6 (286.61×) | 1615.3 (86.70×) |
| do-collect-select | 16.7 | 2282.4 (136.86×) | 988.8 (59.29×) | 1205.1 (72.26×) |
| string-concat | 133.4 | 14209.6 (106.50×) | 4560.1 (34.18×) | 3868.4 (28.99×) |
| write-stream | 118.8 | 5281.6 (44.44×) | 2774.1 (23.34×) | 3122.9 (26.28×) |
| print-string | 333.4 | 2867.1 (8.60×) | 1468.0 (4.40×) | 1466.5 (4.40×) |
| as-symbol | 398.3 | 2995.0 (7.52×) | 2370.9 (5.95×) | 2745.7 (6.89×) |
| string-compare | 53.6 | 983.6 (18.36×) | 390.4 (7.29×) | 403.2 (7.53×) |
| ifnil | 4.8 | 4026.6 (838.87×) | 3784.0 (788.33×) | 3265.3 (680.28×) |
| isnil-iftrue | 7.1 | 584.6 (82.93×) | 286.4 (40.62×) | 322.8 (45.79×) |
| eqnil-iftrue | 4.8 | 701.1 (146.07×) | 140.8 (29.33×) | 75.3 (15.69×) |
| geometric mean | 1.00× | 72.59× | 33.62× | 34.67× |


- **The empty loop turn is already 13 to 15 times Pharo's** (75 to 90 ns against 5.9) under the
  JIT, 130× in the interpreter: every other row carries it.
- **Largest gaps, with the JIT**: `ifNil:` (790×: a real send and a block in our compiler,
  inlined by Pharo's), `on:do:` (417×) and `ensure:` (136×; Pharo marks the context, we install
  a handler at about 3 000 VM instructions), `float-mixed` (327×), `inject:into:` (287×),
  `alloc-array` (193×), `block-value` (156×), `send-self` (214×, noisy).
- **Smallest**: `alloc-large` (we are faster: 0.67×), `int-arith` (4.6×), `print-string` (4.4×),
  `send-mega16` (5×: Pharo's megamorphic sends are slow too), `as-symbol` (6×), `nlr` (6.6×,
  1.8× under `st-opt`), `string-compare` and `dict-string` (7×), `signal` (9×). These spend their
  time in runtime code (primitives, hashing, lookup) rather than in the execution model.

**Leads** (generic, none implemented):
1. **Inline `ifNil:` / `ifNotNil:` / `ifNil:ifNotNil:`** with literal blocks in the compiler, as
   Pharo does (step 4 already measured 4.7× against `== nil ifTrue:`). Largest single gap; also
   lowers the VM instruction count of system code.
2. **Cheap `on:do:` and `ensure:`**: mark the context and search handlers when an exception is
   signalled (Pharo's model), instead of installing a handler per entry. 136 to 417× gaps; both are
   pervasive in system code (files, transactions, desktop).
3. **The loop turn and block evaluation** (`loop`, `block-value`, `inject`, `do-collect-select`):
   15 to 290×. The per-iteration cost of `to:do:` and of `value` on a closure under the JIT is the
   base of everything; worth a look at the translated code of the `loop` micro-benchmark first.
4. **Mixed int/float arithmetic**: the float fast path (separate branch, `float-fast-path`) is
   expected to move `float-mixed`, `float-arith`, Mandelbrot and NBody; rerun these rows against
   this report with `--baseline target/bench-pharo-micro`.

**Not done.** Pharo has no "interpreter only" configuration in `compare.py` (its VM would need
another build, the StackVM). Havlak is not in the Pharo table (heavy; run it with `-b havlak`).

## Step 7: weekly workflow and a deterministic AWFY ratchet (#651)

**Ratchet.** `bench/compare.py --ratchet [--update] [-j N]`: the 13 AWFY benchmarks in
`st-interp` and `st-jit1`, two iterations per process, VM instructions of the second iteration
(and of the first for `st-jit1`, translation included), against `bench/awfy-baseline.txt` with
`bench/check.sh`'s 3 % threshold. A separate baseline rather than `bench/baseline.txt`: the units
differ (per AWFY iteration, two configurations), `check.sh --update` rewrites its whole file from
`bench/run.sh`, and the AWFY files are scripts loaded after the harness, not `bench/*.st`.

- The baseline was rewritten after the stack was rebased on master 61a87d3c (Towers `st-interp`
  +3.7 %, Richards `st-interp` +1.8 %, every `st-jit1` key unchanged): the ratchet catches changes
  made on master too, which is its purpose.
- Determinism: the first process on an empty image directory counts differently (Bounce `st-jit1`
  64.7 against 65.4 million in iteration 1: it wrote the image); every later process gives the
  same counts to the instruction. So the ratchet makes one uncounted launch per configuration in
  a private `ST_IMAGE_DIR`, then runs the 26 counted processes in parallel. Two full runs (8 and
  4 jobs, load average 10 on 16 threads) agreed on all 39 keys.
- Cost: 19 s (8 jobs) and 30 s (4 jobs) on the dev machine, cold images included; on a 4-vCPU CI
  runner, expect under a minute. Added as a step of the existing `bench` job (no new machine).
- Not blocking (user decision, 2026-12-31): the step has `continue-on-error: true`, so a key over
  its reference is reported (failed step, job summary) without failing the job or the PR; the
  blocking ratchet stays `bench/check.sh`.

**Weekly workflow.** `.github/workflows/benchmarks.yml`, weekly and `workflow_dispatch`, outside
the verdict, four matrix jobs on `ubuntu-latest` (`awfy`, `micro`, `system`, `startup`); actions
pinned by SHA as in the other workflows, toolchain from `RUST_TOOLCHAIN`; Pharo through
`bench/pharo-setup.sh` with its downloads cached (`actions/cache`, key = hash of the script);
artifacts `bench-compare-SUITE` and the reports on the job page. Only Pharo: the other languages of
the issue (CPython, Node, LuaJIT, Java, PyPy) are not approved. `--perf` is not used (GitHub's
runners do not allow user-space perf counters reliably).

**Not verified.** The workflow has not run (it cannot from here): its YAML was parsed and
reviewed by hand (no `actionlint` on the dev machine). The issue's acceptance asks for one green
manual run with its artifact: to do once the branch is on GitHub (`gh workflow run
benchmarks.yml --ref benchmarks-3`). Estimated durations: `awfy` 20 to 30 min, `micro` about 20,
`system` 15, `startup` 5 (150-minute timeout).

## Step 8: profile the gaps, optimization leads (#652)

Step 7's commit before the stack was rebased on master 61a87d3c (the rebase changed no `st-jit1`
AWFY count, and `st-interp` ones by at most +3.7 %, Towers), i7-1260P, load average 9 to 13 on 16 threads. Tools: `st
--profile-evals` (VM instructions per runtime function, exact), `--opstats` (bytecodes), the
method JIT's `stjit-dump` (LIR of each translation), `VM_JIT_DUMP=1` (Cranelift IR of each VM
region), `VM_JIT_STATS=1`, `perf stat` and `perf record`. Every run used a private warm
`ST_IMAGE_DIR` (a cold image costs 10 to 100 s without the VM JIT and skews the first run).
Scripts were throw-away files in a scratch directory; the commands are in the guide ("Profiling a
gap").

### Per layer: what one basic operation costs

Three layers execute a Smalltalk program: **layer 3** the bytecodes made by our compiler;
**layer 2** the Smalltalk runtime (`SysRtInterp`'s `run-fast!` with its `caseOf:` jump table, the
send, activation and return functions, primitives) or the method JIT's translation (LIR lowered to
VM instructions); **layer 1** the VM instructions, run by the Rust interpreter (`st-vm-interp`) or
compiled region by region by Cranelift (every other configuration).

**The empty loop turn** (`1 to: n do: [:i | sum := sum + 1]`; `--profile-evals`, `perf stat` over
1 to 10 million turns minus an empty run):

| layer | `st-vm-interp` | `st-interp` | `st-jit1` | Pharo (Cog) |
|---|---:|---:|---:|---:|
| bytecodes per turn | 15 | 15 | 15 | (similar) |
| VM instructions per turn | 576 | 576 | 65 | — |
| VM instructions per bytecode | 38 | 38 (`run-fast!` 546 + `stjit-loop!` 29 per back jump) | 4.3 | — |
| machine instructions per VM instruction | 132 | 11.2 | 7.5 | — |
| cycles per VM instruction | 42 | 2.85 | 1.83 | — |
| machine instructions per turn | ~76 000 | ~6 400 | ~490 | ~20-25 |
| cycles per turn | ~24 000 | ~1 640 | ~120 | ~20 (5.9 ns) |

**Block `value`** (`sum := sum + b value`, per operation; loop turn included):

| | `st-interp` | `st-jit1` |
|---|---:|---:|
| VM instructions | 1 377 | 903 |
| of which send (`send!` + `op-h-send` / `stjit-send!`) | 149 | 181 |
| primitive dispatch of `value` (`do-prim!`, `stjit-prim!`) | 71 | 86 |
| activation of the block (`activate!`, a heap context) | 235 | 234 |
| return (`do-return!`, `op-h-return-top`) | 181 | 158 |
| translated or interpreted bytecodes | 711 | 212 |
| machine instructions per VM instruction | 7.4 | 8.05 |
| cycles per VM instruction | 2.4 | 2.27 |

A **quick send** (`self one`, `one [ ^1 ]`: no context) costs 218 VM instructions in the
interpreter (`send!` 96, `op-h-send` 50, `quick!` 46, `quick-const-value` 26).

What the layers say:
- **Layer 1, Rust interpreter**: 132 machine instructions and 42 cycles per VM instruction:
  `st-vm-interp` is 15 times slower than the Cranelift layer (as step 1 measured), so the VM JIT is
  never optional for us.
- **Layer 1, Cranelift**: 7.5 to 11 machine instructions and 1.8 to 2.9 cycles per VM instruction.
  The VM is a stack machine; Cranelift keeps pushed values in registers inside a block (deferred
  stack writes), but the dump of a region shows, per block: the exact-count countdown compared and
  decremented (cold exit to the interpreter), the addresses of `sp` and `fp` recomputed (`ishl`,
  `iadd`), stack-room guards, every `LoadLocal`/`StoreLocal` as a memory access, every push written
  to VM memory before a call or a jump, and frames of 10 cells stored for each `Call`. In the
  translated loop, the back jump's `IrqWanted` is a call to a Rust helper (`jit_irq_wanted`): 3.3 %
  of all samples of a 10-million-turn run (7 % of the time in native code). `VM_JIT_STATS` shows
  the loop runs native: 650 million VM instructions for 55 000 more interpreter steps than an empty
  run.
- **Layer 2, interpreter**: 36 to 38 VM instructions per bytecode. A handler such as `PUSH_TEMP`
  is `Memory at: s put: (Memory at: ctx + (8 * (index + offset)))`, `s := s + 8`, `p := p + 2`
  and the dispatch (`u8At:`, jump table): about 25 VM instructions, all through VM memory. The
  frequent pairs are `PUSH_LIT SEND_ARITH` (6.2 % of pairs), `PUSH_TEMP PUSH_LIT` (5.9 %),
  `POP PUSH_TEMP` (5.0 %), `PUSH_TEMP PUSH_TEMP` (4.9 %), `STORE_TEMP POP` (4.7 %). The method JIT
  hook `stjit-loop!` costs 29 VM instructions per back jump even with the method JIT off (5 % of
  the loop). Interrupt windows (`Sti; Cli`) do not show in the profile (the native fast path).
- **Layer 2, method JIT**: the loop's LIR (`stjit-dump`) checks both tags of `i <= limit` and the
  overflow of both additions each turn, **writes `sum` and `i` back to the heap context every
  turn**, sets `ip-sp` and tests `irq` at the back jump: 65 VM instructions for 15 bytecodes.
  Pharo's 20 cycles per turn is roughly what the 15 bytecodes would cost with temporaries in
  machine registers.
- **Layer 2, calls**: a send, an activation and a return cost about 550 to 600 VM instructions in
  both the interpreter and the method JIT: `stjit-send!` 181, `stjit-activate!` 218 (`activate!`
  234 for a block), `do-return!` 155 to 158 (the same function, the same count, in both). The
  method JIT removes the bytecode dispatch, not the call.

### Why the method JIT and the optimizer are neutral in wall time on system code

`--profile-evals` of `bench/sheet.st` (333 million VM instructions in `st-interp`, 248 million in
`st-jit1`):

| function | `st-interp` | `st-jit1` |
|---|---:|---:|
| bytecodes (`run-fast!` / added code) | 118.1 M (35.5 %) | 53.9 M (21.7 %) |
| send (`send!`, `op-h-send`, `special-inline!` / `stjit-send!`) | 63.8 M | 48.1 M |
| activation (`activate!` / `stjit-activate!`, `activate!`, `ctx-save!`, `stjit-enter!`) | 49.2 M | 52.5 M |
| return (`do-return!`) | 31.3 M | 31.3 M |
| translation (`SysRtLir`…) | 0 | about 15 M (6 %) |

1. **The call path is 40 to 55 % of the VM instructions and the method JIT does not shorten it**:
   the JIT halves the bytecode share and leaves sends, activations and returns as they were.
2. **Translations arrive late at the default threshold**: CD keeps translating 3.4 methods per
   iteration at iteration 10 under `st-jit`, but at threshold 1 it makes its 77 translations in
   iteration 1 and none after; `grammar` at threshold 1 makes 19, 2, then 0 per iteration. The
   "translation churn" of step 6 is methods crossing the 10 000-entry threshold late, not
   retranslation; much of a system workload still runs interpreted after ten iterations.
3. **Translated code costs more cycles per VM instruction** (step 6: IPC 2.3 against 2.7, branch
   misses +40 to 70 %, cache misses +30 to 80 % per instruction), so 0.70 times the VM instructions
   becomes 0.83 times the machine instructions and 0.93 times the time.
4. The optimizer rarely inlines on these workloads (one version or refusal per iteration, step 6),
   so it cannot remove calls either; its regressions on `large-int`, the dictionaries and
   polymorphic sends (step 4) are #493's.

### The mechanisms of the largest gaps

- **`ifNil:`** (790× Pharo): `ifNil:ifNotNil:` is a send to `Object`/`UndefinedObject`, whose
  `ifNil:ifNotNil:` forwards to `ifNotNil:` (a second send and activation), which evaluates a block
  (a third activation): about 2 600 VM instructions per test under `st-jit1` (`stjit-send!` 20 %,
  `stjit-activate!` 16 %, `do-return!` 18 %), against about 45 for `== nil ifTrue:ifFalse:` (`eqnil-iftrue`: 158 per two tests and a loop turn).
  Experiment, the AWFY sources rewritten with inlined forms (`st-jit1`, VM instructions of
  iteration 2): **List −34 %** (`st-interp` −21 %) and Towers −4 % with `ifNil:` → `== nil
  ifTrue:`; **Richards −15 %**, Json −4 %, CD −0.7 %, DeltaBlue −0.4 % with `isNil` → `== nil`.
  The kernel sends `ifNil:`/`ifNotNil:` 1 255 times and `isNil`/`notNil` 6 392 times; only
  `Object` and `UndefinedObject` define them.
- **`ensure:` and `on:do:`** (136× and 417×): step 3 was wrong that we install a handler while
  Pharo marks the context: both are already **marker primitives** here (`blockClosureEnsure`,
  `blockClosureOnDoHandler`, group 0, always failing, recognized during unwinding). The 3 000 VM
  instructions per entry are calls: `ensure:` is three activations (the method's fallback body,
  the receiver block, the ensure block) at 230 to 240 each plus sends and returns, and the
  attempt of the marker primitive goes through the whole primitive path every time (`do-prim!`,
  `run-prim-dispatch!`, `proxy-unwrap-args!`, `proxy?`, `prim-genre-of`, `port-wanted?`,
  `prim-failed!`: about 300 VM instructions, 10 %). `on:do:` adds a send of `onDo:handler:` and the
  `RetryToken` loop. Pharo: `ensure:` costs 6 block evaluations; so do we: the gap is the call
  path.
- **Loop turn and block evaluation**: above (per layer).
- **`inject:into:`** (287×): per element, the `do:` block and `aBlock value: value:` are two block
  activations (`activate!` 27 % of the VM instructions, `stjit-send!` 20 %, `do-return!` 17 %):
  the call path again; the optimizer could inline both blocks into `inject:into:`'s caller.
- **`alloc-array`** (193×): `Array new: 10` sends `Class>>new:`, a Smalltalk method
  `^self basicNew: size` (a forwarder): its send, activation and return are about 680 of the
  1 587 VM instructions; `runtime-made-class?` (a chain of class comparisons on every allocation)
  85, `run-prim!` 116, `oop-alloc` 77, `gc-ensure-bounded!` 41, `new-sized` 36. Pharo's
  `Behavior>>new:` is the primitive itself.
- **Start-up** (0.3 to 0.45 s for `st` on a one-line script against Pharo's 0.1 s): `perf record`
  puts **27 % of the main thread's samples in SHA-256** (`ring`'s `sha256_block_data_order`): `st`
  reads its own 36 MB executable and hashes it two or three times per launch (the native cache
  key, the shipped cache key, the `.code` key) and checks the 53 MB image's SHA-256, about 125 MB
  hashed per launch. The VM JIT's threads compile and discover regions in parallel.
- **Memory** (peak RSS 186 MB on a one-line script, 145 MB at rest; Pharo 69 MB): at rest, 85 MB
  of anonymous VM memory (the 64 MB old space is restored from the image, plus stack and young
  space), 30 MB of Rust heap, 24 MB of the executable's pages, 3 MB of the native cache. The live
  heap is 27 MB (`Smalltalk memoryReport`; `st --help` says "about 1.4 MB", out of date) and the
  image file 53 MB. The peak adds the executable read into memory (36 MB) and the image file.

### Leads, ranked by expected gain / cost

| # | lead | layer | evidence | expected gain | cost | risk | where |
|---|---|---|---|---|---|---|---|
| 1 | compiler inlines `ifNil:` family with literal blocks and `isNil`/`notNil` as `== nil`/`~~ nil` | 3 | experiment above | List −34 %, Richards −15 %, `ifnil` −95 %; system code (7 600 sends in the kernel) | small | semantic: overrides and proxies of nil tests ignored (as in Pharo) | new issue (compiler), epic #105 |
| 2 | inline `IrqWanted` in native code | 1 | `jit_irq_wanted` 3.3 % of all samples in a loop | about 5 % on loops, every configuration | small | low (exact count unchanged) | new issue, epic #105 (native code of the VM) |
| 3 | start-up without hashing the executable: a cached fingerprint keyed by path, size, mtime and inode in the private image directory; the image mapped, not read | — | 27 % of start-up samples in SHA-256, 36 MB read | about −0.1 s per start (−25 %), −36 MB peak RSS | small | low (the cache file is trusted like `.code`) | new issue |
| 4 | forwarders and allocation: `Class>>new:`/`new` without a Smalltalk forwarding activation (a quick "forward" method kind, generic), `runtime-made-class?` as a class flag | 3/2 | `alloc-array` breakdown | `alloc-array` −40 %, `alloc-small` −20 % | small to medium | low | new issue, epic #105 |
| 5 | marker primitives: a method whose primitive always fails (group 0) skips the primitive path | 2 | 300 of 3 000 VM instructions per `ensure:` | `ensure:`, `on:do:`, `ifCurtailed:` −10 % | small | low | new issue, epic #105 |
| 6 | the call path in translated code: inline monomorphic cache check and direct call, block `value` as a direct activation, returns between translated frames without `do-return!` | 2 | send + activation + return 550-600 VM instructions, the same as the interpreter; 53 % of `sheet` | −20 to −30 % VM instructions on system code, −40 % on block-heavy code | large | medium (contexts, deoptimization, debugger) | new issue (method JIT), with #110 (lighter activation) |
| 7 | translated loops keep temporaries in LIR registers (no write-back to the context each turn; written at sends, exits, interrupts, as the optimizer's stage 1 already does) and range facts drop repeated tag checks | 2 | `stjit-dump` of the loop | loop turn 65 → about 35 VM instructions | medium | medium (GC moves, debugger, deoptimization maps) | new issue (method JIT), with #489 |
| 8 | native code quality of VM regions: locals kept in SSA variables across a region's blocks, countdown checked once per straight-line chain or loop iteration, stack-room and address guards hoisted | 1 | 7.5 to 11 machine instructions per VM instruction, Cranelift dumps | 1.5 to 2× on all native code (interpreter and translations) | large | medium (exact instruction count, the interpreter oracle) | new issue, epic #105 |
| 9 | method JIT threshold: back-edge counting or a lower or decaying threshold so that system code is translated sooner | 2 | CD and `grammar` converge in 1-2 iterations at threshold 1, never in 10 at 10 000 | steady state reached sooner on system workloads; to measure against translation cost | small (tuning) to medium | low | #489 |
| 10 | interpreter superinstructions for the five frequent pairs, no `stjit-loop!` hook when the method JIT is off | 2 | `--opstats` pairs, `run-fast!` 36 VM instructions per bytecode | −10 to −15 % of `run-fast!` | medium | low | epic #105 |
| 11 | polymorphic inline caches in the method JIT | 2 | step 4: 373 → 608 VM instructions from 1 to 2 receiver classes | −35 % on polymorphic sends | medium | low | new issue (method JIT) |
| 12 | memory: images written with the used heap only, a start heap sized from the live data | — | live 27 MB, image 53 MB, 85 MB anonymous | −30 to −50 MB RSS, smaller images | medium | medium (image format, contract) | new issue |
| 13 | the optimizer's regressions (`large-int`, dictionaries, polymorphic sends) and its rare inlining on system code | 2 | steps 4 and 6 | — | — | — | #493 (a comment with the numbers) |

The float fast path (mixed arithmetic, `float-mixed` 327×) is the approved lead done on branch
`float-fast-path`; the long-term version of leads 6 to 8 is stack frames instead of heap contexts
(Cog's model) and a method JIT emitting machine code directly rather than VM instructions (#138's
territory); neither is proposed as an issue before 6 to 8 are measured.

**Not verified.** No lead was implemented; the gains of leads 2 to 12 are estimates from the
profiles, except lead 1 (rewritten sources) and lead 9 (threshold 1 runs). The interpreter
profiles count VM instructions exactly; the cycle numbers come from `perf stat` on a loaded
machine (one run of three, the subtraction of an empty run). Havlak and the system workloads were
not profiled under `st-opt`.

## Step 9: report and follow-up issues (#653)

**Report.** `docs/benchmarks.md` gains a "Results" section: the cross-language table (step 3's
single invocation of the 13 benchmarks, `-n 10 -r 2`), a second invocation on step 8's commit
(before the rebase on master 61a87d3c) in two batches under three minutes each, with its chart committed as
`docs/benchmarks/awfy-ratios-2026-12-31.svg` (made by `compare.py`'s chart code from the two
batches' `results.json`), our configurations in exact VM instructions, the mechanisms, system
workloads, start-up and memory, the causes per layer, and the follow-up issues.

Closing run, AWFY ratios to Pharo (`-i pharo,st-interp,st-jit,st-opt`):

| benchmark | Pharo ms | `st-interp` | `st-jit` | `st-opt` |
|---|---:|---:|---:|---:|
| bounce | 0.15 | 93× | 69× | 63× |
| list | 0.24 | 104× | 72× | 44× |
| permute | 0.34 | 102× | 42× | 40× |
| queens | 0.24 | 97× | 41× | 40× |
| sieve | 0.23 | 87× | 6.6× | 5.9× |
| storage | 0.52 | 104× | 42× | 31× |
| towers | 0.38 | 176× | 111× | 101× |
| geometric mean (7, `-n 6`, no busy cell) | | 106× | 43× | 36× |
| mandelbrot | 7.91 | 78× | 55× | 42× |
| nbody | 4.10 | 78× | 72× | 56× |
| richards | 11.05 | 58× | 83× | 105× |
| deltablue | 0.41 | 90× | 136× | 123× |
| json | 8.18 | 33× | 62× | 24× |
| cd | 2.80 | 58× | 67× | 60× |
| geometric mean (6, `-n 5`, every cell busy) | | 63× | 76× | 59× |

With five iterations the method JIT has not settled on Richards and DeltaBlue (both slower than
the interpreter here, faster in step 3's ten): the second batch is indicative only. Pharo's start
is 0.11 to 0.15 s outside the iterations, ours 0.43 to 0.73 s; peak RSS 69 MB against 186 to
430 MB.

**Follow-up issues** created (label `benchmarks`, plus `interpréteur` or `jit-adaptatif`): #659
(compiler: inline `ifNil:` and `isNil`), #660 (VM JIT: inline `IrqWanted`), #661 (start-up
hashing), #662 (allocation forwarders), #663 (marker primitives), #664 (method JIT call path),
#665 (loop temporaries in registers), #666 (native code quality of VM regions), #667 (method JIT
threshold), #668 (interpreter superinstructions), #669 (polymorphic inline caches), #670 (memory).
Lead 13 went to #493 as a comment with the numbers; #105, #110 and #489 got a comment listing the
issues that belong to them.

**Not done.** No lead implemented (none was trivial enough to fit here). The weekly workflow
has not run yet. The epic's other languages stay unapproved: Pharo only.
