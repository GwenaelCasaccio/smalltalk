#!/bin/sh
# Runs the bare-metal system in QEMU, the console on the terminal (serial port on stdio, no
# screen). Build it first with os/build.sh.
# Usage: os/qemu.sh [--script FILE.st] [--virtual-clock] [--gui] [--desktop] [--append WORDS]
#                   [--tcg] [--no-image] [--native FILE | --no-native] [--disk FILE] [--net SPEC] [--mac MAC] [--iso FILE]
#                   [--uefi] [--gdb] [-- QEMU ARGS...]
#   --script F       run the Smalltalk file F, then power off (exit status: the script's)
#   --virtual-clock  the VM's clock counts instructions (deterministic tests)
#   --gui            show the screen in a QEMU window (the console stays on the terminal)
#   --desktop        the Monolithe desktop full screen instead of the REPL (implies --gui)
#   --append W       more words for the kernel command line (fb=800x600, keymap=fr...)
#   --tcg            without KVM (slower; the default tries KVM first)
#   --no-image       no image module: the image of the disk (/boot/st-os.img), else the
#                    Smalltalk kernel from its sources (minutes without a JIT)
#   --native FILE    the shipped native code cache given to the kernel (default
#                    out/st-os.native when it exists, made by os/build.sh); --no-native: none
#   --disk FILE      a SATA disk (AHCI controller) backed by FILE (raw): the file system of the
#                    system (os/mkimage --disk makes one with the image; a blank file is formatted
#                    at the first commit)
#   --net SPEC       an e1000 network card on the QEMU network back end SPEC (-netdev SPEC):
#                    user (QEMU's NAT, DHCP; user,hostfwd=tcp:127.0.0.1:5555-:7 for a port on
#                    the host), socket,listen=:5560 and socket,connect=127.0.0.1:5560 (two
#                    machines on one wire); without it, no card
#   --mac MAC        the card's address (two machines on one wire need two)
#   --iso FILE       boot FILE (os/mkiso.sh, os/dist.sh) from the optical drive through its GRUB
#                    instead of loading the kernel directly (--script, --append, --no-image ignored)
#   --uefi           with --iso: UEFI firmware (OVMF, $OVMF_CODE or /usr/share/OVMF) instead of BIOS,
#                    on the q35 machine
#   --gdb            QEMU's gdb server on localhost:1234, the machine stopped before its first
#                    instruction: gdb os/out/st-os -ex 'target remote :1234' (see docs/os.md)
# Ctrl-D at the REPL stops the system; Ctrl-A X leaves QEMU.
# The exit status is the system's (0 = success), or 255 when QEMU stopped otherwise.
cd "$(dirname "$0")"
out=out
# from the release archive (os/dist.sh): the files next to this script
[ ! -e out/st-os ] && [ -e st-os ] && out=.
script=
append=
display="-display none"
accel="-accel kvm -accel tcg"
# OS_TCG=1: never KVM (as --tcg)
[ "${OS_TCG:-0}" = 1 ] && accel="-accel tcg"
image=$out/st-os.img
native=$out/st-os.native
disk=
net=
mac=
iso=
uefi=
gdb=
while [ $# -gt 0 ]; do
  case "$1" in
    --script) script="$2"; append="$append script"; shift 2 ;;
    --virtual-clock) append="$append virtual-clock"; shift ;;
    --gui) display=; shift ;;
    --desktop) display=; append="$append desktop"; shift ;;
    --append) append="$append $2"; shift 2 ;;
    --tcg) accel="-accel tcg"; shift ;;
    --no-image) image=; shift ;;
    --native) native="$2"; shift 2 ;;
    --no-native) native=; shift ;;
    --disk) disk="$2"; shift 2 ;;
    --net) net="$2"; shift 2 ;;
    --mac) mac=",mac=$2"; shift 2 ;;
    --iso) iso="$2"; shift 2 ;;
    --uefi) uefi=1; shift ;;
    --gdb) gdb="-gdb tcp:127.0.0.1:1234 -S"; shift ;;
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
case "$iso" in
  ""|/*) ;;
  *) iso="$OLDPWD/$iso" ;;
esac
case "$native" in
  ""|/*|out/*|./*) ;;
  *) native="$OLDPWD/$native" ;;
esac
[ -n "$native" ] && [ ! -e "$native" ] && native=
modules="$image"
if [ -n "$script" ]; then
  # the script is the second module: an empty first module when there is no image
  [ -z "$image" ] && { : > $out/empty.img; modules=$out/empty.img; }
  modules="$modules,$script"
fi
# the shipped native code cache: a module found by its name (.native), after the others
if [ -n "$native" ]; then
  [ -z "$modules" ] && { : > $out/empty.img; modules=$out/empty.img; }
  modules="$modules,$native"
fi
# no network card unless asked (QEMU's pc machine has one by default)
nic="-nic none"
[ -n "$net" ] && nic=
# the ISO through its boot loader (and firmware) instead of the kernel and its modules
firmware=
if [ -n "$iso" ]; then
  if [ -n "$uefi" ]; then
    code=${OVMF_CODE:-}
    for f in /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd /usr/share/ovmf/OVMF.fd /usr/share/qemu/OVMF.fd; do
      [ -z "$code" ] && [ -e "$f" ] && code=$f
    done
    [ -n "$code" ] || { echo "os/qemu.sh: no OVMF firmware (set OVMF_CODE)" >&2; exit 2; }
    # q35: OVMF's reads from the pc machine's IDE optical drive fail under GRUB
    firmware="-machine q35 -drive if=pflash,format=raw,readonly=on,file=$code"
  fi
  # shellcheck disable=SC2086
  set -- $firmware -drive "if=ide,index=2,media=cdrom,format=raw,readonly=on,file=$iso" "$@"
else
  # shellcheck disable=SC2086
  set -- -kernel $out/st-os ${modules:+-initrd "$modules"} ${append:+-append "$append"} "$@"
fi
# shellcheck disable=SC2086
qemu-system-x86_64 $accel -cpu max -m 1G -no-reboot $display -vga std -serial stdio \
  -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
  $nic ${net:+-netdev "$net,id=net0" -device "e1000,netdev=net0$mac"} \
  ${disk:+-device ahci,id=ahci -drive "if=none,id=disk0,format=raw,file=$disk" -device ide-hd,drive=disk0,bus=ahci.0} \
  $gdb "$@"
status=$?
# isa-debug-exit: QEMU exits with 2 * code + 1
if [ $((status % 2)) -eq 1 ]; then
  exit $(((status - 1) / 2))
fi
exit 255
