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
cat >"$root/boot/grub/grub.cfg" <<CFG
insmod all_video
serial --unit=0 --speed=115200
terminal_input serial console
terminal_output serial console
set timeout=1
menuentry "Smalltalk (st-os)" {
  multiboot /boot/st-os $args
  module /boot/st-os.img st-os.img
  boot
}
menuentry "Smalltalk desktop (st-os)" {
  multiboot /boot/st-os desktop $args
  module /boot/st-os.img st-os.img
  boot
}
CFG
grub-mkrescue -o "$iso" "$root" 2>&1 | grep -v "^xorriso : UPDATE" || true
[ -s "$iso" ] && echo "$iso"
