# Assistant du FFI distant (hors de cargo) : GObject Introspection (girepository-2.0, GLib >= 2.80).
#   make              st-ffi et st-display
#   make st-display   assistant d'affichage de l'IHM native (GTK 4 par dlopen : ni en-têtes ni pkg-config)
#   make fuzz         fuzz-wire (clang, libFuzzer + ASan + UBSan) ; ./fuzz-wire -max_total_time=60 corpus/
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

st-display: st-display.c wire.c wire.h
	$(CC) $(CFLAGS) $(WARN) -o $@ st-display.c wire.c -ldl -lm

fuzz-wire: fuzz-wire.c wire.c wire.h
	clang -O1 -g -fsanitize=fuzzer,address,undefined -fno-sanitize-recover=undefined $(WARN) -o $@ fuzz-wire.c wire.c -lm

fuzz: fuzz-wire

check: st-ffi st-display
	./test.sh

clean:
	rm -f st-ffi st-display fuzz-wire

.PHONY: all fuzz check clean
