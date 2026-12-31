"Window manager, core ICCCM (epic #560, step 3; st/kernel/95-wm.st), against the simulated X server:
 taking the screen and being replaced, framing a mapped window and the existing ones, WM_STATE and the
 synthetic ConfigureNotify, size hints on configure requests, transients, withdraw and destroy,
 iconify and map back, closing with WM_DELETE_WINDOW or KillClient, click to focus with the click
 replayed, a client that vanishes mid-request, and a clean exit that gives every client back."
TestCase subclass: WmTest [
  | srv conns wm |
  setUp [ conns := OrderedCollection new ]
  tearDown [
    wm isNil ifFalse: [wm connection close].
    conns do: [:c | c close].
    srv isNil ifFalse: [srv close]
  ]
  serve: aPath [ srv := X11ServerSimulator listenOn: aPath width: 320 height: 200. ^srv ]
  connection [ | c | c := X11Connection openUnix: srv path. conns add: c. ^c ]
  "an application with one titled top-level window, not mapped yet"
  app: aTitle [ | a | a := X11TestClient on: self connection. a createTitle: aTitle x: 0 y: 0 width: 60 height: 40. ^a ]
  manager [ wm := WindowManager on: (X11Connection openUnix: srv path). wm takeScreen: false. ^wm ]
  "every client's requests processed, then the manager's events handled, until nothing moves"
  settle [
    3 timesRepeat: [
      "a client may leave meanwhile (closed by WM_DELETE_WINDOW)"
      conns do: [:c | c isClosed ifFalse: [[c sync] on: X11ConnectionClosed do: [:e | e return: nil]]].
      wm processEvents]
  ]
  stateOf: aWindow in: c [ ^(c getProperty: aWindow atom: (c internAtom: 'WM_STATE') type: 0 maxBytes: 8) cardinals ]
  parentOf: aWindow [ ^(srv window: aWindow) parent id ]
  isMapped: aWindow [ ^(srv window: aWindow) isMapped ]
  "at most 10 virtual seconds (a client that goes is seen by the server after its last requests)"
  waitClients: n [ | tries | tries := 0. [srv clients size > n and: [tries < 2000]] whileTrue: [(Delay forMilliseconds: 5) wait. tries := tries + 1] ]

  testTakesTheScreen [
    | other |
    self serve: '/tmp/wm-take'.
    self manager.
    (self expect: wm isRunning) to beTrue.
    (self expect: (srv selectionOwner: 'WM_S0') notNil) to beTrue.
    other := WindowManager on: self connection.
    (self expect: [other takeScreen: false]) to raise: WmError.
    (self expect: other isRunning) to beFalse
  ]
  testReplaceAsksTheOwnerToLeave [
    | first second a |
    self serve: '/tmp/wm-replace'.
    a := self app: 'kept'.
    a map.
    first := self manager.
    self settle.
    (self expect: (self parentOf: a window) = srv root id) to beFalse.
    first startLoop.
    second := WindowManager on: self connection.
    second takeScreen: true.
    (self expect: first wasReplaced) to beTrue.
    (self expect: first isRunning) to beFalse.
    "the new manager adopted the window the first one gave back"
    (self expect: (second clients includesKey: a window)) to beTrue.
    (self expect: (self parentOf: a window)) to equal: (second clientOf: a window) frame
  ]
  testFramesAMappedWindow [
    | a c evs |
    self serve: '/tmp/wm-frame'.
    self manager.
    a := self app: 'hello'.
    a map.
    self settle.
    c := wm clientOf: a window.
    (self expect: c notNil) to beTrue.
    (self expect: c title) to equal: 'hello'.
    (self expect: c wmClass) to equal: #('test' 'Test').
    (self expect: (self parentOf: a window)) to equal: c frame.
    (self expect: {self isMapped: a window. self isMapped: c frame}) to equal: {true. true}.
    (self expect: ((srv window: a window) x)) to equal: wm frameBorder.
    (self expect: ((srv window: a window) y)) to equal: wm frameTop.
    (self expect: ((srv window: c frame) width)) to equal: 60 + (2 * wm frameBorder).
    (self expect: (self stateOf: a window in: a connection)) to equal: #(1 0).
    (self expect: srv focus) to equal: a window.
    a connection sync.
    evs := OrderedCollection new.
    [a connection pendingEvents > 0] whileTrue: [evs add: a connection pollEvent].
    (self expect: ((evs select: [:e | e type == #ConfigureNotify and: [e isSent]]) collect: [:e | {e x. e y}]) asArray)
      to equal: {{c x + wm frameBorder. c y + wm frameTop}}.
    (self expect: (evs anySatisfy: [:e | e type == #ReparentNotify])) to beTrue.
    (self expect: (evs anySatisfy: [:e | e type == #ClientMessage])) to beTrue
  ]
  testAdoptsExistingWindowsOnly [
    | a b o |
    self serve: '/tmp/wm-adopt'.
    a := self app: 'mapped'. a map.
    b := self app: 'unmapped'.
    o := a connection createWindowIn: a connection root x: 0 y: 0 width: 5 height: 5 border: 0 attributes: {#overrideRedirect -> 1}.
    a connection mapWindow: o.
    a connection sync. b connection sync.
    self manager.
    self settle.
    (self expect: (wm clients keys asArray)) to equal: {a window}.
    (self expect: (self parentOf: o)) to equal: srv root id.
    (self expect: (self isMapped: a window)) to beTrue
  ]
  testTitleFollowsTheProperty [
    | a |
    self serve: '/tmp/wm-title'.
    self manager.
    a := self app: 'one'. a map. self settle.
    a title: 'two'. self settle.
    (self expect: (wm clientOf: a window) title) to equal: 'two'.
    a connection changeProperty: a window atom: (a atom: '_NET_WM_NAME') type: (a atom: 'UTF8_STRING') format: 8 data: 'é'.
    self settle.
    (self expect: (wm clientOf: a window) title) to equal: 'é'.
    "a title longer than the manager reads is cut"
    a connection changeProperty: a window atom: (a atom: '_NET_WM_NAME') type: (a atom: 'UTF8_STRING') format: 8 data: (String new: 10000 withAll: $x).
    self settle.
    (self expect: (wm clientOf: a window) title size) to equal: WindowManager maxPropertyBytes
  ]
  testSizeHintsOnConfigureRequests [
    | a c |
    self serve: '/tmp/wm-hints'.
    self manager.
    a := self app: 'sized'.
    a sizeHints: {#min -> #(50 30). #max -> #(200 100). #inc -> #(10 5). #base -> #(0 0)}.
    a map. self settle.
    c := wm clientOf: a window.
    (self expect: {c width. c height}) to equal: #(60 40).
    a configureX: 10 y: 10 width: 33 height: 20. self settle.
    (self expect: {c width. c height}) to equal: #(50 30).
    (self expect: {(srv window: a window) width. (srv window: a window) height}) to equal: #(50 30).
    a configureX: 10 y: 10 width: 507 height: 77. self settle.
    (self expect: {c width. c height}) to equal: #(200 75).
    (self expect: (srv window: c frame) width) to equal: 200 + (2 * wm frameBorder).
    "NorthWest gravity: the frame goes where the client asked to be"
    (self expect: {c x. c y}) to equal: #(10 10)
  ]
  testTransientIsCenteredOverItsParent [
    | a d pc dc |
    self serve: '/tmp/wm-transient'.
    self manager.
    a := self app: 'main'. a map. self settle.
    d := X11TestClient on: a connection.
    d createTitle: 'dialog' x: 0 y: 0 width: 20 height: 10.
    d transientFor: a window.
    d map. self settle.
    pc := wm clientOf: a window. dc := wm clientOf: d window.
    (self expect: dc transientFor) to equal: a window.
    (self expect: dc x + ((dc width + (2 * wm frameBorder)) // 2)) to equal: pc x + ((pc width + (2 * wm frameBorder)) // 2)
  ]
  testWithdrawGivesTheWindowBack [
    | a |
    self serve: '/tmp/wm-withdraw'.
    self manager.
    a := self app: 'w'. a map. self settle.
    a unmap. self settle.
    (self expect: (wm clientOf: a window)) to beNil.
    (self expect: (self parentOf: a window)) to equal: srv root id.
    (self expect: (self stateOf: a window in: a connection)) to equal: #(0 0).
    "mapped again: managed again"
    a map. self settle.
    (self expect: (wm clientOf: a window) notNil) to beTrue
  ]
  testDestroyedClientLosesItsFrame [
    | a frame |
    self serve: '/tmp/wm-destroy'.
    self manager.
    a := self app: 'd'. a map. self settle.
    frame := (wm clientOf: a window) frame.
    a destroy. self settle.
    (self expect: wm clients isEmpty) to beTrue.
    (self expect: (srv window: frame)) to beNil.
    (self expect: wm log) to equal: OrderedCollection new
  ]
  testIconifyAndMapBack [
    | a c |
    self serve: '/tmp/wm-iconify'.
    self manager.
    a := self app: 'i'. a map. self settle.
    c := wm clientOf: a window.
    a connection sendEvent: (X11Event type: #ClientMessage fields: {#format -> 32. #window -> a window. #messageType -> (a atom: 'WM_CHANGE_STATE'). #data -> ((X11Writer new) u32: 3; zeros: 16; contents)})
      to: a connection root mask: (X11Values eventMask: #(#substructureRedirect #substructureNotify)) propagate: false.
    self settle.
    (self expect: c isIconic) to beTrue.
    (self expect: {self isMapped: a window. self isMapped: c frame}) to equal: {false. false}.
    (self expect: (self stateOf: a window in: a connection)) to equal: #(3 0).
    (self expect: (wm clientOf: a window)) to beIdenticalTo: c.
    a map. self settle.
    (self expect: c state) to equal: 1.
    (self expect: {self isMapped: a window. self isMapped: c frame}) to equal: {true. true}
  ]
  testCloseAsksThenKills [
    <timeout: 30000>
    | a b |
    self serve: '/tmp/wm-close'.
    self manager.
    a := self app: 'polite'. a map.
    b := self app: 'rude'. b protocols: #(). b map.
    self settle.
    a start.
    (self expect: (wm close: (wm clientOf: a window))) to equal: #deleted.
    self waitClients: 2.
    self settle.
    (self expect: a wasDeleted) to beTrue.
    (self expect: (wm clientOf: a window)) to beNil.
    (self expect: (wm close: (wm clientOf: b window))) to equal: #kept.
    wm confirmKill: [:c | c title = 'rude'].
    (self expect: (wm close: (wm clientOf: b window))) to equal: #killed.
    self waitClients: 1.
    self settle.
    (self expect: wm clients isEmpty) to beTrue
  ]
  testClickToFocusReplaysTheClick [
    | a b ca cb |
    self serve: '/tmp/wm-click'.
    self manager.
    a := self app: 'a'. a map. self settle.
    b := self app: 'b'. b map. self settle.
    ca := wm clientOf: a window. cb := wm clientOf: b window.
    (self expect: srv focus) to equal: b window.
    (self expect: {ca grabbed. cb grabbed}) to equal: {true. false}.
    "a point of a that b does not cover (cascade: b is below right)"
    srv pointerX: ca x + wm frameBorder + 2 y: ca y + wm frameTop + 2.
    srv press: 1.
    self settle.
    srv release: 1.
    self settle.
    (self expect: srv focus) to equal: a window.
    (self expect: wm focused) to beIdenticalTo: ca.
    (self expect: {ca grabbed. cb grabbed}) to equal: {false. true}.
    (self expect: srv grab) to beNil.
    (self expect: (srv root children last) id) to equal: ca frame
  ]
  testVanishingClientIsContained [
    | a b w |
    self serve: '/tmp/wm-vanish'.
    self manager.
    a := self app: 'fine'.
    b := self connection.
    w := b createWindowIn: b root x: 0 y: 0 width: 9 height: 9 border: 0 attributes: #().
    b mapWindow: w.
    b destroyWindow: w.
    a map.
    self settle.
    "gone before its MapRequest was handled: expected, not noted (step 10)"
    (self expect: wm log asArray) to equal: #().
    (self expect: (wm clientOf: w)) to beNil.
    (self expect: (wm clientOf: a window) notNil) to beTrue
  ]
  testCleanExitAndDeathGiveClientsBack [
    "two managers, each painting its first frames"
    <timeout: 30000>
    | a b c |
    self serve: '/tmp/wm-exit'.
    self manager.
    a := self app: 'a'. a map. self settle.
    c := wm clientOf: a window.
    wm stop.
    (self expect: (self parentOf: a window)) to equal: srv root id.
    "NorthWest gravity: the client takes the frame's corner"
    (self expect: {(srv window: a window) x. (srv window: a window) y}) to equal: {c x. c y}.
    (self expect: (self isMapped: a window)) to beTrue.
    (self expect: (srv window: c frame)) to beNil.
    (self expect: (srv selectionOwner: 'WM_S0')) to beNil.
    "a manager that dies: the save-set puts its clients back on the root, mapped"
    wm connection close.
    self manager.
    b := self app: 'b'. b map. self settle.
    (self expect: (self parentOf: b window) = srv root id) to beFalse.
    wm connection close.
    self waitClients: 2.
    (self expect: (self parentOf: b window)) to equal: srv root id.
    (self expect: (self isMapped: b window)) to beTrue.
    (self expect: (self parentOf: a window)) to equal: srv root id
  ]
]
