#!/bin/sh
# Multicœur, étape 0 (#225) : mesures de référence en temps réel (bench/realtime/multicore.st).
# Coût d'une VM, Wire, GC, puis pour chaque taille du groupe de fils (VM_POOL_THREADS) : calcul
# parfaitement parallèle (une VM par fil, accélération par rapport à une seule), parallelCollect: (#228,
# accélération par rapport à collect:), pipeline, acteurs
# bavards, gros transfert. Arguments : tailles du groupe (1 2 4 8 16 par défaut, bornées au nombre
# de cœurs) ; MC_WORK (3000000 tours par VM), MC_MSGS (2000). Sans seuil : rapport seulement. Les
# compteurs du groupe (tranches, réveils, prises du verrou de la file et temps à l'attendre) sont
# écrits par st en sortant (VM_POOL_STATS=1).
#   ./bench/multicore.sh [1 2 4 8 16]
set -eu
cd "$(dirname "$0")/.."
st=./target/release/st
cores=$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)
[ $# -gt 0 ] || set -- 1 2 4 8 16
for s in vm wire gc; do
  echo "== $s"
  MC=$s "$st" bench/realtime/multicore.st | sed 's/^/  /'
done
for n in "$@"; do
  [ "$n" -le "$cores" ] || continue
  echo "== $n fil(s) dans le groupe, $n VM"
  for s in parallel collect raster pipeline chatty transfer; do
    VM_POOL_STATS=1 VM_POOL_THREADS=$n MC=$s MC_VMS=$n "$st" bench/realtime/multicore.st 2>&1 | sed "s/^groupe de fils/($s) groupe de fils/; s/^/  /"
  done
done
