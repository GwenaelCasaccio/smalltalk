"The desktop's menu bar and Dock as the panel of the X session (epic #560, step 7;
 st/kernel/95-wmpanel.st), with the window manager on the simulated X server: native windows in the
 Dock and the Window menu, minimize and restore from the Dock, urgency, skip taskbar, a client
 closing while listed, the desktop window under every frame with its strut."
TestCase subclass: WmPanelTest [
  | srv conns wm panel |
  "frames painted for the first time render the theme's images (tens of millions of instructions)"
  WmPanelTest class >> defaultTimeoutMs [ ^60000 ]
  setUp [ conns := OrderedCollection new ]
  tearDown [
    wm isNil ifFalse: [wm connection close].
    conns do: [:c | c close].
    srv isNil ifFalse: [srv close]
  ]
  start: aPath [
    srv := X11ServerSimulator listenOn: aPath width: 400 height: 300.
    wm := WindowManager on: (X11Connection openUnix: srv path).
    wm takeScreen: false.
    panel := X11Panel on: self connection desktop: nil own: 0.
    panel attach
  ]
  connection [ | c | c := X11Connection openUnix: srv path. conns add: c. ^c ]
  app: aTitle [
    | a |
    a := X11TestClient on: self connection.
    a createTitle: aTitle x: 0 y: 0 width: 100 height: 60.
    a map. self settle.
    ^a
  ]
  settle [
    3 timesRepeat: [
      conns do: [:c | c isClosed ifFalse: [[c sync] on: X11ConnectionClosed do: [:e | e return: nil]]].
      wm processEvents.
      panel processEvents]
  ]
  "settles until aBlock holds, at most 10 virtual seconds: a client whose connection drops is seen by
   the server after its last requests, then by the manager, a number of turns that depends on the rhythm"
  settleUntil: aBlock [ | tries | tries := 0. [self settle. aBlock value or: [tries >= 2000]] whileFalse: [(Delay forMilliseconds: 5) wait. tries := tries + 1] ]
  entryOf: a [ ^panel entries detect: [:e | e window = a window] ifNone: [nil] ]
  clientOf: a [ ^wm clients at: a window ]
  atom: aName [ ^conns first internAtom: aName ]

  testNativeWindowsAreListed [
    | one two tiles |
    self start: '/tmp/wmp-list'.
    one := self app: 'one'.
    two := self app: 'two'.
    (self expect: (panel entries collect: [:e | e title]) asArray) to equal: #('one' 'two').
    tiles := panel dockTiles.
    (self expect: (tiles collect: [:t | t at: 2]) asArray) to equal: #(#run #front).
    (self expect: (tiles allSatisfy: [:t | t first == #application and: [(t at: 4) isNil]])) to beTrue.
    (self expect: (panel windowMenuEntries collect: [:a | a key]) asArray) to equal: #('one' 'two').
    "a new title follows"
    one connection changeProperty: one window atom: (self atom: '_NET_WM_NAME') type: (self atom: 'UTF8_STRING') format: 8 data: 'été'.
    self settle.
    (self expect: (self entryOf: one) title) to equal: 'été'.
    "the menu entry activates"
    (panel windowMenuEntries first value) value.
    self settle.
    (self expect: panel active) to equal: one window
  ]
  testMinimizeAndRestoreFromTheDock [
    | one two e |
    self start: '/tmp/wmp-mini'.
    one := self app: 'one'.
    two := self app: 'two'.
    e := self entryOf: one.
    panel minimize: e.
    self settle.
    (self expect: (self clientOf: one) isIconic) to beTrue.
    (self expect: (self entryOf: one) isHidden) to beTrue.
    (self expect: (panel dockTiles first at: 2)) to equal: #mini.
    (self expect: (panel dockTiles first at: 3)) to equal: 'one'.
    panel activate: (self entryOf: one).
    self settle.
    (self expect: (self clientOf: one) isIconic) to beFalse.
    (self expect: (self entryOf: one) isHidden) to beFalse.
    (self expect: panel active) to equal: one window.
    (self expect: (panel dockTiles first at: 2)) to equal: #front
  ]
  testUrgencyAndSkipTaskbar [
    | one two |
    self start: '/tmp/wmp-urgent'.
    one := self app: 'one'.
    two := self app: 'two'.
    "WM_HINTS urgency"
    one connection changeProperty: one window atom: 35 type: 35 format: 32 data: {256. 0. 0. 0. 0. 0. 0. 0. 0}.
    self settle.
    (self expect: (self entryOf: one) isUrgent) to beTrue.
    (self expect: (panel dockTiles first at: 4)) to equal: '!'.
    "demands attention (an application asking to be activated late)"
    two connection changeProperty: two window atom: 35 type: 35 format: 32 data: {0. 0. 0. 0. 0. 0. 0. 0. 0}.
    wm focus: (self clientOf: two).
    (self clientOf: two) userTime: 5000.
    one sendRoot: '_NET_ACTIVE_WINDOW' data: {1. 10. 0. 0. 0}.
    self settle.
    (self expect: (self entryOf: one) isUrgent) to beTrue.
    "skip taskbar: neither in the Dock nor in the menu"
    one sendRoot: '_NET_WM_STATE' data: {1. self atom: '_NET_WM_STATE_SKIP_TASKBAR'. 0. 1. 0}.
    self settle.
    (self expect: (panel dockTiles collect: [:t | t at: 3]) asArray) to equal: #('two').
    (self expect: (panel windowMenuEntries collect: [:a | a key]) asArray) to equal: #('two')
  ]
  testClientClosingWhileListed [
    | one two three |
    self start: '/tmp/wmp-close'.
    one := self app: 'one'.
    two := self app: 'two'.
    two protocols: #('WM_DELETE_WINDOW').
    two start.
    self settle.
    "close from the Dock: WM_DELETE_WINDOW through the window manager; the client goes"
    panel close: (self entryOf: two).
    self settle.
    (self expect: two wasDeleted) to beTrue.
    (self expect: (panel entries collect: [:e | e title]) asArray) to equal: #('one').
    one destroy.
    self settle.
    (self expect: panel entries isEmpty) to beTrue.
    "a client whose connection drops while it is listed"
    three := self app: 'three'.
    (self expect: (panel entries collect: [:e | e title]) asArray) to equal: #('three').
    three connection close.
    self settleUntil: [panel entries isEmpty].
    (self expect: panel entries isEmpty) to beTrue.
    "acting on a window that is gone does nothing"
    panel activate: (X11PanelEntry window: three window).
    self settle.
    (self expect: wm log asArray) to equal: #()
  ]
  testTooLongListAndTitlesAreCut [
    | a |
    self start: '/tmp/wmp-long'.
    a := self app: (String new: 1000 withAll: $x).
    (self expect: (self entryOf: a) title size) to equal: X11Panel maxTitleBytes.
    "a forged client list (any client can write the root): bounded, unknown windows ignored"
    conns first changeProperty: srv root id atom: (self atom: '_NET_CLIENT_LIST') type: 33 format: 32
      data: ((1 to: 300) collect: [:i | 16r7000000 + i]) asArray.
    self settle.
    (self expect: panel entries size) to equal: X11Panel maxWindows
  ]
  "the desktop window: not framed, under every frame, its strut keeps frames off the menu bar and Dock"
  testDesktopWindowIsThePanel [
    | disp session ev one c |
    self start: '/tmp/wmp-desktop'.
    disp := X11Display connection: self connection desktop: true.
    session := DisplaySession on: disp sessionTransport.
    [session openTitle: 'Monolithe' width: 10 height: 10.
     [ev := session nextEvent. ev isArray and: [ev first == #size]] whileFalse.
     self settle.
     (self expect: (wm clients includesKey: disp window)) to beFalse.
     (self expect: (wm docks includesKey: disp window)) to beTrue.
     disp strut: #(0 90 20 0).
     self settle.
     (self expect: wm workarea) to equal: (Rect x: 0 y: 20 width: 310 height: 280).
     one := self app: 'one'.
     c := self clientOf: one.
     wm zoom: c.
     self settle.
     (self expect: ((srv window: c frame) rootX >= 0 and: [(srv window: c frame) rootY >= 20])) to beTrue.
     (self expect: ((srv window: c frame) rootX + (srv window: c frame) width <= 310)) to beTrue.
     "the desktop stays under the frame, and is not in the panel's list"
     (self expect: ((srv root children indexOf: (srv window: disp window)) < (srv root children indexOf: (srv window: c frame)))) to beTrue.
     (self expect: (panel shown collect: [:e | e title]) asArray) to equal: #('one')]
      ensure: [session close]
  ]
  "the hooks of the desktop: native tiles in its Dock, a click activates, the Window menu lists them"
  testDesktopDockShowsNativeWindows [
    <timeout: 600000>
    | one two d dev tile row |
    self start: '/tmp/wmp-dock'.
    one := self app: 'one'.
    two := self app: 'two'.
    dev := NativeCellDevice on: DisplaySession simulated settings: UiSettings new.
    [dev openTitle: 'essai' columns: 70 rows: 40.
     d := Desktop on: (Screen width: 70 height: 40).
     d device: dev.
     d propertyAt: #panel put: panel.
     tile := d dockTiles detect: [:t | (t at: 6) == (self entryOf: one)] ifNone: [nil].
     (self expect: tile notNil) to beTrue.
     (self expect: (tile at: 3)) to equal: #run.
     row := tile first.
     d dockMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: 65 y: row mods: 0)).
     self settle.
     (self expect: panel active) to equal: one window.
     (self expect: ((d windowMenuEntries detect: [:a | a key = (I18n ui: 'Applications X11')] ifNone: [nil]) value collect: [:a | a key]) asArray)
       to equal: #('one' 'two')]
      ensure: [dev close]
  ]
]
