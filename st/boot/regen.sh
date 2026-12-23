#!/bin/sh
# Refait les objets d'amorçage (épique #299) depuis les sources, puis reconstruit st si l'un d'eux a
# changé. Tout passe par le système lui-même, démarré sur les objets en place (plus d'étage 0 en
# Lisp depuis l'étape 10h-7) :
#   1. st/boot/kernel.stobj, le noyau compilé (KernelObject text, réparti dans des VM enfants) : au
#      démarrage, le chargeur recompile par le compilateur Smalltalk les fichiers changés depuis
#      l'objet (StLoader), compilateur compris, avant de faire le texte (étape 10h-1) ;
#   2. st/boot/runtime.sysobj, les modules du runtime en Smalltalk système, par le système démarré
#      sur le nouvel objet du noyau ; si le runtime en place ne démarre pas sur lui (le noyau compte
#      sur un changement du runtime), l'objet de transition est fait par le runtime en place démarré
#      sur l'ancien objet du noyau (les fichiers changés, dont les modules, y sont recompilés au
#      démarrage), puis l'objet définitif par le système reconstruit avec lui.
# Recours quand le système ne démarre plus du tout sur les objets en place (bytecodes ou disposition
# changés) : reprendre les objets précédents (git checkout <rév> -- st/boot), ou recompiler une image
# préservée vers le nouveau runtime (st image migrate, recompilation croisée : docs/migration-image.md).
#   st/boot/regen.sh        refait les deux objets
#   st/boot/regen.sh --git  déclare aussi le pilote de fusion boot-object (.gitattributes) dans ce
#                           clone : une fusion garde notre côté, à refaire ensuite par ce script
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
if ! ./target/release/st --no-image "$tmp/kernel.st" > "$tmp/kernel.stobj" 2> "$tmp/kernel.err" \
    || ! head -c 8 "$tmp/kernel.stobj" | grep -q "stobj 1"; then
  echo "le système ne démarre plus sur les objets en place :"
  head -5 "$tmp/kernel.err"
  head -5 "$tmp/kernel.stobj"
  echo "recours : git checkout <révision> -- st/boot, ou recompilation croisée d'une image préservée (docs/migration-image.md)"
  exit 1
fi
cp st/boot/kernel.stobj "$tmp/kernel.old"
if cmp -s "$tmp/kernel.stobj" st/boot/kernel.stobj; then
  echo "kernel.stobj inchangé"
else
  cp "$tmp/kernel.stobj" st/boot/kernel.stobj
  echo "kernel.stobj refait"
  cargo build -q --release --bin st
fi
printf 'Eval [ Transcript show: SysRuntime objectText ]\n' > "$tmp/runtime.st"
if ! ./target/release/st --no-image "$tmp/runtime.st" > "$tmp/runtime.sysobj" 2> "$tmp/runtime.err"; then
  echo "objet du runtime de transition : runtime en place sur l'ancien objet du noyau"
  cp st/boot/kernel.stobj "$tmp/kernel.new"
  cp "$tmp/kernel.old" st/boot/kernel.stobj
  cargo build -q --release --bin st
  if ! ./target/release/st --no-image "$tmp/runtime.st" > "$tmp/runtime.sysobj" 2>> "$tmp/runtime.err"; then
    cp "$tmp/kernel.new" st/boot/kernel.stobj
    head -10 "$tmp/runtime.err"
    exit 1
  fi
  head -c 9 "$tmp/runtime.sysobj" | grep -q "sysobj [12]" || { cp "$tmp/kernel.new" st/boot/kernel.stobj; head -5 "$tmp/runtime.sysobj"; exit 1; }
  cp "$tmp/kernel.new" st/boot/kernel.stobj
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
