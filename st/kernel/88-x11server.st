"A simulated X server and a transcript replayer, for deterministic tests without a display
 (epic #560, step 2; docs/wm.md).

   srv := X11ServerSimulator listenOn: '/tmp/.X11-unix/X5' width: 320 height: 200.
   c := X11Connection openUnix: '/tmp/.X11-unix/X5'.
   srv pointerX: 10 y: 20; press: 1; release: 1; key: 16rFF09 mods: 8.     synthetic input
   srv checksum                                       FNV-1a of the composed screen (DisplaySimulator checksumOf:)

 The simulator listens on a Unix socket (MemNet in the harness), accepts several clients and keeps
 the window tree (geometry, border, map state, override-redirect, stacking, save-sets), properties,
 selections, event masks per client, SubstructureRedirect (one client per window: BadAccess for a
 second), MapRequest / ConfigureRequest redirection, passive and active pointer grabs (with
 AllowEvents ReplayPointer), key grabs, input focus, keyboard and modifier mappings. Pixels: PutImage
 writes into each window's Form (B G R x); the screen composes mapped windows in stacking order over
 the root background. Requests from clients are untrusted: every length is bounded and the only
 error raised is X11Error (a malformed request closes that client).

 X11ReplayServer plays a recorded transcript (tests/x11/*.xrec, X11Transcript) and fails at the
 first request byte that differs."

"One window (or the root) of the simulated server"
Object subclass: X11SimWindow [
  | id parent children x y width height border mapped overrideRedirect masks properties background borderPixel form owner inputOnly doNotPropagate |
  X11SimWindow class >> id: n parent: p owner: c [ ^self basicNew setId: n parent: p owner: c ]
  setId: n parent: p owner: c [
    id := n. parent := p. owner := c. children := OrderedCollection new. x := 0. y := 0. width := 1. height := 1.
    border := 0. mapped := false. overrideRedirect := false. masks := Dictionary new. properties := Dictionary new.
    inputOnly := false. doNotPropagate := 0. borderPixel := 0
  ]
  id [ ^id ]
  parent [ ^parent ]
  parent: w [ parent := w ]
  children [ ^children ]
  x [ ^x ]
  y [ ^y ]
  width [ ^width ]
  height [ ^height ]
  border [ ^border ]
  x: ax y: ay [ x := ax. y := ay ]
  width: w height: h [
    (w = width and: [h = height]) ifTrue: [^self].
    width := w max: 1. height := h max: 1.
    form isNil ifFalse: [ | f | f := self newForm. f draw: form atX: 0 y: 0. form := f]
  ]
  border: b [ border := b ]
  isMapped [ ^mapped ]
  mapped: aBool [ mapped := aBool ]
  overrideRedirect [ ^overrideRedirect ]
  overrideRedirect: aBool [ overrideRedirect := aBool ]
  masks [ ^masks ]
  properties [ ^properties ]
  owner [ ^owner ]
  inputOnly [ ^inputOnly ]
  inputOnly: aBool [ inputOnly := aBool ]
  doNotPropagate [ ^doNotPropagate ]
  doNotPropagate: m [ doNotPropagate := m ]
  background [ ^background ]
  background: pixel [ background := pixel ]
  borderPixel: p [ borderPixel := p ]
  borderPixel [ ^borderPixel ]
  isRoot [ ^parent isNil ]
  "mapped, and every ancestor mapped"
  isViewable [ ^mapped and: [parent isNil or: [parent isRoot or: [parent isViewable]]] ]
  maskOf: aClient [ ^masks at: aClient ifAbsent: [0] ]
  allMasks [ ^masks inject: 0 into: [:a :m | a bitOr: m] ]
  "position of the origin of the window inside the root (inside the border)"
  rootX [ ^parent isNil ifTrue: [0] ifFalse: [parent rootX + x + border] ]
  rootY [ ^parent isNil ifTrue: [0] ifFalse: [parent rootY + y + border] ]
  isAncestorOf: w [ | p | p := w parent. [p notNil] whileTrue: [p == self ifTrue: [^true]. p := p parent]. ^false ]
  newForm [ ^Form width: width height: height color: (background ifNil: [0]) ]
  form [ ^form ifNil: [form := self newForm] ]
  hasForm [ ^form notNil ]
  "the window and its mapped inferiors, composed (border not included)"
  composed [
    | f |
    f := form isNil ifTrue: [self newForm] ifFalse: [form copyRect: (Rect x: 0 y: 0 width: width height: height)].
    children do: [:c | c isMapped ifTrue: [c drawOn: f]].
    ^f
  ]
  drawOn: aForm [
    | b |
    inputOnly ifTrue: [^children do: [:c | c isMapped ifTrue: [c drawOn: aForm]]].
    border > 0 ifTrue: [
      b := Form width: width + (2 * border) height: height + (2 * border) color: borderPixel.
      aForm draw: b atX: x y: y].
    aForm draw: self composed atX: x + border y: y + border
  ]
  printOn: aStream [ aStream nextPutAll: 'X11SimWindow('; print: id; nextPut: $) ]
]

"A client connection of the simulated server"
Object subclass: X11SimClient [
  | server socket index base sequence saveSet alive name |
  X11SimClient class >> server: s socket: sock index: i [ ^self basicNew setServer: s socket: sock index: i ]
  setServer: s socket: sock index: i [ server := s. socket := sock. index := i. base := i bitShift: 21. sequence := 0. saveSet := OrderedCollection new. alive := true ]
  index [ ^index ]
  base [ ^base ]
  "XIDs this client may create"
  owns: anId [ ^(anId bitAnd: 16rFFE00000) = base ]
  sequence [ ^sequence ]
  next [ sequence := sequence + 1 bitAnd: 65535 ]
  saveSet [ ^saveSet ]
  isAlive [ ^alive ]
  socket [ ^socket ]
  name [ ^name ]
  name: aString [ name := aString ]
  "an event (X11Event) with this client's sequence"
  send: anEvent [
    alive ifFalse: [^self].
    anEvent sequence: sequence.
    self sendBytes: anEvent bytes
  ]
  sendBytes: aString [ alive ifFalse: [^self]. [socket send: aString] on: NetError do: [:e | alive := false. e return: nil] ]
  kill [ alive ifFalse: [^self]. alive := false. socket close ]
  died [ alive := false ]
  printOn: aStream [ aStream nextPutAll: 'X11SimClient('; print: index; nextPut: $) ]
]

Object subclass: X11ServerSimulator [
  | listener path clients windows root atoms atomNames selections focus focusRevert width height
    pointerX pointerY buttons grab implicitGrab passiveGrabs keyGrabs frozen keymap modmap time
    pixmaps gcs fonts cursors log nextClient maxPropertyBytes lock keyboardGrab |
  "a simulated screen of w × h pixels on a Unix socket"
  X11ServerSimulator class >> listenOn: aPath width: w height: h [ ^self basicNew setPath: aPath width: w height: h ]
  X11ServerSimulator class >> rootId [ ^16r100 ]
  X11ServerSimulator class >> rootVisual [ ^16r21 ]
  "keysyms of the simulated keyboard: two per keycode from keycode 8"
  X11ServerSimulator class >> keysyms [
    | k |
    k := OrderedCollection new.
    "8-33: a-z"
    97 to: 122 do: [:c | k add: c; add: c - 32].
    "34-43: 0-9"
    48 to: 57 do: [:c | k add: c; add: 0].
    "44-: Tab Escape Return BackSpace space Left Up Right Down F1-F12 Shift_L Control_L Alt_L Super_L Num_Lock Caps_Lock Delete"
    #(16rFF09 16rFF1B 16rFF0D 16rFF08 32 16rFF51 16rFF52 16rFF53 16rFF54) do: [:s | k add: s; add: 0].
    16rFFBE to: 16rFFC9 do: [:s | k add: s; add: 0].
    #(16rFFE1 16rFFE3 16rFFE9 16rFFEB 16rFF7F 16rFFE5 16rFFFF) do: [:s | k add: s; add: 0].
    ^k asArray
  ]
  setPath: aPath width: w height: h [
    path := aPath. width := w. height := h.
    clients := OrderedCollection new. windows := Dictionary new.
    root := X11SimWindow id: X11ServerSimulator rootId parent: nil owner: nil.
    root width: w height: h; mapped: true; background: 16r505050.
    windows at: root id put: root.
    atoms := Dictionary new. atomNames := Dictionary new.
    X11Atoms predefined doWithIndex: [:n :i | atoms at: n put: i. atomNames at: i put: n].
    selections := Dictionary new.
    focus := 1. focusRevert := 1.
    pointerX := 0. pointerY := 0. buttons := 0.
    passiveGrabs := OrderedCollection new. keyGrabs := OrderedCollection new.
    keymap := X11ServerSimulator keysyms.
    "Shift Lock Control Mod1(Alt) Mod2(NumLock) Mod3 Mod4(Super) Mod5"
    modmap := {self keycodeOf: 16rFFE1. self keycodeOf: 16rFFE5. self keycodeOf: 16rFFE3. self keycodeOf: 16rFFE9.
      self keycodeOf: 16rFF7F. 0. self keycodeOf: 16rFFEB. 0}.
    time := 1000. pixmaps := Dictionary new. gcs := Set new. fonts := Set new. cursors := Set new.
    log := OrderedCollection new. nextClient := 1. maxPropertyBytes := 1048576. frozen := nil.
    lock := Semaphore forMutualExclusion.
    listener := ServerSocket listenOnUnix: aPath.
    [self acceptLoop] forkAt: Processor activePriority
  ]
  path [ ^path ]
  root [ ^root ]
  width [ ^width ]
  height [ ^height ]
  windows [ ^windows ]
  "the connected clients (a closed one stays until the server has cleaned up after it)"
  clients [ ^clients asArray ]
  window: anId [ ^windows at: anId ifAbsent: [nil] ]
  focus [ ^focus ]
  atomNamed: aString [ ^atoms at: aString ifAbsent: [nil] ]
  nameOfAtom: n [ ^atomNames at: n ifAbsent: [nil] ]
  selectionOwner: anAtomName [ ^(selections at: (self atomNamed: anAtomName) ifAbsent: [nil]) ifNotNil: [:a | a first] ]
  "requests that were refused, as texts (for tests)"
  log [ ^log ]
  "the active pointer grab {client. window. mask} or nil"
  grab [ ^grab ]
  "the active keyboard grab {client. window} (nil: none)"
  keyboardGrab [ ^keyboardGrab ]
  pointer [ ^{pointerX. pointerY} ]
  close [
    listener close.
    clients do: [:c | c kill]
  ]
  keycodeOf: keysym [
    1 to: keymap size by: 2 do: [:i | (keymap at: i) = keysym ifTrue: [^8 + (i - 1 // 2)]].
    ^0
  ]

  "--- connections"
  acceptLoop [
    | s |
    [(s := listener accept) notNil] whileTrue: [self startClient: s]
  ]
  "in a method of its own: a block of the loop above would share its temporaries with the next turn"
  startClient: s [
    | c |
    c := X11SimClient server: self socket: s index: nextClient.
    nextClient := nextClient + 1.
    clients add: c.
    [self serve: c] forkAt: Processor activePriority
  ]
  read: n from: aClient [
    | b |
    b := aClient socket receive: n.
    b size < n ifTrue: [^nil].
    ^b
  ]
  "one request at a time for the whole server, as a real X server: the events of one client's request
   reach the others between their requests, so sequence numbers never go back"
  critical: aBlock [ ^lock critical: aBlock ]
  serve: aClient [
    [(self handshake: aClient) ifTrue: [
      [aClient isAlive and: [self serveRequest: aClient]] whileTrue]]
      on: X11Error do: [:e | log add: 'client ' , aClient index printString , ': ' , e messageText. e return: nil].
    self critical: [self clientGone: aClient]
  ]
  handshake: aClient [
    | h r n d |
    h := self read: 12 from: aClient.
    h isNil ifTrue: [^false].
    r := X11Reader on: h.
    r u8 = 16r6C ifFalse: [^X11Error new signal: 'x11 server: only little-endian clients'].
    r skip: 1. r u16 = 11 ifFalse: [^X11Error new signal: 'x11 server: protocol 11 only'].
    r skip: 2. n := r u16. d := r u16.
    (n > 256 or: [d > 256]) ifTrue: [^X11Error new signal: 'x11 server: authorization too long'].
    (n + 3 // 4 * 4) + (d + 3 // 4 * 4) > 0 ifTrue: [(self read: (n + 3 // 4 * 4) + (d + 3 // 4 * 4) from: aClient) isNil ifTrue: [^false]].
    aClient sendBytes: (X11Setup replyBase: aClient base mask: 16r1FFFFF root: root id width: width height: height
      visual: X11ServerSimulator rootVisual vendor: 'st simulated X server').
    ^true
  ]
  "one request; false when the client is gone"
  serveRequest: aClient [
    | h op data len body r |
    h := self read: 4 from: aClient.
    h isNil ifTrue: [^false].
    op := (h at: 1) value. data := (h at: 2) value. len := (h at: 3) value + ((h at: 4) value bitShift: 8).
    len = 0 ifTrue: [self critical: [aClient next. self error: 16 client: aClient value: 0 major: op]. ^false].
    body := len = 1 ifTrue: [''] ifFalse: [self read: len * 4 - 4 from: aClient].
    body isNil ifTrue: [^false].
    r := X11Reader on: body.
    self critical: [
      aClient next.
      [self dispatch: op data: data reader: r client: aClient]
        on: X11SimRequestError do: [:e | self error: e code client: aClient value: e value major: op. e return: nil]].
    ^true
  ]
  "an error message to the client (code, bad value, major opcode)"
  error: code client: aClient value: v major: op [
    | w |
    log add: (X11ProtocolError codeName: code) , ' for request ' , op printString , ' of client ' , aClient index printString.
    w := X11Writer new.
    w u8: 0; u8: code; u16: aClient sequence; u32: v; u16: 0; u8: op; zeros: 21.
    aClient sendBytes: w contents
  ]
  fail: code value: v [ ^X11SimRequestError new code: code value: v; signal ]
  "a reply: data byte and body (the 24 bytes after the header and the rest), padded"
  reply: aClient data: d body: aString [
    | w extra b |
    b := aString.
    b size < 24 ifTrue: [b := b , (String new: 24 - b size withAll: (Character value: 0))].
    extra := b size - 24 + 3 // 4.
    b := b , (String new: extra * 4 - (b size - 24) withAll: (Character value: 0)).
    w := X11Writer new.
    w u8: 1; u8: d; u16: aClient sequence; u32: extra; bytes: b.
    aClient sendBytes: w contents
  ]
  body: aBlock [ | w | w := X11Writer new. aBlock value: w. ^w contents ]
  windowFor: anId [ ^(windows at: anId ifAbsent: [nil]) ifNil: [self fail: 3 value: anId] ]
  drawableFor: anId [ (pixmaps includesKey: anId) ifTrue: [^pixmaps at: anId]. ^(windows at: anId ifAbsent: [nil]) ifNil: [self fail: 9 value: anId] ]
  newId: anId client: aClient [
    ((aClient owns: anId) and: [(windows includesKey: anId) not and: [(pixmaps includesKey: anId) not]])
      ifFalse: [self fail: 14 value: anId]
  ]
  tick [ time := time + 1. ^time ]
  "the elements of aCollection for which aBlock is false"
  prune: aCollection where: aBlock [ | r | r := OrderedCollection new. aCollection do: [:g | (aBlock value: g) ifFalse: [r add: g]]. ^r ]

  "--- requests"
  dispatch: op data: d reader: r client: c [
    op = 1 ifTrue: [^self createWindow: r depth: d client: c].
    op = 2 ifTrue: [ | w | w := self windowFor: r u32. ^self change: w attributes: r u32 from: r client: c].
    op = 3 ifTrue: [^self getWindowAttributes: (self windowFor: r u32) client: c].
    op = 4 ifTrue: [^self destroy: (self windowFor: r u32)].
    op = 6 ifTrue: [^self changeSaveSet: (self windowFor: r u32) mode: d client: c].
    op = 7 ifTrue: [ | w p | w := self windowFor: r u32. p := self windowFor: r u32. ^self reparent: w to: p x: r i16 y: r i16 client: c].
    op = 8 ifTrue: [^self map: (self windowFor: r u32) client: c].
    op = 9 ifTrue: [ | w | w := self windowFor: r u32. ^w children copy do: [:k | k isMapped ifFalse: [self map: k client: c]]].
    op = 10 ifTrue: [^self unmap: (self windowFor: r u32) synthetic: false].
    op = 12 ifTrue: [^self configureRequest: r client: c].
    op = 14 ifTrue: [^self getGeometry: r u32 client: c].
    op = 15 ifTrue: [^self queryTree: (self windowFor: r u32) client: c].
    op = 16 ifTrue: [^self internAtom: r onlyIfExists: d = 1 client: c].
    op = 17 ifTrue: [ | n | n := self nameOfAtom: r u32. n isNil ifTrue: [^self fail: 5 value: 0].
      ^self reply: c data: 0 body: (self body: [:w | w u16: n size; zeros: 22; bytes: n])].
    op = 18 ifTrue: [^self changeProperty: r mode: d client: c].
    op = 19 ifTrue: [ | w a | w := self windowFor: r u32. a := r u32. ^self deleteProperty: a of: w].
    op = 20 ifTrue: [^self getProperty: r delete: d = 1 client: c].
    op = 22 ifTrue: [^self setSelectionOwner: r client: c].
    op = 23 ifTrue: [ | s | s := selections at: r u32 ifAbsent: [nil]. ^self reply: c data: 0 body: (self body: [:w | w u32: (s isNil ifTrue: [0] ifFalse: [s first])])].
    op = 25 ifTrue: [^self sendEvent: r propagate: d = 1 client: c].
    op = 26 ifTrue: [^self grabPointer: r ownerEvents: d = 1 client: c].
    op = 27 ifTrue: [(grab notNil and: [grab first == c]) ifTrue: [grab := nil. frozen := nil]. ^self].
    op = 28 ifTrue: [^self grabButton: r client: c].
    op = 29 ifTrue: [ | w m | w := self windowFor: r u32. m := r u16.
      ^passiveGrabs := self prune: passiveGrabs where: [:g | g first == c and: [(g at: 2) == w and: [(d = 0 or: [(g at: 3) = d]) and: [m = 16r8000 or: [(g at: 4) = m]]]]]].
    op = 31 ifTrue: [ | w | w := self windowFor: r u32.
      (keyboardGrab notNil and: [keyboardGrab first ~~ c]) ifTrue: [^self reply: c data: 1 body: ''].
      w isViewable ifFalse: [^self reply: c data: 3 body: ''].
      keyboardGrab := {c. w}.
      ^self reply: c data: 0 body: ''].
    op = 32 ifTrue: [(keyboardGrab notNil and: [keyboardGrab first == c]) ifTrue: [keyboardGrab := nil]. ^self].
    op = 33 ifTrue: [^self grabKey: r keycode: nil client: c].
    op = 34 ifTrue: [ | w m | w := self windowFor: r u32. m := r u16.
      ^keyGrabs := self prune: keyGrabs where: [:g | g first == c and: [(g at: 2) == w and: [(d = 0 or: [(g at: 3) = d]) and: [m = 16r8000 or: [(g at: 4) = m]]]]]].
    op = 35 ifTrue: [^self allowEvents: d client: c].
    op = 38 ifTrue: [^self queryPointer: (self windowFor: r u32) client: c].
    op = 42 ifTrue: [^self setInputFocus: r u32 revertTo: d client: c].
    op = 43 ifTrue: [^self reply: c data: focusRevert body: (self body: [:w | w u32: focus])].
    op = 45 ifTrue: [ | id n | id := r u32. n := r u16. r skip: 2. (r bytes: n) = 'cursor' ifFalse: [^self fail: 15 value: 0]. ^fonts add: id].
    op = 46 ifTrue: [^fonts remove: r u32 ifAbsent: [self fail: 7 value: 0]].
    op = 53 ifTrue: [ | id dr w h | id := r u32. dr := r u32. w := r u16. h := r u16. self newId: id client: c.
      d = 24 ifFalse: [^self fail: 2 value: d]. (w * h > 16777216 or: [w * h = 0]) ifTrue: [^self fail: 11 value: 0].
      ^pixmaps at: id put: (Form width: w height: h)].
    op = 54 ifTrue: [^pixmaps removeKey: r u32 ifAbsent: [self fail: 4 value: 0]].
    op = 55 ifTrue: [^gcs add: r u32].
    op = 56 ifTrue: [^self].
    op = 60 ifTrue: [^gcs remove: r u32 ifAbsent: [self fail: 13 value: 0]].
    op = 61 ifTrue: [^self clearArea: r exposures: d = 1].
    op = 72 ifTrue: [^self putImage: r format: d].
    op = 73 ifTrue: [^self getImage: r client: c].
    op = 94 ifTrue: [^cursors add: r u32].
    op = 95 ifTrue: [^cursors remove: r u32 ifAbsent: [nil]].
    op = 98 ifTrue: [^self reply: c data: 0 body: ''].
    op = 101 ifTrue: [^self keyboardMapping: r client: c].
    op = 113 ifTrue: [^self killClient: r u32].
    op = 119 ifTrue: [^self reply: c data: 1 body: (self body: [:w | w zeros: 24. modmap do: [:k | w u8: k]])].
    op = 127 ifTrue: [^self].
    ^self fail: 1 value: 0
  ]
  createWindow: r depth: d client: c [
    | id p w cls |
    id := r u32. p := self windowFor: r u32.
    self newId: id client: c.
    w := X11SimWindow id: id parent: p owner: c.
    w x: r i16 y: r i16.
    w width: r u16 height: r u16.
    w border: r u16.
    cls := r u16.
    cls = 2 ifTrue: [w inputOnly: true].
    r u32.
    windows at: id put: w.
    p children addLast: w.
    self change: w attributes: r u32 from: r client: c.
    self deliver: #CreateNotify fields: {#parent -> p id. #window -> id. #x -> w x. #y -> w y. #width -> w width. #height -> w height.
      #borderWidth -> w border. #overrideRedirect -> w overrideRedirect} to: p mask: 16r80000
  ]
  change: w attributes: mask from: r client: c [
    (X11Values read: X11Values windowAttributes mask: mask from: r) do: [:a | | k v |
      k := a key. v := a value.
      k == #backgroundPixel ifTrue: [w background: v].
      k == #borderPixel ifTrue: [w borderPixel: v].
      k == #overrideRedirect ifTrue: [w overrideRedirect: v ~= 0].
      k == #doNotPropagateMask ifTrue: [w doNotPropagate: v].
      k == #eventMask ifTrue: [
        "SubstructureRedirect, ResizeRedirect and ButtonPress: one client at a time"
        #(16r100000 16r40000 4) do: [:bit |
          ((v bitAnd: bit) ~= 0 and: [w masks keys anySatisfy: [:o | o ~~ c and: [o isAlive and: [((w maskOf: o) bitAnd: bit) ~= 0]]]])
            ifTrue: [^self fail: 10 value: w id]].
        v = 0 ifTrue: [w masks removeKey: c ifAbsent: [nil]] ifFalse: [w masks at: c put: v]]]
  ]
  getWindowAttributes: w client: c [
    self reply: c data: 0 body: (self body: [:b |
      b u32: X11ServerSimulator rootVisual; u16: (w inputOnly ifTrue: [2] ifFalse: [1]); u8: 0; u8: 1; u32: 0; u32: 0;
        u8: 0; u8: 1; u8: (w isViewable ifTrue: [2] ifFalse: [w isMapped ifTrue: [1] ifFalse: [0]]); u8: (w overrideRedirect ifTrue: [1] ifFalse: [0]);
        u32: 0; u32: w allMasks; u32: (w maskOf: c); u16: w doNotPropagate; u16: 0])
  ]
  destroy: w [
    w isRoot ifTrue: [^self].
    w isMapped ifTrue: [self unmap: w synthetic: false].
    self destroyTree: w
  ]
  destroyTree: w [
    w children copy reverseDo: [:k | self destroyTree: k].
    self deliver: #DestroyNotify fields: {#event -> w id. #window -> w id} to: w mask: 16r20000.
    self deliver: #DestroyNotify fields: {#event -> w parent id. #window -> w id} to: w parent mask: 16r80000.
    w parent children remove: w ifAbsent: [nil].
    windows removeKey: w id ifAbsent: [nil].
    clients do: [:c | c saveSet remove: w ifAbsent: [nil]].
    passiveGrabs := self prune: passiveGrabs where: [:g | (g at: 2) == w].
    keyGrabs := self prune: keyGrabs where: [:g | (g at: 2) == w].
    (grab notNil and: [(grab at: 2) == w]) ifTrue: [grab := nil. frozen := nil].
    (implicitGrab notNil and: [(implicitGrab at: 2) == w]) ifTrue: [implicitGrab := nil].
    (keyboardGrab notNil and: [(keyboardGrab at: 2) == w]) ifTrue: [keyboardGrab := nil].
    focus = w id ifTrue: [self revertFocusFrom: w]
  ]
  changeSaveSet: w mode: m client: c [
    (c owns: w id) ifTrue: [^self fail: 8 value: w id].
    m = 0 ifTrue: [(c saveSet includes: w) ifFalse: [c saveSet add: w]] ifFalse: [c saveSet remove: w ifAbsent: [nil]]
  ]
  reparent: w to: p x: ax y: ay client: c [
    | was old |
    (w isRoot or: [w == p or: [w isAncestorOf: p]]) ifTrue: [^self fail: 8 value: w id].
    was := w isMapped.
    was ifTrue: [self unmap: w synthetic: false].
    old := w parent.
    old children remove: w.
    p children addLast: w.
    w parent: p.
    w x: ax y: ay.
    self deliver: #ReparentNotify fields: {#event -> w id. #window -> w id. #parent -> p id. #x -> ax. #y -> ay. #overrideRedirect -> w overrideRedirect} to: w mask: 16r20000.
    self deliver: #ReparentNotify fields: {#event -> old id. #window -> w id. #parent -> p id. #x -> ax. #y -> ay. #overrideRedirect -> w overrideRedirect} to: old mask: 16r80000.
    self deliver: #ReparentNotify fields: {#event -> p id. #window -> w id. #parent -> p id. #x -> ax. #y -> ay. #overrideRedirect -> w overrideRedirect} to: p mask: 16r80000.
    was ifTrue: [self map: w client: c]
  ]
  "the client that redirects the children of w (SubstructureRedirect), nil when none"
  redirectorOf: w [ w masks keysAndValuesDo: [:k :m | (k isAlive and: [(m bitAnd: 16r100000) ~= 0]) ifTrue: [^k]]. ^nil ]
  map: w client: c [
    | red |
    w isMapped ifTrue: [^self].
    red := w parent isNil ifTrue: [nil] ifFalse: [self redirectorOf: w parent].
    (red notNil and: [red ~~ c and: [w overrideRedirect not]]) ifTrue: [
      ^self deliverTo: red event: (X11Event type: #MapRequest fields: {#parent -> w parent id. #window -> w id})].
    w mapped: true.
    self deliver: #MapNotify fields: {#event -> w id. #window -> w id. #overrideRedirect -> w overrideRedirect} to: w mask: 16r20000.
    self deliver: #MapNotify fields: {#event -> w parent id. #window -> w id. #overrideRedirect -> w overrideRedirect} to: w parent mask: 16r80000.
    w isViewable ifTrue: [self exposeTree: w]
  ]
  exposeTree: w [
    w inputOnly ifFalse: [self deliver: #Expose fields: {#window -> w id. #x -> 0. #y -> 0. #width -> w width. #height -> w height. #count -> 0} to: w mask: 16r8000].
    w children do: [:k | k isMapped ifTrue: [self exposeTree: k]]
  ]
  unmap: w synthetic: aBool [
    w isMapped ifFalse: [^self].
    w mapped: false.
    self deliver: #UnmapNotify fields: {#event -> w id. #window -> w id. #fromConfigure -> false} to: w mask: 16r20000.
    self deliver: #UnmapNotify fields: {#event -> w parent id. #window -> w id. #fromConfigure -> false} to: w parent mask: 16r80000.
    (self window: focus) ifNotNil: [:f | (f == w or: [w isAncestorOf: f]) ifTrue: [self revertFocusFrom: w]]
  ]
  revertFocusFrom: w [
    | old |
    old := focus.
    focusRevert = 2
      ifTrue: [ | p | p := w parent. [p notNil and: [p isViewable not]] whileTrue: [p := p parent]. focus := p isNil ifTrue: [root id] ifFalse: [p id]]
      ifFalse: [focus := focusRevert = 1 ifTrue: [1] ifFalse: [0]].
    focusRevert := 0.
    self focusChangedFrom: old
  ]
  configureRequest: r client: c [
    | w mask vals red get |
    w := self windowFor: r u32.
    mask := r u16. r skip: 2.
    vals := X11Values read: X11Values configure mask: mask from: r.
    get := [:k :default | (vals detect: [:a | a key == k] ifNone: [nil]) ifNil: [default] ifNotNil: [:a | a value]].
    red := w parent isNil ifTrue: [nil] ifFalse: [self redirectorOf: w parent].
    (red notNil and: [red ~~ c and: [w overrideRedirect not]]) ifTrue: [
      ^self deliverTo: red event: (X11Event type: #ConfigureRequest fields: {
        #stackMode -> (get value: #stackMode value: 0). #parent -> w parent id. #window -> w id. #sibling -> (get value: #sibling value: 0).
        #x -> (self signed16: (get value: #x value: w x)). #y -> (self signed16: (get value: #y value: w y)).
        #width -> (get value: #width value: w width). #height -> (get value: #height value: w height).
        #borderWidth -> (get value: #borderWidth value: w border). #valueMask -> mask})].
    ((get value: #width value: 1) = 0 or: [(get value: #height value: 1) = 0]) ifTrue: [^self fail: 2 value: 0].
    w x: (self signed16: (get value: #x value: w x)) y: (self signed16: (get value: #y value: w y)).
    w width: (get value: #width value: w width) height: (get value: #height value: w height).
    w border: (get value: #borderWidth value: w border).
    (vals anySatisfy: [:a | a key == #stackMode]) ifTrue: [
      self restack: w mode: (get value: #stackMode value: 0) sibling: ((get value: #sibling value: 0) = 0 ifTrue: [nil] ifFalse: [self windowFor: (get value: #sibling value: 0)])].
    self notifyConfigure: w
  ]
  signed16: v [ | u | u := v bitAnd: 65535. ^u >= 32768 ifTrue: [u - 65536] ifFalse: [u] ]
  restack: w mode: m sibling: s [
    | list |
    list := w parent children.
    (s notNil and: [s parent ~~ w parent]) ifTrue: [^self fail: 8 value: s id].
    list remove: w.
    m = 0 ifTrue: [s isNil ifTrue: [list addLast: w] ifFalse: [list add: w beforeIndex: (list indexOf: s) + 1]].
    m = 1 ifTrue: [s isNil ifTrue: [list addFirst: w] ifFalse: [list add: w beforeIndex: (list indexOf: s)]].
    (m between: 2 and: 4) ifTrue: [list addLast: w]
  ]
  notifyConfigure: w [
    | above i |
    i := w parent children indexOf: w.
    above := i > 1 ifTrue: [(w parent children at: i - 1) id] ifFalse: [0].
    self deliver: #ConfigureNotify fields: {#event -> w id. #window -> w id. #aboveSibling -> above. #x -> w x. #y -> w y.
      #width -> w width. #height -> w height. #borderWidth -> w border. #overrideRedirect -> w overrideRedirect} to: w mask: 16r20000.
    self deliver: #ConfigureNotify fields: {#event -> w parent id. #window -> w id. #aboveSibling -> above. #x -> w x. #y -> w y.
      #width -> w width. #height -> w height. #borderWidth -> w border. #overrideRedirect -> w overrideRedirect} to: w parent mask: 16r80000
  ]
  getGeometry: anId client: c [
    | d |
    d := self drawableFor: anId.
    (d isKindOf: X11SimWindow)
      ifTrue: [self reply: c data: 24 body: (self body: [:b | b u32: root id; i16: d x; i16: d y; u16: d width; u16: d height; u16: d border])]
      ifFalse: [self reply: c data: 24 body: (self body: [:b | b u32: root id; i16: 0; i16: 0; u16: d width; u16: d height; u16: 0])]
  ]
  queryTree: w client: c [
    self reply: c data: 0 body: (self body: [:b |
      b u32: root id; u32: (w parent isNil ifTrue: [0] ifFalse: [w parent id]); u16: w children size; zeros: 14.
      w children do: [:k | b u32: k id]])
  ]
  internAtom: r onlyIfExists: aBool client: c [
    | n name id |
    n := r u16. r skip: 2. name := r bytes: n.
    id := atoms at: name ifAbsent: [nil].
    (id isNil and: [aBool not]) ifTrue: [
      atoms size > 100000 ifTrue: [^self fail: 11 value: 0].
      id := atoms size + 1. atoms at: name put: id. atomNames at: id put: name].
    self reply: c data: 0 body: (self body: [:b | b u32: (id ifNil: [0])])
  ]
  changeProperty: r mode: m client: c [
    | w prop type f n bytes old new |
    w := self windowFor: r u32. prop := r u32. type := r u32. f := r u8. r skip: 3. n := r u32.
    (self nameOfAtom: prop) isNil ifTrue: [^self fail: 5 value: prop].
    (#(8 16 32) includes: f) ifFalse: [^self fail: 2 value: f].
    n * (f // 8) > r remaining ifTrue: [^self fail: 16 value: 0].
    bytes := r bytes: n * (f // 8).
    old := w properties at: prop ifAbsent: [nil].
    (m > 0 and: [old notNil and: [old type ~= type or: [old format ~= f]]]) ifTrue: [^self fail: 8 value: w id].
    new := (m = 0 or: [old isNil]) ifTrue: [bytes] ifFalse: [m = 1 ifTrue: [bytes , old value] ifFalse: [old value , bytes]].
    new size > maxPropertyBytes ifTrue: [^self fail: 11 value: 0].
    w properties at: prop put: (X11Property type: type format: f value: new bytesAfter: 0).
    self deliver: #PropertyNotify fields: {#window -> w id. #atom -> prop. #time -> self tick. #state -> 0} to: w mask: 16r400000
  ]
  deleteProperty: prop of: w [
    (w properties includesKey: prop) ifFalse: [^self].
    w properties removeKey: prop.
    self deliver: #PropertyNotify fields: {#window -> w id. #atom -> prop. #time -> self tick. #state -> 1} to: w mask: 16r400000
  ]
  getProperty: r delete: del client: c [
    | w prop type off len p size start n after val |
    w := self windowFor: r u32. prop := r u32. type := r u32. off := r u32. len := r u32.
    p := w properties at: prop ifAbsent: [nil].
    p isNil ifTrue: [^self reply: c data: 0 body: (self body: [:b | b u32: 0; u32: 0; u32: 0])].
    (type ~= 0 and: [type ~= p type]) ifTrue: [^self reply: c data: p format body: (self body: [:b | b u32: p type; u32: p value size; u32: 0])].
    size := p value size.
    start := off * 4.
    start > size ifTrue: [^self fail: 2 value: off].
    n := (size - start) min: len * 4.
    after := size - (start + n).
    val := p value copyFrom: start + 1 to: start + n.
    self reply: c data: p format body: (self body: [:b | b u32: p type; u32: after; u32: n // (p format // 8); zeros: 12; bytes: val]).
    (del and: [after = 0]) ifTrue: [self deleteProperty: prop of: w]
  ]
  setSelectionOwner: r client: c [
    | owner sel t old |
    owner := r u32. sel := r u32. t := r u32.
    (owner ~= 0 and: [(windows includesKey: owner) not]) ifTrue: [^self fail: 3 value: owner].
    old := selections at: sel ifAbsent: [nil].
    (old notNil and: [(old at: 2) ~~ c]) ifTrue: [
      (old at: 2) send: (X11Event type: #SelectionClear fields: {#time -> self tick. #owner -> old first. #selection -> sel})].
    owner = 0 ifTrue: [selections removeKey: sel ifAbsent: [nil]] ifFalse: [selections at: sel put: {owner. c}]
  ]
  sendEvent: r propagate: prop client: c [
    | dest mask raw ev w |
    dest := r u32. mask := r u32. raw := r bytes: 32.
    w := dest = 1 ifTrue: [self window: focus] ifFalse: [dest = 0 ifTrue: [self windowAt: pointerX y: pointerY] ifFalse: [self windowFor: dest]].
    w isNil ifTrue: [^self].
    ev := X11Event decode: raw.
    ev beSent.
    mask = 0
      ifTrue: [w owner isNil ifFalse: [self deliverTo: w owner event: ev]]
      ifFalse: [w masks keysAndValuesDo: [:k :m | (m bitAnd: mask) ~= 0 ifTrue: [self deliverTo: k event: ev]]]
  ]
  grabPointer: r ownerEvents: own client: c [
    | w mask pm cursor |
    w := self windowFor: r u32. mask := r u16. pm := r u8. r u8. r u32. cursor := r u32.
    (grab notNil and: [grab first ~~ c]) ifTrue: [^self reply: c data: 1 body: ''].
    w isViewable ifFalse: [^self reply: c data: 3 body: ''].
    grab := {c. w. mask. own}.
    pm = 0 ifTrue: [frozen := OrderedCollection new].
    self reply: c data: 0 body: ''
  ]
  grabButton: r client: c [
    | own w mask pm button mods |
    w := self windowFor: r u32. mask := r u16. pm := r u8. r u8. r u32. r u32. button := r u8. r u8. mods := r u16.
    (passiveGrabs anySatisfy: [:g | g first ~~ c and: [(g at: 2) == w and: [(g at: 3) = button and: [(g at: 4) = mods]]]])
      ifTrue: [^self fail: 10 value: w id].
    passiveGrabs := self prune: passiveGrabs where: [:g | g first == c and: [(g at: 2) == w and: [(g at: 3) = button and: [(g at: 4) = mods]]]].
    passiveGrabs add: {c. w. button. mods. mask. pm}
  ]
  grabKey: r keycode: ignored client: c [
    | w mods key |
    w := self windowFor: r u32. mods := r u16. key := r u8.
    (keyGrabs anySatisfy: [:g | g first ~~ c and: [(g at: 2) == w and: [(g at: 3) = key and: [(g at: 4) = mods]]]])
      ifTrue: [^self fail: 10 value: w id].
    keyGrabs := self prune: keyGrabs where: [:g | g first == c and: [(g at: 2) == w and: [(g at: 3) = key and: [(g at: 4) = mods]]]].
    keyGrabs add: {c. w. key. mods}
  ]
  allowEvents: mode client: c [
    | evs |
    (grab isNil or: [grab first ~~ c]) ifTrue: [^self].
    evs := frozen ifNil: [#()].
    frozen := nil.
    mode = 2 ifTrue: [ | g |
      "ReplayPointer: the grab ends, the frozen press goes to the windows below the grab window"
      g := grab. grab := nil.
      ^evs do: [:e | self deliverPointer: e first type: (e at: 2) below: nil]].
    evs do: [:e | self deliverToGrab: e first type: (e at: 2)]
  ]
  queryPointer: w client: c [
    | child |
    child := self windowAt: pointerX y: pointerY.
    [child notNil and: [child parent ~~ w and: [child parent notNil]]] whileTrue: [child := child parent].
    (child notNil and: [child parent ~~ w]) ifTrue: [child := nil].
    self reply: c data: 1 body: (self body: [:b |
      b u32: root id; u32: (child isNil ifTrue: [0] ifFalse: [child id]); i16: pointerX; i16: pointerY;
        i16: pointerX - w rootX; i16: pointerY - w rootY; u16: buttons])
  ]
  setInputFocus: anId revertTo: rv client: c [
    | old |
    (anId > 1 and: [(self windowFor: anId) isViewable not]) ifTrue: [^self fail: 8 value: anId].
    old := focus.
    focus := anId. focusRevert := rv.
    self focusChangedFrom: old
  ]
  focusChangedFrom: old [
    old = focus ifTrue: [^self].
    (self window: old) ifNotNil: [:w | self deliver: #FocusOut fields: {#detail -> 3. #event -> w id. #mode -> 0} to: w mask: 16r200000].
    (self window: focus) ifNotNil: [:w | self deliver: #FocusIn fields: {#detail -> 3. #event -> w id. #mode -> 0} to: w mask: 16r200000]
  ]
  clearArea: r exposures: ex [
    | w x y wd h f |
    w := self windowFor: r u32. x := r i16. y := r i16. wd := r u16. h := r u16.
    wd = 0 ifTrue: [wd := w width - x]. h = 0 ifTrue: [h := w height - y].
    w background isNil ifFalse: [
      f := Form width: (wd max: 1) height: (h max: 1) color: w background.
      w form draw: f atX: x y: y].
    ex ifTrue: [self deliver: #Expose fields: {#window -> w id. #x -> x. #y -> y. #width -> wd. #height -> h. #count -> 0} to: w mask: 16r8000]
  ]
  putImage: r format: fmt [
    | d w h dx dy depth n f dest |
    d := self drawableFor: r u32. r u32. w := r u16. h := r u16. dx := r i16. dy := r i16. r u8. depth := r u8. r skip: 2.
    (fmt = 2 and: [depth = 24]) ifFalse: [^self fail: 8 value: 0].
    n := w * h * 4.
    n > r remaining ifTrue: [^self fail: 16 value: 0].
    (w = 0 or: [h = 0]) ifTrue: [^self].
    f := Form width: w height: h.
    f bits primReplaceFrom: 1 to: n with: (r bytes: n) startingAt: 1.
    dest := (d isKindOf: X11SimWindow) ifTrue: [d form] ifFalse: [d].
    dest draw: f atX: dx y: dy
  ]
  getImage: r client: c [
    | d x y w h src f bits s |
    d := self drawableFor: r u32. x := r i16. y := r i16. w := r u16. h := r u16.
    (w * h > 4194304) ifTrue: [^self fail: 11 value: 0].
    (d isKindOf: X11SimWindow)
      ifTrue: [
        d isViewable ifFalse: [^self fail: 8 value: d id].
        (x < 0 or: [y < 0 or: [x + w > d width or: [y + h > d height]]]) ifTrue: [^self fail: 8 value: d id].
        src := self screenForm.
        f := src copyRect: (Rect x: d rootX + x y: d rootY + y width: w height: h)]
      ifFalse: [
        (x < 0 or: [y < 0 or: [x + w > d width or: [y + h > d height]]]) ifTrue: [^self fail: 8 value: 0].
        f := d copyRect: (Rect x: x y: y width: w height: h)].
    bits := f bits.
    s := String new: bits size.
    s primReplaceFrom: 1 to: bits size with: bits startingAt: 1.
    self reply: c data: 24 body: (self body: [:b | b u32: X11ServerSimulator rootVisual; zeros: 20; bytes: s])
  ]
  keyboardMapping: r client: c [
    | first count |
    first := r u8. count := r u8.
    (first < 8 or: [first + count - 1 > 255]) ifTrue: [^self fail: 2 value: first].
    self reply: c data: 2 body: (self body: [:b |
      b zeros: 24.
      first to: first + count - 1 do: [:k | | i |
        i := k - 8 * 2 + 1.
        b u32: (i <= keymap size ifTrue: [keymap at: i] ifFalse: [0]); u32: (i + 1 <= keymap size ifTrue: [keymap at: i + 1] ifFalse: [0])]])
  ]
  killClient: anId [
    | c |
    c := clients detect: [:k | k isAlive and: [k owns: anId]] ifNone: [nil].
    c isNil ifTrue: [^self fail: 2 value: anId].
    c kill.
    self clientGone: c
  ]
  "a client left: its save-set windows go back to the root (mapped), its windows are destroyed, its
   grabs and selections released"
  clientGone: c [
    | mine |
    c died.
    (clients includes: c) ifFalse: [^self].
    windows values do: [:w | w masks removeKey: c ifAbsent: [nil]].
    c saveSet copy do: [:w | (windows includesKey: w id) ifTrue: [ | p |
      p := w parent.
      [p notNil and: [p owner == c]] whileTrue: [p := p parent].
      p isNil ifTrue: [p := root].
      p == w parent ifFalse: [self reparent: w to: p x: w rootX - p rootX - w border y: w rootY - p rootY - w border client: nil].
      w isMapped ifFalse: [self map: w client: nil]]].
    mine := windows values select: [:w | w owner == c].
    mine do: [:w | ((windows includesKey: w id) and: [w parent owner ~~ c]) ifTrue: [self destroy: w]].
    (grab notNil and: [grab first == c]) ifTrue: [grab := nil. frozen := nil].
    (implicitGrab notNil and: [implicitGrab first == c]) ifTrue: [implicitGrab := nil].
    (keyboardGrab notNil and: [keyboardGrab first == c]) ifTrue: [keyboardGrab := nil].
    passiveGrabs := self prune: passiveGrabs where: [:g | g first == c].
    keyGrabs := self prune: keyGrabs where: [:g | g first == c].
    selections keys asArray do: [:k | ((selections at: k) at: 2) == c ifTrue: [selections removeKey: k]].
    "last: a client counts as connected until the server has cleaned up after it"
    clients remove: c
  ]

  "--- delivery"
  deliverTo: aClient event: anEvent [ aClient send: anEvent ]
  deliver: aType fields: assocs to: w mask: bit [
    w isNil ifTrue: [^self].
    w masks keysAndValuesDo: [:c :m | (m bitAnd: bit) ~= 0 ifTrue: [c send: (X11Event type: aType fields: assocs)]]
  ]

  "--- synthetic input"
  "the deepest viewable window at a root position"
  windowAt: px y: py [
    | w found |
    w := root.
    [found := nil.
     w children reverseDo: [:k |
       (found isNil and: [k isMapped]) ifTrue: [ | kx ky |
         kx := k rootX - k border. ky := k rootY - k border.
         (px >= kx and: [py >= ky and: [px < (kx + k width + (2 * k border)) and: [py < (ky + k height + (2 * k border))]]]) ifTrue: [found := k]]].
     found notNil] whileTrue: [w := found].
    ^w
  ]
  "pointer to (x, y): MotionNotify to the grab or the window below (if it selects PointerMotion)"
  pointerX: px y: py [ self critical: [pointerX := px. pointerY := py. self deliverPointerEvent: #MotionNotify detail: 0 mask: 64] ]
  press: button [ ^self press: button mods: 0 ]
  press: button mods: mods [ self critical: [self basicPress: button mods: mods] ]
  basicPress: button mods: mods [
    | target ev |
    buttons := buttons bitOr: (128 bitShift: button).
    ev := {button. mods}.
    (grab notNil or: [implicitGrab notNil]) ifTrue: [^self pointerToGrab: #ButtonPress detail: button mods: mods].
    target := self windowAt: pointerX y: pointerY.
    "passive grabs: the outermost ancestor with a matching grab"
    (self pathTo: target) do: [:w |
      passiveGrabs do: [:g | | gm |
        gm := g at: 4.
        ((g at: 2) == w and: [((g at: 3) = 0 or: [(g at: 3) = button]) and: [gm = 16r8000 or: [gm = mods]]]) ifTrue: [
          grab := {g first. w. g at: 5. false}.
          (g at: 6) = 0 ifTrue: [frozen := OrderedCollection new. frozen add: {ev. #ButtonPress}].
          ^self sendPointer: #ButtonPress detail: button mods: mods window: w client: g first]]].
    self deliverPointer: ev type: #ButtonPress below: nil
  ]
  release: button [ ^self release: button mods: 0 ]
  release: button mods: mods [ self critical: [self basicRelease: button mods: mods] ]
  basicRelease: button mods: mods [
    buttons := buttons - (buttons bitAnd: (128 bitShift: button)).
    (grab notNil and: [frozen notNil]) ifTrue: [^frozen add: {{button. mods}. #ButtonRelease}].
    self pointerToGrab: #ButtonRelease detail: button mods: mods.
    (buttons bitAnd: 16r1F00) = 0 ifTrue: [implicitGrab := nil]
  ]
  "root-to-target path"
  pathTo: w [ | p r | r := OrderedCollection new. p := w. [p notNil] whileTrue: [r addFirst: p. p := p parent]. ^r ]
  pointerToGrab: type detail: d mods: mods [
    | g bit |
    g := grab ifNil: [implicitGrab].
    g isNil ifTrue: [^self].
    (type == #ButtonPress and: [frozen notNil]) ifTrue: [^frozen add: {{d. mods}. type}].
    bit := type == #ButtonPress ifTrue: [4] ifFalse: [type == #ButtonRelease ifTrue: [8] ifFalse: [64]].
    (((g at: 3) bitAnd: bit) = 0 and: [bit ~= 64 or: [buttons = 0 or: [((g at: 3) bitAnd: 16r2000) = 0]]]) ifTrue: [^self].
    self sendPointer: type detail: d mods: mods window: (g at: 2) client: g first
  ]
  deliverToGrab: ev type: type [ self pointerToGrab: type detail: ev first mods: (ev at: 2) ]
  "propagation from the window under the pointer up to the first that selects the event (stopping
   at the grab window when replaying)"
  deliverPointer: ev type: type below: stop [
    | w bit |
    bit := type == #ButtonPress ifTrue: [4] ifFalse: [8].
    w := self windowAt: pointerX y: pointerY.
    [w notNil and: [w ~~ stop]] whileTrue: [
      (w masks anySatisfy: [:m | (m bitAnd: bit) ~= 0]) ifTrue: [
        w masks keysAndValuesDo: [:c :m | (m bitAnd: bit) ~= 0 ifTrue: [
          type == #ButtonPress ifTrue: [implicitGrab := {c. w. m}].
          self sendPointer: type detail: ev first mods: (ev at: 2) window: w client: c]].
        ^self].
      (w doNotPropagate bitAnd: bit) ~= 0 ifTrue: [^self].
      w := w parent].
    "replay below the grab window: the grab window itself may select the press"
    (stop notNil and: [w == stop]) ifTrue: [^self]
  ]
  deliverPointerEvent: type detail: d mask: bit [
    | w |
    (grab notNil or: [implicitGrab notNil]) ifTrue: [^self pointerToGrab: type detail: d mods: 0].
    w := self windowAt: pointerX y: pointerY.
    [w notNil] whileTrue: [
      (w masks anySatisfy: [:m | (m bitAnd: bit) ~= 0]) ifTrue: [
        ^w masks keysAndValuesDo: [:c :m | (m bitAnd: bit) ~= 0 ifTrue: [self sendPointer: type detail: d mods: 0 window: w client: c]]].
      w := w parent]
  ]
  sendPointer: type detail: d mods: mods window: w client: c [
    | child |
    child := self windowAt: pointerX y: pointerY.
    [child notNil and: [child parent ~~ w]] whileTrue: [child := child parent].
    c send: (X11Event type: type fields: {#detail -> d. #time -> self tick. #root -> root id. #event -> w id.
      #child -> (child isNil ifTrue: [0] ifFalse: [child id]). #rootX -> pointerX. #rootY -> pointerY.
      #eventX -> (pointerX - w rootX). #eventY -> (pointerY - w rootY). #state -> (mods bitOr: (buttons bitAnd: 16r1F00)). #sameScreen -> true})
  ]
  "a key press and release (keysym, modifier state): key grabs first, then the focus window"
  key: keysym [ ^self key: keysym mods: 0 ]
  key: keysym mods: mods [
    self critical: [
      self keyEvent: #KeyPress keysym: keysym mods: mods.
      self keyEvent: #KeyRelease keysym: keysym mods: mods]
  ]
  "a key held down, and let go (modifiers such as Alt held while other keys are pressed)"
  keyDown: keysym mods: mods [ self critical: [self keyEvent: #KeyPress keysym: keysym mods: mods] ]
  keyUp: keysym mods: mods [ self critical: [self keyEvent: #KeyRelease keysym: keysym mods: mods] ]
  keyEvent: type keysym: keysym mods: mods [
    | kc target bit |
    kc := self keycodeOf: keysym.
    kc = 0 ifTrue: [^self].
    "an active keyboard grab takes every key event"
    (keyboardGrab notNil and: [keyboardGrab first isAlive]) ifTrue: [
      ^self sendKey: type code: kc mods: mods window: (keyboardGrab at: 2) client: keyboardGrab first].
    target := focus <= 1 ifTrue: [self windowAt: pointerX y: pointerY] ifFalse: [self window: focus].
    target isNil ifTrue: [^self].
    (self pathTo: target) do: [:w |
      keyGrabs do: [:g |
        ((g at: 2) == w and: [(g at: 3) = kc and: [(g at: 4) = 16r8000 or: [(g at: 4) = mods]]]) ifTrue: [
          ^self sendKey: type code: kc mods: mods window: w client: g first]]].
    bit := type == #KeyPress ifTrue: [1] ifFalse: [2].
    [target notNil] whileTrue: [
      (target masks anySatisfy: [:m | (m bitAnd: bit) ~= 0]) ifTrue: [
        ^target masks keysAndValuesDo: [:c :m | (m bitAnd: bit) ~= 0 ifTrue: [self sendKey: type code: kc mods: mods window: target client: c]]].
      target := target parent]
  ]
  sendKey: type code: kc mods: mods window: w client: c [
    c send: (X11Event type: type fields: {#detail -> kc. #time -> self tick. #root -> root id. #event -> w id. #child -> 0.
      #rootX -> pointerX. #rootY -> pointerY. #eventX -> (pointerX - w rootX). #eventY -> (pointerY - w rootY). #state -> mods. #sameScreen -> true})
  ]
  "change the keyboard mapping (a keysym on a keycode) and tell every client (MappingNotify)"
  mapKeycode: kc to: keysym [
    self critical: [
      keymap at: kc - 8 * 2 + 1 put: keysym.
      clients do: [:c | c send: (X11Event type: #MappingNotify fields: {#request -> 1. #firstKeycode -> kc. #count -> 1})]]
  ]

  "--- pixels"
  "the composed screen (root background, then mapped windows in stacking order)"
  screenForm [ ^root composed ]
  checksum [ ^DisplaySimulator checksumOf: (self critical: [self screenForm]) ]
  printOn: aStream [ aStream nextPutAll: 'X11ServerSimulator('; nextPutAll: path; nextPut: $) ]
]

"A request refused by the simulated server: the error code and bad value sent to the client"
X11Error subclass: X11SimRequestError [
  | code value |
  code: c value: v [ code := c. value := v ]
  code [ ^code ]
  value [ ^value ]
]

"A scriptable test application: a top-level window with ICCCM properties, that answers
 WM_DELETE_WINDOW (or not) and records the events it receives"
Object subclass: X11TestClient [
  | connection window events process ignoresDelete deleted atomsCache ignoresPing |
  X11TestClient class >> on: aConnection [ ^self basicNew setConnection: aConnection ]
  X11TestClient class >> openUnix: aPath [ ^self on: (X11Connection openUnix: aPath) ]
  setConnection: c [ connection := c. events := OrderedCollection new. ignoresDelete := false. deleted := false. ignoresPing := false ]
  connection [ ^connection ]
  window [ ^window ]
  events [ ^events ]
  atom: aString [ ^connection internAtom: aString ]
  "do not answer WM_DELETE_WINDOW"
  ignoreDelete [ ignoresDelete := true ]
  wasDeleted [ ^deleted ]
  "do not answer _NET_WM_PING (a hung application)"
  ignorePing [ ignoresPing := true ]
  answerPing [ ignoresPing := false ]
  "any property: atom and type by name, format 8 (a String) or 32 (integers)"
  set: aName type: typeName format: f data: d [
    connection changeProperty: window atom: (self atom: aName) type: (typeName isInteger ifTrue: [typeName] ifFalse: [self atom: typeName]) format: f data: d
  ]
  "a client message to the root, as EWMH asks (SubstructureNotify and SubstructureRedirect)"
  sendRoot: typeName data: values [ ^self sendRoot: typeName window: window data: values ]
  sendRoot: typeName window: w data: values [
    | wr |
    wr := X11Writer new.
    1 to: 5 do: [:i | wr u32: (i <= values size ifTrue: [values at: i] ifFalse: [0])].
    connection sendEvent: (X11Event type: #ClientMessage fields: {#format -> 32. #window -> w. #messageType -> (self atom: typeName). #data -> wr contents})
      to: connection root mask: (X11Values eventMask: #(#substructureRedirect #substructureNotify)) propagate: false
  ]
  "a top-level window (not mapped yet): WM_NAME, WM_CLASS, WM_PROTOCOLS"
  createTitle: aString x: x y: y width: w height: h [
    window := connection createWindowIn: connection root x: x y: y width: w height: h border: 0
      attributes: {#backgroundPixel -> 16rC0C0C0. #eventMask -> (X11Values eventMask: #(#structureNotify #propertyChange #focusChange #exposure))}.
    self title: aString.
    connection changeProperty: window atom: 67 type: 31 format: 8 data: 'test' , (String with: (Character value: 0)) , 'Test' , (String with: (Character value: 0)).
    self protocols: #('WM_DELETE_WINDOW' 'WM_TAKE_FOCUS').
    ^window
  ]
  title: aString [ connection changeProperty: window atom: 39 type: 31 format: 8 data: aString ]
  protocols: names [ connection changeProperty: window atom: (self atom: 'WM_PROTOCOLS') type: 4 format: 32 data: (names collect: [:n | self atom: n]) ]
  "WM_NORMAL_HINTS from associations (#min #max #inc #base: {w. h}; #gravity: n)"
  sizeHints: assocs [
    | v flags put |
    v := Array new: 18 withAll: 0. flags := 0.
    put := [:i :p | v at: i put: p first. v at: i + 1 put: (p at: 2)].
    assocs do: [:a |
      a key == #min ifTrue: [flags := flags bitOr: 16. put value: 6 value: a value].
      a key == #max ifTrue: [flags := flags bitOr: 32. put value: 8 value: a value].
      a key == #inc ifTrue: [flags := flags bitOr: 64. put value: 10 value: a value].
      a key == #aspect ifTrue: [flags := flags bitOr: 128. v at: 12 put: (a value at: 1); at: 13 put: (a value at: 2); at: 14 put: (a value at: 3); at: 15 put: (a value at: 4)].
      a key == #base ifTrue: [flags := flags bitOr: 256. put value: 16 value: a value].
      a key == #gravity ifTrue: [flags := flags bitOr: 512. v at: 18 put: a value]].
    v at: 1 put: flags.
    connection changeProperty: window atom: 40 type: 41 format: 32 data: v
  ]
  "WM_HINTS: input, initial state (1 normal, 3 iconic)"
  hintsInput: aBool state: s [ connection changeProperty: window atom: 35 type: 35 format: 32 data: {3. aBool ifTrue: [1] ifFalse: [0]. s. 0. 0. 0. 0. 0. 0} ]
  transientFor: aWindow [ connection changeProperty: window atom: 68 type: 33 format: 32 data: {aWindow} ]
  map [ connection mapWindow: window ]
  unmap [
    connection unmapWindow: window.
    "ICCCM 4.1.4: a synthetic UnmapNotify to the root"
    connection sendEvent: (X11Event type: #UnmapNotify fields: {#event -> connection root. #window -> window. #fromConfigure -> false})
      to: connection root mask: (X11Values eventMask: #(#substructureRedirect #substructureNotify)) propagate: false
  ]
  destroy [ connection destroyWindow: window ]
  configureX: x y: y width: w height: h [ connection configure: window x: x y: y width: w height: h ]
  "read events in a process of its own; answers WM_DELETE_WINDOW unless told not to"
  start [ process := [self loop] forkAt: Processor activePriority. ^self ]
  loop [
    | e |
    [(e := connection nextEvent) notNil] whileTrue: [
      events add: e.
      (e type == #ClientMessage and: [ignoresPing not and: [e data32 first = (self atom: '_NET_WM_PING')]]) ifTrue: [
        self sendRoot: 'WM_PROTOCOLS' window: connection root data: e data32].
      (e type == #ClientMessage and: [ignoresDelete not]) ifTrue: [ | d |
        d := e data32.
        (d first = (self atom: 'WM_DELETE_WINDOW')) ifTrue: [deleted := true. connection destroyWindow: window. connection close]]]
  ]
  "events of a type received so far"
  eventsOfType: aType [ ^events select: [:e | e type == aType] ]
  close [ connection close ]
]

"Plays a transcript to one client: sends the server frames, checks the client frames byte for
 byte (the setup request: only its first six bytes, the authorization is never recorded)"
Object subclass: X11ReplayServer [
  | listener transcript failure done process |
  X11ReplayServer class >> listenOn: aPath transcript: aTranscript [ ^self basicNew setPath: aPath transcript: aTranscript ]
  setPath: aPath transcript: t [
    transcript := t. done := false.
    listener := ServerSocket listenOnUnix: aPath.
    process := [self serveOne] forkAt: Processor activePriority
  ]
  failure [ ^failure ]
  isDone [ ^done ]
  serveOne [
    | s |
    s := listener accept.
    s isNil ifTrue: [^self].
    [self play: s] on: X11Error do: [:e | failure := e messageText. e return: nil].
    done := true.
    s close.
    listener close
  ]
  play: s [
    transcript frames doWithIndex: [:f :i | | b |
      f first = $S
        ifTrue: [s send: (f at: 2)]
        ifFalse: [
          i = 1
            ifTrue: [ | h n d |
              h := self receive: 12 from: s.
              h size < 12 ifTrue: [^failure := 'client closed in the setup'].
              (h copyFrom: 1 to: 6) = ((f at: 2) copyFrom: 1 to: 6) ifFalse: [^failure := 'setup request differs'].
              n := (h at: 7) value + ((h at: 8) value bitShift: 8). d := (h at: 9) value + ((h at: 10) value bitShift: 8).
              (n + 3 // 4 * 4) + (d + 3 // 4 * 4) > 0 ifTrue: [self receive: (n + 3 // 4 * 4) + (d + 3 // 4 * 4) from: s]]
            ifFalse: [
              b := self receive: (f at: 2) size from: s.
              b = (f at: 2) ifFalse: [^failure := 'frame ' , i printString , ' differs at byte ' , (self firstDifference: b with: (f at: 2)) printString]]]]
  ]
  "at most n bytes: what came within a second (a client that sends less is not waited for)"
  receive: n from: s [
    s waitUntil: [s pull: n. s buffered >= n or: [s ended]] timeoutMs: 1000.
    ^s receive: (n min: s buffered)
  ]
  firstDifference: a with: b [
    1 to: (a size min: b size) do: [:i | (a at: i) = (b at: i) ifFalse: [^i]].
    ^(a size min: b size) + 1
  ]
  close [ listener close ]
]

"The demonstration of step 1 (docs/wm.md): connect, intern atoms, list the root window's children.
 Its transcript on a real Xvfb is tests/x11/demo.xrec, replayed in the harness."
Object subclass: X11Demo [
  "lines of text describing the server seen through aConnection"
  X11Demo class >> reportOn: c [
    | lines atoms tree g |
    lines := OrderedCollection new.
    lines add: 'screen ' , c screen width printString , 'x' , c screen height printString , ' depth ' , c screen rootDepth printString.
    lines add: 'Form pixels: ' , (c setup supportsFormPixels: c screen) printString.
    atoms := c internAtoms: #('WM_PROTOCOLS' 'WM_DELETE_WINDOW' 'WM_STATE' '_NET_WM_NAME' 'UTF8_STRING').
    lines add: 'atoms: ' , (atoms allSatisfy: [:a | a > 68]) printString , ' ' , atoms asSet size printString.
    lines add: 'WM_NAME is ' , (c internAtom: 'WM_NAME') printString.
    tree := c queryTree: c root.
    lines add: 'root children: ' , tree children size printString.
    g := c getGeometry: c root.
    lines add: 'root geometry: ' , (g at: 4) printString , 'x' , (g at: 5) printString.
    lines add: 'atom name: ' , (c atomName: atoms first).
    ^lines asArray
  ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Character Dictionary DisplaySimulator Form NetError Object OrderedCollection Processor Rect
  Semaphore ServerSocket Set String X11Atoms X11Connection X11Error X11Event X11Property X11ProtocolError X11Reader X11Setup X11Values
  X11Writer"
