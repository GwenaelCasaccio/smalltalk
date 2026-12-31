#!/usr/bin/env python3
"""Cross-configuration benchmark driver (epic "Benchmark the interpreter, the method JIT and the
adaptive optimizer against other languages"; guide docs/benchmarks.md).

Runs a matrix benchmark x implementation x run, parses one line per iteration, and writes
  OUT/results.csv  one row per iteration (raw data)
  OUT/summary.csv  one row per benchmark x implementation
  OUT/report.md    Markdown tables, normalized against a reference implementation
OUT defaults to target/bench-compare.

Implementations are named configurations: the st ones below; other languages come in a later
step of the epic. Only the standard library is used (run it with python3 -I).

  ./bench/compare.py                                   # default matrix
  ./bench/compare.py -b bounce,sieve -i st-interp,st-jit -n 30 -r 3
  ./bench/compare.py --list                            # benchmarks and implementations
"""

import argparse
import csv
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
}
DEFAULT_IMPLS = "st-interp,st-jit,st-opt"

ITERATION = re.compile(r"^awfy-iteration (\S+) (\d+) (\d+) (\d+)$")
OPS = re.compile(r"^awfy-ops (\S+) (\d+)$")


def run_one(bench, impl, iterations, inner, cpus, timeout):
    cls = bench_class(bench)
    opts, env_extra, _ = IMPLEMENTATIONS[impl]
    env = dict(os.environ, ST_NO_WARMUP="1", **env_extra)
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
        t0 = time.monotonic()
        try:
            p = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            return None, "timeout"
        wall = time.monotonic() - t0
        rss = None
        if os.path.exists(timefile):
            fields = open(timefile).read().split()
            if len(fields) >= 2 and fields[-1].isdigit():
                rss = int(fields[-1])
    rows, ops = [], 1
    for line in p.stdout.splitlines():
        m = ITERATION.match(line.strip())
        if m:
            rows.append((int(m.group(2)), int(m.group(3)), int(m.group(4))))
        m = OPS.match(line.strip())
        if m:
            ops = int(m.group(2))
    if p.returncode != 0 or "awfy-done" not in p.stdout or len(rows) != iterations:
        tail = (p.stdout + p.stderr).strip().splitlines()[-3:]
        return None, "failed: " + " | ".join(tail)
    return {"rows": rows, "wall": wall, "rss_kb": rss, "ops": ops}, None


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
    return {
        "curve": curve,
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
            if not s:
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
    with open(path, "w") as f:
        f.write("# Benchmark comparison\n\n")
        f.write(", ".join(f"{k}: {v}" for k, v in info.items()) + "\n\n")
        f.write(f"{args.iterations} iterations per run, {args.runs} run(s), steady state = median of the second half; "
                f"ratio = value / value of {ref} (lower is faster).\n\n")
        if awfy:
            f.write("## Are We Fast Yet\n\nTimes in ms per inner iteration (per iteration for "
                    + ", ".join(sorted(PER_ITERATION)) + ").\n\n")
            ratio_table(f, summary, awfy, impls, ref, fmt_ms)
        if system:
            f.write("## System workloads\n\nTime of one execution of the bench's Eval, in ms.\n\n")
            ratio_table(f, summary, system, impls, ref, fmt_ms)
            f.write("VM instructions per execution, millions (deterministic).\n\n")
            ratio_table(f, summary, system, impls, ref, lambda ins: f"{ins / 1e6:.2f}", key="instr")
        if micro:
            f.write("## Mechanism micro-benchmarks\n\nTime per operation in ns (the loop turn included: see `loop`).\n\n")
            ratio_table(f, summary, micro, impls, ref, lambda us: f"{us * 1000:.1f}")
            f.write("VM instructions per operation (deterministic).\n\n")
            ratio_table(f, summary, micro, impls, ref, lambda ins: f"{ins:.0f}", key="instr")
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
        f.write("Details: steady, min and first iteration (ms per unit; µs per operation for micro-benchmarks), spread "
                "(interquartile range / median), VM instructions per unit (millions; units for micro-benchmarks), "
                "start-up and exit outside the iterations (s), peak RSS (MB).\n\n")
        f.write("| benchmark | implementation | steady | min | first | spread | Minstr | start-up | RSS |\n|---|---|---:|---:|---:|---:|---:|---:|---:|\n")
        for b in benches:
            for i in impls:
                s = summary.get((b, i))
                if s:
                    rss = f"{s['rss_mb']:.0f}" if s["rss_mb"] else "—"
                    instr = f"{s['instr']:.0f}" if b in MICRO else f"{s['instr'] / 1e6:.2f}"
                    t = (lambda us: f"{us:.3f}") if b in MICRO else fmt_ms
                    f.write(f"| {b} | {i} | {t(s['steady_us'])} | {t(s['min_us'])} | {t(s['first_us'])} | "
                            f"{s['spread_pct']:.0f} % | {instr} | {s['startup_s']:.2f} | {rss} |\n")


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
            print(f"impl  {i:12} {' '.join(o + [k + '=' + v for k, v in e.items()]):40} {d}")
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
    ref = args.ref or impls[0]
    if args.st:
        global ST
        ST = os.path.abspath(args.st)
        args.no_build = True
    baseline = read_summary(args.baseline) if args.baseline else None
    if not args.no_build:
        subprocess.run(["cargo", "build", "-q", "--release", "--bin", "st"], cwd=ROOT, check=True)
    os.makedirs(args.out, exist_ok=True)
    if args.startup:
        startup(impls, args.startup, args.out, args.cpus)
        return 0
    info = machine()
    # one uncounted launch per implementation fills the image and native code caches
    for i in impls:
        run_one(benches[0], i, 1, bench_inner(benches[0]), args.cpus, args.timeout)
    summary, status = {}, 0
    with open(os.path.join(args.out, "results.csv"), "w", newline="") as raw:
        w = csv.writer(raw)
        w.writerow(["benchmark", "implementation", "run", "iteration", "inner", "microseconds", "vm_instructions", "process_s", "rss_kb"])
        for b in benches:
            inner = args.inner or bench_inner(b)
            iterations = min(args.iterations, HEAVY_MAX_ITERATIONS) if b in HEAVY else args.iterations
            for i in impls:
                runs = []
                for r in range(args.runs):
                    res, err = run_one(b, i, iterations, inner, args.cpus, max(args.timeout, 600) if b in HEAVY else args.timeout)
                    if err:
                        print(f"{b:12} {i:12} {err}", file=sys.stderr)
                        status = 1
                        continue
                    runs.append(res)
                    for k, us, ins in res["rows"]:
                        w.writerow([b, i, r + 1, k, inner, us, ins, f"{res['wall']:.3f}", res["rss_kb"] or ""])
                if runs:
                    s = summarize(runs, divisor_of(b, inner, runs))
                    summary[(b, i)] = s
                    if b in MICRO:
                        print(f"{b:18} {i:12} steady {s['steady_us'] * 1000:9.1f} ns/op  first {s['first_us'] * 1000:9.1f} ns/op  "
                              f"spread {s['spread_pct']:4.0f} %  {s['instr']:8.0f} instr/op", flush=True)
                    else:
                        print(f"{b:18} {i:12} steady {fmt_ms(s['steady_us']):>9} ms  first {fmt_ms(s['first_us']):>9} ms  "
                              f"spread {s['spread_pct']:4.0f} %  {s['instr'] / 1e6:8.2f} Minstr", flush=True)
    with open(os.path.join(args.out, "summary.csv"), "w", newline="") as f:
        w = csv.writer(f)
        keys = ["steady_us", "min_us", "spread_pct", "first_us", "instr", "startup_s", "rss_mb"]
        w.writerow(["benchmark", "implementation"] + keys)
        for (b, i), s in summary.items():
            w.writerow([b, i] + [s[k] if s[k] is not None else "" for k in keys])
    report(os.path.join(args.out, "report.md"), summary, benches, impls, ref, args, info, baseline)
    print(f"report: {os.path.join(args.out, 'report.md')}")
    return status


if __name__ == "__main__":
    sys.exit(main())
