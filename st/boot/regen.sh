#!/bin/sh
# Refait les objets d'amorçage (épique #299) depuis les sources : st/boot/kernel.stobj d'abord (noyau
# compilé, réparti dans des VM enfants : KernelObject text, à l'étage 0 : ST_BOOT_LISP=1, runtime
# tout en Lisp et noyau compilé depuis ses sources, donc sans dépendre des objets en place), puis
# st/boot/runtime.sysobj (modules du runtime en Smalltalk système, par le système démarré sur le
# nouvel objet du noyau), et reconstruit st si l'un d'eux a changé.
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
ST_BOOT_LISP=1 ./target/release/st --no-image "$tmp/kernel.st" > "$tmp/kernel.stobj"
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
if ! ./target/release/st --no-image "$tmp/runtime.st" > "$tmp/runtime.sysobj" 2> "$tmp/runtime.err"; then
  ST_BOOT_RELINK=1 ./target/release/st --no-image "$tmp/runtime.st" > "$tmp/runtime.sysobj"
  head -c 9 "$tmp/runtime.sysobj" | grep -q "sysobj 1" || { head -5 "$tmp/runtime.sysobj"; exit 1; }
  cp "$tmp/runtime.sysobj" st/boot/runtime.sysobj
  cargo build -q --release --bin st
  ./target/release/st --no-image "$tmp/runtime.st" > "$tmp/runtime.sysobj"
fi
head -c 9 "$tmp/runtime.sysobj" | grep -q "sysobj 1" || { head -5 "$tmp/runtime.sysobj"; exit 1; }
if cmp -s "$tmp/runtime.sysobj" st/boot/runtime.sysobj; then
  echo "runtime.sysobj inchangé"
else
  cp "$tmp/runtime.sysobj" st/boot/runtime.sysobj
  echo "runtime.sysobj refait"
  cargo build -q --release --bin st
fi
