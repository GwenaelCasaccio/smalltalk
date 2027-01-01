"The compositor against real Wayland clients (epic #616, step 9), run by tests/wayland/run.sh.
 It serves WL_SOCKET with a headless output (WL_SIZE, default 1024x768); run.sh starts the clients
 once the socket exists. WL_EXPECT names the windows to wait for, separated by spaces: each name is
 looked for in the app ids and titles, case ignored. For each window, one at a time: it maps, has a
 title, acknowledges a configure, follows a maximize when it can be resized, receives the pointer
 and keys (it repaints), and goes away when asked to close. At the end, no client was sent a
 protocol error. Prints one line per check with its time in ms, then WAYLAND CHECKS OK or WAYLAND
 CHECKS FAILED (then the log, and the output in WL_SHOT as a PPM file when set): pixels are never
 compared, they depend on the clients' fonts. With WL_XWAYLAND=1 it starts Xwayland too and writes
 its DISPLAY to the file WL_XDISPLAY_FILE (step 10): X windows are checked the same way."
Object subclass: WlCheck [
  | srv out failures n t0 xw |
  WlCheck class >> run [ ^self new run ]
  run [
    | size |
    failures := OrderedCollection new. n := 0. t0 := Delay millisecondClock.
    size := ((Fs getenv: 'WL_SIZE') ifNil: ['1024x768']) splitOn: $x.
    out := WlHeadlessOutput width: size first asInteger height: size last asInteger.
    srv := WlServer listenOn: (Fs getenv: 'WL_SOCKET') output: out.
    srv background: WmFrameStyle default desk; start.
    (Fs getenv: 'WL_XWAYLAND') = '1' ifTrue: [
      xw := WlXwayland server: srv.
      [xw start. self check: 'Xwayland starts, the X window manager runs' that: xw xwm isRunning]
        on: Error do: [:e | failures add: 'Xwayland: ' , e messageText. xw := nil].
      Fs write: (Fs getenv: 'WL_XDISPLAY_FILE') with: (xw isNil ifTrue: ['none'] ifFalse: [xw display])].
    [self checks] on: Error do: [:e | failures add: 'error: ' , e class name , ': ' , (e messageText ifNil: [''])].
    failures do: [:f | Transcript showCr: 'FAIL ' , f].
    failures isEmpty
      ifTrue: [Transcript showCr: 'WAYLAND CHECKS OK (' , n printString , ')']
      ifFalse: [
        Transcript showCr: 'WAYLAND CHECKS FAILED'.
        srv log do: [:l | Transcript showCr: 'log: ' , l].
        xw isNil ifFalse: [
          xw xwm log do: [:l | Transcript showCr: 'xwm: ' , l].
          Transcript showCr: 'xwm: managed ' , xw xwm clients printString , ' pending ' , xw xwm pending printString , ' shown ' , xw xwm shown printString.
          Transcript showCr: 'xwm: Xwayland connections ' , xw clients size printString.
          xw clients do: [:c | Transcript showCr: 'xwm: Xwayland resources ' , (c resources values collect: [:r | r class name]) asArray printString].
          Transcript showCr: 'Xwayland output: ' , xw output].
        srv shell windows do: [:w | Transcript showCr: 'window ' , w title printString , ' app ' , w appId printString , ' ' , {w x. w y. w width. w height. w isMapped} printString].
        (Fs getenv: 'WL_SHOT') ifNotNil: [:f | self shot: f]].
    xw isNil ifFalse: [xw stop].
    srv stop
  ]
  check: aString that: aBool [
    n := n + 1.
    aBool == true
      ifTrue: [Transcript showCr: 'ok ' , aString , ' (' , (Delay millisecondClock - t0) printString , ' ms)']
      ifFalse: [failures add: aString].
    ^aBool == true
  ]
  "aBlock true within s seconds, evaluated under the server lock every 50 ms"
  waitFor: aBlock seconds: s [
    | start |
    start := Delay millisecondClock.
    [Delay millisecondClock - start < (s * 1000)] whileTrue: [
      (srv lock critical: [aBlock value]) == true ifTrue: [^true].
      (Delay forMilliseconds: 50) wait].
    ^false
  ]
  locked: aBlock [ ^srv lock critical: aBlock ]
  windowNamed: aName [
    | k |
    k := aName asLowercase.
    ^srv shell windows detect: [:w | (w appId asLowercase includesSubstring: k) or: [w title asLowercase includesSubstring: k]] ifNone: [nil]
  ]
  checks [
    | names |
    names := (((Fs getenv: 'WL_EXPECT') ifNil: ['']) splitOn: $ ) reject: [:s | s isEmpty].
    "every window maps first: one that maps later would take the focus in the middle of another's checks"
    names := names select: [:name | self check: name , ': a window maps' that: (self waitFor: [(self windowNamed: name) notNil and: [(self windowNamed: name) isMapped]] seconds: 60)].
    names do: [:name | self checkWindow: name].
    self check: 'no client was sent a protocol error' that: (self locked: [(srv log detect: [:l | l startsWith: 'client error'] ifNone: [nil]) isNil])
  ]
  checkWindow: name [
    | w commits size resizable |
    w := self locked: [self windowNamed: name].
    self check: name , ': it has a title' that: (self locked: [w title notEmpty]).
    (w isKindOf: WlXWindow)
      ifTrue: [self check: name , ': an X window paired with its surface' that: (self locked: [w xwindow notNil and: [w surface role == w]])]
      ifFalse: [self check: name , ': its configure is acknowledged' that: (self locked: [w xdgSurface hasAcked])].
    "a maximize, when the client lets itself be resized"
    resizable := self locked: [w maxSize isNil or: [w maxSize first = 0 or: [w maxSize first > w width]]].
    resizable ifTrue: [
      size := self locked: [{w width. w height}].
      self locked: [srv shell maximize: w].
      self check: name , ': it follows a maximize' that: (self waitFor: [w width > size first and: [w height > size last]] seconds: 15).
      self locked: [srv shell restore: w].
      "back to about its size (an X terminal keeps to whole character cells)"
      self waitFor: [w width <= (size first + 32)] seconds: 15].
    "input: the pointer moves over it, keys are typed; the client repaints"
    self locked: [srv shell focus: w].
    "the X window manager gives X the focus from its own process: keys typed before are lost; and
     the repaint of the activated state is not the one looked for"
    (Delay forMilliseconds: 300) wait.
    commits := self locked: [w surface committed].
    self type: 'echo st' in: w.
    self check: name , ': it repaints after pointer and keys' that: (self waitFor: [w surface committed > commits] seconds: 15).
    self locked: [w close].
    self check: name , ': it goes away when asked to close' that: (self waitFor: [(srv shell windows includes: w) not] seconds: 15)
  ]
  type: aString in: w [
    | cx cy |
    cx := self locked: [w x + (w width // 2)]. cy := self locked: [w y + (w height // 2)].
    0 to: 4 do: [:i | self locked: [srv seat pointerX: cx + (i * 3) y: cy + (i * 2)]. (Delay forMilliseconds: 20) wait].
    aString do: [:c | | k |
      k := c = $  ifTrue: ['space'] ifFalse: [String with: c].
      self locked: [srv seat keyName: k codepoint: c value pressed: true].
      self locked: [srv seat keyName: k codepoint: c value pressed: false].
      (Delay forMilliseconds: 20) wait].
    self locked: [srv seat keyName: 'Return' codepoint: 13 pressed: true].
    self locked: [srv seat keyName: 'Return' codepoint: 13 pressed: false]
  ]
  shot: aPath [
    | f bits ppm |
    f := out form.
    ppm := WriteStream on: String new.
    ppm nextPutAll: 'P6 '; print: f width; space; print: f height; nextPutAll: ' 255'; nextPut: (Character value: 10).
    bits := f bits.
    1 to: bits size by: 4 do: [:i | ppm nextPut: (Character value: (bits at: i + 2)); nextPut: (Character value: (bits at: i + 1)); nextPut: (Character value: (bits at: i))].
    Fs write: aPath with: ppm contents
  ]
]

Eval [ WlCheck run ]
