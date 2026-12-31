#!/usr/bin/env python3
"""Cross-configuration benchmark driver (epic "Benchmark the interpreter, the method JIT and the
adaptive optimizer against other languages"; guide docs/benchmarks.md).

Runs a matrix benchmark x implementation x run, parses one line per iteration, and writes
  OUT/results.csv  one row per iteration (raw data)
  OUT/summary.csv  one row per benchmark x implementation
  OUT/report.md    Markdown tables, normalized against a reference implementation
OUT defaults to target/bench-compare.

Implementations are named configurations: the st ones below, and pharo (Pharo 12 running AWFY's
own Smalltalk code, installed into target/ by bench/pharo-setup.sh), the reference of the
cross-language table. Only the standard library is used (run it with python3 -I).

  ./bench/compare.py                                   # default matrix
  ./bench/compare.py -b bounce,sieve -i st-interp,st-jit -n 30 -r 3
  ./bench/compare.py --list                            # benchmarks and implementations
  ./bench/compare.py --ratchet [--update]              # AWFY VM instructions against bench/awfy-baseline.txt
"""

import argparse
import csv
import json
import datetime
import os
import platform
import re
import statistics
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
AWFY = os.path.join(ROOT, "bench", "awfy")
ST = os.path.join(ROOT, "target", "release", "st")

# Are We Fast Yet benchmarks ported to our dialect: file -> (class, default inner iterations).
# Inner iterations make one iteration last tens of milliseconds in the interpreter where AWFY
# allows it. For Mandelbrot, NBody, CD, DeltaBlue and Havlak the count is a problem size (CD,
# Mandelbrot, NBody and Havlak: one of the verified sizes, see their files), and their times are
# per iteration, not per inner iteration (PER_ITERATION). Every benchmark is loaded after harness.st and core.st (AWFY's collection
# library, used by the macro benchmarks).
BENCHMARKS = {
    "bounce": ("AwfyBounce", 5),
    "list": ("AwfyList", 5),
    "permute": ("AwfyPermute", 5),
    "queens": ("AwfyQueens", 5),
    "sieve": ("AwfySieve", 10),
    "storage": ("AwfyStorage", 5),
    "towers": ("AwfyTowers", 3),
    "mandelbrot": ("AwfyMandelbrot", 50),
    "nbody": ("AwfyNBody", 1000),
    "richards": ("AwfyRichards", 1),
    "deltablue": ("AwfyDeltaBlue", 50),
    "json": ("AwfyJson", 1),
    "cd": ("AwfyCD", 2),
    "havlak": ("AwfyHavlak", 1),
}

PER_ITERATION = {"mandelbrot", "nbody", "cd", "deltablue", "havlak"}

# Too long for the default matrix (Havlak: about a minute per iteration in st-interp): run
# only when named with -b, and at most HEAVY_MAX_ITERATIONS iterations per process.
HEAVY = {"havlak"}
HEAVY_MAX_ITERATIONS = 3

# Mechanism micro-benchmarks (bench/micro/micro.st, step 4 of the epic): name -> class. Each
# answers #ops, the operations of one inner iteration (printed by the harness as awfy-ops); their
# times are reported per operation, in ns. Inner iterations: MICRO_INNER.
MICRO_DIR = os.path.join(ROOT, "bench", "micro")
MICRO = {
    "loop": "MicroLoop",
    "send-mono": "MicroSendMono",
    "send-poly2": "MicroSendPoly2",
    "send-poly4": "MicroSendPoly4",
    "send-mega16": "MicroSendMega16",
    "send-self": "MicroSendSelf",
    "send-super": "MicroSendSuper",
    "perform": "MicroPerform",
    "dnu": "MicroDoesNotUnderstand",
    "block-value": "MicroBlockValue",
    "block-value2": "MicroBlockValue2",
    "block-create": "MicroBlockCreate",
    "block-outer-write": "MicroBlockOuterWrite",
    "nlr": "MicroNonLocalReturn",
    "ensure": "MicroEnsure",
    "on-do": "MicroOnDo",
    "signal": "MicroSignal",
    "alloc-small": "MicroAllocSmall",
    "alloc-array": "MicroAllocArray",
    "shallow-copy": "MicroShallowCopy",
    "alloc-survivor": "MicroAllocSurvivor",
    "alloc-large": "MicroAllocLarge",
    "int-arith": "MicroIntArith",
    "bit-ops": "MicroBitOps",
    "large-int": "MicroLargeInt",
    "float-arith": "MicroFloatArith",
    "float-compare": "MicroFloatCompare",
    "float-mixed": "MicroFloatMixed",
    "array-at-put": "MicroArrayAtPut",
    "ordered-coll": "MicroOrderedCollection",
    "dict-symbol": "MicroDictSymbol",
    "dict-int": "MicroDictInt",
    "dict-string": "MicroDictString",
    "set": "MicroSet",
    "inject": "MicroInject",
    "do-collect-select": "MicroDoCollectSelect",
    "string-concat": "MicroStringConcat",
    "write-stream": "MicroWriteStream",
    "print-string": "MicroPrintString",
    "as-symbol": "MicroAsSymbol",
    "string-compare": "MicroStringCompare",
    "ifnil": "MicroIfNil",
    "isnil-iftrue": "MicroIsNilIfTrue",
    "eqnil-iftrue": "MicroEqNilIfTrue",
}
MICRO_INNER = 5

# Whole-system workloads (step 5): the Eval of an existing bench/NAME.st (which bench/run.sh counts
# in VM instructions for the CI ratchet) becomes the #benchmark method of a generated AWFY
# benchmark, timed per iteration (one execution of the Eval). name -> what it exercises.
SYSTEM = {
    "stcompile": "the Smalltalk compiler (84-st*.st): 10 methods",
    "compile": "Behavior>>compile: through the runtime's compiler: 100 methods",
    "desktop": "a 120x40 cell desktop: 160 keystrokes in an editor, window switches, full redraws",
    "windowmove": "native GUI on a simulated display: 60 moves and repaints of a 60x26 window",
    "dbtree": "object database: PersistentDictionary of 3000 entries, 3000 lookups",
    "dbcodec": "object database: encoding and decoding 2000 records",
    "grammar": "PEG grammars: MetaGrammar parses itself, then 500 small rules",
    "sheet": "spreadsheet: a chain of 200 formulas recalculated 5 times",
}

# Groups accepted by -b besides benchmark names.
GROUPS = {
    "awfy": [b for b in BENCHMARKS if b not in HEAVY],
    "micro": list(MICRO),
    "system": list(SYSTEM),
}


def system_source(bench):
    """bench/NAME.st with its last Eval turned into SysWorkloadNAME>>benchmark."""
    text = open(os.path.join(ROOT, "bench", bench + ".st")).read()
    start = text.rindex("Eval [")
    body = text[start + len("Eval ["):text.rindex("]")].rstrip().rstrip(".")
    cls = "SysWorkload" + bench.capitalize()
    return cls, (text[:start] + f"\nAwfyBenchmark subclass: {cls} [\n  benchmark [{body}. ^true ]\n"
                 "  verifyResult: result [ ^result ]\n]\n")


def bench_class(bench):
    if bench in SYSTEM:
        return system_source(bench)[0]
    return MICRO[bench] if bench in MICRO else BENCHMARKS[bench][0]


def bench_inner(bench):
    if bench in SYSTEM:
        return 1
    return MICRO_INNER if bench in MICRO else BENCHMARKS[bench][1]


def bench_files(bench, tmp):
    """Files loaded before the Eval that runs the benchmark (tmp: a directory for generated ones)."""
    harness = [os.path.join(AWFY, "harness.st")]
    if bench in MICRO:
        return harness + [os.path.join(MICRO_DIR, "micro.st")]
    if bench in SYSTEM:
        path = os.path.join(tmp, bench + ".st")
        with open(path, "w") as f:
            f.write(system_source(bench)[1])
        return harness + [path]
    return harness + [os.path.join(AWFY, "core.st"), os.path.join(AWFY, bench + ".st")]

# name -> (st options, extra environment, description)
IMPLEMENTATIONS = {
    "st-vm-interp": (["--no-jit", "--st-jit", "0", "--st-opt", "0"], {}, "no JIT at all: the VM interprets the bytecode interpreter"),
    "st-interp": (["--st-jit", "0", "--st-opt", "0"], {}, "bytecode interpreter only (VM regions compiled by Cranelift)"),
    "st-jit": (["--st-opt", "0"], {}, "method JIT at its default threshold, optimizer off"),
    "st-jit1": (["--st-jit", "1", "--st-opt", "0"], {}, "method JIT at threshold 1 (steady state), optimizer off"),
    "st-opt": ([], {}, "binary defaults: method JIT and adaptive optimizer"),
    "st-opt1": (["--st-jit", "1", "--st-opt", "1"], {}, "method JIT and optimizer at threshold 1"),
    "st-jit-cold": (["--st-opt", "0"], {"ST_NO_NATIVE_CACHE": "1"}, "st-jit without the native code cache of regions"),
    "pharo": (None, {}, "Pharo 12 (OpenSmalltalk-VM, Cog JIT), AWFY's Smalltalk code through its own harness (bench/pharo-setup.sh)"),
}
# Other languages: AWFY's own code through AWFY's harness; Pharo also runs bench/micro/micro.st,
# translated by bench/pharo_fileout.py. No VM instructions, no system workloads.
FOREIGN = {"pharo"}
PHARO = os.path.join(ROOT, "target", "pharo")
PHARO_NAMES = {"bounce": "Bounce", "list": "List", "permute": "Permute", "queens": "Queens", "sieve": "Sieve",
               "storage": "Storage", "towers": "Towers", "mandelbrot": "Mandelbrot", "nbody": "NBody", "richards": "Richards",
               "deltablue": "DeltaBlue", "json": "Json", "cd": "CD", "havlak": "Havlak"}
AWFY_ITERATION = re.compile(r"^(\w+): iterations=1 runtime: (\d+)us$")
DEFAULT_IMPLS = "st-interp,st-jit,st-opt"

ITERATION = re.compile(r"^awfy-iteration (\S+) (\d+) (\d+) (\d+)$")
OPS = re.compile(r"^awfy-ops (\S+) (\d+)$")
STATS = re.compile(r"^awfy-stats (\S+) (\d+)((?: -?\d+)+)$")
# counters printed by the harness after each iteration (cumulative since the start of the process)
STAT_NAMES = ["jit_translations", "jit_refusals", "opt_versions", "opt_refused", "added_code", "gc_minor", "gc_cycles"]
PERF_EVENTS = "cycles,instructions,branch-misses,cache-misses"
# A cell whose load average (1 minute) exceeds this fraction of the hardware threads is flagged.
LOAD_WARN = float(os.environ.get("BENCH_LOAD_WARN", "0.5"))


PHARO_MICRO_RUNNER = """| bench t0 t1 out |
out := Stdio stdout.
bench := {cls} new.
out nextPutAll: 'awfy-ops {cls} ', bench ops printString; lf; flush.
1 to: {iterations} do: [:k |
  t0 := Time microsecondClockValue.
  (bench innerBenchmarkLoop: {inner}) ifFalse: [
    out nextPutAll: 'awfy-failed {cls}'; lf; flush. Smalltalk snapshot: false andQuit: true].
  t1 := Time microsecondClockValue.
  out nextPutAll: 'awfy-iteration {cls} ', k printString, ' ', (t1 - t0) printString, ' 0'; lf; flush].
out nextPutAll: 'awfy-done {cls}'; lf; flush.
Smalltalk snapshot: false andQuit: true"""


def foreign_command(impl, bench, iterations, inner, tmp):
    """Command and directory of another language: AWFY's code with AWFY's harness, or for Pharo
    our micro-benchmarks translated to a chunk-format script that prints our harness's lines."""
    if impl == "pharo":
        d = os.path.join(PHARO, "awfy")
        if not os.path.exists(os.path.join(d, "AWFY_Pharo.image")):
            raise SystemExit("pharo: run bench/pharo-setup.sh first")
        vm = [os.path.join(PHARO, "vm", "pharo"), "--headless", "AWFY_Pharo.image"]
        if bench in MICRO:
            sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
            sys.dont_write_bytecode = True
            import pharo_fileout
            texts = [(open(os.path.join(AWFY, "harness.st")).read(), {"AwfyBenchmark"}),
                     (open(os.path.join(MICRO_DIR, "micro.st")).read(), None)]
            script = os.path.join(tmp, "micro.st")
            with open(script, "w") as f:
                f.write(pharo_fileout.pharo_script(texts, "AwfyMicro"))
                f.write(pharo_fileout.chunk(PHARO_MICRO_RUNNER.format(cls=MICRO[bench], iterations=iterations, inner=inner)))
            return vm + ["st", script], d
        return vm + ["run.st", PHARO_NAMES[bench], str(iterations), str(inner)], d
    raise KeyError(impl)


def run_one(bench, impl, iterations, inner, cpus, timeout, perf=False, jit_stats=False, image_dir=None):
    if impl in FOREIGN:
        return run_foreign(bench, impl, iterations, inner, cpus, timeout, perf)
    cls = bench_class(bench)
    opts, env_extra, _ = IMPLEMENTATIONS[impl]
    env = dict(os.environ, ST_NO_WARMUP="1", **env_extra)
    if image_dir:
        env["ST_IMAGE_DIR"] = image_dir
    if jit_stats:
        env["VM_JIT_STATS"] = "1"
    with tempfile.TemporaryDirectory() as tmp:
        main = os.path.join(tmp, "main.st")
        with open(main, "w") as f:
            f.write(f"Eval [ AwfyRun run: #{cls} iterations: {iterations} inner: {inner} ]\n")
        timefile = os.path.join(tmp, "time")
        cmd = [ST] + opts + bench_files(bench, tmp) + [main]
        if os.path.exists("/usr/bin/time"):
            cmd = ["/usr/bin/time", "-o", timefile, "-f", "%e %M"] + cmd
        if cpus:
            cmd = ["taskset", "-c", cpus] + cmd
        perffile = os.path.join(tmp, "perf")
        if perf:
            cmd = ["perf", "stat", "-x,", "-o", perffile, "-e", PERF_EVENTS, "--"] + cmd
        load_before = load1()
        t0 = time.monotonic()
        try:
            p = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            return None, "timeout"
        wall = time.monotonic() - t0
        load_after = load1()
        counters = parse_perf(perffile) if perf and os.path.exists(perffile) else None
        rss = None
        if os.path.exists(timefile):
            fields = open(timefile).read().split()
            if len(fields) >= 2 and fields[-1].isdigit():
                rss = int(fields[-1])
    rows, ops, stats = [], 1, []
    for line in p.stdout.splitlines():
        m = ITERATION.match(line.strip())
        if m:
            rows.append((int(m.group(2)), int(m.group(3)), int(m.group(4))))
        m = OPS.match(line.strip())
        if m:
            ops = int(m.group(2))
        m = STATS.match(line.strip())
        if m:
            stats.append([int(x) for x in m.group(3).split()])
    if p.returncode != 0 or "awfy-done" not in p.stdout or len(rows) != iterations:
        tail = (p.stdout + p.stderr).strip().splitlines()[-3:]
        return None, "failed: " + " | ".join(tail)
    return {"rows": rows, "wall": wall, "rss_kb": rss, "ops": ops, "stats": stats, "load": (load_before, load_after),
            "perf": counters, "vm_jit": parse_jit_stats(p.stderr) if jit_stats else None}, None


def run_foreign(bench, impl, iterations, inner, cpus, timeout, perf):
    """AWFY's harness prints `Name: iterations=1 runtime: Nus` per iteration and `Total Runtime`
    at the end; a failed verification raises an error and never prints the latter."""
    with tempfile.TemporaryDirectory() as tmp:
        cmd, cwd = foreign_command(impl, bench, iterations, inner, tmp)
        timefile, perffile = os.path.join(tmp, "time"), os.path.join(tmp, "perf")
        if os.path.exists("/usr/bin/time"):
            cmd = ["/usr/bin/time", "-o", timefile, "-f", "%e %M"] + cmd
        if cpus:
            cmd = ["taskset", "-c", cpus] + cmd
        if perf:
            cmd = ["perf", "stat", "-x,", "-o", perffile, "-e", PERF_EVENTS, "--"] + cmd
        load_before = load1()
        t0 = time.monotonic()
        try:
            p = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            return None, "timeout"
        wall = time.monotonic() - t0
        load_after = load1()
        counters = parse_perf(perffile) if perf and os.path.exists(perffile) else None
        rss = None
        if os.path.exists(timefile):
            fields = open(timefile).read().split()
            if len(fields) >= 2 and fields[-1].isdigit():
                rss = int(fields[-1])
    rows, ops = [], 1
    for line in p.stdout.splitlines():
        m = AWFY_ITERATION.match(line.strip()) or ITERATION.match(line.strip())
        if m:
            rows.append((len(rows) + 1, int(m.group(2) if m.re is AWFY_ITERATION else m.group(3)), 0))
        m = OPS.match(line.strip())
        if m:
            ops = int(m.group(2))
    done = "awfy-done" in p.stdout if bench in MICRO else "Total Runtime" in p.stdout
    if p.returncode != 0 or not done or len(rows) != iterations:
        tail = (p.stdout + p.stderr).strip().splitlines()[-3:]
        return None, "failed: " + " | ".join(tail)
    return {"rows": rows, "wall": wall, "rss_kb": rss, "ops": ops, "stats": [], "load": (load_before, load_after),
            "perf": counters, "vm_jit": None}, None


def load1():
    try:
        return os.getloadavg()[0]
    except OSError:
        return None


def parse_perf(path):
    """perf stat -x, output; on hybrid CPUs (cpu_core/…/, cpu_atom/…/) the counts are summed."""
    out = {}
    for line in open(path):
        f = line.strip().split(",")
        if len(f) < 3 or not f[0] or f[0].startswith("<"):
            continue
        try:
            v = float(f[0])
        except ValueError:
            continue
        ev = re.sub(r"^[a-z_]+/(.*)/$", r"\1", f[2])
        out[ev] = out.get(ev, 0) + v
    return out


JIT_LINE = re.compile(r"jit: JitStats \{ regions: (\d+), compiled_instructions: (\d+), failed: (\d+), native_calls: (\d+), "
                      r"flushes: (\d+), compile_us: (\d+)")


def parse_jit_stats(stderr):
    """VM_JIT_STATS=1: the Cranelift JIT of the VM prints its statistics when a VM ends (summed)."""
    tot = {"regions": 0, "compiled_instructions": 0, "failed": 0, "flushes": 0, "compile_us": 0}
    found = False
    for m in JIT_LINE.finditer(stderr):
        found = True
        tot["regions"] += int(m.group(1))
        tot["compiled_instructions"] += int(m.group(2))
        tot["failed"] += int(m.group(3))
        tot["flushes"] += int(m.group(5))
        tot["compile_us"] += int(m.group(6))
    return tot if found else None


def summarize(runs, divisor):
    """Steady state = the second half of the iterations of each run. Times and instructions are
    divided by divisor: the inner iterations, or the operations of a micro-benchmark."""
    steady, steady_instr, first, startup = [], [], [], []
    for r in runs:
        rows = r["rows"]
        half = rows[len(rows) // 2:]
        steady += [us / divisor for _, us, _ in half]
        steady_instr += [ins / divisor for _, _, ins in half]
        first.append(rows[0][1] / divisor)
        startup.append(r["wall"] - sum(us for _, us, _ in rows) / 1e6)
    q = statistics.quantiles(steady, n=4) if len(steady) >= 2 else [steady[0]] * 3
    med = statistics.median(steady)
    rss = [r["rss_kb"] for r in runs if r["rss_kb"]]
    n = min(len(r["rows"]) for r in runs)
    curve = [statistics.median(r["rows"][k][1] / divisor for r in runs) for k in range(n)]
    run_medians = [statistics.median(us / divisor for _, us, _ in r["rows"][len(r["rows"]) // 2:]) for r in runs]
    loads = [x for r in runs for x in r["load"] if x is not None]
    extra = {}
    # harness counters: one line before the first iteration, then one after each
    stats = [r["stats"] for r in runs if r["stats"] and len(r["stats"]) == len(r["rows"]) + 1]
    if stats:
        # per-iteration deltas: the first iteration, and the mean over the steady half
        def steady_delta(st, k):
            n = len(st) - 1
            mid = n // 2
            return (st[n][k] - st[mid][k]) / (n - mid)
        first_d = [statistics.median(st[1][k] - st[0][k] for st in stats) for k in range(len(STAT_NAMES))]
        steady_d = [statistics.median(steady_delta(st, k) for st in stats) for k in range(len(STAT_NAMES))]
        extra["stats_first"] = dict(zip(STAT_NAMES, first_d))
        extra["stats_steady"] = dict(zip(STAT_NAMES, steady_d))
    perfs = [r["perf"] for r in runs if r.get("perf")]
    if perfs:
        extra["perf"] = {k: statistics.median(p.get(k, 0) for p in perfs) for k in perfs[0]}
        extra["perf_iterations"] = statistics.median(len(r["rows"]) for r in runs)
    jits = [r["vm_jit"] for r in runs if r.get("vm_jit")]
    if jits:
        extra["vm_jit"] = {k: statistics.median(j[k] for j in jits) for k in jits[0]}
    return {
        **extra,
        "curve": curve,
        "repeat_pct": 100 * (max(run_medians) - min(run_medians)) / statistics.median(run_medians) if len(runs) > 1 else None,
        "load": max(loads) if loads else None,
        "steady_us": med,
        "min_us": min(steady),
        "spread_pct": 100 * (q[2] - q[0]) / med if med else 0,
        "first_us": statistics.median(first),
        "instr": statistics.median(steady_instr),
        "startup_s": statistics.median(startup),
        "rss_mb": statistics.median(rss) / 1024 if rss else None,
    }


def divisor_of(bench, inner, runs):
    if bench in MICRO:
        return inner * runs[0]["ops"]
    return 1 if bench in PER_ITERATION or bench in SYSTEM else inner


def machine():
    info = {"date": datetime.datetime.now().isoformat(timespec="seconds"), "host": platform.machine(), "nproc": os.cpu_count()}
    try:
        info["load"] = " ".join(f"{x:.1f}" for x in os.getloadavg())
    except OSError:
        pass
    try:
        for line in open("/proc/cpuinfo"):
            if line.startswith("model name"):
                info["cpu"] = line.split(":", 1)[1].strip()
                break
    except OSError:
        pass
    try:
        info["rev"] = subprocess.run(["git", "-C", ROOT, "rev-parse", "--short", "HEAD"], capture_output=True, text=True).stdout.strip()
    except OSError:
        pass
    return info


def fmt_ms(us):
    return f"{us / 1000:.2f}"


def ratio_table(f, summary, benches, impls, ref, fmt, key="steady_us"):
    f.write("| benchmark | " + " | ".join(impls) + " |\n|---|" + "---:|" * len(impls) + "\n")
    for b in benches:
        base = summary.get((b, ref))
        cells = []
        for i in impls:
            s = summary.get((b, i))
            if not s or not s[key]:
                cells.append("—")
                continue
            ratio = f" ({s[key] / base[key]:.2f}×)" if base and i != ref and base[key] else ""
            cells.append(fmt(s[key]) + ratio)
        f.write(f"| {b} | " + " | ".join(cells) + " |\n")
    ratios = {}
    for i in impls:
        rs = [summary[(b, i)][key] / summary[(b, ref)][key] for b in benches
              if (b, i) in summary and (b, ref) in summary and summary[(b, ref)][key] and summary[(b, i)][key]]
        if rs:
            ratios[i] = statistics.geometric_mean(rs)
    f.write("| geometric mean | " + " | ".join(f"{ratios[i]:.2f}×" if i in ratios else "—" for i in impls) + " |\n\n")


def report(path, summary, benches, impls, ref, args, info, baseline):
    awfy = [b for b in benches if b not in MICRO and b not in SYSTEM]
    micro = [b for b in benches if b in MICRO]
    system = [b for b in benches if b in SYSTEM]
    # other languages run only AWFY: the other sections are relative to the first st configuration
    lref = ref if ref not in FOREIGN else next((i for i in impls if i not in FOREIGN), ref)
    limpls = [i for i in impls if i not in FOREIGN]
    with open(path, "w") as f:
        f.write("# Benchmark comparison\n\n")
        f.write(", ".join(f"{k}: {v}" for k, v in info.items()) + "\n\n")
        f.write(f"{args.iterations} iterations per run, {args.runs} run(s), steady state = median of the second half; "
                f"ratio = value / value of {ref} (lower is faster)"
                + (f"; {lref} for the sections other languages do not run" if lref != ref else "") + ".\n\n")
        if awfy:
            f.write("## Are We Fast Yet\n\nTimes in ms per inner iteration (per iteration for "
                    + ", ".join(sorted(PER_ITERATION)) + ").\n\n")
            ratio_table(f, summary, awfy, impls, ref, fmt_ms)
        if system:
            f.write("## System workloads\n\nTime of one execution of the bench's Eval, in ms.\n\n")
            ratio_table(f, summary, system, limpls, lref, fmt_ms)
            f.write("VM instructions per execution, millions (deterministic).\n\n")
            ratio_table(f, summary, system, limpls, lref, lambda ins: f"{ins / 1e6:.2f}", key="instr")
        if micro:
            f.write("## Mechanism micro-benchmarks\n\nTime per operation in ns (the loop turn included: see `loop`).\n\n")
            ratio_table(f, summary, micro, impls, ref, lambda us: f"{us * 1000:.1f}")
            f.write("VM instructions per operation (deterministic).\n\n")
            ratio_table(f, summary, micro, limpls, lref, lambda ins: f"{ins:.0f}", key="instr")
        if baseline:
            f.write(f"## Against the baseline {args.baseline}\n\nSteady time and VM instructions of this run / those of the baseline "
                    "(same benchmark and implementation; below 1 is faster now).\n\n")
            f.write("| benchmark | implementation | time now | time ratio | instr ratio |\n|---|---|---:|---:|---:|\n")
            for b in benches:
                for i in impls:
                    s, o = summary.get((b, i)), baseline.get((b, i))
                    if s and o and o["steady_us"] and o["instr"]:
                        unit = f"{s['steady_us'] * 1000:.1f} ns" if b in MICRO else f"{fmt_ms(s['steady_us'])} ms"
                        f.write(f"| {b} | {i} | {unit} | {s['steady_us'] / o['steady_us']:.2f} | {s['instr'] / o['instr']:.2f} |\n")
            f.write("\n")
        f.write("## Warm-up\n\nTime of iteration k (median over runs) divided by the steady time: 1.00 = steady "
                "state reached; above 1 the iteration still pays translation, optimization or cold caches.\n\n")
        n = max((len(s["curve"]) for s in summary.values()), default=0)
        ks = [k for k in (1, 2, 3, 4, 5, 7, 10, 15, 20, 30, 50) if k <= n]
        f.write("| benchmark | implementation | " + " | ".join(f"it {k}" for k in ks) + " |\n|---|---|" + "---:|" * len(ks) + "\n")
        for b in benches:
            for i in impls:
                s = summary.get((b, i))
                if s and s["steady_us"]:
                    f.write(f"| {b} | {i} | " + " | ".join(f"{s['curve'][k - 1] / s['steady_us']:.2f}" if k <= len(s["curve"]) else ""
                                                        for k in ks) + " |\n")
        f.write("\n")
        cells = [(b, i, summary[(b, i)]) for b in benches for i in impls if (b, i) in summary]
        busy = [(b, i, s["load"]) for b, i, s in cells if s["load"] is not None and s["load"] > LOAD_WARN * (os.cpu_count() or 1)]
        f.write("## Noise\n\n")
        f.write(f"Load average (1 minute) recorded before and after each process; threshold {LOAD_WARN:.2f} × {os.cpu_count()} threads. ")
        if busy:
            f.write(f"**{len(busy)} of {len(cells)} cells ran on a busy machine** (highest load "
                    f"{max(x[2] for x in busy):.1f}): trust their VM instructions, not their times.\n\n")
        else:
            f.write("No cell above it.\n\n")
        if args.runs > 1:
            f.write("Repeatability: difference between the steady medians of the runs of a cell / their median "
                    "(`repeat` in the details); runs were interleaved across implementations.\n\n")
        if any("stats_first" in s for _, _, s in cells):
            f.write("## Method JIT, optimizer and GC work\n\nCounters of the harness: method JIT translations and refusals, "
                    "optimized versions made and refused or failed, VM code added (instructions), minor collections, old-space marking cycles; "
                    "during the first iteration / per steady iteration.\n\n")
            f.write("| benchmark | implementation | translations | refusals | opt. versions | opt. refused | added code | minor GCs | old-space cycles |\n"
                    "|---|---|---:|---:|---:|---:|---:|---:|---:|\n")
            for b, i, s in cells:
                if "stats_first" in s:
                    a, z = s["stats_first"], s["stats_steady"]
                    f.write(f"| {b} | {i} | " + " | ".join(f"{a[k]:.0f} / {z[k]:.1f}" for k in STAT_NAMES) + " |\n")
            f.write("\n")
        if any("vm_jit" in s for _, _, s in cells):
            f.write("## Cranelift JIT of the VM (VM_JIT_STATS=1)\n\nWhole process: regions compiled, VM instructions in them, "
                    "failures, flushes (all native code dropped), compile time (includes regions taken from the native code cache).\n\n")
            f.write("| benchmark | implementation | regions | instructions | failed | flushes | compile ms |\n|---|---|---:|---:|---:|---:|---:|\n")
            for b, i, s in cells:
                if "vm_jit" in s:
                    j = s["vm_jit"]
                    f.write(f"| {b} | {i} | {j['regions']:.0f} | {j['compiled_instructions']:.0f} | {j['failed']:.0f} | {j['flushes']:.0f} | {j['compile_us'] / 1000:.0f} |\n")
            f.write("\n")
        if any("perf" in s for _, _, s in cells):
            f.write("## Hardware counters (perf stat)\n\nWhole process (start-up included), median over runs; "
                    "on hybrid CPUs the core and atom counts are summed.\n\n")
            f.write("| benchmark | implementation | Gcycles | Ginstr | IPC | branch misses / kinstr | cache misses / kinstr |\n"
                    "|---|---|---:|---:|---:|---:|---:|\n")
            for b, i, s in cells:
                if "perf" in s:
                    pc = s["perf"]
                    cyc, ins = pc.get("cycles", 0), pc.get("instructions", 0)
                    ipc = f"{ins / cyc:.2f}" if cyc else "—"
                    bm = f"{1000 * pc.get('branch-misses', 0) / ins:.2f}" if ins else "—"
                    cm = f"{1000 * pc.get('cache-misses', 0) / ins:.2f}" if ins else "—"
                    f.write(f"| {b} | {i} | {cyc / 1e9:.2f} | {ins / 1e9:.2f} | {ipc} | {bm} | {cm} |\n")
            f.write("\n")
        f.write("Details: steady, min and first iteration (ms per unit; µs per operation for micro-benchmarks), spread "
                "(interquartile range / median), VM instructions per unit (millions; units for micro-benchmarks), "
                "start-up and exit outside the iterations (s), peak RSS (MB), difference between runs, highest load average.\n\n")
        f.write("| benchmark | implementation | steady | min | first | spread | Minstr | start-up | RSS | repeat | load |\n"
                "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|\n")
        for b in benches:
            for i in impls:
                s = summary.get((b, i))
                if s:
                    rss = f"{s['rss_mb']:.0f}" if s["rss_mb"] else "—"
                    instr = "—" if not s["instr"] else f"{s['instr']:.0f}" if b in MICRO else f"{s['instr'] / 1e6:.2f}"
                    t = (lambda us: f"{us:.3f}") if b in MICRO else fmt_ms
                    f.write(f"| {b} | {i} | {t(s['steady_us'])} | {t(s['min_us'])} | {t(s['first_us'])} | "
                            f"{s['spread_pct']:.0f} % | {instr} | {s['startup_s']:.2f} | {rss} | "
                            + ("—" if s["repeat_pct"] is None else f"{s['repeat_pct']:.0f} %") + " | "
                            + ("—" if s["load"] is None else f"{s['load']:.1f}") + " |\n")


STARTUP_SCENARIOS = {
    "warm": "image and native code cache already written by an earlier launch (the usual start)",
    "no-native-cache": "same image, ST_NO_NATIVE_CACHE=1: every VM region compiled again",
    "cold-image": "empty image directory: the kernel object is loaded and the image written",
    "after-warm": "image directory prepared by st --warm (native code of representative programs)",
}


def startup(impls, runs, out, cpus):
    """Wall time of st on a one-line script, per implementation and scenario (--startup). Image
    directories are private (ST_IMAGE_DIR under OUT), never ~/.st/images; ST_NO_WARMUP is not set:
    this is the start a user gets."""
    import shutil
    script = os.path.join(out, "startup.st")
    with open(script, "w") as f:
        f.write("Eval [ Transcript showCr: 'ready' ]\n")
    rows = []
    for impl in impls:
        opts, env_extra, _ = IMPLEMENTATIONS[impl]

        def launch(imgdir, extra=None, args=None):
            env = dict(os.environ, ST_IMAGE_DIR=imgdir, **env_extra, **(extra or {}))
            env.pop("ST_NO_WARMUP", None)
            cmd = [ST] + opts + (args or [script])
            if cpus:
                cmd = ["taskset", "-c", cpus] + cmd
            t0 = time.monotonic()
            p = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=600)
            t = time.monotonic() - t0
            if args is None and "ready" not in p.stdout:
                raise RuntimeError(f"{impl}: start-up script failed: {(p.stdout + p.stderr)[-300:]}")
            return t
        base = os.path.join(out, "images-" + impl)
        shutil.rmtree(base, ignore_errors=True)
        warm_dir, prepared = os.path.join(base, "warm"), os.path.join(base, "after-warm")
        os.makedirs(warm_dir)
        os.makedirs(prepared)
        launch(warm_dir)
        t_prepare = launch(prepared, args=["--warm"])
        launch(prepared)
        for scenario in STARTUP_SCENARIOS:
            times = []
            for r in range(runs):
                if scenario == "warm":
                    times.append(launch(warm_dir))
                elif scenario == "no-native-cache":
                    times.append(launch(warm_dir, {"ST_NO_NATIVE_CACHE": "1"}))
                elif scenario == "cold-image":
                    cold = os.path.join(base, f"cold-{r}")
                    os.makedirs(cold)
                    times.append(launch(cold))
                    shutil.rmtree(cold, ignore_errors=True)
                else:
                    times.append(launch(prepared))
            rows.append((impl, scenario, statistics.median(times), min(times)))
            print(f"startup {impl:12} {scenario:16} median {statistics.median(times):6.2f} s  min {min(times):6.2f} s", flush=True)
        rows.append((impl, "st --warm itself", t_prepare, t_prepare))
        shutil.rmtree(base, ignore_errors=True)
    with open(os.path.join(out, "startup.csv"), "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["implementation", "scenario", "median_s", "min_s"])
        w.writerows(rows)
    with open(os.path.join(out, "startup.md"), "w") as f:
        f.write("# Start-up\n\n" + ", ".join(f"{k}: {v}" for k, v in machine().items()) + "\n\n")
        f.write(f"Wall time of `st` on a one-line script, {runs} launch(es) per cell, median (min), seconds.\n\n")
        for sc, d in STARTUP_SCENARIOS.items():
            f.write(f"- **{sc}**: {d}\n")
        f.write("\n| implementation | " + " | ".join(STARTUP_SCENARIOS) + " | st --warm itself |\n|---|"
                + "---:|" * (len(STARTUP_SCENARIOS) + 1) + "\n")
        for impl in impls:
            cells = {sc: (med, mn) for i, sc, med, mn in rows if i == impl}
            f.write(f"| {impl} | " + " | ".join(f"{cells[sc][0]:.2f} ({cells[sc][1]:.2f})" for sc in STARTUP_SCENARIOS)
                    + f" | {cells['st --warm itself'][0]:.1f} |\n")
    print(f"report: {os.path.join(out, 'startup.md')}")


SVG_COLORS = ["#4269d0", "#efb118", "#ff725c", "#6cc5b0", "#3ca951", "#ff8ab7", "#a463f2", "#97bbf5"]


def svg_text(x, y, text, anchor="start", size=11):
    text = str(text).replace("&", "&amp;").replace("<", "&lt;")
    return f'<text x="{x:.1f}" y="{y:.1f}" font-size="{size}" text-anchor="{anchor}" font-family="sans-serif">{text}</text>'


def charts(out, summary, benches, impls, ref):
    """ratios.svg: steady time / time of the reference, one group of bars per benchmark (log scale);
    warmup.svg: iteration time / steady time against the iteration, one panel per benchmark."""
    import math
    rows = [b for b in benches if (b, ref) in summary]
    if not rows:
        return
    bar, gap, left, width = 9, 8, 150, 420
    vals = [summary[(b, i)]["steady_us"] / summary[(b, ref)]["steady_us"] for b in rows for i in impls if (b, i) in summary]
    lo, hi = min(vals + [1]) / 1.2, max(vals + [1]) * 1.2
    x = lambda v: left + width * (math.log(v) - math.log(lo)) / (math.log(hi) - math.log(lo))
    h = 40 + len(rows) * (len(impls) * bar + gap) + 20 * len(impls)
    el = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{left + width + 40}" height="{h}">',
          svg_text(left, 14, f"steady time / {ref} (log scale, lower is faster)")]
    for v in (0.1, 0.2, 0.5, 1, 2, 5, 10, 20, 50, 100):
        if lo <= v <= hi:
            el.append(f'<line x1="{x(v):.1f}" y1="22" x2="{x(v):.1f}" y2="{h - 20 * len(impls) - 10}" stroke="#ccc"/>')
            el.append(svg_text(x(v), h - 20 * len(impls), f"{v:g}×", "middle", 10))
    y = 28
    for b in rows:
        el.append(svg_text(left - 6, y + len(impls) * bar / 2 + 4, b, "end"))
        for k, i in enumerate(impls):
            if (b, i) in summary:
                v = summary[(b, i)]["steady_us"] / summary[(b, ref)]["steady_us"]
                x0, x1 = x(min(v, 1)), x(max(v, 1))
                el.append(f'<rect x="{x0:.1f}" y="{y + k * bar}" width="{max(x1 - x0, 1):.1f}" height="{bar - 1}" fill="{SVG_COLORS[k % 8]}"/>')
        y += len(impls) * bar + gap
    for k, i in enumerate(impls):
        yy = h - 20 * (len(impls) - k) + 12
        el.append(f'<rect x="{left}" y="{yy - 9}" width="10" height="10" fill="{SVG_COLORS[k % 8]}"/>')
        el.append(svg_text(left + 14, yy, i))
    el.append("</svg>")
    with open(os.path.join(out, "ratios.svg"), "w") as f:
        f.write("\n".join(el) + "\n")
    # warm-up curves
    pw, ph, cols = 220, 120, 3
    curved = [b for b in benches if any((b, i) in summary and len(summary[(b, i)]["curve"]) > 1 for i in impls)]
    if not curved:
        return
    nrows = (len(curved) + cols - 1) // cols
    el = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{cols * (pw + 30) + 20}" height="{nrows * (ph + 40) + 30 + 16 * len(impls)}">',
          svg_text(10, 14, "iteration time / steady time (log scale, capped at 20) against the iteration")]
    for n, b in enumerate(curved):
        ox, oy = 30 + (n % cols) * (pw + 30), 30 + (n // cols) * (ph + 40)
        el.append(f'<rect x="{ox}" y="{oy}" width="{pw}" height="{ph}" fill="none" stroke="#999"/>')
        el.append(svg_text(ox + pw / 2, oy - 4, b, "middle"))
        ymax = math.log(20)
        yv = lambda r: oy + ph - ph * (math.log(min(max(r, 0.5), 20)) - math.log(0.5)) / (ymax - math.log(0.5))
        el.append(f'<line x1="{ox}" y1="{yv(1):.1f}" x2="{ox + pw}" y2="{yv(1):.1f}" stroke="#ccc"/>')
        for k, i in enumerate(impls):
            s = summary.get((b, i))
            if not s or not s["steady_us"] or len(s["curve"]) < 2:
                continue
            c = s["curve"]
            pts = " ".join(f"{ox + pw * j / (len(c) - 1):.1f},{yv(v / s['steady_us']):.1f}" for j, v in enumerate(c))
            el.append(f'<polyline points="{pts}" fill="none" stroke="{SVG_COLORS[k % 8]}" stroke-width="1.5"/>')
    yy = 30 + nrows * (ph + 40)
    for k, i in enumerate(impls):
        el.append(f'<rect x="30" y="{yy + 16 * k}" width="10" height="10" fill="{SVG_COLORS[k % 8]}"/>')
        el.append(svg_text(44, yy + 16 * k + 9, i))
    el.append("</svg>")
    with open(os.path.join(out, "warmup.svg"), "w") as f:
        f.write("\n".join(el) + "\n")

# Deterministic ratchet (step 7 of the epic, CI job "bench"): the AWFY benchmarks counted in VM
# instructions, compared with bench/awfy-baseline.txt like bench/check.sh does for bench/*.st.
RATCHET_FILE = os.path.join(ROOT, "bench", "awfy-baseline.txt")
RATCHET_IMPLS = ["st-interp", "st-jit1"]
RATCHET_ITERATIONS = 2


def ratchet(update, jobs, timeout):
    """--ratchet: every AWFY benchmark but the heavy ones, in st-interp and st-jit1, two iterations
    per process. Keys: NAME/IMPL (VM instructions of the second iteration, the code as it runs once
    translated) and NAME/st-jit1/first (the first iteration: translation work included). The counts
    do not depend on load or on the machine, but they do on the image: one uncounted launch per
    implementation writes a private image (ST_IMAGE_DIR) before the counted processes, which run
    in parallel (jobs). A key above its reference by more than BENCH_THRESHOLD % (3) fails."""
    import concurrent.futures
    import shutil
    threshold = float(os.environ.get("BENCH_THRESHOLD", "3"))
    benches = GROUPS["awfy"]
    imgdir = tempfile.mkdtemp(prefix="awfy-ratchet-")
    try:
        for i in RATCHET_IMPLS:
            os.makedirs(os.path.join(imgdir, i))
            _, err = run_one(benches[0], i, 1, bench_inner(benches[0]), "", timeout, image_dir=os.path.join(imgdir, i))
            if err:
                sys.exit(f"ratchet: {benches[0]} {i}: {err}")
        cells = [(b, i) for b in benches for i in RATCHET_IMPLS]
        with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as ex:
            futures = {c: ex.submit(run_one, c[0], c[1], RATCHET_ITERATIONS, bench_inner(c[0]), "", timeout,
                                    image_dir=os.path.join(imgdir, c[1])) for c in cells}
            results = {c: f.result() for c, f in futures.items()}
    finally:
        shutil.rmtree(imgdir, ignore_errors=True)
    current, status = {}, 0
    for (b, i), (res, err) in results.items():
        if err:
            print(f"ratchet: {b} {i}: {err}", file=sys.stderr)
            status = 1
            continue
        rows = res["rows"]
        current[f"{b}/{i}"] = rows[-1][2]
        if i != "st-interp":
            current[f"{b}/{i}/first"] = rows[0][2]
    if update:
        if status:
            sys.exit("ratchet: not updated, a benchmark failed")
        with open(RATCHET_FILE, "w") as f:
            f.write("# VM instructions per AWFY iteration (./bench/compare.py --ratchet --update; docs/benchmarks.md)\n")
            for k, v in current.items():
                f.write(f"{k} {v}\n")
        print(f"ratchet: {RATCHET_FILE} rewritten ({len(current)} keys)")
        return status
    base = {}
    if os.path.exists(RATCHET_FILE):
        for line in open(RATCHET_FILE):
            f = line.split()
            if len(f) == 2 and not line.startswith("#"):
                base[f[0]] = int(f[1])
    bad = False
    for k, now in current.items():
        if k not in base:
            print(f"{k:28} {now:12d}   (new, no reference)")
            continue
        d = (now - base[k]) * 100.0 / base[k]
        flag = "  <-- REGRESSION" if d > threshold else ("  (improvement: update the reference)" if d < -threshold else "")
        print(f"{k:28} {now:12d}   reference {base[k]:12d}   {d:+6.2f} %{flag}")
        bad = bad or d > threshold
    for k in base:
        if k not in current:
            print(f"{k:28} missing (failed or removed)")
            bad = True
    if bad:
        print(f"regression above {threshold} %: see above (an intended change: ./bench/compare.py --ratchet --update)")
    return 1 if bad or status else 0


def read_summary(directory):
    """summary.csv of an earlier run (--baseline): (benchmark, implementation) -> numbers."""
    out = {}
    with open(os.path.join(directory, "summary.csv"), newline="") as f:
        for row in csv.DictReader(f):
            out[(row["benchmark"], row["implementation"])] = {k: float(v) for k, v in row.items()
                                                              if k not in ("benchmark", "implementation") and v != ""}
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-b", "--bench", default="awfy",
                    help="comma-separated benchmarks or groups: awfy (every AWFY benchmark but " + ",".join(sorted(HEAVY))
                    + ", the default), micro, system")
    ap.add_argument("-i", "--impl", default=DEFAULT_IMPLS, help="comma-separated implementations")
    ap.add_argument("-n", "--iterations", type=int, default=20, help="iterations per process (20)")
    ap.add_argument("-r", "--runs", type=int, default=1, help="processes per benchmark x implementation (1)")
    ap.add_argument("--inner", type=int, help="inner iterations, for every benchmark (default: per benchmark)")
    ap.add_argument("--ref", help="reference implementation of the ratios (default: the first one)")
    ap.add_argument("--cpus", default=os.environ.get("BENCH_CPUS", ""), help="taskset CPU list, e.g. 2,4 ($BENCH_CPUS)")
    ap.add_argument("--timeout", type=int, default=170, help="seconds per process (170)")
    ap.add_argument("-o", "--out", default=os.path.join(ROOT, "target", "bench-compare"))
    ap.add_argument("--no-build", action="store_true", help="do not run cargo build --release --bin st")
    ap.add_argument("--st", help="st binary to run (default target/release/st; implies --no-build), e.g. a build of another branch")
    ap.add_argument("--baseline", help="directory of an earlier run: report time and instruction ratios against its summary.csv")
    ap.add_argument("--startup", type=int, metavar="N", help="measure start-up instead (N launches per scenario), see STARTUP_SCENARIOS")
    ap.add_argument("--perf", action="store_true", help="hardware counters of each process with perf stat (" + PERF_EVENTS + ")")
    ap.add_argument("--jit-stats", action="store_true", help="VM_JIT_STATS=1: regions and compile time of the VM's Cranelift JIT")
    ap.add_argument("--ratchet", action="store_true", help="deterministic ratchet: AWFY VM instructions in "
                    + ",".join(RATCHET_IMPLS) + " against bench/awfy-baseline.txt (CI job bench)")
    ap.add_argument("--update", action="store_true", help="with --ratchet: rewrite bench/awfy-baseline.txt")
    ap.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 1, help="with --ratchet: parallel processes (one per thread)")
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args()
    if args.list:
        for b, (c, n) in BENCHMARKS.items():
            print(f"bench {b:18} {c:24} inner {n}" + (" (heavy: only with -b)" if b in HEAVY else ""))
        for b, c in MICRO.items():
            print(f"micro {b:18} {c:24} inner {MICRO_INNER}")
        for b, d in SYSTEM.items():
            print(f"system {b:17} bench/{b}.st: {d}")
        for i, (o, e, d) in IMPLEMENTATIONS.items():
            print(f"impl  {i:12} {' '.join((o or []) + [k + '=' + v for k, v in e.items()]):40} {d}")
        return 0
    benches = []
    for b in args.bench.split(","):
        for x in GROUPS.get(b, [b] if b else []):
            if x not in BENCHMARKS and x not in MICRO and x not in SYSTEM:
                sys.exit(f"unknown benchmark {x} (--list)")
            if x not in benches:
                benches.append(x)
    impls = [i for i in args.impl.split(",") if i]
    for i in impls:
        if i not in IMPLEMENTATIONS:
            sys.exit(f"unknown implementation {i} (--list)")
    ref = args.ref or ("pharo" if "pharo" in impls else impls[0])
    if args.st:
        global ST
        ST = os.path.abspath(args.st)
        args.no_build = True
    baseline = read_summary(args.baseline) if args.baseline else None
    if not args.no_build:
        subprocess.run(["cargo", "build", "-q", "--release", "--bin", "st"], cwd=ROOT, check=True)
    if args.ratchet:
        return ratchet(args.update, args.jobs, args.timeout)
    os.makedirs(args.out, exist_ok=True)
    if args.startup:
        startup([i for i in impls if i not in FOREIGN], args.startup, args.out, args.cpus)
        return 0
    info = machine()
    # one uncounted launch per implementation fills the image and native code caches
    for i in impls:
        if i not in FOREIGN or benches[0] not in SYSTEM:
            run_one(benches[0], i, 1, bench_inner(benches[0]), args.cpus, args.timeout)
    summary, status = {}, 0
    allruns = {}
    with open(os.path.join(args.out, "results.csv"), "w", newline="") as raw:
        w = csv.writer(raw)
        w.writerow(["benchmark", "implementation", "run", "iteration", "inner", "microseconds", "vm_instructions", "process_s", "rss_kb",
                    "load_before", "load_after"])
        for b in benches:
            inner = args.inner or bench_inner(b)
            iterations = min(args.iterations, HEAVY_MAX_ITERATIONS) if b in HEAVY else args.iterations
            timeout = max(args.timeout, 600) if b in HEAVY else args.timeout
            # interleaved: run r of every implementation before run r + 1 of any, so that a change
            # of the machine's load hits all implementations alike
            for r in range(args.runs):
                for i in impls:
                    if i in FOREIGN and b in SYSTEM:
                        continue
                    res, err = run_one(b, i, iterations, inner, args.cpus, timeout, args.perf, args.jit_stats)
                    if err:
                        print(f"{b:12} {i:12} {err}", file=sys.stderr)
                        status = 1
                        continue
                    allruns.setdefault((b, i), []).append(res)
                    lb, la = res["load"]
                    for k, us, ins in res["rows"]:
                        w.writerow([b, i, r + 1, k, inner, us, ins, f"{res['wall']:.3f}", res["rss_kb"] or "",
                                    "" if lb is None else f"{lb:.2f}", "" if la is None else f"{la:.2f}"])
            for i in impls:
                runs = allruns.get((b, i))
                if runs:
                    s = summarize(runs, divisor_of(b, inner, runs))
                    summary[(b, i)] = s
                    busy = " BUSY" if s["load"] is not None and s["load"] > LOAD_WARN * (os.cpu_count() or 1) else ""
                    if b in MICRO:
                        print(f"{b:18} {i:12} steady {s['steady_us'] * 1000:9.1f} ns/op  first {s['first_us'] * 1000:9.1f} ns/op  "
                              f"spread {s['spread_pct']:4.0f} %  " + (f"{s['instr']:8.0f} instr/op" if s["instr"] else "") + busy, flush=True)
                    else:
                        instr = f"{s['instr'] / 1e6:8.2f} Minstr" if s["instr"] else ""
                        print(f"{b:18} {i:12} steady {fmt_ms(s['steady_us']):>9} ms  first {fmt_ms(s['first_us']):>9} ms  "
                              f"spread {s['spread_pct']:4.0f} %  {instr}{busy}", flush=True)
    with open(os.path.join(args.out, "summary.csv"), "w", newline="") as f:
        w = csv.writer(f)
        keys = ["steady_us", "min_us", "spread_pct", "first_us", "instr", "startup_s", "rss_mb", "repeat_pct", "load"]
        w.writerow(["benchmark", "implementation"] + keys)
        for (b, i), s in summary.items():
            w.writerow([b, i] + [s[k] if s[k] is not None else "" for k in keys])
    with open(os.path.join(args.out, "results.json"), "w") as f:
        json.dump({"machine": info, "arguments": {k: v for k, v in vars(args).items()},
                   "cells": [{"benchmark": b, "implementation": i, "summary": summary.get((b, i)), "runs": runs}
                             for (b, i), runs in allruns.items()]}, f, indent=1)
    report(os.path.join(args.out, "report.md"), summary, benches, impls, ref, args, info, baseline)
    charts(args.out, summary, benches, impls, ref)
    print(f"report: {os.path.join(args.out, 'report.md')}")
    return status


if __name__ == "__main__":
    sys.exit(main())
