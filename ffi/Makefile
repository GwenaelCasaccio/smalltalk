# Assistant du FFI distant (hors de cargo) : GObject Introspection (girepository-2.0, GLib >= 2.80).
#   make              st-ffi et st-display
#   make st-display   assistant d'affichage de l'IHM native : Cocoa sous macOS, ailleurs GTK 4 par dlopen
#                     (ni en-têtes ni pkg-config)
#   make st-session   Linux only: the Wayland compositor as the session on a VT (logind, DRM/KMS, libinput,
#                     loaded by dlopen: the kernel headers and a C compiler suffice; docs/wayland.md)
#   make fuzz         fuzz-wire and fuzz-session (clang, libFuzzer + ASan + UBSan) ; ./fuzz-wire -max_total_time=60 corpus/
#   make check        ./test.sh (codec contre la VM, protocole sur Gio et GObject, GTK si un écran existe)
# Sans pkg-config pour GLib : make GI_CFLAGS='-I…' GI_LIBS='…'

CC ?= cc
CFLAGS ?= -O2 -g
WARN = -Wall -Wextra -Wno-unused-parameter -std=c11 -D_DEFAULT_SOURCE
GI_CFLAGS ?= $(shell pkg-config --cflags girepository-2.0 gobject-2.0 glib-2.0)
GI_LIBS ?= $(shell pkg-config --libs girepository-2.0 gobject-2.0 glib-2.0)

all: st-ffi st-display

st-ffi: st-ffi.c wire.c wire.h
	$(CC) $(CFLAGS) $(WARN) $(GI_CFLAGS) -o $@ st-ffi.c wire.c $(GI_LIBS) -lm

# st-display : dorsal Cocoa sous macOS (AppKit, rien à installer), GTK 4 ailleurs ; même protocole,
# même cœur (display-core.c). make st-display-gtk force le dorsal GTK (macOS avec GTK 4).
UNAME_S := $(shell uname -s)
DISPLAY_CORE = display-core.c display-core.h wire.c wire.h
ifeq ($(UNAME_S),Darwin)
st-display: st-display-mac.m $(DISPLAY_CORE)
	$(CC) $(CFLAGS) -Wall -Wextra -Wno-unused-parameter -fobjc-arc -o $@ st-display-mac.m display-core.c wire.c -framework Cocoa -lm
else
st-display: st-display.c $(DISPLAY_CORE)
	$(CC) $(CFLAGS) $(WARN) -o $@ st-display.c display-core.c wire.c -ldl -lm
endif

st-display-gtk: st-display.c $(DISPLAY_CORE)
	$(CC) $(CFLAGS) $(WARN) -o $@ st-display.c display-core.c wire.c -ldl -lm

# Linux only (DRM/KMS ioctls of the kernel headers, linux/input-event-codes.h)
st-session: st-session.c wire.c wire.h
	$(CC) $(CFLAGS) $(WARN) -o $@ st-session.c wire.c -ldl -lm

fuzz-session: fuzz-session.c st-session.c wire.c wire.h
	clang -O1 -g -fsanitize=fuzzer,address,undefined -fno-sanitize-recover=undefined $(WARN) -Wno-unused-function -o $@ fuzz-session.c wire.c -ldl -lm

fuzz-wire: fuzz-wire.c wire.c wire.h
	clang -O1 -g -fsanitize=fuzzer,address,undefined -fno-sanitize-recover=undefined $(WARN) -o $@ fuzz-wire.c wire.c -lm

fuzz: fuzz-wire fuzz-session

check: st-ffi st-display
	./test.sh

clean:
	rm -f st-ffi st-display st-display-gtk st-session fuzz-wire fuzz-session

.PHONY: all fuzz check clean
