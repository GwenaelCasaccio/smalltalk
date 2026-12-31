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


def run_one(bench, impl, iterations, inner, cpus, timeout):
    cls, _ = BENCHMARKS[bench]
    opts, env_extra, _ = IMPLEMENTATIONS[impl]
    env = dict(os.environ, ST_NO_WARMUP="1", **env_extra)
    with tempfile.TemporaryDirectory() as tmp:
        main = os.path.join(tmp, "main.st")
        with open(main, "w") as f:
            f.write(f"Eval [ AwfyRun run: #{cls} iterations: {iterations} inner: {inner} ]\n")
        timefile = os.path.join(tmp, "time")
        cmd = [ST] + opts + [os.path.join(AWFY, "harness.st"), os.path.join(AWFY, "core.st"), os.path.join(AWFY, bench + ".st"), main]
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
    rows = []
    for line in p.stdout.splitlines():
        m = ITERATION.match(line.strip())
        if m:
            rows.append((int(m.group(2)), int(m.group(3)), int(m.group(4))))
    if p.returncode != 0 or "awfy-done" not in p.stdout or len(rows) != iterations:
        tail = (p.stdout + p.stderr).strip().splitlines()[-3:]
        return None, "failed: " + " | ".join(tail)
    return {"rows": rows, "wall": wall, "rss_kb": rss}, None


def summarize(runs, inner):
    """Steady state = the second half of the iterations of each run."""
    steady, steady_instr, first, startup = [], [], [], []
    for r in runs:
        rows = r["rows"]
        half = rows[len(rows) // 2:]
        steady += [us / inner for _, us, _ in half]
        steady_instr += [ins / inner for _, _, ins in half]
        first.append(rows[0][1] / inner)
        startup.append(r["wall"] - sum(us for _, us, _ in rows) / 1e6)
    q = statistics.quantiles(steady, n=4) if len(steady) >= 2 else [steady[0]] * 3
    med = statistics.median(steady)
    rss = [r["rss_kb"] for r in runs if r["rss_kb"]]
    return {
        "steady_us": med,
        "min_us": min(steady),
        "spread_pct": 100 * (q[2] - q[0]) / med if med else 0,
        "first_us": statistics.median(first),
        "instr": statistics.median(steady_instr),
        "startup_s": statistics.median(startup),
        "rss_mb": statistics.median(rss) / 1024 if rss else None,
    }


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


def report(path, summary, benches, impls, ref, args, info):
    with open(path, "w") as f:
        f.write("# Benchmark comparison\n\n")
        f.write(", ".join(f"{k}: {v}" for k, v in info.items()) + "\n\n")
        f.write(f"{args.iterations} iterations per run, {args.runs} run(s), steady state = median of the second half; "
                f"times in ms per inner iteration (per iteration for " + ", ".join(sorted(PER_ITERATION)) + f"); ratio = time / time of {ref} (lower is faster).\n\n")
        f.write("| benchmark | " + " | ".join(impls) + " |\n|---|" + "---:|" * len(impls) + "\n")
        for b in benches:
            base = summary.get((b, ref))
            cells = []
            for i in impls:
                s = summary.get((b, i))
                if not s:
                    cells.append("—")
                    continue
                ratio = f" ({s['steady_us'] / base['steady_us']:.2f}×)" if base and i != ref else ""
                cells.append(fmt_ms(s["steady_us"]) + ratio)
            f.write(f"| {b} | " + " | ".join(cells) + " |\n")
        ratios = {}
        for i in impls:
            rs = [summary[(b, i)]["steady_us"] / summary[(b, ref)]["steady_us"] for b in benches if (b, i) in summary and (b, ref) in summary]
            if rs:
                ratios[i] = statistics.geometric_mean(rs)
        f.write("| geometric mean | " + " | ".join(f"{ratios[i]:.2f}×" if i in ratios else "—" for i in impls) + " |\n\n")
        f.write("Details: first iteration (ms), spread (interquartile range / median), VM instructions per inner "
                "iteration (millions), start-up and exit outside the iterations (s), peak RSS (MB).\n\n")
        f.write("| benchmark | implementation | steady | min | first | spread | Minstr | start-up | RSS |\n|---|---|---:|---:|---:|---:|---:|---:|---:|\n")
        for b in benches:
            for i in impls:
                s = summary.get((b, i))
                if s:
                    rss = f"{s['rss_mb']:.0f}" if s["rss_mb"] else "—"
                    f.write(f"| {b} | {i} | {fmt_ms(s['steady_us'])} | {fmt_ms(s['min_us'])} | {fmt_ms(s['first_us'])} | "
                            f"{s['spread_pct']:.0f} % | {s['instr'] / 1e6:.2f} | {s['startup_s']:.2f} | {rss} |\n")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-b", "--bench", default=",".join(b for b in BENCHMARKS if b not in HEAVY),
                    help="comma-separated benchmarks (default: all but " + ",".join(sorted(HEAVY)) + ")")
    ap.add_argument("-i", "--impl", default=DEFAULT_IMPLS, help="comma-separated implementations")
    ap.add_argument("-n", "--iterations", type=int, default=20, help="iterations per process (20)")
    ap.add_argument("-r", "--runs", type=int, default=1, help="processes per benchmark x implementation (1)")
    ap.add_argument("--inner", type=int, help="inner iterations, for every benchmark (default: per benchmark)")
    ap.add_argument("--ref", help="reference implementation of the ratios (default: the first one)")
    ap.add_argument("--cpus", default=os.environ.get("BENCH_CPUS", ""), help="taskset CPU list, e.g. 2,4 ($BENCH_CPUS)")
    ap.add_argument("--timeout", type=int, default=170, help="seconds per process (170)")
    ap.add_argument("-o", "--out", default=os.path.join(ROOT, "target", "bench-compare"))
    ap.add_argument("--no-build", action="store_true", help="do not run cargo build --release --bin st")
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args()
    if args.list:
        for b, (c, n) in BENCHMARKS.items():
            print(f"bench {b:12} {c:16} inner {n}" + (" (heavy: only with -b)" if b in HEAVY else ""))
        for i, (o, e, d) in IMPLEMENTATIONS.items():
            print(f"impl  {i:12} {' '.join(o + [k + '=' + v for k, v in e.items()]):40} {d}")
        return 0
    benches = [b for b in args.bench.split(",") if b]
    impls = [i for i in args.impl.split(",") if i]
    for b in benches:
        if b not in BENCHMARKS:
            sys.exit(f"unknown benchmark {b} (--list)")
    for i in impls:
        if i not in IMPLEMENTATIONS:
            sys.exit(f"unknown implementation {i} (--list)")
    ref = args.ref or impls[0]
    if not args.no_build:
        subprocess.run(["cargo", "build", "-q", "--release", "--bin", "st"], cwd=ROOT, check=True)
    os.makedirs(args.out, exist_ok=True)
    info = machine()
    # one uncounted launch per implementation fills the image and native code caches
    for i in impls:
        run_one(benches[0], i, 1, BENCHMARKS[benches[0]][1], args.cpus, args.timeout)
    summary, status = {}, 0
    with open(os.path.join(args.out, "results.csv"), "w", newline="") as raw:
        w = csv.writer(raw)
        w.writerow(["benchmark", "implementation", "run", "iteration", "inner", "microseconds", "vm_instructions", "process_s", "rss_kb"])
        for b in benches:
            inner = args.inner or BENCHMARKS[b][1]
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
                    s = summarize(runs, 1 if b in PER_ITERATION else inner)
                    summary[(b, i)] = s
                    print(f"{b:12} {i:12} steady {fmt_ms(s['steady_us']):>9} ms  first {fmt_ms(s['first_us']):>9} ms  "
                          f"spread {s['spread_pct']:4.0f} %  {s['instr'] / 1e6:8.2f} Minstr", flush=True)
    with open(os.path.join(args.out, "summary.csv"), "w", newline="") as f:
        w = csv.writer(f)
        keys = ["steady_us", "min_us", "spread_pct", "first_us", "instr", "startup_s", "rss_mb"]
        w.writerow(["benchmark", "implementation"] + keys)
        for (b, i), s in summary.items():
            w.writerow([b, i] + [s[k] if s[k] is not None else "" for k in keys])
    report(os.path.join(args.out, "report.md"), summary, benches, impls, ref, args, info)
    print(f"report: {os.path.join(args.out, 'report.md')}")
    return status


if __name__ == "__main__":
    sys.exit(main())
