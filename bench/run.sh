#!/bin/sh
# Instructions de la VM par unité pour chaque banc (déterministe) ; ./bench/run.sh [nom...]
# Le comptage commence après le chargement du noyau (st --profile). Les fichiers des bancs sont
# compilés par le compilateur du runtime (--compiler lisp) : les bancs mesurent l'exécution ; le
# compilateur écrit en Smalltalk a son banc (stcompile). L'image est celle sans les caches de
# l'écran natif (ST_NO_WARMUP=1) : leur préparation ferait traduire d'avance par le JIT les
# méthodes du rendu, et les bancs en dépendraient.
# BENCH_ST_JIT=n : seuil du JIT des méthodes (st --st-jit n) ; 1 = « régime établi » (presque
# toutes les méthodes traduites dès leur première entrée), pour mesurer le code traduit et non
# l'interpréteur (épique du JIT adaptatif) ; la référence (check.sh) reste au seuil par défaut.
# BENCH_ST_OPT=n : seuil de l'optimiseur adaptatif (st --st-opt n ; actif par défaut au seuil 10000 du
# binaire, 0 le coupe), avec BENCH_ST_JIT pour le régime établi ; le travail de l'optimiseur lui-même
# est compté.
export ST_NO_WARMUP=1
jit="${BENCH_ST_JIT:+--st-jit $BENCH_ST_JIT} ${BENCH_ST_OPT:+--st-opt $BENCH_ST_OPT}"
cd "$(dirname "$0")/.." || exit 1
cargo build -q --release --bin st || exit 1
names=${*:-$(ls bench/*.st | sed 's|bench/||; s|\.st$||')}
for n in $names; do
  units=$(sed -n 's/.*unités: \([0-9]*\).*/\1/p' "bench/$n.st" | head -1)
  total=$(./target/release/st $jit --compiler lisp --profile "bench/$n.st" 2>&1 >/dev/null | sed -n 's/^profil : \([0-9]*\) instructions/\1/p')
  printf '%-12s %12s instructions %8s / unité\n' "$n" "$total" "$((total / units))"
done
