#!/bin/sh
# Base objet serveur, étape 0 (#284) : latence de visibilité d'un commit entre deux processus st
# (un écrivain, un lecteur qui rattrape le journal sans attendre ou toutes les ODB_POLL ms).
# ODB_COUNT (100), ODB_PERIOD (20 ms entre deux commits), ST_BENCH_DIR.
#   ./bench/odblatency.sh [0 10]
set -eu
cd "$(dirname "$0")/.."
[ $# -gt 0 ] || set -- 0 10
dir=${ST_BENCH_DIR:-/tmp/st-bench-odblatency}
for poll in "$@"; do
  rm -rf "$dir"; mkdir -p "$dir"
  ODB_DIR=$dir/db ODB_ROLE=init ./target/release/st bench/realtime/odblatency.st > /dev/null
  ODB_DIR=$dir/db ODB_ROLE=reader ODB_POLL=$poll ./target/release/st bench/realtime/odblatency.st > "$dir/r.txt" &
  r=$!
  ODB_DIR=$dir/db ODB_ROLE=writer ./target/release/st bench/realtime/odblatency.st
  wait $r
  echo "== attente du lecteur entre deux rattrapages : $poll ms"
  sed 's/^/  /' "$dir/r.txt"
done
rm -rf "$dir"
