"A window manager in Smalltalk for native X applications (epic #560, step 3; docs/wm.md): it becomes
 the manager of a screen (ICCCM 2.8: selection WM_S<n>, SubstructureRedirect on the root), frames
 every top-level window, and follows the ICCCM client conventions.

   wm := WindowManager on: (X11Connection open).
   wm start.                          takes the screen, adopts the mapped windows, runs in its own process
   wm startReplacing.                 asks the current manager to leave first (--replace)
   wm stop.                           clean exit: every client goes back to the root where it was

 One process (priority 5) reads the connection's events; it never waits on a client, only on server
 round trips (with the connection's timeout). An error while handling one event (a window that
 vanished, a malformed property) is caught there and affects only that client. The connection's
 save-set keeps the clients alive if the manager dies. Frames are painted by WmFrame
 (95-wmframe.st) in the Monolithe theme."

"Something the manager cannot do: another manager runs, the screen's visual is not supported"
X11Error subclass: WmError [ ]

"One managed top-level window: the client window, its frame, geometry and ICCCM hints"
Object subclass: WmClient [
  | window frame x y width height borderWidth title wmClass hints sizeHints transientFor protocols state ignoreUnmaps grabbed
    decor restore pointerPart layer windowType netStates strut pid machine userTime icon undecorated pingTime unresponsive
    desk floatGeometry tileRect budgetStart budgetUsed overBudget |
  WmClient class >> window: w [ ^self basicNew setWindow: w ]
  setWindow: w [ window := w. ignoreUnmaps := 0. state := 0. protocols := #(). title := ''. wmClass := #(). grabbed := false. layer := #normal.
    windowType := #normal. netStates := Set new. undecorated := false. unresponsive := false ]
  window [ ^window ]
  frame [ ^frame ]
  frame: f [ frame := f ]
  "the WmFrame that paints the frame"
  decor [ ^decor ]
  decor: aWmFrame [ decor := aWmFrame ]
  "frame geometry {x. y. width. height} before zooming (nil: not zoomed)"
  restore [ ^restore ]
  restore: anArray [ restore := anArray ]
  "the part of the frame under the pointer (cursor shape)"
  pointerPart [ ^pointerPart ]
  pointerPart: aSymbol [ pointerPart := aSymbol ]
  "frame position on the root and client size"
  x [ ^x ]
  y [ ^y ]
  width [ ^width ]
  height [ ^height ]
  x: ax y: ay [ x := ax. y := ay ]
  width: w height: h [ width := w. height := h ]
  borderWidth [ ^borderWidth ]
  borderWidth: b [ borderWidth := b ]
  title [ ^title ]
  title: aString [ title := aString ]
  wmClass [ ^wmClass ]
  wmClass: a [ wmClass := a ]
  hints [ ^hints ]
  hints: h [ hints := h ]
  sizeHints [ ^sizeHints ifNil: [X11SizeHints none] ]
  sizeHints: h [ sizeHints := h ]
  transientFor [ ^transientFor ]
  transientFor: w [ transientFor := w ]
  protocols [ ^protocols ]
  protocols: a [ protocols := a ]
  "ICCCM WM_STATE: 0 withdrawn, 1 normal, 3 iconic"
  state [ ^state ]
  state: n [ state := n ]
  isIconic [ ^state = 3 ]
  "UnmapNotify events caused by the manager itself (reparenting, iconifying), to ignore"
  ignoreUnmaps [ ^ignoreUnmaps ]
  expectUnmap [ ignoreUnmaps := ignoreUnmaps + 1 ]
  takeUnmap [ ignoreUnmaps > 0 ifTrue: [ignoreUnmaps := ignoreUnmaps - 1. ^true]. ^false ]
  "the passive button grab that turns a click into focus"
  grabbed [ ^grabbed ]
  grabbed: aBool [ grabbed := aBool ]
  "stacking layer: #below, #normal or #above (a frame never goes above one of a higher layer)"
  layer [ ^layer ]
  layer: aSymbol [ layer := aSymbol ]
  "a fullscreen window goes above every layer (and the docks)"
  layerRank [ (netStates includes: #fullscreen) ifTrue: [^3]. layer == #below ifTrue: [^0]. layer == #above ifTrue: [^2]. ^1 ]
  "the input hint (ICCCM 4.1.7; absent: true)"
  acceptsInput [ ^hints isNil or: [hints input] ]
  "requests counted against the window's budget (WindowManager>>spend:)"
  budgetStart [ ^budgetStart ]
  budgetUsed [ ^budgetUsed ifNil: [0] ]
  budgetStart: ms used: n [ budgetStart := ms. budgetUsed := n ]
  isOverBudget [ ^overBudget == true ]
  overBudget: aBool [ overBudget := aBool ]
  printOn: aStream [ aStream nextPutAll: 'WmClient('; print: window; space; print: title; nextPut: $) ]
]

Object subclass: WindowManager [
  | conn screen root clients frames focused process running atoms owner selection log cascade
    lastTime style gc cursors confirmKill replaced deferred pressedBox drag keyBindings stacking
    popup raiseOnClick lastClick focusOrder bareStyle docks workarea clientsInOrder workspaces currentDesk
    pendingRepaints sinceFlush refusedOwners |
  WindowManager class >> on: aConnection [ ^self basicNew setConnection: aConnection ]
  "atoms the manager uses, interned at start in one pipelined round trip"
  WindowManager class >> atomNames [
    ^#('MANAGER' 'WM_PROTOCOLS' 'WM_DELETE_WINDOW' 'WM_TAKE_FOCUS' 'WM_STATE' 'WM_CHANGE_STATE' 'UTF8_STRING' '_NET_WM_NAME' '_ST_WM_LAYOUT') , self netAtomNames
  ]
  "longest property value read (titles, hints): a client cannot make the manager read more"
  WindowManager class >> maxPropertyBytes [ ^4096 ]
  "--- limits against hostile clients (docs/wm.md, threat model)"
  "managed windows in all, and per X client (windows sharing a resource-id base)"
  WindowManager class >> maxClients [ ^512 ]
  WindowManager class >> maxWindowsPerOwner [ ^64 ]
  WindowManager class >> maxDocks [ ^16 ]
  "client messages and configure requests a window may send in a second; beyond, ignored"
  WindowManager class >> messageBudget [ ^200 ]
  "a frame is never placed further than this from the origin (X coordinates are 16-bit)"
  WindowManager class >> maxPosition [ ^16000 ]
  "events handled before pending title and icon changes are read anyway (a flood of them)"
  WindowManager class >> repaintEvery [ ^64 ]
  setConnection: c [
    conn := c. screen := c screen. root := c root.
    clients := Dictionary new. frames := Dictionary new.
    running := false. log := OrderedCollection new. cascade := 0. lastTime := 0.
    style := WmFrameStyle default. cursors := Dictionary new. stacking := OrderedCollection new.
    confirmKill := [:client | false]. replaced := false.
    raiseOnClick := true. focusOrder := OrderedCollection new.
    bareStyle := WmBareStyle theme: style theme. docks := Dictionary new. clientsInOrder := OrderedCollection new.
    workarea := Rect x: 0 y: 0 width: screen width height: screen height.
    workspaces := WmWorkspace defaults. currentDesk := 0.
    pendingRepaints := OrderedCollection new. sinceFlush := 0. refusedOwners := Set new
  ]
  connection [ ^conn ]
  root [ ^root ]
  "managed clients, by client window"
  clients [ ^clients ]
  clientOf: aWindow [ ^clients at: aWindow ifAbsent: [frames at: aWindow ifAbsent: [nil]] ]
  focused [ ^focused ]
  isRunning [ ^running ]
  "what went wrong, per event (texts)"
  log [ ^log ]
  "client offsets in its frame (from the frame style)"
  frameTop [ ^style top ]
  frameBorder [ ^style left ]
  frameBottom [ ^style bottom ]
  style [ ^style ]
  "another theme or scale: every frame is laid out and painted again"
  style: aWmFrameStyle [
    style := aWmFrameStyle.
    bareStyle := WmBareStyle theme: style theme.
    clients do: [:c |
      c decor style: (self styleOf: c).
      self guard: [self layout: c. self show: c rect: (c decor width: ((self styleOf: c) frameWidthFor: c width) height: ((self styleOf: c) frameHeightFor: c height))] about: c]
  ]
  "a pointer shape of the core cursor font, by the desktop's name (#arrow #move #resize…)"
  cursor: aName [ ^cursors at: aName ifAbsent: [cursors at: aName put: (conn createGlyphCursor: (WmFrameStyle glyphOf: aName))] ]
  "asked before KillClient of a client without WM_DELETE_WINDOW (a block of the client; false: keep it)"
  confirmKill: aBlock [ confirmKill := aBlock ]
  atom: aName [ ^atoms at: aName ]
  note: aString [ log add: aString. log size > 200 ifTrue: [log removeFirst] ]

  "--- taking the screen (ICCCM 2.8)"
  start [ self takeScreen: false. ^self startLoop ]
  startReplacing [ self takeScreen: true. ^self startLoop ]
  startLoop [
    process := [self loop] newProcess.
    process name: 'window manager'.
    process priority: 5.
    process resume
  ]
  screenNumber [ ^(conn setup screens indexOf: screen) - 1 ]
  "take the screen without starting the event process (tests drive processEvents)"
  takeScreen: replace [
    | names ids sel current layout |
    (conn setup supportsFormPixels: screen) ifFalse: [
      ^WmError new signal: 'wm: the screen is not TrueColor depth 24 with 32-bit pixels (visual ' , screen rootVisual printString , ')'].
    names := WindowManager atomNames , {'WM_S' , self screenNumber printString}.
    ids := conn internAtoms: names.
    atoms := Dictionary new.
    names with: ids do: [:n :i | atoms at: n put: i].
    selection := ids last.
    owner := conn createWindowIn: root x: -100 y: -100 width: 1 height: 1 border: 0 class: 2 depth: 0 visual: 0
      attributes: {#overrideRedirect -> 1. #eventMask -> (X11Values eventMask: #(#propertyChange #structureNotify))}.
    current := conn getSelectionOwner: selection.
    (current ~= 0 and: [replace not]) ifTrue: [
      conn destroyWindow: owner.
      ^WmError new signal: 'wm: another window manager owns WM_S' , self screenNumber printString , ' (use --replace)'].
    current ~= 0 ifTrue: [conn changeWindow: current attributes: {#eventMask -> (X11Values eventMask: #(#structureNotify))}].
    lastTime := self serverTime.
    conn setSelectionOwner: owner selection: selection time: lastTime.
    (conn getSelectionOwner: selection) = owner ifFalse: [^WmError new signal: 'wm: could not own the manager selection'].
    current ~= 0 ifTrue: [self waitForDestroyOf: current].
    conn sendClientMessage: (self atom: 'MANAGER') to: root data: {lastTime. selection. owner. 0. 0} mask: (X11Values eventMask: #(#structureNotify)).
    conn changeWindow: root attributes: {#eventMask -> (X11Values eventMask: #(#substructureRedirect #substructureNotify #propertyChange #buttonPress))}.
    conn sync.
    (conn pendingEvents > 0 and: [self accessRefused]) ifTrue: [
      conn setSelectionOwner: 0 selection: selection time: lastTime.
      conn destroyWindow: owner.
      ^WmError new signal: 'wm: another window manager is running (SubstructureRedirect is taken)'].
    gc := conn createGC: root values: #().
    running := true.
    "the workspaces of the last manager first (before they are announced), then the windows, then
     its tiling"
    layout := self readLayout.
    self announceEwmh.
    self grabKeys.
    self adoptExisting.
    self restoreTiles: layout
  ]
  "a server timestamp: a zero-length append on our window comes back as PropertyNotify (ICCCM 2.1)"
  serverTime [
    | ev kept |
    conn changeProperty: owner atom: (self atom: 'WM_STATE') type: 31 format: 8 data: '' mode: 2.
    kept := OrderedCollection new.
    [(ev := conn nextEventTimeoutMs: X11Connection defaultTimeoutMs) notNil and: [(ev type == #PropertyNotify and: [ev window = owner]) not]]
      whileTrue: [kept add: ev].
    "events read while waiting are handled later, in order"
    kept do: [:e | self defer: e].
    ^ev isNil ifTrue: [0] ifFalse: [ev time]
  ]
  defer: anEvent [ (deferred ifNil: [deferred := OrderedCollection new]) add: anEvent ]
  "a BadAccess among the queued errors: SubstructureRedirect belongs to another client"
  accessRefused [
    | refused e |
    refused := false.
    [(e := conn pollEvent) notNil] whileTrue: [
      (e isError and: [(e at: #errorCode) = 10]) ifTrue: [refused := true] ifFalse: [self defer: e]].
    ^refused
  ]
  waitForDestroyOf: aWindow [
    | ev end |
    end := Delay millisecondClock + 3000.
    [Delay millisecondClock < end] whileTrue: [
      ev := conn nextEventTimeoutMs: (end - Delay millisecondClock max: 1).
      ev isNil ifTrue: [^self].
      (ev type == #DestroyNotify and: [ev window = aWindow]) ifTrue: [^self].
      self defer: ev]
  ]
  "the windows already mapped (or iconic) when the manager starts"
  adoptExisting [
    | kids attrs |
    kids := ((conn queryTree: root) children) reject: [:w | w = owner].
    attrs := kids collect: [:w | conn getWindowAttributesAsync: w].
    kids with: attrs do: [:w :p | | a |
      a := [p value] on: X11Error do: [:e | e return: nil].
      (a notNil and: [(a at: 2) not and: [a first = 2 or: [(self wmStateOf: w) = 3]]])
        ifTrue: [self guard: [self manage: w] about: w]]
  ]
  wmStateOf: w [
    | p |
    p := [conn getProperty: w atom: (self atom: 'WM_STATE') type: 0 maxBytes: 8] on: X11Error do: [:e | e return: nil].
    (p isNil or: [p cardinals isEmpty]) ifTrue: [^0].
    ^p cardinals first
  ]

  "--- event loop"
  "events as they come; at least once a second, the pings that went unanswered"
  loop [
    | ev |
    [running and: [conn isClosed not]] whileTrue: [
      ev := self nextEventTimeoutMs: (pendingRepaints isEmpty ifTrue: [1000] ifFalse: [0]).
      ev isNil ifTrue: [self flushRepaints. self guard: [self checkPings] about: self] ifFalse: [self dispatch: ev]].
    running := false
  ]
  nextEventTimeoutMs: ms [
    (deferred notNil and: [deferred notEmpty]) ifTrue: [^deferred removeFirst].
    ^conn nextEventTimeoutMs: ms
  ]
  "handle every queued event until none is left after a round trip (tests drive the manager so)"
  processEvents [
    | ev n |
    n := 0.
    [conn isClosed not and: [conn sync. (deferred notNil and: [deferred notEmpty]) or: [conn pendingEvents > 0]]] whileTrue: [
      [(ev := (deferred notNil and: [deferred notEmpty]) ifTrue: [deferred removeFirst] ifFalse: [conn pollEvent]) notNil]
        whileTrue: [self dispatch: ev. n := n + 1].
      self flushRepaints].
    ^n
  ]
  "one event, errors kept to the event"
  dispatch: ev [
    self guard: [self handle: ev] about: ev.
    pendingRepaints isEmpty ifFalse: [
      sinceFlush := sinceFlush + 1.
      sinceFlush >= self class repaintEvery ifTrue: [self flushRepaints]]
  ]
  "--- hostile clients: coalesced repaints, budgets, admission"
  "a title or icon change is read when the queue is empty (or every repaintEvery events): a client
   that changes its title a thousand times costs one read and one paint"
  repaint: what of: c [
    (pendingRepaints anySatisfy: [:p | p first == c and: [(p at: 2) == what]]) ifTrue: [^self].
    pendingRepaints add: {c. what}
  ]
  flushRepaints [
    | l |
    sinceFlush := 0.
    pendingRepaints isEmpty ifTrue: [^self].
    l := pendingRepaints. pendingRepaints := OrderedCollection new.
    l do: [:p | | c |
      c := p first.
      (clients at: c window ifAbsent: [nil]) == c ifTrue: [
        self guard: [(p at: 2) == #title
          ifTrue: [self readTitle: c]
          ifFalse: [self readIcon: (conn getProperty: c window atom: (self atom: '_NET_WM_ICON') type: 6 maxBytes: WindowManager maxIconBytes) of: c]]
          about: c]]
  ]
  "one more request of c in this second: false when it is over its budget (noted once a second)"
  spend: c [
    | now |
    now := self clockMs.
    (c budgetStart isNil or: [now - c budgetStart >= 1000 or: [now < c budgetStart]]) ifTrue: [c budgetStart: now used: 0. c overBudget: false].
    c budgetStart: c budgetStart used: c budgetUsed + 1.
    c budgetUsed <= self class messageBudget ifTrue: [^true].
    c isOverBudget ifFalse: [
      c overBudget: true.
      self note: 'over budget: requests of ' , c window printString , ' ignored for a second'].
    ^false
  ]
  "the clock of the budgets (ms)"
  clockMs [ ^Delay millisecondClock ]
  "the X client of a resource (its resource-id base)"
  ownerOf: anId [ ^anId - (anId bitAnd: conn setup resourceMask) ]
  "a window the manager created"
  isOwn: w [ ^(self ownerOf: w) = conn setup resourceBase ]
  "may w be managed? not beyond maxClients in all nor maxWindowsPerOwner for its X client; a
   refused window stays unmapped (noted once per X client)"
  admits: w [
    | owner n why |
    owner := self ownerOf: w.
    clients size >= self class maxClients
      ifTrue: [why := 'too many windows']
      ifFalse: [
        n := 0.
        clients keysDo: [:k | (self ownerOf: k) = owner ifTrue: [n := n + 1]].
        n >= self class maxWindowsPerOwner ifTrue: [why := 'too many windows of one client']].
    why isNil ifTrue: [^true].
    (refusedOwners includes: owner) ifFalse: [
      refusedOwners size >= 256 ifTrue: [refusedOwners := Set new].
      refusedOwners add: owner.
      self note: why , ': ' , w printString , ' not mapped'].
    ^false
  ]
  guard: aBlock about: anObject [
    ^aBlock on: Error do: [:e |
      self note: (e class name , ': ' , (e messageText ifNil: ['']) , ' (' , anObject printString , ')').
      "a grab never outlives an error"
      self releaseDrag.
      self closePopup.
      e return: nil]
  ]
  handle: ev [
    | t |
    (ev at: #time) ifNotNil: [:tm | tm > 0 ifTrue: [lastTime := tm]].
    t := ev type.
    t == #MapRequest ifTrue: [^self mapRequest: ev window].
    t == #ConfigureRequest ifTrue: [^self configureRequest: ev].
    t == #UnmapNotify ifTrue: [^self unmapNotify: ev].
    t == #DestroyNotify ifTrue: [^self destroyNotify: ev window].
    t == #PropertyNotify ifTrue: [^self propertyNotify: ev].
    t == #ClientMessage ifTrue: [^self clientMessage: ev].
    t == #ButtonPress ifTrue: [^self buttonPress: ev].
    t == #ButtonRelease ifTrue: [
      popup notNil ifTrue: [^self popupRelease: ev].
      ^(drag notNil and: [drag isKeyboard not]) ifTrue: [self endDrag] ifFalse: [self buttonRelease: ev]].
    t == #MotionNotify ifTrue: [
      popup notNil ifTrue: [^self popupMotion: ev].
      ^(drag notNil and: [drag isKeyboard not]) ifTrue: [self dragMotion: ev] ifFalse: [self pointerMotion: ev]].
    t == #KeyPress ifTrue: [^self keyPress: ev].
    t == #KeyRelease ifTrue: [^self keyRelease: ev].
    t == #LeaveNotify ifTrue: [^self pointerLeft: ev].
    t == #Expose ifTrue: [^(popup notNil and: [ev window = popup window]) ifTrue: [self showPopup: popup] ifFalse: [self expose: ev]].
    t == #SelectionClear ifTrue: [^(ev at: #selection) = selection ifTrue: [replaced := true. self stop]].
    t == #MappingNotify ifTrue: [^self mappingChanged].
    t == #Error ifTrue: [^self asyncError: (X11ProtocolError fromEvent: ev)].
    ^self
  ]

  "the error of a request without a reply; one about a window that is gone (a client that destroyed
   its window while the manager was giving it back) is expected and dropped"
  asyncError: e [
    (#(3 8 9) includes: e code) & (self clientOf: e resource) isNil ifTrue: [^self].
    self note: e messageText
  ]

  "--- managing"
  mapRequest: w [
    | c |
    "the manager's own windows (frames, popups, the selection owner): another client asked to map
     one, which X allows; never managed"
    (self isOwn: w) ifTrue: [^self].
    c := clients at: w ifAbsent: [nil].
    c isNil ifTrue: [^self manage: w].
    c isIconic ifTrue: [self deiconify: c]
  ]
  "read what the manager needs of w in one pipelined round trip"
  readClient: w [
    | max g a name net cls h nh tr pr c |
    max := WindowManager maxPropertyBytes.
    g := conn getGeometryAsync: w.
    a := conn getWindowAttributesAsync: w.
    name := conn getPropertyAsync: w atom: 39 type: 0 maxBytes: max.
    net := conn getPropertyAsync: w atom: (self atom: '_NET_WM_NAME') type: (self atom: 'UTF8_STRING') maxBytes: max.
    cls := conn getPropertyAsync: w atom: 67 type: 31 maxBytes: 512.
    h := conn getPropertyAsync: w atom: 35 type: 35 maxBytes: 64.
    nh := conn getPropertyAsync: w atom: 40 type: 41 maxBytes: 128.
    tr := conn getPropertyAsync: w atom: 68 type: 33 maxBytes: 4.
    pr := conn getPropertyAsync: w atom: (self atom: 'WM_PROTOCOLS') type: 4 maxBytes: 256.
    c := WmClient window: w.
    "a window destroyed before its MapRequest is handled: nothing to manage, nothing to note"
    g := [g value] on: X11ProtocolError do: [:e | (#(3 9) includes: e code) ifTrue: [^nil]. e pass].
    a := [a value] on: X11ProtocolError do: [:e | (#(3 9) includes: e code) ifTrue: [^nil]. e pass].
    (a at: 2) ifTrue: [^nil].
    c width: (g at: 4) height: (g at: 5).
    c x: (g at: 2) y: (g at: 3).
    c borderWidth: (g at: 6).
    c title: (self titleFrom: net value or: name value).
    c wmClass: cls value strings.
    c hints: (X11WmHints fromProperty: h value).
    c sizeHints: (X11SizeHints fromProperty: nh value).
    c transientFor: (tr value cardinals ifEmpty: [nil] ifNotEmpty: [:l | l first]).
    c protocols: pr value cardinals.
    ^c
  ]
  titleFrom: netName or: wmName [
    netName isNone ifFalse: [^netName textWithUtf8: (self atom: 'UTF8_STRING')].
    ^wmName textWithUtf8: (self atom: 'UTF8_STRING')
  ]
  "frame a top-level window: save-set, frame window, reparent, map, WM_STATE"
  manage: w [
    | c size fw fh pos initial |
    (clients includesKey: w) ifTrue: [^clients at: w].
    (docks includesKey: w) ifTrue: [^conn mapWindow: w].
    (self admits: w) ifFalse: [^nil].
    c := self readClient: w.
    c isNil ifTrue: [^nil].
    self readNetProperties: c.
    c isDock ifTrue: [^self manageDock: c].
    size := self constrain: c width: c width height: c height.
    c width: size first height: (size at: 2).
    fw := (self styleOf: c) frameWidthFor: c width. fh := (self styleOf: c) frameHeightFor: c height.
    pos := self placeFor: c frameWidth: fw height: fh.
    c x: pos first y: (pos at: 2).
    c frame: (conn createWindowIn: root x: c x y: c y width: fw height: fh border: 0
      attributes: {#backgroundPixel -> style desk.
        #eventMask -> (X11Values eventMask: #(#buttonPress #buttonRelease #leaveWindow #pointerMotion #exposure #substructureNotify #substructureRedirect)).
        #cursor -> (self cursor: #arrow)}).
    c decor: (WmFrame style: (self styleOf: c) window: c frame).
    c decor title: (self shownTitleOf: c).
    c decor width: fw height: fh.
    clients at: w put: c.
    frames at: c frame put: c.
    self raise: c.
    "its structure changes come through the frame (SubstructureNotify), once"
    conn changeWindow: w attributes: {#eventMask -> (X11Values eventMask: #(#propertyChange))}.
    conn changeSaveSet: w mode: 0.
    conn configure: w values: {#borderWidth -> 0}.
    initial := c hints isNil ifTrue: [1] ifFalse: [c hints initialState].
    "a mapped window is unmapped by the reparenting: that UnmapNotify is ours"
    (self isMapped: w) ifTrue: [c expectUnmap].
    conn reparent: w to: c frame x: (self styleOf: c) left y: (self styleOf: c) top.
    conn configure: w values: {#width -> c width. #height -> c height}.
    c decor hasPixels ifTrue: [self show: c rect: c decor bounds].
    self grabClick: c.
    initial = 3
      ifTrue: [self setState: 3 of: c]
      ifFalse: [
        conn mapWindow: w.
        conn mapWindow: c frame.
        self setState: 1 of: c.
        self sendConfigureNotify: c.
        (self focusesOnMap: c) ifTrue: [self focus: c] ifFalse: [self demandAttention: c]].
    self managed: c.
    ^c
  ]
  isMapped: w [ ^[(conn getWindowAttributes: w) first ~= 0] on: X11Error do: [:e | e return: false] ]
  "frame position: over its parent for a transient, where it asks (gravity) when it says so, else in cascade"
  placeFor: c frameWidth: fw height: fh [
    | p flags |
    c transientFor notNil ifTrue: [
      p := clients at: c transientFor ifAbsent: [nil].
      p notNil ifTrue: [^self keepOnScreen: {p x + ((((self styleOf: p) frameWidthFor: p width) - fw) // 2). p y + ((((self styleOf: p) frameHeightFor: p height) - fh) // 2)} width: fw height: fh]].
    "USPosition or PPosition"
    flags := c sizeHints has: 5.
    (flags or: [c x ~= 0 or: [c y ~= 0]]) ifTrue: [^self frameAt: c x y: c y client: c frameWidth: fw height: fh].
    cascade := cascade + 1 \\ 10.
    ^self keepOnScreen: (WmPolicy cascade: cascade in: self screenArea) width: fw height: fh
  ]
  "frame origin for a client that asks to be at (x, y) with its win_gravity (ICCCM 4.1.2.3)"
  frameAt: ax y: ay client: c frameWidth: fw height: fh [
    | g outerW outerH col row fx fy |
    g := c sizeHints gravity.
    outerW := c width + (2 * c borderWidth). outerH := c height + (2 * c borderWidth).
    g = 10 ifTrue: [^{ax + c borderWidth - (self styleOf: c) left. ay + c borderWidth - (self styleOf: c) top}].
    col := g - 1 \\ 3. row := g - 1 // 3.
    fx := col = 0 ifTrue: [ax] ifFalse: [col = 1 ifTrue: [ax + ((outerW - fw) // 2)] ifFalse: [ax + outerW - fw]].
    fy := row = 0 ifTrue: [ay] ifFalse: [row = 1 ifTrue: [ay + ((outerH - fh) // 2)] ifFalse: [ay + outerH - fh]].
    ^{fx. fy}
  ]
  "the inverse: where the client goes when the frame goes away, so that it is shown where it asked
   (a NorthWest window takes the frame's corner, a Static one stays where it is on the screen)"
  clientOriginOf: c [
    | g fw fh outerW outerH col row |
    g := c sizeHints gravity.
    g = 10 ifTrue: [^{c x + (self styleOf: c) left - c borderWidth. c y + (self styleOf: c) top - c borderWidth}].
    fw := (self styleOf: c) frameWidthFor: c width. fh := (self styleOf: c) frameHeightFor: c height.
    outerW := c width + (2 * c borderWidth). outerH := c height + (2 * c borderWidth).
    col := g - 1 \\ 3. row := g - 1 // 3.
    ^{col = 0 ifTrue: [c x] ifFalse: [col = 1 ifTrue: [c x - ((outerW - fw) // 2)] ifFalse: [c x - outerW + fw]].
      row = 0 ifTrue: [c y] ifFalse: [row = 1 ifTrue: [c y - ((outerH - fh) // 2)] ifFalse: [c y - outerH + fh]]}
  ]
  "the client back on the root, where it asked to be, with its border, out of the save-set"
  giveBack: c [
    | p |
    p := self clientOriginOf: c.
    conn reparent: c window to: root x: p first y: (p at: 2).
    c borderWidth > 0 ifTrue: [conn configure: c window values: {#borderWidth -> c borderWidth}].
    conn changeSaveSet: c window mode: 1
  ]
  keepOnScreen: p width: fw height: fh [ ^WmPolicy keepOnScreen: p width: fw in: self screenArea titleHeight: style top ]
  "the whole screen, where frames are kept and placed in cascade"
  screenArea [ ^Rect x: 0 y: 0 width: screen width height: screen height ]
  setState: n of: c [
    c state: n.
    conn changeProperty: c window atom: (self atom: 'WM_STATE') type: (self atom: 'WM_STATE') format: 32 data: {n. 0}
  ]
  "ICCCM 4.1.5: the client learns its position on the root"
  sendConfigureNotify: c [
    conn sendEvent: (X11Event type: #ConfigureNotify fields: {#event -> c window. #window -> c window. #aboveSibling -> 0.
      #x -> (c x + (self styleOf: c) left). #y -> (c y + (self styleOf: c) top). #width -> c width. #height -> c height. #borderWidth -> 0. #overrideRedirect -> false})
      to: c window mask: (X11Values eventMask: #(#structureNotify)) propagate: false
  ]
  "click to focus: a synchronous passive grab of button 1 on unfocused clients, replayed"
  grabClick: c [
    c grabbed ifTrue: [^self].
    conn grabButton: 1 modifiers: 16r8000 window: c window mask: (X11Values eventMask: #(#buttonPress)) pointerMode: 0 cursor: 0.
    c grabbed: true
  ]
  ungrabClick: c [
    c grabbed ifFalse: [^self].
    conn ungrabButton: 1 modifiers: 16r8000 window: c window.
    c grabbed: false
  ]
  "forget a client whose window is gone or withdrawn; reparent: put it back on the root"
  unmanage: c reparent: aBool [
    self forget: c.
    clients removeKey: c window ifAbsent: [nil].
    frames removeKey: c frame ifAbsent: [nil].
    focused == c ifTrue: [focused := nil].
    aBool ifTrue: [
      self guard: [
        self setState: 0 of: c.
        self giveBack: c] about: c].
    conn destroyWindow: c frame.
    conn freeId: c frame
  ]

  "what refers to a client that goes: its drag, its popup, its places in the stacking and focus orders"
  forget: c [
    (drag notNil and: [drag client == c]) ifTrue: [self releaseDrag].
    (popup notNil and: [popup client == c]) ifTrue: [self closePopup].
    (popup notNil and: [popup refersTo: c]) ifTrue: [self closePopup].
    stacking remove: c ifAbsent: [nil].
    focusOrder remove: c ifAbsent: [nil].
    clientsInOrder remove: c ifAbsent: [nil].
    "it goes: no geometry to give back, the others share its tile"
    c floatGeometry: nil.
    self untile: c.
    self retile.
    self clientListChanged
  ]

  "--- requests and notifications"
  configureRequest: ev [
    | c mask get w h size fw fh pos |
    (self isOwn: ev window) ifTrue: [^self].
    c := clients at: ev window ifAbsent: [nil].
    mask := ev at: #valueMask.
    c isNil ifTrue: [^self passConfigure: ev].
    "a tiled window keeps its tile"
    (self isTiled: c) ifTrue: [^self sendConfigureNotify: c].
    (self spend: c) ifFalse: [^self].
    get := [:bit :v :default | (mask bitAnd: bit) ~= 0 ifTrue: [v] ifFalse: [default]].
    w := get value: 4 value: ev width value: c width.
    h := get value: 8 value: ev height value: c height.
    size := self constrain: c width: w height: h.
    c width: size first height: (size at: 2).
    fw := (self styleOf: c) frameWidthFor: c width. fh := (self styleOf: c) frameHeightFor: c height.
    (mask bitAnd: 3) ~= 0 ifTrue: [
      pos := self frameAt: (get value: 1 value: ev x value: c x + (self styleOf: c) left) y: (get value: 2 value: ev y value: c y + (self styleOf: c) top)
        client: c frameWidth: fw height: fh.
      c x: pos first y: (pos at: 2)].
    self layout: c.
    self show: c rect: (c decor width: fw height: fh).
    (mask bitAnd: 64) ~= 0 ifTrue: [
      (ev at: #stackMode) = 0 ifTrue: [self raise: c].
      (ev at: #stackMode) = 1 ifTrue: [self lower: c]].
    self sendConfigureNotify: c
  ]
  "frame and client windows at the client's geometry"
  layout: c [
    | lim |
    lim := self class maxPosition.
    c x: ((c x max: lim negated) min: lim) y: ((c y max: lim negated) min: lim).
    conn configure: c frame values: {#x -> (c x bitAnd: 16rFFFFFFFF). #y -> (c y bitAnd: 16rFFFFFFFF).
      #width -> ((self styleOf: c) frameWidthFor: c width). #height -> ((self styleOf: c) frameHeightFor: c height)}.
    conn configure: c window values: {#x -> (self styleOf: c) left. #y -> (self styleOf: c) top. #width -> c width. #height -> c height}
  ]
  "an unmanaged window (not mapped yet): as asked"
  passConfigure: ev [
    | mask vals |
    mask := ev at: #valueMask.
    vals := OrderedCollection new.
    (mask bitAnd: 1) ~= 0 ifTrue: [vals add: #x -> (ev x bitAnd: 16rFFFFFFFF)].
    (mask bitAnd: 2) ~= 0 ifTrue: [vals add: #y -> (ev y bitAnd: 16rFFFFFFFF)].
    (mask bitAnd: 4) ~= 0 ifTrue: [vals add: #width -> ev width].
    (mask bitAnd: 8) ~= 0 ifTrue: [vals add: #height -> ev height].
    (mask bitAnd: 16) ~= 0 ifTrue: [vals add: #borderWidth -> (ev at: #borderWidth)].
    (mask bitAnd: 32) ~= 0 ifTrue: [vals add: #sibling -> (ev at: #sibling)].
    (mask bitAnd: 64) ~= 0 ifTrue: [vals add: #stackMode -> (ev at: #stackMode)].
    vals isEmpty ifFalse: [conn configure: ev window values: vals]
  ]
  unmapNotify: ev [
    | c |
    (docks includesKey: ev window) ifTrue: [^self unmanageDock: ev window].
    c := clients at: ev window ifAbsent: [nil].
    c isNil ifTrue: [^self].
    "unmaps the manager caused (reparenting from the root, iconifying) are not a withdrawal"
    (ev isSent not and: [c takeUnmap]) ifTrue: [^self].
    "a real unmap is reported by the client's parent, its frame: one from another window comes from
     an earlier frame (giving the window back unmapped it after the client had mapped it again)"
    (ev isSent not and: [(ev at: #event) ~= c frame]) ifTrue: [^self].
    "the client withdraws its window (ICCCM 4.1.4): a real unmap, or a synthetic UnmapNotify for an
     iconic window"
    self unmanage: c reparent: true
  ]
  destroyNotify: w [
    | c |
    (docks includesKey: w) ifTrue: [^self unmanageDock: w].
    c := clients at: w ifAbsent: [nil].
    c isNil ifTrue: [^self].
    self forget: c.
    clients removeKey: w.
    frames removeKey: c frame ifAbsent: [nil].
    focused == c ifTrue: [focused := nil. self focusNext].
    conn destroyWindow: c frame.
    conn freeId: c frame
  ]
  propertyNotify: ev [
    | c a |
    c := clients at: ev window ifAbsent: [nil].
    c isNil ifTrue: [^(docks at: ev window ifAbsent: [nil]) ifNotNil: [:d | self dockPropertyChanged: ev atom of: d]].
    a := ev atom.
    (a = 39 or: [a = (self atom: '_NET_WM_NAME')]) ifTrue: [^self repaint: #title of: c].
    a = 40 ifTrue: [^c sizeHints: (X11SizeHints fromProperty: (conn getProperty: c window atom: 40 type: 41 maxBytes: 128))].
    a = 35 ifTrue: [^c hints: (X11WmHints fromProperty: (conn getProperty: c window atom: 35 type: 35 maxBytes: 64))].
    a = 68 ifTrue: [^c transientFor: ((conn getProperty: c window atom: 68 type: 33 maxBytes: 4) cardinals ifEmpty: [nil] ifNotEmpty: [:l | l first])].
    a = (self atom: 'WM_PROTOCOLS') ifTrue: [^c protocols: (conn getProperty: c window atom: a type: 4 maxBytes: 256) cardinals].
    self netPropertyChanged: a of: c
  ]
  readTitle: c [
    | name net |
    name := conn getPropertyAsync: c window atom: 39 type: 0 maxBytes: WindowManager maxPropertyBytes.
    net := conn getPropertyAsync: c window atom: (self atom: '_NET_WM_NAME') type: (self atom: 'UTF8_STRING') maxBytes: WindowManager maxPropertyBytes.
    c title: (self titleFrom: net value or: name value).
    self showTitle: c
  ]
  clientMessage: ev [
    | c |
    (self netRootMessage: ev) ifTrue: [^self].
    c := clients at: ev window ifAbsent: [nil].
    c isNil ifTrue: [^self].
    (self spend: c) ifFalse: [^self].
    ((ev at: #messageType) = (self atom: 'WM_CHANGE_STATE') and: [ev data32 first = 3]) ifTrue: [^self iconify: c].
    self netMessage: ev client: c
  ]
  "a click on a frame, or on a client through the passive grab: focus, raise, then the click goes on"
  buttonPress: ev [
    | c box |
    popup notNil ifTrue: [^self popupPress: ev].
    c := self clientOf: ev event.
    c isNil ifTrue: [^self].
    c frame = ev event ifTrue: [
      box := c decor boxAtX: (ev at: #eventX) y: (ev at: #eventY).
      box notNil ifTrue: [pressedBox := {c. box}. ^self show: c rect: (c decor pressed: box)]].
    self focus: c.
    "a click in the client raises it only when raiseOnClick (the title always does)"
    (raiseOnClick or: [c window ~= ev event and: [(c decor partAtX: (ev at: #eventX) y: (ev at: #eventY)) ~~ #client]])
      ifTrue: [self raise: c].
    c window = ev event ifTrue: [^conn allowEvents: 2 time: (ev time)].
    (ev at: #detail) = 3 ifTrue: [^((c decor partAtX: (ev at: #eventX) y: (ev at: #eventY)) == #title) ifTrue: [self openMenuFor: c event: ev]].
    (ev at: #detail) = 1 ifTrue: [
      (self isDoubleClick: ev on: c) ifTrue: [^self zoom: c].
      self startDragFor: c event: ev]
  ]
  "a click in a client raises its frame (default) or only focuses it"
  raiseOnClick [ ^raiseOnClick ]
  raiseOnClick: aBool [ raiseOnClick := aBool ]
  "the longest time between the two presses of a double click on a title, in milliseconds of the server"
  doubleClickMs [ ^400 ]
  "a second press of button 1 on the same title, soon and near the first: zoom"
  isDoubleClick: ev on: c [
    | last |
    ((c decor partAtX: (ev at: #eventX) y: (ev at: #eventY)) == #title) ifFalse: [lastClick := nil. ^false].
    last := lastClick.
    lastClick := {c. ev time. ev at: #rootX. ev at: #rootY}.
    last isNil ifTrue: [^false].
    ((last first == c) and: [(ev time - (last at: 2)) between: 0 and: self doubleClickMs]) ifFalse: [^false].
    (((ev at: #rootX) - (last at: 3)) abs <= 4 and: [((ev at: #rootY) - (last at: 4)) abs <= 4]) ifFalse: [^false].
    lastClick := nil.
    ^true
  ]
  "a box acts when the button comes up over the box it went down on"
  buttonRelease: ev [
    | p c box |
    pressedBox isNil ifTrue: [^self].
    p := pressedBox. pressedBox := nil.
    c := p first.
    (clients includesKey: c window) ifFalse: [^self].
    self show: c rect: (c decor pressed: nil).
    box := c frame = ev event ifTrue: [c decor boxAtX: (ev at: #eventX) y: (ev at: #eventY)] ifFalse: [nil].
    box = (p at: 2) ifFalse: [^self].
    box == #close ifTrue: [^self close: c].
    box == #minimize ifTrue: [^self iconify: c].
    box == #zoom ifTrue: [^self zoom: c]
  ]
  "hover on the boxes, pointer shape over the parts of the frame"
  pointerMotion: ev [
    | c part |
    c := frames at: ev event ifAbsent: [nil].
    c isNil ifTrue: [^self].
    self show: c rect: (c decor hover: (c decor boxAtX: (ev at: #eventX) y: (ev at: #eventY))).
    part := c decor partAtX: (ev at: #eventX) y: (ev at: #eventY).
    part := part == #resize ifTrue: [#resize] ifFalse: [part == #side ifTrue: [#resizeH] ifFalse: [#arrow]].
    part == c pointerPart ifFalse: [
      c pointerPart: part.
      conn changeWindow: c frame attributes: {#cursor -> (self cursor: part)}]
  ]
  pointerLeft: ev [
    | c |
    c := frames at: ev event ifAbsent: [nil].
    c isNil ifTrue: [^self].
    self show: c rect: (c decor hover: nil)
  ]
  "an exposed part of a frame, from its Form (nothing painted again)"
  expose: ev [
    | c |
    c := frames at: ev window ifAbsent: [nil].
    c isNil ifTrue: [^self].
    self show: c rect: (Rect x: ev x y: (ev at: #y) width: ev width height: (ev at: #height))
  ]
  "send a rectangle of a frame from its bands (nil: nothing changed)"
  show: c rect: r [
    r isNil ifTrue: [^self].
    c decor piecesIn: r do: [:f :src :x :y | conn putForm: f rect: src gc: gc on: c frame x: x y: y]
  ]
  "zoom box: maximized in the work area (both _NET_WM_STATE_MAXIMIZED states), and back"
  zoom: c [
    | on |
    on := ((c netStates includes: #maximizedVert) and: [c netStates includes: #maximizedHorz]) not.
    self setNetStates: #(#maximizedVert #maximizedHorz) of: c to: on.
    self raise: c
  ]

  "--- focus, stacking, states"
  "ICCCM 4.1.7: passive and locally active clients get SetInputFocus, (locally and globally) active
   ones WM_TAKE_FOCUS; no-input clients only get raised"
  focus: c [
    | takes |
    takes := c protocols includes: (self atom: 'WM_TAKE_FOCUS').
    (c acceptsInput or: [takes]) ifFalse: [^self].
    (focused notNil and: [focused ~~ c]) ifTrue: [self unfocus: focused].
    focused := c.
    focusOrder remove: c ifAbsent: [nil].
    focusOrder addFirst: c.
    self ungrabClick: c.
    self show: c rect: (c decor active: true).
    c acceptsInput ifTrue: [conn setInputFocus: c window revertTo: 1 time: lastTime].
    takes ifTrue: [conn sendClientMessage: (self atom: 'WM_PROTOCOLS') to: c window data: {self atom: 'WM_TAKE_FOCUS'. lastTime}].
    (c netStates includes: #demandsAttention) ifTrue: [self setNetState: #demandsAttention of: c to: false].
    self activeChanged.
    self ping: c
  ]
  unfocus: c [
    (clients includesKey: c window) ifFalse: [^self].
    self show: c rect: (c decor active: false).
    self grabClick: c
  ]
  focusNext [
    | c |
    c := clients values detect: [:k | k isIconic not and: [k acceptsInput and: [self isShown: k]]] ifNone: [nil].
    c isNil ifTrue: [conn setInputFocus: 1 revertTo: 1 time: lastTime. ^self activeChanged].
    self focus: c
  ]
  "on top of its layer, with its transients above it"
  raise: c [
    | above |
    stacking remove: c ifAbsent: [nil].
    self insert: c at: (self topIndexOfLayer: c layerRank).
    above := stacking select: [:k | k transientFor = c window and: [k ~~ c and: [k layerRank = c layerRank]]].
    above do: [:k | stacking remove: k. self insert: k at: (self topIndexOfLayer: k layerRank)]
  ]
  "at the bottom of its layer"
  lower: c [
    stacking remove: c ifAbsent: [nil].
    self insert: c at: (self bottomIndexOfLayer: c layerRank)
  ]
  "where a frame of a layer goes on top of it, or at the bottom of it (1: the bottom of the stacking)"
  topIndexOfLayer: rank [ ^WmPolicy topIndexIn: stacking rank: rank ]
  bottomIndexOfLayer: rank [ ^WmPolicy bottomIndexIn: stacking rank: rank ]
  "insert c at place i of the stacking and tell the server: just below the frame that ends above it,
   or on top"
  insert: c at: i [
    | dock |
    stacking add: c beforeIndex: i.
    dock := self lowestDockAbove: c.
    i < stacking size
      ifTrue: [conn configure: c frame values: {#sibling -> (stacking at: i + 1) frame. #stackMode -> 1}]
      ifFalse: [dock isNil
        ifTrue: [conn raise: c frame]
        ifFalse: [conn configure: c frame values: {#sibling -> dock. #stackMode -> 1}]].
    self stackingChanged
  ]
  "a new layer for c (#above, #normal, #below): put back in the stacking order"
  setLayer: aSymbol of: c [
    c layer == aSymbol ifTrue: [^self].
    c layer: aSymbol.
    self raise: c
  ]
  "clients by most recent focus first"
  focusOrder [ ^focusOrder ]
  "stacking order, the top last"
  stacking [ ^stacking ]
  iconify: c [
    c isIconic ifTrue: [^self].
    c expectUnmap.
    conn unmapWindow: c window.
    conn unmapWindow: c frame.
    self setState: 3 of: c.
    c netStates add: #hidden. self writeNetState: c.
    focused == c ifTrue: [focused := nil. self focusNext].
    self retile
  ]
  deiconify: c [
    conn mapWindow: c window.
    conn mapWindow: c frame.
    self setState: 1 of: c.
    c netStates remove: #hidden ifAbsent: [nil]. self writeNetState: c.
    self raise: c.
    self focus: c.
    self retile
  ]
  "close: WM_DELETE_WINDOW when the client offers it (#deleted), else KillClient once confirmKill
   agrees (#killed), else nothing (#kept)"
  close: c [
    "a client that does not answer pings: only killing it closes it"
    ((c protocols includes: (self atom: 'WM_DELETE_WINDOW')) and: [c isUnresponsive not]) ifTrue: [
      self ping: c.
      conn sendClientMessage: (self atom: 'WM_PROTOCOLS') to: c window data: {self atom: 'WM_DELETE_WINDOW'. lastTime}.
      ^#deleted].
    (confirmKill value: c) == true ifFalse: [^#kept].
    conn killClient: c window.
    self killProcessOf: c.
    ^#killed
  ]

  "--- leaving"
  "clean exit: every client back on the root where it is shown, out of the save-set; the selection
   and the redirection released"
  stop [
    running ifFalse: [^self].
    running := false.
    clients values do: [:c | self guard: [
      c isIconic ifTrue: [conn mapWindow: c window].
      self giveBack: c.
      conn destroyWindow: c frame] about: c].
    clients := Dictionary new. frames := Dictionary new. focused := nil.
    self guard: [
      conn changeWindow: root attributes: {#eventMask -> 0}.
      conn deleteProperty: root atom: (self atom: '_NET_SUPPORTING_WM_CHECK').
      conn deleteProperty: root atom: (self atom: '_NET_ACTIVE_WINDOW').
      replaced ifFalse: [conn setSelectionOwner: 0 selection: selection time: lastTime].
      conn destroyWindow: owner.
      conn sync] about: self
  ]
  "the manager was replaced by another (SelectionClear of WM_S<n>)"
  wasReplaced [ ^replaced ]
  printOn: aStream [ aStream nextPutAll: 'WindowManager('; print: clients size; nextPutAll: ' clients'; nextPut: $) ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Delay Dictionary Error Object OrderedCollection Rect Set WmBareStyle WmFrame WmFrameStyle WmWorkspace X11Connection X11Error
  X11Event X11ProtocolError X11SizeHints X11Values X11WmHints WmPolicy"
