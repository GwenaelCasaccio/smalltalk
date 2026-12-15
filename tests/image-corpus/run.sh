#!/usr/bin/env bash
# Corpus d'images préservées (job CI image-corpus, docs/migration-image.md) : le `st` de la révision
# REF (plus ancienne, ou la même) écrit une image de tests/image-corpus/make.st ; celui de la révision
# courante (target/release/st, déjà construit) l'inspecte, la vérifie, la démarre telle quelle (contrat
# N, ou N-1 migré à la volée), la migre par la chaîne complète puis démarre l'image migrée ; check.st
# y vérifie les tests de l'application et le processus repris. Code de sortie non nul au premier échec.
# REF sans la commande des images : rien à vérifier.
set -euo pipefail
ref=${1:?usage: tests/image-corpus/run.sh REF}
root=$(git rev-parse --show-toplevel)
new_st="$root/target/release/st"
work=$(mktemp -d)
old="$work/old"
cleanup() { git -C "$root" worktree remove --force "$old" >/dev/null 2>&1 || true; rm -rf "$work"; }
trap cleanup EXIT
git -C "$root" worktree add --detach "$old" "$ref" >/dev/null
if [ ! -f "$old/st/kernel/88-imagezcommand.st" ] || [ ! -f "$old/tests/image-corpus/make.st" ]; then
  echo "image-corpus: $ref n'a pas la commande des images, rien à vérifier"
  exit 0
fi
echo "image-corpus: st de $ref ($(git -C "$old" rev-parse --short HEAD))"
CARGO_TARGET_DIR="$work/target" cargo build --release --bin st --manifest-path "$old/Cargo.toml"
old_st="$work/target/release/st"
export ST_IMAGE_DIR="$work/cache"
cd "$work"
"$old_st" --no-extensions "$old/tests/image-corpus/make.st" image save "$work/app.stimage"
"$new_st" --no-extensions image info "$work/app.stimage" | head -20
"$new_st" --no-extensions image verify "$work/app.stimage"
check=$(cat "$root/tests/image-corpus/check.st")
echo "image-corpus: démarrée telle quelle"
"$new_st" --no-extensions image start "$work/app.stimage" --eval "$check"
echo "image-corpus: migrée par la chaîne complète"
"$new_st" --no-extensions image migrate "$work/app.stimage" -o "$work/app-migrated.stimage"
"$new_st" --no-extensions image start "$work/app-migrated.stimage" --eval "$check"
echo "image-corpus: $ref ok"
