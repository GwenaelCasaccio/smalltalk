#!/bin/sh
# Instructions de la VM par unité pour chaque banc (déterministe) ; ./bench/run.sh [nom...]
# Le comptage commence après le chargement du noyau (st --profile). Les fichiers des bancs sont
# compilés par le compilateur du runtime (--compiler lisp) : les bancs mesurent l'exécution ; le
# compilateur écrit en Smalltalk a son banc (stcompile).
cd "$(dirname "$0")/.." || exit 1
cargo build -q --release --bin st || exit 1
names=${*:-$(ls bench/*.st | sed 's|bench/||; s|\.st$||')}
for n in $names; do
  units=$(sed -n 's/.*unités: \([0-9]*\).*/\1/p' "bench/$n.st" | head -1)
  total=$(./target/release/st --compiler lisp --profile "bench/$n.st" 2>&1 >/dev/null | sed -n 's/^profil : \([0-9]*\) instructions/\1/p')
  printf '%-12s %12s instructions %8s / unité\n' "$n" "$total" "$((total / units))"
done
