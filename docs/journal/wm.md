# Window manager in Smalltalk, X11 first (epic #560)

Work log of epic #560: a window manager written in Smalltalk that frames, places and focuses the windows of native X applications, speaking X11 from Smalltalk over a plain socket. Rules to keep in mind are in [`AGENTS.md`](../../AGENTS.md); the user guide is [`docs/wm.md`](../wm.md). Index: [README.md](README.md).

## Step 0 (#548): inventory and decisions (2026-12-30)

### Scope: X11 first

An X11 window manager is an ordinary client: the X server composites the clients' pixels, the manager only frames, places and focuses them and draws its own frames. Everything is bytes on a socket (`Socket connectAddress:` on `unix:PATH` or TCP, `MemNet` in the harness): **no new primitive and no new `Sys` op**. The frames are rendered by the existing `PixelLook` code into a `Form`, whose B G R x bytes are exactly the ZPixmap of the usual TrueColor visual. Alternatives, studied with numbers in step 11:
- **Wayland compositor**: needs descriptor passing (`SCM_RIGHTS`) for `wl_shm` buffers and keymaps, mapping client memory, and compositing every client frame in Smalltalk without a rendering primitive (a full desktop repaint is already about 60 ms). New generic VM mechanisms and a performance question.
- **Bare metal (epic #81)**: no foreign clients there; windows are Smalltalk applications and child VMs, already managed by `Desktop` on the frame buffer. Step 11 decides whether the manager's policies (workspaces, pixel tiling, switcher, snapping) become a policy shared with `Desktop`.
- **Only the desktop's cell windows**: that is `Desktop` today; it would not manage native applications.

### Protocol subset

Byte order: always little-endian (`'l'`), protocol 11.0. Requests (opcode), with the step that first needs them:

| Request | Op | Step | Request | Op | Step |
|---|---|---|---|---|---|
| CreateWindow | 1 | 3 | SendEvent | 25 | 3 |
| ChangeWindowAttributes | 2 | 3 | GrabPointer / UngrabPointer | 26 / 27 | 5 |
| GetWindowAttributes | 3 | 3 | GrabButton / UngrabButton | 28 / 29 | 3 |
| DestroyWindow | 4 | 3 | GrabKey / UngrabKey | 33 / 34 | 5 |
| ChangeSaveSet | 6 | 3 | AllowEvents | 35 | 3 |
| ReparentWindow | 7 | 3 | QueryPointer | 38 | 5 |
| MapWindow / MapSubwindows / UnmapWindow | 8 / 9 / 10 | 3 | SetInputFocus / GetInputFocus | 42 / 43 | 3 |
| ConfigureWindow | 12 | 3 | OpenFont / CloseFont (`cursor` only) | 45 / 46 | 4 |
| GetGeometry | 14 | 3 | CreatePixmap / FreePixmap | 53 / 54 | 4 (measurements) |
| QueryTree | 15 | 1 | CreateGC / FreeGC | 55 / 60 | 4 |
| InternAtom / GetAtomName | 16 / 17 | 1 | ClearArea | 61 | 4 |
| ChangeProperty / DeleteProperty / GetProperty | 18 / 19 / 20 | 1 | PutImage / GetImage (tests) | 72 / 73 | 4 |
| SetSelectionOwner / GetSelectionOwner | 22 / 23 | 3 | CreateGlyphCursor | 94 | 4 |
| GetKeyboardMapping / GetModifierMapping | 101 / 119 | 5 | KillClient | 113 | 3 |

Events (code): KeyPress/KeyRelease 2/3, ButtonPress/ButtonRelease 4/5, MotionNotify 6, EnterNotify/LeaveNotify 7/8, FocusIn/FocusOut 9/10, Expose 12, CreateNotify 16, DestroyNotify 17, UnmapNotify 18, MapNotify 19, MapRequest 20, ReparentNotify 21, ConfigureNotify 22, ConfigureRequest 23, CirculateNotify/CirculateRequest 26/27, PropertyNotify 28, SelectionClear 29, ClientMessage 33, MappingNotify 34. One layout table (`X11Event class >> layouts`) decodes them and encodes them (SendEvent, and the simulated server of step 2). Errors: all 17 core codes are named; `BadWindow`, `BadDrawable`, `BadAccess`, `BadMatch`, `BadValue`, `BadAtom`, `BadLength` have their own `X11ProtocolError` subclass.

Extensions:
- **BIG-REQUESTS: not used.** The maximum request of every server seen is 65535 × 4 = 262 140 bytes; `X11Connection>>putForm:rect:gc:on:x:y:` cuts an image in bands of rows under it (65 rows of a 1000-pixel band). The desktop's own damages are already chunks of 196 608 bytes (`DisplaySession ChunkBytes`), so step 7 needs nothing more. Revisit only if a single row exceeds the limit (a 65 000-pixel-wide window).
- **RANDR**: later (several monitors are out of scope of the epic).
- **No XKB, MIT-SHM, Composite or RENDER** (no transparency in this project; MIT-SHM would need shared memory with the VM).

### Visuals

Accepted: the root visual is TrueColor, depth 24, 32 bits per pixel (pixmap format of depth 24), image byte order LSB first, masks `FF0000`/`FF00`/`FF`: a `Form`'s bytes go out unchanged (`X11Setup>>supportsFormPixels:`). Xvfb (`-screen 0 WxHx24`), Xephyr, Xorg and Xwayland all give it. Anything else is refused by the manager at start with an `X11Error` saying which visual it found (step 3); no conversion code.

### ICCCM / EWMH coverage

| Property or message | Step | Support |
|---|---|---|
| `WM_S<n>` selection, `MANAGER` client message | 3 | taking the screen, `--replace` |
| `SubstructureRedirect` on the root (BadAccess: another manager) | 3 | yes |
| `WM_NAME` (STRING / UTF8_STRING) | 3 | title |
| `WM_CLASS` | 3 | instance and class (Dock in step 7) |
| `WM_HINTS` (input, initial state, urgency, group) | 3 | yes; urgency shown in step 7 |
| `WM_NORMAL_HINTS` (min, max, increments, base, aspect, gravity) | 3 | honoured on configure; while resizing in 5 |
| `WM_TRANSIENT_FOR` | 3 | placement over the parent; stacking together in 5 |
| `WM_PROTOCOLS`: `WM_DELETE_WINDOW`, `WM_TAKE_FOCUS` | 3 | yes |
| `WM_STATE` (written by the manager) | 3 | normal, iconic, withdrawn |
| `WM_CHANGE_STATE` (iconify) | 3 | yes |
| Synthetic `UnmapNotify` (withdraw), synthetic `ConfigureNotify` (ICCCM 4.1.5) | 3 | yes |
| `WM_COLORMAP_WINDOWS`, `WM_ICON_NAME`, `WM_ICON_SIZE`, `WM_CLIENT_MACHINE`, `WM_COMMAND` | — | ignored (`WM_CLIENT_MACHINE` read in step 10 for kill offers) |
| `_NET_SUPPORTED`, `_NET_SUPPORTING_WM_CHECK`, `_NET_CLIENT_LIST(_STACKING)`, `_NET_ACTIVE_WINDOW`, `_NET_WORKAREA` | 6 | yes |
| `_NET_WM_NAME`, `_NET_WM_VISIBLE_NAME` | 6 | yes |
| `_NET_WM_WINDOW_TYPE` (normal, dialog, utility, splash, dock, desktop, notification, toolbar) | 6 | yes |
| `_NET_WM_STATE` (fullscreen, maximized, hidden, above, below, demands attention, modal, skip taskbar/pager, sticky) | 6 | yes |
| `_NET_WM_STRUT(_PARTIAL)`, `_NET_FRAME_EXTENTS`, `_NET_REQUEST_FRAME_EXTENTS` | 6 | yes |
| `_NET_WM_PID`, `_NET_WM_USER_TIME`, `_NET_WM_ICON` (bounded) | 6 | yes |
| `_NET_CLOSE_WINDOW`, `_NET_MOVERESIZE_WINDOW`, `_NET_WM_MOVERESIZE`, `_NET_RESTACK_WINDOW` | 6 | yes (client-side decorations move through the manager) |
| `_MOTIF_WM_HINTS` (no decorations) | 6 | yes (GTK 4 header bars) |
| `_NET_WM_PING` | 6 | yes, "not responding" look of the desktop |
| `_NET_NUMBER_OF_DESKTOPS`, `_NET_CURRENT_DESKTOP`, `_NET_DESKTOP_NAMES`, `_NET_WM_DESKTOP` | 8 | yes |
| `_NET_WM_SYNC_REQUEST`, `_NET_WM_FULLSCREEN_MONITORS`, pagers, XDND, X selections clipboard | — | later (issues in step 11) |

### Authentication and addresses

`DISPLAY` is `[protocol/]host:display[.screen]`: an empty host, `unix` or the `unix/` protocol is the local socket `<dir>/X<display>`; a host starting with `/` is a socket path (XQuartz's launchd form); any other host is TCP port 6000 + display (works, not tested). `XAUTHORITY`, else `~/.Xauthority`: entries {family, address, number, name, data}, big-endian 16-bit lengths, each bounded by what remains (a cut file keeps the entries before the cut). Only `MIT-MAGIC-COOKIE-1` is used: family 65535 (any address) or 256 (local, address = host name) with the display number or an empty number. Host lookups are `Platform` methods: `x11DisplayName`, `x11AuthorityPath`, `x11SocketDirectory`, `hostName`; `Platform` answers nil for all of them (the web page and the bare-metal platform inherit "no X server"), `NativePlatform` reads the environment and `/proc/sys/kernel/hostname` or `/etc/hostname`. On the development machine, the Xwayland server of the session authenticates with a family-65535 entry.

### Testing without a display

| Layer | Checks | Where |
|---|---|---|
| Simulated server (`X11ServerSimulator`, Smalltalk, `MemNet` Unix socket, virtual clock) | the manager's logic and the X semantics it relies on (redirection, save-sets, grabs and replay, focus, properties), pixels by checksum of the composed screen | harness, every step |
| Recorded transcripts (`tests/x11/*.xrec`, `X11ReplayServer`) | the codec against what a real server really sends, byte for byte, for fixed scripts | harness; re-recorded by `tests/x11/record.st` |
| Real Xvfb with real clients (`tests/x11/run.sh`) | real applications (xterm, GTK 4), real timing | the existing `ffi` CI job (step 9) |

The development machine has no Xvfb; a container gives one, its socket directory mounted where the host can reach it (`docker run --user 1000:1000 -v DIR:/tmp/.X11-unix IMAGE Xvfb :9 -screen 0 800x600x24 -nolisten tcp`, then `X11Connection openUnix: 'DIR/X9'`). Transcripts are recorded on it (never on the session's server: its window tree is private).

### Where the code lives

| File | Contents | Category | Package |
|---|---|---|---|
| `st/kernel/88-x11.st` | protocol: `X11Connection`, `X11Reader`/`X11Writer`, `X11Event`, `X11Setup`, `X11Auth`, `X11Address`, property decoders | `X11` | `X11` (requires `Bureau`, `Noyau`, `Réseau`, `Système`) |
| `st/kernel/88-x11server.st` | `X11ServerSimulator`, `X11TestClient`, `X11ReplayServer`, `X11Demo` | `X11` | `X11` |
| `st/kernel/95-wm.st` (step 3) and `95-wm*.st` | `WindowManager`, `WmClient`, frames (`WmFrame`, step 4) | `Window manager` | `Window manager` (requires `Bureau`, `X11`) |

The `X11` package requires `Bureau` only for `Form` and `Rect` (images, the simulated screen and its checksum) and `Réseau`, `Système` for sockets and `Platform`. The manager's package requires the desktop (it reuses `PixelLook`, themes, fonts, `Application`). Class prefixes `X11…` and `Wm…`.

Command-line names, used from step 7 and 9: `st --gui=x11` (the desktop as an X client, no `st-display`), `st wm [--replace] [--display=:N]` (the manager).

### Process model

One reader process per connection (priority one above its owner) decodes the server's stream; requests with a reply answer an `X11Pending` that the caller waits on with a timeout (5 s by default), so round trips pipeline; events and errors of void requests go, in order, to a queue read by the owner. The manager is one application process (priority 5); it never waits on a client, only on server round trips; an error while handling one client is caught per event.

### Measurements

Throwaway scripts, `st --profile-evals` (instructions of the `Eval`s) and wall clock (`Delay millisecondClock`), against the session's Xwayland (`:0`, 1920 × 1080, protocol identical to Xvfb's for these requests):

| What | Instructions | Wall clock |
|---|---|---|
| connection with setup (Xwayland announces many visuals) | about 25 M (most of it waiting) | 24 ms |
| `InternAtom` round trip | about 0.45 M including the idle loop while waiting | 0.68 ms each in sequence, 0.25 ms pipelined (1000 in 681 ms / 253 ms) |
| `PutImage` of a 1000 × 24 band (copy of the `Form`, request, send) | 555 k | 0.35 ms (100 in 35 ms) |
| decoding one event, first design (a `Dictionary` per event, a reader per field) | 293 k | |
| decoding one event and reading six fields, final design (fields read lazily from the 32 bytes, layout table indexed by code) | 86 k | 63 µs (10 000 in 633 ms) |

The first decoding design was dropped on these numbers. A round trip costs little next to rendering; the frame paint (step 4) will dominate.

### Changes to the following steps

None to the order. Decided here: no BIG-REQUESTS (bands), transcripts recorded on a containerised Xvfb, test fixtures (`tests/x11/*.xrec`) visible to the `x11*` and `wm*` suites under `/x11/` of their `MemFs` (the harness copies them; other suites see nothing new), command names `st --gui=x11` and `st wm`.

## Step 1 (#549): the X11 client protocol (2026-12-30)

`st/kernel/88-x11.st`, package `X11`: `X11Connection` and its helpers, described in [`docs/wm.md`](../wm.md). Everything is Smalltalk over a `Socket`; the only socket use is `X11Connection class >> connect:timeoutMs:`, and the host lookups are the four `Platform` methods of step 0.

- **Sequence numbers**: kept as 64-bit counts; a reply's 16-bit sequence is widened against the last one sent (`widen:`). The protocol cannot tell a reply that is 65 536 requests late from a fresh one, so after 65 000 requests without a reply the connection slips a `GetInputFocus` in (`syncEvery`; a test lowers it to 10 and checks the slipped request and that replies still reach their callers across the 16-bit wrap).
- **Replies** are matched to `X11Pending`s in order; a reply or error with a sequence the connection has not sent, or a missing reply, breaks the connection (`X11Error`, every waiter woken). A reply longer than `maxReplyBytes` (64 MB) breaks it before reading.
- **XIDs**: `base | n << shift(mask)`; freed ids (`freeGC:`, `freePixmap:`, `freeId:`) are reused; exhaustion raises `X11Error`.
- **Setup**: refused setups give the server's reason; a setup with a zero resource mask, a maximum request under 4 KB, or lengths that do not add up is an `X11Error`.
- **Events** decode lazily: the 32 bytes are kept and a field is read on first access (step 0's measurement).
- **Recording**: `openUnix:recordTo:` writes `X11Transcript` frames (magic `XREC1`, then `C`/`S`, a 32-bit length, the bytes); the setup request is recorded without its authorization.

Tests: `tests/sunit/x11proto.st`, 19 tests against a capture server on a `MemNet` socket (bytes of every request kind, an oversized request, replies, errors and events in order, sequence wrap and slipped sync, XID exhaustion, refused and truncated setups, event decoding, an oversized reply, a server that closes, a reply that never comes, property bounds and decoders, `DISPLAY` forms, Xauthority files with cut entries, no `DISPLAY`, keyboard mapping). Fuzz target `x11` (`tests/fuzz.rs`, `docs/fuzz.md`): setup, Xauthority, transcripts, addresses, a stream of server messages through every event field and reply decoder (the reply decoders are class methods so that the fuzzer reaches them), properties and size constraints; only `X11Error` is allowed. A first campaign of 1294 inputs (600 s) found nothing; the smoke test runs 300.

By hand: `X11Demo reportOn:` (setup, atoms, a property, the tree, a geometry, an atom name) against the session's Xwayland (read only) and the containerised Xvfb, with Xauthority.

## Step 2 (#550): simulated X server and transcripts (2026-12-30)

`st/kernel/88-x11server.st`: `X11ServerSimulator`, `X11TestClient`, `X11ReplayServer`, `X11Demo` (see the guide). The simulator is a real server on a socket, so the code under test is the same `X11Connection` as against Xorg. It answers the requests of step 0's table; anything else gets `BadRequest` and is logged.

- **One request at a time** for the whole server (a mutual exclusion around each request and each synthetic input), like a real server: without it, the events a request causes could reach another client after that client's later replies, and sequence numbers went back (a test failed one run in three before this).
- A client counts as connected until the server has cleaned up after it (save-set, its windows, grabs, selections), so a test that waits for a client to leave sees the cleanup.
- The accept loop starts each client in a method of its own (`startClient:`): in a block of the loop, the temporaries are shared with the next turn, and two clients that connected close together were served by one process.
- Synthetic input: `pointerX:y:`, `press:`/`release:` with modifiers, `key:mods:`, `mapKeycode:to:` (MappingNotify). Pixels: `PutImage` into each window's `Form`, the screen composed in stacking order, `checksum` as `DisplaySimulator checksumOf:`.

Transcripts: `tests/x11/demo.xrec` (706 bytes) is `X11Demo` recorded on Xvfb (`tests/x11/record.st`); `X11ReplayServer` plays it to the same demo and compares each request with the recorded one. The harness copies `tests/x11/*.xrec` to `/x11/` of the `MemFs` of the `x11*` and `wm*` suites (`suite_fs` in `tests/smalltalk.rs`).

Tests: `tests/sunit/x11server.st`, 12 tests (redirect ownership, map and configure redirection, property notifications, focus, a passive grab and its replay, an active grab and key events, a scene's checksum and `GetImage`, save-sets, a malformed client, the demo against the simulator, the transcript replayed, a replay refusing a different request).

## Step 3 (#551): the core ICCCM manager (2026-12-30)

`st/kernel/95-wm.st`, package `Window manager` (requires `Bureau`, `Noyau`, `X11`): `WindowManager`, `WmClient`, `WmError`. Frames are plain coloured windows here (active and inactive colours); step 4 draws them.

- **Taking the screen** (ICCCM 2.8): a server timestamp from a zero-length property append, `WM_S<n>` owned by a small override-redirect window, the `MANAGER` client message, then `SubstructureRedirect` on the root. Another manager: `WmError` (selection owned, or `BadAccess` on the redirection). `startReplacing` waits up to 3 s for the old owner's window to be destroyed; a manager that receives `SelectionClear` stops cleanly (`wasReplaced`).
- **Adopting**: at start, the root's mapped (or `WM_STATE` iconic) children that are not override-redirect are managed.
- **Managing** a window: what the manager needs (geometry, attributes, `WM_NAME` and `_NET_WM_NAME`, `WM_CLASS`, `WM_HINTS`, `WM_NORMAL_HINTS`, `WM_TRANSIENT_FOR`, `WM_PROTOCOLS`) is read in one pipelined round trip, each property bounded (`maxPropertyBytes`, 4096). Then save-set, frame, reparent, `WM_STATE`, map, the synthetic `ConfigureNotify` of ICCCM 4.1.5, focus. The size is constrained by the size hints; the position follows `win_gravity` when the client gives a position (`USPosition`/`PPosition`, or a non-zero one), a transient is centred over its parent, the rest is placed in cascade.
- **Requests**: `ConfigureRequest` of a managed client goes through the size hints and gravity, then the frame and the client are configured and the client gets a synthetic `ConfigureNotify`; that of an unmanaged window is passed as asked. `WM_CHANGE_STATE` iconifies, a later `MapRequest` maps back. A real `UnmapNotify` (not one the manager caused, counted per client) or a synthetic one withdraws: the window goes back to the root with `WM_STATE` withdrawn.
- **Focus** (ICCCM 4.1.7): click to focus through a synchronous passive grab of button 1 on unfocused clients, the click replayed to the client (`AllowEvents ReplayPointer`); `SetInputFocus` for clients with the input hint, `WM_TAKE_FOCUS` for those that ask for it.
- **Close**: `WM_DELETE_WINDOW` when offered; otherwise `KillClient` only if `confirmKill:` agrees (step 7 asks the user).
- **Leaving**: `stop` gives every client back to the root, at the place its gravity says (a NorthWest window takes its frame's corner), with its border, out of the save-set; the selection is released. If the manager dies, the server's save-set processing maps its clients back on the root.
- **Containment**: each event is handled under a handler; an error (a window gone between `MapRequest` and the reads) is logged per event and the manager goes on. Asynchronous `BadWindow`/`BadMatch`/`BadDrawable` about windows the manager no longer manages (a client that destroyed its window while it was being given back) are expected and dropped.

Tests: `tests/sunit/wm.st`, 14 tests against the simulator (taking the screen and refusing a second manager, replacement, framing with `WM_STATE` and the synthetic `ConfigureNotify`, adopting only mapped non-override windows, titles followed and cut, size hints, a transient, withdraw and map again, destroy, iconify and map back, close by `WM_DELETE_WINDOW` then `KillClient`, click to focus with the click replayed, a vanishing client, a clean exit and a manager that dies).

By hand on the containerised Xvfb: the manager adopted a running `xterm` and `xeyes`, framed them, focused the last one, and `stop` gave them back to the root.

## Step 4 (#552): Monolithe frames (2026-12-30)

`st/kernel/95-wmframe.st`: `WmFrameStyle` (geometry and look of one theme) and `WmFrame` (one frame's `Form` and state). A frame is painted with the desktop's own decorations, `PixelLook` `#wtitle` (the title tab, with its close, minimize and zoom boxes on the active tab) and `#wframe` `#bottom` (NeXT's resize bar); no second drawing of the theme. Layout: the title row is one cell high (`#code` font height, as the desktop's title row), the tab as wide as the desktop's (`Window>>tabColumns`: about a cell per character plus 15, at least 17 cells, at most the frame), the rest of the row the theme's desk colour (no transparency, no shaped windows), a 1-pixel ink line under the row and 1-pixel ink sides, the resize bar `px: 9` high.

- **Sending**: `WindowManager>>show:rect:` sends a rectangle of the frame's `Form` with `PutImage` (bands under the maximum request). A change of title, focus, hover or press paints and sends the title row only; a resize paints all; `Expose` is answered from the `Form`, without painting.
- **Boxes**: hover draws a light inner frame, press inverts the box; a box acts when the button comes up over the box it went down on (close: `WM_DELETE_WINDOW` or the confirmed kill of step 3; minimize: iconify; zoom: the whole screen and back, through the size hints).
- **Pointer shapes**: the core cursor font (`CreateGlyphCursor`), from the desktop's names (`#arrow #move #resize #resizeH #resizeV #hand #wait #forbidden` → glyphs 68, 52, 14, 108, 116, 60, 150, 0), created once each; the frame shows `#resize` over the resize bar.
- **Themes and scale**: `WindowManager>>style:` lays out and repaints every frame (offsets follow the theme's scale).
- **Titles** are cut to 400 bytes on a character boundary before any measuring.

Measurements (`st --profile-evals`, a 640 × 400 frame, the simulated server): painting the title row (focus on and off, 100 times) **645 k instructions** each; sending it (a 640 × 17 `PutImage`, 100 times) **8.7 k** each. Painting dominates, as step 0 expected; these are warm numbers (the title image comes from `Color caches`, so most of it is the fills and the copy into the frame's `Form`). Cold, the first paint of a frame of a new size costs about 23 M instructions and the first paint of a theme rasterizes its fonts, a few hundred million: the frame tests carry `<timeout: 30000>` for that. Not added to `bench/` (the existing `decorations` bench already covers `PixelLook` painting).

Tests: `tests/sunit/wmframe.st`, 11 tests: the tab and the bar equal the `PixelLook` images of the same theme and size (checksums), the rest of the title row is the desk; incremental paint equals a full repaint after title, focus, hover, press and resize, in `platine` and `nuit`; the themes differ; boxes only on the active tab and the parts of the frame; a 10 000-byte title cut without splitting a character; a 1 × 1 client and a 3000-pixel-wide one; on the simulated server, the screen after the manager's incremental sends equals the screen after every frame is sent whole (after a click that moves the focus and a title change; after a theme change, which changes the screen), an `Expose` leaves the screen unchanged, and the boxes act (zoom and back, a press that leaves the box, the resize pointer, close).

By hand on the containerised Xvfb: `xterm` (active, yellow tab with its boxes) and `xeyes` (inactive) framed as desktop windows, read back with `GetImage`.

## Step 5 (#553): move, resize, raise and keys, in part (2026-12-30)

`st/kernel/95-wmmove.st` (`WmDrag`, and the manager's dragging and shortcuts).

- **Title drag**: a press of button 1 on the title tab focuses and raises the frame, then `GrabPointer` on the frame (button release and motion, the `#move` cursor) starts an opaque move: each motion event configures the frame. Motion events already queued are merged (only the last counts), as `Desktop>>dispatchPending:` does. The frame snaps to the screen edges and to the edges of the other shown frames within 8 pixels. The client gets its synthetic `ConfigureNotify` when the button comes up.
- **Resize** from the resize bar: the bottom-left corner (`px: 24`, as `PixelLook` draws it) resizes leftwards, the bar itself the height, the bottom-right corner both; every size goes through `WM_NORMAL_HINTS` (minimum, maximum, increments, base, aspect), and the title shows the size in the client's increments while resizing (a terminal's columns × rows), or in pixels.
- **Escape** cancels a drag (back to the starting geometry): it is grabbed on the root for the length of the drag only.
- **Grabs are always released**: at the end of a drag, on Escape, when the dragged client goes (unmapped or destroyed), and on any error while handling an event (`guard:about:`).
- **Stacking**: the manager keeps the stacking order of its frames (`stacking`, the top last); raising a frame raises its transients above it; `ConfigureRequest` `Above`/`Below` update it.
- **Shortcuts**, declared as the desktop declares them (`WindowManager class >> shortcuts`: `#('Alt-Tab' #cycleNext)`…): passive `GrabKey`s on the root for every keycode of the keysym (`GetKeyboardMapping`) and every Caps Lock / Num Lock variant (Num Lock's modifier from `GetModifierMapping`), grabbed again after a `MappingNotify`. Alt-Tab raises and focuses the focusable window under the top one, Alt-Shift-Tab the bottom one; Alt-F4 closes, Alt-F9 minimizes, Alt-F10 zooms.

Not done in this step (left for later): the Alt-Tab switcher drawn by `PixelLook` (cycling works without it, in stacking order rather than in focus order while Alt is held), moving and resizing from the keyboard (needs `WarpPointer` or key-driven drags), the window menu on a right click on the title, double-click zoom, a configurable "raise on click", the `Above`/`Below` layers (step 6 adds them with `_NET_WM_STATE`), resizing from the side edges (the sides are 1 pixel wide: only the bar resizes), shortcuts shown in a menu.

Tests: `tests/sunit/wmmove.st`, 8 tests with synthetic pointer and key input on the simulated server: a title drag and snapping to an edge, Escape cancelling a drag, a resize through increments and minimum and maximum sizes with the size in the title, the aspect ratio, raise with a transient, Alt-Tab and Alt-Shift-Tab with Caps Lock and Num Lock on and Alt-F9, the grab released when the client dies mid-drag, Tab moved to another keycode by a `MappingNotify`; the screen equals a full repaint after the moves, the resize and the shortcuts.

By hand on the containerised Xvfb (input from `xdotool`): an `xterm` dragged by its title (it snapped to the `xeyes` frame), another resized from its corner in its character increments, Alt-Tab moving the focus between the two `xterm`s (`xeyes` takes no input and is skipped), Alt-F4 closing one through `WM_DELETE_WINDOW`.

## Step 5 (#553), the rest: switcher, keyboard moves, window menu, layers (2026-12-30)

`st/kernel/95-wmpopup.st` (`WmPopup`: the switcher and the window menu), additions to `95-wm.st` and `95-wmmove.st`; `GrabKeyboard`/`UngrabKeyboard` (31/32) in `X11Connection` and in the simulated server (an active keyboard grab takes every key event; released when its client or its window goes), and `keyDown:mods:`/`keyUp:mods:` there to hold a modifier.

- **Switcher**: Alt-Tab grabs the keyboard and shows an override-redirect window listing the shown windows **by most recent focus** (`focusOrder`, then the others from the top of the stack), painted by `PixelLook` `#menu` (the desktop's drop-down) into a `Form`; each Tab moves the choice, Shift-Tab (or `ISO_Left_Tab`) back, letting go of Alt raises and focuses it, Escape closes it and keeps the focus. The keyboard grab is what lets the manager see Alt being let go; when another client holds the keyboard, Alt-Tab switches at once without a popup. A client that goes while it is listed closes the switcher.
- **Keyboard move and resize**: Alt-F7 and Alt-F8 (and the window menu) start a drag driven by the arrow keys under a keyboard grab: 10 pixels per press, 1 with Ctrl; a resize goes by the client's increments when it has some, through its size hints, with the size in the title; Return keeps, Escape goes back. No `WarpPointer`: the pointer is not involved.
- **Window menu**: a right click on the title tab (or Alt-Space for the focused window) opens it at the pointer, kept on the screen: Move, Resize, Hide, Zoom, Always on top, Below others, Close, with their shortcuts written as the desktop writes them (`'Close (Alt-F4)'`, drawn as `◆F4` by the GEM menu) and a check mark on the current layer. An entry is chosen by the first letter of its label (the initials are all different), by Up/Down and Return, or by the pointer (released over a row); a press outside or Escape closes it. It holds a pointer grab and a keyboard grab, both released on every way out (`closePopup`, also called by `guard:about:` on any error and when its client goes).
- **Double click** on the title zooms and back: two presses of button 1 on the same title within `doubleClickMs` (400 ms of the server's clock) and 4 pixels; the second press does not start a drag.
- **Resizing from the sides**: the 1-pixel side columns resize the width only (`#leftSide`, `#rightSide`), with the `#resizeH` pointer.
- **Raise on click** is a setting (`raiseOnClick:`, default true); when off, a click in a client focuses it without raising it (also when the replayed click reaches the frame), and the title still raises.
- **Layers**: each client has a layer (`#below`, `#normal`, `#above`); the stacking keeps them in order (`raise:` puts a frame on top of its layer, `lower:` at its bottom, a new window on top of the normal layer); the server is told with one `ConfigureWindow` per move (below the frame that ends above it, with a sibling, or on top). Transients of the same layer follow their parent. Step 6 drives the layers from `_NET_WM_STATE_ABOVE`/`_BELOW`.

Tests: `tests/sunit/wmmove.st`, 17 tests (9 new): Alt-Tab in focus order with Alt held and let go, with Caps Lock and Num Lock (the old test, now with Alt held); the switcher's rows, choice moves, Shift-Tab, the popup's pixels on the screen equal to its `Form`, Escape keeping the focus and the screen back as before; Alt-Tab without the keyboard switching at once; the switcher closed when a listed client goes, with nothing logged; keyboard move with Ctrl steps and Return, keyboard resize by increments down to the minimum and Escape back, the screen equal to a full repaint; the window menu by letter (Always on top, then a raised window stays under it), its check mark, a press outside, the pointer on Close (`WM_DELETE_WINDOW` sent), every grab released; double click zoom and back, and two clicks apart that are not one; resizing from both sides; raise on click off; layers kept in order, a new window under the one above.

## Step 6 (#554): EWMH (2026-12-30)

`st/kernel/95-wmnet.st` (named after the `_NET_` atoms; it must load after `95-wmframe.st`, whose `WmFrameStyle` it subclasses): `WmBareStyle`, `WmProperties` (the property decoders, class side), and the EWMH part of `WindowManager` and `WmClient`.

- **Root**: `_NET_SUPPORTED`; `_NET_SUPPORTING_WM_CHECK` on the root and on the manager's own selection window, which carries `_NET_WM_NAME` `Smalltalk`; `_NET_CLIENT_LIST` in mapping order (docks after the framed clients) and `_NET_CLIENT_LIST_STACKING` bottom to top, rewritten on every change of the stacking; `_NET_ACTIVE_WINDOW` on every focus change; `_NET_WORKAREA`. `stop` deletes the check and active-window properties.
- **Window types**: dock and desktop windows are not framed nor clients: they are mapped where they ask, kept in `docks`, their struts shrink the work area; normal frames are put under the lowest dock (`insert:at:` stacks below it rather than on top), fullscreen ones above everything (layer rank 3). Splash and notification windows are undecorated; notifications go in the `#above` layer. The first known type in the list counts (an unknown `_KDE_…` first is skipped); a transient without a type is a dialog.
- **Undecorated** (`_MOTIF_WM_HINTS` decorations 0, splash, notification) **and fullscreen** clients use `WmBareStyle` (all offsets 0): the frame is still there (placement, stacking, save-set) but has no `Form` and paints nothing. A change of style (`restyle:`) moves the client within its frame and writes `_NET_FRAME_EXTENTS` again. Every geometry computation now asks `styleOf: c` instead of the manager's one style.
- **States**: `_NET_WM_STATE` add/remove/toggle with two states per message; the manager writes the property back after every change. Fullscreen: the whole screen, bare, above the docks; maximized vertically/horizontally: the work area in that direction through the size hints; the geometry before is kept (`restore`) and given back when the last of these states goes; the zoom box now toggles both maximized states (so a zoomed window follows the work area when a dock comes or goes). Hidden follows iconify and deiconify both ways. Above and below are the layers of step 5. Demands attention is set by focus stealing prevention and cleared when the window gets the focus; modal, skip taskbar and pager, sticky are kept for the panel (step 7) and workspaces (step 8).
- **Messages**: `_NET_ACTIVE_WINDOW` (source 2, a pager or the user: always; source 1, an application: only if its time is not older than the focused window's `_NET_WM_USER_TIME`, else demands attention), `_NET_CLOSE_WINDOW`, `_NET_WM_STATE`, `_NET_MOVERESIZE_WINDOW` (gravity and the x/y/width/height presence bits, through the hints and the size limit), `_NET_WM_MOVERESIZE` (the eight edges, move, keyboard move and size, cancel: client-side-decorated windows move and resize through the drags of step 5, which gained the top edges), `_NET_RESTACK_WINDOW` (above or below), `_NET_REQUEST_FRAME_EXTENTS` (answered for a window not managed yet, with the decorated extents).
- **Focus stealing prevention**: a window mapped with `_NET_WM_USER_TIME` 0, or with a time older than the focused window's, is not focused and demands attention.
- **Ping**: `_NET_WM_PING` is sent on focus and before a close; a client that has not answered after `Desktop unresponsiveMicros` (the desktop's own limit, 3 s) is not responding: its title says so (`_NET_WM_VISIBLE_NAME` is written while the shown title differs), and its close box (or Alt-F4, `_NET_CLOSE_WINDOW`) goes straight to the confirmed kill: `KillClient`, and `kill -KILL` of its `_NET_WM_PID` when `WM_CLIENT_MACHINE` is this host (`Platform>>killProcess:`, a `Job` running kill(1) on `NativePlatform`; no primitive). The event loop now waits at most a second for an event and checks the pings between events.
- **Limits**: every property is read with a maximum length (`_NET_WM_ICON` 256 KB, 1024 pixels a side; type 64 bytes, state 128, struts 48, Motif 20, machine 256); struts are bounded and the work area never loses more than a quarter of the screen per side; `_NET_MOVERESIZE_WINDOW` sizes are bounded by `maxClientWidth`/`maxClientHeight` (four screens, at most 16384), because a frame's `Form` is the size of the whole frame (found by the test: a width of 2^32 − 1 made the manager paint a 65 537-pixel-wide frame until the test timed out; reworking the `Form` into title and bar bands is listed for step 10). A malformed value (an icon claiming 2^31 pixels, more pixels than the property holds, an unknown `_NET_WM_STATE` action, a `_NET_WM_MOVERESIZE` direction out of range) is ignored for that client and logged once per client and property.
- `_NET_WM_ICON`: the icon nearest the title height, scaled to it with the nearest pixel onto the desk colour (alpha ≥ 128 opaque, else desk: no blending); kept as a `Form` for the panel of step 7.

Tests: `tests/sunit/wmewmh.st`, one parameterized test per row of the coverage table (21 rows, `WmEwmhRow` named after the row), each also checking that nothing but `malformed` lines was logged and that no grab is left: supported and check window; client lists in both orders, after a raise and a destroy; active window from a pager; a dock not framed, the work area, a zoomed window inside it and under the dock, given back when the dock goes; UTF-8 names and the visible name while not responding; dialog, splash (frame = client), notification (above, undecorated) with an unknown type first; fullscreen above a dock with zero extents, and back; maximized vertically then horizontally, the zoom box removing both; hidden both ways; above and below by message; flags kept and written back, a bad action logged once; frame extents of a managed and an unmanaged window; pid and machine (another host: no kill by pid); user time 0, older user time, an application's late activation, attention cleared by focus; icons (the nearest of two, scaled; 2^31 pixels and a short property ignored and logged); close by message; move/resize by message with a 2^32 − 1 width bounded; `_NET_WM_MOVERESIZE` move and top-left resize with the pointer, cancel without a drag, a bad direction; restack; Motif hints before and after mapping; ping answered and not, the not-responding title and the kill offered. The `x11` fuzz target also runs the strut, Motif and icon decoders (`WmProperties`) on every input.

## Step 7 (#555): the desktop as an X client, and its menu bar and Dock as the panel (2026-12-30)

- **`X11Display`** (`st/kernel/95-wmdisplay.st`): a `DisplaySimulator` subclass, like `FramebufferDisplay` on the bare machine. It keeps the screen image (so `remoteChecksum` and every checksum oracle of the native GUI hold unchanged) and also sends each `damage` and `scroll` rectangle to an X window with `PutImage` (`X11Connection>>putForm:rect:gc:on:x:y:`, split under the request limit); an `Expose` is answered from the image. X events become the helper's events: keys through the keyboard mapping (Shift column, Caps Lock on letters) and a bounded keysym table (`X11Display keyOf:`: the named keys, Latin-1, Unicode keysyms without surrogates; anything else is dropped), buttons 1-3, wheel buttons 4-7 as notches, motion, `ConfigureNotify` as `{#size …}` (the image keeps its pixels), focus, `WM_DELETE_WINDOW` and a lost connection as `close`. It announces protocol version 1, what it implements (no lift, cursor shapes, input method, dropped files, system windows, accessibility); `DisplaySession`'s guards do the rest. Only the desktop's own process and the display's event process write to the connection, which has its lock.
- **Desktop window**: with `desktop: true` the window covers the screen and has `_NET_WM_WINDOW_TYPE_DESKTOP`; our manager keeps it unframed under every frame (it already did for desktop windows in step 6), and a click gives it the keyboard focus. `X11Display>>strut:` writes `_NET_WM_STRUT(_PARTIAL)`; the manager now reads a dock's struts again when they change after mapping (`dockPropertyChanged:of:`), since the desktop knows its cell size only after the window is open.
- **`X11Panel`** (`st/kernel/95-wmpanel.st`): an EWMH pager on its own connection. It follows `_NET_CLIENT_LIST` and `_NET_ACTIVE_WINDOW` on the root and the name (visible name first), `_NET_WM_STATE` (hidden, demands attention, skip taskbar), `WM_HINTS` urgency and window type of each listed window; docks and desktop windows are not listed. It gives `Desktop` its Dock tiles (the application icon; running, front, minimized with the title; `!` for urgency) and a submenu "X11 applications" of the Window menu; a click activates (and restores) a window, a right click offers Minimize and Close. It acts only by the messages any pager sends (`_NET_ACTIVE_WINDOW` with source 2, `WM_CHANGE_STATE` iconic, `_NET_CLOSE_WINDOW`), so it works with any EWMH manager, and the desktop never calls into the manager's process. Bounds: 256 windows, titles of 400 bytes; reads on a window that vanished keep what was read.
- **Desktop hooks** (three lines in `93-desktopmonolithe.st`, behind `propertyAt: #panel`, nil outside X): `dockTiles`, `dockMouse:`, `windowMenuEntries`. `Desktop class >> openOn:prepare:` gives the desktop to a block before it runs. `92-widgets.st` is unchanged.
- **Entry point**: `st --gui=x11` (`Desktop openX11`): the desktop on `$DISPLAY` as the panel; `Desktop openX11: ':1' panel: false` opens it in an ordinary window. `NativePlatform>>displayTransport:` is unchanged (the helper stays the default for `--gui=native`): choosing X11 there would make the system package depend on the window manager's.
- **Not done in this step**: detached Smalltalk windows as managed X windows (they need protocol version 7's system windows; with version 1 the desktop keeps them inside), the `_NET_WM_ICON` of native windows in their Dock tile (the tile draws only named icons: the panel shows the application icon), launching native programs from the launcher.

Checked by hand under Xvfb (an Alpine container with `Xvfb :7`, its socket directory mounted): the manager and `st --gui=x11`'s `Desktop openX11:` on the same display, then `xterm` and `xeyes`: `_NET_CLIENT_LIST` lists both and the desktop window, the desktop window is 1024 × 768 under both frames, `_NET_WORKAREA` is 0, 17, 961, 751 (the menu bar row and the 63-pixel Dock column), nothing in the manager's log.

Tests: `tests/sunit/x11display.st` (8): keysym table (named, Latin-1, Unicode, unknown, surrogates, out of range, non-integers); the window holds the image after a full show, a band and a scroll (server window checksum = `remoteChecksum` = `DisplaySimulator checksumOf:` the shown `Form`); `Expose` repainted from the image; pointer, buttons, wheel, keys with Shift, Ctrl, Caps Lock, a modifier alone, a named key; resize by `ConfigureNotify` and close by `WM_DELETE_WINDOW`; the server going away closes the session; desktop mode covers the screen, takes the focus on a click, writes its strut; the Monolithe desktop painted over X (window checksum = the painter's form, before and after opening a window). `tests/sunit/wmpanel.st` (7): native windows listed in order with their tiles and Window menu entries, a renamed window, activation from the menu; minimize and restore from the Dock; urgency from `WM_HINTS` and from a refused activation, skip taskbar; close from the Dock, a destroyed client, a client whose connection drops, a message to a vanished window; a 1000-byte title and a forged 300-window client list cut to the bounds; the desktop window under the manager (not framed, under the frames, its strut gives the work area, a zoomed window stays inside); the desktop's Dock shows native tiles, a click on one activates it, and the Window menu lists them.

## Step 8 (#556): workspaces and tiling (2026-12-30)

`st/kernel/95-wmtile.st`: `WmWorkspace`, `WmLayout`, and the workspace and tiling part of `WindowManager`.

- **Workspaces** (EWMH virtual desktops): `_NET_NUMBER_OF_DESKTOPS` (4 by default, 1 to 16), `_NET_CURRENT_DESKTOP`, `_NET_DESKTOP_NAMES`, `_NET_WM_DESKTOP` on every client (written when it is managed, read back from a window that asks for a workspace before mapping, or from a restarted manager); `16rFFFFFFFF` is sticky. A switch maps the frames of the new workspace before unmapping the old ones and gives the focus to the most recently focused window there; `WM_STATE` stays Normal for windows on hidden workspaces, as EWMH asks. Pagers switch with `_NET_CURRENT_DESKTOP`, move windows with `_NET_WM_DESKTOP` (a value out of range is logged once and ignored) and change the count with `_NET_NUMBER_OF_DESKTOPS` (windows of removed workspaces go to the last one kept). Activating a window on another workspace switches there. `_NET_WORKAREA` now has one rectangle per workspace. The Alt-Tab switcher, focus fallback and keyboard focus moves see only the shown workspace.
- **Tiling with the desktop's `Tile`**: the insertion and removal algorithms that lived in `Desktop>>tileInsert:after:` and `tileRemove:` moved to `Tile class >> insert:after:into:in:` and `remove:from:` (the desktop calls them; nothing forked), so the manager's tree is the desktop's: a new window goes next to the most recently focused tiled one, splitting it along its longer side, weights included. `Tile>>layoutIn:` gives each leaf its rectangle (`WmClient>>bounds:`); the manager then fits the client into the tile as its size hints allow (`sizeHints constrainWidth:height:`): increments and maximum sizes leave a gap rather than being broken. Floating: dialogs and transients, other window types, fixed-size windows (minimum = maximum), fullscreen, maximized, modal, sticky and minimized windows; a window that stops being tileable (fullscreen, minimized, moved away) gets back its geometry from before tiling, and a window that goes leaves its tile to the others. A tiled window keeps its tile against `ConfigureRequest` (answered by a synthetic `ConfigureNotify`). Mode per workspace.
- **Keyboard**: Ctrl-Alt-Left/Right switch workspace, Ctrl-Alt-Shift-Left/Right send the focused window there, Super-T toggles tiling, Super-R turns the split around the focused window, Super-arrows move the focus to the nearest window in that direction (by frame centres, so it works floating too).
- **Panel**: `X11Panel` follows `_NET_CURRENT_DESKTOP`, `_NET_NUMBER_OF_DESKTOPS` and each window's `_NET_WM_DESKTOP`; its Dock shows the windows of the shown workspace and the sticky ones, and the desktop's Window menu has a "Workspaces" submenu (the current one marked) that switches by `_NET_CURRENT_DESKTOP`.
- **Restart**: the layout is kept on the root in `_ST_WM_LAYOUT` (`WmLayout`: version, current workspace, count, then per workspace its mode and its tree in preorder). A new manager reads it before announcing anything (the first version announced the defaults first and so overwrote it: found by the restart test), restores the workspaces, adopts the windows, then rebuilds each tree from the windows still there and on that workspace (each window once). Decoding is bounded (4096 values, depth 16, 2 to 64 children, weights 1 to 1 000 000, no trailing values) and raises only `X11Error`; a malformed layout is logged and the defaults are used.

Tests: `tests/sunit/wmtile.st` (9): switching maps and unmaps the right frames, the screen checksum after switching away and back equals the one before, focus follows, a pager's switch and an out-of-range one, Ctrl-Alt-arrows; sticky windows, a window moved by message and by Ctrl-Alt-Shift-Right, a window that asks for a workspace before mapping, a bad workspace logged once, fewer workspaces moving windows, an invalid count; the panel's workspace menu switching and filtering its Dock; the tiles of three windows equal to `Tile`'s on the same insertions (tree shape, weights and every frame rectangle), after Super-R, against a ConfigureRequest, after a window goes, Super-Up, and back to floating with the screen checksum of before tiling; dialogs, transients, fixed-size, utility and sticky windows float, fullscreen and minimizing leave and rejoin; increments and base sizes leave gaps smaller than one increment; the layout (3 workspaces, tiling, a rotated split, a window on workspace 3) restored by a new manager with the same frames; twelve malformed layouts ignored and logged; the decoder's bounds at the limit and one above. `testCleanExitAndDeathGiveClientsBack` (two managers painting their first frames) now has 30 s.

## Step 9 (#557): running for real (2026-12-30)

- **`st wm [--replace] [--display D] [--desktop]`** (`WindowManager class >> cliRun:`, `src/bin/st.rs`): takes the display (`$DISPLAY` by default), prints `st wm: managing D`, then the manager's log as it grows, and how it ended (replaced, connection closed); `--desktop` also runs `Desktop openX11` as the panel in the same process, for `exec st wm --desktop` in `~/.xinitrc`. Errors (another manager, no display, an unsupported visual) are printed; the exit code stays 0 (an exit code needs a `Sys` op the manager has no other use for).
- **`tests/x11/run.sh`** and **`tests/x11/check.st`**: Xvfb on a free display (`:90` up), `st wm`, `xterm -T term-x11` and `xeyes` (or `xlogo`), then the check script as another X client, 17 checks: the manager announced; both clients managed; the xterm reparented, its frame the client plus `_NET_FRAME_EXTENTS`, the client at the extents; the active window a managed client holding the input focus; the title band's pixels (`GetImage` of the frame's top rows) with the checksum of the `WmFrame` the check paints itself for the same title, state and width; a dock with a strut: the work area leaves it, it is not framed; four workspaces, a pager switch hides the frames and switching back shows them; a client that advertises `_NET_WM_PING` and never answers it (an `X11TestClient` on the real server) is managed, a `_NET_CLOSE_WINDOW` makes it "not responding" in `_NET_WM_VISIBLE_NAME` within the unresponsive limit, and it is forgotten when its connection goes; the other client is still there. A time limit for the whole run (`X11_TIME_LIMIT`, 110 s); on failure the manager's log and `xprop` of the root and of every managed window. `X11_DOCKER_IMAGE` runs Xvfb and the clients in a container instead (no X server packages on the host), `X11_RECORD=1` re-records `tests/x11/demo.xrec` through `record.st` (not done here: the transcript recorded in step 2 still replays).
- **CI**: one more step in the existing `ffi` job (which already builds `st` and has Xvfb): `x11-utils x11-apps xterm` added to its packages, then `tests/x11/run.sh`. No new machine.
- Run locally in a container (Alpine with Xvfb, xterm, xeyes, xprop) through `X11_DOCKER_IMAGE`: 17 checks pass in about 40 s (wall clock, most of it the first frames being painted without the JIT's warm code).
- Not done: a GTK 4 client with a header bar (the `ffi` job has GTK 4 but no demo program; the client-side-decoration path is covered by `_NET_WM_MOVERESIZE` and Motif tests on the simulator), macOS (XQuartz).

## Step 10 (#558): hostile clients (2026-12-30)

The threat model is in the guide (`docs/wm.md`, "Hostile clients"). X11 gives every client full access to every other client's windows, so the manager protects only itself and the user's control of the screen: consistent state, bounded memory and work, its own windows never managed, errors kept to their event, no amplification (no kill of a process named by a client's property without the conditions below).

What changed:
- **Frame memory**: `WmFrame` kept a `Form` of the whole frame, interior included, so one client asking for a 16384 × 16384 window cost the manager 1 GB. It now keeps the title band, the resize bar and a 64-row ink strip reused for the sides (`piecesIn:do:` sends them; the interior is the frame window's background). `form` still composes the whole frame for tests and tools. A 16384-wide frame now costs about 2 MB (`pixelBytes`). The incremental-equals-full-repaint checks of `wmframe.st` pass unchanged, both on the `Form` and on the simulated screen.
- **Sizes**: `manage:`, `configureRequest:`, `_NET_MOVERESIZE_WINDOW`, `_NET_WM_STATE` (restore) and the keyboard and pointer resizes applied the client's size hints alone and bypassed `constrain:width:height:` (4 screens, at most 16384). All of them now go through it. Positions are kept within ±16000 (`maxPosition`) in `layout:`.
- **Admission**: at most `maxClients` (512) managed windows, `maxWindowsPerOwner` (64) per X client by resource-id base, and `maxDocks` (16). A refused window stays unmapped and is noted once per client.
- **Budget**: `messageBudget` (200) client messages and configure requests per window per second; beyond it the rest of the second is ignored and noted once. The clock is `Delay millisecondClock`, virtual in the tests.
- **Coalescing**: a title or `_NET_WM_ICON` change is queued (`repaint:of:`) and read when the queue is empty, or after `repaintEvery` (64) events in a flood. 300 title changes cost at most 6 reads (`testTitleFloodIsCoalesced`). Size hints, protocols and the other properties stay synchronous, because a following request must see them.
- **The manager's own windows**: X lets any client map or configure any window. A `MapRequest` or `ConfigureRequest` for a window of the manager's resource-id base (a frame, a popup, the owner window) is ignored. Before, a client that unmapped and mapped a frame made the manager frame its own frame, and a `ConfigureWindow` on a frame was passed through as for an unmanaged window.
- **Races** (found by `testRacesLeaveNoOrphans`, which failed before the fix): a client that maps, unmaps and maps again in one burst. The manager framed it, withdrew it on the synthetic `UnmapNotify`, and framed it again on the second `MapRequest`. Then the real `UnmapNotify` arrived, caused by giving the window back while it was mapped, and withdrew the new client. A real `UnmapNotify` now counts only when the client's current frame reports it. A window destroyed before its `MapRequest` is handled (`BadWindow`/`BadDrawable` on the first replies) is no longer noted: `wm.st testVanishingClientIsContained` now expects an empty log.
- **Kill by pid**: `_NET_WM_PID` is the client's word. `pidToKill:` gives a pid only when all of these hold: the client is local; it is unresponsive (it ignored a ping, which is what EWMH gives the pid for); the pid is above 1; and no window of another X client claims the same pid (noted when one does). Before, any local client whose close box was confirmed could name any pid.
- Limits are class methods (`self class maxClients`…), so `tests/sunit/wmhostile.st` lowers them in a subclass (`WmTightManager`).

Tests: `tests/sunit/wmhostile.st`, 10 tests:
- the default limits;
- windows per client and in all, with room again after one goes;
- docks;
- the budget and its next second;
- a title flood;
- sizes, positions and `_NET_MOVERESIZE_WINDOW` with extreme values;
- frame memory at 16384 × 16384;
- the frame configured, unmapped and mapped by another client;
- messages of every kind about ids 0, the root, a frame, `0xFFFFFFFF` and an unknown id;
- a burst of races, then the connection closed;
- the kill policy.

Fuzzing: a new target `wm` in `tests/fuzz.rs` (smoke test `wm_smoke`, 12 executions, about 130 s, nearly all of it loading the driver and painting the first frames without any JIT). An input is a stream of up to 60 actions from three connections:
- windows of any size created, mapped, unmapped and destroyed;
- 18 properties with arbitrary formats, types and values (atoms of states and types, extreme cardinals, other windows' ids);
- configure requests with any value;
- 12 kinds of client messages about any window;
- a connection closed and opened again;
- shortcuts, Alt held and let go, pointer moves and clicks;
- synthetic `UnmapNotify`, and settling at any point.

After each input it checks that:
- the manager runs;
- every mapped window of its own is a client's frame or its popup;
- every client sits in its frame;
- the log holds only expected notes (an error caught by the guard would show only there);
- once the input's connections are closed, no client is left.

The server and the manager are made once per VM and reused, because taking the screen costs more than an input (560 M instructions per input before, mostly grabbing the shortcuts). A finding makes them again. The fuzz harness's VM loop now waits on a parked VM (`wait_parked`), as the executor does: this target is the first whose processes all wait on each other. Nothing was found in the smoke campaign. The weekly `fuzz.yml` matrix does not list `x11` or `wm` (it predates them), and no longer campaign was run locally.

Not done:
- a per-connection limit on root messages that are not about a window (a pager switching workspaces in a loop costs a remap each time);
- XRes (`XResQueryClientIds`), which would give the real pid of a client and make the kill policy exact;
- X Security (untrusted clients).

## Step 11 (#559): the guide and two studies (2026-12-30)

The guide `docs/wm.md` is now complete. It has:
- what the manager gives;
- a file map;
- running it (`st wm`, Xephyr, `tests/x11/run.sh`);
- the manager, shortcuts, workspaces and tiling;
- the desktop as an X client and panel, and the EWMH table;
- the threat model with its limits;
- "Elsewhere" (Wayland, bare metal, the web), and the limitations;
- the X11 library, the simulator, and the tests.

`docs/bureau.md` and `docs/ihm-native.md` point to it, and AGENTS.md has one row for it in the repository map.

### Measurements used by both studies

Taken with `st` (JIT on, release build, this machine, wall clock, `Delay millisecondClock`; one run each, so orders of magnitude):

| Operation | Cost |
|---|---|
| `Form draw:atX:y:` of 1920 × 1080 (a full-screen copy, primitive) | 25 ms |
| `Form copyRect:` of 1920 × 1080 | 16 ms |
| `Form bits` into a `String` for `PutImage`, 1920 × 1080 | 8 ms |
| `DisplaySimulator checksumOf:` 1920 × 1080 (Smalltalk loop) | 3.5 s |
| one 32-byte X request encoded by `X11Writer` (first 1000, JIT warming) | 0.7 ms |
| one X event decoded by `X11Event decode:` | 0.1 ms |
| a WmFrame 800 × 600, first paint (title text rendered) | 279 ms |
| the same, a title change | 44 ms |
| the same, a resize (bar images cached by size) | 2 ms |
| pixels kept by a frame, 800 × 600 | 87 KB (was 1.9 MB with a whole-frame `Form`) |
| pixels kept by a frame, 16384 × 16384 | 1.8 MB (was 1 GB) |
| `tests/x11/run.sh` on Xvfb in a container (17 checks, the manager's first frames included) | 40 s |

The fuzz VM, which runs neither JIT, takes about 3.4 s per input of the `wm` target and 86 s to load the driver, take the screen and paint the first frames.

### Study: Wayland

**What a Wayland window manager is.** On Wayland the window manager is the compositor. Clients draw into buffers they share with it: `wl_shm` memory passed as file descriptors, or `dmabuf` GPU buffers. The compositor composites them into the screen at every frame, and owns input: libinput over evdev, then routes keyboard and pointer to clients. Window management (xdg-shell: toplevel, popups, move, resize, maximize) is a protocol of its own. Server-side decorations are optional (`xdg-decoration`), and GTK and other toolkits draw their own.

**What the system lacks.**

1. **File descriptors over a Unix socket** (`sendmsg`/`recvmsg` with `SCM_RIGHTS`). Every buffer, keymap and clipboard transfer goes through them. The VM has no such `Sys` op (`src/fs.rs`: sockets carry bytes only). Adding one is a new op for `RealFs`, with a refusal on `MemFs` and the web. It is generic, not an acceleration primitive.
2. **Mapping shared memory** (`mmap` of a client's fd) and reading it as a `Form` without a copy. The VM's memory is its own address space. A client buffer would have to be copied into the heap at every damage: 16 ms for a full 1920 × 1080 `copyRect:`-sized copy (above), 25 ms to composite it. One full-screen client at 60 Hz needs 16.7 ms per frame for everything. So compositing in Smalltalk reaches about 20 to 40 full-screen frames a second, and less with several windows. Damage tracking (most frames change little) makes typical use workable but not smooth scrolling or video.
3. **Output and input**: DRM/KMS (mode setting, page flips, vblank) and libinput, as FFI through the remote helper (`ffi/`), or running nested in an X or Wayland session as a client. The display helper `st-display` already gives a window and input. A nested compositor could be a Smalltalk program that composites into that window: it works, but it is only a development tool.
4. **The protocol itself** is simpler than X11: 32-bit words, objects, XML-described interfaces that could be compiled into Smalltalk classes like the grammars tool does. It needs `wl_display`, `wl_registry`, `wl_compositor`, `wl_shm`, `wl_seat` (keyboard with an xkb keymap passed as an fd, pointer), `xdg_wm_base`, `wl_output`, and `wl_data_device` for the clipboard.

**Cost.** It is an epic of about the same size as this one:
- the protocol and an object generator;
- fd passing and shm (one `Sys` op, Linux only);
- a nested compositor on `st-display`;
- xdg-shell window management reusing `WmFrame`, `Tile` and the shortcuts;
- XWayland for X clients, which then needs this X11 manager to manage them (as other compositors do: an X window manager inside the compositor).

The hard limits are compositing speed in Smalltalk (point 2) and the lack of GPU buffers (dmabuf needs EGL/GBM, out of reach without FFI). **Conclusion**: not now. Wayland sessions run X applications through XWayland, but that cannot host this manager, which needs a real X server. The cheapest Wayland path for the desktop is the display helper (GTK 4 runs on Wayland natively), which already works. A Smalltalk compositor is worth it only with zero-copy buffers and a faster blit than the `Form` primitives give today.

### Study: bare metal

**What exists** (`docs/os.md`):
- the Monolithe desktop full screen on the frame buffer (`FramebufferDisplay`, a `DisplaySimulator` in the VM);
- PS/2 keyboard and mouse decoded in Smalltalk;
- an e1000 card with TCP/IP;
- no Unix process, hence no native application to manage.

**What applies.**

1. **There is nothing to manage locally.** Every window is a Smalltalk view, and the desktop is already their window manager. The manager's ideas run there already, because they come from the desktop: `Tile`, the frames' `PixelLook` decorations, the shortcuts. What the manager adds (ICCCM, EWMH, reparenting) only makes sense with foreign applications.
2. **X over the network works.** The library speaks TCP (`host:N`, port 6000 + N) with MIT-MAGIC-COOKIE-1, and nothing in it is host-specific. A bare-metal machine can therefore:
   - show its desktop on another machine's X server (`Desktop openX11: 'host:0' panel: false`), a "Smalltalk terminal" with no local screen;
   - manage another machine's X display (`WindowManager on: (X11Connection openDisplay: 'host:0')`), which turns that machine into an X terminal whose windows are managed by the bare-metal Smalltalk.

   Neither was run here: bare metal needs QEMU, and the kernel's TCP stack has not been tried with an X server. The cost is the X traffic. A full-screen `PutImage` of 1920 × 1080 is 8 MB, at least 0.7 s on a 100 Mbit/s link and about 70 ms on 1 Gbit/s, so a remote desktop must send damage only, which `X11Display` does.
3. **An X server written in Smalltalk on bare metal**, so that foreign X applications run against it, makes no sense without the applications. Bare metal runs no foreign code. The simulated server (`88-x11server.st`) is in fact a small X server, enough for this manager and its tests. Pointed at the frame buffer, it would be one, but no client could connect except over TCP from another machine.
4. `BareMetalPlatform x11DisplayName` is nil, so `st wm` and `--gui=x11` say there is no display. Using a remote display takes an explicit `--display host:0`.

**Conclusion**: on bare metal the desktop stays the window manager. The useful reach of this epic there is the X11 library over TCP, which is the remote display and the remote management of an X terminal, and it needs no new code. The follow-up is to try it under QEMU with an X server on the host (`-netdev user` with a forward to the host's X port), with xauth.

### Proposed follow-ups

See the final list in the epic's report:
- multi-monitor (RandR);
- clipboard and drag and drop with X selections and XDND;
- `_NET_WM_SYNC_REQUEST`;
- native icons in the Dock;
- Smalltalk system windows as X windows (`X11Display` protocol version 7);
- launching native programs from the launcher;
- `NativePlatform` choosing `X11Display` when `st-display` is absent;
- the kill policy through XRes;
- the `x11` and `wm` fuzz targets in the weekly campaign;
- X over TCP from bare metal under QEMU.

## Flaky `wmhostile` test: a map raced a destroy on another connection (2026-12-31)

`WmHostileTest>>testWindowsPerClientAndInAll` failed with "key not found" on `wm clients at: b3`
after an unrelated kernel change (PR #634), every time on that branch and never on master.

- **Cause**: the test destroyed `a1` (first connection) and mapped `b3` (second connection) before
  one `settle`. The simulated server serves each connection in its own process, in no fixed order
  across connections, as a real X server may. When the MapRequest of `b3` reached the manager
  before the DestroyNotify of `a1`, the manager still had five clients and refused `b3`, which by
  design stays unmapped (refused once, noted once). Then `a1` went, leaving four clients and no `b3`.
  The order only depended on where the time slices fell, so any change in instruction counts could
  flip it.
- **Fix (test only)**: settle after the destroy, then map `b3`. This is what the test means by "room
  again once one goes". The manager's behaviour is the intended one.
- **Check**: with the old test the branch failed 6 times out of 6. A probe in the test showed
  clients `a2 a3 b1 b2` and no `b3`. With the fix, the branch passes 4 times out of 4 and master
  passes too.
