# Wayland compositor in Smalltalk

Epic #616 (steps #602-#615) builds a Wayland compositor written in Smalltalk. On a Wayland session such as GNOME, the compositor is the window manager, so the X11 manager of [wm.md](wm.md) cannot manage the session's windows. Decisions, measurements and the state of each step are in [journal/wayland.md](journal/wayland.md).

Done so far:
- the descriptor and shared-memory mechanism (step 1);
- the wire protocol (step 2).

The compositor itself comes from step 4 on.

**Today on GNOME Wayland**, before the compositor exists, a rootful Xwayland should give the X11 manager a screen of its own. It opens an ordinary window on the session (not tried yet):

```sh
Xwayland :1 -geometry 1600x1000 -decorate &
st wm --display=:1
DISPLAY=:1 xterm &
```

## Descriptors and shared memory (`Sys` op `FD`)

A compositor receives file descriptors from its clients: shared memory for pixels, keymaps, pipes. One generic system call, op 107 (documented in `src/fs.rs`), gives the system:
- descriptor passing on Unix sockets (`SCM_RIGHTS`);
- anonymous shared memory.

It works the same on the real system (`RealFs`) and in the deterministic test file system (`MemFs`).

```smalltalk
m := Descriptor sharedMemory: 4096.        "writable, zeroed"
m write: 'hello' at: 100.
socket send: 'message bytes' fds: {m}.     "at most 28 descriptors, attached to the first byte"

d := peer nextFd.                          "nil when none waits; peer fdCount"
d read: 5 at: 100.                         "'hello'"
d readRows: 24 of: 3200 at: 0 stride: 7680. "a rectangle of pixels in one call"
d info.                                    "#('file' 4096 false): kind, size, writable"
d close.
```

- The VM keeps descriptors in a handle table. Smalltalk sees only handle numbers, wrapped in `Descriptor`.
- A received descriptor is **read-only**. Only memory made by `sharedMemory:` can be written or resized.
- Reads are positional, never `mmap`. If the peer truncates its memory, a read returns fewer bytes instead of crashing the VM (`SIGBUS`). Callers check the length.
- Limits:
  - 1024 open handles;
  - 1024 descriptors waiting on one socket (more makes that connection fail);
  - 1 GiB of memory;
  - 16 MiB per read.

  Errors raise `DescriptorError` with the errno (`code`).
- Only plain Unix sockets carry descriptors; TCP and TLS refuse them.
- In a light vat, `FileAccess` allows the op only with the network allowed, and only on the sockets and handles the vat opened.

## Wire protocol (`88-wayland.st`)

- **Tables.** The interface tables in `88-waylandprotocols.st` are generated from the upstream XML in `tests/wayland/protocols/` (`wayland.xml`, `xdg-shell.xml`, `xdg-decoration-unstable-v1.xml`) by `WlProtocolGenerator`. To regenerate them, run `./target/release/st tests/wayland/generate.st`, then `st/boot/regen.sh`. `tests/sunit/wlproto.st` fails if the file is out of date. `WlProtocol standard` gives `WlInterface`s by name, with their `WlMessageSpec`s (argument types, nullability, interfaces, `since`, destructor) and their enums.
- **Codec.** `WlCodec` encodes and decodes one message. Its limits:
  - a message is at most 4096 bytes;
  - strings are NUL-terminated, with no NUL inside;
  - fixed numbers are 24.8 (decoded as `Integer` or `Fraction`);
  - descriptors travel out of band.
- **Connection.** `WlConnection client: aSocket` or `server: aSocket` is one end of a connection. It holds the object map (interface and version of each id) and allocates ids: a client uses 2 and up, reusing ids freed by `delete_id`; a server uses `0xFF000000` and up. `send:to:args:` and `send:to:new:args:` (with `#new` where the new id goes) send messages. `nextMessage` waits for the next one; `nextBuffered` takes it without waiting. Without a socket, `feed:fds:` and `takeOutbox` drive it, for tests and fuzzing.
- **Checks on decoding.** Each one raises a `WaylandProtocolError` that carries the object and the `wl_display` error code:
  - unknown object;
  - opcode out of range;
  - a message newer than the object's version;
  - an object argument of the wrong interface;
  - a new id out of the sender's range or already in use;
  - an interface or version unknown to `wl_registry.bind`;
  - a missing descriptor.

  Every decoding error is a `WaylandError`.

## Tests

- Rust: `cargo test --release --lib fd_` for the op, on `MemFs` and on a real Unix socket with a real `memfd`.
- Suites, which see the protocol files under `/wayland/`: `SUNIT_ONLY=wlfd` and `SUNIT_ONLY=wlproto`, with `cargo test --release --test smalltalk smalltalk_suites`.
- Fuzzing: `./fuzz/run.sh wayland 60`; the short campaign is `wayland_smoke` in `tests/fuzz.rs`.
