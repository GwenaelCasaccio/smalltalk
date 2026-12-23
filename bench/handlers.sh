#!/bin/sh
# Taille (instructions de la VM) des fonctions chaudes du runtime Smalltalk : gestionnaires de
# bytecodes, envoi, activation, retour. ./bench/handlers.sh [fonction...] (instructions de chaque
# fonction dans l'objet du runtime, st/boot/runtime.sysobj : celles que le lieur pose, une pour une)
cd "$(dirname "$0")/.." || exit 1
names=${*:-"run! op-h-push-self op-h-push-temp op-h-push-ivar op-h-push-lit op-h-store-temp op-h-pop op-h-jump op-h-jump-false op-h-send op-h-send-arith arith-fast op-h-return-top send! lookup mc-probe activate! new-context oop-alloc ctx-load! ctx-save! do-return! do-prim! run-prim-dispatch!"}
for f in $names; do
  n=$(awk -v f="$f" '$1=="function"&&$2==f{p=1;next} p&&$1=="end"{exit} p&&/^ /&&$1!="line"{c++} END{print c+0}' st/boot/runtime.sysobj)
  printf '%-22s %5s\n' "$f" "$n"
done
