"Hostile X clients against the window manager (epic #560, step 10; docs/wm.md, threat model), on
 the simulated X server: windows per client and in all, docks, a request budget per window,
 title floods coalesced, sizes and positions bounded, frame memory proportional to the width,
 the manager's own windows never managed nor reconfigured by others, messages about windows that
 are not clients, races between a client's requests and the manager, and the kill-by-pid policy.
 The limits are those of a subclass with small values; the defaults are checked once."
WindowManager subclass: WmTightManager [
  | titleReads clock |
  WmTightManager class >> maxWindowsPerOwner [ ^3 ]
  WmTightManager class >> maxClients [ ^5 ]
  WmTightManager class >> maxDocks [ ^2 ]
  WmTightManager class >> messageBudget [ ^5 ]
  titleReads [ ^titleReads ifNil: [0] ]
  "a clock the test moves (budgets do not depend on how fast the requests are handled)"
  clockMs [ ^clock ifNil: [super clockMs] ]
  clock: ms [ clock := ms ]
  readTitle: c [ titleReads := self titleReads + 1. ^super readTitle: c ]
  "the tests' clients are on this host when they say so"
  isLocal: c [ ^c machine = 'here' ]
]

TestCase subclass: WmHostileTest [
  | srv conns wm |
  WmHostileTest class >> defaultTimeoutMs [ ^60000 ]
  setUp [ conns := OrderedCollection new ]
  tearDown [
    wm isNil ifFalse: [wm connection close].
    conns do: [:c | c close].
    srv isNil ifFalse: [srv close]
  ]
  serve: aPath [ srv := X11ServerSimulator listenOn: aPath width: 320 height: 200. ^srv ]
  connection [ | c | c := X11Connection openUnix: srv path. conns add: c. ^c ]
  app: aTitle on: aConnection [ | a | a := X11TestClient on: aConnection. a createTitle: aTitle x: 0 y: 0 width: 60 height: 40. ^a ]
  app: aTitle [ ^self app: aTitle on: self connection ]
  manager [ wm := WmTightManager on: (X11Connection openUnix: srv path). wm takeScreen: false. ^wm ]
  settle [
    3 timesRepeat: [
      conns do: [:c | c isClosed ifFalse: [[c sync] on: X11ConnectionClosed do: [:e | e return: nil]]].
      wm processEvents]
  ]
  "settles until aBlock holds, at most 10 virtual seconds: a client whose connection drops is seen by
   the server after its last requests, then by the manager, a number of turns that depends on the rhythm"
  settleUntil: aBlock [ | tries | tries := 0. [self settle. aBlock value or: [tries >= 2000]] whileFalse: [(Delay forMilliseconds: 5) wait. tries := tries + 1] ]
  isMapped: aWindow [ ^(srv window: aWindow) isMapped ]
  notes: aPrefix [ ^(wm log select: [:l | l startsWith: aPrefix]) size ]
  "every mapped window the manager created is the frame of one of its clients (or its popup)"
  noOrphanFrames [
    | base |
    base := wm connection setup resourceBase.
    ^srv root children allSatisfy: [:w |
      ((wm ownerOf: w id) = base and: [w isMapped]) not
        or: [(wm clients anySatisfy: [:c | c frame = w id])]]
  ]

  testDefaultLimits [
    (self expect: WindowManager maxClients) to equal: 512.
    (self expect: WindowManager maxWindowsPerOwner) to equal: 64.
    (self expect: WindowManager maxDocks) to equal: 16.
    (self expect: WindowManager messageBudget) to equal: 200.
    (self expect: WindowManager maxPosition) to equal: 16000
  ]
  testWindowsPerClientAndInAll [
    | c1 c2 a b |
    self serve: '/tmp/wmh-count'.
    self manager.
    c1 := self connection. c2 := self connection.
    a := (1 to: 5) collect: [:i | self app: 'a' , i printString on: c1].
    a do: [:x | x map]. self settle.
    (self expect: wm clients size) to equal: 3.
    (self expect: ((a first: 3) allSatisfy: [:x | (wm clientOf: x window) notNil])) to beTrue.
    (self expect: ((a last: 2) anySatisfy: [:x | self isMapped: x window])) to beFalse.
    (self expect: (self notes: 'too many windows of one client')) to equal: 1.
    b := (1 to: 3) collect: [:i | self app: 'b' , i printString on: c2].
    b do: [:x | x map]. self settle.
    "five in all: the third of the second client is refused"
    (self expect: wm clients size) to equal: 5.
    (self expect: (wm clientOf: (b at: 3) window)) to beNil.
    (self expect: (self notes: 'too many windows: ')) to equal: 1.
    "room again once one goes: the destruction settled first (a1 and b3 are on two connections,
     whose requests the server serves in no fixed order: a MapRequest of b3 handled before the
     DestroyNotify of a1 is refused again)"
    a first destroy. self settle.
    (b at: 3) map. self settle.
    (self expect: (wm clientOf: (b at: 3) window)) to beIdenticalTo: (wm clients at: (b at: 3) window).
    (self expect: self noOrphanFrames) to beTrue
  ]
  testTooManyDocks [
    | d |
    self serve: '/tmp/wmh-docks'.
    self manager.
    d := (1 to: 3) collect: [:i | | x |
      x := self app: 'dock'.
      x set: '_NET_WM_WINDOW_TYPE' type: 4 format: 32 data: {x atom: '_NET_WM_WINDOW_TYPE_DOCK'}.
      x set: '_NET_WM_STRUT' type: 6 format: 32 data: #(0 0 10 0).
      x map. x].
    self settle.
    (self expect: (self isMapped: (d at: 3) window)) to beFalse.
    (self expect: (self notes: 'too many docks')) to equal: 1.
    (self expect: wm workarea top) to equal: 10
  ]
  testRequestBudget [
    | a c |
    self serve: '/tmp/wmh-budget'.
    self manager.
    a := self app: 'busy'. a map. self settle.
    c := wm clientOf: a window.
    wm clock: 1000.
    1 to: 9 do: [:i | a configureX: 10 y: 10 width: 40 + i height: 30].
    self settle.
    "five a second: the sixth and later are ignored, noted once"
    (self expect: c width) to equal: 45.
    (self expect: (self notes: 'over budget')) to equal: 1.
    wm clock: 2100.
    a configureX: 10 y: 10 width: 70 height: 30. self settle.
    (self expect: c width) to equal: 70.
    (self expect: (self notes: 'over budget')) to equal: 1
  ]
  testTitleFloodIsCoalesced [
    | a c reads |
    self serve: '/tmp/wmh-titles'.
    self manager.
    a := self app: 'first'. a map. self settle.
    c := wm clientOf: a window.
    reads := wm titleReads.
    1 to: 300 do: [:i | a title: 'title ' , i printString].
    a connection sync.
    self settle.
    (self expect: c title) to equal: 'title 300'.
    (self expect: c decor title) to equal: 'title 300'.
    "one read per repaintEvery events at most, not one per change"
    (self expect: wm titleReads - reads) to beAtMost: 300 // WindowManager repaintEvery + 2
  ]
  testSizesAndPositionsAreBounded [
    | a c size f |
    self serve: '/tmp/wmh-size'.
    self manager.
    a := self app: 'far'. a map. self settle.
    c := wm clientOf: a window.
    size := wm constrain: c width: 65535 height: 65535.
    (self expect: size) to equal: {320 * 4. 200 * 4}.
    (self expect: (wm constrain: c width: 0 height: -5)) to equal: #(1 1).
    a configureX: -32000 y: 32000 width: 40 height: 30. self settle.
    (self expect: c x) to equal: -16000.
    (self expect: c y) to equal: 16000.
    a sendRoot: '_NET_MOVERESIZE_WINDOW' window: a window data: {16r1F00. 16r7FFFFFFF. 16r80000000. 16rFFFF. 16rFFFF}.
    self settle.
    (self expect: (c x between: -16000 and: 16000)) to beTrue.
    (self expect: c width <= (320 * 4)) to beTrue.
    "a frame keeps bands, not its area: 16384 x 16384 costs a few rows"
    f := WmFrame style: wm style window: 0.
    f title: 'wide'. f width: 16384 height: 16384.
    (self expect: f pixelBytes) to beAtMost: 16384 * (wm style top + wm style bottom) * 4 + (WmFrame sideRows * 64 * 4)
  ]
  testOwnWindowsAreLeftAlone [
    | a c h fx fw |
    self serve: '/tmp/wmh-own'.
    self manager.
    a := self app: 'victim'. a map. self settle.
    c := wm clientOf: a window.
    fx := (srv window: c frame) x. fw := (srv window: c frame) width.
    h := self connection.
    "another client may configure any window; the frame's request comes to the manager"
    h configure: c frame values: {#x -> 200. #width -> 5}.
    h sync. self settle.
    (self expect: (srv window: c frame) x) to equal: fx.
    (self expect: (srv window: c frame) width) to equal: fw.
    "and map it once unmapped: never a client of its own"
    h unmapWindow: c frame. h mapWindow: c frame.
    h sync. self settle.
    (self expect: wm clients size) to equal: 1.
    (self expect: (wm clientOf: c frame)) to beIdenticalTo: c.
    (self expect: wm isRunning) to beTrue
  ]
  testMessagesAboutWindowsThatAreNotClients [
    | a c ids |
    self serve: '/tmp/wmh-strange'.
    self manager.
    a := self app: 'one'. a map. self settle.
    c := wm clientOf: a window.
    ids := {0. a connection root. c frame. 16rFFFFFFFF. 16r1FFFFFFF}.
    ids do: [:w |
      #('_NET_ACTIVE_WINDOW' '_NET_CLOSE_WINDOW' '_NET_WM_STATE' '_NET_MOVERESIZE_WINDOW' '_NET_WM_DESKTOP' 'WM_CHANGE_STATE' '_NET_WM_MOVERESIZE' '_NET_RESTACK_WINDOW')
        do: [:t | a sendRoot: t window: w data: {16rFFFFFFFF. 3. 16r80000000. 7. 0}]].
    self settle.
    (self expect: wm isRunning) to beTrue.
    (self expect: wm clients size) to equal: 1.
    (self expect: (self isMapped: c frame)) to beTrue.
    (self expect: (wm log reject: [:l | l startsWith: 'malformed']) asArray) to equal: #()
  ]
  testRacesLeaveNoOrphans [
    | h ws |
    self serve: '/tmp/wmh-race'.
    self manager.
    h := self connection.
    "requests in one burst, before the manager sees any: mapped then destroyed, titled then
     destroyed, mapped, unmapped and mapped again, mapped then its client gone"
    ws := (1 to: 3) collect: [:i | self app: 'r' , i printString on: h].
    ws first map. ws first destroy.
    (ws at: 2) title: 'gone'. (ws at: 2) map. (ws at: 2) set: '_NET_WM_NAME' type: 'UTF8_STRING' format: 8 data: 'x'. (ws at: 2) destroy.
    (ws at: 3) map. (ws at: 3) unmap. (ws at: 3) map.
    h sync.
    self settle.
    (self expect: self noOrphanFrames) to beTrue.
    (self expect: {wm clients keys asArray. wm log asArray. self isMapped: (ws at: 3) window}) to equal: {{(ws at: 3) window}. #(). true}.
    h close. conns remove: h.
    self settleUntil: [wm clients isEmpty].
    (self expect: wm clients isEmpty) to beTrue.
    (self expect: self noOrphanFrames) to beTrue
  ]
  testKillByPidPolicy [
    | a b c d |
    self serve: '/tmp/wmh-pid'.
    self manager.
    a := self app: 'hung'. b := self app: 'impostor'.
    {a. b} do: [:x |
      x set: '_NET_WM_PID' type: 6 format: 32 data: #(4242).
      x set: 'WM_CLIENT_MACHINE' type: 31 format: 8 data: 'here'.
      x map].
    self settle.
    c := wm clientOf: a window. d := wm clientOf: b window.
    "answers pings: its pid is not needed"
    (self expect: (wm pidToKill: c)) to beNil.
    c unresponsive: true.
    "another X client claims the same pid: none is killed"
    (self expect: (wm pidToKill: c)) to beNil.
    (self expect: (self notes: 'pid 4242 claimed')) to equal: 1.
    b destroy. self settle.
    (self expect: (wm pidToKill: c)) to equal: 4242.
    c pid: 1.
    (self expect: (wm pidToKill: c)) to beNil
  ]
]
