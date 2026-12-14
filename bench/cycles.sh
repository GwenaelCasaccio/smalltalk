#!/bin/sh
# Temps réel de l'interpréteur (épique #105, étape 8.0) : cycles, instructions du processeur, erreurs de
# prédiction des branches et temps, par `perf stat`, JIT des méthodes et optimiseur coupés (l'interpréteur
# seul, sous le JIT Cranelift de la VM), moins un lancement vide (démarrage, image). Pas déterministe :
# médiane de CYCLES_RUNS lancements (5), sur deux cœurs rapides fixés (CYCLES_CPUS, « 2,4 » : le JIT
# de la VM compile dans un fil à part). ./bench/cycles.sh [nom...] ; CYCLES_ST="--no-jit" : la VM
# interprétée (sans le JIT Cranelift). Un lancement non compté avant chaque mesure : il remplit le
# cache du code machine des régions (`<empreinte>.native`, un par programme st), repris par les
# lancements comptés ; ST_NO_NATIVE_CACHE=1 : chaque lancement compile ses régions (mise en route
# comprise).
export ST_NO_WARMUP=1
cd "$(dirname "$0")/.." || exit 1
cargo build -q --release --bin st || exit 1
command -v perf >/dev/null || { echo "perf absent"; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
names=${*:-"fib accessors blocks collection compile composite ocollection windowmove grammar dbcodec"}
runs=${CYCLES_RUNS:-5}
cpus=${CYCLES_CPUS:-2,4}
echo 'Eval [ nil ]' > "$tmp/empty.st"
# un lancement : cycles instructions branches erreurs millisecondes (cœurs rapides seulement)
one() {
  taskset -c "$cpus" perf stat -x, -e cpu_core/cycles/,cpu_core/instructions/,cpu_core/branches/,cpu_core/branch-misses/ \
    ./target/release/st --st-jit 0 --st-opt 0 --compiler lisp $CYCLES_ST "$1" 2>"$tmp/perf" >/dev/null
  awk -F, '{v[NR]=$1} END {printf "%s %s %s %s\n", v[1], v[2], v[3], v[4]}' "$tmp/perf"
}
# médiane, colonne par colonne (après un lancement non compté)
median() {
  one "$1" >/dev/null
  i=0
  while [ $i -lt "$runs" ]; do one "$1"; i=$((i + 1)); done |
    awk '{for (k = 1; k <= 4; k++) c[k, NR] = $k; n = NR}
         END {for (k = 1; k <= 4; k++) {for (i = 1; i <= n; i++) a[i] = c[k, i]; asort(a); printf "%s ", a[int((n + 1) / 2)]} print ""}'
}
base=$(median "$tmp/empty.st")
printf '%-12s %10s %10s %8s %10s %7s\n' banc Mcycles Minstr IPC "Mbr-miss" "miss%"
for n in $names; do
  set -- $(median "bench/$n.st") $base
  awk -v n="$n" -v c="$1" -v i="$2" -v b="$3" -v m="$4" -v c0="$5" -v i0="$6" -v b0="$7" -v m0="$8" 'BEGIN {
    c -= c0; i -= i0; b -= b0; m -= m0
    printf "%-12s %10.1f %10.1f %8.2f %10.2f %6.2f%%\n", n, c / 1e6, i / 1e6, (c > 0 ? i / c : 0), m / 1e6, (b > 0 ? 100 * m / b : 0)
  }'
done
