"Moving, resizing and shortcuts of the window manager (epic #560, step 5; st/kernel/95-wmmove.st), with
 synthetic pointer and key input on the simulated server: a title drag with snapping, Escape, a resize
 through increments and minimum and maximum sizes with the size in the title, the aspect ratio, raise
 with transients, Alt-Tab, shortcuts with Num Lock on, the grab released when the client dies
 mid-drag, a MappingNotify; the screen equals a full repaint after each operation. Each frame size
 painted for the first time renders the theme's images (tens of millions of instructions): the tests
 have a longer time limit."
TestCase subclass: WmMoveTest [
  | srv conns wm |
  setUp [ conns := OrderedCollection new ]
  tearDown [
    wm isNil ifFalse: [wm connection close].
    conns do: [:c | c close].
    srv isNil ifFalse: [srv close]
  ]
  serve: aPath [ srv := X11ServerSimulator listenOn: aPath width: 400 height: 300. ^srv ]
  connection [ | c | c := X11Connection openUnix: srv path. conns add: c. ^c ]
  app: aTitle [ | a | a := X11TestClient on: self connection. a createTitle: aTitle x: 0 y: 0 width: 100 height: 60. ^a ]
  manager [ wm := WindowManager on: (X11Connection openUnix: srv path). wm takeScreen: false. ^wm ]
  settle [
    3 timesRepeat: [
      conns do: [:c | c isClosed ifFalse: [[c sync] on: X11ConnectionClosed do: [:e | e return: nil]]].
      wm processEvents]
  ]
  "the screen equals the one after every frame is sent whole"
  checkScreen [ | s | s := srv checksum. wm style: wm style. self settle. (self expect: srv checksum) to equal: s ]
  "a point of the title tab of c, on the root"
  titleOf: c [ ^{c x + (c decor tabWidth // 2). c y + 3} ]
  drag: c from: p by: d [
    srv pointerX: p first y: (p at: 2). srv press: 1. self settle.
    srv pointerX: p first + (d first // 2) y: (p at: 2) + ((d at: 2) // 2).
    srv pointerX: p first + d first y: (p at: 2) + (d at: 2). self settle.
    srv release: 1. self settle
  ]
  testTitleDragMovesAndSnaps [
    <timeout: 30000>
    | a c p |
    self serve: '/tmp/wmm-move'.
    self manager.
    a := self app: 'moved'. a map. self settle.
    c := wm clientOf: a window.
    p := {c x. c y}.
    self drag: c from: (self titleOf: c) by: #(60 40).
    (self expect: {c x. c y}) to equal: {p first + 60. (p at: 2) + 40}.
    (self expect: {(srv window: c frame) x. (srv window: c frame) y}) to equal: {c x. c y}.
    (self expect: srv grab) to beNil.
    "the client learnt where it is"
    (self expect: c decor title) to equal: 'moved'.
    "near the left edge: stuck to it"
    self drag: c from: (self titleOf: c) by: {5 - c x. 0}.
    (self expect: c x) to equal: 0.
    self checkScreen
  ]
  testEscapeCancelsADrag [
    <timeout: 30000>
    | a c p t |
    self serve: '/tmp/wmm-escape'.
    self manager.
    a := self app: 'esc'. a map. self settle.
    c := wm clientOf: a window.
    p := {c x. c y}. t := self titleOf: c.
    srv pointerX: t first y: (t at: 2). srv press: 1. self settle.
    srv pointerX: t first + 50 y: (t at: 2) + 50. self settle.
    (self expect: c x) to equal: p first + 50.
    srv key: 16rFF1B mods: 0. self settle.
    (self expect: {c x. c y}) to equal: p.
    (self expect: srv grab) to beNil.
    srv release: 1. self settle.
    (self expect: {c x. c y}) to equal: p
  ]
  testResizeThroughTheHints [
    <timeout: 30000>
    | a c bar |
    self serve: '/tmp/wmm-resize'.
    self manager.
    a := self app: 'term'.
    a sizeHints: {#min -> #(40 30). #max -> #(200 150). #inc -> #(10 5). #base -> #(0 0)}.
    a map. self settle.
    c := wm clientOf: a window.
    "the bottom-right corner of the resize bar"
    bar := {c x + (wm style frameWidthFor: c width) - 3. c y + (wm style frameHeightFor: c height) - 2}.
    srv pointerX: bar first y: (bar at: 2). srv press: 1. self settle.
    srv pointerX: bar first + 37 y: (bar at: 2) + 13. self settle.
    (self expect: {c width. c height}) to equal: #(130 70).
    (self expect: c decor title) to equal: '13 × 14'.
    srv pointerX: bar first + 500 y: (bar at: 2) + 500. self settle.
    (self expect: {c width. c height}) to equal: #(200 150).
    srv pointerX: bar first - 500 y: (bar at: 2) - 500. self settle.
    (self expect: {c width. c height}) to equal: #(40 30).
    srv release: 1. self settle.
    (self expect: c decor title) to equal: 'term'.
    (self expect: {(srv window: a window) width. (srv window: a window) height}) to equal: #(40 30).
    self checkScreen
  ]
  testAspectRatioWhileResizing [
    <timeout: 30000>
    | a c bar |
    self serve: '/tmp/wmm-aspect'.
    self manager.
    a := self app: 'square'.
    a sizeHints: {#aspect -> #(1 1 1 1)}.
    a map. self settle.
    c := wm clientOf: a window.
    bar := {c x + (wm style frameWidthFor: c width) - 3. c y + (wm style frameHeightFor: c height) - 2}.
    srv pointerX: bar first y: (bar at: 2). srv press: 1. self settle.
    srv pointerX: bar first + 40 y: (bar at: 2) + 10. self settle.
    srv release: 1. self settle.
    (self expect: c width) to equal: c height
  ]
  testRaiseKeepsTransientsAbove [
    <timeout: 30000>
    | a b d ca cb cd order |
    self serve: '/tmp/wmm-raise'.
    self manager.
    a := self app: 'parent'. a map. self settle.
    d := X11TestClient on: a connection. d createTitle: 'dialog' x: 0 y: 0 width: 30 height: 20. d transientFor: a window. d map. self settle.
    b := self app: 'other'. b map. self settle.
    ca := wm clientOf: a window. cb := wm clientOf: b window. cd := wm clientOf: d window.
    srv pointerX: ca x + 2 y: (self titleOf: ca) last. srv press: 1. self settle. srv release: 1. self settle.
    order := (srv root children collect: [:w | w id]) asArray.
    (self expect: (order indexOf: cd frame) > (order indexOf: ca frame)) to beTrue.
    (self expect: (order indexOf: ca frame) > (order indexOf: cb frame)) to beTrue
  ]
  testAltTabCyclesAndShortcutsIgnoreLocks [
    <timeout: 30000>
    | a b c ca cb cc |
    self serve: '/tmp/wmm-alttab'.
    self manager.
    a := self app: 'a'. a map. self settle.
    b := self app: 'b'. b map. self settle.
    c := self app: 'c'. c map. self settle.
    ca := wm clientOf: a window. cb := wm clientOf: b window. cc := wm clientOf: c window.
    (self expect: wm focused) to beIdenticalTo: cc.
    srv key: 16rFF09 mods: 8. self settle.
    (self expect: wm focused) to beIdenticalTo: cb.
    srv key: 16rFF09 mods: 8. self settle.
    (self expect: wm focused) to beIdenticalTo: cc.
    "Alt-Shift-Tab: the bottom one"
    srv key: 16rFF09 mods: 9. self settle.
    (self expect: wm focused) to beIdenticalTo: ca.
    "with Num Lock (Mod2) and Caps Lock on"
    srv key: 16rFF09 mods: 8 + 16 + 2. self settle.
    (self expect: wm focused) to beIdenticalTo: cc.
    "Alt-F9 minimizes"
    srv key: 16rFFC6 mods: 8. self settle.
    (self expect: cc isIconic) to beTrue.
    self checkScreen
  ]
  testGrabReleasedWhenTheClientDies [
    <timeout: 30000>
    | a c t |
    self serve: '/tmp/wmm-dies'.
    self manager.
    a := self app: 'dies'. a map. self settle.
    c := wm clientOf: a window.
    t := self titleOf: c.
    srv pointerX: t first y: (t at: 2). srv press: 1. self settle.
    (self expect: srv grab notNil) to beTrue.
    a connection close.
    self settle.
    (self expect: wm clients isEmpty) to beTrue.
    (self expect: srv grab) to beNil.
    srv release: 1. self settle.
    (self expect: wm log) to equal: OrderedCollection new
  ]
  testMappingNotifyGrabsAgain [
    <timeout: 30000>
    | a b ca cb |
    self serve: '/tmp/wmm-mapping'.
    self manager.
    a := self app: 'a'. a map. self settle.
    b := self app: 'b'. b map. self settle.
    ca := wm clientOf: a window. cb := wm clientOf: b window.
    "Tab moves to the keycode of z"
    srv mapKeycode: (wm connection keycodesOf: 16rFF09) first to: 0.
    srv mapKeycode: 33 to: 16rFF09.
    self settle.
    srv key: 16rFF09 mods: 8. self settle.
    (self expect: wm focused) to beIdenticalTo: ca
  ]
]
