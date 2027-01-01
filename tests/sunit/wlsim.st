"Simulated Wayland peers and transcripts (epic #616, step 3; st/kernel/88-waylandsim.st): the session
 recorded against weston headless (tests/wayland/weston-basic.wlrec, tests/wayland/record.sh)
 decoded by the codec and replayed byte for byte to the scripted client, which records the same
 transcript again; a client that differs is caught at the first differing byte, a missing
 descriptor is caught, and malformed transcripts raise only WaylandError."
TestCase subclass: WlSimTest [
  | replay client |
  tearDown [ client isNil ifFalse: [client close]. replay isNil ifFalse: [replay close] ]
  transcript [ ^WlTranscript fromBytes: (Fs read: '/wayland/weston-basic.wlrec') ]
  waitDone [ | n | n := 0. [replay isDone or: [n > 400]] whileFalse: [(Delay forMilliseconds: 5) wait. n := n + 1] ]
  testTranscriptIsDecodedByTheCodec [
    | t cs ss |
    t := self transcript.
    cs := t messagesOf: $C.
    ss := t messagesOf: $S.
    (self expect: (cs copyFrom: 1 to: 3)) to equal: #('1.get_registry(2)' '1.sync(3)' '2.bind(1, ''wl_compositor'', 5, 4)').
    (self expect: (cs includes: '5.create_pool(7, 12288, 12288)')) to beTrue.
    (self expect: (cs includes: '7.create_buffer(10, 0, 64, 48, 256, 1)')) to beTrue.
    (self expect: (ss includes: '2.global(18, ''xdg_wm_base'', 5)')) to beTrue.
    (self expect: (ss includes: '8.configure(1)')) to beTrue.
    (self expect: (ss includes: '10.release()')) to beTrue.
    (self expect: ((t framesOf: $C) detect: [:f | (f at: 3) notEmpty]) last) to equal: #(12288)
  ]
  "the scripted session against the replayed compositor: same report as against weston, no
   difference, and the transcript the client records is the original one"
  testWestonSessionReplaysIdentically [
    | t rec lines |
    t := self transcript.
    replay := WlReplayServer listenOn: '/tmp/wl-replay' transcript: t.
    rec := WriteStream on: String new.
    client := WlTestClient connect: '/tmp/wl-replay' recordTo: rec.
    lines := WlDemo runOn: client.
    self waitDone.
    (self expect: lines) to equal: #('core globals: true' 'xrgb8888: true' 'configured and acknowledged: true' 'frame done: true' 'error: nil').
    (self expect: replay failure) to beNil.
    (self expect: rec contents) to equal: (Fs read: '/wayland/weston-basic.wlrec')
  ]
  testReplayCatchesADifferentRequest [
    replay := WlReplayServer listenOn: '/tmp/wl-replay2' transcript: self transcript.
    client := WlTestClient connect: '/tmp/wl-replay2'.
    client roundtrip.
    "the replay closes the connection at the first difference: sending after it may fail"
    [client bindAll: #('wl_compositor' 'xdg_wm_base'). client roundtrip] on: NetError do: [:e | e return: nil].
    client close.
    self waitDone.
    "bind of xdg_wm_base where wl_shm was bound: the size in the header differs"
    (self expect: ((replay failure startsWith: 'frame ') and: [replay failure endsWith: ' differs at byte 7'])) to beTrue
  ]
  "a request that should carry a descriptor and does not"
  testReplayCatchesAMissingDescriptor [
    | t frames |
    t := self transcript.
    frames := t frames collect: [:f | (f at: 3) isEmpty ifTrue: [f] ifFalse: [{f first. f at: 2. #(12288 12288)}]].
    replay := WlReplayServer listenOn: '/tmp/wl-replay3' transcript: (WlTranscript basicNew setFrames: frames).
    client := WlTestClient connect: '/tmp/wl-replay3'.
    [WlDemo runOn: client] on: NetError do: [:e | e return: nil].
    self waitDone.
    (self expect: (replay failure endsWith: '1 descriptors instead of 2')) to beTrue
  ]
  testMalformedTranscriptsRaiseOnlyWaylandError [
    | good |
    good := Fs read: '/wayland/weston-basic.wlrec'.
    {'' . 'WLREC2' , (String with: (Character value: 10)).
     good copyFrom: 1 to: good size - 1.
     WlTranscript magic , 'X' , (String new: 8 withAll: (Character value: 0)).
     WlTranscript magic , 'C' , (String with: (Character value: 29)).
     WlTranscript magic , 'C' , (String with: (Character value: 0)) , (String new: 4 withAll: (Character value: 255)).
     WlTranscript magic , (WlTranscript frame: $C bytes: 'abc' fdSizes: #())}
      do: [:bytes |
        (self expect: ([(WlTranscript fromBytes: bytes) messagesOf: $C. #accepted] on: WaylandError do: [:e | e return: #refused]))
          to equal: #refused]
  ]
  "the version check of bind is the interface's; a typed new id takes its parent's version (a
   wl_callback of a wl_surface of version 5)"
  testNewIdsTakeTheirParentsVersion [
    | c cb |
    c := WlConnection side: #client protocol: WlProtocol standard.
    c register: 3 as: 'wl_surface' version: 5.
    cb := c send: 'frame' to: 3 new: 'wl_callback' args: #(#new).
    (self expect: (c versionOf: cb)) to equal: 5.
    c register: 4 as: 'wl_registry' version: 1.
    (self expect: ([c send: 'bind' to: 4 new: 'wl_shm' args: {1. 'wl_shm'. 3. #new}. #sent] on: WaylandError do: [:e | e return: e messageText]))
      to equal: 'wayland: wl_shm version 3 unsupported'
  ]
]
