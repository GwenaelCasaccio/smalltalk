"The compositor as the session on a VT (issue #672; st/kernel/95-wlzsession.st), against the helper
 simulated in the image (SessionSimulator): the output and its shared memory, frames reaching the
 screen by damaged rows (screen = composed Form, incremental = full composition), flips pacing
 composition and frame callbacks, a VT switch pausing composition and releasing held keys, then a
 full repaint, keys through the seat's own keymap (us and fr), the pointer, buttons and the wheel,
 the software cursor drawn in the frame's memory only, and hostile helpers: every malformed message
 raises WaylandError, closes the output and stops its compositor."
TestCase subclass: WlSessionTest [
  | sim out server clients |
  setUp [ clients := OrderedCollection new ]
  tearDown [
    clients do: [:c | c close].
    server isNil ifFalse: [server isRunning ifTrue: [server stop]].
    out isNil ifFalse: [out close].
    sim isNil ifFalse: [sim close]
  ]
  "waits (virtual time) until aBlock is true"
  waitFor: aBlock [ | n | n := 0. [aBlock value or: [n > 2000]] whileFalse: [(Delay forMilliseconds: 1) wait. n := n + 1]. ^aBlock value ]
  connect: aName [ ^(Socket connectToUnix: '/tmp/' , aName , '-helper') waitConnectedMs: 5000 ]
  "the simulated helper (160 x 100), the output on it, a manual compositor on the output"
  serve: aName [
    sim := SessionSimulator listenOn: '/tmp/' , aName , '-helper' width: 160 height: 100.
    out := WlDrmOutput on: (self connect: aName).
    out softwareCursor: false.
    server := WlServer listenOn: '/tmp/' , aName output: out.
    server beManual; background: 16r203040; start.
    out attach: server.
    self waitFor: [sim memory notNil].
    ^server
  ]
  compose [ server lock critical: [server composeFrame] ]
  "composes, then waits for the simulated flip"
  frame [ | n | n := out flips. self compose. ^self waitFor: [out flips > n or: [out isBusy not]] ]
  client [ | c | c := WlTestClient connect: server path. clients add: c. c bindAll: #('wl_compositor' 'wl_shm' 'xdg_wm_base' 'wl_seat'). c roundtrip. ^c ]
  window: c width: w height: h color: color [
    | s xt |
    s := c surface.
    xt := c toplevel: s title: 'w'.
    c commit: s; roundtrip.
    c attach: (c buffer: w height: h color: color) to: s; damageAll: s; commit: s; roundtrip.
    ^{s} , xt
  ]
  keyboard: c [ | k | k := c send: 'get_keyboard' to: (c at: 'wl_seat') new: 'wl_keyboard' args: #(#new). c roundtrip. ^k ]
  pointer: c [ | p | p := c send: 'get_pointer' to: (c at: 'wl_seat') new: 'wl_pointer' args: #(#new). c roundtrip. ^p ]
  keysOf: k on: c [ ^((c eventsNamed: 'key' on: k) collect: [:m | {m arg: 3. m arg: 4}]) asArray ]
  sameScreen [ ^sim checksum = (DisplaySimulator checksumOf: out form) ]
  testOutputAndItsMemory [
    self serve: 'wls-output'.
    (self expect: {out name. out width. out height. out refresh. out physicalWidth. out physicalHeight}) to equal: #('SIM-1' 160 100 60000 300 190).
    (self expect: out helperVersion) to equal: 1.
    (self expect: (sim received copyFrom: 1 to: 2) asArray) to equal: #(#hello #buffer).
    (self expect: sim memory size) to equal: 160 * 100 * 4.
    "the first frame: the whole output"
    (self expect: self frame) to beTrue.
    (self expect: self sameScreen) to beTrue.
    (self expect: out log) to equal: OrderedCollection new
  ]
  testFramesReachTheScreenByDamage [
    | c win |
    self serve: 'wls-frames'.
    self frame.
    c := self client.
    win := self window: c width: 40 height: 30 color: 16rCC2211.
    self frame.
    (self expect: self sameScreen) to beTrue.
    "a small update: only its rows are written, the screen still equals the composition"
    c attach: (c buffer: 40 height: 30 color: 16r11CC22) to: win first; damage: win first x: 5 y: 5 width: 10 height: 4; commit: win first; roundtrip.
    self frame.
    (self expect: self sameScreen) to beTrue.
    (self expect: (DisplaySimulator checksumOf: out form)) to equal: (DisplaySimulator checksumOf: server fullComposition).
    (self expect: sim frames) to beAtLeast: 3
  ]
  testFlipsPaceCompositionAndFrameCallbacks [
    | c win cb frames |
    self serve: 'wls-pace'.
    self frame.
    sim beManual.
    c := self client.
    win := self window: c width: 30 height: 20 color: 16rCC2211.
    self compose.
    (self expect: (self waitFor: [sim pendingSeq notNil])) to beTrue.
    (self expect: out isReady) to beFalse.
    "while the flip is pending nothing is composed, and the callback waits"
    cb := c frame: win first.
    c attach: (c buffer: 30 height: 20 color: 16r2211CC) to: win first; damageAll: win first; commit: win first; roundtrip.
    frames := server frames.
    self compose.
    c roundtrip.
    (self expect: server frames) to equal: frames.
    (self expect: (c isDone: cb)) to beFalse.
    "the vblank: the next frame goes, then the callback"
    sim flip.
    (self expect: (self waitFor: [out isReady])) to beTrue.
    self compose.
    (self expect: server frames) to equal: frames + 1.
    (self expect: (self waitFor: [c roundtrip. c isDone: cb])) to beTrue.
    sim flip.
    (self expect: (self waitFor: [out isReady])) to beTrue.
    (self expect: self sameScreen) to beTrue
  ]
  testVtSwitchPausesThenRepaintsEverything [
    | c k win frames |
    self serve: 'wls-vt'.
    self frame.
    c := self client.
    k := self keyboard: c.
    win := self window: c width: 30 height: 20 color: 16rCC2211.
    self frame.
    "a key held when the VT goes is released"
    sim key: 30 pressed: true.
    (self expect: (self waitFor: [c roundtrip. (self keysOf: k on: c) size = 1])) to beTrue.
    sim active: false.
    (self expect: (self waitFor: [out isActive not])) to beTrue.
    (self expect: (self waitFor: [c roundtrip. (self keysOf: k on: c) size = 2])) to beTrue.
    (self expect: (self keysOf: k on: c)) to equal: #(#(30 1) #(30 0)).
    "nothing composed while away"
    c attach: (c buffer: 30 height: 20 color: 16r11CC22) to: win first; damageAll: win first; commit: win first; roundtrip.
    frames := sim frames.
    self compose.
    (self expect: sim frames) to equal: frames.
    "back: the whole output again"
    sim active: true.
    (self expect: (self waitFor: [out isActive])) to beTrue.
    self frame.
    (self expect: (self waitFor: [sim frames > frames])) to beTrue.
    (self expect: self sameScreen) to beTrue.
    (self expect: (sim screen pixelAtX: server shell windows first x + 2 y: server shell windows first y + 2)) to equal: 16r11CC22.
    (self expect: (out log includes: 'VT switched away')) to beTrue
  ]
  testKeysGoThroughTheSeatKeymap [
    | c k |
    self serve: 'wls-keys'.
    c := self client.
    k := self keyboard: c.
    self window: c width: 30 height: 20 color: 16rCC2211.
    "evdev KEY_A is 'a' in us"
    sim key: 30 pressed: true; key: 30 pressed: false.
    (self expect: (self waitFor: [c roundtrip. (self keysOf: k on: c) size = 2])) to beTrue.
    (self expect: (self keysOf: k on: c)) to equal: #(#(30 1) #(30 0)).
    "Shift held: the client sees the modifier and the same key"
    sim key: 42 pressed: true; key: 30 pressed: true; key: 30 pressed: false; key: 42 pressed: false.
    (self expect: (self waitFor: [c roundtrip. (self keysOf: k on: c) size = 6])) to beTrue.
    (self expect: ((self keysOf: k on: c) copyFrom: 3 to: 6)) to equal: #(#(42 1) #(30 1) #(30 0) #(42 0)).
    (self expect: (((c eventsNamed: 'modifiers' on: k) collect: [:m | m arg: 2]) includes: 1)) to beTrue.
    "French layout, in Smalltalk: evdev KEY_Q is 'a'"
    server lock critical: [server seat layout: #fr].
    c roundtrip.
    sim key: 16 pressed: true; key: 16 pressed: false.
    (self expect: (self waitFor: [c roundtrip. (self keysOf: k on: c) size = 8])) to beTrue.
    (self expect: ((self keysOf: k on: c) copyFrom: 7 to: 8)) to equal: #(#(16 1) #(16 0)).
    "a release without a press, a key out of the keymap: nothing"
    sim key: 31 pressed: false; key: 700 pressed: true.
    c roundtrip.
    (self expect: (self keysOf: k on: c) size) to equal: 8.
    (self expect: out isOpen) to beTrue
  ]
  testPointerButtonsAndWheel [
    | c p win w |
    self serve: 'wls-pointer'.
    c := self client.
    p := self pointer: c.
    win := self window: c width: 60 height: 40 color: 16rCC2211.
    w := server shell windows first.
    sim pointerToX: w x + 3 y: w y + 4.
    (self expect: (self waitFor: [server seat pointerX = (w x + 3)])) to beTrue.
    (self expect: (self waitFor: [c roundtrip. (c eventsNamed: 'enter' on: p) notEmpty])) to beTrue.
    "relative motion, in pixels, kept on the output"
    sim motionX: 2 y: 1.
    (self expect: (self waitFor: [server seat pointerX = (w x + 5)])) to beTrue.
    (self expect: server seat pointerY) to equal: w y + 5.
    sim button: 16r110 pressed: true; button: 16r110 pressed: false.
    (self expect: (self waitFor: [c roundtrip. (c eventsNamed: 'button' on: p) size >= 2])) to beTrue.
    (self expect: ((c eventsNamed: 'button' on: p) first arg: 3)) to equal: 16r110.
    "one wheel notch is 15 degrees: half of one gives nothing, the other half one notch"
    sim axis: 0 value: 750.
    c roundtrip.
    (self expect: (c eventsNamed: 'axis' on: p) size) to equal: 0.
    sim axis: 0 value: 750.
    (self expect: (self waitFor: [c roundtrip. (c eventsNamed: 'axis' on: p) size = 1])) to beTrue.
    sim motionX: -100000 y: 100000.
    (self expect: (self waitFor: [server seat pointerX = 0])) to beTrue.
    (self expect: server seat pointerY) to equal: 99
  ]
  testSoftwareCursorIsInTheFrameOnly [
    | bg |
    self serve: 'wls-cursor'.
    out softwareCursor: true.
    sim pointerToX: 10 y: 10.
    (self expect: (self waitFor: [server seat pointerX = 10])) to beTrue.
    self frame.
    bg := out form pixelAtX: 10 y: 10.
    (self expect: (sim screen pixelAtX: 10 y: 10)) to equal: 0.
    (self expect: (sim screen pixelAtX: 11 y: 12)) to equal: 16rFFFFFF.
    (self expect: (out form pixelAtX: 11 y: 12)) to equal: bg.
    "moved: its old place shows the composition again"
    sim pointerToX: 50 y: 60.
    (self expect: (self waitFor: [server seat pointerX = 50])) to beTrue.
    self frame.
    (self expect: (sim screen pixelAtX: 11 y: 12)) to equal: bg.
    (self expect: (sim screen pixelAtX: 50 y: 60)) to equal: 0.
    (self expect: out arrow left) to equal: 50
  ]
  "a malformed message from the helper: WaylandError, never another error"
  testHostileMessagesRaiseWaylandError [
    | bad |
    self serve: 'wls-hostile'.
    bad := {#(1 2). #(). {#output}. #(#key). #(#key 99999 1). #(#key 30 7). #(#button 'x' 1). #(#motion 1 2147483647).
      {#axis. 0. 1. 99}. #(#active 1). {#flipped. -1}. {#device. #added. 'kbd'. #(1)}. {#device. #gone. 'kbd'. #()}.
      {#device. #added. String new: 300 withAll: $a. #()}. {#error. 'helper failed'}. {#hello. 0}. {#checksum. -5}.
      {#key. 30. 1. 1. 1. 1. 1. 1. 1}. {String new: 40 withAll: $k}}.
    bad do: [:m | (self expect: [out handle: m]) to raise: WaylandError].
    "unknown messages of a later version and their arguments: noted, not fatal"
    out handle: #(#later 1 2).
    (self expect: out isOpen) to beTrue
  ]
  testHostileStreamClosesTheOutputAndStopsTheCompositor [
    self serve: 'wls-stream'.
    self frame.
    "a frame header of 4 GiB"
    sim sendRaw: (String withAll: ({255. 255. 255. 255} collect: [:b | Character value: b])).
    (self expect: (self waitFor: [out isOpen not])) to beTrue.
    (self expect: (self waitFor: [server isRunning not])) to beTrue
  ]
  testBadOutputIsRefused [
    {{#(#hello 1 'x'). {#output. 'A'. 0. 10. 60000. 0. 0}}.
     {#(#hello 1 'x'). {#output. 'A'. 9000. 10. 60000. 0. 0}}.
     {#(#hello 1 'x'). {#output. 'A'. 10. 10. 5. 0. 0}}.
     {#(#hello 1 'x'). {#error. 'TakeControl: Device or resource busy'}}.
     {String withAll: ({0. 0. 0. 2. 6. 200} collect: [:b | Character value: b])}} doWithIndex: [:opening :i | | name |
      name := 'wls-bad' , i printString.
      sim := SessionSimulator listenOn: '/tmp/' , name , '-helper' opening: opening.
      (self expect: [WlDrmOutput on: (self connect: name)]) to raise: WaylandError.
      sim close].
    sim := SessionSimulator listenOn: '/tmp/wls-bad-text-helper' opening: {#(#hello 1 'x'). {#error. 'TakeControl: busy'}}.
    (self expect: ([WlDrmOutput on: (self connect: 'wls-bad-text')] on: WaylandError do: [:e | e return: e messageText])) to equal: 'st-session: TakeControl: busy'.
    sim close.
    sim := nil
  ]
]
