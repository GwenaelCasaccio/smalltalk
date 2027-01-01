# Window manager (X11)

A window manager written in Smalltalk, for native X applications (epic #560). It speaks the X11 protocol from Smalltalk over a plain socket: no primitive, no `Sys` op. Decisions, measurements and the work log are in [journal/wm.md](journal/wm.md).

What it gives:
- a session of native X applications (xterm, GTK, Qt, Firefox…) framed like the Smalltalk desktop's windows: Monolithe title tabs, resize bars, themes;
- ICCCM and EWMH;
- moves, resizes and keyboard shortcuts;
- workspaces and the desktop's tiling;
- the Smalltalk desktop itself as an X client, whose menu bar and Dock serve as the panel for the native windows;
- bounds against hostile clients.

It runs wherever `st` reaches an X server: `st wm` for a session, Xephyr or Xvfb for development. On the web page and on bare metal there is no X server ([Elsewhere](#elsewhere-wayland-bare-metal-the-web)).

| File | What |
|---|---|
| `st/kernel/88-x11.st` | X11 client library: connection, requests, events, properties, keyboard, images |
| `st/kernel/88-x11server.st` | simulated X server, scriptable test client, transcripts |
| `st/kernel/95-wm.st` | the manager: ICCCM, frames, focus, limits against hostile clients |
| `st/kernel/95-wmframe.st` | frame styles and frames (the desktop's `PixelLook` decorations) |
| `st/kernel/95-wmmove.st`, `95-wmpopup.st` | moving, resizing, shortcuts, switcher and window menu |
| `st/kernel/95-wmnet.st` | EWMH |
| `st/kernel/95-wmtile.st` | workspaces and tiling |
| `st/kernel/95-wmdisplay.st`, `95-wmpanel.st` | the desktop as an X client (`X11Display`), the panel (`X11Panel`) |
| `tests/sunit/x11*.st`, `wm*.st`, `tests/x11/` | tests on the simulator, and on a real Xvfb |

## Running it

```sh
st wm                       # manages $DISPLAY (WmError, printed, if another manager runs)
st wm --replace             # asks the running manager to leave (ICCCM WM_S0 selection)
st wm --display :2          # another display
st wm --desktop             # also the Smalltalk desktop as the session's panel
```

`st wm` prints the manager's log as it grows (malformed properties, errors per event). In `~/.xinitrc`: `exec st wm --desktop`.

For development, a nested server keeps your session untouched:

```sh
Xephyr :2 -screen 1280x800 &
DISPLAY=:2 st wm --desktop &
DISPLAY=:2 xterm &
```

Without Xephyr, an Xvfb in a container whose socket directory is mounted works the same (`tests/x11/run.sh` does that with `X11_DOCKER_IMAGE`).

**Tests against a real server**: `tests/x11/run.sh` starts Xvfb on a free display, `st wm`, an xterm and an xeyes, then `tests/x11/check.st` as one more X client checks the client list, frames and extents, focus, the title band's pixels (checksum against the frame the manager paints, so independent of the server's fonts), a dock's strut, workspaces, and a client that never answers pings (shown as not responding when closed). About 40 s; CI runs it in the `ffi` job. `X11_DOCKER_IMAGE=image` runs the server and clients in a container (an image with Xvfb, xterm, xeyes, xprop); `X11_RECORD=1` also re-records `tests/x11/demo.xrec`; on failure it prints the manager's log and `xprop` of the root and the managed windows.

## The window manager

`st/kernel/95-wm.st`:

```smalltalk
wm := WindowManager on: (X11Connection openDisplay: ':1').
wm start.                    "takes the screen (WmError if another manager has it), adopts the mapped windows"
wm startReplacing.           "asks the current manager to leave first"
wm clients.                  "WmClient by client window: title, wmClass, hints, sizeHints, state…"
wm close: (wm clientOf: w).  "#deleted (WM_DELETE_WINDOW), #killed (KillClient, if confirmKill: agrees), #kept"
wm log.                      "what went wrong, per event"
wm stop.                     "every client back on the root where it asked to be"
```

What it follows (ICCCM): the manager selection `WM_S<n>` and `MANAGER`; `WM_NAME`/`_NET_WM_NAME`, `WM_CLASS`, `WM_HINTS` (input, initial state), `WM_NORMAL_HINTS` (minimum, maximum, increments, base, aspect, gravity), `WM_TRANSIENT_FOR`, `WM_PROTOCOLS` (`WM_DELETE_WINDOW`, `WM_TAKE_FOCUS`), `WM_STATE`, `WM_CHANGE_STATE`, withdrawal by unmap or synthetic `UnmapNotify`, the synthetic `ConfigureNotify`. Click to focus; a click on an unfocused window focuses and raises it and still reaches the application.

Frames (`st/kernel/95-wmframe.st`) are the desktop's window frames: the title tab of the Monolithe theme with its close, minimize and zoom boxes on the active window, 1-pixel sides, NeXT's resize bar, painted by the same `PixelLook` decorations as the desktop into the frame's bands (`WmFrame`: the title band, the resize bar and a side strip; the interior is the frame window's background) and sent with `PutImage`; only what changed is sent, and an `Expose` is answered from the bands. `wm style: (WmFrameStyle theme: (MonolitheTheme settings: (UiSettings new variant: #nuit; yourself)))` changes the theme or scale of every frame.

Trying it without touching your session: start an Xvfb (`Xvfb :9 -screen 0 800x600x24`, here in a container whose socket directory is mounted), run `xterm` and `xeyes` on it, then from `st`:

```smalltalk
wm := WindowManager on: (X11Connection openUnix: 'DIR/X9'). wm start.
```

Moving and resizing: drag the title tab to move a window (it snaps to the screen edges and to the other windows), drag the resize bar to resize it (its corners resize the width too; the title shows the size while resizing, in characters for a terminal), or a side to change the width only; Escape cancels. A double click on the title zooms and back. A right click on the title opens the window menu (Move, Resize, Hide, Zoom, Always on top, Below others, Close): an entry is chosen by its first letter, the arrows and Return, or the pointer.

| Shortcut | Action |
|---|---|
| Alt-Tab, Alt-Shift-Tab | switcher: windows by most recent focus; Tab moves on, letting go of Alt switches, Escape cancels |
| Alt-F4 | close |
| Alt-F7, Alt-F8 | move, resize with the arrows (Ctrl: one pixel; a terminal by characters); Return keeps, Escape goes back |
| Alt-F9 | minimize |
| Alt-F10 | zoom |
| Alt-Space | window menu of the focused window |
| Ctrl-Alt-Left, Ctrl-Alt-Right | previous, next workspace |
| Ctrl-Alt-Shift-Left, Ctrl-Alt-Shift-Right | send the focused window to the previous, next workspace |
| Super-T | tiling on or off for this workspace |
| Super-R | turn the split around the focused window |
| Super-arrows | focus the nearest window in that direction |

## Workspaces and tiling

Four workspaces by default (EWMH: pagers such as `wmctrl -s 2` switch, `wmctrl -r :ACTIVE: -t 1` moves a window; up to 16). Each workspace floats its windows or tiles them with the desktop's own split tree (`Tile`): a new window splits the most recently focused one along its longer side; dialogs, transients, fixed-size, fullscreen, maximized and sticky windows float above. A terminal's character increments leave a small gap instead of a half character. The layout is kept on the root window, so restarting the manager (`--replace`, or after a crash) finds its workspaces and tiles again.

## The desktop as an X client and panel

`st --gui=x11` runs the Monolithe desktop directly on `$DISPLAY`, without `st-display`: `X11Display` (`st/kernel/95-wmdisplay.st`) plays the display helper's protocol over X (version 1: windows being dragged are drawn by the desktop itself; no system windows). The desktop window covers the screen as the session's desktop window (`_NET_WM_WINDOW_TYPE_DESKTOP`), under every frame; its menu bar and Dock are reserved by a strut, so maximized windows and the work area leave them free. The Dock also shows the native windows (`X11Panel`, `st/kernel/95-wmpanel.st`, an EWMH pager): a click brings one forward (and restores it when minimized), a right click offers Minimize and Close; a `!` badge marks a window that asks for attention; the Window menu has a submenu "X11 applications". It works with this manager or any EWMH one.

```smalltalk
Desktop openX11.                         "the desktop on $DISPLAY, as the panel"
Desktop openX11: ':1' panel: false.      "in an ordinary window"
```


### EWMH (`st/kernel/95-wmnet.st`)

| Supported | How |
|---|---|
| `_NET_SUPPORTED`, `_NET_SUPPORTING_WM_CHECK` | the manager's window, named `Smalltalk` |
| `_NET_CLIENT_LIST`, `_NET_CLIENT_LIST_STACKING`, `_NET_ACTIVE_WINDOW` | kept up to date (`wmctrl -l`, `xprop -root`) |
| `_NET_WORKAREA`, `_NET_WM_STRUT(_PARTIAL)` | the screen less the docks' struts (at most a quarter per side) |
| `_NET_WM_WINDOW_TYPE` | dock and desktop: not framed; splash, notification: no decoration; dialog, utility, toolbar: framed |
| `_NET_WM_STATE` | fullscreen, maximized (the zoom box), hidden, above/below (layers), demands attention, modal, skip taskbar/pager, sticky |
| `_NET_FRAME_EXTENTS`, `_NET_REQUEST_FRAME_EXTENTS` | yes |
| `_NET_WM_NAME`, `_NET_WM_VISIBLE_NAME` | UTF-8 titles; the visible name while not responding |
| `_NET_WM_PID`, `WM_CLIENT_MACHINE`, `_NET_WM_PING` | a client silent for `Desktop unresponsiveMicros` is "not responding"; closing it kills it once confirmed (`confirmKill:`): `KillClient`, and the pid under the conditions of [the threat model](#hostile-clients-threat-model) |
| `_NET_WM_USER_TIME` | focus stealing prevention: a late or 0-time window demands attention instead |
| `_NET_WM_ICON` | bounded (256 KB, 1024 px), scaled to the title height |
| `_MOTIF_WM_HINTS` | no decorations (GTK header bars) |
| messages | `_NET_ACTIVE_WINDOW`, `_NET_CLOSE_WINDOW`, `_NET_WM_STATE`, `_NET_MOVERESIZE_WINDOW`, `_NET_WM_MOVERESIZE` (client-side decorations), `_NET_RESTACK_WINDOW` |

Malformed properties are ignored for that window and logged once (`wm log`).

Caps Lock and Num Lock do not matter. Settings: `wm raiseOnClick: false` (a click in a window focuses it without raising it; its title still raises), `wm setLayer: #above of: client` (`#above`, `#normal`, `#below`: a window never goes above one of a higher layer).

## Hostile clients: threat model

**What X11 gives the manager.** Any X client can read and change any window: map, unmap, move, restack or destroy another client's windows, read its properties, send it synthetic events, grab the keyboard. The core protocol has no isolation between clients, and the manager cannot add any (that needs the server's X Security extension or Wayland). So the manager does not try to protect one client from another. It protects **itself and the user's control of the screen**:

- its state stays consistent;
- its memory and work per request stay bounded;
- it never treats its own windows as clients;
- an error is kept to the event that caused it;
- a client cannot use the manager to reach further than the client could reach by itself (for example, have the manager kill a process).

**Inputs it does not trust**: every property a client writes (titles, hints, types, states, struts, icons, Motif hints, pids, machine names, the layout on the root), every client message (to the root, about any window), every configure and map request, the order and timing of all of these, and the client's connection going away at any point. The server's own messages are bounded by the X11 library (`X11Connection maxReplyBytes`; fuzz target `x11`).

**Limits** (class methods of `WindowManager`, so a subclass can lower them, as `tests/sunit/wmhostile.st` does):

| Limit | Default | Beyond it |
|---|---|---|
| `maxPropertyBytes` | 4096 | a title or hint is read up to there |
| `maxIconBytes`, `maxIconSide` | 256 KB, 1024 | the icon is ignored, noted once |
| `WmFrameStyle maxTitleBytes` | 400 | the title is cut with an ellipsis |
| `maxClientWidth`, `maxClientHeight` | 4 screens, at most 16384 | the window is made smaller (`constrain:width:height:`, for every size request, hints included) |
| `maxPosition` | ±16000 | the frame is kept there (X coordinates are 16-bit) |
| `maxClients` | 512 managed windows | a new one is not mapped (noted once per client) |
| `maxWindowsPerOwner` | 64 per X client (resource-id base) | the same |
| `maxDocks` | 16 | the dock is not mapped |
| `messageBudget` | 200 client messages and configure requests per window per second | the rest of that second is ignored, noted once |
| `repaintEvery` | 64 events | title and icon changes are read when the queue is empty, or after that many events: a thousand title changes cost one read |
| `maxWorkspaces`, `WmLayout` bounds | 16; 4096 cardinals, depth 16, 64 children | as asked, within the bounds; a malformed layout is ignored |
| log | 200 lines | the oldest go; a malformed property is noted once per window |

**Memory.** A frame keeps only the pixels that can be seen around its client: the title band, the resize bar, and an ink strip of 64 rows reused for the sides (`WmFrame>>pixelBytes`). So its cost is proportional to the frame's width, never to its area: a 16384 × 16384 window costs about 2 MB instead of 1 GB. The interior is the frame window's background, under the client.

**The manager's own windows** (frames, popups, the selection owner) are recognised by their resource-id base. A `MapWindow` or `ConfigureWindow` that another client sends for one of them is ignored. Without this, the manager would frame its own frame, or let a client resize it.

**Races.** A client may destroy its window at any moment, including before its `MapRequest` is handled. The manager then manages nothing and notes nothing. Errors about windows that are gone are dropped. A real `UnmapNotify` counts only when the client's current frame reports it. An earlier frame's report (the manager giving the window back while the client maps it again) is stale and is ignored.

**Killing.** Closing a client that does not offer `WM_DELETE_WINDOW`, or that does not answer pings, asks before `KillClient` (`confirmKill:`). `_NET_WM_PID` is written by the client, so the process is also killed (`kill -KILL`) only when all of these hold (`pidToKill:`):
- the client is on this host (`WM_CLIENT_MACHINE`);
- it does not answer pings, which is what EWMH gives the pid for;
- the pid is above 1;
- no window of another X client claims the same pid.

A client could still name a process of the same user that has no windows. The confirmation names the window, so killing stays the user's decision.

**Residual risks**, outside what a window manager can fix on X11:
- the clients' direct access to each other (keyloggers, synthetic input, screen reading);
- a client that floods the server itself;
- root messages that are not about a window (a pager switching workspaces in a loop);
- a client that keeps its own window off-screen. Alt-Tab and Alt-F7 still reach it.

**Tests and fuzzing.** `tests/sunit/wmhostile.st` checks each limit, the bounded geometry and frame memory, the manager's own windows, messages about windows that are not clients, the races above and the kill policy. The fuzz target `wm` (`./fuzz/run.sh wm`, `cargo test --release --features fuzz --test fuzz wm_smoke`) plays a stream of client actions from three connections on the simulated server. It covers windows of any size, every property with arbitrary values, configure requests, root messages about any window, connections closed and reopened, shortcuts, held keys and clicks. After each input it checks that:
- the manager still runs;
- every mapped window of its own is a client's frame or its popup;
- every client sits in its frame;
- the log holds only expected notes. Its guard keeps any error to the event, so a `doesNotUnderstand` would show only there.

## Elsewhere: Wayland, bare metal, the web

- **Wayland**: epic #616 built a Smalltalk Wayland compositor; see [wayland.md](wayland.md). Its window rules come from `WmPolicy` (`95-wmpolicy.st`), shared with this manager: the stacking by layers, the cascade and the placement kept on the screen, the ping delay and the "(not responding)" title, the workspaces and tiling. Its frames are this manager's `WmFrame`, and its Xwayland window manager (`WlXwm`) is a `WindowManager`. It runs nested in a window of a Wayland session such as GNOME (`st wayland`), with real Wayland and X applications, and with the Smalltalk desktop as its desktop (`st wayland --desktop`). Running it as the session on a Linux console (DRM/KMS, libinput, logind) is designed but not built. The study made before the epic is in [journal/wm.md](journal/wm.md#step-11-559-the-guide-and-two-studies-2026-12-30).
- **Bare metal** (`docs/os.md`): there are no native applications, so the desktop itself manages the Smalltalk windows. The X11 library works over TCP: from a bare-metal machine with a network card, `X11Connection openDisplay: 'host:0'` reaches the X server of another machine, so `Desktop openX11: 'host:0' panel: false` shows the desktop there, and `WindowManager on: …` could manage that display. `Platform current x11DisplayName` is nil there, so nothing starts by itself.
- **The web page**: no X server and no sockets to one; `X11Connection open` answers that there is none.

## Limitations

- One screen: no RandR or Xinerama (a multi-monitor setup is one large screen, struts included); no XRandR events.
- No clipboard or drag and drop between native windows and the Smalltalk desktop (X selections, XDND).
- No `_NET_WM_SYNC_REQUEST`: a resize can show a frame ahead of its client.
- Native window icons are scaled into the title, not shown in the Dock.
- Smalltalk system windows (tool windows of the desktop) stay inside the desktop window; `X11Display` speaks protocol version 1.
- The pid of a client is its own word (no XRes), hence the conservative kill policy.
- Only MIT-MAGIC-COOKIE-1 authentication; TrueColor depth 24 screens.

## The X11 protocol from Smalltalk

`st/kernel/88-x11.st` is an X client library:

```smalltalk
c := X11Connection open.                         "DISPLAY and XAUTHORITY of the platform"
c := X11Connection openDisplay: ':1'.
c := X11Connection openUnix: '/tmp/.X11-unix/X1'.
c screen.                                        "root, size, depth, visuals"
c internAtom: 'WM_PROTOCOLS'.                    "a round trip, cached in c atoms"
c internAtoms: #('WM_STATE' '_NET_WM_NAME').     "pipelined"
(c queryTree: c root) children.
(c getProperty: w atom: 39 type: 0 maxBytes: 4096) textWithUtf8: (c internAtom: 'UTF8_STRING').
p := c getGeometryAsync: w.  …  p value.         "X11Pending: waits (5 s), raises the server's error"
c nextEvent.  c nextEventTimeoutMs: 100.  c pollEvent.
c close.
```

- Requests without a reply answer their sequence number; requests with a reply have a synchronous form (`queryTree:`) and an `…Async` form answering an `X11Pending`.
- Events, and errors of requests without a reply (type `#Error`), arrive in order in the connection's queue. Fields are read by name (`e window`, `e at: #valueMask`); `X11Event type: #ClientMessage fields: {…}` builds one (`sendEvent:to:mask:propagate:`, `sendClientMessage:to:data:`).
- Errors: `X11Error` only; protocol errors are `X11ProtocolError` (`X11BadWindow`, `X11BadAccess`, `X11BadMatch`…), a closed connection `X11ConnectionClosed` (raised in every waiting process), a late reply `X11Timeout`.
- Images: `putForm:rect:gc:on:x:y:` sends the B G R x bytes of a `Form` as ZPixmap, cut in bands under the server's maximum request (no BIG-REQUESTS). The screen must be TrueColor depth 24, 32 bits per pixel (`c setup supportsFormPixels: c screen`).
- Keyboard: `keycodesOf: keysym`, `keysymOf: keycode`, `modifierOf: keysym` (from `GetKeyboardMapping` and `GetModifierMapping`, cached until `refreshKeyboard`).
- Property decoders: `X11Property` (`textWithUtf8:`, `strings`, `cardinals`), `X11WmHints`, `X11SizeHints` (`constrainWidth:height:` applies ICCCM's minimum, maximum, base, increments and aspect).
- `DISPLAY` forms: `:N`, `unix:N`, `host:N` (TCP 6000 + N), `/path/socket:N`; `XAUTHORITY` or `~/.Xauthority`, `MIT-MAGIC-COOKIE-1` only. On the web page and on bare metal, `X11Connection open` answers that there is no X server.

Everything the server sends is untrusted: every length and count is bounded by what remains and by a limit (`X11Connection maxReplyBytes`, 64 MB), and the only error is `X11Error`. The fuzz target `x11` (`./fuzz/run.sh x11`) drives the setup, message stream, reply and property decoders and the Xauthority and transcript readers.

## Testing without a display

`st/kernel/88-x11server.st` has a simulated X server and a transcript replayer:

```smalltalk
srv := X11ServerSimulator listenOn: '/tmp/.X11-unix/X5' width: 320 height: 200.
c := X11Connection openUnix: srv path.
srv pointerX: 10 y: 20; press: 1; release: 1.    "synthetic input"
srv key: 16rFF09 mods: 8.                         "Alt-Tab"
srv checksum.                                     "FNV-1a of the composed screen, as DisplaySimulator checksumOf:"
srv close.
```

The simulator keeps the window tree (geometry, borders, map state, override-redirect, stacking, save-sets), properties, selections, per-client event masks, `SubstructureRedirect` (one client: `BadAccess` for a second), `MapRequest`/`ConfigureRequest` redirection, passive and active pointer grabs with `AllowEvents` replay, key grabs, the input focus and a keyboard of keysyms. `PutImage` writes into each window's `Form`; the screen composes mapped windows in stacking order over the root; `GetImage` reads it back. It serves one request at a time, like a real server. `X11TestClient` is a scriptable application (ICCCM properties, answers or ignores `WM_DELETE_WINDOW`).

Recorded sessions: `X11Connection openUnix: path recordTo: aStream` writes what is sent and received (the authorization is never recorded); `X11ReplayServer listenOn: path transcript: (X11Transcript fromBytes: …)` plays it to a client and stops at the first byte that differs. `tests/x11/demo.xrec` is `X11Demo reportOn:` recorded on Xvfb, replayed by `tests/sunit/x11server.st`. To record again (with an Xvfb, here in a container):

```sh
docker run -d --user $(id -u):$(id -g) -v $PWD/xsock:/tmp/.X11-unix IMAGE Xvfb :9 -screen 0 800x600x24 -nolisten tcp
X11_SOCKET=$PWD/xsock/X9 X11_RECORD=tests/x11/demo.xrec ./target/release/st tests/x11/record.st
```

The `x11*` and `wm*` suites see `tests/x11/*.xrec` under `/x11/` in their `MemFs`.

## Tests

```sh
SUNIT_VERBOSE=1 SUNIT_ONLY=x11 cargo test --release --test smalltalk smalltalk_suites -- --nocapture
SUNIT_VERBOSE=1 SUNIT_ONLY=wm cargo test --release --test smalltalk smalltalk_suites -- --nocapture
cargo test --release --features fuzz --test fuzz x11_smoke
cargo test --release --features fuzz --test fuzz wm_smoke
tests/x11/run.sh                                   # a real Xvfb, xterm and xeyes (see Running it)
```
