"xdg-shell in the Wayland compositor (epic #616, step 5; st/kernel/95-wlshell.st, 95-wmpolicy.st):
 configure and acknowledge sequences, mapping in cascade, focus as the activated state, a buffer
 before the first acknowledge and an unknown serial (protocol errors), window geometry that clips
 client shadows, maximize, fullscreen and restore, tiling of two windows by checksum, workspaces,
 a transient over its parent, popups placed and kept on the output (flip, slide, resize), a ping
 not answered marks the client as not responding."
TestCase subclass: WlShellTest [
  | output server clients |
  setUp [ clients := OrderedCollection new ]
  tearDown [ clients do: [:c | c close]. server isNil ifFalse: [server stop] ]
  serve: aName [
    output := WlHeadlessOutput width: 200 height: 120.
    server := WlServer listenOn: '/tmp/' , aName output: output.
    server beManual; background: 16r101010; start.
    ^server
  ]
  client [ | c | c := WlTestClient connect: server path. clients add: c. c bindAll: #('wl_compositor' 'wl_shm' 'xdg_wm_base'). c roundtrip. ^c ]
  compose [ server lock critical: [server composeFrame] ]
  shell [ ^server shell ]
  "a toplevel of w × h in one colour, configured, acknowledged and mapped: {surface. xdg_surface. toplevel}"
  window: c width: w height: h color: color title: t [
    | s xt |
    s := c surface.
    xt := c toplevel: s title: t.
    c commit: s; roundtrip.
    c attach: (c buffer: w height: h color: color) to: s; damageAll: s; commit: s; roundtrip.
    ^{s} , xt
  ]
  "the last xdg_toplevel.configure of a toplevel: {width. height. states}"
  lastConfigureOf: aToplevel on: c [
    | m |
    m := (c eventsNamed: 'configure' on: aToplevel) last.
    ^{m arg: 1. m arg: 2. ((1 to: (m arg: 3) size // 4) collect: [:i | ((m arg: 3) at: i - 1 * 4 + 1) value]) asArray}
  ]
  "a new buffer of the size last asked, committed after acknowledging"
  answer: win on: c color: color [
    | cf |
    cf := self lastConfigureOf: (win at: 3) on: c.
    c attach: (c buffer: cf first height: (cf at: 2) color: color) to: win first; damageAll: win first; commit: win first; roundtrip
  ]
  windowOf: win [ ^self shell windows detect: [:w | w toplevel id = (win at: 3)] ]
  assertIncrementalIsFull [ self compose. (self expect: output form bits = server fullComposition bits) to beTrue ]
  testConfigureAcknowledgeAndMap [
    | c win w cf |
    self serve: 'wls-map'.
    c := self client.
    win := self window: c width: 40 height: 30 color: 16rCC2211 title: 'one'.
    (self expect: c acks size) to equal: 2.
    w := self windowOf: win.
    (self expect: w isMapped) to beTrue.
    (self expect: {w x. w y}) to equal: #(44 44).
    (self expect: w title) to equal: 'one'.
    cf := self lastConfigureOf: (win at: 3) on: c.
    (self expect: cf) to equal: #(0 0 #(4)).
    (self expect: ((c eventsNamed: 'wm_capabilities') first arg: 1) size) to equal: 12.
    self compose.
    (self expect: (output form pixelAtX: 44 y: 44)) to equal: 16rCC2211.
    (self expect: (output form pixelAtX: 43 y: 44)) to equal: 16r101010.
    self assertIncrementalIsFull.
    "a second window takes the focus: the first loses its activated state"
    self window: c width: 20 height: 20 color: 16r1133CC title: 'two'.
    (self expect: (self lastConfigureOf: (win at: 3) on: c)) to equal: #(0 0 #()).
    (self expect: self shell focused title) to equal: 'two'.
    self compose.
    (self expect: (output form pixelAtX: 68 y: 68)) to equal: 16r1133CC
  ]
  testBufferBeforeTheFirstAcknowledgeIsAnError [
    | c s xt |
    self serve: 'wls-noack'.
    c := self client.
    c noAutoAck.
    s := c surface.
    xt := c toplevel: s title: 'x'.
    c commit: s; roundtrip.
    (self expect: (c configureOf: xt first) notNil) to beTrue.
    c attach: (c buffer: 8 height: 8 color: 0) to: s; commit: s; roundtrip.
    (self expect: c error) to equal: {xt first. 3. 'wayland: buffer committed before the first configure'}
  ]
  testUnknownSerialIsAnError [
    | c s xt |
    self serve: 'wls-serial'.
    c := self client.
    s := c surface.
    xt := c toplevel: s title: 'x'.
    c send: 'ack_configure' to: xt first args: #(999).
    c roundtrip.
    (self expect: c error) to equal: {xt first. 4. 'wayland: unknown configure serial 999'}
  ]
  "client shadows outside the window geometry are not shown"
  testWindowGeometryClips [
    | c s xt w |
    self serve: 'wls-geometry'.
    c := self client.
    s := c surface.
    xt := c toplevel: s title: 'g'.
    c send: 'set_window_geometry' to: xt first args: #(4 4 32 22).
    c commit: s; roundtrip.
    c attach: (c buffer: 40 height: 30 color: 16r22AA22) to: s; damageAll: s; commit: s; roundtrip.
    w := self shell windows first.
    (self expect: {w width. w height}) to equal: #(32 22).
    (self expect: w view bounds) to equal: (Rect x: 44 y: 44 width: 32 height: 22).
    self compose.
    (self expect: (output form pixelAtX: 75 y: 65)) to equal: 16r22AA22.
    (self expect: (output form pixelAtX: 76 y: 65)) to equal: 16r101010.
    c send: 'set_window_geometry' to: xt first args: #(0 0 0 5).
    c roundtrip.
    (self expect: c error) to equal: {xt first. 5. 'wayland: window geometry size'}
  ]
  testMaximizeFullscreenAndRestore [
    | c win w |
    self serve: 'wls-max'.
    c := self client.
    win := self window: c width: 40 height: 30 color: 16rCC2211 title: 'm'.
    w := self windowOf: win.
    c send: 'set_maximized' to: (win at: 3) args: #().
    c roundtrip.
    (self expect: (self lastConfigureOf: (win at: 3) on: c)) to equal: #(200 120 #(1 4)).
    self answer: win on: c color: 16rCC2211.
    (self expect: {w x. w y. w width. w height}) to equal: #(0 0 200 120).
    self assertIncrementalIsFull.
    c send: 'unset_maximized' to: (win at: 3) args: #().
    c roundtrip.
    (self expect: (self lastConfigureOf: (win at: 3) on: c)) to equal: #(40 30 #(4)).
    self answer: win on: c color: 16rCC2211.
    (self expect: {w x. w y. w width. w height}) to equal: #(44 44 40 30).
    c send: 'set_fullscreen' to: (win at: 3) args: #(0).
    c roundtrip.
    (self expect: (self lastConfigureOf: (win at: 3) on: c)) to equal: #(200 120 #(2 4)).
    (self expect: w layerRank) to equal: 3.
    self answer: win on: c color: 16rCC2211.
    self assertIncrementalIsFull
  ]
  "two windows in tiling, each its half of the output (by checksum)"
  testTilingLayout [
    | c a b wa wb sum |
    self serve: 'wls-tile'.
    c := self client.
    a := self window: c width: 40 height: 30 color: 16rCC2211 title: 'a'.
    b := self window: c width: 40 height: 30 color: 16r1133CC title: 'b'.
    server lock critical: [self shell toggleTiling].
    c roundtrip.
    wa := self lastConfigureOf: (a at: 3) on: c. wb := self lastConfigureOf: (b at: 3) on: c.
    "the output is not twice as wide as high: the split is vertical"
    (self expect: {wa first. wa at: 2. wb first. wb at: 2}) to equal: #(200 60 200 60).
    self answer: a on: c color: 16rCC2211.
    self answer: b on: c color: 16r1133CC.
    self compose.
    (self expect: (output form pixelAtX: 10 y: 10)) to equal: 16rCC2211.
    (self expect: (output form pixelAtX: 150 y: 100)) to equal: 16r1133CC.
    sum := output checksum.
    self assertIncrementalIsFull.
    (self expect: sum) to equal: (DisplaySimulator checksumOf: server fullComposition).
    "back to floating: their sizes before tiling"
    server lock critical: [self shell toggleTiling].
    c roundtrip.
    (self expect: (self lastConfigureOf: (a at: 3) on: c) first) to equal: 40
  ]
  testWorkspacesHideWindows [
    | c a w |
    self serve: 'wls-desk'.
    c := self client.
    a := self window: c width: 20 height: 20 color: 16rCC2211 title: 'a'.
    w := self windowOf: a.
    server lock critical: [self shell switchTo: 1].
    (self expect: (server stack includes: w view)) to beFalse.
    self assertIncrementalIsFull.
    (self expect: (output form pixelAtX: 44 y: 44)) to equal: 16r101010.
    server lock critical: [self shell switchTo: 0].
    (self expect: (server stack includes: w view)) to beTrue.
    self assertIncrementalIsFull
  ]
  testTransientIsCentredOverItsParent [
    | c p d wp wd |
    self serve: 'wls-transient'.
    c := self client.
    p := self window: c width: 80 height: 60 color: 16rCC2211 title: 'parent'.
    wp := self windowOf: p.
    d := c surface.
    d := {d} , (c toplevel: d title: 'dialog').
    c send: 'set_parent' to: (d at: 3) args: {p at: 3}.
    c commit: d first; roundtrip.
    c attach: (c buffer: 20 height: 10 color: 16r1133CC) to: d first; damageAll: d first; commit: d first; roundtrip.
    wd := self windowOf: d.
    (self expect: {wd x. wd y}) to equal: {wp x + 30. wp y + 25}.
    (self expect: wd isTileable) to beFalse.
    "raising the parent keeps the transient above it"
    server lock critical: [self shell focus: wp].
    (self expect: self shell policy stacking last) to beIdenticalTo: wd
  ]
  testPlacementOfPopups [
    | area p |
    area := Rect x: 0 y: 0 width: 200 height: 120.
    "anchor bottom right of a 10 × 10 rectangle at (20, 20), gravity bottom right: below and to the right"
    p := {30. 20. Rect x: 20 y: 20 width: 10 height: 10. 8. 8. 0. 0. 0}.
    (self expect: (WlPlacement place: p parentX: 0 y: 0 in: area)) to equal: (Rect x: 30 y: 30 width: 30 height: 20).
    "near the right edge: flipped to the left (flip_x)"
    (self expect: (WlPlacement place: (p copy at: 6 put: 4; yourself) parentX: 160 y: 0 in: area)) to equal: (Rect x: -10 y: 30 width: 30 height: 20).
    "slid back inside (slide_x)"
    (self expect: (WlPlacement place: (p copy at: 6 put: 1; yourself) parentX: 160 y: 0 in: area)) to equal: (Rect x: 10 y: 30 width: 30 height: 20).
    "near the bottom: flipped up (flip_y)"
    (self expect: (WlPlacement place: (p copy at: 6 put: 8; yourself) parentX: 0 y: 80 in: area)) to equal: (Rect x: 30 y: 0 width: 30 height: 20).
    "too wide: resized (resize_x)"
    (self expect: (WlPlacement place: (p copy at: 1 put: 300; at: 6 put: 16; yourself) parentX: 0 y: 0 in: area)) to equal: (Rect x: 30 y: 30 width: 170 height: 20).
    "no adjustment allowed: left where it is"
    (self expect: (WlPlacement place: p parentX: 160 y: 0 in: area)) to equal: (Rect x: 30 y: 30 width: 30 height: 20).
    "centre anchor and gravity, an offset"
    (self expect: (WlPlacement place: {10. 10. Rect x: 0 y: 0 width: 20 height: 20. 0. 0. 0. 3. -2} parentX: 0 y: 0 in: area)) to equal: (Rect x: 8 y: 3 width: 10 height: 10)
  ]
  testPopupIsShownAboveAndDismissed [
    | c win pos ps pxs pop |
    self serve: 'wls-popup'.
    c := self client.
    win := self window: c width: 60 height: 40 color: 16rCC2211 title: 'menu'.
    pos := c send: 'create_positioner' to: (c at: 'xdg_wm_base') new: 'xdg_positioner' args: #(#new).
    c send: 'set_size' to: pos args: #(30 20).
    c send: 'set_anchor_rect' to: pos args: #(0 0 10 10).
    c send: 'set_anchor' to: pos args: #(8).
    c send: 'set_gravity' to: pos args: #(8).
    ps := c surface.
    pxs := c send: 'get_xdg_surface' to: (c at: 'xdg_wm_base') new: 'xdg_surface' args: {#new. ps}.
    pop := c send: 'get_popup' to: pxs new: 'xdg_popup' args: {#new. win at: 2. pos}.
    c commit: ps; roundtrip.
    (self expect: (c eventsNamed: 'configure' on: pop) last args) to equal: #(10 10 30 20).
    c attach: (c buffer: 30 height: 20 color: 16r22AA22) to: ps; damageAll: ps; commit: ps; roundtrip.
    self compose.
    (self expect: (output form pixelAtX: 54 y: 54)) to equal: 16r22AA22.
    self assertIncrementalIsFull.
    server lock critical: [self shell popups first dismiss].
    c roundtrip.
    (self expect: (c eventsNamed: 'popup_done' on: pop) size) to equal: 1.
    self assertIncrementalIsFull.
    (self expect: (output form pixelAtX: 54 y: 54)) to equal: 16rCC2211.
    "a popup without a parent"
    c send: 'get_popup' to: (c send: 'get_xdg_surface' to: (c at: 'xdg_wm_base') new: 'xdg_surface' args: {#new. c surface}) new: 'xdg_popup' args: {#new. 0. pos}.
    c roundtrip.
    (self expect: (c error at: 2)) to equal: 3
  ]
  testPingNotAnsweredMarksTheClient [
    | c win w |
    self serve: 'wls-ping'.
    c := self client.
    c ignorePing.
    win := self window: c width: 20 height: 20 color: 16rCC2211 title: 'hung'.
    w := self windowOf: win.
    (self expect: (c eventsNamed: 'ping') size) to equal: 1.
    server lock critical: [self shell checkPingsAt: Delay millisecondClock].
    (self expect: w isUnresponsive) to beFalse.
    server lock critical: [self shell checkPingsAt: Delay millisecondClock + WmPolicy pingMs].
    (self expect: w isUnresponsive) to beTrue.
    (self expect: w shownTitle) to equal: 'hung (not responding)'.
    "the answer comes late: responding again"
    c send: 'pong' to: (c at: 'xdg_wm_base') args: {(c eventsNamed: 'ping') first arg: 1}.
    c roundtrip.
    (self expect: w isUnresponsive) to beFalse
  ]
]
