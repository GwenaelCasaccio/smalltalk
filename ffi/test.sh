#!/bin/sh
# Assistant du FFI distant : construit, puis vérifié contre la VM (st --test, CLI : aucun fichier
# touché, l'assistant est lancé et piloté par ses tubes).
#   ffi/test.sh                    codec et protocole (Gio, GObject : sans écran), file system events
#                                  (GFileMonitor, on a temporary folder), assistant
#                                  d'affichage st-display en --headless, the session helper st-session
#                                  in its fake mode (Linux; no GPU, no logind)
#   FFI_GTK=1 ffi/test.sh          aussi GTK 4 (un écran : DISPLAY ou WAYLAND_DISPLAY, xvfb-run en CI),
#                                  pour st-ffi et pour la fenêtre de st-display
#   FFI_DISPLAY_ONLY=1 ffi/test.sh seulement st-display (macOS : dorsal Cocoa, sans GLib pour st-ffi)
#   FFI_WINDOW=1 ffi/test.sh       aussi la fenêtre de st-display (GTK ou Cocoa ; un écran)
#   FFI_FUZZ_SECONDS=60 ffi/test.sh   aussi le fuzz du décodeur et de st-session (clang avec libFuzzer)
# GI_CFLAGS / GI_LIBS : sans pkg-config pour GLib (voir ffi/Makefile).
set -e
cd "$(dirname "$0")/.."
# GTK 4 sans son accessibilité : sans bus de session (xvfb-run en CI), elle cherchait le bus AT-SPI
# par D-Bus (autolancement par X11) et un Gtk.init sur une vingtaine restait bloqué ; un test GTK
# dépassait alors son délai de 60 s (environ 5 % des lancements du job ffi, jamais le même test)
export GTK_A11Y=none
if [ "${FFI_DISPLAY_ONLY:-0}" = 1 ]; then
  make -C ffi st-display
else
  make -C ffi st-ffi st-display
fi
cargo build -q --release --bin st
if [ "${FFI_DISPLAY_ONLY:-0}" != 1 ]; then
  ST_FFI=ffi/st-ffi ./target/release/st --test ffi/tests/assistant.st
  # file system events (GFileMonitor) on a fresh temporary folder, the only files touched
  fw=$(mktemp -d)
  FW_DIR="$fw" ST_FFI=ffi/st-ffi ./target/release/st --test ffi/tests/filewatch.st || { rm -rf "$fw"; exit 1; }
  rm -rf "$fw"
fi
ST_DISPLAY=ffi/st-display ./target/release/st --test ffi/tests/display.st
# the session helper (Linux only: DRM/KMS headers), in its fake mode
if [ "$(uname -s)" = Linux ] && [ "${FFI_DISPLAY_ONLY:-0}" != 1 ]; then
  make -C ffi st-session
  ST_SESSION=ffi/st-session ./target/release/st --test ffi/tests/session.st
fi
if [ "${FFI_GTK:-0}" = 1 ]; then
  ST_FFI=ffi/st-ffi ./target/release/st --test ffi/tests/gtk.st
fi
if [ "${FFI_GTK:-0}" = 1 ] || [ "${FFI_WINDOW:-0}" = 1 ]; then
  ST_DISPLAY=ffi/st-display ./target/release/st --test ffi/tests/display-window.st
fi
if [ "${FFI_FUZZ_SECONDS:-0}" -gt 0 ]; then
  make -C ffi fuzz-wire
  corpus=$(mktemp -d)
  ./ffi/fuzz-wire -max_total_time="$FFI_FUZZ_SECONDS" -max_len=4096 "$corpus"
  rm -rf "$corpus"
  if [ "$(uname -s)" = Linux ]; then
    make -C ffi fuzz-session
    corpus=$(mktemp -d)
    ./ffi/fuzz-session -max_total_time="$FFI_FUZZ_SECONDS" -max_len=4096 "$corpus"
    rm -rf "$corpus"
  fi
fi
