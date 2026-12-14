#!/bin/sh
# Coût de l'interpréteur par catégorie (épique #105, étape 0) : instructions de la VM des fonctions
# Lisp du runtime regroupées (aiguillage, gestionnaires, envoi, activation, retour, changement de
# contexte, primitives, compteurs du JIT, GC, autre), JIT des méthodes et optimiseur coupés
# (l'interpréteur seul), et bytecodes interprétés (st --opstats). Déterministe.
# ./bench/interp.sh [nom...] (défaut : fib accessors blocks collection compile)
# INTERP_DETAIL=1 : en plus, les fonctions de chaque catégorie (instructions propres).
# Depuis l'étape 6 (#112), « aiguill » compte la boucle run-fast! et ses bytecodes en ligne.
export ST_NO_WARMUP=1
cd "$(dirname "$0")/.." || exit 1
cargo build -q --release --bin st || exit 1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
names=${*:-"fib accessors blocks collection compile"}
st="./target/release/st --st-jit 0 --st-opt 0 --compiler lisp"
printf '%-11s %11s %9s %6s' banc instructions bytecodes "/bc"
for c in aiguill gestion envoi activ retour contexte prim jit gc autre; do printf ' %8s' "$c"; done
echo
for n in $names; do
  $st --profile-callgrind "$tmp/$n.cg" "bench/$n.st" >/dev/null 2>&1 || { echo "$n : échec"; continue; }
  bc=$($st --opstats "bench/$n.st" 2>/dev/null | sed -n 's/^--- opstats : \([0-9]*\) bytecodes.*/\1/p')
  # coût propre par fonction : les lignes « n coût » sauf celle qui suit un calls= (coût inclusif)
  awk -v bc="$bc" -v name="$n" -v detail="${INTERP_DETAIL:-0}" '
    /^summary:/ { total = $2 }
    # nom écrit seulement à la première apparition, qui peut être un appel (cfn=)
    /^cfn=/ { id = $1; sub(/^cfn=/, "", id); if (NF > 1) names[id] = $2; next }
    /^fn=/ {
      id = $1; sub(/^fn=/, "", id)
      if (NF > 1) names[id] = $2
      cur = names[id]; next
    }
    /^calls=/ { skip = 1; next }
    /^[0-9]+ [0-9]+$/ { if (skip) skip = 0; else own[cur] += $2; next }
    function cat(f) {
      # boucle de run! : depuis le pas 6, run-fast! contient aussi des gestionnaires en ligne
      if (f ~ /^(run!|run-fast!|run-hooked!)$/) return "aiguill"
      if (f ~ /^op-h-/ || f ~ /^(arith-fast|special-fast!|special-cached|outer-ctx|opt-ivar-at|opt-ivar-at-put!)$/) return "gestion"
      if (f ~ /^(send!|lookup|mc-probe|class-own-method|hash-slot|send-dnu!|quick!|super-lookup|method-lookup)$/) return "envoi"
      if (f ~ /^(activate!|new-context|ctx-alloc)$/) return "activ"
      if (f ~ /^(do-return!|finish-return!|ctx-recycle!|op-return-home!|unwind)/) return "retour"
      if (f ~ /^(ctx-load!|ctx-cache!|ctx-save!|ctx-touch!)$/) return "contexte"
      if (f ~ /^(do-prim!|run-prim|prim-|indexed-slot|put-int)/) return "prim"
      if (f ~ /^(stjit-|opt-sample!)/) return "jit"
      if (f ~ /^(gc-|wb-|barrier!|remember|oop-alloc|heap-|young|old-)/) return "gc"
      return "autre"
    }
    END {
      split("aiguill gestion envoi activ retour contexte prim jit gc autre", order, " ")
      for (f in own) { c = cat(f); sum[c] += own[f] }
      printf "%-11s %11d %9d %6.1f", name, total, bc, (bc > 0 ? total / bc : 0)
      for (i = 1; i <= 10; i++) printf " %7.1f%%", 100 * sum[order[i]] / total
      printf "\n"
      if (detail) {
        for (i = 1; i <= 10; i++) {
          line = ""
          for (f in own) if (cat(f) == order[i] && own[f] * 200 >= total) line = line sprintf(" %s %.1f%%", f, 100 * own[f] / total)
          if (line != "") printf "    %-9s%s\n", order[i], line
        }
      }
    }' "$tmp/$n.cg"
done
