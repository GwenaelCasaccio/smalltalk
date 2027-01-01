"Xwayland under the compositor (epic #616, step 10; st/kernel/95-xwayland.st). Xwayland is played
 by two simulated peers: the simulated X server (X11ServerSimulator) with a test X application, and
 a Wayland test client on the Xwayland socket that makes the window's surface; the application sends
 WL_SURFACE_ID itself (the simulator cannot deliver an event as the server, hence
 acceptSentSurfaceIds). The X window becomes a framed window of the shell where the X window is
 moved; focus, maximize and close reach the X side; override-redirect windows show where X puts
 them; hostile surface ids and other Wayland clients are refused."
TestCase subclass: WlXwaylandTest [
  | xsrv out srv xw xwm conns clients |
  setUp [ conns := OrderedCollection new. clients := OrderedCollection new ]
  tearDown [
    clients do: [:c | c close].
    conns do: [:c | c close].
    xw isNil ifFalse: [xw stop].
    srv isNil ifFalse: [srv stop].
    xsrv isNil ifFalse: [xsrv close]
  ]
  serve: aName [
    xsrv := X11ServerSimulator listenOn: '/tmp/.X11-unix/' , aName width: 640 height: 480.
    out := WlHeadlessOutput width: 640 height: 480.
    srv := WlServer listenOn: '/tmp/' , aName output: out.
    srv beManual; background: 16r101010; start.
    xw := WlXwayland server: srv.
    xw listen.
    xwm := xw manage: (X11Connection openUnix: xsrv path).
    xwm acceptSentSurfaceIds
  ]
  "the Wayland side of Xwayland"
  xwaylandClient [ | c | c := WlTestClient connect: xw path. clients add: c. c bindAll: #('wl_compositor' 'wl_shm' 'wl_seat'). c roundtrip. ^c ]
  app: aTitle width: w height: h [ | a | a := X11TestClient on: (X11Connection openUnix: xsrv path). conns add: a connection. a createTitle: aTitle x: 0 y: 0 width: w height: h. a start. ^a ]
  "a surface of the Xwayland client with a buffer of the X window's size"
  surfaceOf: c width: w height: h color: color [ | s | s := c surface. c attach: (c buffer: w height: h color: color) to: s; damageAll: s; commit: s; roundtrip. ^s ]
  waitFor: aBlock [ | n | n := 0. [(srv lock critical: [aBlock value]) or: [n > 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. ^srv lock critical: [aBlock value] ]
  compose [ srv lock critical: [srv composeFrame] ]
  windowTitled: t [ ^srv shell windows detect: [:w | w title = t] ifNone: [nil] ]
  "an X application's window mapped and paired with its surface"
  showApp: t width: w height: h color: color client: c [
    | a s |
    a := self app: t width: w height: h.
    a map. a connection sync.
    self waitFor: [(xsrv window: a window) isMapped].
    s := self surfaceOf: c width: w height: h color: color.
    a sendRoot: 'WL_SURFACE_ID' window: a window data: {s}.
    a connection sync.
    self waitFor: [(self windowTitled: t) notNil and: [(self windowTitled: t) isMapped]].
    ^{a. s}
  ]
  testAnXWindowBecomesAFramedWindow [
    <timeout: 60000>
    | c p a k xw2 |
    self serve: 'wlx-map'.
    c := self xwaylandClient.
    p := self showApp: 'xterm-test' width: 120 height: 80 color: 16rCC2211 client: c.
    a := p first.
    k := self windowTitled: 'xterm-test'.
    (self expect: k notNil) to beTrue.
    (self expect: (k isKindOf: WlXWindow)) to beTrue.
    (self expect: k appId) to equal: 'Test'.
    (self expect: k hasFrame) to beTrue.
    (self expect: {k width. k height}) to equal: #(120 80).
    "mapped on the X side with WM_STATE normal, and moved where the compositor shows it"
    (self expect: (xsrv window: a window) isMapped) to beTrue.
    (self expect: (self waitFor: [(xsrv window: a window) x = k x and: [(xsrv window: a window) y = k y]])) to beTrue.
    self compose.
    (self expect: (out form pixelAtX: k x + 3 y: k y + 3)) to equal: 16rCC2211.
    (self expect: (out form pixelAtX: k x + 3 y: k y - 3)) not to equal: 16r101010.
    "the input focus follows the shell's"
    (self expect: (self waitFor: [xsrv focus = a window])) to beTrue.
    (self expect: (self waitFor: [srv seat keyFocus == (xw surfaceWithId: (p at: 2))])) to beTrue
  ]
  testFocusMaximizeTitleAndClose [
    <timeout: 60000>
    | c p1 p2 a1 a2 k1 k2 |
    self serve: 'wlx-focus'.
    c := self xwaylandClient.
    p1 := self showApp: 'one' width: 100 height: 60 color: 16r00AA00 client: c.
    p2 := self showApp: 'two' width: 100 height: 60 color: 16r0000AA client: c.
    a1 := p1 first. a2 := p2 first.
    k1 := self windowTitled: 'one'. k2 := self windowTitled: 'two'.
    (self expect: (self waitFor: [xsrv focus = a2 window])) to beTrue.
    srv lock critical: [srv shell focus: k1].
    (self expect: (self waitFor: [xsrv focus = a1 window])) to beTrue.
    "maximize: the X window is resized to the work area less the frame"
    srv lock critical: [srv shell maximize: k1].
    (self expect: (self waitFor: [(xsrv window: a1 window) width > 300])) to beTrue.
    "a title change reaches the frame"
    a1 title: 'one renamed'. a1 connection sync.
    (self expect: (self waitFor: [k1 title = 'one renamed'])) to beTrue.
    "close: WM_DELETE_WINDOW, the application destroys its window, the window goes"
    srv lock critical: [k1 close].
    (self expect: (self waitFor: [a1 wasDeleted])) to beTrue.
    (self expect: (self waitFor: [(srv shell windows includes: k1) not])) to beTrue.
    (self expect: (srv shell windows includes: k2)) to beTrue.
    "unmapped by its application: withdrawn"
    a2 connection unmapWindow: a2 window. a2 connection sync.
    (self expect: (self waitFor: [(srv shell windows includes: k2) not])) to beTrue.
    (self expect: xwm shown isEmpty) to beTrue
  ]
  testOverrideRedirectWindowsShowWhereXPutsThem [
    <timeout: 60000>
    | c a menu s v |
    self serve: 'wlx-menu'.
    c := self xwaylandClient.
    self showApp: 'main' width: 100 height: 60 color: 16r00AA00 client: c.
    a := X11TestClient on: (X11Connection openUnix: xsrv path). conns add: a connection.
    menu := a connection createWindowIn: a connection root x: 300 y: 200 width: 50 height: 40 border: 0 attributes: {#overrideRedirect -> 1}.
    a connection mapWindow: menu. a connection sync.
    s := self surfaceOf: c width: 50 height: 40 color: 16rEEEE00.
    a sendRoot: 'WL_SURFACE_ID' window: menu data: {s}.
    a connection sync.
    (self expect: (self waitFor: [srv shell popups notEmpty and: [srv shell popups first isMapped]])) to beTrue.
    v := srv shell popups first.
    (self expect: {v x. v y}) to equal: #(300 200).
    (self expect: srv stack last == v view) to beTrue.
    self compose.
    (self expect: (out form pixelAtX: 310 y: 210)) to equal: 16rEEEE00.
    "moved by X"
    a connection configure: menu values: {#x -> 320. #y -> 220}. a connection sync.
    (self expect: (self waitFor: [v x = 320 and: [v y = 220]])) to beTrue.
    a connection unmapWindow: menu. a connection sync.
    (self expect: (self waitFor: [srv shell popups isEmpty])) to beTrue
  ]
  "surface ids that name nothing, something else, a surface with a role, a surface of another client;
   a surface id sent by an X client in real mode"
  testHostileSurfaceIds [
    <timeout: 60000>
    | c other a s os rs |
    self serve: 'wlx-hostile'.
    c := self xwaylandClient.
    a := self app: 'victim' width: 60 height: 40.
    a map. a connection sync.
    self waitFor: [(xsrv window: a window) notNil and: [(xsrv window: a window) isMapped]].
    "an id of no resource, the id of the compositor (not a surface)"
    a sendRoot: 'WL_SURFACE_ID' window: a window data: #(999). a connection sync.
    (Delay forMilliseconds: 100) wait.
    (self expect: srv shell windows isEmpty) to beTrue.
    a sendRoot: 'WL_SURFACE_ID' window: a window data: {(c at: 'wl_compositor')}. a connection sync.
    (Delay forMilliseconds: 100) wait.
    (self expect: srv shell windows isEmpty) to beTrue.
    "a surface of a client that is not Xwayland"
    other := WlTestClient connect: srv path. clients add: other.
    other bindAll: #('wl_compositor' 'wl_shm'). other roundtrip.
    os := self surfaceOf: other width: 60 height: 40 color: 16r123456.
    "Xwayland has no resource of that id yet: nothing"
    a sendRoot: 'WL_SURFACE_ID' window: a window data: {os}. a connection sync.
    (Delay forMilliseconds: 100) wait.
    (self expect: srv shell windows isEmpty) to beTrue.
    (self expect: (((srv clients detect: [:k | (xw isXwayland: k) not]) at: os) role)) to beNil.
    "an id that names no surface of Xwayland soon is dropped (it would pair with a later surface)"
    (self expect: (self waitFor: [xwm pending isEmpty])) to beTrue.
    (self expect: (xwm log anySatisfy: [:l | l includesSubstring: 'names no surface'])) to beTrue.
    "a surface that already has a role (a cursor)"
    rs := self surfaceOf: c width: 8 height: 8 color: 16r777777.
    srv lock critical: [(xw surfaceWithId: rs) role: (WlCursorRole surface: (xw surfaceWithId: rs) hotspotX: 0 y: 0)].
    a sendRoot: 'WL_SURFACE_ID' window: a window data: {rs}. a connection sync.
    (self expect: (self waitFor: [xwm log anySatisfy: [:l | l includesSubstring: 'already has a role']])) to beTrue.
    (self expect: srv shell windows isEmpty) to beTrue.
    "a good one still works afterwards"
    s := self surfaceOf: c width: 60 height: 40 color: 16r00AA00.
    a sendRoot: 'WL_SURFACE_ID' window: a window data: {s}. a connection sync.
    (self expect: (self waitFor: [(self windowTitled: 'victim') notNil])) to beTrue.
    "in real mode, a WL_SURFACE_ID sent by a client is ignored"
    xwm acceptSentSurfaceIds: false.
    a sendRoot: 'WL_SURFACE_ID' window: a window data: {s}. a connection sync.
    (self expect: (self waitFor: [xwm log anySatisfy: [:l | l includesSubstring: 'sent by a client']])) to beTrue
  ]
  "pending ids are bounded; a flood of client messages costs nothing lasting"
  testPendingIdsAreBounded [
    <timeout: 60000>
    | c a |
    self serve: 'wlx-flood'.
    c := self xwaylandClient.
    a := self app: 'flood' width: 20 height: 20.
    1 to: 600 do: [:i | a sendRoot: 'WL_SURFACE_ID' window: 16r400000 + i data: {i}].
    a connection sync.
    (self expect: xwm pending size <= WlXwm maxPending) to beTrue.
    (self expect: (self waitFor: [xwm pending isEmpty])) to beTrue.
    (self expect: xwm log size <= 200) to beTrue.
    (self expect: xwm shown isEmpty) to beTrue
  ]
]
