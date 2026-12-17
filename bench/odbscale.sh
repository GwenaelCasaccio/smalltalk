#!/bin/sh
# Base objet serveur, étape 0 (#284) : limites en taille, une taille par processus st (une base
# refermée reste retenue en mémoire : la mesure de la mémoire de la base ouverte part d'un
# processus neuf). Voir bench/realtime/odbscale.st (ODB_BATCH, ST_BENCH_DIR).
#   ./bench/odbscale.sh 10000 100000 1000000
set -eu
cd "$(dirname "$0")/.."
[ $# -gt 0 ] || set -- 10000 100000 1000000
for n in "$@"; do
  ODB_SIZES=$n ./target/release/st --heap-max "${ODB_HEAP_MAX:-8589934592}" bench/realtime/odbscale.st | grep -v '^fini$'
done
