#!/bin/sh
# Pharo for the cross-language benchmarks (epic #654, step 3; guide docs/benchmarks.md).
#
# Downloads into target/ (nothing here is committed):
#   - a headless Pharo 12 VM and image, checked against the SHA-256 below;
#   - Are We Fast Yet at the pinned commit (its Smalltalk code: the SOM sources loaded into Pharo
#     by AWFY's own SomLoader);
# then builds target/pharo/awfy/AWFY_Pharo.image as AWFY's build.sh does. Afterwards:
#   ./bench/compare.py -i pharo,st-interp,st-jit,st-opt
# files.pharo.org serves "stable" archives that move: when a checksum no longer matches, the
# script stops; check the new archive, then update the checksum and the journal.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T="$ROOT/target/pharo"
AWFY_COMMIT=18be3568b637d26f84fb6b2d2aa108436cd7cfb9
VM_URL=https://files.pharo.org/get-files/120/pharo-vm-Linux-x86_64-stable.zip
VM_SHA=154dbe95488816d72d6fcb2ea7ee5fbb037b9819b6d02509cbcf873ba43bc150
IMAGE_URL=https://files.pharo.org/get-files/120/pharoImage-x86_64.zip
IMAGE_SHA=1fc69710c5febf04e84dd5eff4c10239ac10ad2a2405be93ab049266499eb091

[ "$(uname -sm)" = "Linux x86_64" ] || { echo "pharo-setup: only Linux x86_64 is pinned" >&2; exit 1; }
mkdir -p "$T/dl"
fetch() { # url file sha
  [ -f "$2" ] || curl -sSfL -o "$2.part" "$1" && { [ -f "$2" ] || mv "$2.part" "$2"; }
  echo "$3  $2" | sha256sum -c --quiet - || { echo "pharo-setup: checksum of $1 changed" >&2; exit 1; }
}
fetch "$VM_URL" "$T/dl/vm.zip" "$VM_SHA"
fetch "$IMAGE_URL" "$T/dl/image.zip" "$IMAGE_SHA"
rm -rf "$T/vm" "$T/image" "$T/awfy"
unzip -q "$T/dl/vm.zip" -d "$T/vm"
unzip -q "$T/dl/image.zip" -d "$T/image"

SRC="$ROOT/target/awfy-src"
if [ "$(git -C "$SRC" rev-parse HEAD 2>/dev/null)" != "$AWFY_COMMIT" ]; then
  rm -rf "$SRC"
  git init -q "$SRC"
  git -C "$SRC" fetch -q --depth 1 https://github.com/smarr/are-we-fast-yet.git "$AWFY_COMMIT"
  git -C "$SRC" checkout -q FETCH_HEAD
fi

cp -r "$SRC/benchmarks/Smalltalk" "$T/awfy"
cp "$T"/image/Pharo*.image "$T/awfy/Pharo.image"
cp "$T"/image/Pharo*.changes "$T/awfy/Pharo.changes"
cp "$T"/image/*.sources "$T/awfy/"
cd "$T/awfy"
"$T/vm/pharo" --headless Pharo.image build-image-pharo.st > build.log 2>&1
[ -f AWFY_Pharo.image ] || { echo "pharo-setup: image build failed, see $T/awfy/build.log" >&2; exit 1; }
"$T/vm/pharo" --headless AWFY_Pharo.image eval "Smalltalk version, ' / ', Smalltalk vm version" | head -2
echo "pharo-setup: $T/awfy/AWFY_Pharo.image"
