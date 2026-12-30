#!/bin/sh
# A bootable ISO of the bare-metal system (BIOS, and UEFI when GRUB's x86_64-efi files and
# mtools are installed): GRUB loads the kernel (Multiboot) and the image as its module. For
# VirtualBox and real machines; QEMU can also boot it (-cdrom). Build first with os/build.sh.
# Two entries: the REPL on the serial port (the default), the desktop full screen (keyboard and
# mouse on PS/2). GRUB sets up the frame buffer (VBE or GOP) the kernel asks for.
# Usage: os/mkiso.sh [OUT.iso] [KERNEL ARGS...]   (default os/out/st-os.iso; e.g. "reboot")
# Needs grub-mkrescue (grub-pc-bin, grub-efi-amd64-bin) and xorriso.
set -e
cd "$(dirname "$0")"
iso=${1:-out/st-os.iso}
[ $# -gt 0 ] && shift
args="$*"
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
mkdir -p "$root/boot/grub"
cp out/st-os "$root/boot/st-os"
cp out/st-os.img "$root/boot/st-os.img"
# the shipped native code cache (#585), when os/build.sh made it
native=
if [ -e out/st-os.native ]; then
  cp out/st-os.native "$root/boot/st-os.native"
  native="module /boot/st-os.native st-os.native"
fi
cat >"$root/boot/grub/grub.cfg" <<CFG
insmod all_video
insmod iso9660
insmod part_msdos
insmod multiboot
search --no-floppy --file --set=root /boot/st-os
serial --unit=0 --speed=115200
terminal_input serial console
terminal_output serial console
set timeout=1
menuentry "Smalltalk (st-os)" {
  multiboot /boot/st-os $args
  module /boot/st-os.img st-os.img
  $native
  boot
}
menuentry "Smalltalk desktop (st-os)" {
  multiboot /boot/st-os desktop stop-on-error $args
  module /boot/st-os.img st-os.img
  $native
  boot
}
CFG
# UEFI needs mtools (mformat) for the EFI partition: without it, BIOS only
platforms=
if ! command -v mformat >/dev/null 2>&1 && [ -d /usr/lib/grub/i386-pc ]; then
  echo "os/mkiso.sh: no mtools: BIOS only (no UEFI)" >&2
  platforms="-d /usr/lib/grub/i386-pc"
fi
rm -f "$iso"
# shellcheck disable=SC2086
grub-mkrescue $platforms -o "$iso" "$root" 2>&1 | grep -v "^xorriso : UPDATE" || true
[ -s "$iso" ] && echo "$iso"
