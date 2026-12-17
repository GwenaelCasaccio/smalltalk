#!/bin/sh
# Base objet serveur, étape 0 (#284) : latence de visibilité d'un commit entre deux processus st
# (un écrivain, un lecteur qui rattrape le journal sans attendre ou toutes les ODB_POLL ms).
# ODB_COUNT (100), ODB_PERIOD (20 ms entre deux commits), ST_BENCH_DIR ; ODB_SERVER=1 : par un
# coordinateur des commits (étape 2, TCP sur ODB_PORT, 47600).
#   ./bench/odblatency.sh [0 10]
set -eu
cd "$(dirname "$0")/.."
port=${ODB_PORT:-47600}
[ $# -gt 0 ] || set -- 0 10
dir=${ST_BENCH_DIR:-/tmp/st-bench-odblatency}
for poll in "$@"; do
  rm -rf "$dir"; mkdir -p "$dir"
  ODB_DIR=$dir/db ODB_ROLE=init ./target/release/st bench/realtime/odblatency.st > /dev/null
  stone=""
  if [ "${ODB_SERVER:-0}" = 1 ]; then
    # base objet serveur, étape 2 (#286) : les clients passent par un coordinateur (TCP)
    ODB_DIR=$dir/db ODB_PORT=$port ./target/release/st bench/realtime/odbstone.st > "$dir/stone.txt" &
    stone=$!
    until [ -f "$dir/db.ready" ]; do sleep 0.1; done
    export ODB_STONE=localhost:$port
  fi
  ODB_DIR=$dir/db ODB_ROLE=reader ODB_POLL=$poll ./target/release/st bench/realtime/odblatency.st > "$dir/r.txt" &
  r=$!
  ODB_DIR=$dir/db ODB_ROLE=writer ./target/release/st bench/realtime/odblatency.st
  wait $r
  [ -z "$stone" ] || { kill "$stone"; wait "$stone" 2>/dev/null || true; unset ODB_STONE; }
  echo "== attente du lecteur entre deux rattrapages : $poll ms$([ -z "$stone" ] || echo ', par un coordinateur')"
  sed 's/^/  /' "$dir/r.txt"
done
rm -rf "$dir"
