"A Wayland compositor in Smalltalk: its core (epic #616, step 4; docs/wayland.md).

   out := WlHeadlessOutput width: 640 height: 480.
   srv := WlServer listenOn: '/run/user/1000/wayland-st-0' output: out.
   srv start.                       accepts clients, composes at most once per output refresh
   srv stop.

 Clients connect to a Unix socket; each has its own process, which reads its messages, decodes them
 with the step 2 codec (every check a compositor makes) and dispatches each request to the
 Smalltalk object of its Wayland object (WlResource subclasses implement the requests they support:
 create_surface -> createSurface:). Requests are handled one at a time under the server's lock, so
 the frame process sees a consistent scene. The compositor never waits on a client: events are
 queued and written once per burst (WlConnection>>beBatching, flush). One client's error closes
 that client only: a protocol error is reported with wl_display.error first, and an error of the
 compositor's own code while handling a request is reported as an implementation error.

 Surfaces keep a copy of their buffer's pixels (a Form, B G R x as a little-endian ARGB/XRGB8888
 buffer): a commit reads only the damaged rows of the client's shared memory (one positional read
 per rectangle, Descriptor>>readRows:of:at:stride:), checks the buffer against the pool at every
 read (a client that truncates its memory gets an error, never the compositor) and releases the
 buffer at once. Alpha is not composed: buffers are premultiplied, so a translucent pixel shows its
 colour over black. Composition is damage-only: the output Form is repainted in the damaged
 rectangles, the background and then the views bottom to top; frame callbacks are answered after
 the frame that showed the commit, at most once per refresh."

"--- outputs: where the composed Form goes"
Object subclass: WlOutputDevice [
  | form |
  form [ ^form ]
  width [ ^form width ]
  height [ ^form height ]
  "milli-hertz"
  refresh [ ^60000 ]
  name [ ^'ST-1' ]
  description [ ^'Smalltalk output' ]
  "physical size in millimetres (0: unknown)"
  physicalWidth [ ^0 ]
  physicalHeight [ ^0 ]
  "the compositor draws the pointer's cursor surface (a nested output may show the host's own)"
  drawsCursor [ ^true ]
  "the rectangles of form that changed in this frame"
  present: rects [ ]
  "input from the output (nested windows): nil"
  nextEvent [ ^nil ]
  "false while the output cannot take a frame (a page flip still pending, the VT switched away):
   the server keeps the damage and the frame callbacks, and composes when the output schedules it"
  isReady [ ^true ]
  isOpen [ ^true ]
  close [ ]
]

"An output without a screen (tests, CI): the Form, and how many frames were presented"
WlOutputDevice subclass: WlHeadlessOutput [
  | presented lastRects |
  WlHeadlessOutput class >> width: w height: h [ ^self basicNew setWidth: w height: h ]
  setWidth: w height: h [ form := Form width: w height: h. presented := 0. lastRects := #() ]
  name [ ^'HEADLESS-1' ]
  description [ ^'Smalltalk headless output' ]
  present: rects [ presented := presented + 1. lastRects := rects ]
  presented [ ^presented ]
  lastRects [ ^lastRects ]
  checksum [ ^DisplaySimulator checksumOf: form ]
]

"--- the server"
Object subclass: WlServer [
  | listener path output globals nextGlobal clients lock stack serial callbacks running acceptProcess frameProcess
    frameSem manual frames damage background log stats seat shell requestRate clipboard desktopAppId |
  "clients connected at once"
  WlServer class >> maxClients [ ^64 ]
  "--- limits of one client (docs/wayland.md, threat model); over one: wl_display.error, disconnected"
  "objects at once, surfaces among them, shared-memory pools and their declared bytes"
  WlServer class >> maxObjects [ ^4096 ]
  WlServer class >> maxSurfaces [ ^1024 ]
  WlServer class >> maxPools [ ^32 ]
  WlServer class >> maxPoolBytes [ ^2147483648 ]
  "descriptors received and not yet taken by a request (the VM's table is shared by every client)"
  WlServer class >> maxQueuedFds [ ^28 ]
  "pools of all clients at once (each holds a descriptor of the VM's table of 1024)"
  WlServer class >> maxPoolsInAll [ ^512 ]
  "popups nested (titles and app ids are bounded by the codec: a message is at most 4096 bytes)"
  WlServer class >> maxPopupDepth [ ^16 ]
  "largest buffer side and area accepted (the compositor keeps a copy of each surface's pixels)"
  WlServer class >> maxBufferSide [ ^8192 ]
  WlServer class >> maxBufferArea [ ^16588800 ]
  WlServer class >> listenOn: aPath output: anOutput [ ^self basicNew setPath: aPath output: anOutput ]
  "a free socket name in the runtime directory (wayland-st-0, -1…), nil without one (web page,
   bare metal: no Wayland)"
  WlServer class >> freeSocketPath [
    | dir |
    dir := Platform current waylandRuntimeDirectory.
    dir isNil ifTrue: [^nil].
    0 to: 31 do: [:i | | p | p := dir , '/wayland-st-' , i printString. (Fs exists: p) ifFalse: [^p]].
    ^nil
  ]
  setPath: aPath output: anOutput [
    path := aPath. output := anOutput.
    globals := OrderedCollection new. nextGlobal := 1. clients := OrderedCollection new.
    lock := Semaphore forMutualExclusion. stack := OrderedCollection new. serial := 0.
    callbacks := OrderedCollection new. running := false. frameSem := Semaphore new. manual := false.
    frames := 0. damage := DamageList limit: 32. log := OrderedCollection new.
    background := WmFrameStyle default desk.
    stats := Dictionary new.
    requestRate := 50000.
    self addGlobal: 'wl_compositor' version: 5 class: WlCompositorRes.
    self addGlobal: 'wl_shm' version: 1 class: WlShmRes.
    self addGlobal: 'wl_output' version: 4 class: WlOutputRes.
    self addGlobal: 'wl_subcompositor' version: 1 class: WlSubcompositorRes.
    self addGlobal: 'wl_data_device_manager' version: 3 class: WlDataDeviceManagerRes.
    self installExtensions
  ]
  "the globals of the shell (95-wlshell) and of the seat (95-wlzseat)"
  installExtensions [ self installShell. self installSeat ]
  seat [ ^seat ]
  "a surface is gone: the seat forgets it (focus, cursor)"
  surfaceGone: aSurface [ seat isNil ifFalse: [seat forgetSurface: aSurface] ]
  path [ ^path ]
  output [ ^output ]
  lock [ ^lock ]
  clients [ ^clients ]
  stack [ ^stack ]
  log [ ^log ]
  frames [ ^frames ]
  background [ ^background ]
  background: aColor [ background := aColor ]
  "counters (copies, skipped copies, bytes read…)"
  stats [ ^stats ]
  count: aKey [ self count: aKey by: 1 ]
  count: aKey by: n [ stats at: aKey put: (stats at: aKey ifAbsent: [0]) + n ]
  note: aString [ log add: aString. log size > 200 ifTrue: [log removeFirst] ]
  "the app id that makes a window the session's desktop (95-wlzdisplay.st): known only in the image"
  desktopAppId [ ^desktopAppId ifNil: [desktopAppId := 'st-desktop-' , ([Crypto randomHex: 8] on: Error do: [:e | e return: Delay millisecondClock printString])] ]
  "the session's selection (95-wlzclipboard.st)"
  clipboard [ ^clipboard ifNil: [clipboard := WlClipboard server: self] ]
  "requests one client may send in a second (default 50000): beyond, it is disconnected"
  requestRate [ ^requestRate ]
  requestRate: n [ requestRate := n ]
  "pools of every client (WlServer class >> maxPoolsInAll)"
  poolCount [ ^clients inject: 0 into: [:n :c | n + c poolCount] ]
  "no frame process: composeFrame is called by hand (tests)"
  beManual [ manual := true ]
  isManual [ ^manual ]
  nextSerial [ serial := serial + 1 bitAnd: 16rFFFFFFFF. ^serial ]
  serial [ ^serial ]
  "milliseconds for events (wrapping at 32 bits)"
  time [ ^Delay millisecondClock bitAnd: 16rFFFFFFFF ]
  "--- globals {name. interface. version. class}"
  globals [ ^globals ]
  addGlobal: anInterface version: v class: aClass [
    globals add: {nextGlobal. anInterface. v. aClass}.
    nextGlobal := nextGlobal + 1
  ]
  global: aName [ ^globals detect: [:g | (g at: 2) = aName] ifNone: [nil] ]
  "--- running"
  start [
    running := true.
    self damageAll.
    listener := ServerSocket listenOnUnix: path.
    acceptProcess := [self acceptLoop] forkAt: Processor activePriority.
    manual ifFalse: [frameProcess := [self frameLoop] forkAt: Processor activePriority + 1]
  ]
  isRunning [ ^running ]
  acceptLoop [
    | s |
    [running and: [(s := listener accept) notNil]] whileTrue: [
      clients size >= WlServer maxClients
        ifTrue: [self note: 'refused a client: too many'. s close]
        ifFalse: [ | c | c := WlClient server: self socket: s. lock critical: [clients add: c]. c start]]
  ]
  frameLoop [
    [running] whileTrue: [ | t0 spent |
      frameSem waitTimeoutMs: 1000.
      frameSem setSignals: 0.
      running ifTrue: [
        t0 := Delay millisecondClock.
        lock critical: [self composeFrame].
        spent := Delay millisecondClock - t0.
        (Delay forMilliseconds: ((1000000 // output refresh) - spent max: 1)) wait]]
  ]
  "a frame is due (damage or frame callbacks)"
  schedule [ frameSem signal ]
  stop [
    running := false.
    listener isNil ifFalse: [listener close].
    "under the lock: a client process may be closing its client at the same time (never call stop
     while holding the lock)"
    lock critical: [clients copy do: [:c | c close]].
    frameSem signal.
    output close
  ]
  "--- clients"
  removeClient: aClient [
    clients remove: aClient ifAbsent: [nil].
    (stack select: [:v | v client == aClient]) do: [:v | self unmap: v].
    callbacks := callbacks reject: [:p | p first == aClient].
    self schedule
  ]
  "--- the scene: views bottom to top"
  map: aView [ stack remove: aView ifAbsent: [nil]. stack add: aView. self damage: aView bounds ]
  unmap: aView [
    (stack includes: aView) ifFalse: [^self].
    self damage: aView bounds.
    stack remove: aView
  ]
  raise: aView [ (stack includes: aView) ifFalse: [^self]. stack remove: aView. stack add: aView. self damage: aView bounds ]
  "the topmost view under a point of the output"
  viewAtX: x y: y [ stack reverseDo: [:v | (v acceptsInputAtX: x y: y) ifTrue: [^v]]. ^nil ]
  "shows a surface without a role at a place (tests; roles do it in later steps)"
  show: aSurface x: x y: y [ ^self map: (WlView surface: aSurface x: x y: y) ]
  damage: aRect [ | r | r := aRect intersect: output form bounds. r isEmpty ifFalse: [damage add: r. self schedule] ]
  damageAll [ self damage: output form bounds ]
  "frame callbacks to answer after the next frame"
  addCallbacks: ids of: aClient [ ids do: [:id | callbacks add: {aClient. id}]. ids isEmpty ifFalse: [self schedule] ]
  "--- composition"
  composeFrame [
    | rects cbs now |
    output isReady ifFalse: [^self].
    rects := damage rects.
    damage := DamageList limit: 32.
    rects do: [:r | self compose: r on: output form].
    rects isEmpty ifFalse: [output present: rects. frames := frames + 1].
    now := self time.
    cbs := callbacks. callbacks := OrderedCollection new.
    cbs do: [:p | p first isAlive ifTrue: [p first finishCallback: (p at: 2) time: now]].
    self flushAll
  ]
  "events queued outside a client's requests (input, frames) written now"
  flushAll [ clients do: [:c | c flush] ]
  "the background, then every view that reaches r, bottom to top"
  compose: r on: aForm [
    aForm fill: r color: background.
    stack do: [:v | v draw: r on: aForm server: self].
    "the cursor last, when the output does not draw one of its own"
    (seat notNil and: [seat cursorView notNil]) ifTrue: [seat cursorView draw: r on: aForm server: self]
  ]
  "the whole output composed again from the views (the oracle of the damage-only path)"
  fullComposition [
    | f |
    f := Form width: output width height: output height.
    self compose: f bounds on: f.
    ^f
  ]
]

"One connected client: its connection, its objects, its process"
Object subclass: WlClient [
  | server socket conn resources process alive windowStart windowCount |
  WlClient class >> server: aServer socket: aSocket [ ^self basicNew setServer: aServer socket: aSocket ]
  setServer: aServer socket: aSocket [
    server := aServer. socket := aSocket. alive := true.
    conn := WlConnection server: aSocket.
    conn beBatching.
    resources := Dictionary new.
    resources at: 1 put: (WlDisplayRes client: self id: 1)
  ]
  server [ ^server ]
  connection [ ^conn ]
  isAlive [ ^alive ]
  resources [ ^resources ]
  at: anId [ ^resources at: anId ifAbsent: [nil] ]
  "the resource of anId if it is of aClass (nil: none)"
  at: anId kind: aClass [ | r | r := resources at: anId ifAbsent: [^nil]. ^(r isKindOf: aClass) ifTrue: [r] ifFalse: [nil] ]
  add: aResource [
    resources size >= WlServer maxObjects ifTrue: [^WaylandProtocolError object: 1 code: 2 text: 'wayland: too many objects'].
    resources at: aResource id put: aResource.
    ^aResource
  ]
  "--- limits (WlServer class)"
  count: aClass [ ^resources inject: 0 into: [:n :r | (r isKindOf: aClass) ifTrue: [n + 1] ifFalse: [n]] ]
  poolCount [ ^self count: WlShmPoolRes ]
  poolBytes [ ^resources inject: 0 into: [:n :r | (r isKindOf: WlShmPoolRes) ifTrue: [n + r size] ifFalse: [n]] ]
  "one more request in this second: false beyond the server's rate"
  spend [
    | now |
    now := Delay millisecondClock.
    (windowStart isNil or: [now - windowStart >= 1000 or: [now < windowStart]]) ifTrue: [windowStart := now. windowCount := 0].
    windowCount := windowCount + 1.
    ^windowCount <= server requestRate
  ]
  start [ process := [self loop] forkAt: Processor activePriority ]
  "read, decode and dispatch until the connection ends or the client is closed"
  loop [
    [alive] whileTrue: [ | more |
      server lock critical: [self dispatchBuffered].
      alive ifTrue: [
        more := socket receive.
        more isEmpty
          ifTrue: [server lock critical: [self close]]
          ifFalse: [server lock critical: [conn feed: more fds: #()]]]]
  ]
  "every message wholly received; errors close this client only"
  dispatchBuffered [
    | m |
    [alive and: [(m := self nextOrFail) notNil]] whileTrue: [
      self spend
        ifTrue: [self dispatch: m]
        ifFalse: [self postError: 1 code: 2 text: 'wayland: too many requests']].
    "descriptors sent without the requests that take them"
    (alive and: [socket fdCount > WlServer maxQueuedFds]) ifTrue: [self postError: 1 code: 2 text: 'wayland: too many descriptors'].
    alive ifTrue: [self flush]
  ]
  nextOrFail [ ^[conn nextBuffered] on: WaylandError do: [:e | self post: e on: 1 code: 1. e return: nil] ]
  "a WaylandProtocolError carries its object and code; another WaylandError is reported on anId"
  post: e on: anId code: aCode [
    (e isKindOf: WaylandProtocolError)
      ifTrue: [self postError: e objectId code: e code text: e messageText]
      ifFalse: [self postError: anId code: aCode text: e messageText]
  ]
  dispatch: m [
    | r |
    r := resources at: m objectId ifAbsent: [nil].
    [[r isNil ifFalse: [(r respondsTo: m spec selector) ifTrue: [r perform: m spec selector with: m]].
      (alive and: [m spec isDestructor]) ifTrue: [self destroyed: m objectId]]
        on: WaylandError do: [:e | self post: e on: m objectId code: 3. e return: nil]]
      on: Error do: [:e |
        server note: 'compositor error on ' , m printString , ': ' , e messageText printString.
        self postError: m objectId code: 3 text: 'wayland: compositor error'. e return: nil]
  ]
  "a destructor request: the resource goes, the id may be reused once the client has delete_id"
  destroyed: anId [
    (resources removeKey: anId ifAbsent: [nil]) ifNotNil: [:r | r destroyed].
    conn forget: anId.
    (conn isClientId: anId) ifTrue: [conn send: 'delete_id' to: 1 args: {anId}]
  ]
  "a resource the compositor ends (a frame callback after its done event)"
  finishCallback: anId time: t [
    alive ifFalse: [^self].
    (conn interfaceOf: anId) isNil ifTrue: [^self].
    [conn send: 'done' to: anId args: {t}. self destroyed: anId] on: Error do: [:e | server note: 'callback: ' , e messageText printString. self close. e return: nil]
  ]
  send: aName to: anId args: anArray [
    alive ifFalse: [^nil].
    ^[conn send: aName to: anId args: anArray] on: NetError do: [:e | self close. e return: nil]
  ]
  "wl_display.error, then the end of the connection"
  postError: anId code: aCode text: aString [
    alive ifFalse: [^self].
    server note: 'client error: ' , aString.
    [conn send: 'error' to: 1 args: {anId. aCode. aString}. conn flush] on: Error do: [:e | e return: nil].
    self close
  ]
  flush [ alive ifTrue: [[conn flush] on: NetError do: [:e | self close. e return: nil]] ]
  close [
    alive ifFalse: [^self].
    alive := false.
    resources do: [:r | [r destroyed] on: Error do: [:e | e return: nil]].
    resources := Dictionary new.
    conn close.
    server removeClient: self
  ]
]

"--- resources: the Smalltalk object of one Wayland object of a client"
Object subclass: WlResource [
  | client id |
  WlResource class >> client: aClient id: anId [ ^self basicNew setClient: aClient id: anId ]
  setClient: aClient id: anId [ client := aClient. id := anId. self init ]
  init [ ]
  client [ ^client ]
  id [ ^id ]
  server [ ^client server ]
  version [ ^client connection versionOf: id ]
  send: aName args: anArray [ ^client send: aName to: id args: anArray ]
  "a protocol error on this object"
  fail: aCode text: aString [ ^WaylandProtocolError object: id code: aCode text: 'wayland: ' , aString ]
  "the events a newly bound global starts with"
  bound [ ]
  "the client destroyed it, or the client went away"
  destroyed [ ]
  printOn: aStream [ aStream nextPutAll: self class name; nextPut: $(; print: id; nextPut: $) ]
]

WlResource subclass: WlDisplayRes [
  sync: m [ client finishCallback: (m arg: 1) time: self server serial ]
  getRegistry: m [ (client add: (WlRegistryRes client: client id: (m arg: 1))) announce ]
]

WlResource subclass: WlRegistryRes [
  announce [ self server globals do: [:g | self send: 'global' args: {g first. g at: 2. g at: 3}] ]
  bind: m [
    | g v r |
    g := self server globals detect: [:x | x first = (m arg: 1)] ifNone: [^self fail: 0 text: 'invalid global ' , (m arg: 1) printString].
    (g at: 2) = (m arg: 2) ifFalse: [^self fail: 0 text: 'invalid interface for global ' , (m arg: 1) printString].
    v := m arg: 3.
    v > (g at: 3) ifTrue: [^self fail: 0 text: (g at: 2) , ' version ' , v printString , ' is not offered'].
    r := client add: ((g at: 4) client: client id: (m arg: 4)).
    r bound
  ]
]

WlResource subclass: WlCallbackRes [ ]

WlResource subclass: WlCompositorRes [
  createSurface: m [
    (client count: WlSurfaceRes) >= WlServer maxSurfaces ifTrue: [^WaylandProtocolError object: 1 code: 2 text: 'wayland: too many surfaces'].
    client add: (WlSurfaceRes client: client id: (m arg: 1))
  ]
  createRegion: m [ client add: (WlRegionRes client: client id: (m arg: 1)) ]
]

"A region: rectangles added and subtracted, kept as disjoint rectangles (bounded)"
WlResource subclass: WlRegionRes [
  | rects |
  WlRegionRes class >> maxRects [ ^256 ]
  init [ rects := OrderedCollection new ]
  rects [ ^rects ]
  rectOf: m [ ^Rect x: ((m arg: 1) max: -1000000) y: ((m arg: 2) max: -1000000) width: ((m arg: 3) min: 1000000) height: ((m arg: 4) min: 1000000) ]
  add: m [
    | r |
    r := self rectOf: m.
    r isEmpty ifTrue: [^self].
    rects := (rects inject: OrderedCollection new into: [:acc :q | acc addAll: (q without: r); yourself]).
    rects add: r.
    rects size > WlRegionRes maxRects ifTrue: [^self fail: 3 text: 'region too complex']
  ]
  subtract: m [
    | r |
    r := self rectOf: m.
    rects := (rects inject: OrderedCollection new into: [:acc :q | acc addAll: (q without: r); yourself]).
    rects size > WlRegionRes maxRects ifTrue: [^self fail: 3 text: 'region too complex']
  ]
  "a copy of its rectangles (a surface keeps the region as it was at set_*_region)"
  snapshot [ ^rects asArray ]
]

"A surface: pending state set by requests, applied by commit (buffer copied, damage, regions,
 frame callbacks); a role (xdg toplevel, popup, cursor) gives it a meaning and a view"
WlResource subclass: WlSurfaceRes [
  | attached pendingBuffer pendingDx pendingDy pendingDamage pendingFrames pendingOpaque pendingInput pendingScale
    image opaque input scale role view committed dx dy subsurfaces |
  WlSurfaceRes class >> maxDamageRects [ ^64 ]
  init [
    attached := false. pendingDamage := OrderedCollection new. pendingFrames := OrderedCollection new.
    pendingDx := 0. pendingDy := 0. dx := 0. dy := 0.
    scale := 1. opaque := #(). input := nil. committed := 0
  ]
  image [ ^image ]
  width [ ^image isNil ifTrue: [0] ifFalse: [image width] ]
  height [ ^image isNil ifTrue: [0] ifFalse: [image height] ]
  hasContent [ ^image notNil ]
  opaque [ ^opaque ]
  "nil: everywhere"
  input [ ^input ]
  role [ ^role ]
  role: anObject [ role := anObject ]
  view [ ^view ]
  view: aView [ view := aView ]
  "the subsurfaces above this surface, bottom to top"
  subsurfaces [ ^subsurfaces ifNil: [subsurfaces := OrderedCollection new] ]
  "the view of the surface or of the surface it is a subsurface of, and the offset to it"
  rootViewAndOffset [
    | s ox oy |
    s := self. ox := 0. oy := 0.
    [s view isNil and: [s role isKindOf: WlSubsurfaceRole]] whileTrue: [ox := ox + s role x. oy := oy + s role y. s := s role parent].
    ^s view isNil ifTrue: [nil] ifFalse: [{s view. ox. oy}]
  ]
  "an output rectangle of a surface rectangle, through the subsurfaces (nil: not shown)"
  outputRectOf: r [ ^self rootViewAndOffset ifNotNil: [:a | (a first outputRectOf: (r translateX: (a at: 2) y: (a at: 3)))] ]
  isAncestorOf: aSurface [
    | s |
    s := aSurface.
    [s notNil and: [s role isKindOf: WlSubsurfaceRole]] whileTrue: [s := s role parent. s == self ifTrue: [^true]].
    ^false
  ]
  "commits so far"
  committed [ ^committed ]
  "the offset of the last attach (v1 to v4) or offset request, applied at commit"
  dx [ ^dx ]
  dy [ ^dy ]
  takeOffset [ | r | r := {dx. dy}. dx := 0. dy := 0. ^r ]
  "--- requests"
  attach: m [
    attached := true.
    pendingBuffer := (m arg: 1) = 0 ifTrue: [nil] ifFalse: [client at: (m arg: 1) kind: WlBufferRes].
    ((m arg: 2) ~= 0 or: [(m arg: 3) ~= 0]) ifTrue: [
      self version >= 5 ifTrue: [^self fail: 3 text: 'attach with an offset'].
      pendingDx := m arg: 2. pendingDy := m arg: 3]
  ]
  offset: m [ pendingDx := m arg: 1. pendingDy := m arg: 2 ]
  damage: m [ self addDamage: m ]
  damageBuffer: m [ self addDamage: m ]
  addDamage: m [
    | r |
    r := Rect x: ((m arg: 1) max: 0) y: ((m arg: 2) max: 0)
      width: ((m arg: 3) min: WlServer maxBufferSide) height: ((m arg: 4) min: WlServer maxBufferSide).
    r isEmpty ifTrue: [^self].
    pendingDamage size >= WlSurfaceRes maxDamageRects
      ifTrue: [pendingDamage := OrderedCollection with: (pendingDamage inject: r into: [:a :q | a merge: q])]
      ifFalse: [pendingDamage add: r]
  ]
  frame: m [
    pendingFrames size >= 64 ifTrue: [^self fail: 3 text: 'too many frame callbacks'].
    client add: (WlCallbackRes client: client id: (m arg: 1)).
    pendingFrames add: (m arg: 1)
  ]
  setOpaqueRegion: m [ pendingOpaque := (m arg: 1) = 0 ifTrue: [#()] ifFalse: [((client at: (m arg: 1) kind: WlRegionRes) ifNil: [^self]) snapshot] ]
  setInputRegion: m [ pendingInput := (m arg: 1) = 0 ifTrue: [#none] ifFalse: [((client at: (m arg: 1) kind: WlRegionRes) ifNil: [^self]) snapshot] ]
  setBufferScale: m [ (m arg: 1) < 1 ifTrue: [^self fail: 0 text: 'buffer scale ' , (m arg: 1) printString]. pendingScale := m arg: 1 ]
  setBufferTransform: m [ ((m arg: 1) between: 0 and: 7) ifFalse: [^self fail: 1 text: 'buffer transform ' , (m arg: 1) printString] ]
  commit: m [
    | rects old |
    committed := committed + 1.
    pendingScale isNil ifFalse: [scale := pendingScale. pendingScale := nil].
    pendingOpaque isNil ifFalse: [opaque := pendingOpaque. pendingOpaque := nil].
    pendingInput isNil ifFalse: [input := pendingInput == #none ifTrue: [nil] ifFalse: [pendingInput]. pendingInput := nil].
    dx := dx + pendingDx. dy := dy + pendingDy. pendingDx := 0. pendingDy := 0.
    old := view isNil ifTrue: [nil] ifFalse: [view bounds].
    rects := pendingDamage. pendingDamage := OrderedCollection new.
    attached ifTrue: [
      attached := false.
      "a buffer destroyed between attach and commit counts as no buffer (as weston does)"
      (pendingBuffer isNil or: [pendingBuffer isDestroyed])
        ifTrue: [image := nil. pendingBuffer := nil. rects := OrderedCollection new]
        ifFalse: [rects := self take: pendingBuffer damage: rects. pendingBuffer := nil]].
    self server addCallbacks: pendingFrames of: client.
    pendingFrames := OrderedCollection new.
    role isNil ifFalse: [role committed: self].
    view isNil ifFalse: [
      old isNil ifFalse: [old = view bounds ifFalse: [self server damage: old; damage: view bounds]].
      ^rects do: [:r | self server damage: (view outputRectOf: r)]].
    "a subsurface: its damage through its parents"
    rects do: [:r | (self outputRectOf: r) ifNotNil: [:o | self server damage: o]]
  ]
  "the buffer's pixels copied (the damaged rectangles, or all of it when its size changed), then
   released; answers the rectangles copied"
  take: aBuffer damage: rects [
    | all |
    all := image isNil or: [image width ~= aBuffer width or: [image height ~= aBuffer height]].
    all ifTrue: [image := Form width: aBuffer width height: aBuffer height].
    (all ifTrue: [{image bounds}] ifFalse: [rects]) do: [:r | | c |
      c := r intersect: image bounds.
      c isEmpty ifFalse: [aBuffer copy: c into: image]].
    aBuffer release.
    ^all ifTrue: [OrderedCollection with: image bounds] ifFalse: [rects]
  ]
  destroyed [
    role isNil ifFalse: [role surfaceDestroyed].
    subsurfaces isNil ifFalse: [subsurfaces copy do: [:k | k role isNil ifFalse: [k role parentGone]]].
    self server surfaceGone: self.
    view isNil ifFalse: [self server unmap: view. view := nil]
  ]
]

WlResource subclass: WlShmRes [
  bound [ self send: 'format' args: #(0). self send: 'format' args: #(1) ]
  createPool: m [
    | fd size |
    fd := m arg: 2. size := m arg: 3.
    size <= 0 ifTrue: [fd close. ^self fail: 2 text: 'pool size ' , size printString].
    size > 1073741824 ifTrue: [fd close. ^self fail: 2 text: 'pool larger than 1 GiB'].
    "a descriptor that is not memory (a pipe, a socket, a directory)"
    ([fd info first = 'file'] on: Error do: [:e | e return: false]) ifFalse: [fd close. ^self fail: 2 text: 'the descriptor is not memory'].
    (client poolCount >= WlServer maxPools or: [self server poolCount >= WlServer maxPoolsInAll])
      ifTrue: [fd close. ^WaylandProtocolError object: 1 code: 2 text: 'wayland: too many pools'].
    client poolBytes + size > WlServer maxPoolBytes ifTrue: [fd close. ^WaylandProtocolError object: 1 code: 2 text: 'wayland: pools too large'].
    client add: ((WlShmPoolRes client: client id: (m arg: 1)) fd: fd size: size)
  ]
]

"A pool of client memory: a received descriptor (read-only) and the size the client declared; the
 descriptor is closed when the pool and its buffers are all destroyed"
WlResource subclass: WlShmPoolRes [
  | fd size users gone |
  fd: aDescriptor size: n [ fd := aDescriptor. size := n. users := 0. gone := false ]
  fd [ ^fd ]
  size [ ^size ]
  createBuffer: m [
    | offset w h stride format |
    offset := m arg: 2. w := m arg: 3. h := m arg: 4. stride := m arg: 5. format := m arg: 6.
    (format = 0 or: [format = 1]) ifFalse: [^self fail: 0 text: 'format ' , format printString , ' not supported'].
    (w > 0 and: [h > 0 and: [offset >= 0 and: [stride >= (w * 4)]]]) ifFalse: [^self fail: 2 text: 'invalid width, height, offset or stride'].
    (w > WlServer maxBufferSide or: [h > WlServer maxBufferSide or: [w * h > WlServer maxBufferArea]]) ifTrue: [^self fail: 2 text: 'buffer too large'].
    offset + ((h - 1) * stride) + (w * 4) > size ifTrue: [^self fail: 2 text: 'buffer past the end of the pool'].
    users := users + 1.
    client add: ((WlBufferRes client: client id: (m arg: 1)) pool: self offset: offset width: w height: h stride: stride format: format)
  ]
  resize: m [
    (m arg: 1) < size ifTrue: [^self fail: 2 text: 'a pool cannot shrink'].
    (m arg: 1) > 1073741824 ifTrue: [^self fail: 2 text: 'pool larger than 1 GiB'].
    client poolBytes - size + (m arg: 1) > WlServer maxPoolBytes ifTrue: [^WaylandProtocolError object: 1 code: 2 text: 'wayland: pools too large'].
    size := m arg: 1
  ]
  release [ users := users - 1. self closeIfUnused ]
  destroyed [ gone := true. self closeIfUnused ]
  closeIfUnused [ (gone and: [users <= 0]) ifTrue: [fd close] ]
]

WlResource subclass: WlBufferRes [
  | pool offset width height stride format destroyedFlag |
  pool: aPool offset: o width: w height: h stride: s format: f [ pool := aPool. offset := o. width := w. height := h. stride := s. format := f. destroyedFlag := false ]
  width [ ^width ]
  height [ ^height ]
  format [ ^format ]
  isDestroyed [ ^destroyedFlag ]
  "the client may reuse it"
  release [ destroyedFlag ifFalse: [self send: 'release' args: #()] ]
  "the pixels of rectangle r (buffer coordinates, inside the buffer) into aForm, at the same place;
   the bounds are checked against the pool again, and short reads (memory truncated by the client)
   are a client error"
  copy: r into: aForm [
    | rowBytes maxRows y |
    offset + ((r bottom - 1) * stride) + (r right * 4) > pool size ifTrue: [^self fail: 2 text: 'buffer past the end of the pool'].
    rowBytes := r width * 4.
    maxRows := 16777216 // (stride max: rowBytes) max: 1.
    y := r top.
    [y < r bottom] whileTrue: [ | n data |
      n := maxRows min: r bottom - y.
      data := [pool fd readRows: n of: rowBytes at: offset + (y * stride) + (r left * 4) stride: stride]
        on: DescriptorError do: [:e | ^self fail: 2 text: 'buffer memory cannot be read'].
      data size < (n * rowBytes) ifTrue: [^self fail: 2 text: 'buffer memory truncated by the client'].
      self server count: #bytesRead by: data size.
      self put: data rows: n rowBytes: rowBytes at: r left y: y into: aForm.
      y := y + n]
  ]
  put: data rows: n rowBytes: rowBytes at: x y: y into: aForm [
    | bits fs o d |
    bits := aForm bits. fs := aForm width * 4.
    (x = 0 and: [rowBytes = fs]) ifTrue: [^bits primReplaceFrom: y * fs + 1 to: y + n * fs with: data startingAt: 1].
    o := y * fs + (x * 4) + 1. d := 1.
    n timesRepeat: [
      bits primReplaceFrom: o to: o + rowBytes - 1 with: data startingAt: d.
      o := o + fs. d := d + rowBytes]
  ]
  destroyed [ destroyedFlag ifFalse: [destroyedFlag := true. pool release] ]
]

WlResource subclass: WlOutputRes [
  bound [
    | o |
    o := self server output.
    self send: 'geometry' args: {0. 0. o physicalWidth. o physicalHeight. 0. 'Smalltalk'. o name. 0}.
    self send: 'mode' args: {3. o width. o height. o refresh}.
    self version >= 2 ifTrue: [self send: 'scale' args: #(1)].
    self version >= 4 ifTrue: [self send: 'name' args: {o name}. self send: 'description' args: {o description}].
    self version >= 2 ifTrue: [self send: 'done' args: #()]
  ]
]

"--- views: what the scene shows of a surface, at a place on the output"
Object subclass: WlView [
  | surface x y |
  WlView class >> surface: aSurface x: ax y: ay [ ^self basicNew setSurface: aSurface x: ax y: ay ]
  setSurface: s x: ax y: ay [ surface := s. x := ax. y := ay. s view: self ]
  surface [ ^surface ]
  client [ ^surface client ]
  x [ ^x ]
  y [ ^y ]
  moveToX: ax y: ay [ x := ax. y := ay ]
  "the part of the surface shown, in surface coordinates (the window geometry of xdg-shell)"
  clip [ ^Rect x: 0 y: 0 width: surface width height: surface height ]
  "the output rectangle of the surface content shown"
  contentBounds [ | c | c := self clip. ^Rect x: x y: y width: c width height: c height ]
  "everything the view paints on the output (decorations included)"
  bounds [ ^self contentBounds ]
  "a surface rectangle on the output"
  outputRectOf: r [ | c | c := self clip. ^(r intersect: c) translateX: x - c left y: y - c top ]
  acceptsInputAtX: px y: py [ ^self bounds containsX: px y: py ]
  "the part of a server-side frame at an output point (nil: the surface's own)"
  framePartAtX: px y: py [ ^nil ]
  "paints its part of output rectangle r on aForm"
  "--- the scene of tests and of later roles"
  draw: r on: aForm server: aServer [
    | b c |
    surface image isNil ifTrue: [^self].
    b := self contentBounds intersect: r.
    b isEmpty ifTrue: [^self].
    c := self clip.
    aServer count: #copies.
    aForm copy: surface image rect: (b translateX: c left - x y: c top - y) toX: b left y: b top.
    "subsurfaces above, clipped to the view's content"
    self draw: surface subsurfacesAtX: x - c left y: y - c top in: b on: aForm depth: 0
  ]
  draw: aSurface subsurfacesAtX: ox y: oy in: b on: aForm depth: d [
    (aSurface subsurfaces isEmpty or: [d > 8]) ifTrue: [^self].
    aSurface subsurfaces do: [:k | | sx sy q |
      sx := ox + k role x. sy := oy + k role y.
      k image isNil ifFalse: [
        q := (Rect x: sx y: sy width: k width height: k height) intersect: b.
        q isEmpty ifFalse: [aForm copy: k image rect: (q translateX: 0 - sx y: 0 - sy) toX: q left y: q top]].
      self draw: k subsurfacesAtX: sx y: sy in: b on: aForm depth: d + 1]
  ]
  printOn: aStream [ aStream nextPutAll: 'WlView('; print: surface; nextPut: $) ]
]

"--- subsurfaces (wl_subcompositor): drawn above their parent, clipped to its view; their state is
 applied at their own commit (synchronized and desynchronized alike)"
WlResource subclass: WlSubcompositorRes [
  getSubsurface: m [
    | s p |
    s := client at: (m arg: 2) kind: WlSurfaceRes.
    p := client at: (m arg: 3) kind: WlSurfaceRes.
    (s isNil or: [s role notNil or: [s view notNil]]) ifTrue: [^self fail: 0 text: 'the surface already has a role'].
    (p isNil or: [p == s or: [s isAncestorOf: p]]) ifTrue: [^self fail: 1 text: 'bad parent'].
    p subsurfaces size >= 32 ifTrue: [^self fail: 1 text: 'too many subsurfaces'].
    s role: (WlSubsurfaceRole surface: s parent: p).
    p subsurfaces add: s.
    client add: ((WlSubsurfaceRes client: client id: (m arg: 1)) surface: s)
  ]
]

Object subclass: WlSubsurfaceRole [
  | surface parent x y |
  WlSubsurfaceRole class >> surface: s parent: p [ ^self basicNew setSurface: s parent: p ]
  setSurface: s parent: p [ surface := s. parent := p. x := 0. y := 0 ]
  parent [ ^parent ]
  x [ ^x ]
  y [ ^y ]
  "the rectangle it covers, damaged when it moves or goes"
  damageShown [ (surface outputRectOf: (Rect x: 0 y: 0 width: surface width height: surface height)) ifNotNil: [:o | surface server damage: o] ]
  moveToX: ax y: ay [ self damageShown. x := ax. y := ay. self damageShown ]
  restackAbove: aSurface below: aBool [
    | sibs i |
    sibs := parent subsurfaces.
    (aSurface == parent or: [sibs includes: aSurface]) ifFalse: [^false].
    sibs remove: surface.
    aSurface == parent
      ifTrue: [sibs addFirst: surface]
      ifFalse: [i := sibs indexOf: aSurface. aBool ifTrue: [sibs add: surface beforeIndex: i] ifFalse: [sibs add: surface beforeIndex: i + 1]].
    self damageShown.
    ^true
  ]
  committed: aSurface [ ]
  "the surface or the subsurface object goes: off its parent"
  detach [ parent isNil ifTrue: [^self]. self damageShown. parent subsurfaces remove: surface ifAbsent: [nil]. parent := nil. surface role: nil ]
  surfaceDestroyed [ self detach ]
  parentGone [ self detach ]
]

WlResource subclass: WlSubsurfaceRes [
  | surface |
  surface: s [ surface := s ]
  role [ ^(surface role isKindOf: WlSubsurfaceRole) ifTrue: [surface role] ifFalse: [nil] ]
  setPosition: m [ self role ifNotNil: [:r | r moveToX: (m arg: 1) y: (m arg: 2)] ]
  placeAbove: m [ self place: m below: false ]
  placeBelow: m [ self place: m below: true ]
  place: m below: aBool [
    | o |
    o := client at: (m arg: 1) kind: WlSurfaceRes.
    (self role isNil or: [o isNil or: [o == surface]]) ifTrue: [^self fail: 0 text: 'not a sibling'].
    (self role restackAbove: o below: aBool) ifFalse: [^self fail: 0 text: 'not a sibling']
  ]
  setSync: m [ ]
  setDesync: m [ ]
  destroyed [ self role ifNotNil: [:r | r detach] ]
]

"--- the data device and the clipboard: 95-wlzclipboard.st"
"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Crypto DamageList Delay DescriptorError Dictionary DisplaySimulator Error Form Fs NetError Object OrderedCollection Platform Processor Rect Semaphore ServerSocket WaylandError WaylandProtocolError WlClipboard WlConnection WlDataDeviceManagerRes WmFrameStyle"
