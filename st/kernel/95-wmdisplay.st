"The display helper's protocol played over X11 (epic #560, step 7; docs/wm.md): the Monolithe
 desktop runs as an X client without st-display. X11Display is a DisplaySimulator (it keeps the
 screen image, so its checksums are the helper's) that also sends every damaged rectangle to an X
 window with PutImage, and turns the window's X events into the helper's events:

   d := X11Display connection: (X11Connection openDisplay: ':0') desktop: false.
   s := DisplaySession on: d sessionTransport.        then as with the helper (NativeCellDevice)

 It announces protocol version 1, the one it implements: no lifted windows (the desktop drags with
 its own pixels), no pointer shapes, no composed input, no system windows; DisplaySession guards
 the rest (canX). As a desktop window (desktop: true) it covers the screen and says so with
 _NET_WM_WINDOW_TYPE_DESKTOP: the window manager keeps it under every frame and the panel
 (95-wmpanel.st) reserves the menu bar and the Dock with a strut. Keysyms become the helper's key
 names through a bounded table (X11Display keyOf:); unknown keysyms are dropped."
DisplaySimulator subclass: X11Display [
  | conn window gc desktopMode closed sessionEnd atoms |
  X11Display class >> connection: aConnection desktop: aBool [
    | pair s |
    pair := RpcMemoryTransport pair.
    s := self basicNew setTransport: pair last version: 1.
    s setConnection: aConnection desktop: aBool sessionEnd: pair first.
    [s loop] fork.
    ^s
  ]
  "largest side of the window (the desktop asks for its grid, the X server says the rest)"
  X11Display class >> maxSide [ ^16384 ]
  setConnection: c desktop: aBool sessionEnd: t [ conn := c. desktopMode := aBool. sessionEnd := t. closed := false ]
  "the end to give DisplaySession on:"
  sessionTransport [ ^sessionEnd ]
  connection [ ^conn ]
  window [ ^window ]
  isDesktop [ ^desktopMode ]
  isClosed [ ^closed ]
  atom: aName [
    atoms isNil ifTrue: [atoms := Dictionary new].
    ^atoms at: aName ifAbsentPut: [conn internAtom: aName]
  ]
  loop [ [super loop] ensure: [closed := true. conn close] ]
  serve: msg [
    | k |
    k := msg first.
    k == #hello ifTrue: [^self reply: {#hello. version. 'X11'}].
    k == #open ifTrue: [^self openTitle: (msg at: 2) width: (msg at: 3) height: (msg at: 4)].
    k == #title ifTrue: [^window isNil ifFalse: [self title: (msg at: 2)]].
    "version 1: no system windows"
    k == #openWindow ifTrue: [^self].
    k == #sync ifTrue: [self flush. ^self reply: {#synced. msg at: 2}].
    super serve: msg.
    (window isNil or: [image isNil]) ifTrue: [^self].
    (k == #damage or: [k == #scroll]) ifTrue: [self send: (Rect x: (msg at: 2) y: (msg at: 3) width: (msg at: 4) height: (msg at: 5))]
  ]
  "every request sent and done (the X server has the pixels)"
  flush [ [conn isClosed ifFalse: [conn sync]] on: X11Error do: [:e | e return: nil] ]
  "the pixels of aRect of the image to the window"
  send: aRect [
    [conn putForm: image rect: aRect gc: gc on: window x: aRect left y: aRect top] on: X11Error do: [:e | e return: nil]
  ]

  "--- the window"
  openTitle: aString width: w0 height: h0 [
    | w h scr |
    window isNil ifFalse: [^self reply: {#size. image width. image height. 1}].
    scr := conn screen.
    desktopMode
      ifTrue: [w := scr width. h := scr height]
      ifFalse: [w := w0. h := h0].
    w := (w max: 1) min: self class maxSide. h := (h max: 1) min: self class maxSide.
    window := conn createWindowIn: conn root x: 0 y: 0 width: w height: h border: 0
      attributes: {#backgroundPixel -> 0. #eventMask -> (X11Values eventMask: #(#keyPress #keyRelease #buttonPress #buttonRelease #pointerMotion #exposure #structureNotify #focusChange))}.
    gc := conn createGC: window values: #().
    self title: aString.
    conn changeProperty: window atom: 67 type: 31 format: 8 data: 'st' , (String with: (Character value: 0)) , 'Monolithe' , (String with: (Character value: 0)).
    conn changeProperty: window atom: (self atom: 'WM_PROTOCOLS') type: 4 format: 32 data: {self atom: 'WM_DELETE_WINDOW'}.
    desktopMode ifTrue: [
      conn changeProperty: window atom: (self atom: '_NET_WM_WINDOW_TYPE') type: 4 format: 32 data: {self atom: '_NET_WM_WINDOW_TYPE_DESKTOP'}].
    conn mapWindow: window.
    image := Form width: w height: h.
    self reply: {#size. w. h. 1}.
    [self eventLoop] fork
  ]
  title: aString [
    | t |
    t := aString isString ifTrue: [aString copyFrom: 1 to: (aString size min: 400)] ifFalse: [''].
    conn changeProperty: window atom: 39 type: 31 format: 8 data: t.
    conn changeProperty: window atom: (self atom: '_NET_WM_NAME') type: (self atom: 'UTF8_STRING') format: 8 data: t
  ]
  "a strut on the window (the panel: menu bar and Dock), {left. right. top. bottom} in pixels"
  strut: s [
    | w h |
    w := image width. h := image height.
    conn changeProperty: window atom: (self atom: '_NET_WM_STRUT_PARTIAL') type: 6 format: 32
      data: {s at: 1. s at: 2. s at: 3. s at: 4. 0. h - 1. 0. h - 1. 0. w - 1. 0. w - 1}.
    conn changeProperty: window atom: (self atom: '_NET_WM_STRUT') type: 6 format: 32 data: s
  ]

  "--- X events -> the helper's events"
  eventLoop [
    | ev |
    [closed not and: [conn isClosed not]] whileTrue: [
      ev := [conn nextEventTimeoutMs: 1000] on: X11Error do: [:e | e return: nil].
      ev isNil ifFalse: [[self xEvent: ev] on: X11Error do: [:e | e return: nil]]].
    closed ifFalse: [[self reply: #(#close)] on: Error do: [:e | e return: nil]]
  ]
  xEvent: ev [
    | t |
    t := ev type.
    t == #Expose ifTrue: [^self send: ((Rect x: ev x y: ev y width: ev width height: ev height) intersect: image bounds)].
    (t == #KeyPress or: [t == #KeyRelease]) ifTrue: [^(self keyMessage: ev) ifNotNil: [:m | self reply: m]].
    t == #ButtonPress ifTrue: [^self button: ev pressed: true].
    t == #ButtonRelease ifTrue: [^self button: ev pressed: false].
    t == #MotionNotify ifTrue: [^self reply: {#mouse. #move. ev at: #eventX. ev at: #eventY. 0. self modsOf: ev state}].
    t == #ConfigureNotify ifTrue: [^ev window = window ifTrue: [self resizedTo: ev width height: ev height]].
    t == #FocusIn ifTrue: [^self reply: #(#focus true)].
    t == #FocusOut ifTrue: [^self reply: #(#focus false)].
    t == #MappingNotify ifTrue: [^conn refreshKeyboard].
    t == #ClientMessage ifTrue: [
      (ev at: #messageType) = (self atom: 'WM_PROTOCOLS') ifFalse: [^self].
      ev data32 first = (self atom: 'WM_DELETE_WINDOW') ifTrue: [^self reply: #(#close)]]
  ]
  "the helper's modifiers (1 Shift, 2 Ctrl, 4 Alt, 8 Super) from an X state (1 Shift, 4 Control,
   8 Mod1, 64 Mod4)"
  modsOf: state [
    ^(state bitAnd: 1) + ((state bitAnd: 4) // 2) + ((state bitAnd: 8) // 2) + ((state bitAnd: 64) // 8)
  ]
  "buttons 1-3 press and release; 4-7 one notch of the wheel (on press)"
  button: ev pressed: aBool [
    | b x y m |
    b := ev detail. x := ev at: #eventX. y := ev at: #eventY. m := self modsOf: ev state.
    (b between: 1 and: 3) ifTrue: [
      (aBool and: [desktopMode]) ifTrue: [conn setInputFocus: window revertTo: 1 time: ev time].
      ^self reply: {#mouse. aBool ifTrue: [#down] ifFalse: [#up]. x. y. b. m}].
    (aBool and: [b between: 4 and: 7]) ifTrue: [
      ^self reply: {#wheel. #(0 0 -100 100) at: b - 3. #(-100 100 0 0) at: b - 3. x. y. m}]
  ]
  "the window was resized (by the window manager): a new image (the old pixels kept), the new size"
  resizedTo: w0 height: h0 [
    | w h f |
    w := (w0 max: 1) min: self class maxSide. h := (h0 max: 1) min: self class maxSide.
    (w = image width and: [h = image height]) ifTrue: [^self].
    f := Form width: w height: h.
    f draw: image atX: 0 y: 0.
    image := f.
    self reply: {#size. w. h. 1}
  ]
  "{#key. name. code point. mods. pressed} of a KeyPress or KeyRelease, nil for an unknown keysym"
  keyMessage: ev [
    | state col sym k |
    state := ev state.
    col := (state bitAnd: 1) = 0 ifTrue: [1] ifFalse: [2].
    sym := conn keysymOf: ev detail column: col.
    sym = 0 ifTrue: [sym := conn keysymOf: ev detail column: 1].
    "Caps Lock: the other column of a letter"
    ((state bitAnd: 2) ~= 0 and: [(X11Display isLetter: (conn keysymOf: ev detail column: 1))]) ifTrue: [
      sym := conn keysymOf: ev detail column: 3 - col.
      sym = 0 ifTrue: [sym := conn keysymOf: ev detail column: 1]].
    k := X11Display keyOf: sym.
    k isNil ifTrue: [^nil].
    ^{#key. k first. k last. self modsOf: state. ev type == #KeyPress}
  ]
  X11Display class >> isLetter: keysym [ ^(keysym between: 97 and: 122) or: [keysym between: 65 and: 90] ]
  "{name. code point} of a keysym as the helper names it, nil when unknown: the named keys, Latin-1
   (32-126, 160-255) and Unicode keysyms (16r01000000 + code point, no surrogates)"
  X11Display class >> keyOf: keysym [
    | cp |
    keysym isInteger ifFalse: [^nil].
    (self keyNames at: keysym ifAbsent: [nil]) ifNotNil: [:n | ^{n. 0}].
    cp := ((keysym between: 32 and: 126) or: [keysym between: 160 and: 255])
      ifTrue: [keysym]
      ifFalse: [(keysym between: 16r01000100 and: 16r0110FFFF) ifTrue: [keysym - 16r01000000] ifFalse: [nil]].
    (cp isNil or: [cp between: 16rD800 and: 16rDFFF]) ifTrue: [^nil].
    ^{String fromCodePoints: {cp}. cp}
  ]
  X11Display class >> keyNames [
    | d a |
    d := Dictionary new.
    a := #(16rFF0D 'Return' 16rFF8D 'KP_Enter' 16rFF09 'Tab' 16rFE20 'ISO_Left_Tab' 16rFF1B 'Escape' 16rFF08 'BackSpace'
      16rFF52 'Up' 16rFF54 'Down' 16rFF53 'Right' 16rFF51 'Left' 16rFF50 'Home' 16rFF57 'End' 16rFF55 'Page_Up'
      16rFF56 'Page_Down' 16rFF63 'Insert' 16rFFFF 'Delete'
      16rFFE1 'Shift_L' 16rFFE2 'Shift_R' 16rFFE3 'Control_L' 16rFFE4 'Control_R' 16rFFE9 'Alt_L' 16rFFEA 'Alt_R'
      16rFFEB 'Super_L' 16rFFEC 'Super_R' 16rFFE7 'Meta_L' 16rFFE8 'Meta_R' 16rFE03 'ISO_Level3_Shift'
      16rFFE5 'Caps_Lock' 16rFF7F 'Num_Lock').
    1 to: a size by: 2 do: [:i | d at: (a at: i) put: (a at: i + 1)].
    1 to: 12 do: [:i | d at: 16rFFBD + i put: 'F' , i printString].
    ^d
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Dictionary DisplaySimulator Error Form Rect RpcMemoryTransport String X11Error X11Values"
