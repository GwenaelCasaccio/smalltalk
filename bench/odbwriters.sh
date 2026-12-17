#!/bin/sh
# Base objet serveur, étape 0 (#284) : débit des commits avec plusieurs processus st écrivant la
# même base (verrou flock du journal, rattrapage). Pour chaque nombre d'écrivains, une base neuve,
# les écrivains lancés ensemble (bench/realtime/odbwriter.st), le débit total (transactions par
# seconde, sur la durée murale). ODB_TX : objets par transaction (10) ; ODB_COUNT : transactions par
# écrivain (200) ; ODB_MODE : disjoint (chaque écrivain sa boîte) ou shared (même racine,
# conflits et transactions recommencées) ; ODB_SERVER=1 : par un coordinateur des commits (étape 2,
# bench/realtime/odbstone.st, TCP sur ODB_PORT, 47600) ; ST_BENCH_DIR (par défaut /tmp/st-bench-odbwriters, retiré à la fin).
#   ./bench/odbwriters.sh 1 2 4 8
set -eu
cd "$(dirname "$0")/.."
port=${ODB_PORT:-47600}
[ $# -gt 0 ] || set -- 1 2 4 8
dir=${ST_BENCH_DIR:-/tmp/st-bench-odbwriters}
count=${ODB_COUNT:-200}
for n in "$@"; do
  rm -rf "$dir"; mkdir -p "$dir"
  ODB_DIR=$dir/db ODB_ID=0 ODB_COUNT=1 ./target/release/st bench/realtime/odbwriter.st > /dev/null
  stone=""
  if [ "${ODB_SERVER:-0}" = 1 ]; then
    # base objet serveur, étape 2 (#286) : les clients passent par un coordinateur (TCP)
    ODB_DIR=$dir/db ODB_PORT=$port ./target/release/st bench/realtime/odbstone.st > "$dir/stone.txt" &
    stone=$!
    until [ -f "$dir/db.ready" ]; do sleep 0.1; done
    export ODB_STONE=localhost:$port
  fi
  start=$(date +%s%N)
  i=1
  pids=""
  while [ "$i" -le "$n" ]; do
    ODB_DIR=$dir/db ODB_ID=$i ODB_COUNT=$count ./target/release/st bench/realtime/odbwriter.st > "$dir/w$i.txt" &
    pids="$pids $!"
    i=$((i + 1))
  done
  # shellcheck disable=SC2086
  wait $pids
  ms=$(( ($(date +%s%N) - start) / 1000000 ))
  [ -z "$stone" ] || { kill "$stone"; wait "$stone" 2>/dev/null || true; unset ODB_STONE; }
  echo "== $n écrivain(s), ${ODB_MODE:-disjoint}$([ -z "$stone" ] || echo ', coordinateur'), ${ODB_TX:-10} objets par transaction : $((n * count)) tx en $ms ms, $((n * count * 1000 / (ms > 0 ? ms : 1))) tx/s"
  cat "$dir"/w*.txt | sed 's/^/  /'
done
rm -rf "$dir"
