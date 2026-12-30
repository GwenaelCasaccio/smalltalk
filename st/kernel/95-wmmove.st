"Moving, resizing and the keyboard in the window manager (epic #560, step 5; docs/wm.md): the title
 drags the frame (opaque move, late motion events merged, snapping to the screen edges and to the other
 frames), the resize bar resizes through the size hints with the size shown in the title, shortcuts
 are passive key grabs on the root (with the Num Lock and Caps Lock variants, grabbed again after a
 MappingNotify). Grabs are always released: on Escape, when the client goes, on any error."

"One drag in progress: what, from where, the starting geometry"
Object subclass: WmDrag [
  | client kind edge startX startY geometry title keyboard |
  WmDrag class >> client: c kind: k edge: e x: rx y: ry [ ^self basicNew setClient: c kind: k edge: e x: rx y: ry ]
  setClient: c kind: k edge: e x: rx y: ry [
    client := c. kind := k. edge := e. startX := rx. startY := ry.
    geometry := {c x. c y. c width. c height}. title := c title. keyboard := false
  ]
  "a drag driven by the arrow keys (Alt-F7, Alt-F8, the window menu) instead of the pointer"
  beKeyboard [ keyboard := true ]
  isKeyboard [ ^keyboard ]
  client [ ^client ]
  "#move or #resize"
  kind [ ^kind ]
  "for a resize: #left (bottom-left corner), #bottom (the bar), #right (bottom-right corner), #leftSide
   and #rightSide (the sides: the width only); #top, #topLeft, #topRight (_NET_WM_MOVERESIZE)"
  edge [ ^edge ]
  "the sides an edge moves: {left. right. top. bottom}"
  WmDrag class >> sidesOf: anEdge [
    anEdge == #left ifTrue: [^#(true false false true)].
    anEdge == #right ifTrue: [^#(false true false true)].
    anEdge == #bottom ifTrue: [^#(false false false true)].
    anEdge == #leftSide ifTrue: [^#(true false false false)].
    anEdge == #rightSide ifTrue: [^#(false true false false)].
    anEdge == #top ifTrue: [^#(false false true false)].
    anEdge == #topLeft ifTrue: [^#(true false true false)].
    anEdge == #topRight ifTrue: [^#(false true true false)].
    ^#(false false false false)
  ]
  startX [ ^startX ]
  startY [ ^startY ]
  geometry [ ^geometry ]
  title [ ^title ]
]

WindowManager extend [
  "distance under which a moved frame sticks to an edge"
  snapDistance [ ^8 ]
  "shortcuts, as the desktop declares them: {keys. action}"
  WindowManager class >> shortcuts [
    ^#(#('Alt-Tab' #cycleNext) #('Alt-Shift-Tab' #cyclePrevious) #('Alt-F4' #closeFocused) #('Alt-F9' #minimizeFocused)
       #('Alt-F10' #zoomFocused) #('Alt-F7' #keyboardMoveFocused) #('Alt-F8' #keyboardResizeFocused) #('Alt-Space' #menuFocused)
       #('Ctrl-Alt-Right' #nextWorkspace) #('Ctrl-Alt-Left' #previousWorkspace)
       #('Ctrl-Alt-Shift-Right' #sendFocusedToNextWorkspace) #('Ctrl-Alt-Shift-Left' #sendFocusedToPreviousWorkspace)
       #('Super-T' #toggleTiling) #('Super-R' #rotateFocusedSplit)
       #('Super-Left' #focusLeft) #('Super-Right' #focusRight) #('Super-Up' #focusUp) #('Super-Down' #focusDown))
  ]
  "{modifier mask. keysym} of 'Alt-Shift-Tab' (nil: a key the manager does not know)"
  WindowManager class >> chordOf: aString [
    | parts mods ks |
    parts := (aString splitOn: $-) asArray.
    mods := 0.
    (parts copyFrom: 1 to: parts size - 1) do: [:m |
      m = 'Shift' ifTrue: [mods := mods bitOr: 1].
      m = 'Ctrl' ifTrue: [mods := mods bitOr: 4].
      m = 'Alt' ifTrue: [mods := mods bitOr: 8].
      m = 'Super' ifTrue: [mods := mods bitOr: 64]].
    ks := self keysymNamed: parts last.
    ^ks isNil ifTrue: [nil] ifFalse: [{mods. ks}]
  ]
  WindowManager class >> keysymNamed: aName [
    aName = 'Tab' ifTrue: [^16rFF09].
    aName = 'Escape' ifTrue: [^16rFF1B].
    aName = 'Return' ifTrue: [^16rFF0D].
    aName = 'Space' ifTrue: [^32].
    aName = 'Left' ifTrue: [^16rFF51].
    aName = 'Up' ifTrue: [^16rFF52].
    aName = 'Right' ifTrue: [^16rFF53].
    aName = 'Down' ifTrue: [^16rFF54].
    (aName size between: 2 and: 3) & (aName first = $F) ifTrue: [ | n |
      n := [(aName copyFrom: 2 to: aName size) asInteger] on: Error do: [:e | e return: nil].
      (n notNil and: [n between: 1 and: 12]) ifTrue: [^16rFFBE + n - 1]].
    (aName size = 1 and: [aName first isLetter]) ifTrue: [^aName first asLowercase value].
    ^nil
  ]
  "modifiers that do not change a shortcut: Caps Lock and Num Lock"
  lockMasks [
    | num |
    num := conn modifierOf: 16rFF7F.
    ^{0. 2. num. num bitOr: 2} asSet asArray
  ]
  "grab every shortcut on the root, once per keycode and lock variant"
  grabKeys [
    | locks |
    conn ungrabKey: 0 modifiers: 16r8000 window: root.
    keyBindings := Dictionary new.
    locks := self lockMasks.
    WindowManager shortcuts do: [:s | | chord |
      chord := WindowManager chordOf: s first.
      chord notNil ifTrue: [
        keyBindings at: chord put: (s at: 2).
        (conn keycodesOf: (chord at: 2)) do: [:kc |
          locks do: [:l | conn grabKey: kc modifiers: (chord first bitOr: l) window: root]]]]
  ]
  keyPress: ev [
    | ks mods action |
    ks := conn keysymOf: (ev at: #detail).
    popup notNil ifTrue: [^self popupKey: ks state: (ev at: #state)].
    (drag notNil and: [drag isKeyboard]) ifTrue: [^self dragKey: ks state: (ev at: #state)].
    (drag notNil and: [ks = 16rFF1B]) ifTrue: [^self cancelDrag].
    mods := (ev at: #state) bitAnd: 1 + 4 + 8 + 64.
    "Shift-Tab may come as ISO_Left_Tab"
    ks = 16rFE20 ifTrue: [ks := 16rFF09].
    action := (keyBindings ifNil: [Dictionary new]) at: {mods. ks} ifAbsent: [nil].
    action isNil ifFalse: [self perform: action]
  ]
  mappingChanged [ conn refreshKeyboard. running ifTrue: [self grabKeys] ]

  "--- keyboard actions"
  "clients in stacking order, the top last (only the shown ones)"
  shownClients [ ^stacking select: [:c | (clients includesKey: c window) and: [c isIconic not and: [self isShown: c]]] ]
  "those that take the focus (input hint or WM_TAKE_FOCUS)"
  focusableClients [ ^self shownClients select: [:c | c acceptsInput or: [c protocols includes: (self atom: 'WM_TAKE_FOCUS')]] ]
  cycleNext [ self cycle: 1 ]
  cyclePrevious [ self cycle: -1 ]
  closeFocused [ focused isNil ifFalse: [self close: focused] ]
  minimizeFocused [ focused isNil ifFalse: [self iconify: focused] ]
  zoomFocused [ focused isNil ifFalse: [self zoom: focused] ]
  keyboardMoveFocused [ focused isNil ifFalse: [self keyboardMove: focused] ]
  keyboardResizeFocused [ focused isNil ifFalse: [self keyboardResize: focused] ]

  "--- moving and resizing from the keyboard: the arrows move (or resize, by the client's increments),
   Ctrl for one pixel, Return keeps, Escape goes back; the keyboard is grabbed meanwhile"
  keyboardMove: c [ self startKeyboardDrag: c kind: #move ]
  keyboardResize: c [ self startKeyboardDrag: c kind: #resize ]
  startKeyboardDrag: c kind: k [
    (drag notNil or: [(clients includesKey: c window) not or: [c isIconic]]) ifTrue: [^false].
    (conn grabKeyboardAsync: root ownerEvents: false time: 0) value = 0 ifFalse: [^false].
    drag := (WmDrag client: c kind: k edge: #right x: 0 y: 0) beKeyboard; yourself.
    k == #resize ifTrue: [self show: c rect: (c decor title: (self sizeLabelOf: c))].
    ^true
  ]
  "the arrow keys: {dx. dy} (nil: another key)"
  WindowManager class >> arrowOf: keysym [
    keysym = 16rFF51 ifTrue: [^#(-1 0)].
    keysym = 16rFF52 ifTrue: [^#(0 -1)].
    keysym = 16rFF53 ifTrue: [^#(1 0)].
    keysym = 16rFF54 ifTrue: [^#(0 1)].
    ^nil
  ]
  "pixels per arrow press (Ctrl: one)"
  keyStep [ ^10 ]
  dragKey: ks state: mods [
    | d c step g |
    ks = 16rFF1B ifTrue: [^self cancelDrag].
    (ks = 16rFF0D or: [ks = 16rFF8D]) ifTrue: [^self endDrag].
    d := WindowManager arrowOf: ks.
    d isNil ifTrue: [^self].
    c := drag client.
    step := (mods bitAnd: 4) ~= 0 ifTrue: [1] ifFalse: [self keyStep].
    drag kind == #move ifTrue: [
      c x: c x + (d first * step) y: c y + ((d at: 2) * step).
      ^conn configure: c frame values: {#x -> (c x bitAnd: 16rFFFFFFFF). #y -> (c y bitAnd: 16rFFFFFFFF)}].
    "resizing: by the client's increments when it has some"
    g := c sizeHints increments.
    self resize: c width: c width + (d first * ((g first > 1) ifTrue: [g first] ifFalse: [step]))
      height: c height + ((d at: 2) * (((g at: 2) > 1) ifTrue: [g at: 2] ifFalse: [step]))
  ]
  "the client at a new size through its hints, the size shown in the title"
  resize: c width: w height: h [
    | size |
    size := c sizeHints constrainWidth: (w max: 1) height: (h max: 1).
    c width: size first height: (size at: 2).
    self layout: c.
    c decor title: (self sizeLabelOf: c).
    self show: c rect: (c decor width: ((self styleOf: c) frameWidthFor: c width) height: ((self styleOf: c) frameHeightFor: c height))
  ]

  "--- dragging"
  "a press on the title or the resize bar starts a drag"
  startDragFor: c event: ev [
    | part x edge corner |
    part := c decor partAtX: (ev at: #eventX) y: (ev at: #eventY).
    part == #title ifTrue: [^self startDrag: (WmDrag client: c kind: #move edge: nil x: (ev at: #rootX) y: (ev at: #rootY))].
    part == #side ifTrue: [
      edge := (ev at: #eventX) < (c decor width // 2) ifTrue: [#leftSide] ifFalse: [#rightSide].
      ^self startDrag: (WmDrag client: c kind: #resize edge: edge x: (ev at: #rootX) y: (ev at: #rootY))].
    part == #resize ifFalse: [^false].
    x := ev at: #eventX.
    corner := style theme px: 24.
    edge := x < corner ifTrue: [#left] ifFalse: [x >= (c decor width - corner) ifTrue: [#right] ifFalse: [#bottom]].
    ^self startDrag: (WmDrag client: c kind: #resize edge: edge x: (ev at: #rootX) y: (ev at: #rootY))
  ]
  startDrag: aDrag [
    | status |
    status := (conn grabPointerAsync: aDrag client frame ownerEvents: false
      mask: (X11Values eventMask: #(#buttonRelease #pointerMotion #buttonPress))
      cursor: (self cursor: (aDrag kind == #move ifTrue: [#move] ifFalse: [#resize])) time: 0) value.
    status = 0 ifFalse: [^false].
    drag := aDrag.
    "Escape cancels: grabbed on the root while the drag lasts"
    (conn keycodesOf: 16rFF1B) do: [:kc | conn grabKey: kc modifiers: 16r8000 window: root].
    ^true
  ]
  "motion during a drag: only the last of the queued motion events counts"
  dragMotion: ev [
    | last e |
    last := ev.
    [(deferred isNil or: [deferred isEmpty]) and: [(e := conn pollEvent) notNil]] whileTrue: [
      e type == #MotionNotify ifTrue: [last := e] ifFalse: [self defer: e]].
    drag kind == #move
      ifTrue: [self dragMoveTo: (last at: #rootX) y: (last at: #rootY)]
      ifFalse: [self dragResizeTo: (last at: #rootX) y: (last at: #rootY)]
  ]
  dragMoveTo: rx y: ry [
    | c g p |
    c := drag client. g := drag geometry.
    p := self snap: {(g at: 1) + rx - drag startX. (g at: 2) + ry - drag startY} client: c.
    c x: p first y: (p at: 2).
    conn configure: c frame values: {#x -> (c x bitAnd: 16rFFFFFFFF). #y -> (c y bitAnd: 16rFFFFFFFF)}
  ]
  "a frame origin stuck to the screen edges and the other frames' edges within snapDistance"
  snap: p client: c [
    | fw fh xs ys x y |
    fw := (self styleOf: c) frameWidthFor: c width. fh := (self styleOf: c) frameHeightFor: c height.
    xs := OrderedCollection with: 0 with: screen width.
    ys := OrderedCollection with: 0 with: screen height.
    self shownClients do: [:k | k == c ifFalse: [
      xs add: k x; add: k x + ((self styleOf: k) frameWidthFor: k width).
      ys add: k y; add: k y + ((self styleOf: k) frameHeightFor: k height)]].
    x := self snapValue: p first size: fw to: xs.
    y := self snapValue: (p at: 2) size: fh to: ys.
    ^{x. y}
  ]
  snapValue: v size: n to: edges [
    | best d |
    best := v. d := self snapDistance + 1.
    edges do: [:e |
      (v - e) abs < d ifTrue: [best := e. d := (v - e) abs].
      (v + n - e) abs < d ifTrue: [best := e - n. d := (v + n - e) abs]].
    ^best
  ]
  dragResizeTo: rx y: ry [
    | c g sides dx dy w h size |
    c := drag client. g := drag geometry. sides := WmDrag sidesOf: drag edge.
    dx := rx - drag startX. dy := ry - drag startY.
    w := (g at: 3) + ((sides at: 2) ifTrue: [dx] ifFalse: [0]) - (sides first ifTrue: [dx] ifFalse: [0]).
    h := (g at: 4) + ((sides at: 4) ifTrue: [dy] ifFalse: [0]) - ((sides at: 3) ifTrue: [dy] ifFalse: [0]).
    size := c sizeHints constrainWidth: (w max: 1) height: (h max: 1).
    c width: size first height: (size at: 2).
    sides first ifTrue: [c x: (g at: 1) + (g at: 3) - c width y: c y].
    (sides at: 3) ifTrue: [c x: c x y: (g at: 2) + (g at: 4) - c height].
    self layout: c.
    c decor title: (self sizeLabelOf: c).
    self show: c rect: (c decor width: ((self styleOf: c) frameWidthFor: c width) height: ((self styleOf: c) frameHeightFor: c height))
  ]
  "the size shown while resizing: in the client's increments when it has some (a terminal's columns
   and rows), else in pixels"
  sizeLabelOf: c [
    | h bw bh iw ih |
    h := c sizeHints.
    iw := h increments first. ih := h increments at: 2.
    bw := h baseSize first. bh := h baseSize at: 2.
    ^((c width - bw) // iw) printString , ' × ' , ((c height - bh) // ih) printString
  ]
  "the button came up: the drag is over"
  endDrag [
    | c |
    drag isNil ifTrue: [^self].
    c := drag client.
    self releaseDrag.
    (clients includesKey: c window) ifFalse: [^self].
    self showTitle: c.
    self sendConfigureNotify: c
  ]
  "Escape: back where it started"
  cancelDrag [
    | c g |
    drag isNil ifTrue: [^self].
    c := drag client. g := drag geometry.
    self releaseDrag.
    (clients includesKey: c window) ifFalse: [^self].
    c x: (g at: 1) y: (g at: 2).
    c width: (g at: 3) height: (g at: 4).
    self layout: c.
    c decor title: (self shownTitleOf: c).
    self show: c rect: (c decor width: ((self styleOf: c) frameWidthFor: c width) height: ((self styleOf: c) frameHeightFor: c height)).
    self sendConfigureNotify: c
  ]
  "the grabs of a drag, always given back"
  releaseDrag [
    | d |
    drag isNil ifTrue: [^self].
    d := drag.
    drag := nil.
    d isKeyboard ifTrue: [^[conn ungrabKeyboard: 0] on: X11Error do: [:e | e return: nil]].
    [conn ungrabPointer: 0.
     (conn keycodesOf: 16rFF1B) do: [:kc | conn ungrabKey: kc modifiers: 16r8000 window: root].
     keyBindings isNil ifFalse: [self regrabEscapeShortcuts]] on: X11Error do: [:e | e return: nil]
  ]
  "Escape may also be a shortcut: grabbed again after a drag"
  regrabEscapeShortcuts [
    keyBindings keysDo: [:chord | (chord at: 2) = 16rFF1B ifTrue: [
      (conn keycodesOf: 16rFF1B) do: [:kc | self lockMasks do: [:l | conn grabKey: kc modifiers: (chord first bitOr: l) window: root]]]]
  ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Dictionary Error Object OrderedCollection WindowManager X11Error X11Values"
