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
