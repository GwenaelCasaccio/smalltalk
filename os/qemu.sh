#!/bin/sh
# Runs the bare-metal system in QEMU, the console on the terminal (serial port on stdio, no
# screen). Build it first with os/build.sh.
# Usage: os/qemu.sh [--script FILE.st] [--virtual-clock] [--tcg] [--no-image] [-- QEMU ARGS...]
#   --script F       run the Smalltalk file F, then power off (exit status: the script's)
#   --virtual-clock  the VM's clock counts instructions (deterministic tests)
#   --tcg            without KVM (slower; the default tries KVM first)
#   --no-image       load the Smalltalk kernel from its sources (minutes without a JIT)
# Ctrl-D at the REPL stops the system; Ctrl-A X leaves QEMU.
# The exit status is the system's (0 = success), or 255 when QEMU stopped otherwise.
cd "$(dirname "$0")"
out=out
script=
append=
accel="-accel kvm -accel tcg"
# OS_TCG=1: never KVM (as --tcg)
[ "${OS_TCG:-0}" = 1 ] && accel="-accel tcg"
image=$out/st-os.img
while [ $# -gt 0 ]; do
  case "$1" in
    --script) script="$2"; append="$append script"; shift 2 ;;
    --virtual-clock) append="$append virtual-clock"; shift ;;
    --tcg) accel="-accel tcg"; shift ;;
    --no-image) image=; shift ;;
    --) shift; break ;;
    *) echo "os/qemu.sh: unknown option $1" >&2; exit 2 ;;
  esac
done
case "$script" in
  ""|/*) ;;
  *) script="$OLDPWD/$script" ;;
esac
modules="$image"
if [ -n "$script" ]; then
  # the script is the second module: an empty first module when there is no image
  [ -z "$image" ] && { : > $out/empty.img; modules=$out/empty.img; }
  modules="$modules,$script"
fi
# shellcheck disable=SC2086
qemu-system-x86_64 $accel -m 1G -no-reboot -display none -serial stdio \
  -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
  -kernel $out/st-os ${modules:+-initrd "$modules"} ${append:+-append "$append"} "$@"
status=$?
# isa-debug-exit: QEMU exits with 2 * code + 1
if [ $((status % 2)) -eq 1 ]; then
  exit $(((status - 1) / 2))
fi
exit 255
