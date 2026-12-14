#!/bin/sh
# Taille (instructions de la VM) des fonctions chaudes du runtime Smalltalk : gestionnaires de
# bytecodes, envoi, activation, retour. ./bench/handlers.sh [fonction...] (le runtime avec le compilateur
# Lisp écrit en Lisp, src/lang/lc, comme le binaire st)
cd "$(dirname "$0")/.." || exit 1
cargo build -q --release --bin lisp || exit 1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
echo "(print 1)" > "$tmp/drv.lisp"
./target/release/lisp --disasm st/*.lisp src/lang/lc/*.lisp "$tmp/drv.lisp" > "$tmp/rt.txt" || exit 1
names=${*:-"run! op-h-push-self op-h-push-temp op-h-push-ivar op-h-push-lit op-h-store-temp op-h-pop op-h-jump op-h-jump-false op-h-send op-h-send-arith arith-fast op-h-return-top send! lookup mc-probe activate! new-context oop-alloc ctx-load! ctx-save! do-return! do-prim! run-prim-dispatch!"}
for f in $names; do
  n=$(awk -v f="$f:" '$0==f{p=1;next} p&&/^[^ ].*:$/&&!/^L[0-9]+:$/{exit} p&&/^ /{c++} END{print c+0}' "$tmp/rt.txt")
  printf '%-22s %5s\n' "$f" "$n"
done
