#!/bin/sh
# Refait les objets d'amorçage (épique #299) depuis les sources, puis reconstruit st si l'un d'eux a
# changé :
#   1. st/boot/kernel.stobj, le noyau compilé (KernelObject text, réparti dans des VM enfants), par le
#      système démarré sur les objets en place : le chargeur recompile par le compilateur Smalltalk les
#      fichiers changés depuis l'objet (StLoader), compilateur compris, avant de faire le texte
#      (auto-hébergé, étape 10h-1). L'étage 0 (ST_BOOT_LISP=1 : runtime tout en Lisp, noyau compilé
#      depuis ses sources par le compilateur du runtime) ne sert plus que de recours, quand le système
#      ne démarre plus sur l'objet en place, ou sur demande (--stage0) ;
#   2. st/boot/runtime.sysobj, les modules du runtime en Smalltalk système, par le système démarré sur
#      le nouvel objet du noyau.
#   st/boot/regen.sh           refait les deux objets
#   st/boot/regen.sh --stage0  refait l'objet du noyau par l'étage 0
#   st/boot/regen.sh --git     déclare aussi le pilote de fusion boot-object (.gitattributes) dans ce
#                              clone : une fusion garde notre côté, à refaire ensuite par ce script
set -e
cd "$(dirname "$0")/../.."
if [ "$1" = "--git" ]; then
  git config merge.boot-object.name "objet d'amorçage : garder notre côté puis st/boot/regen.sh"
  git config merge.boot-object.driver true
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cargo build -q --release --bin st
printf 'Eval [ Transcript show: KernelObject text ]\n' > "$tmp/kernel.st"
stage0() {
  ST_BOOT_LISP=1 ./target/release/st --no-image "$tmp/kernel.st" > "$tmp/kernel.stobj"
}
if [ "$1" = "--stage0" ]; then
  stage0
elif ! ./target/release/st --no-image "$tmp/kernel.st" > "$tmp/kernel.stobj" 2> "$tmp/kernel.err" \
    || ! head -c 8 "$tmp/kernel.stobj" | grep -q "stobj 1"; then
  echo "le système ne démarre plus sur l'objet du noyau en place : étage 0"
  head -5 "$tmp/kernel.err"
  stage0
fi
head -c 8 "$tmp/kernel.stobj" | grep -q "stobj 1" || { head -5 "$tmp/kernel.stobj"; exit 1; }
if cmp -s "$tmp/kernel.stobj" st/boot/kernel.stobj; then
  echo "kernel.stobj inchangé"
else
  cp "$tmp/kernel.stobj" st/boot/kernel.stobj
  echo "kernel.stobj refait"
  cargo build -q --release --bin st
fi
printf 'Eval [ Transcript show: SysRuntime objectText ]\n' > "$tmp/runtime.st"
# l'objet en place ne se lie plus aux sources Lisp (une fonction qu'il sert a changé d'arité) : un
# objet de transition est fait avec ces fonctions en Lisp (ST_BOOT_RELINK=1), puis l'objet définitif
# par le système démarré sur lui (l'objet dépend de la disposition du runtime qui le fait : pas de
# l'étage 0)
# le système sur l'objet du runtime en place ne démarre plus sur le nouvel objet du noyau (le noyau
# compte sur un changement du runtime, étape 10h-3) : objet de transition fait par l'étage 0
if ! ./target/release/st --no-image "$tmp/runtime.st" > "$tmp/runtime.sysobj" 2> "$tmp/runtime.err"; then
  if ! ST_BOOT_RELINK=1 ./target/release/st --no-image "$tmp/runtime.st" > "$tmp/runtime.sysobj" 2>> "$tmp/runtime.err"; then
    echo "objet du runtime de transition : étage 0"
    ST_BOOT_LISP=1 ./target/release/st --no-image "$tmp/runtime.st" > "$tmp/runtime.sysobj"
  fi
  head -c 9 "$tmp/runtime.sysobj" | grep -q "sysobj [12]" || { head -5 "$tmp/runtime.sysobj"; exit 1; }
  cp "$tmp/runtime.sysobj" st/boot/runtime.sysobj
  cargo build -q --release --bin st
  ./target/release/st --no-image "$tmp/runtime.st" > "$tmp/runtime.sysobj"
fi
head -c 9 "$tmp/runtime.sysobj" | grep -q "sysobj [12]" || { head -5 "$tmp/runtime.sysobj"; exit 1; }
if cmp -s "$tmp/runtime.sysobj" st/boot/runtime.sysobj; then
  echo "runtime.sysobj inchangé"
else
  cp "$tmp/runtime.sysobj" st/boot/runtime.sysobj
  echo "runtime.sysobj refait"
  cargo build -q --release --bin st
fi
