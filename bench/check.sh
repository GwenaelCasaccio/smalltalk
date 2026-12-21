#!/bin/sh
# Compare les bancs (instructions de la VM par unité, déterministes) à bench/baseline.txt.
# Échoue si un banc dépasse sa référence de plus de BENCH_THRESHOLD % (3 par défaut).
#   ./bench/check.sh            comparaison (CI)
#   ./bench/check.sh --update   réécrit la référence avec les valeurs actuelles
cd "$(dirname "$0")/.." || exit 1
threshold=${BENCH_THRESHOLD:-3}
current=$(mktemp)
raw=$(mktemp)
trap 'rm -f "$current" "$raw"' EXIT
# un banc sans mesure fait échouer la comparaison (le statut de run.sh, pas celui d'awk)
./bench/run.sh > "$raw" || { cat "$raw"; exit 1; }
awk '{ print $1, $(NF-2) }' "$raw" > "$current"
if [ "$1" = "--update" ]; then
  { echo "# instructions de la VM par unité (./bench/check.sh --update)"; cat "$current"; } > bench/baseline.txt
  echo "référence mise à jour :"; cat bench/baseline.txt
  exit 0
fi
awk -v t="$threshold" '
  NR == FNR { if ($1 !~ /^#/) base[$1] = $2; next }
  {
    name = $1; now = $2
    if (!(name in base)) { printf "%-12s %10d   (nouveau, pas de référence)\n", name, now; next }
    d = (now - base[name]) * 100.0 / base[name]
    flag = d > t ? "  <-- RÉGRESSION" : (d < -t ? "  (amélioration : mettre la référence à jour)" : "")
    printf "%-12s %10d   référence %10d   %+6.2f %%%s\n", name, now, base[name], d, flag
    if (d > t) bad = 1
  }
  END { if (bad) { print "régression de plus de " t " % : voir ci-dessus"; exit 1 } }
' bench/baseline.txt "$current"
