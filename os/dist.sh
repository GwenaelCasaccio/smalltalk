#!/bin/sh
# The bare-metal system ready to use (epic #81, step 9): builds the kernel and its image
# (os/build.sh), then in os/out/:
#   st-os.iso   bootable CD or USB image (GRUB, BIOS; UEFI too when GRUB's x86_64-efi files and
#               mtools are installed): the kernel, the image and its native code cache, console on the first serial port
#               and the screen
#   st-os.disk  a SATA data disk (raw, 256 MiB, its last 64 MiB the kernel area of the native code cache) holding the image (/boot/st-os.img); the system
#               keeps its files there (os/qemu.sh --disk, VirtualBox: os/vbox.sh)
# and with --archive NAME, out/NAME.tar.gz with these, the kernel (ELF with symbols, for gdb),
# the image and the guide.
# Usage: os/dist.sh [--archive NAME]
set -e
cd "$(dirname "$0")"
archive=
if [ "$1" = "--archive" ]; then
  archive=$2
  [ -n "$archive" ] || { echo "usage: os/dist.sh [--archive NAME]" >&2; exit 2; }
fi
./build.sh
mkimage/target/release/st-os-mkimage out/st-os.img --disk out/st-os.disk 256 >/dev/null
./mkiso.sh out/st-os.iso >/dev/null
ls -l out/st-os out/st-os.img out/st-os.iso out/st-os.disk | awk '{print $5, $9}'
if [ -n "$archive" ]; then
  rm -rf "out/$archive"
  mkdir -p "out/$archive"
  cp out/st-os out/st-os.img out/st-os.iso out/st-os.disk qemu.sh vbox.sh ../docs/os.md ../LICENSE "out/$archive/"
  [ -e out/st-os.native ] && cp out/st-os.native "out/$archive/"
  tar -C out -czf "out/$archive.tar.gz" "$archive"
  rm -rf "out/$archive"
  echo "out/$archive.tar.gz"
fi
