"The session helper in C against the VM (issue #672): st --test ffi/tests/session.st (ffi/test.sh; the
 helper: $ST_SESSION, else ffi/st-session). Its fake mode (--fake WxH) has no logind, no DRM and no
 input devices: two memory buffers flipped by a timer. The VM's frames go through the shared memory
 and the helper's double buffering: the front buffer's checksum equals the composed Form after each
 flip; frames pace on flips; a fake VT switch pauses and resumes; injected input comes back through
 the helper to the seat. Only Unix sockets in the runtime directory (or /tmp) are made."
TestCase subclass: SessionHelperTest [
  | out server |
  SessionHelperTest class >> defaultTimeoutMs [ ^120000 ]
  setUp [
    out := WlDrmOutput launch: #('--fake' '320x200' '--refresh' '100000').
    out softwareCursor: false
  ]
  tearDown [
    server isNil ifFalse: [server isRunning ifTrue: [server stop]].
    out close
  ]
  waitFor: aBlock [ | t | t := Delay millisecondClock + 10000. [aBlock value or: [Delay millisecondClock > t]] whileFalse: [(Delay forMilliseconds: 5) wait]. ^aBlock value ]
  serve [
    server := WlServer listenOn: (Platform current waylandRuntimeDirectory ifNil: ['/tmp']) , '/st-session-test-' , (Crypto randomHex: 4) output: out.
    server beManual; background: 16r203040; start.
    out attach: server
  ]
  remoteChecksum [ out requestChecksum. self waitFor: [out remoteChecksum notNil]. ^out remoteChecksum ]
  present: aRect [ | n | n := out flips. out present: {aRect}. ^self waitFor: [out flips > n] ]
  testOutputOfTheFakeHelper [
    (self expect: {out name. out width. out height. out refresh. out helperVersion}) to equal: #('FAKE-1' 320 200 100000 1).
    (self expect: out isReady) to beTrue
  ]
  testFramesThroughDoubleBuffering [
    out attach: nil.
    out form fill: out form bounds color: 16r336699.
    (self expect: (self present: out form bounds)) to beTrue.
    (self expect: self remoteChecksum) to equal: (DisplaySimulator checksumOf: out form).
    "two small updates: the second buffer must get the first one's rows too"
    out form fill: (Rect x: 10 y: 10 width: 30 height: 20) color: 16rCC2211.
    self present: (Rect x: 10 y: 10 width: 30 height: 20).
    out form fill: (Rect x: 200 y: 150 width: 50 height: 40) color: 16r11CC22.
    self present: (Rect x: 200 y: 150 width: 50 height: 40).
    (self expect: self remoteChecksum) to equal: (DisplaySimulator checksumOf: out form).
    out form fill: (Rect x: 0 y: 199 width: 320 height: 1) color: 16rFFFFFF.
    self present: (Rect x: 0 y: 199 width: 320 height: 1).
    (self expect: self remoteChecksum) to equal: (DisplaySimulator checksumOf: out form)
  ]
  testFakeVtSwitchPausesAndResumes [
    out attach: nil.
    out send: #(#fakeActive false).
    (self expect: (self waitFor: [out isActive not])) to beTrue.
    (self expect: out isReady) to beFalse.
    out send: #(#fakeActive true).
    (self expect: (self waitFor: [out isActive])) to beTrue.
    out form fill: out form bounds color: 16r445566.
    self present: out form bounds.
    (self expect: self remoteChecksum) to equal: (DisplaySimulator checksumOf: out form)
  ]
  testInjectedInputReachesTheSeat [
    self serve.
    out send: #(#inject #(#motionAbsolute 40 30)).
    (self expect: (self waitFor: [server seat pointerX = 40])) to beTrue.
    out send: #(#inject #(#motion 512 -256)).
    (self expect: (self waitFor: [server seat pointerX = 42])) to beTrue.
    (self expect: server seat pointerY) to equal: 29.
    "a hostile event through the helper closes the output"
    out send: #(#inject #(#key 99999 1)).
    (self expect: (self waitFor: [out isOpen not])) to beTrue
  ]
]
