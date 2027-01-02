"Simulated X server and recorded transcripts (epic #560, step 2; st/kernel/88-x11server.st): two
 clients, redirect ownership, map and configure requests reaching the redirecting client, property
 notifications, focus, grabs, the checksum of a simple scene, a GetImage round trip, save-sets, a
 malformed client, and the transcript of step 1's demonstration recorded on a real Xvfb replayed byte
 for byte."
TestCase subclass: X11ServerTest [
  | srv conns |
  setUp [ conns := OrderedCollection new ]
  tearDown [ conns do: [:c | c close]. srv isNil ifFalse: [srv close] ]
  serve: aPath [ srv := X11ServerSimulator listenOn: aPath width: 40 height: 30. ^srv ]
  client [ | c | c := X11Connection openUnix: srv path. conns add: c. ^c ]
  "events queued on c once every client's requests are processed (a round trip each, then one more on c:
   its reply comes after the events the others' requests sent it)"
  eventsOf: c [ | r e | conns do: [:k | k isClosed ifFalse: [k sync]]. c sync. r := OrderedCollection new. [(e := c pollEvent) notNil] whileTrue: [r add: e]. ^r asArray ]
  "the server has noticed that the others left"
  waitClients: n [ | tries | tries := 0. [srv clients size > n and: [tries < 200]] whileTrue: [(Delay forMilliseconds: 5) wait. tries := tries + 1] ]
  redirectMask [ ^X11Values eventMask: #(#substructureRedirect #substructureNotify) ]
  testOnlyOneClientRedirects [
    | wm other errs |
    self serve: '/tmp/x11s-redirect'.
    wm := self client. other := self client.
    wm changeWindow: wm root attributes: {#eventMask -> self redirectMask}.
    (self eventsOf: wm) isEmpty ifFalse: [self fail: 'the first client is accepted'].
    other changeWindow: other root attributes: {#eventMask -> self redirectMask}.
    errs := self eventsOf: other.
    (self expect: (errs collect: [:e | {e type. e at: #errorCode}])) to equal: {{#Error. 10}}.
    "after the first leaves, the second may"
    wm close.
    self waitClients: 1.
    other changeWindow: other root attributes: {#eventMask -> self redirectMask}.
    (self expect: (self eventsOf: other)) to equal: #()
  ]
  testMapAndConfigureAreRedirected [
    | wm app w evs |
    self serve: '/tmp/x11s-map'.
    wm := self client. app := self client.
    wm changeWindow: wm root attributes: {#eventMask -> self redirectMask}.
    "the manager's redirect is in place before the application's requests: they come on another
     connection, which the server may read first (at threshold 1 the optimizer's rhythm did)"
    wm sync.
    w := app createWindowIn: app root x: 1 y: 2 width: 10 height: 8 border: 0 attributes: {#eventMask -> (X11Values eventMask: #(#structureNotify))}.
    app mapWindow: w.
    app configure: w values: {#x -> 5. #width -> 20}.
    evs := self eventsOf: wm.
    (self expect: (evs collect: [:e | e type])) to equal: #(#CreateNotify #MapRequest #ConfigureRequest).
    (self expect: {(evs at: 2) window. (evs at: 3) x. (evs at: 3) y. (evs at: 3) width. (evs at: 3) height. (evs at: 3) at: #valueMask}) to equal: {w. 5. 2. 20. 8. 5}.
    (self expect: (app getWindowAttributes: w) first) to equal: 0.
    (self expect: ((app getGeometry: w) copyFrom: 2 to: 5)) to equal: #(1 2 10 8).
    wm configure: w values: {#x -> 5. #width -> 20}.
    wm mapWindow: w.
    (self expect: ((self eventsOf: app) collect: [:e | e type])) to equal: #(#ConfigureNotify #MapNotify).
    (self expect: (app getWindowAttributes: w) first) to equal: 2.
    "override-redirect windows are not redirected"
    w := app createWindowIn: app root x: 0 y: 0 width: 4 height: 4 border: 0 attributes: {#overrideRedirect -> 1}.
    app mapWindow: w.
    "the manager also saw its own configure and map (SubstructureNotify on the root)"
    (self expect: ((self eventsOf: wm) collect: [:e | e type])) to equal: #(#ConfigureNotify #MapNotify #CreateNotify #MapNotify)
  ]
  testPropertyNotifications [
    | a b w evs |
    self serve: '/tmp/x11s-prop'.
    a := self client. b := self client.
    w := b createWindowIn: b root x: 0 y: 0 width: 4 height: 4 border: 0 attributes: #().
    b sync.
    a changeWindow: w attributes: {#eventMask -> (X11Values eventMask: #(#propertyChange))}.
    "the server serves each client in its own process: a's mask must be set before b's requests"
    a sync.
    b changeProperty: w atom: 39 type: 31 format: 8 data: 'title'.
    b changeProperty: w atom: 39 type: 31 format: 8 data: '!' mode: 2.
    b deleteProperty: w atom: 39.
    evs := self eventsOf: a.
    (self expect: (evs collect: [:e | {e type. e window. e atom. e state}])) to equal: {{#PropertyNotify. w. 39. 0}. {#PropertyNotify. w. 39. 0}. {#PropertyNotify. w. 39. 1}}.
    (self expect: (a getProperty: w atom: 39 type: 0 maxBytes: 64) isNone) to beTrue.
    b changeProperty: w atom: 39 type: 31 format: 8 data: 'abcdefgh'.
    b sync.
    (self expect: (a getProperty: w atom: 39 type: 0 maxBytes: 4) value) to equal: 'abcd'.
    (self expect: (a getProperty: w atom: 39 type: 0 maxBytes: 4) bytesAfter) to equal: 4.
    (self expect: (a getProperty: w atom: 39 type: 6 maxBytes: 4) value) to equal: ''
  ]
  testFocus [
    | a w k evs |
    self serve: '/tmp/x11s-focus'.
    a := self client.
    w := a createWindowIn: a root x: 0 y: 0 width: 20 height: 20 border: 0 attributes: {#eventMask -> (X11Values eventMask: #(#focusChange))}.
    k := a createWindowIn: w x: 2 y: 2 width: 5 height: 5 border: 0 attributes: {#eventMask -> (X11Values eventMask: #(#focusChange))}.
    a setInputFocus: k revertTo: 2 time: 0.
    (self expect: ((self eventsOf: a) collect: [:e | {e type. e at: #errorCode}])) to equal: {{#Error. 8}}.
    a mapWindow: w; mapWindow: k.
    a setInputFocus: k revertTo: 2 time: 0.
    (self expect: a getInputFocus) to equal: {k. 2}.
    evs := self eventsOf: a.
    (self expect: (evs collect: [:e | {e type. e event}])) to equal: {{#FocusIn. k}}.
    a unmapWindow: k.
    (self expect: a getInputFocus first) to equal: w.
    (self expect: ((self eventsOf: a) collect: [:e | {e type. e event}])) to equal: {{#FocusOut. k}. {#FocusIn. w}}
  ]
  "a passive grab with a synchronous pointer: the press goes to the grabber, then AllowEvents
   ReplayPointer gives it to the window below"
  testPassiveGrabAndReplay [
    | wm app frame w evs |
    self serve: '/tmp/x11s-grab'.
    wm := self client. app := self client.
    frame := wm createWindowIn: wm root x: 10 y: 10 width: 20 height: 15 border: 0 attributes: #().
    w := app createWindowIn: frame x: 0 y: 5 width: 20 height: 10 border: 0 attributes: {#eventMask -> (X11Values eventMask: #(#buttonPress #buttonRelease))}.
    app mapWindow: w. wm mapWindow: frame.
    wm grabButton: 1 modifiers: 16r8000 window: frame mask: (X11Values eventMask: #(#buttonPress #buttonRelease)) pointerMode: 0 cursor: 0.
    wm sync. app sync.
    srv pointerX: 15 y: 22; press: 1.
    evs := self eventsOf: wm.
    (self expect: (evs collect: [:e | {e type. e event. e detail. e at: #eventX. e at: #eventY. e at: #child}])) to equal: {{#ButtonPress. frame. 1. 5. 12. w}}.
    (self expect: (self eventsOf: app)) to equal: #().
    wm allowEvents: 2 time: 0.
    evs := self eventsOf: app.
    (self expect: (evs collect: [:e | {e type. e event. e at: #eventX. e at: #eventY}])) to equal: {{#ButtonPress. w. 5. 7}}.
    srv release: 1.
    (self expect: ((self eventsOf: app) collect: [:e | e type])) to equal: #(#ButtonRelease).
    (self expect: srv grab) to beNil
  ]
  testActiveGrabAndKeys [
    | wm app w tab evs |
    self serve: '/tmp/x11s-keys'.
    wm := self client. app := self client.
    w := app createWindowIn: app root x: 0 y: 0 width: 30 height: 20 border: 0 attributes: {#eventMask -> (X11Values eventMask: #(#keyPress))}.
    app mapWindow: w. app setInputFocus: w revertTo: 1 time: 0.
    tab := (wm keycodesOf: 16rFF09) first.
    wm grabKey: tab modifiers: (wm modifierOf: 16rFFE9) window: wm root.
    wm sync. app sync.
    srv key: 16rFF09 mods: 8.
    srv key: 16rFF09 mods: 0.
    (self expect: ((self eventsOf: wm) collect: [:e | {e type. e detail. e state}])) to equal: {{#KeyPress. tab. 8}. {#KeyRelease. tab. 8}}.
    (self expect: ((self eventsOf: app) collect: [:e | {e type. e detail}])) to equal: {{#KeyPress. tab}}.
    (self expect: (wm grabPointerAsync: wm root ownerEvents: false mask: (X11Values eventMask: #(#pointerMotion #buttonRelease)) cursor: 0 time: 0) value) to equal: 0.
    (self expect: (app grabPointerAsync: app root ownerEvents: false mask: 4 cursor: 0 time: 0) value) to equal: 1.
    srv pointerX: 3 y: 4.
    evs := self eventsOf: wm.
    (self expect: (evs collect: [:e | {e type. e at: #rootX. e at: #rootY}])) to equal: {{#MotionNotify. 3. 4}}.
    wm ungrabPointer: 0. wm sync.
    (self expect: srv grab) to beNil.
    srv mapKeycode: tab to: 16rFF1B.
    (self expect: ((self eventsOf: wm) collect: [:e | {e type. e at: #firstKeycode}])) to equal: {{#MappingNotify. tab}}
  ]
  "pixels: the screen composes mapped windows over the root; GetImage reads it back"
  testChecksumAndGetImage [
    | a w k expected f bytes img |
    self serve: '/tmp/x11s-pixels'.
    a := self client.
    w := a createWindowIn: a root x: 5 y: 4 width: 12 height: 10 border: 0 attributes: {#backgroundPixel -> 16rFF0000}.
    k := a createWindowIn: w x: 8 y: 6 width: 10 height: 10 border: 1 attributes: {#backgroundPixel -> 16r0000FF. #borderPixel -> 16r00FF00}.
    a mapWindow: k. a sync.
    expected := Form width: 40 height: 30 color: 16r505050.
    (self expect: srv checksum) to equal: (DisplaySimulator checksumOf: expected).
    a mapWindow: w. a sync.
    f := Form width: 12 height: 10 color: 16rFF0000.
    f draw: (Form width: 12 height: 12 color: 16r00FF00) atX: 8 y: 6.
    f draw: (Form width: 10 height: 10 color: 16r0000FF) atX: 9 y: 7.
    expected draw: f atX: 5 y: 4.
    (self expect: srv checksum) to equal: (DisplaySimulator checksumOf: expected).
    img := Form width: 3 height: 2 color: 16r123456.
    a putForm: img rect: img bounds gc: (a createGC: w values: #()) on: w x: 1 y: 1.
    a sync.
    expected draw: img atX: 6 y: 5.
    (self expect: srv checksum) to equal: (DisplaySimulator checksumOf: expected).
    bytes := a getImage: w x: 0 y: 0 width: 12 height: 10.
    (self expect: bytes size) to equal: 480.
    (self expect: (bytes asArray collect: [:c | c value])) to equal: (expected copyRect: (Rect x: 5 y: 4 width: 12 height: 10)) bits asArray.
    (self expect: [a getImage: w x: 0 y: 0 width: 13 height: 10]) to raise: X11BadMatch
  ]
  "the manager's save-set: its client windows go back to the root, mapped, when it leaves"
  testSaveSetSurvivesTheManager [
    | wm app w frame g |
    self serve: '/tmp/x11s-saveset'.
    wm := self client. app := self client.
    w := app createWindowIn: app root x: 3 y: 3 width: 10 height: 10 border: 0 attributes: #().
    app sync.
    frame := wm createWindowIn: wm root x: 7 y: 6 width: 12 height: 14 border: 0 attributes: #().
    wm changeSaveSet: w mode: 0.
    wm reparent: w to: frame x: 1 y: 4.
    wm mapWindow: w; mapWindow: frame.
    wm sync.
    (self expect: (app queryTree: frame) children) to equal: {w}.
    wm close.
    self waitClients: 1.
    app sync.
    (self expect: (app queryTree: app root) children) to equal: {w}.
    g := app getGeometry: w.
    (self expect: (g copyFrom: 2 to: 3)) to equal: #(8 10).
    (self expect: (app getWindowAttributes: w) first) to equal: 2.
    (self expect: (srv window: frame)) to beNil
  ]
  "a malformed request closes that client only"
  testMalformedClientIsClosed [
    | bad good s |
    self serve: '/tmp/x11s-bad'.
    good := self client.
    s := Socket connectToUnix: srv path. s waitConnected.
    s send: (X11Setup requestWith: nil).
    s receive: 8.
    "a PutImage on a drawable that does not exist, then a request cut short"
    s send: (String with: (Character value: 72) with: (Character value: 2) with: (Character value: 7) with: (Character value: 0)),
      (String new: 24 withAll: (Character value: 255)).
    s send: (String with: (Character value: 16) with: (Character value: 0) with: (Character value: 255) with: (Character value: 255)).
    s close.
    (self expect: (good internAtom: 'STILL_HERE') > 68) to beTrue.
    (self expect: (srv log anySatisfy: [:l | l startsWith: 'BadDrawable'])) to beTrue.
    (self expect: good isClosed) to beFalse
  ]
  "step 1's demonstration runs against the simulator"
  testDemoOnTheSimulator [
    self serve: '/tmp/x11s-demo'.
    (self expect: (X11Demo reportOn: self client)) to equal: #('screen 40x30 depth 24' 'Form pixels: true' 'atoms: true 5' 'WM_NAME is 39' 'root children: 0' 'root geometry: 40x30' 'atom name: WM_PROTOCOLS')
  ]
  "and its transcript recorded on Xvfb (tests/x11/record.st) replays byte for byte"
  testDemoTranscriptReplays [
    | t r c |
    t := X11Transcript fromBytes: (Fs read: '/x11/demo.xrec').
    r := X11ReplayServer listenOn: '/tmp/x11s-replay' transcript: t.
    c := X11Connection openUnix: '/tmp/x11s-replay'.
    (self expect: (X11Demo reportOn: c)) to equal: #('screen 800x600 depth 24' 'Form pixels: true' 'atoms: true 5' 'WM_NAME is 39' 'root children: 0' 'root geometry: 800x600' 'atom name: WM_PROTOCOLS').
    c close.
    (self expect: r failure) to beNil
  ]
  "a client that asks something else is stopped at the first different byte"
  testReplayRefusesADifferentRequest [
    | t r c |
    t := X11Transcript fromBytes: (Fs read: '/x11/demo.xrec').
    r := X11ReplayServer listenOn: '/tmp/x11s-replay2' transcript: t.
    c := X11Connection openUnix: '/tmp/x11s-replay2'.
    (self expect: [c internAtoms: #('WM_PROTOCOLS' 'WM_DELETE_WINDOW' 'WM_STATE' '_NET_WM_NAME' 'OTHER')]) to raise: X11Error.
    (self expect: ((r failure ifNil: ['']) startsWith: 'frame ')) to beTrue.
    (self expect: [X11Transcript fromBytes: 'XREC1' , (String with: (Character value: 10)) , 'C'] ) to raise: X11Error.
    (self expect: [X11Transcript fromBytes: 'nope'] ) to raise: X11Error
  ]
]
