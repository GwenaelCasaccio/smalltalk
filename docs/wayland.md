# Wayland compositor in Smalltalk

Epic #616 (steps #602-#615) builds a Wayland compositor written in Smalltalk. On a Wayland session such as GNOME, the compositor is the window manager, so the X11 manager of [wm.md](wm.md) cannot manage the session's windows. Decisions, measurements and the state of each step are in [journal/wayland.md](journal/wayland.md).

Done:
- the descriptor and shared-memory mechanism (step 1), with pipes (step 12);
- the wire protocol (step 2);
- a scripted test client and transcripts recorded against weston (step 3);
- the core compositor: surfaces, shared-memory buffers, damage-only composition on a headless output (step 4);
- xdg-shell windows and popups, with the window policy shared with the X11 manager (step 5);
- the seat: keyboard with a keymap made in Smalltalk, pointer, moves and resizes, cursor surfaces (step 6);
- server-side decorations: Monolithe frames shared with the X11 manager (step 7);
- nested in a window of a Wayland session, such as GNOME (step 8): real applications run on it;
- real clients checked in CI (step 9);
- X applications through Xwayland, with the X11 manager's code as its window manager (step 10);
- limits against hostile clients and a fuzz target (step 11);
- the clipboard, and the Smalltalk desktop as a Wayland client and as the session's desktop (step 12);
- running as the session on a Linux text console, `st wayland --drm` (#672, [below](#running-as-the-session-on-a-text-console)): built and tested without a GPU; the check on a real VT is the user's to do.

**On GNOME Wayland today**, run the compositor nested in a window of the session ([Trying it on GNOME](#trying-it-on-gnome-nested)):

```sh
st wayland --socket wayland-st --desktop --xwayland     # the Smalltalk desktop, Wayland and X applications
WAYLAND_DISPLAY=wayland-st gnome-calculator             # from another terminal
```

Another way, for the X11 manager only, is a rootful Xwayland window (`Xwayland :1 -geometry 1600x1000 -decorate`, then `st wm --display=:1`; not tried).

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
- **Pipes** (step 12, for the clipboard): `Descriptor pipe` answers `{read end. write end}`. `readSome: max` answers what waits (`nil` when nothing does yet, `''` once every writer is gone); `writeSome: aString` answers how many bytes the pipe took (at most 4096 at once, 0 when it is full). Neither ever waits, so a reader polls with a short `Delay`. They work on received pipes too (the other end belongs to another program), and only on pipes: memory keeps its positional `read:at:`/`write:at:`. A simulated pipe holds 64 KiB.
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

## Simulated peers and transcripts (`88-waylandsim.st`)

- `WlTestClient connect: path` is a scripted client for tests and recordings. It reads events only when asked (`roundtrip`, `dispatchUntil:`), binds globals (`bindAll:`), makes surfaces and buffers of one colour in shared memory (`surface`, `buffer:height:color:`), attaches, damages, commits, asks frame callbacks, makes xdg toplevels (`toplevel:title:`) and acknowledges their configures. It keeps every event (`events`, `eventsNamed:`) and the error that closed it.
- `WlConnection>>recordTo: aStream` records every message sent and decoded as a transcript (`WlTranscript`, `tests/wayland/*.wlrec`). Descriptors are recorded as markers with their size.
- `WlReplayServer listenOn: path transcript: t` plays the compositor's side of a transcript to one client and reports the first request byte that differs (`failure`).
- To record again against weston headless in a container: `docker build -t st-wayland-test tests/wayland`, then `tests/wayland/record.sh` (or `WL_DOCKER_IMAGE=none` with weston installed on the host).

## Core compositor (`95-wlserver.st`, package `Wayland compositor`)

```smalltalk
out := WlHeadlessOutput width: 640 height: 480.
srv := WlServer listenOn: WlServer freeSocketPath output: out.   "$XDG_RUNTIME_DIR/wayland-st-N"
srv start.     "accepts clients; composes at most once per output refresh"
srv stats.     "counts: #bytesRead (pixels read from clients), #copies (views drawn)"
srv stop.
```

- **Globals:** `wl_compositor` 5, `wl_shm` 1 (ARGB8888 and XRGB8888), `wl_output` 4. A later step adds its globals with `installExtensions`.
- **One process per client.** It reads the socket, decodes with the step 2 codec and calls the method named after each request on the Smalltalk object of the Wayland object (`create_surface` → `WlCompositorRes>>createSurface:`). Requests run one at a time under the server's lock, so the frame process sees a consistent scene. Events are kept and written once per burst (`WlConnection>>beBatching`, `flush`); the compositor never waits for a client.
- **Errors.** A protocol error is sent as `wl_display.error`, then that client alone is closed. An error of the compositor's own code while it handles a request is reported as an implementation error, and also closes only that client.
- **Buffers.** At commit, a surface copies the damaged rectangles of its buffer into its own `Form` (B G R x, the layout of a little-endian `XRGB8888` buffer), one strided read per rectangle (`Descriptor>>readRows:of:at:stride:`), then releases the buffer at once. Each read checks the buffer against its pool. Memory truncated by the client is that client's protocol error, never a compositor crash. Alpha is not blended: buffers are premultiplied, so a translucent pixel shows its colour over black.
- **Composition** is damage-only: the output `Form` is repainted in the damaged rectangles (at most 32, `DamageList`), first the background, then the views from bottom to top. Frame callbacks are answered after the frame that showed the commit.
- **Limits:** a buffer is at most 8192 pixels on a side and 16 588 800 pixels in all; a pool is at most 1 GiB; at most 64 damage rectangles and 64 frame callbacks per commit, 256 rectangles per region, and 64 clients.

### Hostile clients (threat model)

A client is any program of the user's session, so it may be buggy or hostile. What it can do is bounded per client; going over a limit is a `wl_display.error` (on `wl_display`, code `no_memory`, or the interface's own error) and the end of that client's connection, never of the compositor or of another client.

| What | Limit (`WlServer class`) |
|---|---|
| objects at once | 4096 (`maxObjects`) |
| surfaces | 1024 (`maxSurfaces`) |
| shared-memory pools | 32 per client (`maxPools`), 512 in all (`maxPoolsInAll`: each holds a descriptor of the VM's table of 1024) |
| declared pool bytes | 2 GiB per client (`maxPoolBytes`; a pool is at most 1 GiB) |
| descriptors received and not taken by a request | 28 (`maxQueuedFds`) |
| requests | 50 000 per second (`requestRate`, settable) |
| nested popups | 16 (`maxPopupDepth`) |
| a message, so a title or app id | 4096 bytes (the codec) |

- A pool's descriptor must be memory (a `memfd` or a file): a pipe, a socket or a directory is `invalid_fd`. Memory that can no longer be read (shrunk, closed) is `invalid_fd` at the commit that reads it.
- Input goes to the focused client only: keys to the surface with the keyboard focus, pointer events to the surface under the pointer or the implicit grab. A client never sees another's input or pixels.
- What is not bounded by the compositor: the CPU time a client's requests take inside these limits (each client has its own process, at the same priority), and pixels a client draws in its own surfaces.
- A client that floods requests without reading its events may not receive its error: the compositor never waits for a client, so the error is dropped when the client's socket is full, and the connection is closed anyway.

## Clipboard (`95-wlzclipboard.st`)

One selection for the session (`server clipboard`, a `WlClipboard`): a client's `wl_data_source`, or text copied in the image.
- Only the client with the keyboard focus may set it (another client's source is cancelled at once), and only that client sees it: a `wl_data_offer` with the source's MIME types, sent again when the selection changes and before the keyboard enters a newly focused client. A new selection cancels the old source; a destroyed source (or a gone client) clears it.
- A paste between clients is a pipe from the receiving client, passed on to the source client as `wl_data_source.send`: the bytes never go through the compositor.
- **The image's side**: `WlClipboard` is a `SystemClipboard` backend. `SystemClipboard backend: server clipboard` makes the desktop's copy the session's selection (offered as `text/plain;charset=utf-8`, `UTF8_STRING`, `text/plain`, `TEXT`, `STRING`, written to a client by a process of the compositor, at most 5 s), and its paste read a client's text through a pipe of the image (at most 4 MiB, at most `SystemClipboard pasteTimeout` ms, UTF-8 without NUL or nothing).
- Limits: 64 MIME types of at most 256 bytes per source (`invalid_source` beyond), a source used for one selection only (`wl_data_device.used_source`), an offer of an older selection receives nothing (its pipe is closed at once).
- Not done: drag and drop (a drag is cancelled at once), the primary selection, and bridging with X selections of Xwayland clients.

## Windows: xdg-shell (`95-wlshell.st`) and the shared policy (`95-wmpolicy.st`)

- **Toplevels.** A toplevel is configured when its surface first commits without a buffer. It is mapped when it commits a buffer after acknowledging that configure, placed by the policy (in cascade; a transient centred over its parent; kept on the screen) and focused. Focus is the `activated` state. The window is shown at its window geometry (`set_window_geometry`) and clipped to it, so client-side shadows are not drawn.
- **States.** Maximize (the whole work area), fullscreen (the whole output, above every other window) and minimize. Restore returns the size and place the window had before. Sizes asked of a client respect its minimum and maximum size.
- **Workspaces and tiling** are those of the X11 manager (`WmPolicy`): four workspaces; in tiling, windows share the work area with the desktop's split tree, except windows of fixed size, transients, and maximized or fullscreen windows. `server shell toggleTiling`, `server shell switchTo: n`.
- **Popups** are placed from their positioner, flipped, slid or resized to stay on the output as the client allows, shown above every window, and dismissed with `popup_done`.
- **Not responding.** A client is pinged when one of its windows takes the focus. Without an answer after `WmPolicy pingMs` (the desktop's delay), its windows show "(not responding)".
- **The policy** (`WmPolicy`) is shared with the X11 manager: same layers, cascade, placement on the screen, ping delay and title, same workspaces and tiling.

## Keyboard and pointer (`95-wlzseat.st`)

- **Keymap.** The keymap is made in Smalltalk (`WlKeymap`, layouts `us` and `fr`: `server seat layout: #fr`). Each client gets its own copy in shared memory.
- **Typing.** Keys arrive as keysym names (GTK's), so the host's layout decides what is typed. A character the compositor's layout does not have is put on a spare key code and the keymap is sent again, so it can be typed too. Shift and AltGr are added for the time of a key when its level needs them.
- **Shortcuts.** The X11 manager's shortcuts work here too and do not reach clients: Alt-Tab, Alt-F4, Alt-F9 (minimize), Alt-F10 (zoom), Ctrl-Alt-Left/Right (workspaces) and Super-T (tiling).
- **Pointer.** Click to focus; a click outside a menu (grabbed popup) closes it. Client-side title bars can move and resize their window.
- **Cursor.** A client's cursor surface is drawn by the compositor on outputs without a cursor of their own.

## Decorations (xdg-decoration)

- **Server-side by default.** Windows of clients that speak xdg-decoration (foot, Qt, kitty…) get the Monolithe frame of the X11 manager: title tab with close, minimize and zoom boxes, ink sides and a resize bar.
- **Client-side on request.** Clients that ask for client-side decorations, or do not speak the protocol (GTK), draw their own.
- **Using the frame.** Drag the title to move a window, the bottom bar or the sides to resize it; the boxes act when released over them.
- **Fullscreen** windows have no frame.
- **Cost** at 1920 × 1080: a full frame takes about 6 ms, and a small client update about 1 ms of composition (journal, step 7).

## Trying it on GNOME (nested)

In a GNOME Wayland session (or any Wayland session):

1. Build: `cargo build --release`.
2. Start the compositor in a window of the session:

   ```
   ./target/release/st wayland --socket wayland-st     # 1280 x 800; add --width 1600 --height 1000 for another size
   ```

   A window titled "Smalltalk Wayland compositor" opens after a few seconds, showing the desk, and the socket `$XDG_RUNTIME_DIR/wayland-st` appears. Without `--socket`, the name is the first free `wayland-st-N`.
   - The log, and the name it chose, are printed only when it stops: the `st` command line shows a script's output at its end (`st wm` too). That is why `--socket` is the easy way.
   - If the compositor was killed, remove the stale socket (`rm $XDG_RUNTIME_DIR/wayland-st`) before reusing the name.
3. From another terminal, start Wayland applications on it, for example:

   ```
   WAYLAND_DISPLAY=wayland-st GDK_BACKEND=wayland gnome-calculator
   WAYLAND_DISPLAY=wayland-st GDK_BACKEND=wayland gnome-text-editor
   WAYLAND_DISPLAY=wayland-st QT_QPA_PLATFORM=wayland <a Qt application>
   ```

   GTK applications draw their own title bars. Clients that ask for server-side decorations (foot, kitty, Qt) get the Monolithe frame.
4. Using it:
   - Click to focus. Keys typed in the window follow your GNOME keyboard layout.
   - GNOME keeps its own shortcuts: Alt-Tab, Alt-F4 and Super reach GNOME, not the nested compositor (asking GNOME to pass them on, `keyboard-shortcuts-inhibit`, is not done). Alt-F4 therefore closes the whole compositor window.
   - The compositor's shortcuts that GNOME does not take still work, for example Alt-F9 (minimize) and Alt-F10 (zoom).
   - GNOME draws no title bar on the compositor's own window: move it with Super + drag.
   - Close it with Alt-F4, or with Ctrl-C in its terminal.

Limits:
- No GPU buffers (`linux-dmabuf`): Mesa clients draw through software EGL into shared memory, which works but costs CPU.
- No drag and drop. Copy and paste work between the nested compositor's clients, not with GNOME's own clipboard (the nested compositor is a separate session).
- With `--desktop`, the Monolithe desktop is the nested session's desktop (below).

## The Smalltalk desktop as a Wayland client (`95-wlzdisplay.st`)

`WlDisplay` plays the display helper's protocol (`docs/ihm-native.md`) over Wayland, as `X11Display` does over X: it keeps the screen image (so its checksums are the helper's), writes the damaged rectangles into one shared-memory buffer of an `xdg_toplevel`, and turns pointer and keyboard events into the helper's events. Keys come as xkb keysym names of the compositor's keymap (parsed by `WlHostKeymap`) and become the helper's key names: one character, the named keys, the Latin-1 names, `Unnnn`; others are dropped. Like `X11Display`, it speaks protocol version 1 (no lifted windows, pointer shapes or system windows).

```smalltalk
Desktop openWayland.      "the desktop in a window of the session ($WAYLAND_DISPLAY): GNOME's, or ours"
```

- **The session's desktop.** `st wayland --desktop` starts the compositor and, in the same image, the Monolithe desktop as its client with the app id `WlServer>>desktopAppId` (random, known only in the image). That window is the desktop: at the origin, the size of the output, never framed nor tiled, under every other window (layer rank -1). Its menu bar and Dock are taken off the work area (`WlShell>>strut:`, the same strut as the X11 panel), so placement, maximize and tiling keep out of them. Its clipboard is the session's (`SystemClipboard backend: server clipboard`).
- A client cannot become the desktop without the app id, and no window becomes it once shown.
- Not done: each desktop window as a surface of its own (the desktop is one surface; its windows are drawn inside it, as on the X11 panel), a Dock listing the Wayland clients' windows (the X11 panel does it through EWMH; here it would read `WlShell` directly), the helper's protocol versions above 1.

## X applications (Xwayland)

`st wayland --xwayland` (with `--headless` or nested) starts `Xwayland :N -rootless` as a client of the compositor and prints `st wayland: X clients with DISPLAY=:N`. Then:

```
DISPLAY=:N xterm
```

X windows are windows of the compositor: placed by the same policy, framed in Monolithe (unless `_MOTIF_WM_HINTS` asks for none), focused, maximized, tiled and closed like Wayland ones. Menus and tooltips (override-redirect windows) show where X puts them.
- The X window manager is `WlXwm`, the X11 manager without frames of its own (`95-xwayland.st`).
- Xwayland has a private Wayland socket (`…-xwayland`), so only its surfaces can become X windows.
- Not yet: the clipboard between X and Wayland clients, fullscreen asked by an X client.

## Real clients (`tests/wayland/run.sh`)

`tests/wayland/run.sh` runs the compositor on a headless output (`tests/wayland/check.st`) against the real clients it finds, and prints each check with its time. The clients are `weston-terminal`, `foot`, `gtk4-demo`, `weston-simple-shm`, `gnome-calculator` and `wayland-info`, plus Firefox with `WL_FIREFOX=1`.
- Each window must map, have a title, acknowledge a configure, follow a maximize, repaint after pointer and keys, and close when asked. No client may receive a protocol error.
- `WL_DOCKER_IMAGE=st-wayland-test` runs the clients in the container of `tests/wayland/Dockerfile` (`docker build -t st-wayland-test tests/wayland`).
- `WL_CLIENTS="foot gtk4-demo"` picks clients, and `WL_SHOT=out.ppm` writes the output on failure.
- The CI's `ffi` job runs it.

`st wayland --headless [--width W --height H] --socket NAME` serves the compositor without a window, for clients started by hand on a machine without a session.

## Running as the session on a text console

`st wayland --drm` makes the compositor the session of a Linux virtual terminal: it draws on the screen through DRM/KMS and reads the keyboard, mouse and touchpad through libinput. What needs the kernel is done by a small native program, `ffi/st-session` (C, outside cargo, issue #672); the compositor, the keymaps and the cursor stay in the VM.

### Trying it

You need a text console you are logged in on (not a terminal of the GNOME session: its session already has a compositor, and `st-session` refuses it).

1. In any terminal, build and look:

   ```sh
   cargo build --release
   make -C ffi st-session          # a C compiler and the kernel headers; libsystemd, libudev, libinput are loaded at run time
   ./ffi/st-session --probe        # read-only: the session, the cards and their connectors, what --drm would use
   ```

2. Switch to a text console with **Ctrl-Alt-F3**, log in, go to the repository.
3. First try, ended automatically after 30 seconds:

   ```sh
   ./target/release/st wayland --drm --timeout 30 --layout fr 2>&1 | tee ~/st-drm.log
   ```

   The screen should show the desk colour at the screen's own resolution, with an arrow pointer that follows the mouse and the touchpad. After 30 seconds the text console comes back, and the output ends with `st wayland: stopped`.
4. Then with the Monolithe desktop as the session's desktop, and an application:

   ```sh
   (sleep 10; WAYLAND_DISPLAY=wayland-st GDK_BACKEND=wayland gnome-text-editor) &
   ./target/release/st wayland --drm --desktop --socket wayland-st --layout fr --timeout 600 2>&1 | tee ~/st-drm.log
   ```

**Ending it.** Each of these gives the console back:
- **Ctrl-Alt-Backspace**: handled by `st-session` itself, whatever the VM does;
- `--timeout S`: ends after S seconds; if even that is stuck, the helper is killed 10 seconds later by its own alarm;
- from another console or over SSH: `pkill -TERM -x st-session` (then `st` stops too);
- the VM stopping or crashing (the helper sees its socket close).

When the helper ends, it puts the screen's mode back, releases the devices and logind's control of the session; logind then gives the VT back to the text console. If the helper itself is killed, logind does the same when its bus connection drops. **Ctrl-Alt-F1…F12** switch VT through logind (handled by the helper): the compositor pauses while away and repaints everything when you come back.

**What to check**: the picture (native resolution, no tearing, no stale rectangles after windows move), the pointer (mouse, touchpad, tap to click, two-finger scroll), typing with `--layout`, a VT switch away and back (Ctrl-Alt-F2 to GNOME, Ctrl-Alt-F3 back), the console after the end.

**Logs**: the helper writes `$XDG_RUNTIME_DIR/st-session.log` (the session, the card and connector, devices, pauses, page flip errors); the compositor's notes are in the output of `st` (the `tee` file).

**When it fails**, `st wayland: …` says why and nothing was taken, so the console is as before. The usual reasons:
- `this session is of type wayland` (or `x11`): you ran it from a terminal of the graphical session;
- `the session is not active`: the console is not in front (run it from the console itself, not over SSH);
- `TakeControl: …`: another compositor controls this session;
- `no connected output`: see `--probe`; `--card /dev/dri/cardN` and `--connector eDP-1` pick another;
- `st-session not found`: `make -C ffi st-session`, or set `ST_SESSION`.

Options: `--timeout S`, `--layout us|fr`, `--card PATH`, `--connector NAME`, with the usual `--desktop`, `--xwayland` and `--socket NAME`.

### How it works

**A dedicated helper, not `st-ffi`.** `st-ffi` reaches libraries through GObject introspection: libdrm and libinput have no typelibs, their ioctls and structures are not representable, and its pipe carries no descriptors. `st-session` loads `libsystemd.so.0`, `libudev.so.1` and `libinput.so.10` with `dlopen`, without their headers (as `st-display` loads GTK), and speaks DRM/KMS with the kernel's ioctls (`drm/drm_mode.h`), so it builds with a C compiler and the kernel headers:
- logind (sd-bus): `TakeControl` of the session, `TakeDevice` for `/dev/dri/card*` and `/dev/input/event*`, `PauseDevice`/`ResumeDevice` on a VT switch, `SwitchTo` for Ctrl-Alt-Fn, `ReleaseControl` at the end;
- DRM/KMS: the first connected connector and its preferred mode, two dumb buffers, page flips with their completion event; the CRTC as it was is restored at the end;
- libinput on the session's udev seat, devices opened through logind; touchpads get tap to click.

**Its protocol** (version 1, Wire frames on a Unix socket of the VM, which starts the helper with `--socket PATH`; the full list is at the top of `ffi/st-session.c`):
- `hello` both ways, then `output` (name, width, height, refresh in mHz, size in mm);
- the pixels: the VM makes one shared memory of the frame (`Descriptor sharedMemory:`, the helper maps it read-only) and passes it with `buffer` (op `FD`). A frame writes the damaged rows of the composed `Form` into it and sends `frame` with the rectangles. The helper copies them, with the previous frame's rectangles (double buffering), into the back dumb buffer, flips, and answers `flipped` at the vblank;
- `active` false or true on a VT switch; `switch n` from the VM;
- input as libinput gives it: `key` (evdev code), `button`, `motion` (1/256 pixel), `motionAbsolute`, `axis` (value × 100 and source), `device` added or removed;
- `error` before the helper exits on a failure;
- `--fake WxH` (tests): no logind, DRM or input devices; two memory buffers flipped by a timer, with `checksum`, `inject` (an input event sent back) and `fakeActive` (a VT switch).

**In Smalltalk** (`95-wlzsession.st`): `WlDrmOutput` is a `WlOutputDevice` like the headless and nested outputs.
- It is not ready (`WlOutputDevice>>isReady`) while a flip is pending or the VT is away: the server keeps the damage and the frame callbacks until the output schedules a frame, so the vblank paces composition and frame callbacks.
- Keys go through the seat's own keymap (`WlKeymap`, read back with `WlHostKeymap`; xkb codes are evdev codes + 8), so layouts stay in Smalltalk (`--layout`, `server seat layout: #fr`). Keys and buttons held when the VT goes away are released.
- The cursor is an arrow drawn in software into the shared memory only (never into the composed `Form`) while no client sets a cursor surface; client cursors are composed by the server.
- The helper is an untrusted peer: every message is checked (kind, argument types, ranges, string sizes, at most 8 arguments, 64 devices), and a malformed one raises `WaylandError`, which closes the output and stops its compositor.
- `SessionSimulator` plays the helper's side in the image, for the harness.

**Not done**: output hotplug (an `output` of another size is ignored), several screens, keyboard LEDs and repeat on the helper's side (clients repeat keys themselves), touch screens, tablets, gestures, GPU buffers.

### Bare metal and the web page

There are no foreign Wayland clients there: Wayland needs Unix sockets carrying descriptors and memory shared between processes, and the bare-metal OS (epic #81, `FramebufferDisplay`) runs only the VM. Wayland over TCP is not a thing; `waypipe` serializes buffers over a stream, and a waypipe-compatible peer in Smalltalk is the only way remote Wayland applications could show there. X11 is a network protocol, so foreign applications on bare metal go through X11 instead (epic #560, the X server simulator, #559 for the comparison). The compositor could run on bare metal with in-image clients only (the desktop through `WlDisplay`), which adds nothing over the desktop drawing to `FramebufferDisplay` directly. `Platform current waylandDisplayName` answers nil there and on the web page, and `sessionHelperPath` too.

## Tests

- Rust: `cargo test --release --lib fd_` for the op, on `MemFs` and on a real Unix socket with a real `memfd` and real pipes.
- Suites, which see the protocol files and the transcripts under `/wayland/`: `SUNIT_ONLY=wlfd`, `wlproto`, `wlsim`, `wlcompositor`, `wlshell`, `wlseat`, `wldeco`, `wlnested`, `wlxwayland`, `wlhostile`, `wlclipboard`, `wldisplay` and `wlsession` (the session against `SessionSimulator`), with `cargo test --release --test smalltalk smalltalk_suites`.
- The real `st-session` in its fake mode: `ST_SESSION=ffi/st-session ./target/release/st --test ffi/tests/session.st` (run by `ffi/test.sh`, CI job `ffi`).
- Fuzzing: `./fuzz/run.sh wayland 60` (the codec), `./fuzz/run.sh wlcompositor 60` (the compositor against three hostile clients) and `./fuzz/run.sh wlsession 60` (the output against a hostile helper); the short campaigns are `wayland_smoke`, `wlcompositor_smoke` and `wlsession_smoke` in `tests/fuzz.rs`. The helper's side: `make -C ffi fuzz-session`, then `./ffi/fuzz-session -max_total_time=60` (or `FFI_FUZZ_SECONDS=60 ffi/test.sh`).
