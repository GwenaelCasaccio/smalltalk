#!/bin/sh
# Programmes de test de la VM (épique #299, étape 10i-3a) : refait tests/vm/NOM.sysobj depuis
# tests/vm/NOM.st (modules du Smalltalk système autonomes, fonction d'entrée <lisp: 'main!'>), par
# SysCompiler class >> programObjectOf:named:, en un seul lancement de st (sources passées dans le
# texte évalué, objets écrits sur la sortie standard). Le test vm_programs_are_fixed_points
# (tests/smalltalk.rs) vérifie que les objets sont ceux de leurs sources.
#   tests/vm/regen.sh          refait tous les objets
#   tests/vm/regen.sh NOM…     seulement ceux-là
# Un programme dont la première ligne est "avec NOM" (entre guillemets doubles) a devant lui la
# bibliothèque tests/vm/lib/NOM.st (étape 10i-3c).
set -e
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cargo build -q --release --bin st
if [ $# -eq 0 ]; then
  set -- $(cd tests/vm && ls *.st | sed 's/\.st$//')
fi
{
  printf 'Eval [\n'
  for n in "$@"; do
    printf "  Transcript show: '=== %s'; cr; show: (SysCompiler programObjectOf: '" "$n"
    lib=$(head -1 "tests/vm/$n.st" | sed -n 's/^"avec \([a-z]*\)"$/\1/p')
    if [ -n "$lib" ]; then sed "s/'/''/g" "tests/vm/lib/$lib.st"; fi
    sed "s/'/''/g" "tests/vm/$n.st"
    printf "' named: '%s')\n.\n" "$n"
  done
  printf ']\n'
} > "$tmp/regen.st"
./target/release/st --no-image "$tmp/regen.st" > "$tmp/out" 2> "$tmp/err" || { head -20 "$tmp/err"; head -20 "$tmp/out"; exit 1; }
for n in "$@"; do
  awk -v n="=== $n" '$0 == n {on = 1; next} /^=== / {on = 0} on' "$tmp/out" > "$tmp/$n.sysobj"
  head -c 9 "$tmp/$n.sysobj" | grep -q "sysobj 2" || { echo "$n :"; head -10 "$tmp/$n.sysobj"; head -10 "$tmp/err"; exit 1; }
  if cmp -s "$tmp/$n.sysobj" "tests/vm/$n.sysobj"; then
    echo "$n inchangé"
  else
    cp "$tmp/$n.sysobj" "tests/vm/$n.sysobj"
    echo "$n refait"
  fi
done
