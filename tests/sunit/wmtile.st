"Workspaces and tiling of the window manager (epic #560, step 8; st/kernel/95-wmtile.st), on the
 simulated X server: switching maps and unmaps the right frames (the screen comes back the same),
 sticky windows, moving windows, the panel's workspace menu; tiles equal to the desktop's Tile on
 the same tree, dialogs and fixed-size windows floating, size hints leaving gaps, the floating
 geometry given back; the stored layout restored by a new manager, a malformed one ignored."
Object subclass: WmTileProbe [
  | name bounds |
  WmTileProbe class >> named: s [ ^self new setName: s ]
  setName: s [ name := s ]
  bounds [ ^bounds ]
  bounds: r [ bounds := r ]
  title [ ^name ]
]

TestCase subclass: WmTileTest [
  | srv conns wm |
  "frames painted for the first time render the theme's images (tens of millions of instructions)"
  WmTileTest class >> defaultTimeoutMs [ ^60000 ]
  setUp [ conns := OrderedCollection new ]
  tearDown [
    wm isNil ifFalse: [wm connection close].
    conns do: [:c | c close].
    srv isNil ifFalse: [srv close]
  ]
  start: aPath [
    srv := X11ServerSimulator listenOn: aPath width: 400 height: 300.
    self connection.
    self manager
  ]
  manager [
    wm := WindowManager on: (X11Connection openUnix: srv path).
    wm takeScreen: false.
    self settle
  ]
  connection [ | c | c := X11Connection openUnix: srv path. conns add: c. ^c ]
  client: aTitle [ | a | a := X11TestClient on: self connection. a createTitle: aTitle x: 10 y: 10 width: 100 height: 60. ^a ]
  app: aTitle [ | a | a := self client: aTitle. a map. self settle. ^a ]
  settle [
    3 timesRepeat: [
      conns do: [:c | c isClosed ifFalse: [[c sync] on: X11ConnectionClosed do: [:e | e return: nil]]].
      wm processEvents]
  ]
  atom: aName [ ^conns first internAtom: aName ]
  cardinals: aName of: w [ ^(conns first getProperty: w atom: (self atom: aName) type: 0 maxBytes: 65536) cardinals asArray ]
  clientOf: a [ ^wm clients at: a window ]
  frameShown: a [ ^(srv window: (self clientOf: a) frame) isMapped ]
  frameRect: a [ | f | f := srv window: (self clientOf: a) frame. ^Rect x: f rootX y: f rootY width: f width height: f height ]
  rootMessage: aName data: values [ (X11TestClient on: conns first) sendRoot: aName window: srv root id data: values. self settle ]
  "the tree as nested arrays of titles, orientations and weights"
  shapeOf: t [
    t isNil ifTrue: [^nil].
    t isLeaf ifTrue: [^t window title].
    ^{t orientation. t weights asArray. (t kids collect: [:k | self shapeOf: k]) asArray}
  ]

  testSwitchingWorkspacesMapsTheRightFrames [
    | one two three before |
    self start: '/tmp/wmt-switch'.
    (self expect: (self cardinals: '_NET_NUMBER_OF_DESKTOPS' of: srv root id)) to equal: #(4).
    (self expect: (self cardinals: '_NET_CURRENT_DESKTOP' of: srv root id)) to equal: #(0).
    one := self app: 'one'.
    two := self app: 'two'.
    (self expect: (self cardinals: '_NET_WM_DESKTOP' of: one window)) to equal: #(0).
    before := srv checksum.
    wm switchToDesk: 1. self settle.
    (self expect: {self frameShown: one. self frameShown: two}) to equal: {false. false}.
    (self expect: (self cardinals: '_NET_CURRENT_DESKTOP' of: srv root id)) to equal: #(1).
    "WM_STATE stays Normal on a hidden workspace (EWMH)"
    (self expect: (self clientOf: one) state) to equal: 1.
    (self expect: wm focused) to beNil.
    three := self app: 'three'.
    (self expect: (self cardinals: '_NET_WM_DESKTOP' of: three window)) to equal: #(1).
    (self expect: wm focused) to beIdenticalTo: (self clientOf: three).
    "a pager switches back: the screen is the one left, the focus the last one there"
    self rootMessage: '_NET_CURRENT_DESKTOP' data: #(0 0 0 0 0).
    (self expect: {self frameShown: one. self frameShown: two. self frameShown: three}) to equal: {true. true. false}.
    (self expect: wm focused) to beIdenticalTo: (self clientOf: two).
    (self expect: srv checksum) to equal: before.
    "out of range: nothing"
    self rootMessage: '_NET_CURRENT_DESKTOP' data: #(9 0 0 0 0).
    (self expect: wm currentDesk) to equal: 0.
    "the keyboard: Ctrl-Alt-Right and Left"
    srv key: 16rFF53 mods: 12. self settle.
    (self expect: wm currentDesk) to equal: 1.
    srv key: 16rFF51 mods: 12. srv key: 16rFF51 mods: 12. self settle.
    (self expect: wm currentDesk) to equal: 3.
    (self expect: wm log asArray) to equal: #()
  ]
  testStickyAndMovedWindows [
    | one two three |
    self start: '/tmp/wmt-sticky'.
    one := self app: 'one'.
    two := self app: 'two'.
    one sendRoot: '_NET_WM_DESKTOP' data: {WindowManager stickyDesk. 2. 0. 0. 0}. self settle.
    two sendRoot: '_NET_WM_DESKTOP' data: #(2 2 0 0 0). self settle.
    (self expect: (self cardinals: '_NET_WM_DESKTOP' of: one window)) to equal: {WindowManager stickyDesk}.
    (self expect: {self frameShown: one. self frameShown: two}) to equal: {true. false}.
    wm switchToDesk: 2. self settle.
    (self expect: {self frameShown: one. self frameShown: two}) to equal: {true. true}.
    wm switchToDesk: 3. self settle.
    (self expect: {self frameShown: one. self frameShown: two}) to equal: {true. false}.
    "a window that asks for a workspace before it is mapped goes there"
    three := self client: 'three'.
    three set: '_NET_WM_DESKTOP' type: 6 format: 32 data: #(1).
    three map. self settle.
    (self expect: (self clientOf: three) desk) to equal: 1.
    (self expect: (self frameShown: three)) to beFalse.
    "a bad workspace: logged once, nothing moves"
    two sendRoot: '_NET_WM_DESKTOP' data: #(7 2 0 0 0). self settle.
    (self expect: (self clientOf: two) desk) to equal: 2.
    (self expect: wm log asArray) to equal: {'malformed _NET_WM_DESKTOP message of ' , two window printString}.
    "the focused window sent to the next workspace with the keyboard (Ctrl-Alt-Shift-Right)"
    wm switchToDesk: 2. self settle.
    wm focus: (self clientOf: two). self settle.
    srv key: 16rFF53 mods: 13. self settle.
    (self expect: (self clientOf: two) desk) to equal: 3.
    (self expect: (self frameShown: two)) to beFalse.
    (self expect: wm focused == (self clientOf: two)) to beFalse.
    "fewer workspaces: the windows of the removed ones go to the last one kept"
    self rootMessage: '_NET_NUMBER_OF_DESKTOPS' data: #(2 0 0 0 0).
    (self expect: wm workspaces size) to equal: 2.
    (self expect: (self clientOf: two) desk) to equal: 1.
    (self expect: wm currentDesk) to equal: 1.
    (self expect: (self cardinals: '_NET_WORKAREA' of: srv root id) size) to equal: 8.
    self rootMessage: '_NET_NUMBER_OF_DESKTOPS' data: #(17 0 0 0 0).
    (self expect: wm workspaces size) to equal: 2
  ]
  testPanelSwitchesWorkspaces [
    | one panel es |
    self start: '/tmp/wmt-panel'.
    one := self app: 'one'.
    panel := X11Panel on: self connection desktop: nil own: 0.
    panel attach.
    es := panel workspaceMenuEntries.
    (self expect: (es collect: [:a | a key]) asArray) to equal: #('1 ✓' '2' '3' '4').
    (es at: 3) value value.
    self settle. panel processEvents.
    (self expect: wm currentDesk) to equal: 2.
    (self expect: panel current) to equal: 2.
    (self expect: panel shown isEmpty) to beTrue.
    (self expect: (panel workspaceMenuEntries collect: [:a | a key]) asArray) to equal: #('1' '2' '3 ✓' '4')
  ]
  testTilesAreTheDesktopsTile [
    | one two three a b c t rects floating before |
    self start: '/tmp/wmt-tile'.
    one := self app: 'one'.
    two := self app: 'two'.
    floating := {self frameRect: one. self frameRect: two}.
    before := srv checksum.
    "Super-T"
    srv key: 116 mods: 64. self settle.
    (self expect: wm workspace isTiling) to beTrue.
    three := self app: 'three'.
    "the same insertions on Tile: next to the focused window, in the work area"
    a := WmTileProbe named: 'one'. b := WmTileProbe named: 'two'. c := WmTileProbe named: 'three'.
    t := Tile insert: a after: nil into: nil in: wm workarea.
    t := Tile insert: b after: a into: t in: wm workarea.
    t := Tile insert: c after: b into: t in: wm workarea.
    t layoutIn: wm workarea.
    (self expect: (self shapeOf: wm workspace tiles)) to equal: (self shapeOf: t).
    rects := {a bounds. b bounds. c bounds}.
    (self expect: {self frameRect: one. self frameRect: two. self frameRect: three}) to equal: rects.
    "Super-R turns the split around the focused window"
    srv key: 114 mods: 64. self settle.
    (t leafFor: c) parent orientation: ((t leafFor: c) parent isHorizontal ifTrue: [#vertical] ifFalse: [#horizontal]).
    t layoutIn: wm workarea.
    (self expect: (self shapeOf: wm workspace tiles)) to equal: (self shapeOf: t).
    (self expect: {self frameRect: one. self frameRect: two. self frameRect: three}) to equal: {a bounds. b bounds. c bounds}.
    "a tiled window keeps its tile against ConfigureRequest"
    three configureX: 0 y: 0 width: 30 height: 30. self settle.
    (self expect: (self frameRect: three)) to equal: c bounds.
    "focus moves between tiles (Super-Up: the window above)"
    srv key: 16rFF52 mods: 64. self settle.
    (self expect: wm focused) to beIdenticalTo: (self clientOf: two).
    "a window that goes leaves its tile to the others"
    three destroy. self settle.
    t := Tile remove: c from: t. t layoutIn: wm workarea.
    (self expect: {self frameRect: one. self frameRect: two}) to equal: {a bounds. b bounds}.
    "floating again: the geometry before tiling, the same screen"
    srv key: 116 mods: 64. self settle.
    (self expect: {self frameRect: one. self frameRect: two}) to equal: floating.
    wm focus: (self clientOf: two). self settle.
    (self expect: srv checksum) to equal: before.
    (self expect: wm log asArray) to equal: #()
  ]
  testDialogsAndFixedSizeWindowsFloat [
    | one dialog fixed typed sticky leaves |
    self start: '/tmp/wmt-float'.
    wm toggleTiling.
    one := self app: 'one'.
    dialog := self client: 'dialog'. dialog transientFor: one window. dialog map. self settle.
    fixed := self client: 'fixed'. fixed sizeHints: {#min -> #(80 50). #max -> #(80 50)}. fixed map. self settle.
    typed := self client: 'utility'.
    typed set: '_NET_WM_WINDOW_TYPE' type: 4 format: 32 data: {self atom: '_NET_WM_WINDOW_TYPE_UTILITY'}.
    typed map. self settle.
    sticky := self app: 'sticky'.
    sticky sendRoot: '_NET_WM_DESKTOP' data: {WindowManager stickyDesk. 2. 0. 0. 0}. self settle.
    leaves := OrderedCollection new.
    wm workspace tiles leavesInto: leaves.
    (self expect: (leaves collect: [:l | l window title]) asArray) to equal: #('one').
    (self expect: (self frameRect: one)) to equal: wm workarea.
    (self expect: (self frameRect: fixed) width) to equal: ((wm styleOf: (self clientOf: fixed)) frameWidthFor: 80).
    "fullscreen leaves the tiling, and comes back"
    one sendRoot: '_NET_WM_STATE' data: {1. self atom: '_NET_WM_STATE_FULLSCREEN'. 0. 1. 0}. self settle.
    (self expect: wm workspace tiles) to beNil.
    one sendRoot: '_NET_WM_STATE' data: {0. self atom: '_NET_WM_STATE_FULLSCREEN'. 0. 1. 0}. self settle.
    (self expect: (self frameRect: one)) to equal: wm workarea.
    "minimized: out of the tiling; restored: back in"
    wm iconify: (self clientOf: one). self settle.
    (self expect: wm workspace tiles) to beNil.
    wm deiconify: (self clientOf: one). self settle.
    (self expect: (self frameRect: one)) to equal: wm workarea
  ]
  testSizeHintsLeaveGaps [
    | one two c st inner |
    self start: '/tmp/wmt-hints'.
    wm toggleTiling.
    one := self client: 'term'.
    one sizeHints: {#inc -> #(7 13). #base -> #(4 6)}.
    one map. self settle.
    two := self app: 'two'.
    c := self clientOf: one.
    st := wm styleOf: c.
    inner := c tileRect.
    (self expect: c width - 4 \\ 7) to equal: 0.
    (self expect: c height - 6 \\ 13) to equal: 0.
    (self expect: (st frameWidthFor: c width) <= inner width) to beTrue.
    (self expect: (st frameHeightFor: c height) <= inner height) to beTrue.
    (self expect: inner width - (st frameWidthFor: c width) < 7) to beTrue.
    (self expect: inner height - (st frameHeightFor: c height) < 13) to beTrue
  ]
  testLayoutSurvivesARestart [
    | one two three shape rects |
    self start: '/tmp/wmt-restart'.
    self rootMessage: '_NET_NUMBER_OF_DESKTOPS' data: #(3 0 0 0 0).
    wm toggleTiling.
    one := self app: 'one'.
    two := self app: 'two'.
    three := self app: 'three'.
    wm rotateFocusedSplit. self settle.
    three sendRoot: '_NET_WM_DESKTOP' data: #(2 2 0 0 0). self settle.
    shape := self shapeOf: wm workspace tiles.
    rects := {self frameRect: one. self frameRect: two}.
    wm stop. wm connection close.
    self manager.
    (self expect: wm workspaces size) to equal: 3.
    (self expect: wm workspace isTiling) to beTrue.
    (self expect: (self shapeOf: wm workspace tiles)) to equal: shape.
    (self expect: {self frameRect: one. self frameRect: two}) to equal: rects.
    (self expect: (self clientOf: three) desk) to equal: 2.
    (self expect: (self frameShown: three)) to beFalse.
    (self expect: wm log asArray) to equal: #()
  ]
  "malformed stored layouts: ignored, logged, the defaults used"
  testMalformedLayoutsAreIgnored [
    | bad |
    self start: '/tmp/wmt-bad'.
    bad := {#(). #(2 0 4 0 0 0 0). #(1 0 0). #(1 0 17). #(1 5 4 0 0 0 0 0 0 0 0). #(1 0 1 2 0). #(1 0 1 1 7).
      #(1 0 1 1 2 0 1 5 1 1 0). #(1 0 1 1 2 0 2 0 1 1 1 1 2). #(1 0 1 1 2 0 2 1 1 1 1 0). #(1 0 1 0 0 9).
      #(1 0 1 1 2 3 2 1 1 1 1 1 2)}.
    bad do: [:data |
      wm stop. wm connection close.
      conns first changeProperty: srv root id atom: (self atom: '_ST_WM_LAYOUT') type: 6 format: 32 data: data.
      conns first sync.
      self manager.
      (self expect: wm workspaces size) to equal: 4.
      (self expect: (wm workspaces anySatisfy: [:w | w isTiling])) to beFalse.
      (self expect: (wm log anySatisfy: [:l | l startsWith: 'malformed _ST_WM_LAYOUT'])) to beTrue]
  ]
  testLayoutBounds [
    | deep wide |
    "depth: maxDepth nested splits pass, one more does not"
    deep := [:d | | out |
      out := OrderedCollection withAll: #(1 0 1 1).
      d timesRepeat: [out addAll: #(2 0 2 1 1 1 9)].
      out add: 1; add: 9.
      out asArray].
    (self expect: (WmLayout decode: (deep value: WmLayout maxDepth)) first) to equal: 0.
    (self expect: [WmLayout decode: (deep value: WmLayout maxDepth + 1)]) to raise: X11Error.
    wide := [:n | (OrderedCollection withAll: {1. 0. 1. 1. 2. 0. n}) addAll: ((1 to: n) collect: [:i | 1]); addAll: ((1 to: n) inject: #() into: [:acc :i | acc , {1. i}]); yourself].
    (self expect: ((WmLayout decode: (wide value: WmLayout maxKids) asArray) at: 2) size) to equal: 1.
    (self expect: [WmLayout decode: (wide value: WmLayout maxKids + 1) asArray]) to raise: X11Error.
    (self expect: (WmLayout decode: {1. 0. 1. 1. 2. 0. 2. WmLayout maxWeight. 1. 1. 5. 1. 6}) first) to equal: 0.
    (self expect: [WmLayout decode: {1. 0. 1. 1. 2. 0. 2. WmLayout maxWeight + 1. 1. 1. 5. 1. 6}]) to raise: X11Error.
    (self expect: [WmLayout decode: (Array new: WmLayout maxCardinals + 1 withAll: 0)]) to raise: X11Error.
    (self expect: [WmLayout decode: #(1 0 1 1 1 -3)]) to raise: X11Error.
    "a tree over windows that are gone or repeated: what remains"
    (self expect: (WmLayout tileOf: #(#split #horizontal #(1 1) #(#(#leaf 5) #(#leaf 5))) clients: [:w | nil])) to beNil
  ]
]
