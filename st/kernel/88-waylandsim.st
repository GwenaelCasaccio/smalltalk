"Simulated Wayland peers and recorded transcripts (epic #616, step 3; docs/wayland.md).

   c := WlTestClient connect: '/run/wayland-st-0'.     a scripted client: registry, binds, surfaces
   c bindAll: #('wl_compositor' 'wl_shm' 'xdg_wm_base').
   s := c surface. b := c buffer: 64 height: 48 color: 16r336699.
   c attach: b to: s; damageAll: s; commit: s; roundtrip.

   t := WlTranscript fromBytes: (Fs read: 'tests/wayland/weston-basic.wlrec').
   r := WlReplayServer listenOn: '/tmp/wl-replay' transcript: t.   plays the server's side

 A transcript is what a connection sent and received (WlConnection>>recordTo:), message by
 message. Descriptors are not recorded, only how many came with a message and the size of each
 (a marker): a replay sends fresh zeroed shared memory of that size in their place. Transcripts are
 untrusted input: every count and length is bounded by what remains and raises only WaylandError."

"Recorded sessions (tests/wayland/*.wlrec): 'WLREC1' and a newline, then frames {kind u8 ($C sent
 by the client, $S sent by the compositor). count u8 of descriptors. that many sizes u32. length u32.
 bytes}, one frame per message."
Object subclass: WlTranscript [
  | frames |
  WlTranscript class >> magic [ ^'WLREC1' , (String with: (Character value: 10)) ]
  "descriptors per frame (as many as one message can carry)"
  WlTranscript class >> maxFds [ ^28 ]
  WlTranscript class >> frame: kind bytes: aString fdSizes: sizes [
    | w |
    w := WlWriter new.
    w byte: kind value; byte: sizes size.
    sizes do: [:n | w u32: n].
    w u32: aString size; bytes: aString.
    ^w contents
  ]
  "the size of a descriptor for its marker (0 when it has none: a pipe, a closed handle)"
  WlTranscript class >> sizeOf: aDescriptor [
    ^[(aDescriptor respondsTo: #size) ifTrue: [aDescriptor size max: 0] ifFalse: [0]] on: Error do: [:e | e return: 0]
  ]
  "frames {kind. bytes. fd sizes}; WaylandError when malformed"
  WlTranscript class >> fromBytes: aString [
    | r list |
    (aString isString and: [aString startsWith: self magic]) ifFalse: [^WaylandError new signal: 'wayland: not a transcript'].
    r := WlReader on: aString from: self magic size + 1 to: aString size.
    list := OrderedCollection new.
    [r atEnd] whileFalse: [ | k n sizes bytes |
      k := Character value: r byte.
      (k = $C or: [k = $S]) ifFalse: [^WaylandError new signal: 'wayland: bad transcript frame'].
      n := r byte.
      n > self maxFds ifTrue: [^WaylandError new signal: 'wayland: too many descriptors in a transcript frame'].
      sizes := (1 to: n) collect: [:i | r u32].
      bytes := r bytes: r u32.
      list add: {k. bytes. sizes}].
    ^self basicNew setFrames: list asArray
  ]
  setFrames: a [ frames := a ]
  frames [ ^frames ]
  "the frames sent by one side ($C or $S)"
  framesOf: kind [ ^frames select: [:f | f first = kind] ]
  bytesOf: kind [ ^(self framesOf: kind) inject: '' into: [:a :f | a , (f at: 2)] ]
  "the messages of one side decoded again by a connection that sees both sides (printStrings): the
   transcript is checked by the codec as it is read"
  messagesOf: kind [
    | conns out |
    conns := Dictionary new.
    conns at: $C put: (WlConnection side: #server protocol: WlProtocol standard).
    conns at: $S put: (WlConnection side: #client protocol: WlProtocol standard).
    out := OrderedCollection new.
    frames do: [:f | | c m |
      c := conns at: f first.
      c feed: (f at: 2) fds: ((f at: 3) collect: [:n | n]).
      m := c nextBuffered.
      m isNil ifTrue: [^WaylandError new signal: 'wayland: a transcript frame is not one message'].
      c buffered = 0 ifFalse: [^WaylandError new signal: 'wayland: a transcript frame is not one message'].
      self mirror: m from: c to: (conns at: (f first = $C ifTrue: [$S] ifFalse: [$C])).
      f first = kind ifTrue: [out add: m printString]].
    ^out asArray
  ]
  "what a message makes or destroys is known to both ends"
  mirror: m from: c to: other [
    m spec types doWithIndex: [:t :i | t == #newId ifTrue: [ | id |
      id := m arg: i.
      (other interfaceOf: id) isNil ifTrue: [other register: id as: (c interfaceOf: id) name version: (c versionOf: id)]]].
    m spec isDestructor ifTrue: [c forget: m objectId. other forget: m objectId].
    (m name = 'delete_id' and: [m objectId = 1]) ifTrue: [c forget: (m arg: 1). other forget: (m arg: 1)]
  ]
]

WlReader extend [
  byte [ | v | self need: 1. v := (bytes at: pos) value. pos := pos + 1. ^v ]
  bytes: n [ | r | self need: n. r := bytes copyFrom: pos to: pos + n - 1. pos := pos + n. ^r ]
]

"Plays the compositor's side of a transcript to one client: sends the recorded events (with fresh
 shared memory for their descriptors) and checks every request byte for byte and its descriptor
 count. failure says where the client differed (nil: it did not)."
Object subclass: WlReplayServer [
  | listener transcript failure done process |
  WlReplayServer class >> listenOn: aPath transcript: aTranscript [ ^self basicNew setPath: aPath transcript: aTranscript ]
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
    [self play: s] on: Error do: [:e | failure := e messageText. e return: nil].
    done := true.
    s close.
    listener close
  ]
  play: s [
    transcript frames doWithIndex: [:f :i |
      f first = $S
        ifTrue: [ | fds |
          fds := (f at: 3) collect: [:n | Descriptor sharedMemory: n].
          fds isEmpty ifTrue: [s send: (f at: 2)] ifFalse: [s send: (f at: 2) fds: fds].
          fds do: [:d | d close]]
        ifFalse: [ | b n |
          b := self receive: (f at: 2) size from: s.
          b = (f at: 2) ifFalse: [^failure := 'frame ' , i printString , ' differs at byte ' , (self firstDifference: b with: (f at: 2)) printString].
          n := 0.
          [(f at: 3) size > n and: [s nextFd ifNil: [false] ifNotNil: [:d | d close. true]]] whileTrue: [n := n + 1].
          n = (f at: 3) size ifFalse: [^failure := 'frame ' , i printString , ': ' , n printString , ' descriptors instead of ' , (f at: 3) size printString]]].
    "the client sends nothing more"
    (s waitUntil: [s pull: 1. s buffered > 0 or: [s ended]] timeoutMs: 50) ifTrue: [
      s buffered > 0 ifTrue: [failure := 'the client sent more than the transcript']]
  ]
  "at most n bytes: what came within a second"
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

"A scripted Wayland client for tests and recordings: it reads events only when asked (roundtrip,
 dispatchUntil:), so a test decides exactly when; it answers ping and, unless told not to,
 acknowledges every configure; it keeps every event it receives (events, eventsNamed:) and what the
 compositor said (globals, configures, released buffers, finished frame callbacks, the error that
 closed it, the keymap)."
Object subclass: WlTestClient [
  | socket conn registry events globals bound done released configures acks autoAck answersPing error closed pools keymap |
  WlTestClient class >> connect: aPath [ ^self connect: aPath recordTo: nil ]
  WlTestClient class >> connect: aPath recordTo: aStreamOrNil [
    | s |
    s := Socket connectToUnix: aPath.
    s waitConnectedMs: 5000.
    ^self basicNew setSocket: s recordTo: aStreamOrNil
  ]
  setSocket: s recordTo: aStream [
    socket := s.
    conn := WlConnection client: s.
    aStream isNil ifFalse: [conn recordTo: aStream].
    events := OrderedCollection new. globals := OrderedCollection new. bound := Dictionary new.
    done := Set new. released := Set new. configures := Dictionary new. acks := OrderedCollection new.
    autoAck := true. answersPing := true. closed := false. pools := OrderedCollection new.
    registry := conn send: 'get_registry' to: 1 new: 'wl_registry' args: #(#new)
  ]
  connection [ ^conn ]
  events [ ^events ]
  "{name. interface. version} of every global announced"
  globals [ ^globals ]
  error [ ^error ]
  isClosed [ ^closed ]
  keymap [ ^keymap ]
  "do not acknowledge configure events (ackConfigure: by hand)"
  noAutoAck [ autoAck := false ]
  "a hung client: ping is not answered"
  ignorePing [ answersPing := false ]
  "serials acknowledged, in order"
  acks [ ^acks ]
  "--- events"
  "read and handle one event (waiting for it); false when the connection is closed"
  dispatchOne [
    | m |
    closed ifTrue: [^false].
    m := [conn nextMessage] on: WaylandError do: [:e | error := {0. 0. e messageText}. e return: nil].
    m isNil ifTrue: [closed := true. ^false].
    events add: m.
    self handle: m.
    ^true
  ]
  "events until aBlock is true (or the connection closes)"
  dispatchUntil: aBlock [ [aBlock value] whileFalse: [self dispatchOne ifFalse: [^false]]. ^true ]
  "every event the compositor sent before answering a wl_display.sync"
  roundtrip [
    | cb |
    closed ifTrue: [^false].
    cb := [conn send: 'sync' to: 1 new: 'wl_callback' args: #(#new)] on: NetError do: [:e | e return: nil].
    "the compositor closed the connection: what it sent before (an error) is still read"
    cb isNil ifTrue: [[self dispatchOne] whileTrue. ^false].
    "ids are reused once given back: an old done of the same id does not count"
    done remove: cb ifAbsent: [nil].
    ^self dispatchUntil: [done includes: cb]
  ]
  handle: m [
    | iface |
    iface := (conn interfaceOf: m objectId) ifNil: [^self].
    iface := iface name.
    iface = 'wl_display' ifTrue: [
      m name = 'error' ifTrue: [error := m args].
      m name = 'delete_id' ifTrue: [conn released: (m arg: 1)].
      ^self].
    (iface = 'wl_registry' and: [m name = 'global']) ifTrue: [^globals add: m args].
    (iface = 'wl_registry' and: [m name = 'global_remove']) ifTrue: [^globals := globals reject: [:g | g first = (m arg: 1)]].
    iface = 'wl_callback' ifTrue: [^done add: m objectId].
    iface = 'wl_buffer' ifTrue: [^released add: m objectId].
    (iface = 'xdg_wm_base' and: [m name = 'ping']) ifTrue: [
      answersPing ifTrue: [conn send: 'pong' to: m objectId args: {m arg: 1}]. ^self].
    (iface = 'xdg_surface' and: [m name = 'configure']) ifTrue: [
      configures at: m objectId put: (m arg: 1).
      autoAck ifTrue: [self ackConfigure: m objectId]. ^self].
    (iface = 'wl_keyboard' and: [m name = 'keymap']) ifTrue: [ | fd |
      fd := m arg: 2.
      keymap := fd read: ((m arg: 3) min: 1048576) at: 0.
      fd close]
  ]
  "events received so far with that name, optionally on one object"
  eventsNamed: aName [ ^events select: [:m | m name = aName] ]
  eventsNamed: aName on: anId [ ^events select: [:m | m name = aName and: [m objectId = anId]] ]
  isReleased: aBuffer [ ^released includes: aBuffer ]
  forgetReleased: aBuffer [ released remove: aBuffer ifAbsent: [nil] ]
  isDone: aCallback [ ^done includes: aCallback ]
  "--- globals"
  global: aName [ ^globals detect: [:g | (g at: 2) = aName] ifNone: [nil] ]
  "the id bound for an interface (bind: first)"
  at: aName [ ^bound at: aName ]
  bind: aName version: v [
    | g |
    g := (self global: aName) ifNil: [^WaylandError new signal: 'wayland: no global ' , aName].
    ^bound at: aName put: (conn send: 'bind' to: registry new: aName args: {g first. aName. v min: (g at: 3). #new})
  ]
  "binds each interface at the highest version both sides know (after a roundtrip for the globals)"
  bindAll: names [
    globals isEmpty ifTrue: [self roundtrip].
    names do: [:n | self bind: n version: (conn protocol at: n) version]
  ]
  "--- surfaces and buffers"
  surface [ ^conn send: 'create_surface' to: (self at: 'wl_compositor') new: 'wl_surface' args: #(#new) ]
  "shared memory of w × h XRGB8888 pixels of one colour (16rRRGGBB), a pool over it and a buffer"
  buffer: w height: h color: c [ ^self buffer: w height: h color: c format: 1 ]
  buffer: w height: h color: c format: f [
    | m pool px row |
    m := Descriptor sharedMemory: w * h * 4.
    px := String new: 4.
    px at: 1 put: (Character value: (c bitAnd: 255)); at: 2 put: (Character value: ((c bitShift: -8) bitAnd: 255));
      at: 3 put: (Character value: ((c bitShift: -16) bitAnd: 255)); at: 4 put: (Character value: 255).
    row := WriteStream on: (String new: w * 4).
    w timesRepeat: [row nextPutAll: px].
    row := row contents.
    0 to: h - 1 do: [:y | m write: row at: y * w * 4].
    pool := conn send: 'create_pool' to: (self at: 'wl_shm') new: 'wl_shm_pool' args: {#new. m. w * h * 4 max: 1}.
    pools add: {pool. m}.
    ^conn send: 'create_buffer' to: pool new: 'wl_buffer' args: {#new. 0. w. h. w * 4. f}
  ]
  "the memory under the last pool (to draw into it)"
  lastMemory [ ^pools last at: 2 ]
  lastPool [ ^pools last first ]
  attach: aBuffer to: aSurface [ conn send: 'attach' to: aSurface args: {aBuffer. 0. 0} ]
  damage: aSurface x: x y: y width: w height: h [ conn send: 'damage_buffer' to: aSurface args: {x. y. w. h} ]
  damageAll: aSurface [ self damage: aSurface x: 0 y: 0 width: 2147483647 height: 2147483647 ]
  commit: aSurface [ conn send: 'commit' to: aSurface args: #() ]
  frame: aSurface [ | cb | cb := conn send: 'frame' to: aSurface new: 'wl_callback' args: #(#new). done remove: cb ifAbsent: [nil]. ^cb ]
  destroy: anId [ conn send: 'destroy' to: anId args: #(). conn forget: anId ]
  send: aName to: anId args: anArray [ ^conn send: aName to: anId args: anArray ]
  send: aName to: anId new: anInterface args: anArray [ ^conn send: aName to: anId new: anInterface args: anArray ]
  "--- xdg-shell: {xdg_surface. xdg_toplevel}"
  toplevel: aSurface title: aString [
    | xs tl |
    xs := conn send: 'get_xdg_surface' to: (self at: 'xdg_wm_base') new: 'xdg_surface' args: {#new. aSurface}.
    tl := conn send: 'get_toplevel' to: xs new: 'xdg_toplevel' args: #(#new).
    aString isNil ifFalse: [conn send: 'set_title' to: tl args: {aString}].
    ^{xs. tl}
  ]
  "the last configure serial of an xdg_surface (nil: none yet)"
  configureOf: anXdgSurface [ ^configures at: anXdgSurface ifAbsent: [nil] ]
  ackConfigure: anXdgSurface [
    | serial |
    serial := configures at: anXdgSurface ifAbsent: [^nil].
    conn send: 'ack_configure' to: anXdgSurface args: {serial}.
    acks add: serial
  ]
  close [ closed := true. pools do: [:p | (p at: 2) close]. conn close ]
]

"The session recorded against weston (tests/wayland/weston-basic.wlrec, tests/wayland/record.sh) and
 replayed in the harness: globals, binds, a toplevel configured and acknowledged, one buffer shown,
 a frame callback."
Object subclass: WlDemo [
  "lines of text describing the session on client c"
  WlDemo class >> runOn: c [
    | lines s xt b cb |
    lines := OrderedCollection new.
    c roundtrip.
    lines add: 'core globals: ' , (#('wl_compositor' 'wl_shm' 'xdg_wm_base' 'wl_output') allSatisfy: [:n | (c global: n) notNil]) printString.
    c bindAll: #('wl_compositor' 'wl_shm' 'xdg_wm_base').
    c roundtrip.
    lines add: 'xrgb8888: ' , ((c eventsNamed: 'format') anySatisfy: [:m | (m arg: 1) = 1]) printString.
    s := c surface.
    xt := c toplevel: s title: 'st test'.
    c commit: s.
    c dispatchUntil: [(c configureOf: xt first) notNil].
    lines add: 'configured and acknowledged: ' , (c acks size = 1) printString.
    b := c buffer: 64 height: 48 color: 16r336699.
    c attach: b to: s.
    c damageAll: s.
    cb := c frame: s.
    c commit: s.
    c dispatchUntil: [c isDone: cb].
    lines add: 'frame done: ' , (c isDone: cb) printString.
    c roundtrip.
    lines add: 'error: ' , c error printString.
    ^lines asArray
  ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Character Descriptor Dictionary Error NetError Object OrderedCollection Processor ServerSocket Set Socket String WaylandError WlConnection WlProtocol WlReader WlWriter WriteStream"
