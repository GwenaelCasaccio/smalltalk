#!/bin/sh
# Runs the bare-metal system in QEMU, the console on the terminal (serial port on stdio, no
# screen). Build it first with os/build.sh.
# Usage: os/qemu.sh [--script FILE.st] [--virtual-clock] [--gui] [--desktop] [--append WORDS]
#                   [--tcg] [--no-image] [-- QEMU ARGS...]
#   --script F       run the Smalltalk file F, then power off (exit status: the script's)
#   --virtual-clock  the VM's clock counts instructions (deterministic tests)
#   --gui            show the screen in a QEMU window (the console stays on the terminal)
#   --desktop        the Monolithe desktop full screen instead of the REPL (implies --gui)
#   --append W       more words for the kernel command line (fb=800x600, keymap=fr...)
#   --tcg            without KVM (slower; the default tries KVM first)
#   --no-image       no image module: the image of the disk (/boot/st-os.img), else the
#                    Smalltalk kernel from its sources (minutes without a JIT)
#   --disk FILE      a SATA disk (AHCI controller) backed by FILE (raw): the file system of the
#                    system (os/mkimage --disk makes one with the image; a blank file is formatted
#                    at the first commit)
# Ctrl-D at the REPL stops the system; Ctrl-A X leaves QEMU.
# The exit status is the system's (0 = success), or 255 when QEMU stopped otherwise.
cd "$(dirname "$0")"
out=out
script=
append=
display="-display none"
accel="-accel kvm -accel tcg"
# OS_TCG=1: never KVM (as --tcg)
[ "${OS_TCG:-0}" = 1 ] && accel="-accel tcg"
image=$out/st-os.img
disk=
while [ $# -gt 0 ]; do
  case "$1" in
    --script) script="$2"; append="$append script"; shift 2 ;;
    --virtual-clock) append="$append virtual-clock"; shift ;;
    --gui) display=; shift ;;
    --desktop) display=; append="$append desktop"; shift ;;
    --append) append="$append $2"; shift 2 ;;
    --tcg) accel="-accel tcg"; shift ;;
    --no-image) image=; shift ;;
    --disk) disk="$2"; shift 2 ;;
    --) shift; break ;;
    *) echo "os/qemu.sh: unknown option $1" >&2; exit 2 ;;
  esac
done
case "$script" in
  ""|/*) ;;
  *) script="$OLDPWD/$script" ;;
esac
case "$disk" in
  ""|/*) ;;
  *) disk="$OLDPWD/$disk" ;;
esac
modules="$image"
if [ -n "$script" ]; then
  # the script is the second module: an empty first module when there is no image
  [ -z "$image" ] && { : > $out/empty.img; modules=$out/empty.img; }
  modules="$modules,$script"
fi
# shellcheck disable=SC2086
qemu-system-x86_64 $accel -m 1G -no-reboot $display -vga std -serial stdio \
  -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
  ${disk:+-device ahci,id=ahci -drive "if=none,id=disk0,format=raw,file=$disk" -device ide-hd,drive=disk0,bus=ahci.0} \
  -kernel $out/st-os ${modules:+-initrd "$modules"} ${append:+-append "$append"} "$@"
status=$?
# isa-debug-exit: QEMU exits with 2 * code + 1
if [ $((status % 2)) -eq 1 ]; then
  exit $(((status - 1) / 2))
fi
exit 255
