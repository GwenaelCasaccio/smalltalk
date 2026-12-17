#!/bin/sh
# Base objet serveur (#284, #285) : limites en taille. Pour chaque taille, un processus st écrit la
# base (ODB_PHASE=write), un autre, neuf, l'ouvre et mesure (ODB_PHASE=read : mémoire de la base
# ouverte sans ce que la session de l'écrivain retient). Voir bench/realtime/odbscale.st
# (ODB_BATCH, ST_BENCH_DIR).
#   ./bench/odbscale.sh 10000 100000 1000000
set -eu
cd "$(dirname "$0")/.."
[ $# -gt 0 ] || set -- 10000 100000 1000000
heap=${ODB_HEAP_MAX:-8589934592}
dir=${ST_BENCH_DIR:-/tmp/st-bench-odbscale}
for n in "$@"; do
  ST_BENCH_DIR=$dir ODB_SIZES=$n ODB_PHASE=write ./target/release/st --heap-max "$heap" bench/realtime/odbscale.st | grep -v '^fini$'
  ST_BENCH_DIR=$dir ODB_SIZES=$n ODB_PHASE=read ./target/release/st --heap-max "$heap" bench/realtime/odbscale.st | grep -v '^fini$'
done
rm -rf "$dir"
