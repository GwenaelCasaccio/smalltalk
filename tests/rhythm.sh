#!/usr/bin/env bash
# Reruns a selection of Smalltalk tests under perturbed rhythms, to expose the tests that depend on
# one interleaving of processes before the CI does.
#
#   tests/rhythm.sh [-n RUNS] [-s SEED] [-v] [--jit] [--gc] KIND PATTERN
#
#   KIND     suites (tests/sunit, SUNIT_ONLY), programs (tests/stl, STL_ONLY) or features
#            (tests/features, FEATURE_ONLY)
#   PATTERN  the selection, as the harness variable takes it (substring for suites, prefix for
#            programs)
#   -n RUNS  number of runs (default 6)
#   -s SEED  first seed (default 1); run k uses ST_RHYTHM=SEED+k
#   -v       the variants too: runs alternate between the default, ST_JIT_THRESHOLD=1
#            ST_OPT_THRESHOLD=1 (the CI variant) and ST_GC_YOUNG=65536
#   --jit    every run under ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1
#   --gc     every run under ST_GC_YOUNG=65536 ST_GC_STEP=200
#
# ST_RHYTHM=seed (tests/common/mod.rs, Vm::set_rhythm) draws the length of every timer slice of the
# test VMs, and of every slice that alternates a VM with its child VMs, between half and one and a
# half of the usual one, so preemptions, Delay wake-ups and the turns of child VMs fall at other
# instructions; a seed always gives the same run, so a failure is replayed with the
# command the script prints. Logs of failed runs go to $RHYTHM_LOGS (default target/rhythm).
# Exit status: 0 if every run passed.
set -u
cd "$(dirname "$0")/.."

runs=6 seed=1 variants=0 extra=()
while [ $# -gt 0 ]; do
    case "$1" in
    -n) runs=$2; shift 2 ;;
    -s) seed=$2; shift 2 ;;
    -v) variants=1; shift ;;
    --jit) extra+=(ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1); shift ;;
    --gc) extra+=(ST_GC_YOUNG=65536 ST_GC_STEP=200); shift ;;
    -h | --help) sed -n '2,23p' "$0"; exit 0 ;;
    *) break ;;
    esac
done
if [ $# -ne 2 ]; then
    sed -n '2,23p' "$0" >&2
    exit 2
fi
case "$1" in
suites) test=smalltalk_suites var=SUNIT_ONLY ;;
programs) test=smalltalk_programs var=STL_ONLY ;;
features) test=smalltalk_features var=FEATURE_ONLY ;;
*) echo "unknown kind: $1" >&2; exit 2 ;;
esac
pattern=$2
logs=${RHYTHM_LOGS:-target/rhythm}
mkdir -p "$logs"

cargo test --release --test smalltalk --no-run -q 2>&1 | grep -v '^$' >&2
failed=0
for ((k = 0; k < runs; k++)); do
    s=$((seed + k))
    env=("$var=$pattern" "ST_RHYTHM=$s" STL_TIMES=1 "${extra[@]}")
    if [ "$variants" = 1 ]; then
        case $((k % 3)) in
        1) env+=(ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1) ;;
        2) env+=(ST_GC_YOUNG=65536) ;;
        esac
    fi
    log="$logs/$1-${pattern//\//_}-$s.log"
    start=$SECONDS
    if env "${env[@]}" cargo test --release -q --test smalltalk "$test" -- --nocapture >"$log" 2>&1; then
        echo "pass  $((SECONDS - start))s  ${env[*]}"
        rm -f "$log"
    else
        failed=$((failed + 1))
        echo "FAIL  $((SECONDS - start))s  ${env[*]}  (log: $log)"
        grep -m 8 -E "^ÉCHEC|FAIL|Error|panicked|failed" "$log" | sed 's/^/      /'
    fi
done
echo "$failed of $runs runs failed"
[ "$failed" = 0 ]
