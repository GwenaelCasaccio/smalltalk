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
## Step 3 (#605): simulated peers and recorded transcripts (2026-12-31)

**Code** (`st/kernel/88-waylandsim.st`, package `Wayland`):
- `WlTestClient`, a scripted client. It reads events only when asked (`roundtrip`, `dispatchUntil:`), so a test decides exactly when the compositor's answers are taken. It binds globals, makes surfaces and XRGB/ARGB buffers in shared memory it fills, attaches, damages, commits, asks frame callbacks, makes xdg toplevels and acknowledges their configures (unless `noAutoAck`), answers `ping` (unless `ignorePing`) and keeps every event, the error that closed it and the keymap it was given.
- `WlTranscript`: one frame per message, `{kind. descriptor count. their sizes. length. bytes}`. Descriptors are only markers with the size of each; their contents are not recorded. `messagesOf:` decodes a transcript again with two connections that mirror the objects each side makes, so a transcript is checked by the codec as it is read. A malformed transcript raises only `WaylandError`.
- `WlConnection>>recordTo:` records what a connection sends and decodes.
- `WlReplayServer` plays the compositor's side of a transcript to one client. It sends fresh zeroed shared memory in place of the recorded descriptors, checks every request byte for byte and its descriptor count, and reports the first difference.
- `WlDemo` is the recorded session: globals, binds, a toplevel configured and acknowledged, one buffer shown and a frame callback.

**The recording.** `tests/wayland/record.sh` runs weston 12.0.4 headless in a container (`tests/wayland/Dockerfile`: Alpine 3.20 with weston, foot, gtk4-demo and Xwayland; built locally with `docker build -t st-wayland-test tests/wayland`) and `tests/wayland/record.st` against it. The result is `tests/wayland/weston-basic.wlrec` (1657 bytes, 49 messages). The container shares the socket directory with the host, so the client's `memfd` crosses into weston as it would between two host processes.

**Findings against weston:**
- **A bug of step 2.** A typed new id took its parent's version only if its own interface had that version: `wl_surface.frame` on a `wl_surface` of version 5 made a `wl_callback` "of version 5", which was refused because `wl_callback` has only version 1. libwayland gives such objects the parent's version whatever their interface says. Only `wl_registry.bind` checks the version against the interface now (`WlConnection>>bound:as:version:`). There is a regression test in `wlsim`.
- **Strictness.** Every event weston sent (19 globals, formats, configures, `wm_capabilities`, release, done, delete_id) decodes with no byte left after its arguments, so refusing extra trailing bytes (step 2) costs nothing with weston. Real clients are checked at step 9.
- Headless weston has no `wl_seat`. It reuses ids at once after `delete_id`, which showed a bug in the test client: a `roundtrip` took an old `done` of a reused callback id for its own.

**Tests** (`tests/sunit/wlsim.st`, 6 tests). The harness copies `tests/wayland/*.wlrec` under `/wayland/`. The tests cover:
- the transcript decoded by the codec;
- the session replayed against the scripted client: the same report as against weston, no difference, and the transcript the client records during the replay is byte for byte the original file;
- a client that binds something else, caught at the differing byte;
- a missing descriptor, caught;
- seven malformed transcripts;
- the version rule above.

The `wayland` fuzz target also reads its input as a transcript (with a two-frame seed).

Results: `wlsim` 6/6, also under `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`, `ST_GC_STEP=200 ST_GC_YOUNG=65536` and `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`; `wlproto` 11/11; `wayland_smoke` passes. The two replay tests that end with a difference tolerate a `NetError` on the client's later sends: the replay closes the connection at the difference, and the first run showed that this can happen before the client has sent everything. `inventory`: `#serviceMethods` 889 → 891 (the replay server listens and forks its process, the test client connects). `99-recipetool`: 291 → 292 units.

## Step 4 (#606): the core compositor (2026-12-31)

**Code** (`st/kernel/95-wlserver.st`, new package `Wayland compositor`, category `95-wl`):
- `WlServer listenOn:output:` accepts clients on a Unix socket (`WlServer freeSocketPath`: `$XDG_RUNTIME_DIR/wayland-st-N`, from `Platform current waylandRuntimeDirectory`) and runs a frame process one priority above the clients, at the output's refresh. `beManual` leaves the frames to the caller (tests). Globals: `wl_compositor` 5, `wl_shm` 1, `wl_output` 4; `installExtensions` is the hook of later steps.
- `WlClient`: one process per client. Messages are decoded by the step 2 connection, then dispatched by name: `WlMessageSpec>>selector` turns `create_surface` into `#createSurface:`, sent to the `WlResource` of the object if it understands it. Requests are handled under the server's lock, one at a time. Destructors answer `delete_id`. A `WaylandProtocolError` is sent as `wl_display.error` before the client is closed; any other `Error` of the compositor's code becomes an implementation error for that client alone.
- `WlConnection>>beBatching` keeps events and `flush` writes them in one `send` per burst of requests and after each frame (descriptors attached to the first byte of their group, at most 28 per write).
- Resources: display (`sync`, `get_registry`), registry (`bind` with the checks of the protocol), callback, compositor, region (at most 256 rectangles), surface (attach with the version 5 offset rule, offset, damage and damage_buffer, frame, opaque and input regions, scale and transform checks, commit), shm and pool (formats 0 and 1, size, stride, offset and bounds checks, pools never shrink, descriptor shared by the buffers), buffer, output (geometry, mode, scale, name, description, done).
- A commit copies the damaged rectangles of the buffer into the surface's `Form`, one strided read per rectangle, after checking the buffer against the pool again; a short read is the client's error `'buffer memory truncated by the client'`. The buffer is released at once. A pending buffer destroyed before the commit counts as no buffer, as weston does.
- Composition (`composeFrame`) repaints the damaged rectangles (`DamageList`, 32 at most) of the output `Form`: background, then each view. `fullComposition` repaints everything into a new `Form`, the oracle of the tests. Frame callbacks are answered after the frame that composed their commit.
- `WlHeadlessOutput width:height:` is an output kept in memory, with `checksum` (`DisplaySimulator checksumOf:`); the nested output is step 8.

**Measurements of the wire protocol on whole frames.** One client frame is `attach`, `damage_buffer`, `frame`, `commit`; the compositor answers `wl_buffer.release`, `wl_callback.done` and `wl_display.delete_id`. Both sides run on connections without sockets, 300 frames, counted with `st --profile-evals` (VM instructions, deterministic), and in wall-clock time over 2000 frames on a machine with a load of 7:

| | VM instructions per frame (both sides) | wall clock |
|---|---|---|
| step 2 codec | 1.77 M | — |
| writer without `WriteStream`, header patched in place, spec lookup by name in a dictionary, no fd scan without fd arguments | 1.51 M | — |
| and words stored and loaded with `word64At:` (one primitive instead of four bytes) | 1.11 M | client encode 0.34-0.50 ms, compositor decode 0.27 ms, compositor encode 0.24-0.26 ms, client decode 0.17-0.24 ms |

So the compositor spends about half a millisecond of protocol per client frame, 3 % of a 60 Hz frame. Strings stay `String`s: `word64At:put:` is the existing primitive of the image writer, not a new one. A word is read as the upper half of the eight bytes that end with it, so only a word of 2^30 or more (server ids, colours) makes a large integer. The rest of the cost is generic: dictionary lookups of the object map and of message names (14 % of samples), and sends. It is not worth a special mechanism now.

**Tests** (`tests/sunit/wlcompositor.st`, 11 tests, on `MemNet` with `WlTestClient` of step 3):
- the globals and the output's events, and a bind of a version higher than offered (an error on the registry);
- a surface composed at its place, over the background;
- damage-only composition equals full composition after several partial commits, and only the damaged bytes are read (`#bytesRead` 96);
- `release` comes before `done`, and `done` only after a frame;
- a buffer destroyed while attached;
- memory truncated by the client (its error; the compositor and other clients go on);
- six bad buffers (format, size, stride, offset, past the pool, too large) and a pool that shrinks: protocol errors with their codes;
- a malformed client closed alone while another goes on;
- regions, scale and transform checks.

Results: `wlcompositor` 11/11 and `wlsim` 6/6, each also under `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`, `ST_GC_STEP=200 ST_GC_YOUNG=65536` and `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`; `wlproto`, `wlfd`, `kernelunits`, `kernelpackages`, `38-typesprims` and `wayland_smoke` pass. `inventory`: `#serviceMethods` 891 → 896 (the processes, the frame clock and the socket directory, listed in the test). `99-recipetool`: 292 → 293 units.

## Step 5 (#607): xdg-shell and the shared window policy (2026-12-31)

**The policy shared with the X11 manager** (`st/kernel/95-wmpolicy.st`, package `Window manager`). `WmPolicy` holds the rules that do not depend on a protocol:
- class side, used by both managers: where a window of a layer goes in the stacking (`topIndexIn:rank:`, `bottomIndexIn:rank:`), the cascade (`cascade:in:`), a frame kept on the screen (`keepOnScreen:width:in:titleHeight:`), the ping delay (`pingMs`, the desktop's `unresponsiveMicros`) and the "(not responding)" title;
- an instance is the whole policy of a manager without older code of its own: the stacking by layers with transients above their parent, the focus order, placement (a transient centred over its parent, the others in cascade), the four workspaces and their tiling with the desktop's `Tile` tree (`retile` answers the windows whose geometry changed; windows that can no longer be tiled float back to their geometry before tiling).

`WindowManager` delegates `topIndexOfLayer:`, `bottomIndexOfLayer:`, `keepOnScreen:width:height:`, the cascade of `placeFor:frameWidth:height:`, `pingMs` and `shownTitleOf:` to the class side. Its behaviour is unchanged, which the X11 suites check (below). It keeps its own stacking and focus fields: its tests subclass it, and its X11-specific restacking (`insert:at:` tells the server) cannot move to the policy without a larger change. The Wayland shell uses a `WmPolicy` instance.

**xdg-shell** (`st/kernel/95-wlshell.st`, package `Wayland compositor`; `xdg_wm_base` version 5):
- `xdg_wm_base`: positioners, `get_xdg_surface` (a surface with a role or a buffer already is an error), `pong`. Ping: a client is pinged when one of its windows takes the focus; `WlShell>>checkPingsAt:` marks its windows as not responding after `WmPolicy pingMs`, and a late `pong` clears it.
- `xdg_surface`: configure serials (the last 64 kept; an unknown serial is error 4; acknowledging a serial drops the older ones); `set_window_geometry` (a size of 0 is error 5). A window is shown at the place of its window geometry and clipped to it, so client-side shadows are not drawn and do not take input.
- `xdg_toplevel` → `WlWindow`, the role of its surface: the first commit without a buffer gets `wm_capabilities` (version 5) and a configure; a buffer before the first acknowledge is error 3 (`unconfigured_buffer`); the first buffer after it maps the window. Title, app id, parent (cycles refused), minimum and maximum size (sizes asked are clamped to them), maximize, fullscreen (layer above every other), minimize, restore. States sent: maximized, fullscreen, resizing, activated, and the four tiled states from version 2. Focus is the activated state: the window that loses it is configured again.
- `xdg_popup` → `WlPopup`: placed by `WlPlacement` from the positioner relative to its parent's window geometry, with the adjustments the client allows (flip, slide, resize, horizontally and then vertically) to stay on the output; `reposition` with its token; popups are above every window; `dismiss` sends `popup_done`. A popup without a parent, or with an incomplete positioner, is an error of `xdg_wm_base`.
- Moves and resizes asked by the client (`move`, `resize`) need the pointer: step 6.

**Tests** (`tests/sunit/wlshell.st`, 11 tests, scripted clients on `MemNet`, a 200 × 120 headless output):
- configure, acknowledge and map in cascade, then focus moving to a second window (the first loses activated);
- a buffer before the first acknowledge, and an unknown serial: errors with their codes;
- the window geometry clips the surface; a geometry of size 0 is an error;
- maximize, unmaximize, fullscreen (layer 3) with the sizes and states configured, and the composition after each one equal to a full one;
- two windows tiled (the vertical split of a 200 × 120 output, by pixels and by checksum against a full composition) and back to floating;
- a workspace switch hides a window and brings it back;
- a transient centred over its parent and kept above it when the parent is raised;
- popup placement: seven cases (plain, flip, slide, flip up, resize, no adjustment, centre with an offset);
- a popup shown above its window and dismissed, then a popup without a parent (an error);
- a ping not answered marks the window as not responding, and a late pong clears it.

## Step 6 (#608): the seat, keyboard and pointer (2026-12-31)

**Code** (`st/kernel/95-wlzseat.st`, package `Wayland compositor`; `wl_seat` version 7, capabilities pointer and keyboard; touch is refused with an error):
- **Keymap.** `WlKeymap` generates xkb text in Smalltalk: evdev key codes, layouts `us` and `fr` (three levels with AltGr), types, compat (Shift, Control, Alt, Super, AltGr, Caps Lock) and modifier map, ending with the NUL that `wl_keyboard.keymap` wants. Each `wl_keyboard` gets its own copy in shared memory made for it (`Descriptor sharedMemory:`), so a client that writes into its mapping changes nobody else's. `repeat_info` 25 per second after 600 ms.
- **Keys** come from the output as keysym names and code points, as the display helper sends GTK's. The seat looks the keysym up in the layout and presses that key. When the level needs Shift or AltGr and the user does not hold them, the seat adds them for the time of the key (`modifiers` before and after). Control, Alt and Super are sent as the user holds them.
- **A keysym the layout does not have** (a character of the host's layout) goes on a spare key code (200 and up, at most 48, the oldest reused), and the keymap is sent again. So any character can be typed whatever the host layout is.
- **Untrusted names.** A name that is not letters, digits and underscores (at most 40) is replaced by `U` and its code point, or dropped.
- **Repeats.** A held key pressed again (the host's repeat) is dropped: clients repeat by `repeat_info`.
- **Shortcuts.** The X11 manager's shortcuts (`WindowManager shortcuts`, `chordOf:`, `keysymNamed:`) are taken before clients: Alt-Tab, Alt-F4, Alt-F9, Alt-F10, Ctrl-Alt-Left/Right and Super-T are implemented by `WlShell`, the others ignored for now. Modifier keys themselves still reach the client.
- **The keyboard follows the focus** (`WlShell>>activeChanged:`): `leave` on the old surface, `enter` with the keys held on the new one, then `modifiers`.
- **Pointer:**
  - `enter` (surface-local coordinates, inside the window geometry), `motion`, `button`, `axis` and `frame` from version 5, and `leave`;
  - an implicit grab from a press to its release;
  - click to focus;
  - a release without a press is dropped;
  - a click outside grabbed popups dismisses them.
- **Moves and resizes.** `xdg_toplevel.move` and `resize` start a drag only during a press on the client's own window, with that press's serial. The window follows the pointer, kept on the screen; a resize is configured with the size clamped to the client's limits and the `resizing` state. The release ends the drag.
- **Cursor.** `set_cursor` gives a cursor surface (a surface with another role is an error). The compositor draws it last on outputs that draw the cursor (the headless one; a nested output can leave it to the host).

**Hooks of the earlier steps.** The server installs the shell and the seat (`installExtensions`), and a destroyed surface tells the seat (`surfaceGone:`). The shell's `activeChanged:`, `beginMove:serial:` and `beginResize:serial:edges:` call the seat. No method is defined twice across files.

**Tests** (`tests/sunit/wlseat.st`, 8 tests):
- the keymap sent at once and read back (`WlKeymap codeOf:in:`, `symbolsOf:in:`), `repeat_info`, then a French layout sent again;
- keys to the focused window, a held key not repeated, a capital with Shift for the time of the key, Control held;
- an unknown keysym on a spare code with one new keymap; a hostile name replaced or dropped; spare codes bounded;
- the manager's shortcuts (Super-T tiles, Alt-Tab cycles) not sent to the client;
- pointer enter, motion, a click that focuses with the buttons sent, leave, a release without a press;
- a grabbed popup kept by a click inside and dismissed by a click outside;
- move and resize: a wrong serial ignored, the window following the pointer, the configure size, `resizing` cleared on release;
- a cursor surface drawn by the headless output and moved with the pointer (the composition equal to a full one); a surface with another role refused.

Results: `wlseat` 8/8, `wlshell` 11/11 and `wlcompositor` 11/11, each also under the three variants (JIT and optimizer at threshold 1, GC steps of 200, GC verify). `kernelunits`, `kernelpackages`, `inventory` and `99-recipetool` (293 → 296 units over steps 5 and 6) pass.

## Step 7 (#609): Monolithe composition with server-side decorations (2026-12-31)

**Code** (`st/kernel/95-wlshell.st`, `95-wlzseat.st`):
- **xdg-decoration** (`zxdg_decoration_manager_v1` version 1). Server-side is the default: the configure (mode 2) is sent as soon as the decoration object exists. A client that asks for client-side (`set_mode 1`) gets it, `unset_mode` goes back to server-side, and destroying the object returns to the client's own decorations. A change is applied with a new `xdg_surface.configure`.
- **Errors** of the protocol: a second decoration (`already_constructed`), a decoration after a buffer (`unconfigured_buffer`), an invalid mode, a toplevel destroyed before its decoration (`orphaned`).
- **Frames.** A decorated window gets the X11 manager's Monolithe frame: `WmFrame` and `WmFrameStyle default`, the same objects, so the same title tab, boxes, ink sides and resize bar, painted by `PixelLook`. The window keeps its content origin; `insets` (zero when not framed or fullscreen) give the frame around the window geometry, and `outerBounds` is the rectangle drawn.
  - The view draws the frame's pieces (`WmFrame>>piecesIn:do:`), then the desk where the client does not cover the interior (during a resize), then the client.
  - The frame follows the window in `syncFrame`, called by `restack` and `resized:`: size, title (with "(not responding)"), focus. Each change damages only what the frame repainted, the title tab for a title or focus change. A frame that comes or goes (fullscreen, a mode change) damages what it covered.
- **Placement and sizes count the frame.** The cascade, the work area kept on the screen (with the title row), and maximize and tiling: a window is asked for the outer rectangle minus the insets.
- **Pointer on the frame** (`WlSeat>>pressFrameAtX:y:`). The client does not get the pointer there.
  - The title drags the window.
  - The resize bar and the sides resize it: from the bottom, plus left or right in the outer quarters.
  - The boxes highlight under the pointer, show pressed, and act when released over them: close, minimize, zoom.

**Measurements** (`st`, wall clock, JIT on, one machine; `WlHeadlessOutput` 1920 × 1080, four decorated 800 × 600 windows, measure script in the session's scratch directory):

| frame | time | rate |
|---|---|---|
| full frame (everything damaged) | 5.9 ms | 171 fps |
| a 64 × 64 client update: client write, encode, compositor decode, copy and composition (both in one VM) | 4.4 ms | 228 fps |
| composition of a 64 × 64 damage over a frame and a window | 0.72 ms | |
| a title band (800 × 30) | 0.20 ms | |

The full frame is dominated by the copies (`Form>>copy:rect:toX:y:`, existing primitive) and the fills; the damage-only path is what a running session pays. Painting a frame of a new size costs a few million instructions; the first one of a theme rasterizes its fonts (the X11 manager's numbers, `docs/journal/wm.md` step 4). The suite's tests carry `<timeout: 60000>` for that.

**Tests** (`tests/sunit/wldeco.st`, 5 tests):
- server-side by default: frame size and pixels, the content at the window origin, the composition equal to a full one;
- client-side on request: no frame, the area damaged; back with `unset_mode`; client-side again when the decoration object is destroyed;
- the four protocol errors;
- a title change repaints only the title tab; another window taking the focus repaints the first one inactive;
- the title dragged moves the window without giving the client a button; zoom maximizes inside the frame (size and origin); close is sent when released over its box;
- fullscreen has no frame and is configured to the whole output; unfullscreen brings it back.

**A race of step 4 fixed here.** `WlServer>>stop` closed the clients without the server's lock, while a client process could be closing the same client under it. Under `ST_JIT_THRESHOLD=1` this showed once as an "Index value 1 out of range" in a `tearDown` of `wlshell`, through the shared scene stack. `stop` now closes the clients under the lock; it must never be called while holding the lock.

Results: `wldeco` 5/5, `wlshell` 11/11 and `wlseat` 8/8, each also under the three variants; `wlcompositor` and `wlsim` under JIT and GC verify; `kernelunits` and `inventory` pass.

## Step 8 (#610): nested on GNOME (2026-12-31)

**Code** (`st/kernel/95-wlznested.st`, `src/bin/st.rs`):
- `WlNestedOutput`, an output that is a window of the host compositor. It is a Wayland client in Smalltalk on the same codec, for GNOME's mutter or this compositor itself.
  - One XRGB8888 buffer in shared memory made here. A frame writes its damaged rectangles into it (whole rows in one write), then attaches, damages and commits.
  - While the host holds the buffer, damage accumulates and is written at the release.
  - The window has a fixed size (minimum = maximum) and an arrow cursor of our own (12 × 19, drawn in Smalltalk). It asks for server-side decorations when the host offers them; mutter does not.
- **Input from the host.**
  - Pointer events drive the seat: enter, motion, buttons, and wheel in notches of 10.
  - The host's keymap (xkb text, at most 1 MB) is parsed by `WlHostKeymap`: key codes and the keysyms of the first group. Each parse search moves forward, so a hostile text costs one pass; at most 1024 names and 256 keys.
  - A host key gives the seat the keysym of the level of the host's modifiers (Shift, AltGr, Caps Lock on letters). The seat then types it with its own keymap, so the host layout decides what is typed.
  - Leaving the window releases the keys still held. Closing the window stops the compositor.
  - Every host message goes through the codec's checks; an error closes the nested output only.
- **`st wayland [--width W] [--height H] [--socket NAME]`** (default 1280 × 800) runs `WlServer class >> cliRun:`. It connects to `$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY` and listens on `NAME`, or on the first free `wayland-st-N`.
  - It prints the log, but the `st` command line shows a script's output only at its end, even with `Transcript flush` and in a pseudo-terminal (`st wm` too: an open question for the command line). Hence `--socket`, so the user knows the name in advance.
  - `gnome-text-editor` also ran through `st wayland --socket wayland-st-try` itself.
- **What real toolkits needed** (found by running GNOME applications on it):
  - GTK 4 refuses a compositor without `wl_data_device_manager` ("does not provide one or more of the required interfaces"), and uses `wl_subcompositor`. Both are now core globals (`95-wlserver.st`).
  - **Subsurfaces** are drawn above their parent at their position, clipped to the parent's view, and restacked (`place_above`/`place_below`). They take their state at their own commit, synchronized or not. They are taken off when their parent goes. Errors: `bad_surface`, `bad_parent`.
  - **The data device** keeps sources and their offers, and the selection per device; a drag is cancelled at once (the clipboard is step 12).
  - **Input latency.** Seat events went out only with the next composed frame, up to a second later when nothing repainted: `WlSeat` input entry points now flush every client (`WlServer>>flushAll`).
- **Strictness of step 2.** With GTK 4, libadwaita and Mesa's software EGL as clients (below), the compositor's checks never closed a client: no trailing bytes, no unknown opcodes.

**Tried on this machine** (Ubuntu GNOME, Wayland session): `gnome-calculator` (GTK 4, libadwaita) ran on the nested compositor with `WAYLAND_DISPLAY=wayland-st-0 GDK_BACKEND=wayland`.
- Mesa drew through software EGL into `wl_shm` buffers: no `linux-dmabuf` here, and Vulkan reported a lost surface and fell back.
- The window was configured, mapped and composed: the output dumped to an image showed the whole calculator.
- Input through the real host could not be driven from this session (no way to click or type into the GNOME window from here). The nested-in-nested tests cover it.

**Tests** (`tests/sunit/wlnested.st`, 5 tests: the host is this compositor on a headless output, so the nested output speaks to a real compositor in the harness):
- the output is a fixed-size host window; the nested desk, then a client of the nested compositor, reach the host's output;
- the host's pointer gives the inner client `enter` at the right local coordinates; a key typed on the host goes through the host keymap to the inner client (key 30 pressed and released); a host click reaches it;
- closing the host window stops the nested compositor;
- `WlHostKeymap` on a keymap in GNOME's xkbcomp format (`symbols[Group1]=` lists, aliases, types): levels, AltGr, Caps Lock on letters only, our own keymap read back;
- hostile keymaps (truncated, huge numbers, empty lists, 3000 keys) give a bounded table, never an error.

`wlcompositor` gains two tests (13): subsurfaces (position, clipping, a move repainting the old place, restacking errors, a bad surface, a bad parent, the parent destroyed) and the data device (offers kept, selection, drag cancelled, invalid action mask).

## Step 9 (#611): real clients in CI (2026-12-31)

**Code**:
- **`tests/wayland/run.sh`** starts `tests/wayland/check.st` on a socket of a private runtime directory. That script holds the compositor, on a headless output of 1024 × 768, and the checks.
  - Then it starts the clients it finds: `weston-terminal`, `foot`, `gtk4-demo` (`GSK_RENDERER=cairo`), `weston-simple-shm` and `gnome-calculator`, plus `wayland-info`, which lists the globals and leaves. Firefox is optional (`WL_FIREFOX=1`).
  - With `WL_DOCKER_IMAGE=st-wayland-test`, the clients run in the Alpine container of step 3, whose socket directory is mounted.
  - `WL_CLIENTS` picks clients, `WL_SHOT` writes the output on failure (PPM, for debugging only).
- **Checks, for each window in turn**:
  - it maps; it has a title; its configure is acknowledged;
  - it follows a maximize when it can be resized (larger in both directions), then a restore;
  - it repaints after pointer motion and keys (`echo st` and Return), counted by its surface's commits;
  - it goes away when asked to close.

  At the end, no client was sent a protocol error. Each check prints its time; pixels are never compared, since they depend on the clients' fonts.
- **`st wayland --headless`** serves the same compositor on a headless output, for a machine without a session.
- **CI**: the `ffi` job (no new machine) installs `weston foot gtk-4-examples wayland-utils` and runs `tests/wayland/run.sh` after the X11 manager's run.

**Results here**:
- In the container (weston-terminal, foot, gtk4-demo, weston-simple-shm, wayland-info), all 25 checks pass in about 10 s of wall clock, 7 s of which is the start of `st`. Each client takes 0.3 to 0.5 s from map to close.
- On the host, `gnome-calculator` (7 checks) passes.
- Firefox could not be tried here: Ubuntu's snap only looks for the socket in its own runtime directory (`/run/user/1000/snap.firefox/`).
- No client met a protocol error, so the strictness question of step 2 (trailing bytes) has not come up with real clients.

Not verified: the run in CI itself (the Ubuntu packages may not ship every client, and the script skips those that are missing).

## Step 10 (#612): Xwayland with the X11 manager as its window manager (2026-12-31)

**Code** (`st/kernel/95-xwayland.st`, named to load after `95-wm*.st`: `WlXwm` subclasses `WindowManager`, and a superclass must be loaded first, which the harness's reload of new files at the end hid until `regen.sh` failed):
- **`WlXwayland`** starts `Xwayland :N -rootless -nolisten tcp` on the first free display.
  - Xwayland connects to a Wayland socket of its own (the compositor's path with `-xwayland`), so the compositor knows which client is Xwayland without passing a descriptor at spawn: the `SPAWN` extension the issue considered is not needed.
  - The program is started through `Job` and `env WAYLAND_DISPLAY=…`. Once its X socket is there, the manager connects with `X11Connection`.
- **`WlXwm`** is a `WindowManager` (95-wm.st) that does not reparent.
  - It takes the screen (ICCCM selection, EWMH announcement), maps what it is asked to, sets `WM_STATE`, and reads ICCCM and EWMH properties with the X11 manager's methods (`readClient:`, `readNetProperties:`, coalesced title reads, budgets, admission limits).
  - It has no key grabs of its own (the compositor has its shortcuts) and no tiling layout.
- **Composite.** Rootless Xwayland makes a `wl_surface` only for windows redirected by hand, so the manager asks for `CompositeRedirectSubwindows(root, Manual)`. Without it, no X window ever showed, which was the first finding with the real Xwayland. `X11Connection>>queryExtension:` is new for this (generic).
- **Pairing.** Xwayland tells the manager each window's surface with `WL_SURFACE_ID`. `xwayland_shell_v1` is not advertised, so Xwayland 24 uses this message.
  - A message sent by an X client (SendEvent) is ignored.
  - Ids are kept 1 s at most, 256 at most, so a stale id never pairs with a surface made later.
  - Only a surface of the Xwayland client without a role can pair.
- **`WlXWindow`** is a `WlWindow` of the shell: placement, focus, the Monolithe frame unless `_MOTIF_WM_HINTS` says otherwise, maximize, tiling.
  - Its position, size and activation go to the X side as `ConfigureWindow` and `SetInputFocus` (CurrentTime, because the compositor's clock is not the server's), plus `WM_TAKE_FOCUS` and a raise.
  - Close sends `WM_DELETE_WINDOW`, or `KillClient` without it.
  - All of these are queued to the manager's process, never sent under the compositor's lock.
- **`WlXPopup`**: an override-redirect window (a menu, a tooltip) is shown where X puts it, above the windows, and follows its `ConfigureNotify`.
- `st wayland --xwayland` starts it and prints the `DISPLAY` of X clients.

**Found and fixed in the shell (step 5)**: when the focused window went while the policy already named the next one (the most recent focus), the keyboard stayed on the old surface. The next window got neither its activated state nor the keyboard, and focusing it again did nothing.
- `WlShell>>unmap:` now moves the focus whenever the focused window goes, and `focus:` is not a no-op for a window without its activated state.
- The regression test is in `wlseat`; it fails without the fix.
- This also showed that step 9's "repaints after pointer and keys" check was partly satisfied by the repaint of the activated state. The check now waits 300 ms after focusing and counts commits from then on, and every window maps before any is checked, so that a late window cannot take the focus.

**Tests**:
- `tests/sunit/wlxwayland.st` (5 tests): the simulated X server and a test X application, with a Wayland test client on the Xwayland socket. Covered:
  - an X window becomes a framed window, moved on the X side to where it is shown, its pixels composed, X input focus and the keyboard following;
  - focus between two X windows, maximize resizing the X window, a title change, close by `WM_DELETE_WINDOW`, withdraw by unmap;
  - an override-redirect window placed and moved by X, above the stack;
  - hostile ids: no resource, not a surface, another client's id dropped after 1 s, a surface with a role, a sent message in real mode;
  - a flood of 600 ids bounded and dropped.
- `tests/wayland/run.sh` now starts Xwayland when it is installed (the `ffi` job adds `xwayland`) and checks `xterm` and `xeyes`.
  - Here, in the container, the full run passes all 32 checks (two runs): xterm maps, has a title, is paired with its surface, follows a maximize, repaints after keys, closes on `WM_DELETE_WINDOW`.
  - `xmessage` maps, maximizes and is closed by `KillClient`, but does not repaint on keys, so it is not in the list.

Not done: `xwayland_shell_v1` (serials instead of surface ids), clipboard bridging (step 12), `_NET_WM_STATE` requests from X clients (fullscreen), and X windows' minimum and maximum sizes when the client changes its hints after mapping.

## Step 11 (#613): hostile clients (2026-12-31)

**Limits per client** (`WlServer class`, threat model in `docs/wayland.md`). Each is a `wl_display.error` and the end of that client only:
- objects at once 4096, surfaces 1024, shared-memory pools 32 per client and 512 in all (each holds a descriptor of the VM's table of 1024), declared pool bytes 2 GiB per client (resize counted);
- descriptors received and not taken by a request: 28 (a client that sends descriptors with requests that take none would otherwise fill the VM's table, shared by every client);
- requests: 50 000 per second (`requestRate`);
- popups nested 16 deep.
- Titles and app ids were already bounded by the codec (a message is at most 4096 bytes), which the issue's 4 KiB title limit asked for; the test checks that 4000 bytes pass and a longer one cannot be written.

**Descriptors that are not memory.** `create_pool` checks the descriptor's kind (`Descriptor>>info`): only a file (a `memfd`) is accepted, a pipe, socket or directory is `invalid_fd`. Memory that cannot be read at commit (the descriptor closed or shrunk) is `invalid_fd` of that client, where it was an implementation error before. `MemFs` answers "file" for every descriptor, so the pipe case is tested only by the real-socket Rust tests of the op; the closed-descriptor case is in the suite.

**Found while testing**: a client that floods requests without reading may never receive its error. The compositor never waits for a client, so `postError:` drops the message when the client's socket is full, then closes the connection. This is the intended behaviour (the guide says so); the tests read events between requests.

**Fuzz target `wlcompositor`** (`tests/fuzz.rs`): three simulated clients on one compositor kept between inputs, each input a stream of up to 48 actions:
- surfaces, buffers of any size, attach with any offsets, damage, commit, toplevels with titles up to 5000 bytes, popups with positioners of any values and any parent, grabs, subsurfaces, regions, frame callbacks, objects destroyed in any order, configure acknowledgements of any serial, title, app id, maximize, minimize, min size, raw garbage on a connection;
- seat input (pointer, buttons, keys, wheel) and shell actions (maximize, fullscreen, minimize, restore, close, focus), frames composed in between.
- Afterwards: no compositor error was noted, the server runs, every view and window belongs to a connected client, the damage-only composition equals a full one; once the clients close, no client, view, window or popup is left.
- `wlcompositor_smoke` runs a short campaign in `cargo test --features fuzz`; `./fuzz/run.sh wlcompositor 60` a longer one.

**Tests**: `tests/sunit/wlhostile.st` (9 tests): each limit refused with its message while another client keeps working, unreadable memory, input isolation between two clients (keys only to the focused one, no pointer motion to the other).

## Step 12 (#614), part 1: the clipboard (2026-12-31)

**Pipes in op `FD`** (`src/net.rs`, `src/net_real.rs`; the "small extension of step 1" the issue planned): `pipe`, `pread H MAX`, `pwrite H`, never waiting.
- Real system: `pipe(2)` with close-on-exec; a read or write is done only when `poll` with no wait says it will not block, and a write is at most `PIPE_BUF` (4096) bytes, which a writable pipe takes without blocking. Received pipes are often blocking descriptors of another program, so the file status flags are left alone. The wrong end is `EBADF`, a descriptor that is not a pipe `ESPIPE` (and `read`/`write`/`resize` on a pipe `ESPIPE`).
- `MemFs`: a simulated pipe of 64 KiB whose ends are counted like shared memory (handles and queued descriptors), so end of file and `EPIPE` follow the last close.
- Rust tests: `fd_pipes` on both (order, partial writes, a pipe passed over a socket and written by the receiver, end of file, a reader gone, errors), and the full simulated pipe and the handle table on `MemFs`.

**Clipboard** (`st/kernel/95-wlzclipboard.st`, `WlClipboard`; the data device classes moved there from `95-wlserver.st`):
- One selection per session, set only by the client with the keyboard focus, offered only to it (again on each change and before the keyboard enters a new focus).
- Pastes between clients go through the receiver's pipe handed to the source: the compositor never copies the bytes.
- `WlClipboard` answers the `SystemClipboard` backend protocol (`copy:`, `paste:`, `wait:`), so the desktop's copy and paste go through the session's selection when the desktop runs in the compositor's image: text of the image is written to a client by a process of its own (5 s at most), a client's text is read through a pipe of the image (4 MiB and `pasteTimeout` at most, valid UTF-8 without NUL).
- Bounds: 64 MIME types of 256 bytes per source, a source used once, stale offers given nothing.

**Tests**: `tests/sunit/wlclipboard.st` (7 tests): between two clients, focus rules, cancel and clear, the bridge both ways, through `SystemClipboard`, hostile sources (never writes, NUL bytes, no text type, a stale offer, a source used twice), too many types. The NUL case was checked to fail when the source sends text.

Not done in this part: the desktop's windows as surfaces and the panel (part 2), drag and drop, X selections.

## Step 12 (#614), part 2: the desktop as a Wayland client (2026-12-31)

**Code** (`st/kernel/95-wlzdisplay.st`):
- `WlDisplay`, a `DisplaySimulator` that is a Wayland client, as `X11Display` is an X client (epic #560, step 7): one `xdg_toplevel`, one shared-memory buffer written by damaged rows and committed when the compositor released the previous frame, resized on configure (a new image keeping the old pixels, then `#size`), `close` from the compositor as the helper's `#close`, the connection's end as `#close`. Pointer enter, motion, buttons and axis become `#mouse` and `#wheel`; keys go through the compositor's keymap (`WlHostKeymap`, the parser of step 8) and `WlDisplay class >> keyOf:` (one character, the helper's named keys with `Prior`/`Next` aliases, the Latin-1 keysym names, `EuroSign`, `Unnnn`; controls and surrogates dropped). The session's process and the event process share the buffer under a mutex.
- `Desktop openWayland` (any Wayland session) and `openWayland:appId:server:`; `st wayland --desktop`.
- The compositor's desktop: `WlServer>>desktopAppId` (`st-desktop-` and random hex digits from `Crypto`) set as the app id of a window not yet shown makes it `#desktop`: layer rank -1, configured to the output's size at its first configure, placed at the origin, not tileable. `WlShell>>strut:` sets the policy's work area (a strut that would leave nothing is ignored) and places maximized windows again.

**Found**: the keymap arrives with the seat's capabilities, before the window exists; the first version dropped every event before the window, so no key ever came through. Keymap and modifiers are now handled at any time.

**Tests**: `tests/sunit/wldisplay.st` (7 tests): the key table with its bounds; the surface holds the helper's image (whole, a band, a scroll); seat input becomes the helper's events (move, press, release, wheel, a letter, Return, `eacute`); maximize resizes and close closes; the desktop mode (origin, output size, no frame, under another client's window even when focused, the strut taking the menu bar and Dock off the work area, a strut that leaves nothing ignored, the app id refused once shown); the compositor stopping closes the session; the Monolithe desktop itself painting the same pixels on the surface and on the composed output as on the simulated helper.

**Checked by hand** (after the merge of master, real system, headless output of 1024 x 640, a script run by `st`): the Monolithe desktop started with `Desktop openWayland:appId:server:` became the desktop (`('Monolithe' true 0 0 1024 640)`), the panel strut made the work area `Rect(0,17 961x623)` (menu bar 17 pixels, Dock 63), and a test client's maximized window was placed at (0, 17) above the desktop; the composed output showed the menu bar, the Dock, the desktop icons and the client's window. The desktop paints whole cells only, so the rows below its last cell row (16 pixels here) stay black: the desktop asks for a grid, as it does on X11.

Not done: one surface per desktop window (the issue's design note): the desktop stays one surface with its windows inside, as on the X11 panel; a Dock listing Wayland clients; trying `st wayland --desktop` nested on GNOME by hand.

## Step 13 (#615): the real session, decided; the guide (2026-12-31)

**Decision** (the design is in the guide, "Running as the session"): a dedicated native helper `st-session` (logind through sd-bus, DRM/KMS dumb buffers and page flips through libdrm, libinput) on a Unix socket, with a versioned protocol; the compositor and the keymaps stay in Smalltalk; the pixels go through one shared memory the helper passes once, damaged rows written by the VM and copied by the helper into the back dumb buffer before a flip; vblank paces frame callbacks; VT switches pause composition.
- Why not the remote FFI helper: GObject introspection does not reach libdrm or libinput (no typelibs, ioctl structures), and its pipe cannot carry descriptors.
- Bare metal: no foreign Wayland clients without Unix sockets and shared memory between processes; X11 over TCP stays the way foreign applications show there (#559); a waypipe-compatible peer would be the Wayland equivalent.

**Not done**: the helper, `WlDrmOutput` and its simulated helper, and the manual check on a spare VT. They need a machine where the agent can use a VT, which was not available; they are follow-up work.

**Epic summary**: steps 1-12 are done. The compositor runs real GTK, foot and weston clients (CI, `tests/wayland/run.sh`), X clients through Xwayland, nested on GNOME, with server-side Monolithe frames, the shared window policy, a clipboard and the Smalltalk desktop as its desktop. Its limits per client and a fuzz target cover hostile clients. The only VM addition is op `FD` (descriptors, shared memory, pipes). Left, as follow-up issues: the real session (#672), one surface per desktop window and a Dock of Wayland clients (#673), drag and drop, the primary selection and bridging X selections (#674); and GPU buffers (`linux-dmabuf`), out of the epic's scope.


## The session on a text console, #672 (2026-12-31)

**What**: step 13's design built. `ffi/st-session` (C, outside cargo, Linux) and `WlDrmOutput` (`st/kernel/95-wlzsession.st`) make `st wayland --drm` the session of a VT; the guide's "Running as the session on a text console" is now a how-to.

**Helper** (`ffi/st-session.c`, `make -C ffi st-session`):
- logind through sd-bus (`TakeControl`, `TakeDevice`, `PauseDevice`/`ResumeDevice`, `SwitchTo`, `ReleaseControl`), DRM/KMS with the kernel's ioctls (no libdrm: the uapi headers are enough), two dumb buffers and page flips, libinput on the session's seat with devices opened through logind;
- libsystemd, libudev and libinput are loaded with `dlopen` without their headers, as `st-display` loads GTK: none of their `-dev` packages is installed on this machine, and the helper builds with `cc` and `linux-libc-dev` only;
- one change to the design: the shared memory is made by the VM, not the helper, because a descriptor the VM receives is read-only (op `FD`); the helper maps the VM's memory read-only;
- double buffering with damage: the back buffer gets the previous frame's rectangles and the new ones; more than 64 rectangles, a VT switch or a failed flip mean a full copy;
- the helper never blocks on the VM (its messages are queued, at most 1 MiB, then input is dropped), so its own keys always work: Ctrl-Alt-Backspace ends the session and Ctrl-Alt-Fn switches VT whatever the VM does; `--timeout S` ends it, with `alarm(S + 10)` as a backstop when the helper itself is stuck;
- it refuses a session that is not of type `tty` (a terminal of GNOME), and an inactive one, before taking anything;
- `--fake WxH` (memory buffers, a timer as vblank, `checksum`, `inject`, `fakeActive`) for tests without a GPU, `--probe` for a read-only look at the session and the connectors.

**Compositor side**:
- `WlOutputDevice>>isReady` (new, true by default) is asked by `WlServer>>composeFrame`: while a flip is pending or the VT is away, damage and frame callbacks wait, and `flipped` schedules the next frame. The vblank paces composition and frame callbacks, as the design asked; the headless and nested outputs are unchanged;
- keys: evdev code + 8, read through the seat's own keymap text (`WlHostKeymap` on `WlKeymap>>text`, made again when the layout changes), the level from Shift, AltGr and Caps Lock held on the helper's devices; the keysym given to the seat, as the nested output does. `st wayland --layout us|fr` sets the seat's layout (any output);
- the pointer from relative motion (1/256 pixel, kept on the output) or absolute motion; buttons left, right and middle; wheel notches of 15 degrees, finger scrolling by 10 pixels;
- the software cursor: `WlNestedOutput arrow`, drawn into the rows written to the shared memory, never into the `Form` (so the composition and its oracle are unchanged), while no client has a cursor surface;
- `Platform>>sessionHelperPath` (`ST_SESSION`, next to `st`, `ffi/st-session`); nil on the web page and bare metal;
- every message from the helper is checked; a malformed one is a `WaylandError` that closes the output, and the compositor stops.

**Tests**:
- `tests/sunit/wlsession.st` (10 tests, `SessionSimulator`): output and memory, frames by damage (screen = composition = full composition), flips pacing composition and frame callbacks, a VT switch (held key released, nothing composed while away, full repaint), keys in `us` and `fr`, pointer, buttons and wheel, the software cursor in the frame only, 19 malformed messages, a hostile stream (4 GiB frame), bad outputs and a helper error at the handshake;
- `ffi/tests/session.st` (4 tests, the real helper in `--fake` mode, in `ffi/test.sh`): the front buffer's checksum equals the composed `Form` after full and small frames (double buffering checked), a fake VT switch, injected input through the helper to the seat, a hostile injected event closing the output;
- fuzzing: `wlsession` (the output against a hostile helper, `wlsession_smoke`), and `ffi/fuzz-session` (libFuzzer, ASan, UBSan: the helper's handling of the VM's byte stream with a mapped frame); 30 s locally, 1.15 M runs, nothing found;
- `st wayland --drm --desktop --timeout 20` end to end with `ST_SESSION` set to a wrapper that adds `--fake 640x400`: the Monolithe desktop maps, the helper shows its frames, the timeout ends the helper and then the compositor (`st wayland: stopped`), the log file is written;
- the suites `wlcompositor`, `wlnested`, `wlseat`, `wldisplay`, `wlhostile` still pass (the composition now asks `isReady`), `wlsession` also under `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1` and `ST_GC_STEP=200 ST_GC_YOUNG=65536`; `./fuzz/run.sh wlsession 60`: 514 runs, nothing found;
- inventory `#serviceMethods` 936 -> 938 (the helper's launch and path, the event process);
- `st-session --probe` on this machine: `/dev/dri/card1`, eDP-1 1920 × 1080 at 60.020 Hz preferred (read-only, as a non-master; no logind session for the agent's process).

**Not verified**: the real path on a VT (logind, modesetting, page flips, libinput, VT switches) was not run: the agent has no VT, and taking the console of the user's GNOME session was out of the question. The commands to try are in the guide; the user's report goes here. `vkms` is not loaded on this machine and loading it needs root, so no virtual KMS either.
