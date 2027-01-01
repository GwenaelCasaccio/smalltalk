"The core of the Wayland compositor (epic #616, step 4; st/kernel/95-wlserver.st), driven by scripted
 clients (WlTestClient) on MemNet Unix sockets, with a headless output composed by hand: globals and
 the output's events, surfaces composed by checksum, damage-only composition equal to a full one,
 only damaged rows read, release before frame done and frame done only after a frame, a buffer
 destroyed while attached, memory truncated by the client, bad buffers and pools (protocol errors
 with their codes), a malformed client closed alone."
TestCase subclass: WlCompositorTest [
  | output server clients n |
  setUp [ clients := OrderedCollection new. n := 0 ]
  tearDown [ clients do: [:c | c close]. server isNil ifFalse: [server stop] ]
  serve: aName [ ^self serve: aName width: 64 height: 48 ]
  serve: aName width: w height: h [
    output := WlHeadlessOutput width: w height: h.
    server := WlServer listenOn: '/tmp/' , aName output: output.
    server beManual; background: 16r101010; start.
    ^server
  ]
  client [ | c | c := WlTestClient connect: server path. clients add: c. c bindAll: #('wl_compositor' 'wl_shm'). c roundtrip. ^c ]
  "the server's side of client c (they connect in order)"
  serverClient: k [ ^server clients at: k ]
  compose [ server lock critical: [server composeFrame] ]
  red [ ^16rCC2211 ]
  blue [ ^16r1133CC ]
  "a w × h surface of one colour, committed and shown at x y: {surface. buffer}"
  surfaceOf: c width: w height: h color: color x: x y: y [
    | s b |
    s := c surface. b := c buffer: w height: h color: color.
    c attach: b to: s; damageAll: s; commit: s; roundtrip.
    server lock critical: [server show: ((server clients detect: [:k | (k at: s) notNil]) at: s) x: x y: y].
    ^{s. b}
  ]
  "the incremental composition equals the scene composed again"
  assertIncrementalIsFull [ (self expect: output form bits = server fullComposition bits) to beTrue ]
  testGlobalsAndOutputEvents [
    | c o names k evs |
    self serve: 'wlc-globals' width: 640 height: 480.
    c := self client.
    names := c globals collect: [:g | g at: 2].
    (self expect: (#('wl_compositor' 'wl_shm' 'wl_output') allSatisfy: [:x | names includes: x])) to beTrue.
    (self expect: ((c eventsNamed: 'format') collect: [:m | m arg: 1]) asArray) to equal: #(0 1).
    k := c events size.
    o := c bind: 'wl_output' version: 4.
    c roundtrip.
    evs := (c events copyFrom: k + 1 to: c events size) select: [:m | m objectId = o].
    (self expect: (evs collect: [:m | m name]) asArray) to equal: #('geometry' 'mode' 'scale' 'name' 'description' 'done').
    (self expect: (evs at: 2) args) to equal: #(3 640 480 60000).
    (self expect: ((evs at: 4) arg: 1)) to equal: 'HEADLESS-1'.
    "a global that does not exist, and a version above the one offered"
    c send: 'bind' to: 2 args: {99. 'wl_shm'. 1. 40}.
    c roundtrip.
    (self expect: c error) to equal: #(2 0 'wayland: invalid global 99')
  ]
  testHigherVersionThanOfferedIsAnError [
    | c |
    self serve: 'wlc-version'.
    c := self client.
    "wl_shm version 2 is in the tables; the compositor offers version 1"
    c send: 'bind' to: 2 args: {(c global: 'wl_shm') first. 'wl_shm'. 2. 40}.
    c roundtrip.
    (self expect: c error) to equal: #(2 0 'wayland: wl_shm version 2 is not offered').
    (self expect: c isClosed) to beTrue
  ]
  testSurfaceIsComposed [
    | c sb |
    self serve: 'wlc-surface'.
    c := self client.
    sb := self surfaceOf: c width: 16 height: 8 color: self red x: 4 y: 6.
    self compose.
    (self expect: (output form pixelAtX: 4 y: 6)) to equal: self red.
    (self expect: (output form pixelAtX: 19 y: 13)) to equal: self red.
    (self expect: (output form pixelAtX: 20 y: 13)) to equal: 16r101010.
    (self expect: (output form pixelAtX: 0 y: 0)) to equal: 16r101010.
    (self expect: output presented) to equal: 1.
    self assertIncrementalIsFull.
    "a second surface above it"
    self surfaceOf: c width: 10 height: 10 color: self blue x: 15 y: 10.
    self compose.
    (self expect: (output form pixelAtX: 15 y: 10)) to equal: self blue.
    (self expect: (output form pixelAtX: 14 y: 10)) to equal: self red.
    self assertIncrementalIsFull.
    (self expect: output checksum) to equal: (DisplaySimulator checksumOf: server fullComposition)
  ]
  "a client redraws part of its buffer and damages it: only those rows are read, the result is the
   full composition"
  testDamageOnlyEqualsFullComposition [
    | c sb mem row before |
    self serve: 'wlc-damage'.
    c := self client.
    sb := self surfaceOf: c width: 32 height: 20 color: self red x: 10 y: 10.
    self compose.
    mem := c lastMemory.
    row := String new: 8 * 4.
    1 to: row size by: 4 do: [:i | row at: i put: (Character value: 16rCC); at: i + 1 put: (Character value: 16r33); at: i + 2 put: (Character value: 16r11); at: i + 3 put: (Character value: 255)].
    5 to: 7 do: [:y | mem write: row at: y * 128 + (4 * 4)].
    before := server stats at: #bytesRead.
    c damage: sb first x: 4 y: 5 width: 8 height: 3.
    c attach: sb last to: sb first; commit: sb first; roundtrip.
    (self expect: (server stats at: #bytesRead) - before) to equal: 8 * 4 * 3.
    self compose.
    (self expect: output lastRects asArray) to equal: {Rect x: 14 y: 15 width: 8 height: 3}.
    (self expect: (output form pixelAtX: 14 y: 15)) to equal: self blue.
    (self expect: (output form pixelAtX: 13 y: 15)) to equal: self red.
    self assertIncrementalIsFull.
    "damage outside the buffer is clipped; a commit without damage changes nothing"
    c damage: sb first x: 30 y: 18 width: 1000 height: 1000.
    c attach: sb last to: sb first; commit: sb first; roundtrip.
    self compose.
    self assertIncrementalIsFull
  ]
  testReleaseBeforeFrameDoneAfterAFrame [
    | c s b cb order |
    self serve: 'wlc-frame'.
    c := self client.
    s := c surface. b := c buffer: 8 height: 8 color: self red.
    c attach: b to: s; damageAll: s.
    cb := c frame: s.
    c commit: s; roundtrip.
    (self expect: (c isReleased: b)) to beTrue.
    (self expect: (c isDone: cb)) to beFalse.
    self compose.
    c roundtrip.
    (self expect: (c isDone: cb)) to beTrue.
    order := c events collect: [:m | m objectId].
    (self expect: (order indexOf: b) < (order indexOf: cb)) to beTrue.
    "the callback's id is given back"
    (self expect: ((c eventsNamed: 'delete_id') anySatisfy: [:m | (m arg: 1) = cb])) to beTrue
  ]
  "weston's behaviour: a buffer destroyed between attach and commit counts as no buffer"
  testBufferDestroyedWhileAttached [
    | c sb s b |
    self serve: 'wlc-destroyed'.
    c := self client.
    sb := self surfaceOf: c width: 8 height: 8 color: self red x: 0 y: 0.
    self compose.
    b := c buffer: 8 height: 8 color: self blue.
    c attach: b to: sb first.
    c destroy: b.
    c commit: sb first; roundtrip.
    self compose.
    (self expect: c error) to beNil.
    (self expect: (output form pixelAtX: 0 y: 0)) to equal: 16r101010.
    "destroyed after its commit: its pixels were copied"
    s := c surface. b := c buffer: 4 height: 4 color: self blue.
    c attach: b to: s; damageAll: s; commit: s.
    c destroy: b.
    c roundtrip.
    server lock critical: [server show: (server clients first at: s) x: 2 y: 2].
    self compose.
    (self expect: (output form pixelAtX: 2 y: 2)) to equal: self blue
  ]
  "a client that truncates its shared memory under a buffer gets an error, the compositor goes on"
  testTruncatedMemoryIsAClientError [
    | c d s b |
    self serve: 'wlc-truncate'.
    c := self client.
    d := self client.
    s := c surface. b := c buffer: 16 height: 16 color: self red.
    c lastMemory resize: 100.
    c attach: b to: s; damageAll: s; commit: s; roundtrip.
    (self expect: c error) to equal: {b. 2. 'wayland: buffer memory truncated by the client'}.
    (self expect: c isClosed) to beTrue.
    self surfaceOf: d width: 4 height: 4 color: self blue x: 0 y: 0.
    self compose.
    (self expect: (output form pixelAtX: 0 y: 0)) to equal: self blue.
    (self expect: server clients size) to equal: 1
  ]
  testBadBuffersAreProtocolErrors [
    #(#(#(0 16 16 32 1) 'wayland: invalid width, height, offset or stride')
      #(#(0 16 16 64 7) 'wayland: format 7 not supported')
      #(#(0 0 16 64 1) 'wayland: invalid width, height, offset or stride')
      #(#(-4 16 16 64 1) 'wayland: invalid width, height, offset or stride')
      #(#(64 16 16 64 1) 'wayland: buffer past the end of the pool')
      #(#(0 9000 1 36000 1) 'wayland: buffer too large'))
      doWithIndex: [:case :i | | c pool code |
        self serve: 'wlc-bad' , i printString.
        c := self client.
        c buffer: 16 height: 16 color: self red.
        pool := c lastPool.
        c send: 'create_buffer' to: pool new: 'wl_buffer' args: {#new} , case first.
        c roundtrip.
        code := (case at: 2) = 'wayland: format 7 not supported' ifTrue: [0] ifFalse: [2].
        (self expect: c error) to equal: {pool. code. case at: 2}.
        c close. clients remove: c. server stop. server := nil]
  ]
  testPoolCannotShrink [
    | c |
    self serve: 'wlc-pool'.
    c := self client.
    c buffer: 4 height: 4 color: self red.
    c send: 'resize' to: c lastPool args: #(128).
    c roundtrip.
    (self expect: c error) to beNil.
    c send: 'resize' to: c lastPool args: #(64).
    c roundtrip.
    (self expect: c error) to equal: {c lastPool. 2. 'wayland: a pool cannot shrink'}
  ]
  testMalformedClientIsClosedAlone [
    | good bad raw |
    self serve: 'wlc-malformed'.
    good := self client.
    bad := self client.
    "an object that does not exist"
    bad connection socket send: (String new: 4 withAll: (Character value: 77)) , (String with: (Character value: 0) with: (Character value: 0) with: (Character value: 8) with: (Character value: 0)).
    bad roundtrip.
    (self expect: (bad error copyFrom: 1 to: 2)) to equal: #(1 0).
    (self expect: bad isClosed) to beTrue.
    raw := self surfaceOf: good width: 4 height: 4 color: self red x: 0 y: 0.
    self compose.
    (self expect: (output form pixelAtX: 0 y: 0)) to equal: self red.
    (self expect: server clients size) to equal: 1
  ]
  testRegionsAndScale [
    | c s r |
    self serve: 'wlc-region'.
    c := self client.
    s := c surface.
    r := c send: 'create_region' to: (c at: 'wl_compositor') new: 'wl_region' args: #(#new).
    c send: 'add' to: r args: #(0 0 10 10).
    c send: 'subtract' to: r args: #(2 2 4 4).
    c send: 'set_opaque_region' to: s args: {r}.
    c commit: s; roundtrip.
    (self expect: ((server clients first at: s) opaque inject: 0 into: [:a :q | a + q area])) to equal: 84.
    c send: 'set_buffer_scale' to: s args: #(0).
    c roundtrip.
    (self expect: c error) to equal: {s. 0. 'wayland: buffer scale 0'}
  ]
  "a subsurface is drawn above its parent at its position, clipped to the parent's view, restacked,
   and taken off when its parent goes; bad surfaces and parents are errors"
  testSubsurfaces [
    | c sub p k child sb |
    self serve: 'wlc-sub'.
    c := self client.
    sub := c bind: 'wl_subcompositor' version: 1.
    p := self surfaceOf: c width: 30 height: 20 color: self red x: 10 y: 10.
    child := c surface.
    k := c send: 'get_subsurface' to: sub new: 'wl_subsurface' args: {#new. child. p first}.
    c send: 'set_position' to: k args: #(20 5).
    sb := c buffer: 20 height: 10 color: self blue.
    c attach: sb to: child; damageAll: child; commit: child; roundtrip.
    self compose.
    (self expect: (output form pixelAtX: 31 y: 16)) to equal: self blue.
    "clipped to the parent: nothing beyond its 30 pixels"
    (self expect: (output form pixelAtX: 41 y: 16)) to equal: 16r101010.
    (self expect: (output form pixelAtX: 15 y: 16)) to equal: self red.
    self assertIncrementalIsFull.
    "moved: the old place is repainted"
    c send: 'set_position' to: k args: #(0 0); roundtrip.
    self compose.
    (self expect: (output form pixelAtX: 31 y: 16)) to equal: self red.
    (self expect: (output form pixelAtX: 11 y: 11)) to equal: self blue.
    self assertIncrementalIsFull.
    "place_below a surface that is not a sibling"
    c send: 'place_below' to: k args: {c surface}; roundtrip.
    (self expect: (c error at: 2)) to equal: 0.
    "a surface that already has a role, a surface as its own parent"
    c := self client.
    sub := c bind: 'wl_subcompositor' version: 1.
    p := c surface.
    c send: 'get_subsurface' to: sub new: 'wl_subsurface' args: {#new. p. p}; roundtrip.
    (self expect: (c error at: 2)) to equal: 1.
    c := self client.
    sub := c bind: 'wl_subcompositor' version: 1.
    p := self surfaceOf: c width: 8 height: 8 color: self red x: 0 y: 0.
    c send: 'get_subsurface' to: sub new: 'wl_subsurface' args: {#new. p first. c surface}; roundtrip.
    (self expect: (c error at: 2)) to equal: 0.
    "the parent destroyed: the child is off, the scene still composes"
    c := self client.
    sub := c bind: 'wl_subcompositor' version: 1.
    p := self surfaceOf: c width: 8 height: 8 color: self red x: 50 y: 30.
    child := c surface.
    c send: 'get_subsurface' to: sub new: 'wl_subsurface' args: {#new. child. p first}.
    c attach: (c buffer: 4 height: 4 color: self blue) to: child; damageAll: child; commit: child.
    c destroy: p first; roundtrip.
    self compose.
    (self expect: (output form pixelAtX: 51 y: 31)) to equal: 16r101010.
    (self expect: (server clients last at: child) role) to beNil.
    self assertIncrementalIsFull
  ]
  "the data device exists for toolkits that need it: sources keep their offers, a drag is cancelled"
  testDataDevice [
    | c m src dev |
    self serve: 'wlc-data'.
    c := self client.
    c bindAll: #('wl_seat').
    m := c bind: 'wl_data_device_manager' version: 3.
    src := c send: 'create_data_source' to: m new: 'wl_data_source' args: #(#new).
    c send: 'offer' to: src args: #('text/plain;charset=utf-8').
    dev := c send: 'get_data_device' to: m new: 'wl_data_device' args: {#new. c at: 'wl_seat'}.
    c send: 'set_selection' to: dev args: {src. 0}.
    c send: 'start_drag' to: dev args: {src. c surface. 0. 0}.
    c roundtrip.
    "a client without the keyboard focus cannot set the selection (wlclipboard), and a drag is
     cancelled: two cancellations"
    (self expect: (c eventsNamed: 'cancelled' on: src) size) to equal: 2.
    (self expect: server clipboard isEmpty) to beTrue.
    (self expect: ((server clients first at: src) mimeTypes) asArray) to equal: #('text/plain;charset=utf-8').
    c send: 'set_actions' to: src args: #(16r40); roundtrip.
    (self expect: (c error at: 2)) to equal: 0
  ]
]
