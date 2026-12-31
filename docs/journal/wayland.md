# Wayland compositor in Smalltalk (epic #616)

The main development machine runs GNOME on Wayland (mutter, `XDG_SESSION_TYPE=wayland`, Xwayland rootless on `:0`). The X11 manager of epic #560 cannot manage that session: on Wayland the window manager is the compositor. This epic builds a compositor in Smalltalk. Steps: #602-#615.

## Step 0 (#602): inventory and decisions (2026-12-31)

### Starting point

- Epic #560 is done: `88-x11.st` (protocol), `88-x11server.st` (simulated server, transcripts), `95-wm*.st` (manager, frames, workspaces, tiling, panel), `docs/wm.md`. Its step 11 study (#559, [wm.md](wm.md)) concluded "not now", for two reasons. The VM has no descriptor passing and no shared memory. And composing in Smalltalk is slow: a 1920 × 1080 `Form` copy takes 16 ms, a full-screen draw 25 ms, so 20 to 40 full-screen frames a second.
- Sockets (`src/net.rs`, `src/net_real.rs`): one thread per connection, received bytes kept in memory, bytes to send queued; Unix sockets as `unix:PATH`; `MemNet` simulates them for `MemFs`. No ancillary data anywhere.
- `Sys` ops end at 96 (`WRITE_AT`). Generic ops bill their input bytes and the results read with `FETCH`, so a new op that goes through `Fs::call` is billed without extra code.
- Light vats reach `Sys` ops only through `FileAccess>>permits:a:b:`: an op it does not list is refused.
- The host has Xwayland 24.1 but no weston, foot or sway, and no protocol XML (`libwayland-dev` is not installed). The XML files are taken from upstream (wayland 1.23.1, wayland-protocols 1.38).

**Usable today**: rootful Xwayland is an ordinary window on GNOME (`Xwayland :1 -geometry 1600x1000 -decorate`), and `st wm --display=:1` manages the X applications started inside it with `DISPLAY=:1`.

### Decisions

**One `Sys` op for descriptors, `FD` (97).** Its first argument is a command, as for `SHARED_BUFFER`. Descriptors are kept in a per-`Fs` handle table and Smalltalk sees only handle numbers. There is no Wayland-specific code in the VM. The commands are:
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
| `src/fs.rs`, `src/net.rs`, `src/net_real.rs` | op `FD` (97) | VM |
| `st/kernel/88-net.st` | `Socket>>send:fds:`, `nextFd`, `Descriptor` | `Réseau` |
| `st/kernel/88-wayland.st`, `88-wlprotocols.st` | wire, tables, connection | `Wayland` |
| `st/kernel/88-waylandsim.st` | simulated client and compositor | `Wayland` |
| `st/kernel/95-wl*.st` | the compositor | `Wayland compositor` |

The class prefix is `Wl`, the error is `WaylandError`, and the command is `st wayland`.
