"The Wayland compositor as the session on a Linux virtual terminal (issue #672; docs/wayland.md,
 Running as the session). What needs the kernel (logind, DRM/KMS, libinput) is the native helper
 ffi/st-session; the compositor, the keymaps and the cursor stay here.

   out := WlDrmOutput launch: #('--timeout' '60').    the helper started on a Unix socket of the VM
   srv := WlServer listenOn: WlServer freeSocketPath output: out.
   srv start. out attach: srv.

 Protocol (versioned, Wire frames on a Unix socket; the full list is at the top of ffi/st-session.c):
 the helper says hello and its output (name, size, refresh); the VM makes one shared memory of the
 frame and passes it with buffer; a frame writes the damaged rows of the composed Form into it and
 sends frame with the rectangles; the helper copies them into its back dumb buffer, flips, and
 answers flipped at the vblank. Until then the output is not ready (WlOutputDevice>>isReady): the
 server keeps damage and frame callbacks, so the vblank paces composition and frame callbacks.
 active false (VT switched away) stops composition, active true repaints everything. Input comes as
 evdev codes: keys go through the seat's own keymap (WlKeymap, xkb codes are evdev codes + 8, read
 with WlHostKeymap), so layouts stay in Smalltalk; the pointer moves by relative or absolute motion.
 The cursor is an arrow drawn in software into the shared memory (never into the Form) while no
 client has set a cursor surface; client cursors are composed by the server (drawsCursor).

 The helper is a peer like any other: every message is checked (sizes, counts, ranges) and a
 malformed one raises WaylandError, which closes the output (and stops its compositor), never more.
 SessionSimulator plays the helper's side in the image, for the harness."

WlOutputDevice subclass: WlDrmOutput [
  | socket job server memory name refresh mmW mmH active busy seq flips closed log version devices process
    keymapSource hostKeymap shift altGr capsLock pressed buttons x256 y256 axisRest arrow softwareCursor remoteChecksum |
  "protocol version of this side"
  WlDrmOutput class >> version [ ^1 ]
  "rectangles in one frame (the server's damage is at most 32, plus the cursor's two)"
  WlDrmOutput class >> maxRects [ ^64 ]
  WlDrmOutput class >> maxDevices [ ^64 ]
  "the output's side and a frame's memory (the helper's own limits)"
  WlDrmOutput class >> maxSide [ ^8192 ]
  "the output on a connected helper (it has said nothing yet): waits for its output, at most 15 s"
  WlDrmOutput class >> on: aSocket [ ^self basicNew setSocket: aSocket ]
  "starts ffi/st-session (Platform current sessionHelperPath) with options on a Unix socket of this
   VM; WaylandError when it is missing, does not connect, or reports an error"
  WlDrmOutput class >> launch: options [
    | helper dir path listener job sock deadline |
    helper := Platform current sessionHelperPath.
    helper isNil ifTrue: [^WaylandError new signal: 'st-session not found: make -C ffi st-session, or set ST_SESSION'].
    dir := Platform current waylandRuntimeDirectory ifNil: ['/tmp'].
    path := dir , '/st-session-' , ([Crypto randomHex: 6] on: Error do: [:e | e return: Delay millisecondClock printString]).
    listener := ServerSocket listenOnUnix: path.
    [job := Job open: {helper. '--socket'. path} , options asArray.
     deadline := Delay millisecondClock + 15000.
     [(sock := listener acceptNow) isNil and: [Delay millisecondClock < deadline and: [job isRunning]]]
       whileTrue: [(Delay forMilliseconds: 20) wait]]
      ensure: [listener close].
    sock isNil ifTrue: [
      job isRunning ifTrue: [job kill].
      ^WaylandError new signal: 'st-session did not connect: ' , (self tailOf: job errorOutput)].
    ^[(self on: sock) job: job; yourself] on: WaylandError do: [:e | ^WaylandError new signal: e messageText]
  ]
  "the last lines of a helper's error output (at most 400 bytes)"
  WlDrmOutput class >> tailOf: aString [
    | s |
    s := aString isNil ifTrue: [''] ifFalse: [aString].
    s size > 400 ifTrue: [s := s copyFrom: s size - 399 to: s size].
    ^s isEmpty ifTrue: ['no output'] ifFalse: [s]
  ]
  "an output without a helper, its server set by server: (the fuzz target): frames go nowhere"
  WlDrmOutput class >> detachedWidth: w height: h [ ^self basicNew setDetachedWidth: w height: h ]
  initState [
    closed := false. active := true. busy := false. seq := 0. flips := 0.
    log := OrderedCollection new. devices := OrderedCollection new. pressed := Dictionary new. buttons := Set new.
    shift := 0. altGr := 0. capsLock := false. axisRest := Array new: 2 withAll: 0. x256 := 0. y256 := 0.
    softwareCursor := true
  ]
  setDetachedWidth: w height: h [ self initState. form := Form width: w height: h. name := 'DETACHED-1'. refresh := 60000. mmW := 0. mmH := 0 ]
  server: aServer [ server := aServer ]
  server [ ^server ]
  "held keys (evdev code -> keysym) and buttons"
  pressedKeys [ ^pressed ]
  setSocket: aSocket [
    socket := aSocket.
    self initState.
    [self send: {#hello. WlDrmOutput version}.
     [form isNil] whileTrue: [ | m |
       m := self nextMessageWithin: 15000.
       m isNil ifTrue: [^WaylandError new signal: 'st-session ended before its output'].
       self handle: m]]
      on: Error do: [:e | self close. ^WaylandError new signal: e messageText]
  ]
  job: aJob [ job := aJob ]
  job [ ^job ]
  name [ ^name ]
  description [ ^'Smalltalk compositor as the session (DRM/KMS)' ]
  refresh [ ^refresh ]
  physicalWidth [ ^mmW ]
  physicalHeight [ ^mmH ]
  "the helper's protocol version"
  helperVersion [ ^version ]
  isOpen [ ^closed not ]
  isActive [ ^active ]
  "a frame can go: no flip pending, the VT in front"
  isReady [ ^closed not and: [active and: [busy not]] ]
  isBusy [ ^busy ]
  flips [ ^flips ]
  devices [ ^devices ]
  log [ ^log ]
  note: aString [ log add: aString. log size > 100 ifTrue: [log removeFirst] ]
  "the arrow drawn in software while no client sets a cursor (false: never; the tests compare pixels)"
  softwareCursor: aBoolean [ softwareCursor := aBoolean ]
  "the last checksum the helper answered (its fake mode: requestChecksum)"
  remoteChecksum [ ^remoteChecksum ]
  requestChecksum [ remoteChecksum := nil. self send: #(#checksum) ]
  "Ctrl-Alt-Fn is the helper's own; this asks it from the image"
  switchTo: n [ (n isInteger and: [n between: 1 and: 63]) ifTrue: [self send: {#switch. n}] ]
  "--- the link"
  send: anArray [ (closed or: [socket isNil]) ifFalse: [socket send: (Framing frame: (Wire encode: anArray))] ]
  "the next message, nil at the end; WaylandError when it is malformed"
  nextMessage [
    | f |
    f := [Framing receiveFrom: socket] on: WireError do: [:e | ^WaylandError new signal: 'st-session: ' , e messageText].
    f isNil ifTrue: [^nil].
    ^[Wire decode: f] on: WireError do: [:e | WaylandError new signal: 'st-session: ' , e messageText]
  ]
  nextMessageWithin: ms [
    (socket waitUntil: [socket pull: 4. socket buffered >= 4 or: [socket ended]] timeoutMs: ms)
      ifFalse: [^WaylandError new signal: 'st-session: no answer from the helper'].
    ^self nextMessage
  ]
  "--- the compositor"
  attach: aServer [
    server := aServer.
    process := [self eventLoop] forkAt: Processor activePriority + 1
  ]
  eventLoop [
    [closed] whileFalse: [ | m |
      m := [self nextMessage] on: Error do: [:e | self note: 'helper: ' , e messageText. e return: nil].
      m isNil
        ifTrue: [closed ifFalse: [self note: 'the helper ended']. self close]
        ifFalse: [self critical: [
          [self handle: m]
            on: WaylandError do: [:e | self note: e messageText. self close. e return: nil]]]].
    server isNil ifFalse: [server isRunning ifTrue: [server stop]]
  ]
  "a message handled under the server's lock; an error of the compositor's code is noted, not fatal"
  critical: aBlock [
    | guarded |
    guarded := [aBlock on: Error do: [:e | self note: 'compositor error on input: ' , e messageText printString. e return: nil]].
    ^server isNil ifTrue: [guarded value] ifFalse: [server lock critical: guarded]
  ]
  "the damage of a frame (and the software cursor's) into the shared memory, then to the helper"
  present: rects [
    | rs flat |
    (closed or: [active not or: [memory isNil]]) ifTrue: [^self].
    rs := OrderedCollection new.
    rects do: [:r | | k | k := r intersect: form bounds. k isEmpty ifFalse: [rs add: k]].
    self cursorRects do: [:r | rs add: r].
    rs isEmpty ifTrue: [^self].
    rs size > WlDrmOutput maxRects ifTrue: [rs := OrderedCollection with: (rs inject: rs first into: [:a :r | a merge: r])].
    [rs do: [:r | self write: r]] on: DescriptorError do: [:e | self note: 'frame memory: ' , e messageText. ^self close].
    flat := OrderedCollection new.
    rs do: [:r | flat add: r left; add: r top; add: r width; add: r height].
    seq := seq + 1.
    busy := true.
    [self send: {#frame. seq. flat asArray}] on: Error do: [:e | self note: 'helper: ' , e messageText. self close]
  ]
  "rows of the Form into the shared memory (whole rows in one write), the arrow over them"
  write: r [
    | fs bits w bytes |
    fs := self width * 4. bits := form bits. w := r width * 4.
    (r left = 0 and: [r width = self width]) ifTrue: [
      bytes := bits copyFrom: r top * fs + 1 to: r bottom * fs.
      self drawArrowOn: bytes rect: r.
      ^memory write: bytes at: r top * fs].
    r top to: r bottom - 1 do: [:y | | o row |
      o := y * fs + (r left * 4).
      row := bits copyFrom: o + 1 to: o + w.
      self drawArrowOn: row rect: (Rect x: r left y: y width: r width height: 1).
      memory write: row at: o]
  ]
  "--- the software cursor: WlNestedOutput's arrow, its tip at the pointer"
  arrow [ ^arrow ]
  arrowWanted [
    | rows |
    (softwareCursor and: [server notNil and: [server seat notNil and: [server seat cursor isNil]]]) ifFalse: [^nil].
    rows := WlNestedOutput arrow.
    ^Rect x: server seat pointerX y: server seat pointerY width: rows first size height: rows size
  ]
  "the rectangles where the arrow was and now is, when it moved, appeared or went (to rewrite)"
  cursorRects [
    | want out |
    want := self arrowWanted.
    (want isNil and: [arrow isNil]) ifTrue: [^#()].
    (want notNil and: [arrow notNil and: [want left = arrow left and: [want top = arrow top]]]) ifTrue: [^#()].
    out := OrderedCollection new.
    {arrow. want} do: [:r | r isNil ifFalse: [ | k | k := r intersect: form bounds. k isEmpty ifFalse: [out add: k]]].
    arrow := want.
    ^out
  ]
  drawArrowOn: bytes rect: r [
    | k rows |
    arrow isNil ifTrue: [^self].
    k := arrow intersect: r.
    k isEmpty ifTrue: [^self].
    rows := WlNestedOutput arrow.
    k top to: k bottom - 1 do: [:y | | row |
      row := rows at: y - arrow top + 1.
      k left to: k right - 1 do: [:x | | ch i v |
        ch := row at: x - arrow left + 1.
        ch = $  ifFalse: [
          v := ch = $X ifTrue: [0] ifFalse: [255].
          i := (y - r top) * r width + (x - r left) * 4.
          bytes at: i + 1 put: v; at: i + 2 put: v; at: i + 3 put: v]]]
  ]
  "the pointer moved: the arrow's old and new places are composed again"
  pointerMoved [
    | want |
    want := self arrowWanted.
    arrow isNil ifFalse: [server damage: arrow].
    want isNil ifFalse: [server damage: want]
  ]
  "--- the helper's messages (checked: a malformed one raises WaylandError)"
  fail: aString [ ^WaylandError new signal: 'st-session: ' , aString ]
  int: m at: i from: lo to: hi [
    | v |
    m size < i ifTrue: [^self fail: m first , ': missing argument'].
    v := m at: i.
    (v isInteger and: [v between: lo and: hi]) ifFalse: [^self fail: m first , ': argument ' , i printString , ' out of range'].
    ^v
  ]
  bool: m at: i [
    | v |
    m size < i ifTrue: [^self fail: m first , ': missing argument'].
    v := m at: i.
    (v == true or: [v == false]) ifFalse: [^self fail: m first , ': not a boolean'].
    ^v
  ]
  string: m at: i max: n [
    | v |
    m size < i ifTrue: [^self fail: m first , ': missing argument'].
    v := m at: i.
    (v isString and: [v isSymbol not and: [v size <= n]]) ifFalse: [^self fail: m first , ': not a string of at most ' , n printString].
    ^v
  ]
  handle: m [
    | k |
    (m isArray and: [m notEmpty and: [m first isSymbol and: [m first size <= 32]]]) ifFalse: [^self fail: 'a message that is not {#name …}'].
    m size > 8 ifTrue: [^self fail: m first , ': too many arguments'].
    k := m first.
    k == #hello ifTrue: [version := self int: m at: 2 from: 1 to: 1000000. ^self].
    k == #output ifTrue: [^self output: m].
    k == #error ifTrue: [^self fail: (self string: m at: 2 max: 1024)].
    k == #flipped ifTrue: [^self flipped: (self int: m at: 2 from: 0 to: 1152921504606846976)].
    k == #active ifTrue: [^self active: (self bool: m at: 2)].
    k == #checksum ifTrue: [remoteChecksum := self int: m at: 2 from: 0 to: 4294967295. ^self].
    form isNil ifTrue: [^self note: 'before the output: ' , k].
    k == #key ifTrue: [^self key: (self int: m at: 2 from: 0 to: 767) pressed: (self int: m at: 3 from: 0 to: 1) = 1].
    k == #button ifTrue: [^self button: (self int: m at: 2 from: 0 to: 767) pressed: (self int: m at: 3 from: 0 to: 1) = 1].
    k == #motion ifTrue: [^self motionX: (self int: m at: 2 from: -1073741824 to: 1073741824) y: (self int: m at: 3 from: -1073741824 to: 1073741824)].
    k == #motionAbsolute ifTrue: [^self pointerToX: (self int: m at: 2 from: -1073741824 to: 1073741824) y: (self int: m at: 3 from: -1073741824 to: 1073741824)].
    k == #axis ifTrue: [^self axis: (self int: m at: 2 from: 0 to: 1) value: (self int: m at: 3 from: -100000000000 to: 100000000000) source: (self int: m at: 4 from: 0 to: 16)].
    k == #device ifTrue: [^self device: m].
    "a later version's message"
    self note: 'unknown message ' , k
  ]
  output: m [
    | w h n |
    n := self string: m at: 2 max: 64.
    w := self int: m at: 3 from: 1 to: WlDrmOutput maxSide.
    h := self int: m at: 4 from: 1 to: WlDrmOutput maxSide.
    form isNil ifFalse: [
      (w = self width and: [h = self height]) ifFalse: [self note: 'output resized by the helper: ignored'].
      ^self].
    refresh := self int: m at: 5 from: 1000 to: 1000000.
    mmW := self int: m at: 6 from: 0 to: 100000.
    mmH := self int: m at: 7 from: 0 to: 100000.
    name := n.
    form := Form width: w height: h.
    memory := Descriptor sharedMemory: w * h * 4.
    socket send: (Framing frame: (Wire encode: {#buffer. w. h. w * 4})) fds: {memory}
  ]
  flipped: n [
    n = seq ifFalse: [^self note: 'flipped a frame not sent: ' , n printString].
    busy ifFalse: [^self].
    busy := false.
    flips := flips + 1.
    server isNil ifFalse: [server schedule]
  ]
  "the VT switched away (false) or back (true)"
  active: aBoolean [
    aBoolean = active ifTrue: [^self].
    active := aBoolean.
    busy := false.
    active
      ifTrue: [self note: 'VT back'. server isNil ifFalse: [server damageAll]]
      ifFalse: [self note: 'VT switched away'. self releaseAll]
  ]
  "keys and buttons held when the VT goes: released, as a window's leave does"
  releaseAll [
    pressed keys asArray do: [:code | self key: code pressed: false].
    buttons asArray do: [:code | self button: code pressed: false].
    shift := 0. altGr := 0
  ]
  "the seat's keymap read back as keysyms by key code (made again when the layout changes)"
  hostKeymap [
    (server isNil or: [server seat isNil]) ifTrue: [^nil].
    keymapSource == server seat keymap ifFalse: [
      keymapSource := server seat keymap.
      hostKeymap := WlHostKeymap fromText: keymapSource text].
    ^hostKeymap
  ]
  "an evdev key: its keysym at the level of the modifiers held here, to the seat"
  key: code pressed: down [
    | km base sym bit cp |
    km := self hostKeymap.
    km isNil ifTrue: [^self].
    down
      ifTrue: [
        (pressed includesKey: code) ifTrue: [^self].
        base := km keysymOf: code + 8 shift: false altGr: false lock: false.
        base isNil ifTrue: [^self].
        bit := WlKeymap modifierOf: base.
        bit = 1 ifTrue: [shift := shift + 1].
        bit = 128 ifTrue: [altGr := altGr + 1].
        base = 'Caps_Lock' ifTrue: [capsLock := capsLock not].
        sym := bit > 0 ifTrue: [base] ifFalse: [km keysymOf: code + 8 shift: shift > 0 altGr: altGr > 0 lock: capsLock].
        sym isNil ifTrue: [^self].
        pressed at: code put: sym]
      ifFalse: [
        sym := pressed removeKey: code ifAbsent: [^self].
        bit := WlKeymap modifierOf: sym.
        bit = 1 ifTrue: [shift := shift - 1 max: 0].
        bit = 128 ifTrue: [altGr := altGr - 1 max: 0]].
    cp := sym size = 1 ifTrue: [sym first value] ifFalse: [-1].
    server seat keyName: sym codepoint: cp pressed: down
  ]
  "evdev buttons: left, right, middle (others are not passed on)"
  button: code pressed: down [
    | b |
    b := code = 16r110 ifTrue: [1] ifFalse: [code = 16r111 ifTrue: [3] ifFalse: [code = 16r112 ifTrue: [2] ifFalse: [^self]]].
    down
      ifTrue: [(buttons includes: code) ifTrue: [^self]. buttons add: code]
      ifFalse: [(buttons includes: code) ifFalse: [^self]. buttons remove: code].
    server isNil ifFalse: [server seat button: b pressed: down]
  ]
  "relative motion in 1/256 pixel"
  motionX: dx y: dy [
    | nx ny |
    nx := (x256 + dx max: 0) min: self width - 1 * 256.
    ny := (y256 + dy max: 0) min: self height - 1 * 256.
    x256 := nx. y256 := ny.
    self movePointer
  ]
  pointerToX: x y: y [
    x256 := ((x max: 0) min: self width - 1) * 256.
    y256 := ((y max: 0) min: self height - 1) * 256.
    self movePointer
  ]
  pointerX [ ^x256 // 256 ]
  pointerY [ ^y256 // 256 ]
  movePointer [
    | seat |
    server isNil ifTrue: [^self].
    seat := server seat.
    (seat pointerX = self pointerX and: [seat pointerY = self pointerY]) ifTrue: [^self].
    seat pointerX: self pointerX y: self pointerY.
    self pointerMoved
  ]
  "scrolling, value × 100: a wheel notch is 15 degrees, a finger or continuous notch 10 pixels"
  axis: a value: v source: s [
    | unit rest notches |
    unit := (s = 1 or: [s = 4]) ifTrue: [1500] ifFalse: [1000].
    rest := (axisRest at: a + 1) + v.
    notches := rest quo: unit.
    axisRest at: a + 1 put: rest - (notches * unit).
    (notches = 0 or: [server isNil]) ifTrue: [^self].
    a = 0 ifTrue: [server seat axisX: 0 y: notches] ifFalse: [server seat axisX: notches y: 0]
  ]
  device: m [
    | kind n kinds |
    m size < 4 ifTrue: [^self fail: 'device: missing argument'].
    kind := m at: 2.
    (kind == #added or: [kind == #removed]) ifFalse: [^self fail: 'device: neither added nor removed'].
    n := self string: m at: 3 max: 256.
    kinds := m at: 4.
    (kinds isArray and: [kinds size <= 8 and: [kinds allSatisfy: [:x | x isSymbol and: [x size <= 32]]]]) ifFalse: [^self fail: 'device: bad kinds'].
    kind == #added
      ifTrue: [devices size < WlDrmOutput maxDevices ifTrue: [devices add: {n. kinds}]]
      ifFalse: [devices := devices reject: [:d | d first = n]].
    self note: 'device ' , kind , ': ' , n
  ]
  close [
    closed ifTrue: [^self].
    closed := true.
    [socket send: (Framing frame: (Wire encode: #(#quit)))] on: Error do: [:e | e return: nil].
    [socket close] on: Error do: [:e | e return: nil].
    memory isNil ifFalse: [[memory close] on: Error do: [:e | e return: nil]].
    "the helper ends when its socket closes; one that does not is ended"
    job isNil ifFalse: [[(Delay forSeconds: 3) wait. job isRunning ifTrue: [job kill]] fork]
  ]
]

"The helper's side in the image (tests): a fake output of the given size on a Unix socket. It reads
 the frames from the shared memory into its own screen (one Form, no double buffering), answers
 flipped at once or when told (beManual, flip), and sends input, VT switches and any message."
Object subclass: SessionSimulator [
  | listener socket screen memory stride width height manual pendingSeq frames received process opening |
  SessionSimulator class >> listenOn: aPath width: w height: h [ ^self basicNew setPath: aPath width: w height: h ]
  "a helper that opens with these messages instead of hello, output and active (hostile helpers)"
  SessionSimulator class >> listenOn: aPath opening: messages [ ^self basicNew setOpening: messages; setPath: aPath width: 16 height: 16 ]
  setOpening: messages [ opening := messages ]
  setPath: aPath width: w height: h [
    width := w. height := h. screen := Form width: w height: h. manual := false. frames := 0.
    received := OrderedCollection new.
    listener := ServerSocket listenOnUnix: aPath.
    process := [self serve] fork
  ]
  screen [ ^screen ]
  frames [ ^frames ]
  "kinds of messages received, in order"
  received [ ^received ]
  memory [ ^memory ]
  "flips complete only when flip is sent"
  beManual [ manual := true ]
  pendingSeq [ ^pendingSeq ]
  flip [ pendingSeq isNil ifFalse: [ | s | s := pendingSeq. pendingSeq := nil. self send: {#flipped. s. 0}] ]
  isConnected [ ^socket notNil ]
  serve [
    socket := listener accept.
    listener close.
    socket isNil ifTrue: [^self].
    opening isNil
      ifTrue: [
        self send: #(#hello 1 'st-session simulator').
        self send: {#output. 'SIM-1'. width. height. 60000. 300. 190}.
        self send: #(#active true)]
      ifFalse: [opening do: [:m | (m isString and: [m isSymbol not]) ifTrue: [self sendRaw: m] ifFalse: [self send: m]]].
    [ | m | m := self next. m notNil ifTrue: [self handle: m]. m notNil] whileTrue
  ]
  next [
    | f |
    f := [Framing receiveFrom: socket] on: Error do: [:e | e return: nil].
    f isNil ifTrue: [^nil].
    ^[Wire decode: f] on: Error do: [:e | e return: nil]
  ]
  handle: m [
    (m isArray and: [m notEmpty]) ifFalse: [^self].
    received add: m first.
    m first == #buffer ifTrue: [memory := socket nextFd. stride := m at: 4. ^self].
    m first == #frame ifTrue: [
      self copy: (m at: 3).
      frames := frames + 1.
      manual ifTrue: [pendingSeq := m at: 2] ifFalse: [self send: {#flipped. m at: 2. 0}].
      ^self].
    m first == #quit ifTrue: [^self close]
  ]
  "rectangles of the shared memory into the screen"
  copy: flat [
    memory isNil ifTrue: [^self].
    1 to: flat size - 3 by: 4 do: [:i | | x y w h data bits |
      x := flat at: i. y := flat at: i + 1. w := flat at: i + 2. h := flat at: i + 3.
      data := memory readRows: h of: w * 4 at: y * stride + (x * 4) stride: stride.
      bits := screen bits.
      0 to: h - 1 do: [:r | bits primReplaceFrom: (y + r) * width * 4 + (x * 4) + 1 to: (y + r) * width * 4 + (x * 4) + (w * 4) with: data startingAt: r * w * 4 + 1]]
  ]
  checksum [ ^DisplaySimulator checksumOf: screen ]
  "--- what the helper sends"
  send: anArray [ socket send: (Framing frame: (Wire encode: anArray)) ]
  "bytes as they are (hostile helper)"
  sendRaw: aString [ socket send: aString ]
  key: code pressed: down [ self send: {#key. code. down ifTrue: [1] ifFalse: [0]} ]
  button: code pressed: down [ self send: {#button. code. down ifTrue: [1] ifFalse: [0]} ]
  motionX: dx y: dy [ self send: {#motion. dx * 256. dy * 256} ]
  pointerToX: x y: y [ self send: {#motionAbsolute. x. y} ]
  axis: a value: v [ self send: {#axis. a. v. 1} ]
  active: aBoolean [ self send: {#active. aBoolean} ]
  close [
    socket isNil ifFalse: [[socket close] on: Error do: [:e | e return: nil]].
    listener close.
    memory isNil ifFalse: [[memory close] on: Error do: [:e | e return: nil]]
  ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Crypto Delay Descriptor DescriptorError Dictionary DisplaySimulator Error Form Framing Job Object OrderedCollection Platform Processor Rect ServerSocket Set Wire WireError WaylandError WlHostKeymap WlKeymap WlNestedOutput WlOutputDevice"
