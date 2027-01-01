# Wayland compositor in Smalltalk (epic #616)

The main development machine runs GNOME on Wayland (mutter, `XDG_SESSION_TYPE=wayland`, Xwayland rootless on `:0`). The X11 manager of epic #560 cannot manage that session: on Wayland the window manager is the compositor. This epic builds a compositor in Smalltalk. Steps: #602-#615.

## Step 0 (#602): inventory and decisions (2026-12-31)

### Starting point

- Epic #560 is done: `88-x11.st` (protocol), `88-x11server.st` (simulated server, transcripts), `95-wm*.st` (manager, frames, workspaces, tiling, panel), `docs/wm.md`. Its step 11 study (#559, [wm.md](wm.md)) concluded "not now", for two reasons. The VM has no descriptor passing and no shared memory. And composing in Smalltalk is slow: a 1920 × 1080 `Form` copy takes 16 ms, a full-screen draw 25 ms, so 20 to 40 full-screen frames a second.
- Sockets (`src/net.rs`, `src/net_real.rs`): one thread per connection, received bytes kept in memory, bytes to send queued; Unix sockets as `unix:PATH`; `MemNet` simulates them for `MemFs`. No ancillary data anywhere.
- `Sys` ops end at 96 (`WRITE_AT`). Generic ops bill their input bytes and the results read with `FETCH`, so a new op that goes through `Fs::call` is billed without extra code.
- Light vats reach `Sys` ops only through `FileAccess>>permits:a:b:`: an op it does not list is refused.
- The host has Xwayland 24.1 but no weston, foot or sway, and no protocol XML (`libwayland-dev` is not installed). The XML files are taken from upstream (wayland 1.23.1, wayland-protocols 1.38).

**Usable today**: rootful Xwayland is an ordinary window on GNOME (`Xwayland :1 -geometry 1600x1000 -decorate`), and `st wm --display=:1` should manage the X applications started inside it with `DISPLAY=:1` (not tried yet).

### Decisions

**One `Sys` op for descriptors, `FD` (107).** Its first argument is a command, as for `SHARED_BUFFER`. Descriptors are kept in a per-`Fs` handle table and Smalltalk sees only handle numbers. There is no Wayland-specific code in the VM. The commands are:
- `recv` and `count`: the descriptors received on a Unix socket, in arrival order;
- `send`: bytes with descriptors attached, at most 28 per message, like libwayland;
- `memfd`: anonymous shared memory;
- `size`, `info`, `read` (positional, with an optional row stride), `write` and `resize` (only on memory created here), `close`.

**No `mmap`.** Reading a client's pool with positional reads (`pread`) means:
- a client that truncates its memory cannot raise `SIGBUS` in the VM; the read just returns fewer bytes. libwayland-server needs a `SIGBUS` handler (`wl_shm_buffer_begin_access`) for this;
- no foreign memory sits in the VM's address space. The heap cannot point outside itself, so `mmap` would not save the copy into a `Form`;
- `MemFs` can simulate it exactly;
- each call is bounded and billed.

**A received descriptor is read-only**, whatever its open mode: the system never writes into a peer's memory. Writing is for memory it created (keymaps, buffers of the test client and of a nested client). Pipes for the clipboard come later (step 12), as do descriptors inherited by spawned programs (Xwayland, step 10).

**Bounds.** These are the limits for hostile peers:

| What | Limit | Over it |
|---|---|---|
| open handles per `Fs` | 1024 | `-EMFILE` |
| descriptors per `send` | 28 | `-EINVAL` |
| received descriptors waiting on one socket | 1024 | the connection fails ("too many descriptors"), extras closed |
| `memfd` and `resize` size | 1 GiB | `-EFBIG` |
| bytes per `read` (rows × row bytes) | 16 MiB | `-EINVAL` |

**Protocol subset** (versions are fixed in step 2, the lowest GTK 4, Qt 6, foot and Firefox accept):
- core: `wl_display`, `wl_registry`, `wl_callback`, `wl_compositor`, `wl_region`, `wl_surface`, `wl_shm` (ARGB8888 and XRGB8888), `wl_shm_pool`, `wl_buffer`, `wl_output`, `wl_seat`, `wl_keyboard`, `wl_pointer`;
- shell: `xdg_wm_base`, `xdg_surface`, `xdg_toplevel`, `xdg_popup`, `xdg_positioner`, `zxdg_decoration_manager_v1`;
- later: `wl_subcompositor`, `wl_data_device_manager` (clipboard, step 12), `xwayland_shell_v1` (step 10).
- Not supported: `linux-dmabuf` and EGL. Without them GTK 4 draws with cairo into shared memory (`GSK_RENDERER=cairo`), and Firefox renders in software.

**Tables from the XML.** The upstream XML files go into `tests/wayland/protocols/` (MIT licence, kept in each file). A Smalltalk generator writes `st/kernel/88-wlprotocols.st` from them, and a test checks that the file is up to date. There is no build-time dependency on libwayland.

### Testing layers

| Layer | Checks | Where |
|---|---|---|
| Simulated descriptors (`MemFs`/`MemNet`) | the op itself, the codec, the compositor's logic | harness, every step |
| Simulated client and compositor (step 3) | protocol semantics, composition by checksum | harness |
| Transcripts recorded against weston headless (container) | the codec against a real peer | harness |
| Nested on the GNOME session (step 8) | real applications by hand | development machine |
| Headless output with real clients (step 9) | weston-terminal, foot, gtk4-demo, Firefox | existing `ffi` CI job |

### Budget

Composition is damage-only. Copying a damaged rectangle costs one `read` with a row stride, which is one system call and one copy, plus the `Form` copy measured in #559. A full 1920 × 1080 client frame is about 8 MB, read in 16 ms (bounded to 16 MiB per call) and composed in 25 ms. Step 7 measures this again with real clients.

### Where the code lives

| File | Contents | Package |
|---|---|---|
| `src/fs.rs`, `src/net.rs`, `src/net_real.rs` | op `FD` (107) | VM |
| `st/kernel/88-net.st` | `Socket>>send:fds:`, `nextFd`, `Descriptor` | `Réseau` |
| `st/kernel/88-wayland.st`, `88-waylandprotocols.st` | wire, tables, connection | `Wayland` |
| `st/kernel/88-waylandsim.st` | simulated client and compositor | `Wayland` |
| `st/kernel/95-wl*.st` | the compositor | `Wayland compositor` |

The class prefix is `Wl`, the error is `WaylandError`, and the command is `st wayland`.

## Step 1 (#603): descriptor passing and shared memory, op `FD` (2026-12-31)

One new `Sys` op, `FD` (107), documented in `src/fs.rs`. The commands are parsed once in `net::fd_call`, and the handles live with the sockets, so one trait (`net::FdOps`) has two implementations: `Net` (`RealFs`) and `MemNet` (`MemFs`). `DiskFs`, the bare-metal kernel's file systems and the web page do not know the op and answer `-ENOSYS`.

**Real sockets** (`src/net_real.rs`). Each connection's thread now reads plain Unix sockets with `recvmsg`, so the descriptors that arrive with the bytes are kept (`MSG_CMSG_CLOEXEC` on Linux, `FD_CLOEXEC` set afterwards elsewhere). It writes with `sendmsg` when a group of descriptors is attached to the next byte. The queued bytes carry their stream positions (`queued`, `sent`), so a group leaves with exactly the byte it was attached to, and a write never runs past the next group. The control buffer holds `SCM_MAX_FD` (253) descriptors. When `MSG_CTRUNC` reports more than that, or when more than 1024 descriptors wait untaken, the connection fails; the descriptors are closed when it is dropped. TCP and TLS connections refuse descriptors with `-EINVAL`. Shared memory is a `memfd_create` on Linux and an unlinked file of the temporary directory elsewhere (macOS). Reads are `pread` and writes `pwrite`; neither ever maps the memory.

**Simulated sockets** (`src/net.rs`, `MemNet`). A memory object holds the written bytes and a size. Bytes past what was written, up to the size, read as zeros, so a 1 GiB memory costs only what is written. Objects are counted by the handles and queues that refer to them. A descriptor sent over a `MemNet` Unix socket is the same object on the other side, so writes made after the pass are seen. Truncating the object shortens the receiver's reads, as with a real `memfd`. Everything is deterministic: no thread, no real descriptor.

**Smalltalk** (`88-net.st`):
- `Descriptor` is one handle: `Descriptor sharedMemory: n`, `size`, `info`, `read:at:`, `readRows:of:at:stride:` (one call for a damaged rectangle), `write:at:`, `resize:`, `close`;
- `Socket>>send:fds:`, `fdCount` and `nextFd` (nil when none waits);
- `DescriptorError` (a `NetError`) carries the errno code.

**Authority.** In a light vat, `FileAccess>>permitsFd:` allows the op only when the network is allowed, and then only for:
- new shared memory;
- the sockets the vat opened;
- the handles it got from `memfd` or `recv`, which `run:…` records next to its sockets.

Outside vats the op is an ordinary system call of the process's capability, so a process port that refuses or simulates `fsSys` covers it too.

**Inventory.** `#serviceMethods` goes from 882 to 884, for the two entry points `Descriptor class >> sys:b:` and `fetch`. The ceiling's reason is written in `tests/sunit/inventory.st`.

**Measurements** (`st`, release build, on a machine shared with other builds, so orders of magnitude only):

| Operation, 1920 × 1080 × 4 bytes of shared memory | Wall clock |
|---|---|
| fill it with 1080 `write:at:` of one row | 69 ms |
| read the whole frame in one `readRows:` (8.3 MB into a new `String`) | 14 ms |
| the same with one `read:at:` per row | 149 ms |
| read an 800 × 24 damaged band with `readRows:` | 0.12 ms |

The per-call cost (about 0.13 ms with its `FETCH`) is what the stride saves. A full frame costs about as much as the `Form` copy measured in #559 (16 ms).

**Tests.** All of them fail without the op, which answered `-ENOSYS`.
- Rust, `src/fs.rs`. `fd_passing` runs on both `MemFs` (`memfs_fd_passing`) and `RealFs` (`realfs_fd_passing`, a real Unix socket and a real `memfd`). It covers:
  - the pass and the sharing after it;
  - read-only received handles;
  - strided reads, rows cut at the end, truncated memory;
  - 28 descriptors and then 29;
  - an empty message, a bad handle, an unknown socket;
  - every size and overflow bound;
  - a malformed command;
  - TCP refusing descriptors;
  - plain sends.

  `memfs_fd_limits` covers the handle table (1024, `-EMFILE`), the receive queue (1024, then the receiving connection fails), and a closed receiver (`-EPIPE`).
- Smalltalk, `tests/sunit/wlfd.st`: the same cases through `Descriptor` and `Socket`, plus `FileAccess`. It passes as is, under `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`, and under `ST_GC_STEP=200 ST_GC_YOUNG=65536`.
- `kernelunits`, `inventory`, `kernelpackages` and `38-typesprims` pass.

## Step 2 (#604): the wire protocol (2026-12-31)

**Code**:
- `st/kernel/88-wayland.st`: the XML reader, interfaces, codec, connection and generator;
- `st/kernel/88-waylandprotocols.st`: the generated tables.

Both belong to the new package `Wayland` (requires `Noyau`, `Réseau`, `Système`) and the category `Wayland`. The guide is [`docs/wayland.md`](../wayland.md).

- **XML.** The upstream files are in `tests/wayland/protocols/`: `wayland.xml` 1.23.1, `xdg-shell.xml` and `xdg-decoration-unstable-v1.xml` from wayland-protocols 1.38, MIT licence. `WlXmlReader` reads only what the tables need: elements and attributes, with the five predefined entities and character references. It skips text, comments, processing instructions and CDATA. It is bounded: 4 MB of input, depth 32, 64 attributes per element. Anything malformed raises a `WaylandError` (unclosed or mismatched tags, two roots, a missing quote or `=`, an unknown entity, an out-of-range character reference).
- **Generator.** `WlProtocolGenerator class >> sourceFor:` turns the three texts into the source of `88-waylandprotocols.st`: one class method per interface returning a literal array, plus `protocols` and `interfaceSelectors`. Signatures use libwayland's letters (`i u f s o n a h`, with `?` for nullable). An untyped `new_id` (`wl_registry.bind`) is written `s u n`, as libwayland does. The generator does no file access: `tests/wayland/generate.st` reads the files and writes the result, and the suite reads the same files from its `MemFs`, so the kernel's service methods stay as they were. The tables cover 29 interfaces, in 17.6 KB of source.
- **Codec** (`WlWriter`, `WlReader`, `WlCodec`):
  - argument types are `int`, `uint`, `fixed` (24.8, decoded exactly as an `Integer` or a `Fraction`), `string` (NUL-terminated, no inner NUL, nil for a null), `object`, `new_id`, `array`, and `fd` (out of band, taken in order from the socket's received descriptors);
  - a message is at most 4096 bytes (libwayland's default);
  - a size under 8 or not a multiple of 4 is an error, and so is a message with bytes left after its arguments (libwayland ignores them; we refuse them);
  - padding bytes are not checked.
- **Connection** (`WlConnection`). It is one end of a connection, client or server: the object map (interface and version of each id) and id allocation.
  - **Ids.** A client allocates from 2, reusing ids freed by `delete_id`; a server allocates from `0xFF000000`.
  - **Sending.** `send:to:args:` sends a message; `send:to:new:args:` also registers the new object. A typed new id gets the parent's version; for `wl_registry.bind` it gets the version written in the message.
  - **Decoding.** `nextMessage` waits on the socket; `nextBuffered` and `feed:fds:` work without a socket. Before a message is acted on, decoding checks the object, the opcode, the version (`since`), the interface of object arguments, new ids (sender's range, not in use, registered), and the interface and version of `bind`. These errors are `WaylandProtocolError`s carrying the object and the `wl_display` error code (`invalid_object` 0, `invalid_method` 1, `no_memory` 2 for more than 32768 objects).
- **Fuzz target `wayland`** (`tests/fuzz.rs`, `docs/fuzz.md`). An input is read three ways:
  - as XML;
  - as a header;
  - as a message stream, decoded by a server-side and a client-side connection that know 18 objects, with three descriptors available.

  Only `WaylandError` may be raised, and each accepted message must encode again to bytes that decode to the same arguments. The seeds are real requests and events, among them `create_pool` with a descriptor and `wl_display.error`.

**Measurements** (`st`, release build, wall clock, on a machine shared with three other builds, so the numbers are noisy):

| What | Cost |
|---|---|
| `WlProtocol standard` (29 interfaces from the tables) | 150 ms (once per connection) |
| generating the tables from the three XML files | 3.9 s |
| encoding one `wl_surface.damage_buffer` through `WlConnection` (steady, 2000 in a row) | 0.65 ms |
| decoding one (steady) | 0.35 to 0.6 ms |
| in the harness, `testGeneratedTablesAreUpToDate` | over 5 virtual seconds (its timeout is 120) |

Encoding is slow for what it does. The profile shows `WlWriter>>u32:` and `WriteStream` growth, and the same holds for `X11Writer>>u32:` here, which also measured 0.7 ms per request in #559. A client sends about four messages per surface frame (attach, damage, frame, commit), so this is acceptable for now. Step 4 measures whole frames and fixes the codec if it shows.

**Tests.**
- `tests/sunit/wlproto.st` (11 tests) covers:
  - the tables up to date, and the tables' contents (types, nullability, `since`, enums, 29 interfaces);
  - bytes on the wire for `get_registry` and `bind`;
  - every argument type, both ways;
  - bounds: the longest `set_title`, 4096 + 4 bytes, sizes 4 and 10, a partial header;
  - partial messages that wait for their bytes;
  - 16 malformed messages, each with its message;
  - the object and code carried by protocol errors;
  - id reuse after `delete_id`;
  - the XML reader on valid and 11 malformed or too deep inputs;
  - a real client and server on a `MemNet` Unix socket: registry, `global`, `bind`, and `wl_shm.create_pool` with shared memory read on the server side.
- The harness gives `wl*` suites `/wayland/protocols/*.xml` and `/wayland/88-waylandprotocols.st`.
- `wlproto` passes as is, under `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`, and under `ST_GC_STEP=200 ST_GC_YOUNG=65536`. `wlfd`, `inventory` and `kernelunits` pass.
- `tests/stl/99-recipetool.txt`: the `bureau` recipe goes from 289 to 291 units (288 to 290 before the TLS merge), for the two new kernel files of the `Wayland` package.
- Fuzzing: `wayland_smoke` runs 300 executions with 0 findings in 48 s. A 60 s campaign (`./fuzz/run.sh wayland 60`) ran 178 executions with 0 findings. The driver keeps the protocol tables between inputs: the first version rebuilt them twice per input and ran only 161 executions in 600 s.

## Rebase on the TLS merge (2026-12-31)

PR #600 (TLS) took `Sys` ops 97 to 104 first, so the descriptor op `FD` is now 107 (105 and 106 go to `TLS_IDENTITY` and `TLS_ANCHORS` of PR #636) (`src/fs.rs`, `Descriptor class >> sys:b:`, `FileAccess`, `wlfd`, this journal and the guide). The real-socket thread of `src/net_real.rs` now runs the sans-I/O TLS engine of #600: descriptors are read with `read_fds` and written with `send_some` for every connection, and TLS connections still refuse them (`fd_capable`). `inventory`: `#serviceMethods` 886 (TLS) + 2 = 888; `99-recipetool`: 289 (TLS) + 2 = 291 units.

Two CI failures of #633 fixed with it. `tests/stl/15-gcfallback.st` kept a fixed 38.4 MB live beside the kernel in the 64 MB harness heap; the Wayland files add about 250 KB of live kernel (26.95 MB → 27.20 MB after `gcAtOnce`), which was more than its margin. It now keeps all the free space but 12 MB, measured after a collection, so it no longer depends on the kernel's size and still checks both outcomes (24 MB refused after the fallback's collection, accepted once the live set is released). The latest stable clippy (1.100) asks for `VecDeque::append` instead of `extend(drain(..))` in `net_real.rs`.

Rebased again on master 28511e84 (#634, #635, #637): `inventory` `#serviceMethods` 887 (master) + 2 = 889; the `bureau` recipe stays at 289 + 2 = 291 units; boot objects remade.
