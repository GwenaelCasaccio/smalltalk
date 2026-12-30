#!/bin/sh
# Builds the bare-metal system (epic #81): the kernel (os/kernel, x86_64-unknown-none) and the
# image it resumes (written on the host by os/mkimage). Results in os/out/:
#   st-os      the kernel (ELF, Multiboot: QEMU -kernel, GRUB)
#   st-os.img  the image, given to the kernel as its first module
#   st-os.native  the native code cache shipped with it (#585: regions of VM code compiled on the
#              host with the kernel's code, a module the kernel finds by its name)
# Usage: os/build.sh [--debug]   (the kernel in the dev profile)
set -e
cd "$(dirname "$0")"
profile=release
[ "$1" = "--debug" ] && profile=dev
mkdir -p out
(cd kernel && cargo build --profile "$profile")
(cd mkimage && cargo build --release)
dir=release
[ "$profile" = dev ] && dir=debug
cp "kernel/target/x86_64-unknown-none/$dir/st-os" out/st-os
mkimage/target/release/st-os-mkimage out/st-os.img
mkimage/target/release/st-os-mkimage --native out/st-os.img out/st-os.native
