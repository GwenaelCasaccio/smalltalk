#!/bin/sh
# Où va le temps réel de l'interpréteur (épique #105, étape 8.0) : cycles et erreurs de prédiction des
# branches par fonction Lisp du runtime, mesurés par `perf record` sur le code natif du JIT de la VM
# (régions `r<racine>` de /tmp/perf-<pid>.map, écrit par Cranelift, nommées par ST_FUNCTIONS), JIT des
# méthodes et optimiseur coupés, regroupés par les catégories de bench/interp.sh ; « vm » : le code
# Rust de la VM (instructions interprétées, aides du JIT dont Sti/Cli, appels natifs) ; « compil » :
# les fils du JIT de la VM, en part de tous les fils ; les autres colonnes : parts du fil principal. Pas déterministe : bancs longs seulement
# (composite ocollection windowmove grammar), sur deux cœurs rapides fixés (CYCLES_CPUS, « 2,4 »).
# ./bench/native.sh [nom...] ; NATIVE_DETAIL=1 : en plus, les fonctions les plus chères.
export ST_NO_WARMUP=1
cd "$(dirname "$0")/.." || exit 1
cargo build -q --release --bin st || exit 1
command -v perf >/dev/null || { echo "perf absent"; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
names=${*:-"composite ocollection windowmove grammar"}
cpus=${CYCLES_CPUS:-2,4}
printf '%-11s %-6s' banc mesure
for c in aiguill gestion envoi activ retour contexte prim jit gc autre vm compil; do printf ' %7s' "$c"; done
echo
for n in $names; do
  ST_FUNCTIONS="$tmp/fns" taskset -c "$cpus" perf record -q -e cpu_core/cycles/,cpu_core/branch-misses/ -o "$tmp/$n.data" \
    ./target/release/st --st-jit 0 --st-opt 0 --compiler lisp "bench/$n.st" >/dev/null 2>&1 || { echo "$n : échec"; continue; }
  sort -n "$tmp/fns" > "$tmp/fns.sorted"
  # un rapport par évènement, séparés par leur ligne « # Samples: … of event '…' »
  perf report -i "$tmp/$n.data" --stdio --sort comm,sym --field-separator='|' --percent-limit 0 2>/dev/null |
    awk -v out="$tmp/$n" '/of event/ { f = (/branch-misses/ ? out ".branch-misses" : out ".cycles"); next } /^#/ || /^$/ { next } f { print > f }'
  for ev in cycles branch-misses; do
    awk -F'|' -v name="$n" -v ev="$ev" -v detail="${NATIVE_DETAIL:-0}" '
      FNR == NR { split($0, w, " "); start[FNR] = w[1] + 0; fname[FNR] = w[3]; nf = FNR; next }
      function lisp(root,   lo, hi, mid) {
        lo = 1; hi = nf
        while (lo < hi) { mid = int((lo + hi + 1) / 2); if (start[mid] <= root) lo = mid; else hi = mid - 1 }
        return fname[lo]
      }
      function cat(f) {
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
      {
        pct = $1; sub(/%/, "", pct); pct += 0
        comm = $2; gsub(/ /, "", comm); sym = $3; sub(/^ *\[[^]]*\] */, "", sym); sub(/ *$/, "", sym)
        if (comm != "st") { f = "(compilation)"; c = "compil" }
        else if (sym ~ /^r[0-9]+$/) { f = lisp(substr(sym, 2) + 0); c = cat(f) }
        else { f = sym; c = "vm" }
        sum[c] += pct; own[f] += pct; fc[f] = c
        if (c != "compil") main += pct
      }
      END {
        split("aiguill gestion envoi activ retour contexte prim jit gc autre vm compil", order, " ")
        printf "%-11s %-6s", name, (ev == "cycles" ? "cycles" : "miss")
        # parts du fil principal (l interpréteur), sauf compil : part de tous les fils
        for (i = 1; i <= 11; i++) printf " %6.1f%%", (main > 0 ? 100 * sum[order[i]] / main : 0)
        printf " %6.1f%%\n", sum["compil"]
        if (detail) for (f in own) if (fc[f] != "compil" && own[f] * 100 >= main) printf "    %6.1f%%  %-8s %s\n", 100 * own[f] / main, fc[f], substr(f, 1, 70) | "sort -rn"
        close("sort -rn")
      }' "$tmp/fns.sorted" "$tmp/$n.$ev"
  done
done
