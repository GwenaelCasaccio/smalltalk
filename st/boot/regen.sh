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
#      démarrage), puis l'objet définitif par le système démarré avec lui.
# Les étapes démarrent sur des objets lus sur disque (ST_BOOT_DIR) : st n'est construit qu'une fois
# avant (sources du noyau embarquées) et une fois à la fin si un objet a changé (#442).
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
st=./target/release/st
cargo build -q --release --bin st
# objets en place (old), nouveau noyau avec le runtime en place (new)
mkdir "$tmp/old" "$tmp/new"
cp st/boot/kernel.stobj st/boot/runtime.sysobj "$tmp/old/"
printf 'Eval [ Transcript show: KernelObject text ]\n' > "$tmp/kernel.st"
if ! ST_BOOT_DIR="$tmp/old" $st --no-image "$tmp/kernel.st" > "$tmp/new/kernel.stobj" 2> "$tmp/kernel.err" \
    || ! head -c 8 "$tmp/new/kernel.stobj" | grep -q "stobj 1"; then
  echo "le système ne démarre plus sur les objets en place :"
  head -5 "$tmp/kernel.err"
  head -5 "$tmp/new/kernel.stobj"
  echo "recours : git checkout <révision> -- st/boot, ou recompilation croisée d'une image préservée (docs/migration-image.md)"
  exit 1
fi
cp st/boot/runtime.sysobj "$tmp/new/"
printf 'Eval [ Transcript show: (SysRuntime objectTextJobs: KernelObject defaultJobs) ]\n' > "$tmp/runtime.st"
if ! ST_BOOT_DIR="$tmp/new" $st --no-image "$tmp/runtime.st" > "$tmp/runtime.sysobj" 2> "$tmp/runtime.err"; then
  echo "objet du runtime de transition : runtime en place sur l'ancien objet du noyau"
  if ! ST_BOOT_DIR="$tmp/old" $st --no-image "$tmp/runtime.st" > "$tmp/new/runtime.sysobj" 2>> "$tmp/runtime.err" \
      || ! head -c 9 "$tmp/new/runtime.sysobj" | grep -q "sysobj [12]"; then
    head -10 "$tmp/runtime.err"
    head -5 "$tmp/new/runtime.sysobj"
    exit 1
  fi
  ST_BOOT_DIR="$tmp/new" $st --no-image "$tmp/runtime.st" > "$tmp/runtime.sysobj"
fi
head -c 9 "$tmp/runtime.sysobj" | grep -q "sysobj [12]" || { head -5 "$tmp/runtime.sysobj"; exit 1; }
changed=
if cmp -s "$tmp/new/kernel.stobj" st/boot/kernel.stobj; then
  echo "kernel.stobj inchangé"
else
  cp "$tmp/new/kernel.stobj" st/boot/kernel.stobj
  echo "kernel.stobj refait"
  changed=1
fi
if cmp -s "$tmp/runtime.sysobj" st/boot/runtime.sysobj; then
  echo "runtime.sysobj inchangé"
else
  cp "$tmp/runtime.sysobj" st/boot/runtime.sysobj
  echo "runtime.sysobj refait"
  changed=1
fi
if [ -n "$changed" ]; then
  cargo build -q --release --bin st
fi
