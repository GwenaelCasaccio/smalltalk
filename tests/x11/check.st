"The window manager against a real X server and real clients (epic #560, step 9), run by
 tests/x11/run.sh as one more X client of the display X11_DISPLAY, while st wm manages it and an
 xterm (title term-x11) and an xeyes or xlogo run. Prints one line per check, then X11 CHECKS OK or
 X11 CHECKS FAILED. Frame pixels are compared by checksum with the frame the manager paints (our
 own rendering, so stable whatever the server's fonts): never screenshots."
Object subclass: X11Check [
  | c failures n root |
  X11Check class >> run [ ^self new run ]
  run [
    failures := OrderedCollection new. n := 0.
    [c := X11Connection openDisplay: (Fs getenv: 'X11_DISPLAY').
     root := c root.
     self checks] on: Error do: [:e | failures add: 'error: ' , e class name , ': ' , (e messageText ifNil: [''])].
    failures do: [:f | Transcript showCr: 'FAIL ' , f].
    Transcript showCr: (failures isEmpty ifTrue: ['X11 CHECKS OK (' , n printString , ')'] ifFalse: ['X11 CHECKS FAILED']).
    c isNil ifFalse: [c close]
  ]
  check: aString that: aBool [
    n := n + 1.
    aBool == true ifTrue: [Transcript showCr: 'ok ' , aString] ifFalse: [failures add: aString]
  ]
  atom: s [ ^c internAtom: s ]
  cards: name of: w [ ^(c getProperty: w atom: (self atom: name) type: 0 maxBytes: 65536) cardinals asArray ]
  text: name of: w [ | p | p := c getProperty: w atom: (self atom: name) type: 0 maxBytes: 4096. ^p isNone ifTrue: [''] ifFalse: [p value] ]
  "aBlock true within s seconds (polled every 100 ms)"
  waitFor: aBlock seconds: s [
    | t0 |
    t0 := Delay millisecondClock.
    [Delay millisecondClock - t0 < (s * 1000)] whileTrue: [
      ([aBlock value] on: X11Error do: [:e | e return: false]) == true ifTrue: [^true].
      (Delay forMilliseconds: 100) wait].
    ^false
  ]
  clients [ ^self cards: '_NET_CLIENT_LIST' of: root ]
  "the managed window whose WM_CLASS contains aString"
  windowOfClass: aString [
    ^self clients detect: [:w | (self text: 'WM_CLASS' of: w) includesSubstring: aString] ifNone: [nil]
  ]
  mapped: w [ ^(c getWindowAttributes: w) first ~= 0 ]
  checks [
    | xterm other tree frame ext geo fgeo active focus band f ref dock silent sc t |
    self check: 'the manager announces itself' that: (self waitFor: [(self cards: '_NET_SUPPORTING_WM_CHECK' of: root) notEmpty] seconds: 30).
    self check: 'xterm and xeyes or xlogo are managed' that: (self waitFor: [(self windowOfClass: 'XTerm') notNil
      and: [(self windowOfClass: 'XEyes') notNil or: [(self windowOfClass: 'XLogo') notNil]]] seconds: 30).
    xterm := self windowOfClass: 'XTerm'.
    other := (self windowOfClass: 'XEyes') ifNil: [self windowOfClass: 'XLogo'].
    xterm isNil ifTrue: [^self].
    "frames"
    tree := c queryTree: xterm.
    frame := tree parent.
    self check: 'xterm is reparented into a frame' that: frame ~= root.
    ext := self cards: '_NET_FRAME_EXTENTS' of: xterm.
    geo := c getGeometry: xterm. fgeo := c getGeometry: frame.
    self check: 'the frame is the client plus its extents' that: ((fgeo at: 4) = ((geo at: 4) + ext first + (ext at: 2))
      and: [(fgeo at: 5) = ((geo at: 5) + (ext at: 3) + (ext at: 4))]).
    self check: 'the client sits at the extents in its frame' that: ((geo at: 2) = ext first and: [(geo at: 3) = (ext at: 3)]).
    "focus"
    self waitFor: [(self cards: '_NET_ACTIVE_WINDOW' of: root) notEmpty] seconds: 10.
    active := (self cards: '_NET_ACTIVE_WINDOW' of: root) first.
    self check: 'the active window is a managed client' that: (self clients includes: active).
    focus := c getInputFocus first.
    self check: 'the input focus is on the active window' that: (focus = active or: [(c queryTree: focus) parent = active]).
    "our own pixels: the title band of the xterm's frame, as the manager paints it"
    band := c getImage: frame x: 0 y: 0 width: (fgeo at: 4) height: (ext at: 3).
    f := Form width: (fgeo at: 4) height: (ext at: 3).
    f bits primReplaceFrom: 1 to: f bits size with: band startingAt: 1.
    ref := WmFrame style: WmFrameStyle default window: 0.
    t := self text: '_NET_WM_NAME' of: xterm.
    t isEmpty ifTrue: [t := self text: 'WM_NAME' of: xterm].
    ref title: t. ref active: active = xterm.
    ref width: (fgeo at: 4) height: (fgeo at: 5).
    self check: 'the title band is the manager''s rendering' that:
      (DisplaySimulator checksumOf: f) = (DisplaySimulator checksumOf: (ref form copyRect: (Rect x: 0 y: 0 width: (fgeo at: 4) height: (ext at: 3)))).
    "a dock and its strut"
    sc := c screen.
    dock := X11TestClient on: c.
    dock createTitle: 'dock' x: 0 y: 0 width: sc width height: 24.
    dock set: '_NET_WM_WINDOW_TYPE' type: 4 format: 32 data: {self atom: '_NET_WM_WINDOW_TYPE_DOCK'}.
    dock set: '_NET_WM_STRUT' type: 6 format: 32 data: #(0 0 24 0).
    dock map.
    self check: 'the work area leaves the dock' that: (self waitFor: [((self cards: '_NET_WORKAREA' of: root) at: 2) = 24] seconds: 10).
    self check: 'the dock is not framed' that: (c queryTree: dock window) parent = root.
    "workspaces: a pager switches, the frames follow"
    self check: 'four workspaces' that: (self cards: '_NET_NUMBER_OF_DESKTOPS' of: root) = #(4).
    c sendClientMessage: (self atom: '_NET_CURRENT_DESKTOP') to: root data: #(1 0 0 0 0) mask: (X11Values eventMask: #(#substructureRedirect #substructureNotify)).
    self check: 'switching hides the frames' that: (self waitFor: [(self mapped: frame) not] seconds: 10).
    c sendClientMessage: (self atom: '_NET_CURRENT_DESKTOP') to: root data: #(0 0 0 0 0) mask: (X11Values eventMask: #(#substructureRedirect #substructureNotify)).
    self check: 'switching back shows them' that: (self waitFor: [self mapped: frame] seconds: 10).
    "a client that never answers pings: closing it shows it does not respond"
    silent := X11TestClient on: (X11Connection openDisplay: (Fs getenv: 'X11_DISPLAY')).
    silent createTitle: 'silent' x: 50 y: 50 width: 120 height: 60.
    silent protocols: #('WM_DELETE_WINDOW' '_NET_WM_PING').
    silent ignorePing; ignoreDelete; start.
    silent map.
    self check: 'the silent client is managed' that: (self waitFor: [self clients includes: silent window] seconds: 10).
    c sendClientMessage: (self atom: '_NET_CLOSE_WINDOW') to: silent window data: #(0 2 0 0 0) mask: (X11Values eventMask: #(#substructureRedirect #substructureNotify)).
    self check: 'it is shown as not responding' that:
      (self waitFor: [(self text: '_NET_WM_VISIBLE_NAME' of: silent window) includesSubstring: 'not responding'] seconds: 15).
    silent close.
    self check: 'it is forgotten when it goes' that: (self waitFor: [(self clients includes: silent window) not] seconds: 10).
    other isNil ifFalse: [self check: 'the other client is still managed' that: (self clients includes: other)]
  ]
]

Eval [ X11Check run ]
