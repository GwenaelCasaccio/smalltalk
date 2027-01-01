"X applications under the Wayland compositor (epic #616, step 10; docs/wayland.md): Xwayland runs
 rootless as a client of the compositor, and the X11 window manager's code is its X window manager.

   xw := WlXwayland server: srv.
   xw start.                 a private socket for Xwayland, Xwayland :N -rootless, the XWM connected
   xw display                ':N', the DISPLAY of X clients
   xw stop

 Xwayland connects to a socket of its own (the compositor's path with -xwayland), so the compositor
 knows which Wayland client it is without a descriptor passed at spawn: only surfaces of that client
 can become X windows. For each mapped X window, Xwayland creates a wl_surface and tells the
 manager its id (the WL_SURFACE_ID client message, sent by the server itself: one sent by another X
 client with SendEvent is ignored). The manager, WlXwm, is a WindowManager (95-wm.st) that does not
 reparent: it maps the windows it is asked to, reads their ICCCM and EWMH properties with the X11
 manager's code, and gives each surface a role: a WlXWindow, a window of the shell (placement,
 focus, server-side Monolithe frames, tiling, like xdg toplevels), or for an override-redirect
 window (menus, tooltips) a WlXPopup shown where X puts it. The compositor drives the X side through
 the manager's process: position, size, input focus, stacking and closing (WM_DELETE_WINDOW, or
 KillClient) are queued to it, never sent from the compositor's lock."

"An X window shown as a window of the shell"
WlWindow subclass: WlXWindow [
  | xwm xclient surf active |
  WlXWindow class >> server: aServer xwm: anXwm client: aWmClient surface: aSurface [
    ^(self server: aServer xdgSurface: nil toplevel: nil) setXwm: anXwm client: aWmClient surface: aSurface
  ]
  setXwm: anXwm client: c surface: s [
    xwm := anXwm. xclient := c. surf := s. active := false.
    title := c title.
    appId := c wmClass size >= 2 ifTrue: [c wmClass at: 2] ifFalse: [''].
    wantsFrame := c isUndecorated not.
    ((c sizeHints has: 16) or: [c sizeHints has: 256]) ifTrue: [minSize := c sizeHints minSize].
    (c sizeHints has: 32) ifTrue: [maxSize := c sizeHints maxSize]
  ]
  xclient [ ^xclient ]
  xwindow [ ^xclient window ]
  surface [ ^surf ]
  client [ ^surf client ]
  geometry [ ^Rect x: 0 y: 0 width: surf width height: surf height ]
  "the X window follows the window: position, size, focus"
  moveToX: ax y: ay [ super moveToX: ax y: ay. xwm window: self moveToX: ax y: ay ]
  configure: aSize [
    | now |
    requested := aSize.
    (aSize first > 0 and: [(aSize at: 2) > 0 and: [aSize ~= {self width. self height}]]) ifTrue: [xwm window: self resize: aSize].
    now := states includes: #activated.
    now = active ifFalse: [active := now. now ifTrue: [xwm focusWindow: self]]
  ]
  "the surface's content maps and unmaps the window (the X side asked first)"
  committed: aSurface [
    (aSurface hasContent and: [mapped not]) ifTrue: [^server shell map: self].
    (aSurface hasContent not and: [mapped]) ifTrue: [^server shell unmap: self].
    mapped ifTrue: [server shell resized: self]
  ]
  acked: aSerial [ ]
  close [ xwm closeWindow: self ]
  "the X window is gone (unmapped or destroyed)"
  withdraw [ server shell unmap: self. server shell forget: self. surf role == self ifTrue: [surf role: nil] ]
  surfaceDestroyed [ server shell unmap: self. server shell forget: self. xwm surfaceGone: self ]
  toplevelDestroyed [ ]
  printOn: aStream [ aStream nextPutAll: 'WlXWindow('; print: title; nextPut: $) ]
]

"An override-redirect X window (menu, tooltip): shown where X puts it, above the windows, without
 focus or frame"
Object subclass: WlXPopup [
  | server xwm xwindow surf x y mapped view |
  WlXPopup class >> server: aServer xwm: anXwm window: w surface: s x: ax y: ay [ ^self basicNew setServer: aServer xwm: anXwm window: w surface: s x: ax y: ay ]
  setServer: aServer xwm: anXwm window: w surface: s x: ax y: ay [ server := aServer. xwm := anXwm. xwindow := w. surf := s. x := ax. y := ay. mapped := false ]
  xwindow [ ^xwindow ]
  surface [ ^surf ]
  client [ ^surf client ]
  x [ ^x ]
  y [ ^y ]
  parent [ ^nil ]
  isMapped [ ^mapped ]
  isGrabbed [ ^false ]
  view [ ^view ]
  moveToX: ax y: ay [
    x := ax. y := ay.
    view isNil ifTrue: [^self].
    server damage: view bounds.
    view moveToX: ax y: ay.
    server damage: view bounds
  ]
  committed: aSurface [
    (aSurface hasContent and: [mapped not]) ifTrue: [mapped := true. view := WlView surface: surf x: x y: y. ^server shell mapPopup: self].
    (aSurface hasContent not and: [mapped]) ifTrue: [^self unmap].
    mapped ifTrue: [server damage: view bounds]
  ]
  unmap [ mapped ifTrue: [mapped := false. server shell unmapPopup: self. view := nil] ]
  dismiss [ ]
  withdraw [ self unmap. surf role == self ifTrue: [surf role: nil] ]
  surfaceDestroyed [ self unmap. xwm surfaceGone: self ]
  printOn: aStream [ aStream nextPutAll: 'WlXPopup('; print: xwindow; nextPut: $) ]
]

"The X window manager of Xwayland: the X11 manager without frames of its own"
WindowManager subclass: WlXwm [
  | server xwayland actions actionLock pending shown overrides surfaceIdAtom acceptsSent |
  WlXwm class >> on: aConnection server: aServer xwayland: anXwayland [ ^(self on: aConnection) setServer: aServer xwayland: anXwayland ]
  "pending surface ids kept for windows not shown yet, and for how long (ms): an id that names no
   surface of Xwayland soon is dropped, so that it never pairs with a surface made later"
  WlXwm class >> maxPending [ ^256 ]
  WlXwm class >> pendingMs [ ^1000 ]
  setServer: aServer xwayland: anXwayland [
    server := aServer. xwayland := anXwayland.
    actions := OrderedCollection new. actionLock := Semaphore forMutualExclusion.
    pending := Dictionary new. shown := Dictionary new. overrides := Dictionary new.
    acceptsSent := false.
    confirmKill := [:c | true]
  ]
  "tests: the simulated X server can only deliver WL_SURFACE_ID with SendEvent"
  acceptSentSurfaceIds [ acceptsSent := true ]
  acceptSentSurfaceIds: aBool [ acceptsSent := aBool ]
  "the WlXWindow or WlXPopup of each X window shown"
  shown [ ^shown ]
  pending [ ^pending ]
  start [
    self takeScreen: false.
    surfaceIdAtom := conn internAtom: 'WL_SURFACE_ID'.
    self redirectSubwindows.
    ^self startLoop
  ]
  "rootless Xwayland makes a wl_surface only for the windows redirected by hand: the top-level
   windows are, as other X window managers of Wayland compositors do (Composite extension:
   QueryVersion 0.4, then RedirectSubwindows of the root, manual)"
  redirectSubwindows [
    | e |
    e := [conn queryExtension: 'Composite'] on: X11Error do: [:x | x return: nil].
    (e isNil or: [e first not]) ifTrue: [^self note: 'no Composite extension: Xwayland would show no window'].
    (conn request: (e at: 2) data: 0 with: [:w | w u32: 0; u32: 4] decoder: [:r | r]) value.
    conn request: (e at: 2) data: 2 with: [:w | w u32: root; u8: 1; zeros: 3]
  ]
  "no shortcuts grabbed on the X side (the compositor has its own), no tiling layout of a previous manager"
  grabKeys [ ]
  readLayout [ ^nil ]
  restoreTiles: spec [ ]
  retile [ ]
  untile: c [ ]
  isTiled: c [ ^false ]
  stop [
    running ifFalse: [^self].
    running := false.
    conn close
  ]
  "--- the loop: X events, then what the compositor asked, then surfaces to pair"
  loop [
    | ev |
    [running and: [conn isClosed not]] whileTrue: [
      ev := self nextEventTimeoutMs: 20.
      ev isNil ifTrue: [self flushRepaints] ifFalse: [self dispatch: ev].
      self runActions.
      self guard: [self pairPending] about: self].
    running := false
  ]
  "handle every queued event and action (tests)"
  processEvents [ | n | n := super processEvents. self runActions. self pairPending. ^n ]
  queue: aBlock [ actionLock critical: [actions size < 4096 ifTrue: [actions add: aBlock]] ]
  runActions [
    | todo |
    todo := actionLock critical: [ | a | a := actions. actions := OrderedCollection new. a].
    todo do: [:b | self guard: b about: self]
  ]
  handle: ev [
    | t |
    (ev at: #time) ifNotNil: [:tm | tm > 0 ifTrue: [lastTime := tm]].
    t := ev type.
    t == #MapRequest ifTrue: [^self mapRequest: ev window].
    t == #MapNotify ifTrue: [^self mapNotify: ev].
    t == #ConfigureRequest ifTrue: [^self configureRequest: ev].
    t == #ConfigureNotify ifTrue: [^self configureNotify: ev].
    t == #UnmapNotify ifTrue: [^self withdrawn: ev window].
    t == #DestroyNotify ifTrue: [^self withdrawn: ev window].
    t == #PropertyNotify ifTrue: [^self propertyNotify: ev].
    t == #ClientMessage ifTrue: [^self clientMessage: ev].
    t == #Error ifTrue: [^self asyncError: (X11ProtocolError fromEvent: ev)].
    ^self
  ]
  "--- managing without frames"
  manage: w [
    | c |
    (clients includesKey: w) ifTrue: [^clients at: w].
    (self admits: w) ifFalse: [^nil].
    c := self readClient: w.
    c isNil ifTrue: [^nil].
    self readNetProperties: c.
    clients at: w put: c.
    clientsInOrder add: c.
    conn changeWindow: w attributes: {#eventMask -> (X11Values eventMask: #(#propertyChange #structureNotify))}.
    conn mapWindow: w.
    self setState: 1 of: c.
    self clientListChanged.
    ^c
  ]
  "an override-redirect window mapped by its client: shown where it is"
  mapNotify: ev [
    | w g |
    w := ev window.
    ((ev at: #overrideRedirect) == true and: [(self isOwn: w) not]) ifFalse: [^self].
    overrides size >= self class maxClients ifTrue: [^self].
    g := [conn getGeometry: w] on: X11ProtocolError do: [:e | e return: nil].
    g isNil ifFalse: [overrides at: w put: {g at: 2. g at: 3}]
  ]
  configureNotify: ev [
    | p |
    (overrides includesKey: ev window) ifFalse: [^self].
    overrides at: ev window put: {ev x. ev y}.
    p := shown at: ev window ifAbsent: [nil].
    p isNil ifFalse: [server lock critical: [p moveToX: ev x y: ev y]]
  ]
  "a managed window keeps the position the compositor gives it; its size is as asked"
  configureRequest: ev [
    | c mask vals |
    (self isOwn: ev window) ifTrue: [^self].
    c := clients at: ev window ifAbsent: [nil].
    c isNil ifTrue: [^self passConfigure: ev].
    (self spend: c) ifFalse: [^self].
    mask := ev at: #valueMask.
    vals := OrderedCollection new.
    (mask bitAnd: 4) ~= 0 ifTrue: [vals add: #width -> (ev width max: 1)].
    (mask bitAnd: 8) ~= 0 ifTrue: [vals add: #height -> (ev height max: 1)].
    vals isEmpty
      ifTrue: [self sendConfigureNotify: c]
      ifFalse: [conn configure: c window values: vals]
  ]
  "ICCCM 4.1.5: the window told where it is when nothing moved"
  sendConfigureNotify: c [
    | g |
    g := [conn getGeometry: c window] on: X11ProtocolError do: [:e | ^self].
    conn sendEvent: (X11Event type: #ConfigureNotify fields: {#event -> c window. #window -> c window. #aboveSibling -> 0.
      #x -> (g at: 2). #y -> (g at: 3). #width -> (g at: 4). #height -> (g at: 5). #borderWidth -> 0. #overrideRedirect -> false})
      to: c window mask: (X11Values eventMask: #(#structureNotify)) propagate: false
  ]
  "unmapped or destroyed: the window goes from the compositor"
  withdrawn: w [
    | c s |
    pending removeKey: w ifAbsent: [nil].
    overrides removeKey: w ifAbsent: [nil].
    s := shown removeKey: w ifAbsent: [nil].
    s isNil ifFalse: [server lock critical: [s withdraw]].
    c := clients removeKey: w ifAbsent: [nil].
    c isNil ifFalse: [self forget: c. focused == c ifTrue: [focused := nil]]
  ]
  propertyNotify: ev [
    | c a s |
    c := clients at: ev window ifAbsent: [nil].
    c isNil ifTrue: [^self].
    a := ev atom.
    (a = 39 or: [a = (self atom: '_NET_WM_NAME')]) ifTrue: [^self repaint: #title of: c].
    super propertyNotify: ev
  ]
  "the title read (coalesced, WindowManager>>flushRepaints) goes to the compositor's window"
  showTitle: c [
    | s |
    s := shown at: c window ifAbsent: [nil].
    s isNil ifFalse: [server lock critical: [s title: c title]]
  ]
  readIcon: p of: c [ ]
  clientMessage: ev [
    | id |
    (ev at: #messageType) = surfaceIdAtom ifFalse: [^self].
    (ev isSent and: [acceptsSent not]) ifTrue: [^self note: 'WL_SURFACE_ID sent by a client: ignored'].
    id := ev data32 first.
    pending size >= self class maxPending ifTrue: [pending removeKey: pending keys asArray first].
    pending at: ev window put: {id. Delay millisecondClock}
  ]
  "--- pairing X windows with the surfaces of Xwayland"
  pairPending [
    pending isEmpty ifTrue: [^self].
    pending keys asArray do: [:w | | id c o |
      id := (pending at: w) first.
      Delay millisecondClock - ((pending at: w) at: 2) > self class pendingMs ifTrue: [
        pending removeKey: w.
        self note: 'WL_SURFACE_ID ' , id printString , ' names no surface of Xwayland: dropped'].
      c := clients at: w ifAbsent: [nil].
      o := overrides at: w ifAbsent: [nil].
      ((pending includesKey: w) and: [c notNil or: [o notNil]]) ifTrue: [
        server lock critical: [ | s |
          s := xwayland surfaceWithId: id.
          s isNil ifFalse: [
            pending removeKey: w.
            s role notNil | s view notNil
              ifTrue: [self note: 'WL_SURFACE_ID ' , id printString , ': the surface already has a role']
              ifFalse: [self show: s for: w client: c at: o]]]]]
  ]
  show: s for: w client: c at: o [
    | k |
    k := c notNil
      ifTrue: [WlXWindow server: server xwm: self client: c surface: s]
      ifFalse: [WlXPopup server: server xwm: self window: w surface: s x: o first y: (o at: 2)].
    s role: k.
    shown at: w put: k.
    s hasContent ifTrue: [k committed: s]
  ]
  surfaceGone: k [ shown keysAndValuesDo: [:w :v | v == k ifTrue: [^shown removeKey: w]] ]
  "--- asked by the compositor (under its lock): queued to the manager's process"
  window: k moveToX: ax y: ay [ | w | w := k xwindow. self queue: [conn configure: w values: {#x -> (ax bitAnd: 16rFFFFFFFF). #y -> (ay bitAnd: 16rFFFFFFFF)}] ]
  window: k resize: aSize [ | w | w := k xwindow. self queue: [conn configure: w values: {#width -> aSize first. #height -> (aSize at: 2)}] ]
  focusWindow: k [
    | c |
    c := k xclient.
    self queue: [
      (clients at: c window ifAbsent: [nil]) == c ifTrue: [
        focused := c.
        "CurrentTime: the focus comes from the compositor, whose clock is not the X server's"
        c acceptsInput ifTrue: [conn setInputFocus: c window revertTo: 1 time: 0].
        (c protocols includes: (self atom: 'WM_TAKE_FOCUS')) ifTrue: [
          conn sendClientMessage: (self atom: 'WM_PROTOCOLS') to: c window data: {self atom: 'WM_TAKE_FOCUS'. 0}].
        conn raise: c window.
        self activeChanged]]
  ]
  closeWindow: k [ | c | c := k xclient. self queue: [(clients at: c window ifAbsent: [nil]) == c ifTrue: [self close: c]] ]
]

"Xwayland started by the compositor, on a socket of its own"
Object subclass: WlXwayland [
  | server path listener acceptProcess clients display job xwm |
  WlXwayland class >> server: aServer [ ^self basicNew setServer: aServer ]
  "Xwayland connections at once (it makes one; a few for its restarts)"
  WlXwayland class >> maxClients [ ^4 ]
  "a display number without a socket or a lock in /tmp (nil: none free)"
  WlXwayland class >> freeDisplay [
    1 to: 63 do: [:n | ((Fs exists: '/tmp/.X11-unix/X' , n printString) or: [Fs exists: '/tmp/.X' , n printString , '-lock']) ifFalse: [^n]].
    ^nil
  ]
  setServer: aServer [ server := aServer. path := aServer path , '-xwayland'. clients := OrderedCollection new ]
  path [ ^path ]
  display [ ^display isNil ifTrue: [nil] ifFalse: [':' , display printString] ]
  xwm [ ^xwm ]
  "the Wayland clients of Xwayland"
  clients [ ^clients ]
  isXwayland: aClient [ ^clients includes: aClient ]
  "a surface of Xwayland by its id (nil: none, or not a surface)"
  surfaceWithId: anId [
    clients do: [:c | (c at: anId kind: WlSurfaceRes) ifNotNil: [:s | ^s]].
    ^nil
  ]
  "the socket Xwayland connects to"
  listen [
    listener := ServerSocket listenOnUnix: path.
    acceptProcess := [self acceptLoop] forkAt: Processor activePriority
  ]
  acceptLoop [
    | s |
    [(s := listener accept) notNil] whileTrue: [
      clients size >= WlXwayland maxClients
        ifTrue: [server note: 'refused an Xwayland connection: too many'. s close]
        ifFalse: [ | c | c := WlClient server: server socket: s. server lock critical: [server clients add: c. clients add: c]. c start]]
  ]
  "the manager on an X connection (tests give the simulated server's)"
  manage: anX11Connection [
    xwm := WlXwm on: anX11Connection server: server xwayland: self.
    xwm start.
    ^xwm
  ]
  "Xwayland :N -rootless, then the manager once its socket is there"
  start [
    | sock t0 |
    display := WlXwayland freeDisplay.
    display isNil ifTrue: [^WaylandError new signal: 'xwayland: no free X display'].
    self listen.
    job := Job launch: {'env'. 'WAYLAND_DISPLAY=' , path. 'Xwayland'. self display. '-rootless'. '-nolisten'. 'tcp'} options: 'merge'.
    job closeInput.
    sock := '/tmp/.X11-unix/X' , display printString.
    t0 := Delay millisecondClock.
    [(Fs exists: sock) not and: [Delay millisecondClock - t0 < 10000]] whileTrue: [(Delay forMilliseconds: 50) wait].
    (Fs exists: sock) ifFalse: [self stop. ^WaylandError new signal: 'xwayland: Xwayland did not start'].
    ^self manage: (X11Connection openUnix: sock)
  ]
  "what Xwayland printed (its last 4 KB)"
  output [ | o | job isNil ifTrue: [^'']. o := job output. ^o size > 4096 ifTrue: [o copyFrom: o size - 4095 to: o size] ifFalse: [o] ]
  stop [
    xwm isNil ifFalse: [xwm stop].
    job isNil ifFalse: [job kill].
    listener isNil ifFalse: [listener close. listener := nil]
  ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Delay Dictionary Fs Job Object OrderedCollection Processor Rect Semaphore ServerSocket WaylandError WindowManager WlClient WlSurfaceRes WlView WlWindow X11Connection X11Error X11Event X11ProtocolError X11Values"
