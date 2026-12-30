#!/bin/sh
# A VirtualBox machine for the bare-metal system (epic #81, step 9), from os/dist.sh's results:
# the ISO in the optical drive, the data disk (converted to VDI) on a SATA (AHCI) controller, an
# Intel PRO/1000 MT Desktop card on NAT (DHCP), the first serial port written to a file (the
# console: the system's log and REPL output). Then: VBoxManage startvm NAME (--type headless).
# Usage: os/vbox.sh [NAME] [--recreate]   (default name st-os)
# VBOX_USER_HOME chooses VirtualBox's settings directory, as for VBoxManage.
set -e
cd "$(dirname "$0")"
name=st-os
recreate=0
for a in "$@"; do
  case "$a" in
    --recreate) recreate=1 ;;
    -*) echo "os/vbox.sh: unknown option $a" >&2; exit 2 ;;
    *) name=$a ;;
  esac
done
out=$(pwd)/out
# from the release archive (os/dist.sh): the files next to this script
[ ! -e out/st-os.iso ] && [ -e st-os.iso ] && out=$(pwd)
for f in "$out/st-os.iso" "$out/st-os.disk"; do
  [ -s "$f" ] || { echo "os/vbox.sh: $f missing: run os/dist.sh first" >&2; exit 1; }
done
if VBoxManage showvminfo "$name" >/dev/null 2>&1; then
  [ "$recreate" = 1 ] || { echo "os/vbox.sh: a machine named $name exists (--recreate replaces it)" >&2; exit 1; }
  VBoxManage unregistervm "$name" --delete
fi
rm -f "$out/$name.vdi"
VBoxManage convertfromraw "$out/st-os.disk" "$out/$name.vdi" --format VDI >/dev/null
VBoxManage createvm --name "$name" --ostype Other_64 --register >/dev/null
VBoxManage modifyvm "$name" --memory 1024 --cpus 1 --ioapic on --firmware bios \
  --graphicscontroller vboxvga --vram 16 --mouse ps2 --keyboard ps2 \
  --nic1 nat --nictype1 82540EM \
  --uart1 0x3F8 4 --uartmode1 file "$out/$name-serial.log" \
  --boot1 dvd --boot2 none --boot3 none --boot4 none
VBoxManage storagectl "$name" --name IDE --add ide
VBoxManage storageattach "$name" --storagectl IDE --port 0 --device 0 --type dvddrive --medium "$out/st-os.iso"
VBoxManage storagectl "$name" --name SATA --add sata --controller IntelAhci --portcount 1
VBoxManage storageattach "$name" --storagectl SATA --port 0 --device 0 --type hdd --medium "$out/$name.vdi"
echo "machine $name: VBoxManage startvm $name   (console in $out/$name-serial.log)"
