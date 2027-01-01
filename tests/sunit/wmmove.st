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
  "settles until aBlock holds, at most 10 virtual seconds: a client whose connection drops is seen by
   the server after its last requests, then by the manager, a number of turns that depends on the rhythm"
  settleUntil: aBlock [ | tries | tries := 0. [self settle. aBlock value or: [tries >= 2000]] whileFalse: [(Delay forMilliseconds: 5) wait. tries := tries + 1] ]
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
  "Alt held, Tab pressed, Alt let go (mods: the other modifiers held)"
  altTab: mods [
    srv keyDown: 16rFFE9 mods: mods. self settle.
    srv key: 16rFF09 mods: (mods bitOr: 8). self settle.
    srv keyUp: 16rFFE9 mods: (mods bitOr: 8). self settle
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
    self altTab: 0.
    (self expect: wm focused) to beIdenticalTo: cb.
    self altTab: 0.
    (self expect: wm focused) to beIdenticalTo: cc.
    "Alt-Shift-Tab: the least recently focused"
    self altTab: 1.
    (self expect: wm focused) to beIdenticalTo: ca.
    "with Num Lock (Mod2) and Caps Lock on"
    self altTab: 16 + 2.
    (self expect: wm focused) to beIdenticalTo: cc.
    (self expect: srv keyboardGrab) to beNil.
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
    self settleUntil: [wm clients isEmpty and: [srv grab isNil]].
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
    self altTab: 0.
    (self expect: wm focused) to beIdenticalTo: ca
  ]
  testSwitcherShowsTheWindowsAndEscapeKeepsTheFocus [
    <timeout: 30000>
    | a b c ca cb cc before p |
    self serve: '/tmp/wmm-switcher'.
    self manager.
    a := self app: 'alpha'. a map. self settle.
    b := self app: 'beta'. b map. self settle.
    c := self app: 'gamma'. c map. self settle.
    ca := wm clientOf: a window. cb := wm clientOf: b window. cc := wm clientOf: c window.
    before := srv checksum.
    srv keyDown: 16rFFE9 mods: 0. self settle.
    srv key: 16rFF09 mods: 8. self settle.
    p := wm popup.
    (self expect: p isSwitcher) to beTrue.
    "by most recent focus, the next one chosen"
    (self expect: p labels) to equal: #('gamma' 'beta' 'alpha').
    (self expect: p selected) to equal: 2.
    (self expect: (srv window: p window) isMapped) to beTrue.
    (self expect: srv keyboardGrab notNil) to beTrue.
    (self expect: srv checksum = before) to beFalse.
    "the popup on the screen is its Form"
    (self expect: (DisplaySimulator checksumOf: ((srv window: p window) form))) to equal: (DisplaySimulator checksumOf: p form).
    srv key: 16rFF09 mods: 8. self settle.
    (self expect: p selected) to equal: 3.
    srv key: 16rFF09 mods: 8. self settle.
    (self expect: p selected) to equal: 1.
    "Shift-Tab goes back"
    srv key: 16rFF09 mods: 9. self settle.
    (self expect: p selected) to equal: 3.
    srv key: 16rFF1B mods: 8. self settle.
    (self expect: wm popup) to beNil.
    (self expect: srv keyboardGrab) to beNil.
    (self expect: (srv window: p window)) to beNil.
    (self expect: wm focused) to beIdenticalTo: cc.
    srv keyUp: 16rFFE9 mods: 8. self settle.
    (self expect: wm focused) to beIdenticalTo: cc.
    (self expect: srv checksum) to equal: before
  ]
  testSwitcherWithoutTheKeyboardSwitchesAtOnce [
    <timeout: 30000>
    | a b other |
    self serve: '/tmp/wmm-nokbd'.
    self manager.
    a := self app: 'a'. a map. self settle.
    b := self app: 'b'. b map. self settle.
    other := self connection.
    (self expect: (other grabKeyboardAsync: other root ownerEvents: false time: 0) value) to equal: 0.
    wm cycleNext. self settle.
    (self expect: wm popup) to beNil.
    (self expect: wm focused) to beIdenticalTo: (wm clientOf: a window).
    (self expect: srv keyboardGrab notNil) to beTrue.
    other close. self settleUntil: [srv keyboardGrab isNil].
    (self expect: srv keyboardGrab) to beNil
  ]
  testSwitcherClosedWhenAListedClientGoes [
    <timeout: 30000>
    | a b |
    self serve: '/tmp/wmm-switchgone'.
    self manager.
    a := self app: 'a'. a map. self settle.
    b := self app: 'b'. b map. self settle.
    srv keyDown: 16rFFE9 mods: 0. self settle.
    srv key: 16rFF09 mods: 8. self settle.
    (self expect: wm popup notNil) to beTrue.
    a connection close. self settleUntil: [wm popup isNil and: [srv keyboardGrab isNil]].
    (self expect: wm popup) to beNil.
    (self expect: srv keyboardGrab) to beNil.
    (self expect: wm log) to equal: OrderedCollection new
  ]
  testKeyboardMoveAndResize [
    <timeout: 30000>
    | a c p |
    self serve: '/tmp/wmm-kbdmove'.
    self manager.
    a := self app: 'term'.
    a sizeHints: {#min -> #(40 30). #inc -> #(10 5). #base -> #(0 0)}.
    a map. self settle.
    c := wm clientOf: a window.
    p := {c x. c y}.
    srv key: 16rFFC4 mods: 8. self settle.
    (self expect: srv keyboardGrab notNil) to beTrue.
    srv key: 16rFF53 mods: 0. srv key: 16rFF53 mods: 0. srv key: 16rFF54 mods: 0.
    "Ctrl: one pixel"
    srv key: 16rFF51 mods: 4. self settle.
    (self expect: {c x. c y}) to equal: {p first + 19. (p at: 2) + 10}.
    (self expect: {(srv window: c frame) x. (srv window: c frame) y}) to equal: {c x. c y}.
    srv key: 16rFF0D mods: 0. self settle.
    (self expect: srv keyboardGrab) to beNil.
    "Alt-F8: by the client's increments, the size in the title; Escape goes back"
    srv key: 16rFFC5 mods: 8. self settle.
    srv key: 16rFF53 mods: 0. srv key: 16rFF54 mods: 0. self settle.
    (self expect: {c width. c height}) to equal: #(110 65).
    (self expect: c decor title) to equal: '11 × 13'.
    srv key: 16rFF51 mods: 0. srv key: 16rFF51 mods: 0. srv key: 16rFF51 mods: 0. srv key: 16rFF51 mods: 0.
    srv key: 16rFF51 mods: 0. srv key: 16rFF51 mods: 0. srv key: 16rFF51 mods: 0. srv key: 16rFF51 mods: 0. self settle.
    (self expect: c width) to equal: 40.
    srv key: 16rFF1B mods: 0. self settle.
    (self expect: {c width. c height}) to equal: #(100 60).
    (self expect: c decor title) to equal: 'term'.
    (self expect: srv keyboardGrab) to beNil.
    self checkScreen
  ]
  "the window menu: right click on the title"
  menuOf: c [
    | t |
    t := self titleOf: c.
    srv pointerX: t first y: (t at: 2). srv press: 3. self settle. srv release: 3. self settle.
    ^wm popup
  ]
  testWindowMenuByLetterAndPointer [
    <timeout: 30000>
    | a b ca cb p row before |
    self serve: '/tmp/wmm-menu'.
    self manager.
    a := self app: 'a'. a protocols: #('WM_DELETE_WINDOW'). a start. a map. self settle.
    b := self app: 'b'. b map. self settle.
    ca := wm clientOf: a window. cb := wm clientOf: b window.
    before := srv checksum.
    p := self menuOf: ca.
    (self expect: p isMenu) to beTrue.
    (self expect: (p labels collect: [:l | (WmPopup plainLabel: l) first]) asArray) to equal: {$M. $R. $H. $Z. $A. $B. $C}.
    (self expect: srv grab notNil) to beTrue.
    (self expect: srv checksum = before) to beFalse.
    "A: always on top; b raised afterwards stays below"
    srv key: 97 mods: 0. self settle.
    (self expect: wm popup) to beNil.
    (self expect: srv grab) to beNil.
    (self expect: srv keyboardGrab) to beNil.
    (self expect: ca layer) to equal: #above.
    wm raise: cb. self settle.
    (self expect: wm stacking last) to beIdenticalTo: ca.
    (self expect: (srv root children collect: [:w | w id]) asArray last) to equal: ca frame.
    "the check mark follows the layer"
    p := self menuOf: ca.
    (self expect: (p labels at: 5)) to equal: '✓ Always on top'.
    "a press outside closes it"
    srv pointerX: 399 y: 299. srv press: 1. self settle. srv release: 1. self settle.
    (self expect: wm popup) to beNil.
    (self expect: srv grab) to beNil.
    "the pointer: down to the last row (Close), released there"
    p := self menuOf: ca.
    row := {p x + 10. p y + (6 * wm popupPitch) + (wm popupPitch // 2) + 1}.
    srv pointerX: row first y: (row at: 2). self settle.
    (self expect: p selected) to equal: 7.
    srv press: 1. self settle. srv release: 1. self settle.
    (self expect: wm popup) to beNil.
    (self expect: a wasDeleted) to beTrue.
    (self expect: srv grab) to beNil
  ]
  testDoubleClickOnTheTitleZooms [
    <timeout: 30000>
    | a c t |
    self serve: '/tmp/wmm-double'.
    self manager.
    a := self app: 'z'. a map. self settle.
    c := wm clientOf: a window.
    t := self titleOf: c.
    srv pointerX: t first y: (t at: 2).
    srv press: 1. srv release: 1. srv press: 1. srv release: 1. self settle.
    (self expect: c restore notNil) to beTrue.
    (self expect: {c x. c y}) to equal: #(0 0).
    (self expect: srv grab) to beNil.
    t := self titleOf: c.
    srv pointerX: t first y: (t at: 2).
    srv press: 1. srv release: 1. srv press: 1. srv release: 1. self settle.
    (self expect: c restore) to beNil.
    (self expect: {c width. c height}) to equal: #(100 60).
    "two clicks apart are not a double click"
    t := self titleOf: c.
    srv pointerX: t first y: (t at: 2). srv press: 1. srv release: 1. self settle.
    srv pointerX: t first + 10 y: (t at: 2). srv press: 1. srv release: 1. self settle.
    (self expect: c restore) to beNil
  ]
  testResizeFromTheSides [
    <timeout: 30000>
    | a c left right y0 |
    self serve: '/tmp/wmm-sides'.
    self manager.
    a := self app: 'sides'. a map. self settle.
    c := wm clientOf: a window.
    y0 := c y + wm frameTop + 20.
    right := c x + (wm style frameWidthFor: c width) - 1.
    srv pointerX: right y: y0. srv press: 1. self settle.
    srv pointerX: right + 30 y: y0 + 50. self settle. srv release: 1. self settle.
    (self expect: {c width. c height}) to equal: #(130 60).
    left := c x.
    srv pointerX: left y: y0. srv press: 1. self settle.
    srv pointerX: left - 20 y: y0. self settle. srv release: 1. self settle.
    (self expect: {c x. c width}) to equal: {left - 20. 150}.
    (self expect: srv grab) to beNil.
    self checkScreen
  ]
  testRaiseOnClickCanBeTurnedOff [
    <timeout: 30000>
    | a b ca cb |
    self serve: '/tmp/wmm-raiseclick'.
    self manager.
    wm raiseOnClick: false.
    a := self app: 'a'. a map. self settle.
    b := self app: 'b'. b map. self settle.
    ca := wm clientOf: a window. cb := wm clientOf: b window.
    "a click in a, under b's frame only partly: a is focused, not raised"
    srv pointerX: ca x + 3 y: ca y + wm frameTop + 3. srv press: 1. self settle. srv release: 1. self settle.
    (self expect: wm focused) to beIdenticalTo: ca.
    (self expect: wm stacking last) to beIdenticalTo: cb.
    "its title still raises"
    srv pointerX: ca x + 3 y: ca y + 3. srv press: 1. self settle. srv release: 1. self settle.
    (self expect: wm stacking last) to beIdenticalTo: ca
  ]
  testLayersKeepTheirOrder [
    <timeout: 30000>
    | a b d ca cb cd order |
    self serve: '/tmp/wmm-layers'.
    self manager.
    a := self app: 'top'. a map. self settle.
    b := self app: 'normal'. b map. self settle.
    d := self app: 'bottom'. d map. self settle.
    ca := wm clientOf: a window. cb := wm clientOf: b window. cd := wm clientOf: d window.
    wm setLayer: #above of: ca. wm setLayer: #below of: cd. self settle.
    wm raise: cd. wm raise: cb. wm lower: ca. self settle.
    (self expect: wm stacking asArray) to equal: {cd. cb. ca}.
    order := (srv root children collect: [:w | w id]) asArray.
    (self expect: (order indexOf: cd frame) < (order indexOf: cb frame)) to beTrue.
    (self expect: (order indexOf: cb frame) < (order indexOf: ca frame)) to beTrue.
    "a new window goes on top of the normal layer, under the one above"
    d := self app: 'new'. d map. self settle.
    (self expect: (wm stacking at: 3) window) to equal: d window.
    order := (srv root children collect: [:w | w id]) asArray.
    (self expect: (order indexOf: (wm clientOf: d window) frame) < (order indexOf: ca frame)) to beTrue
  ]
]
