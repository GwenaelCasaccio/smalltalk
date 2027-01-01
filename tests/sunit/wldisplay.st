"The display helper's protocol over Wayland (epic #616, step 12; st/kernel/95-wlzdisplay.st), on
 our compositor: the window's surface holds the image the helper would hold (same checksums as
 DisplaySimulator), the seat's input becomes the helper's events, keysym names are read through a
 bounded table, and with the compositor's desktop app id the window is the session's desktop: at the
 origin, the size of the output, under every other window, its panel taken off the work area."
TestCase subclass: WlDisplayTest [
  | output server disp session clients seen |
  setUp [ clients := OrderedCollection new. seen := OrderedCollection new ]
  tearDown [
    session isNil ifFalse: [[session close] on: Error do: [:e | e return: nil]].
    disp isNil ifFalse: [disp close].
    clients do: [:c | c close].
    server isNil ifFalse: [server stop]
  ]
  serve: aName [ ^self serve: aName width: 320 height: 200 ]
  serve: aName width: w height: h [
    output := WlHeadlessOutput width: w height: h.
    server := WlServer listenOn: '/tmp/' , aName output: output.
    server beManual; background: 16r101010; start.
    ^server
  ]
  locked: aBlock [ ^server lock critical: aBlock ]
  "a display on the compositor, its window opened (w x h asked); the first #size event"
  open: aName width: w height: h appId: anAppId [
    | ev |
    self serve: aName.
    disp := WlDisplay connectTo: server path appId: (anAppId ifNil: [server desktopAppId]).
    session := DisplaySession on: disp sessionTransport.
    session openTitle: 'Monolithe' width: w height: h.
    [ev := session nextEvent. ev isArray and: [ev first == #size]] whileFalse.
    session sync.
    self settle.
    ^ev
  ]
  "the compositor has handled what the display sent"
  settle [ 20 timesRepeat: [(Delay forMilliseconds: 2) wait] ]
  window [ ^self locked: [server shell windows detect: [:w | w surface id = disp surfaceId] ifNone: [nil]] ]
  sum: aForm [ ^DisplaySimulator checksumOf: aForm ]
  surfaceSum [ ^self sum: self window surface image ]
  pattern: w height: h [
    | f |
    f := Form width: w height: h color: 16r336699.
    f fill: (Rect x: 3 y: 4 width: 20 height: 9) color: 16rFFCC00.
    f fill: (Rect x: w - 7 y: h - 5 width: 7 height: 5) color: 16r00FF00.
    ^f
  ]
  "the next event (an error after 2 s: the test says which input was lost)"
  nextEvent [
    | ev tries |
    tries := 0.
    [(ev := session pollEvent) isNil] whileTrue: [
      tries := tries + 1. tries > 1000 ifTrue: [^self error: 'no event after ' , seen printString , ' keymap ' , (disp keymap ifNil: [0] ifNotNil: [:k | k size]) printString].
      (Delay forMilliseconds: 2) wait].
    seen add: ev.
    ^ev
  ]
  nextInput [
    | ev |
    [ev := self nextEvent. ev isArray and: [ev first == #focus or: [ev first == #size]]] whileTrue.
    ^ev
  ]
  "the next input that is not a pointer motion (enter and motion both move it)"
  nextPress [
    | ev |
    [ev := self nextInput. (Key isMouse: ev) and: [(MouseEvent from: ev) action = 2]] whileTrue.
    ^ev
  ]
  testKeyTable [
    (self expect: (WlDisplay keyOf: 'a')) to equal: #('a' 97).
    (self expect: (WlDisplay keyOf: 'Return')) to equal: #('Return' 0).
    (self expect: (WlDisplay keyOf: 'Prior')) to equal: #('Page_Up' 0).
    (self expect: (WlDisplay keyOf: 'F12')) to equal: #('F12' 0).
    (self expect: (WlDisplay keyOf: 'space')) to equal: #(' ' 32).
    (self expect: (WlDisplay keyOf: 'ampersand')) to equal: #('&' 38).
    (self expect: (WlDisplay keyOf: 'asciitilde')) to equal: #('~' 126).
    (self expect: (WlDisplay keyOf: 'eacute')) to equal: {String fromCodePoints: #(233). 233}.
    (self expect: (WlDisplay keyOf: 'ydiaeresis') last) to equal: 255.
    (self expect: (WlDisplay keyOf: 'EuroSign') last) to equal: 8364.
    (self expect: (WlDisplay keyOf: 'U20AC') last) to equal: 8364.
    (self expect: (WlDisplay keyOf: 'U10FFFF') last) to equal: 16r10FFFF.
    (self expect: (WlDisplay keyOf: 'é')) to equal: {'é'. 233}.
    "unknown, out of range, surrogates, controls, not names: dropped"
    #('NoSymbol' 'dead_acute' 'U110000' 'UD800' 'U7F' 'U1F' 'Uzzzz' '' nil 42) do: [:k |
      (self expect: (WlDisplay keyOf: k)) to beNil].
    (self expect: (WlDisplay keyOf: (String new: 41 withAll: $a))) to beNil
  ]
  testWindowHoldsTheImage [
    | ev f w |
    ev := self open: 'wld-image' width: 64 height: 40 appId: 'test'.
    (self expect: ev) to equal: #(#size 64 40 1).
    (self expect: session version) to equal: 1.
    f := self pattern: 64 height: 40.
    session show: f rect: f bounds; present.
    session sync. self settle.
    (self expect: session remoteChecksum) to equal: (self sum: f).
    (self expect: self surfaceSum) to equal: (self sum: f).
    "a damaged band only"
    f fill: (Rect x: 10 y: 30 width: 30 height: 4) color: 16rFF0000.
    session show: f rect: (Rect x: 10 y: 30 width: 30 height: 4).
    session sync. self settle.
    (self expect: self surfaceSum) to equal: (self sum: f).
    "a scroll"
    session scroll: (Rect x: 0 y: 0 width: 64 height: 40) dx: 0 dy: -8.
    session sync. self settle.
    (self expect: self surfaceSum) to equal: session remoteChecksum.
    w := self window.
    (self expect: w title) to equal: 'Monolithe'.
    (self expect: w appId) to equal: 'test'.
    (self expect: w isDesktop) to beFalse
  ]
  testInputBecomesTheHelpersEvents [
    | w m |
    self open: 'wld-input' width: 100 height: 80 appId: 'test'.
    w := self window.
    self locked: [server seat pointerX: w x + 30 y: w y + 20].
    m := MouseEvent from: self nextInput.
    (self expect: {m action. m x. m y}) to equal: #(2 30 20).
    self locked: [server seat button: 1 pressed: true].
    m := MouseEvent from: self nextPress.
    (self expect: {m button. m action. m x. m y}) to equal: #(0 0 30 20).
    self locked: [server seat button: 1 pressed: false].
    (self expect: (MouseEvent from: self nextPress) action) to equal: 1.
    self locked: [server seat axisX: 0 y: 1].
    (self expect: (MouseEvent from: self nextPress) button) to equal: 5.
    "keys: plain, Shift, a named key, a Latin-1 one"
    self locked: [server seat keyName: 'a' codepoint: 97 pressed: true; keyName: 'a' codepoint: 97 pressed: false].
    (self expect: self nextPress) to equal: 97.
    self locked: [server seat keyName: 'Return' codepoint: 13 pressed: true; keyName: 'Return' codepoint: 13 pressed: false].
    (self expect: self nextPress) to equal: 13.
    self locked: [server seat keyName: 'eacute' codepoint: 233 pressed: true; keyName: 'eacute' codepoint: 233 pressed: false].
    (self expect: self nextPress) to equal: 233
  ]
  testResizeAndClose [
    | ev w |
    self open: 'wld-resize' width: 100 height: 80 appId: 'test'.
    w := self window.
    self locked: [server shell maximize: w. server flushAll].
    [ev := session nextEvent. ev isArray and: [ev first == #size]] whileFalse.
    (self expect: ev) to equal: {#size. 320 - w insets first - (w insets at: 3). 200 - (w insets at: 2) - (w insets at: 4). 1}.
    session sync. self settle.
    (self expect: self surfaceSum) to equal: session remoteChecksum.
    self locked: [w close. server flushAll].
    [ev := session nextEvent. ev isArray and: [ev first == #close]] whileFalse.
    (self expect: ev) to equal: #(#close)
  ]
  "the compositor's desktop app id: the desktop of the session"
  testDesktop [
    | ev c s top w |
    ev := self open: 'wld-desktop' width: 50 height: 30 appId: nil.
    (self expect: ev) to equal: #(#size 320 200 1).
    w := self window.
    (self expect: w isDesktop) to beTrue.
    (self expect: {w x. w y. w hasFrame}) to equal: #(0 0 false).
    "another client's window: above it, even when the desktop has the focus"
    c := WlTestClient connect: server path. clients add: c.
    c bindAll: #('wl_compositor' 'wl_shm' 'xdg_wm_base'). c roundtrip.
    s := c surface. top := c toplevel: s title: 'app'. c commit: s; roundtrip.
    c attach: (c buffer: 40 height: 30 color: 16rAA0000) to: s; damageAll: s; commit: s; roundtrip.
    self locked: [server shell focus: w].
    (self expect: (self locked: [server stack first]) == w view) to beTrue.
    "its panel: maximize keeps out of it"
    self locked: [server shell strut: #(0 40 16 0)].
    self locked: [server shell maximize: (server shell windows detect: [:k | k title = 'app'])].
    c roundtrip.
    (self expect: (c configureOf: top first) notNil) to beTrue.
    (self expect: (self locked: [server shell policy workarea])) to equal: (Rect x: 0 y: 16 width: 280 height: 184).
    "a strut that leaves nothing is ignored; another client cannot claim the app id once shown"
    self locked: [server shell strut: #(200 200 0 0)].
    (self expect: (self locked: [server shell policy workarea])) to equal: (Rect x: 0 y: 16 width: 280 height: 184).
    c send: 'set_app_id' to: (top at: 2) args: {server desktopAppId}. c roundtrip.
    (self expect: (self locked: [(server shell windows detect: [:k | k title = 'app']) isDesktop])) to beFalse
  ]
  testCompositorGoneClosesTheSession [
    | ev |
    self open: 'wld-gone' width: 40 height: 30 appId: 'test'.
    server stop. server := nil.
    [ev := self nextEvent. ev isArray and: [ev first == #close]] whileFalse.
    (self expect: ev) to equal: #(#close)
  ]
  "the Monolithe desktop over Wayland: the surface holds what the desktop painted, as the simulated helper"
  testDesktopPaintsTheSamePixels [
    <timeout: 600000>
    | dev d |
    self serve: 'wld-monolithe' width: 1024 height: 768.
    disp := WlDisplay connectTo: server path appId: 'test'.
    dev := NativeCellDevice on: (DisplaySession on: disp sessionTransport) settings: UiSettings new.
    [dev openTitle: 'essai' columns: 40 rows: 14.
     d := Desktop on: (Screen width: 40 height: 14).
     d device: dev.
     d refresh.
     dev session sync. self settle.
     (self expect: dev session remoteChecksum) to equal: (self sum: dev painter form).
     (self expect: self surfaceSum) to equal: (self sum: dev painter form).
     d open: (TextView new text: 'one
two'; yourself) title: 'Text'.
     d refresh.
     dev session sync. self settle.
     (self expect: self surfaceSum) to equal: (self sum: dev painter form).
     "and composed on the output where the window is"
     self locked: [server composeFrame].
     (self expect: (self locked: [ | w f | w := self windowUnlocked. f := Form width: w width height: w height. f draw: output form atX: 0 - w x y: 0 - w y. self sum: f])) to equal: (self sum: dev painter form)]
      ensure: [dev close]
  ]
  windowUnlocked [ ^server shell windows detect: [:w | w surface id = disp surfaceId] ifNone: [nil] ]
]
