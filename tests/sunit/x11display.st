"The display helper's protocol over X11 (epic #560, step 7; st/kernel/95-wmdisplay.st), on the
 simulated X server: the window holds the image the helper would hold (same checksums as
 DisplaySimulator), X input becomes the helper's events, the keysym table is bounded, the desktop
 itself paints the same pixels over X as over the simulated helper."
TestCase subclass: X11DisplayTest [
  | srv conns disp session |
  setUp [ conns := OrderedCollection new ]
  tearDown [
    session isNil ifFalse: [session close].
    conns do: [:c | c close].
    srv isNil ifFalse: [srv close]
  ]
  serve: aPath [ srv := X11ServerSimulator listenOn: aPath width: 320 height: 200. ^srv ]
  connection [ | c | c := X11Connection openUnix: srv path. conns add: c. ^c ]
  "a display on the simulated server, its window opened (w × h)"
  open: aPath width: w height: h desktop: aBool [
    | ev |
    self serve: aPath.
    disp := X11Display connection: self connection desktop: aBool.
    session := DisplaySession on: disp sessionTransport.
    session openTitle: 'Monolithe' width: w height: h.
    [ev := session nextEvent. ev isArray and: [ev first == #size]] whileFalse.
    session sync.
    ^ev
  ]
  sum: aForm [ ^DisplaySimulator checksumOf: aForm ]
  windowSum [ ^self sum: (srv window: disp window) form ]
  pattern: w height: h [
    | f |
    f := Form width: w height: h color: 16r336699.
    f fill: (Rect x: 3 y: 4 width: 20 height: 9) color: 16rFFCC00.
    f fill: (Rect x: w - 7 y: h - 5 width: 7 height: 5) color: 16r00FF00.
    ^f
  ]
  "the next event that is not a size or focus change"
  nextInput [
    | ev |
    [ev := session nextEvent. ev isArray and: [ev first == #focus]] whileTrue.
    ^ev
  ]

  testKeyTable [
    (self expect: (X11Display keyOf: 16rFF0D)) to equal: {'Return'. 0}.
    (self expect: (X11Display keyOf: 16rFFC9)) to equal: {'F12'. 0}.
    (self expect: (X11Display keyOf: 97)) to equal: {'a'. 97}.
    (self expect: (X11Display keyOf: 32)) to equal: {' '. 32}.
    (self expect: (X11Display keyOf: 233)) to equal: {String fromCodePoints: #(233). 233}.
    (self expect: (X11Display keyOf: 16r010020AC)) to equal: {String fromCodePoints: #(8364). 8364}.
    (self expect: (X11Display keyOf: 16r0110FFFF) last) to equal: 16r10FFFF.
    "unknown, out of range, surrogates, controls: dropped"
    #(0 -1 31 127 159 16rFE50 16r01000041 16r0100D800 16r0100DFFF 16r01110000 16rFFFFFFFF) do: [:k |
      (self expect: (X11Display keyOf: k)) to beNil].
    (self expect: (X11Display keyOf: 'a')) to beNil.
    (self expect: (X11Display keyOf: nil)) to beNil
  ]
  testWindowHoldsTheImage [
    | ev f |
    ev := self open: '/tmp/x11d-image' width: 64 height: 40 desktop: false.
    (self expect: ev) to equal: #(#size 64 40 1).
    (self expect: session version) to equal: 1.
    f := self pattern: 64 height: 40.
    session show: f rect: f bounds; present.
    session sync.
    (self expect: session remoteChecksum) to equal: (self sum: f).
    (self expect: self windowSum) to equal: (self sum: f).
    "a damaged band only"
    f fill: (Rect x: 10 y: 30 width: 30 height: 4) color: 16rFF0000.
    session show: f rect: (Rect x: 10 y: 30 width: 30 height: 4).
    session sync.
    (self expect: self windowSum) to equal: (self sum: f).
    "a scroll: the window follows the helper's image"
    session scroll: (Rect x: 0 y: 0 width: 64 height: 40) dx: 0 dy: -8.
    session sync.
    (self expect: self windowSum) to equal: session remoteChecksum.
    "the window's name and class, and no desktop type"
    (self expect: ((srv window: disp window) properties keys anySatisfy: [:a | a = (conns first internAtom: '_NET_WM_WINDOW_TYPE')])) to beFalse.
    (self expect: (conns first getProperty: disp window atom: 39 type: 0 maxBytes: 100) value) to equal: 'Monolithe'
  ]
  testExposeIsAnsweredFromTheImage [
    | f |
    self open: '/tmp/x11d-expose' width: 50 height: 30 desktop: false.
    f := self pattern: 50 height: 30.
    session show: f rect: f bounds.
    session sync.
    (srv window: disp window) form fill: (Rect x: 0 y: 0 width: 50 height: 30) color: 0.
    conns first clearArea: disp window x: 0 y: 0 width: 0 height: 0 exposures: true.
    conns first sync.
    session sync.
    (self expect: self windowSum) to equal: (self sum: f)
  ]
  testInputBecomesTheHelpersEvents [
    | ev m |
    self open: '/tmp/x11d-input' width: 100 height: 80 desktop: false.
    srv pointerX: 30 y: 20.
    m := MouseEvent from: self nextInput.
    (self expect: {m action. m x. m y}) to equal: #(2 30 20).
    srv press: 1.
    m := MouseEvent from: self nextInput.
    (self expect: {m button. m action. m x. m y}) to equal: #(0 0 30 20).
    srv release: 1.
    (self expect: (MouseEvent from: self nextInput) action) to equal: 1.
    srv press: 3. srv release: 3.
    (self expect: (MouseEvent from: self nextInput) button) to equal: 2.
    self nextInput.
    "wheel: one notch per press of buttons 4-7"
    srv press: 5. srv release: 5.
    (self expect: (MouseEvent from: self nextInput) button) to equal: 5.
    "keys: plain, Shift (the second column), Ctrl, a named key"
    srv key: 97.
    (self expect: self nextInput) to equal: 97.
    srv key: 97 mods: 1.
    (self expect: self nextInput) to equal: 65.
    srv key: 97 mods: 4.
    (self expect: self nextInput) to equal: 97 + 67108864.
    srv key: 16rFF0D.
    (self expect: self nextInput) to equal: 13.
    "Caps Lock: the other column of a letter"
    srv key: 98 mods: 2.
    (self expect: self nextInput) to equal: 66.
    "a modifier alone gives nothing; the next key comes through"
    srv key: 16rFFE1.
    srv key: 16rFF1B.
    (self expect: self nextInput) to equal: 27
  ]
  testResizeAndClose [
    | ev c |
    self open: '/tmp/x11d-resize' width: 100 height: 80 desktop: false.
    c := conns first.
    c configure: disp window x: 0 y: 0 width: 150 height: 90.
    c sync.
    [ev := session nextEvent. ev isArray and: [ev first == #size]] whileFalse.
    (self expect: ev) to equal: #(#size 150 90 1).
    (self expect: session remoteChecksum) to equal: (self sum: (srv window: disp window) form).
    "WM_DELETE_WINDOW from the window manager: the helper's close"
    c sendClientMessage: (c internAtom: 'WM_PROTOCOLS') to: disp window data: {c internAtom: 'WM_DELETE_WINDOW'. 0. 0. 0. 0}.
    [ev := session nextEvent. ev isArray and: [ev first == #close]] whileFalse.
    (self expect: ev) to equal: #(#close)
  ]
  testServerGoneClosesTheSession [
    | ev |
    self open: '/tmp/x11d-gone' width: 40 height: 30 desktop: false.
    srv close. srv := nil.
    [ev := session nextEvent. ev isArray and: [ev first == #close]] whileFalse.
    (self expect: ev) to equal: #(#close)
  ]
  testDesktopWindowCoversTheScreen [
    | ev c ty |
    ev := self open: '/tmp/x11d-desk' width: 100 height: 80 desktop: true.
    (self expect: ev) to equal: #(#size 320 200 1).
    c := conns first.
    ty := (c getProperty: disp window atom: (c internAtom: '_NET_WM_WINDOW_TYPE') type: 4 maxBytes: 4) cardinals asArray.
    (self expect: ty) to equal: {c internAtom: '_NET_WM_WINDOW_TYPE_DESKTOP'}.
    "a click gives it the keyboard focus"
    srv pointerX: 5 y: 5. srv press: 1. srv release: 1.
    session sync.
    (self expect: srv focus) to equal: disp window.
    disp strut: #(0 90 20 0).
    c sync.
    (self expect: (c getProperty: disp window atom: (c internAtom: '_NET_WM_STRUT_PARTIAL') type: 6 maxBytes: 48) cardinals asArray)
      to equal: #(0 90 20 0 0 199 0 199 0 319 0 319)
  ]
  "the Monolithe desktop over X: the window holds what the desktop painted, as the simulated helper"
  testDesktopPaintsTheSamePixels [
    <timeout: 600000>
    | dev d |
    self serve: '/tmp/x11d-desktop'.
    disp := X11Display connection: self connection desktop: false.
    dev := NativeCellDevice on: (DisplaySession on: disp sessionTransport) settings: UiSettings new.
    [dev openTitle: 'essai' columns: 40 rows: 14.
     d := Desktop on: (Screen width: 40 height: 14).
     d device: dev.
     d refresh.
     dev session sync.
     (self expect: dev session remoteChecksum) to equal: (self sum: dev painter form).
     (self expect: self windowSum) to equal: (self sum: dev painter form).
     d open: (TextView new text: 'one
two'; yourself) title: 'Text'.
     d refresh.
     dev session sync.
     (self expect: self windowSum) to equal: (self sum: dev painter form)]
      ensure: [dev close]
  ]
]
