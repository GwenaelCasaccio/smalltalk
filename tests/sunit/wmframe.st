"Frames of the window manager in the Monolithe theme (epic #560, step 4; st/kernel/95-wmframe.st):
 the title tab and the resize bar are the desktop's own PixelLook decorations, incremental paint equals
 a full repaint after title, focus, hover and press changes in both themes, long titles are cut, tiny
 and very wide clients; on the simulated server, the screen after the manager's incremental sends
 equals the screen after a full repaint, Expose is answered from the cache, the boxes act."
TestCase subclass: WmFrameTest [
  | srv conns wm |
  setUp [ conns := OrderedCollection new ]
  tearDown [
    wm isNil ifFalse: [wm connection close].
    conns do: [:c | c close].
    srv isNil ifFalse: [srv close]
  ]
  styleOf: aVariant [ ^WmFrameStyle theme: (MonolitheTheme settings: (UiSettings new variant: aVariant; yourself)) ]
  sum: aForm [ ^DisplaySimulator checksumOf: aForm ]
  frame: aStyle title: t width: w height: h active: a [
    | f |
    f := WmFrame style: aStyle window: 0.
    f title: t. f active: a.
    f width: w height: h.
    ^f
  ]
  "a frame painted at once in the given state"
  fresh: f [
    | g |
    g := WmFrame style: f style window: 0.
    g title: f title. g active: f isActive. g hover: f hover. g pressed: f pressed.
    g width: f width height: f height.
    ^self sum: g form
  ]
  testTabAndBarAreTheDesktopDecorations [
    <timeout: 30000>
    | s f tw img bar |
    s := self styleOf: #platine.
    f := self frame: s title: 'Terminal' width: 400 height: 200 active: true.
    tw := f tabWidth.
    img := s look imageOf: #wtitle width: tw height: s titleHeight data: {'Terminal'. true. true} paper: s desk.
    (self expect: (self sum: (f form copyRect: (Rect x: 0 y: 0 width: tw height: s titleHeight)))) to equal: (self sum: img).
    bar := s look imageOf: #wframe width: 400 height: s bottom data: {#bottom. true} paper: s desk.
    (self expect: (self sum: (f form copyRect: (Rect x: 0 y: 200 - s bottom width: 400 height: s bottom)))) to equal: (self sum: bar).
    "right of the tab: the desk"
    (self expect: (self sum: (f form copyRect: (Rect x: tw y: 0 width: 400 - tw height: s titleHeight))))
      to equal: (self sum: (Form width: 400 - tw height: s titleHeight color: s desk))
  ]
  "incremental paint equals a full repaint, in one theme (each paint of a new size renders the
   theme's images once: a few checks keep the test short)"
  incrementalIn: aVariant [
    | f |
    f := self frame: (self styleOf: aVariant) title: 'one' width: 300 height: 120 active: false.
    f title: 'a longer title, with accents: été'.
    (self expect: (self sum: f form)) to equal: (self fresh: f).
    f active: true. f hover: #close.
    (self expect: (self sum: f form)) to equal: (self fresh: f).
    f hover: nil. f pressed: #zoom.
    (self expect: (self sum: f form)) to equal: (self fresh: f).
    f pressed: nil. f active: false. f width: 200 height: 90.
    (self expect: (self sum: f form)) to equal: (self fresh: f)
  ]
  testIncrementalPaintEqualsFullRepaint [
    "the first paint of a theme rasterizes its fonts (hundreds of millions of instructions)"
    <timeout: 30000>
    self incrementalIn: #platine ]
  testIncrementalPaintEqualsFullRepaintNuit [
    "the first paint of a theme rasterizes its fonts (hundreds of millions of instructions)"
    <timeout: 30000>
    self incrementalIn: #nuit ]
  testThemesDiffer [
    <timeout: 30000>
    | a b |
    a := self frame: (self styleOf: #platine) title: 't' width: 200 height: 80 active: true.
    b := self frame: (self styleOf: #nuit) title: 't' width: 200 height: 80 active: true.
    (self expect: (self sum: a form) = (self sum: b form)) to beFalse
  ]
  testBoxesOnlyOnTheActiveTab [
    <timeout: 30000>
    | s f r |
    s := self styleOf: #platine.
    f := self frame: s title: 'b' width: 300 height: 100 active: false.
    (self expect: (f boxAtX: 6 y: s titleHeight // 2)) to beNil.
    f active: true.
    r := (s boxesIn: f tabWidth zoom: true) collect: [:b | b first].
    (self expect: r) to equal: #(#close #zoom #minimize).
    (s boxesIn: f tabWidth zoom: true) do: [:b |
      (self expect: (f boxAtX: (b at: 2) x + 2 y: (b at: 2) y + 2)) to equal: b first].
    (self expect: (f partAtX: 150 y: 99)) to equal: #resize.
    (self expect: (f partAtX: 150 y: 50)) to equal: #client.
    (self expect: (f partAtX: 299 y: 2)) to equal: #outside
  ]
  testLongTitleIsCut [
    <timeout: 30000>
    | s f t |
    s := self styleOf: #platine.
    t := String new: 10000 withAll: $x.
    f := self frame: s title: t width: 500 height: 60 active: true.
    (self expect: f title size) to equal: s maxTitleBytes.
    (self expect: f tabWidth) to equal: 500.
    "a cut never splits a character"
    f title: (String new: s maxTitleBytes - 1 withAll: $a) , 'é' , 'zz'.
    (self expect: f title size) to equal: s maxTitleBytes - 1.
    (self expect: (self sum: f form)) to equal: (self fresh: f)
  ]
  testTinyAndWideClients [
    <timeout: 30000>
    | s f |
    s := self styleOf: #platine.
    f := self frame: s title: 'tiny' width: (s frameWidthFor: 1) height: (s frameHeightFor: 1) active: true.
    (self expect: {f form width. f form height}) to equal: {s frameWidthFor: 1. s frameHeightFor: 1}.
    (self expect: (self sum: f form)) to equal: (self fresh: f).
    f := self frame: s title: 'wide' width: (s frameWidthFor: 3000) height: (s frameHeightFor: 1) active: false.
    (self expect: f form width) to equal: 3002.
    (self expect: (self sum: f form)) to equal: (self fresh: f)
  ]

  "--- on the simulated server"
  serve: aPath [ srv := X11ServerSimulator listenOn: aPath width: 320 height: 200. ^srv ]
  connection [ | c | c := X11Connection openUnix: srv path. conns add: c. ^c ]
  app: aTitle [ | a | a := X11TestClient on: self connection. a createTitle: aTitle x: 0 y: 0 width: 120 height: 50. ^a ]
  manager [ wm := WindowManager on: (X11Connection openUnix: srv path). wm takeScreen: false. ^wm ]
  settle [
    3 timesRepeat: [
      "a client may leave meanwhile (closed by WM_DELETE_WINDOW)"
      conns do: [:c | c isClosed ifFalse: [[c sync] on: X11ConnectionClosed do: [:e | e return: nil]]].
      wm processEvents]
  ]
  "the screen after the manager sends every frame whole"
  fullScreen [ | s | wm style: wm style. self settle. s := srv checksum. ^s ]
  testScreenEqualsAFullRepaint [
    <timeout: 30000>
    | a b ca before |
    self serve: '/tmp/wmf-screen'.
    self manager.
    a := self app: 'first'. a map. self settle.
    b := self app: 'second'. b map. self settle.
    "focus moves to a by a click; then a new title for b"
    ca := wm clientOf: a window.
    srv pointerX: ca x + 5 y: ca y + wm frameTop + 5. srv press: 1. self settle. srv release: 1. self settle.
    b title: 'second, renamed'. self settle.
    before := srv checksum.
    (self expect: self fullScreen) to equal: before
  ]
  testThemeChangeRepaintsEveryFrame [
    <timeout: 30000>
    | a before |
    self serve: '/tmp/wmf-theme'.
    self manager.
    a := self app: 'themed'. a map. self settle.
    before := srv checksum.
    wm style: (self styleOf: #nuit). self settle.
    (self expect: srv checksum = before) to beFalse.
    before := srv checksum.
    (self expect: self fullScreen) to equal: before
  ]
  testExposeIsAnsweredFromTheCache [
    <timeout: 30000>
    | a c before |
    self serve: '/tmp/wmf-expose'.
    self manager.
    a := self app: 'e'. a map. self settle.
    c := wm clientOf: a window.
    before := srv checksum.
    "the server clears the frame to its background and asks for it again"
    wm connection clearArea: c frame x: 0 y: 0 width: 0 height: 0 exposures: true.
    self settle.
    (self expect: srv checksum) to equal: before
  ]
  testBoxesAct [
    <timeout: 30000>
    | a c box p |
    self serve: '/tmp/wmf-boxes'.
    self manager.
    a := self app: 'boxes'. a map. self settle.
    a start.
    c := wm clientOf: a window.
    box := [:name | ((wm style boxesIn: c decor tabWidth zoom: c decor zoom) detect: [:b | b first == name]) at: 2].
    "zoom: the whole screen, and back"
    p := box value: #zoom.
    srv pointerX: c x + p x + 2 y: c y + p y + 2. srv press: 1. self settle.
    (self expect: c decor pressed) to equal: #zoom.
    srv release: 1. self settle.
    (self expect: {c x. c y. wm style frameWidthFor: c width}) to equal: #(0 0 320).
    p := box value: #zoom.
    srv pointerX: c x + p x + 2 y: c y + p y + 2. srv press: 1. self settle. srv release: 1. self settle.
    (self expect: c width) to equal: 120.
    "a press that leaves the box does nothing"
    p := box value: #minimize.
    srv pointerX: c x + p x + 2 y: c y + p y + 2. srv press: 1. self settle.
    srv pointerX: c x + 60 y: c y + 40. srv release: 1. self settle.
    (self expect: c isIconic) to beFalse.
    (self expect: c decor pressed) to beNil.
    "the resize bar changes the pointer"
    srv pointerX: c x + 60 y: c y + (wm style frameHeightFor: c height) - 2. self settle.
    (self expect: c pointerPart) to equal: #resize.
    "close: WM_DELETE_WINDOW"
    p := box value: #close.
    srv pointerX: c x + p x + 2 y: c y + p y + 2. srv press: 1. self settle. srv release: 1. self settle.
    self settle.
    (self expect: a wasDeleted) to beTrue
  ]
]
