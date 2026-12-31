"EWMH in the window manager (epic #560, step 6; st/kernel/95-wmnet.st), against the simulated X
 server: one parameterized test per row of the coverage table of step 0 (testRow:), each a check method
 of this case, plus malformed and oversized properties. Frames painted for the first time render the
 theme's images (tens of millions of instructions): the tests have a longer time limit."
Object subclass: WmEwmhRow [
  | name check |
  WmEwmhRow class >> name: aString check: aSelector [ ^self new setName: aString check: aSelector ]
  setName: aString check: aSelector [ name := aString. check := aSelector ]
  check [ ^check ]
  printOn: aStream [ aStream nextPutAll: name ]
]

TestCase subclass: WmEwmhTest [
  | srv conns wm path |
  setUp [ conns := OrderedCollection new ]
  tearDown [
    wm isNil ifFalse: [wm connection close].
    conns do: [:c | c close].
    srv isNil ifFalse: [srv close]
  ]
  start: aPath [
    srv := X11ServerSimulator listenOn: aPath width: 400 height: 300.
    wm := WindowManager on: (X11Connection openUnix: srv path).
    wm takeScreen: false
  ]
  connection [ | c | c := X11Connection openUnix: srv path. conns add: c. ^c ]
  app: aTitle [ | a | a := X11TestClient on: self connection. a createTitle: aTitle x: 0 y: 0 width: 100 height: 60. ^a ]
  settle [
    3 timesRepeat: [
      conns do: [:c | c isClosed ifFalse: [[c sync] on: X11ConnectionClosed do: [:e | e return: nil]]].
      wm processEvents]
  ]
  "a property of a window, read by another client"
  prop: aName of: w [ | c | c := conns first. ^c getProperty: w atom: (c internAtom: aName) type: 0 maxBytes: 65536 ]
  cardinals: aName of: w [ ^(self prop: aName of: w) cardinals asArray ]
  atom: aName [ ^conns first internAtom: aName ]
  atoms: names [ ^(names collect: [:n | self atom: n]) asArray ]
  dock: height [
    | d |
    d := X11TestClient on: self connection.
    d createTitle: 'panel' x: 0 y: 0 width: 400 height: height.
    d set: '_NET_WM_WINDOW_TYPE' type: 4 format: 32 data: {self atom: '_NET_WM_WINDOW_TYPE_DOCK'}.
    d set: '_NET_WM_STRUT' type: 6 format: 32 data: {0. 0. height. 0}.
    d map. self settle.
    ^d
  ]
  states: c [ ^(c netStates asSortedCollection: [:a :b | a <= b]) asArray ]

  rows [
    ^{WmEwmhRow name: '_NET_SUPPORTED and _NET_SUPPORTING_WM_CHECK' check: #checkSupported.
      WmEwmhRow name: '_NET_CLIENT_LIST and _NET_CLIENT_LIST_STACKING' check: #checkClientLists.
      WmEwmhRow name: '_NET_ACTIVE_WINDOW' check: #checkActiveWindow.
      WmEwmhRow name: '_NET_WORKAREA and _NET_WM_STRUT' check: #checkStruts.
      WmEwmhRow name: '_NET_WM_NAME and _NET_WM_VISIBLE_NAME' check: #checkNames.
      WmEwmhRow name: '_NET_WM_WINDOW_TYPE' check: #checkWindowTypes.
      WmEwmhRow name: '_NET_WM_STATE_FULLSCREEN' check: #checkFullscreen.
      WmEwmhRow name: '_NET_WM_STATE_MAXIMIZED_VERT and _HORZ' check: #checkMaximized.
      WmEwmhRow name: '_NET_WM_STATE_HIDDEN' check: #checkHidden.
      WmEwmhRow name: '_NET_WM_STATE_ABOVE and _BELOW' check: #checkLayers.
      WmEwmhRow name: '_NET_WM_STATE flags (modal, skip taskbar and pager, sticky)' check: #checkFlags.
      WmEwmhRow name: '_NET_FRAME_EXTENTS and _NET_REQUEST_FRAME_EXTENTS' check: #checkFrameExtents.
      WmEwmhRow name: '_NET_WM_PID and WM_CLIENT_MACHINE' check: #checkPid.
      WmEwmhRow name: '_NET_WM_USER_TIME and DEMANDS_ATTENTION' check: #checkUserTime.
      WmEwmhRow name: '_NET_WM_ICON' check: #checkIcon.
      WmEwmhRow name: '_NET_CLOSE_WINDOW' check: #checkCloseWindow.
      WmEwmhRow name: '_NET_MOVERESIZE_WINDOW' check: #checkMoveResizeWindow.
      WmEwmhRow name: '_NET_WM_MOVERESIZE' check: #checkDragMessage.
      WmEwmhRow name: '_NET_RESTACK_WINDOW' check: #checkRestack.
      WmEwmhRow name: '_MOTIF_WM_HINTS' check: #checkMotif.
      WmEwmhRow name: '_NET_WM_PING' check: #checkPing}
  ]
  testRow: aRow [
    <data: #rows>
    <timeout: 30000>
    self start: '/tmp/wme-' , aRow check.
    self perform: aRow check.
    (self expect: (wm log reject: [:l | l startsWith: 'malformed']) asArray) to equal: #().
    (self expect: srv grab) to beNil.
    (self expect: srv keyboardGrab) to beNil
  ]

  checkSupported [
    | sup check |
    self app: 'x'.
    sup := self cardinals: '_NET_SUPPORTED' of: srv root id.
    (self expect: (sup includes: (self atom: '_NET_WM_STATE_FULLSCREEN'))) to beTrue.
    (self expect: (sup includes: (self atom: '_NET_WM_PING'))) to beTrue.
    check := (self cardinals: '_NET_SUPPORTING_WM_CHECK' of: srv root id) first.
    (self expect: (self cardinals: '_NET_SUPPORTING_WM_CHECK' of: check)) to equal: {check}.
    (self expect: (self prop: '_NET_WM_NAME' of: check) value) to equal: 'Smalltalk'
  ]
  checkClientLists [
    | a b ca cb |
    a := self app: 'a'. a map. self settle.
    b := self app: 'b'. b map. self settle.
    ca := wm clientOf: a window. cb := wm clientOf: b window.
    (self expect: (self cardinals: '_NET_CLIENT_LIST' of: srv root id)) to equal: {a window. b window}.
    (self expect: (self cardinals: '_NET_CLIENT_LIST_STACKING' of: srv root id)) to equal: {a window. b window}.
    wm raise: ca. self settle.
    (self expect: (self cardinals: '_NET_CLIENT_LIST_STACKING' of: srv root id)) to equal: {b window. a window}.
    (self expect: (self cardinals: '_NET_CLIENT_LIST' of: srv root id)) to equal: {a window. b window}.
    b destroy. self settle.
    (self expect: (self cardinals: '_NET_CLIENT_LIST' of: srv root id)) to equal: {a window}
  ]
  checkActiveWindow [
    | a b |
    a := self app: 'a'. a map. self settle.
    b := self app: 'b'. b map. self settle.
    (self expect: (self cardinals: '_NET_ACTIVE_WINDOW' of: srv root id)) to equal: {b window}.
    "a pager asks (source 2)"
    a sendRoot: '_NET_ACTIVE_WINDOW' data: #(2 0 0). self settle.
    (self expect: wm focused window) to equal: a window.
    (self expect: wm stacking last window) to equal: a window.
    (self expect: (self cardinals: '_NET_ACTIVE_WINDOW' of: srv root id)) to equal: {a window}
  ]
  checkStruts [
    | d a c |
    d := self dock: 20.
    "not framed, not a client"
    (self expect: (wm clientOf: d window)) to beNil.
    (self expect: (srv window: d window) parent) to beIdenticalTo: srv root.
    (self expect: ((self cardinals: '_NET_WORKAREA' of: srv root id) copyFrom: 1 to: 4)) to equal: #(0 20 400 280).
    a := self app: 'max'. a map. self settle.
    c := wm clientOf: a window.
    wm zoom: c. self settle.
    (self expect: {c x. c y}) to equal: #(0 20).
    (self expect: c y + (wm style frameHeightFor: c height)) to equal: 300.
    "the frames stay under the dock"
    (self expect: ((srv root children collect: [:w | w id]) asArray indexOf: c frame) < ((srv root children collect: [:w | w id]) asArray indexOf: d window)) to beTrue.
    d destroy. self settle.
    (self expect: ((self cardinals: '_NET_WORKAREA' of: srv root id) copyFrom: 1 to: 4)) to equal: #(0 0 400 300).
    (self expect: c y) to equal: 0
  ]
  checkNames [
    | a c |
    a := self app: 'plain'.
    a set: '_NET_WM_NAME' type: 'UTF8_STRING' format: 8 data: 'café ☕'.
    a map. self settle.
    c := wm clientOf: a window.
    (self expect: c title) to equal: 'café ☕'.
    (self expect: (self prop: '_NET_WM_VISIBLE_NAME' of: a window) isNone) to beTrue.
    c unresponsive: true. wm showTitle: c. self settle.
    (self expect: (self prop: '_NET_WM_VISIBLE_NAME' of: a window) value) to equal: 'café ☕ (not responding)'.
    (self expect: c decor title) to equal: 'café ☕ (not responding)'
  ]
  checkWindowTypes [
    | dlg sp no cs cn |
    dlg := self app: 'dialog'.
    dlg set: '_NET_WM_WINDOW_TYPE' type: 4 format: 32 data: (self atoms: #('_NET_WM_WINDOW_TYPE_DIALOG')).
    dlg map. self settle.
    (self expect: (wm clientOf: dlg window) windowType) to equal: #dialog.
    (self expect: (wm clientOf: dlg window) decor style isBare) to beFalse.
    sp := self app: 'splash'.
    "an unknown type first: the first known one counts"
    sp set: '_NET_WM_WINDOW_TYPE' type: 4 format: 32 data: (self atoms: #('_KDE_NET_WM_WINDOW_TYPE_OVERRIDE' '_NET_WM_WINDOW_TYPE_SPLASH')).
    sp map. self settle.
    cs := wm clientOf: sp window.
    (self expect: cs windowType) to equal: #splash.
    (self expect: {(srv window: cs frame) width. (srv window: cs frame) height}) to equal: #(100 60).
    (self expect: {(srv window: sp window) x. (srv window: sp window) y}) to equal: #(0 0).
    no := self app: 'note'.
    no set: '_NET_WM_WINDOW_TYPE' type: 4 format: 32 data: (self atoms: #('_NET_WM_WINDOW_TYPE_NOTIFICATION')).
    no map. self settle.
    cn := wm clientOf: no window.
    (self expect: cn layer) to equal: #above.
    (self expect: cn isUndecorated) to beTrue
  ]
  checkFullscreen [
    | d a c |
    d := self dock: 20.
    a := self app: 'film'. a map. self settle.
    c := wm clientOf: a window.
    a sendRoot: '_NET_WM_STATE' data: {1. self atom: '_NET_WM_STATE_FULLSCREEN'. 0. 1}. self settle.
    (self expect: c isFullscreen) to beTrue.
    (self expect: {(srv window: c frame) x. (srv window: c frame) y. (srv window: c frame) width. (srv window: c frame) height}) to equal: #(0 0 400 300).
    (self expect: {(srv window: a window) x. (srv window: a window) y}) to equal: #(0 0).
    (self expect: (srv root children last) id) to equal: c frame.
    (self expect: (self cardinals: '_NET_WM_STATE' of: a window)) to equal: (self atoms: #('_NET_WM_STATE_FULLSCREEN')).
    (self expect: (self cardinals: '_NET_FRAME_EXTENTS' of: a window)) to equal: #(0 0 0 0).
    "toggle back: where it was, with its frame"
    a sendRoot: '_NET_WM_STATE' data: {2. self atom: '_NET_WM_STATE_FULLSCREEN'. 0. 1}. self settle.
    (self expect: c isFullscreen) to beFalse.
    (self expect: (srv window: c frame) width) to equal: (wm style frameWidthFor: 100).
    (self expect: (srv window: a window) y) to equal: wm frameTop.
    (self expect: (self cardinals: '_NET_WM_STATE' of: a window)) to equal: #()
  ]
  checkMaximized [
    | a c y0 |
    a := self app: 'tall'. a map. self settle.
    c := wm clientOf: a window.
    y0 := c x.
    a sendRoot: '_NET_WM_STATE' data: {1. self atom: '_NET_WM_STATE_MAXIMIZED_VERT'. 0. 1}. self settle.
    (self expect: c y) to equal: 0.
    (self expect: c width) to equal: 100.
    (self expect: wm frameTop + c height + wm frameBottom) to equal: 300.
    (self expect: c x) to equal: y0.
    a sendRoot: '_NET_WM_STATE' data: {1. self atom: '_NET_WM_STATE_MAXIMIZED_HORZ'. 0. 1}. self settle.
    (self expect: c x) to equal: 0.
    "the zoom box removes both"
    wm zoom: c. self settle.
    (self expect: {c width. c height}) to equal: #(100 60).
    (self expect: c netStates isEmpty) to beTrue
  ]
  checkHidden [
    | a c |
    a := self app: 'hide'. a map. self settle.
    c := wm clientOf: a window.
    a sendRoot: '_NET_WM_STATE' data: {1. self atom: '_NET_WM_STATE_HIDDEN'. 0. 1}. self settle.
    (self expect: c isIconic) to beTrue.
    (self expect: (self cardinals: '_NET_WM_STATE' of: a window)) to equal: (self atoms: #('_NET_WM_STATE_HIDDEN')).
    a map. self settle.
    (self expect: c isIconic) to beFalse.
    (self expect: (self cardinals: '_NET_WM_STATE' of: a window)) to equal: #()
  ]
  checkLayers [
    | a b ca cb |
    a := self app: 'a'. a map. self settle.
    b := self app: 'b'. b map. self settle.
    ca := wm clientOf: a window. cb := wm clientOf: b window.
    a sendRoot: '_NET_WM_STATE' data: {1. self atom: '_NET_WM_STATE_ABOVE'. 0. 1}. self settle.
    (self expect: ca layer) to equal: #above.
    wm raise: cb. self settle.
    (self expect: wm stacking last) to beIdenticalTo: ca.
    a sendRoot: '_NET_WM_STATE' data: {0. self atom: '_NET_WM_STATE_ABOVE'. self atom: '_NET_WM_STATE_BELOW'. 1}. self settle.
    (self expect: ca layer) to equal: #normal.
    b sendRoot: '_NET_WM_STATE' data: {1. self atom: '_NET_WM_STATE_BELOW'. 0. 1}. self settle.
    (self expect: wm stacking first) to beIdenticalTo: cb
  ]
  checkFlags [
    | a c |
    a := self app: 'flags'.
    a set: '_NET_WM_STATE' type: 4 format: 32 data: (self atoms: #('_NET_WM_STATE_SKIP_TASKBAR' '_NET_WM_STATE_STICKY')).
    a map. self settle.
    c := wm clientOf: a window.
    (self expect: (self states: c)) to equal: #(#skipTaskbar #sticky).
    a sendRoot: '_NET_WM_STATE' data: {2. self atom: '_NET_WM_STATE_MODAL'. self atom: '_NET_WM_STATE_SKIP_PAGER'. 1}. self settle.
    (self expect: (self states: c)) to equal: #(#modal #skipPager #skipTaskbar #sticky).
    (self expect: (self cardinals: '_NET_WM_STATE' of: a window) size) to equal: 4.
    "an action other than remove, add, toggle: ignored and logged once"
    a sendRoot: '_NET_WM_STATE' data: {7. self atom: '_NET_WM_STATE_MODAL'. 0. 1}.
    a sendRoot: '_NET_WM_STATE' data: {7. self atom: '_NET_WM_STATE_MODAL'. 0. 1}. self settle.
    (self expect: (self states: c)) to equal: #(#modal #skipPager #skipTaskbar #sticky).
    (self expect: wm log asArray) to equal: {'malformed _NET_WM_STATE message of ' , a window printString}
  ]
  checkFrameExtents [
    | a b |
    a := self app: 'framed'. a map. self settle.
    (self expect: (self cardinals: '_NET_FRAME_EXTENTS' of: a window)) to equal: {wm style left. wm style right. wm style top. wm style bottom}.
    b := self app: 'asks'.
    b sendRoot: '_NET_REQUEST_FRAME_EXTENTS' data: #(). self settle.
    (self expect: (self cardinals: '_NET_FRAME_EXTENTS' of: b window)) to equal: {wm style left. wm style right. wm style top. wm style bottom}.
    (self expect: (wm clientOf: b window)) to beNil
  ]
  checkPid [
    | a c |
    a := self app: 'pid'.
    a set: '_NET_WM_PID' type: 6 format: 32 data: #(4242).
    a set: 'WM_CLIENT_MACHINE' type: 31 format: 8 data: 'elsewhere.example'.
    a map. self settle.
    c := wm clientOf: a window.
    (self expect: c pid) to equal: 4242.
    (self expect: c machine) to equal: 'elsewhere.example'.
    "another host: its pid means nothing here"
    (self expect: (wm isLocal: c)) to beFalse.
    c machine: nil.
    (self expect: (wm isLocal: c)) to beFalse
  ]
  checkUserTime [
    | a b z ca cb cz |
    a := self app: 'a'. a set: '_NET_WM_USER_TIME' type: 6 format: 32 data: #(5000). a map. self settle.
    ca := wm clientOf: a window.
    (self expect: wm focused) to beIdenticalTo: ca.
    "mapped with time 0: not focused"
    z := self app: 'zero'. z set: '_NET_WM_USER_TIME' type: 6 format: 32 data: #(0). z map. self settle.
    cz := wm clientOf: z window.
    (self expect: wm focused) to beIdenticalTo: ca.
    (self expect: (cz netStates includes: #demandsAttention)) to beTrue.
    "older than the focused window's last input: not focused, asks for attention"
    b := self app: 'old'. b set: '_NET_WM_USER_TIME' type: 6 format: 32 data: #(4000). b map. self settle.
    cb := wm clientOf: b window.
    (self expect: wm focused) to beIdenticalTo: ca.
    (self expect: (self cardinals: '_NET_WM_STATE' of: b window)) to equal: (self atoms: #('_NET_WM_STATE_DEMANDS_ATTENTION')).
    "an application asking to be active with an old time: attention only"
    b sendRoot: '_NET_ACTIVE_WINDOW' data: #(1 4500 0). self settle.
    (self expect: wm focused) to beIdenticalTo: ca.
    "the user focuses it: the attention is over"
    wm focus: cb. self settle.
    (self expect: (cb netStates includes: #demandsAttention)) to beFalse
  ]
  checkIcon [
    | a c data big |
    a := self app: 'icon'.
    "a 2 × 2 and a 16 × 16 icon, opaque red: the nearest to the title height is taken and scaled to it"
    data := OrderedCollection new.
    data add: 2; add: 2. 4 timesRepeat: [data add: 16rFF0000FF].
    data add: 16; add: 16. 256 timesRepeat: [data add: 16rFFFF0000].
    a set: '_NET_WM_ICON' type: 6 format: 32 data: data asArray.
    a map. self settle.
    c := wm clientOf: a window.
    (self expect: {c icon width. c icon height}) to equal: {wm style titleHeight. wm style titleHeight}.
    (self expect: (c icon bits copyFrom: 1 to: 3) asArray) to equal: #(0 0 255).
    "a claim of 2^31 pixels: ignored, logged"
    big := Array new: 40 withAll: 0. big at: 1 put: 65536; at: 2 put: 32768.
    a set: '_NET_WM_ICON' type: 6 format: 32 data: big. self settle.
    (self expect: c icon) to beNil.
    (self expect: (wm log anySatisfy: [:l | l startsWith: 'malformed _NET_WM_ICON'])) to beTrue.
    "more pixels than given"
    big at: 1 put: 10; at: 2 put: 10.
    a set: '_NET_WM_ICON' type: 6 format: 32 data: big. self settle.
    (self expect: c icon) to beNil
  ]
  checkCloseWindow [
    | a |
    a := self app: 'bye'. a start. a map. self settle.
    a sendRoot: '_NET_CLOSE_WINDOW' data: #(0 2). self settle.
    (self expect: a wasDeleted) to beTrue
  ]
  checkMoveResizeWindow [
    | a c |
    a := self app: 'mr'. a map. self settle.
    c := wm clientOf: a window.
    "x y width height, NorthWest gravity (1)"
    a sendRoot: '_NET_MOVERESIZE_WINDOW' data: {16rF01. 50. 40. 120. 80}. self settle.
    (self expect: {c x. c y. c width. c height}) to equal: #(50 40 120 80).
    "only the width; a huge one is bounded"
    a sendRoot: '_NET_MOVERESIZE_WINDOW' data: {16r400. 0. 0. 16rFFFFFFFF. 0}. self settle.
    (self expect: {c x. c y. c height}) to equal: #(50 40 80).
    (self expect: c width <= 65535) to beTrue
  ]
  checkDragMessage [
    | a c p |
    a := self app: 'csd'. a map. self settle.
    c := wm clientOf: a window.
    p := {c x. c y}.
    srv pointerX: c x + 30 y: c y + 30.
    "move (8) from the pointer, button 1"
    a sendRoot: '_NET_WM_MOVERESIZE' data: {c x + 30. c y + 30. 8. 1. 1}. self settle.
    (self expect: srv grab notNil) to beTrue.
    srv pointerX: c x + 70 y: c y + 50. self settle.
    srv release: 1. self settle.
    (self expect: {c x. c y}) to equal: {p first + 40. (p at: 2) + 20}.
    "the top-left corner (0): the bottom-right corner stays"
    p := {c x + 100. c y + 60}.
    srv pointerX: c x y: c y.
    a sendRoot: '_NET_WM_MOVERESIZE' data: {c x. c y. 0. 1. 1}. self settle.
    srv pointerX: c x + 10 y: c y + 20. self settle.
    srv release: 1. self settle.
    (self expect: {c width. c height}) to equal: #(90 40).
    (self expect: {c x + c width. c y + c height}) to equal: p.
    "cancel (11) without a drag: nothing; a direction out of range: logged"
    a sendRoot: '_NET_WM_MOVERESIZE' data: {0. 0. 11. 1. 1}.
    a sendRoot: '_NET_WM_MOVERESIZE' data: {0. 0. 99. 1. 1}. self settle.
    (self expect: wm log asArray) to equal: {'malformed _NET_WM_MOVERESIZE direction of ' , a window printString}
  ]
  checkRestack [
    | a b ca |
    a := self app: 'a'. a map. self settle.
    b := self app: 'b'. b map. self settle.
    ca := wm clientOf: a window.
    wm raise: ca. self settle.
    a sendRoot: '_NET_RESTACK_WINDOW' data: #(2 0 1). self settle.
    (self expect: wm stacking first) to beIdenticalTo: ca
  ]
  checkMotif [
    | a c |
    a := self app: 'csd'.
    a set: '_MOTIF_WM_HINTS' type: '_MOTIF_WM_HINTS' format: 32 data: #(2 0 0 0 0).
    a map. self settle.
    c := wm clientOf: a window.
    (self expect: c isUndecorated) to beTrue.
    (self expect: (srv window: c frame) width) to equal: 100.
    "decorations back: framed again"
    a set: '_MOTIF_WM_HINTS' type: '_MOTIF_WM_HINTS' format: 32 data: #(2 0 1 0 0). self settle.
    (self expect: c isUndecorated) to beFalse.
    (self expect: (srv window: c frame) width) to equal: (wm style frameWidthFor: 100).
    (self expect: (srv window: a window) y) to equal: wm frameTop
  ]
  checkPing [
    | a b ca cb asked t0 |
    a := self app: 'alive'. a protocols: #('WM_DELETE_WINDOW' '_NET_WM_PING'). a start. a map. self settle.
    b := self app: 'hung'. b protocols: #('WM_DELETE_WINDOW' '_NET_WM_PING'). b ignorePing. b start. b map. self settle.
    ca := wm clientOf: a window. cb := wm clientOf: b window.
    wm focus: ca. self settle.
    (self expect: ca pingTime) to beNil.
    (self expect: cb pingTime notNil) to beTrue.
    t0 := cb pingTime.
    "not yet"
    wm checkPingsAt: t0 + wm pingMs - 1. self settle.
    (self expect: cb isUnresponsive) to beFalse.
    wm checkPingsAt: t0 + wm pingMs. self settle.
    (self expect: cb isUnresponsive) to beTrue.
    (self expect: ca isUnresponsive) to beFalse.
    (self expect: cb decor title) to equal: 'hung (not responding)'.
    "its close box kills, once confirmed"
    asked := nil.
    wm confirmKill: [:c | asked := c. false].
    (self expect: (wm close: cb)) to equal: #kept.
    (self expect: asked) to beIdenticalTo: cb.
    (self expect: b wasDeleted) to beFalse.
    "it answers at last: responding again"
    b answerPing. wm pong: b window. self settle.
    (self expect: cb isUnresponsive) to beFalse.
    (self expect: cb decor title) to equal: 'hung'
  ]
]
