#!/bin/sh
# Assistant du FFI distant : construit, puis vérifié contre la VM (st --test, CLI : aucun fichier
# touché, l'assistant est lancé et piloté par ses tubes).
#   ffi/test.sh                    codec et protocole (Gio, GObject : sans écran)
#   FFI_GTK=1 ffi/test.sh          aussi GTK 4 (un écran : DISPLAY ou WAYLAND_DISPLAY, xvfb-run en CI)
#   FFI_FUZZ_SECONDS=60 ffi/test.sh   aussi le fuzz du décodeur (clang avec libFuzzer)
# GI_CFLAGS / GI_LIBS : sans pkg-config pour GLib (voir ffi/Makefile).
set -e
cd "$(dirname "$0")/.."
make -C ffi st-ffi
cargo build -q --release --bin st
ST_FFI=ffi/st-ffi ./target/release/st --test ffi/tests/assistant.st
if [ "${FFI_GTK:-0}" = 1 ]; then
  ST_FFI=ffi/st-ffi ./target/release/st --test ffi/tests/gtk.st
fi
if [ "${FFI_FUZZ_SECONDS:-0}" -gt 0 ]; then
  make -C ffi fuzz-wire
  corpus=$(mktemp -d)
  ./ffi/fuzz-wire -max_total_time="$FFI_FUZZ_SECONDS" -max_len=4096 "$corpus"
  rm -rf "$corpus"
fi
