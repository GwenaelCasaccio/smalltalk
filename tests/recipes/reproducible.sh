#!/usr/bin/env bash
# Recettes livrées construites deux fois (job CI recettes, épique #203, étape 7) : chaque recette
# (st/recipes/*.st, ou celles données) est construite deux fois dans une VM enfant par
# target/release/st (déjà construit) ; les deux images doivent être identiques à l'octet. Chaque image
# démarre (st image start), et la recette minimale recompilée par le compilateur Smalltalk
# (recompileKernel) ne diffère de la même sans recompilation par aucune classe ni méthode (st image
# diff : méta-informations seulement). Temps et tailles dans le résumé ($GITHUB_STEP_SUMMARY).
set -euo pipefail
root=$(git rev-parse --show-toplevel)
st="$root/target/release/st"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export ST_IMAGE_DIR="$work/cache"
cd "$work"
recipes=("$@")
[ ${#recipes[@]} -gt 0 ] || recipes=(minimale serveur bureau)
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
{ echo '### Recettes'; echo '| recette | construction | taille | empreinte |'; echo '|---|---|---|---|'; } >> "$summary"
for r in "${recipes[@]}"; do
  for i in 1 2; do
    t0=$(date +%s)
    "$st" --no-extensions image build "$r" -o "$r-$i.stimage" > "$r-$i.log" || { cat "$r-$i.log"; exit 1; }
    t1=$(date +%s)
  done
  size=$(stat -c %s "$r-1.stimage")
  sum=$(sha256sum "$r-1.stimage" | cut -c1-16)
  echo "recettes: $r : $((t1 - t0)) s, $size octets, $sum"
  echo "| $r | $((t1 - t0)) s | $size | \`$sum\` |" >> "$summary"
  if ! cmp "$r-1.stimage" "$r-2.stimage"; then
    echo "recettes: $r : deux constructions, deux images différentes"
    cmp -l "$r-1.stimage" "$r-2.stimage" | head -20
    exit 1
  fi
  out=$("$st" --no-extensions image start "$r-1.stimage" --eval "ImageRecipe current name displayNl. true")
  [ "$out" = "$r" ] || { echo "recettes: $r : l'image ne démarre pas ($out)"; exit 1; }
done
# deux compilateurs : même code
for s in "#()" "#(#recompileKernel)"; do
  n=$([ "$s" = "#()" ] && echo a || echo b)
  echo "#(#name 'compilateurs' #packages #('Compilateur' 'Conteneurs') #heap 16777216 #heapMax 268435456 #steps $s #entry #script)" > "c$n.st"
  "$st" --no-extensions image build "c$n.st" --snapshot --store store > "c$n.log" || { cat "c$n.log"; exit 1; }
done
a=$(tail -1 ca.log | cut -d' ' -f2)
b=$(tail -1 cb.log | cut -d' ' -f2)
"$st" --no-extensions image diff "$a" "$b" --store store > diff.txt
if grep -v '^meta ' diff.txt; then
  echo "recettes: le compilateur Smalltalk (recompileKernel) change des classes ou des méthodes"
  exit 1
fi
echo "recettes: images reproductibles, mêmes classes et méthodes avec les deux compilateurs"
