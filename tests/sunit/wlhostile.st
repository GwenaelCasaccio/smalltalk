"Hostile clients of the Wayland compositor (epic #616, step 11; docs/wayland.md, threat model): the
 limits one by one (objects, surfaces, pools and their bytes, queued descriptors, request rate, title
 and app id lengths, nested popups), each a wl_display.error that disconnects that client only while
 another one keeps working; memory that cannot be read; input that never reaches an unfocused client."
TestCase subclass: WlHostileTest [
  | output server clients |
  setUp [ clients := OrderedCollection new ]
  tearDown [ clients do: [:c | c close]. server isNil ifFalse: [server stop] ]
  serve: aName [
    output := WlHeadlessOutput width: 200 height: 120.
    server := WlServer listenOn: '/tmp/' , aName output: output.
    server beManual; background: 16r101010; start.
    ^server
  ]
  client [ | c | c := WlTestClient connect: server path. clients add: c. c bindAll: #('wl_compositor' 'wl_shm' 'xdg_wm_base' 'wl_seat'). c roundtrip. ^c ]
  locked: aBlock [ ^server lock critical: aBlock ]
  "c got wl_display.error with this text and is disconnected; a well-behaved client still works"
  assertRefused: c text: aString [
    "the error may come after the answer of the first sync; the second finds the connection closed"
    2 timesRepeat: [[c roundtrip] on: NetError do: [:e | e return: nil]].
    (self expect: c error notNil) to beTrue.
    (self expect: (c error at: 3)) to equal: aString.
    (self expect: c isClosed) to beTrue.
    self assertOthersWork
  ]
  assertOthersWork [
    | ok s |
    ok := self client.
    s := ok surface.
    ok attach: (ok buffer: 10 height: 10 color: 16r00AA00) to: s; damageAll: s; commit: s.
    (self expect: ok roundtrip) to beTrue.
    (self expect: ok error) to beNil
  ]
  testTooManyObjects [
    <timeout: 60000>
    | c |
    self serve: 'wlh-objects'.
    c := self client.
    "regions are the cheapest objects"
    WlServer maxObjects timesRepeat: [c send: 'create_region' to: (c at: 'wl_compositor') new: 'wl_region' args: #(#new)].
    self assertRefused: c text: 'wayland: too many objects'
  ]
  testTooManySurfaces [
    <timeout: 60000>
    | c |
    self serve: 'wlh-surfaces'.
    c := self client.
    WlServer maxSurfaces + 1 timesRepeat: [c surface].
    self assertRefused: c text: 'wayland: too many surfaces'
  ]
  testTooManyPoolsAndBytes [
    <timeout: 60000>
    | c big |
    self serve: 'wlh-pools'.
    c := self client.
    WlServer maxPools + 1 timesRepeat: [c buffer: 1 height: 1 color: 0].
    self assertRefused: c text: 'wayland: too many pools'.
    "declared bytes: pools of 1 GiB (a declared size is all the client asks; reads stay within it)"
    c := self client.
    big := Descriptor sharedMemory: 4096.
    3 timesRepeat: [c send: 'create_pool' to: (c at: 'wl_shm') new: 'wl_shm_pool' args: {#new. big. 1073741824}].
    self assertRefused: c text: 'wayland: pools too large'.
    big close
  ]
  "a pool whose descriptor the compositor can no longer read: an error of that client"
  testUnreadableMemory [
    | c s b pool |
    self serve: 'wlh-unreadable'.
    c := self client.
    s := c surface.
    b := c buffer: 8 height: 8 color: 16rFF0000.
    c roundtrip.
    pool := self locked: [(server clients detect: [:k | (k resources detect: [:r | r isKindOf: WlShmPoolRes] ifNone: [nil]) notNil]) resources detect: [:r | r isKindOf: WlShmPoolRes]].
    self locked: [pool fd close].
    c attach: b to: s; damageAll: s; commit: s.
    self assertRefused: c text: 'wayland: buffer memory cannot be read'.
    (self expect: (server log anySatisfy: [:l | l startsWith: 'compositor error'])) to beFalse
  ]
  testRequestRate [
    | c |
    self serve: 'wlh-rate'.
    server requestRate: 50.
    c := self client.
    [300 timesRepeat: [c send: 'sync' to: 1 new: 'wl_callback' args: #(#new)]] on: NetError do: [:e | e return: nil].
    self assertRefused: c text: 'wayland: too many requests'
  ]
  testQueuedDescriptors [
    | c s mems commit |
    self serve: 'wlh-fds'.
    c := self client.
    s := c surface. c roundtrip.
    mems := (1 to: 29) collect: [:i | Descriptor sharedMemory: 64].
    "descriptors attached to requests that take none (wl_surface.commit, written by hand)"
    commit := WlWriter new u32: s; u32: (8 bitShift: 16) + 6; contents.
    c connection socket send: commit fds: (mems copyFrom: 1 to: 20).
    c connection socket send: commit fds: (mems copyFrom: 21 to: 29).
    self assertRefused: c text: 'wayland: too many descriptors'.
    mems do: [:m | m close]
  ]
  "titles and app ids are bounded by the codec's message size: the longest that fits is accepted,
   a longer one cannot even be written"
  testTitleAndAppIdLengths [
    | c s xt w |
    self serve: 'wlh-title'.
    c := self client.
    s := c surface. xt := c toplevel: s title: (String new: 4000 withAll: $a).
    c send: 'set_app_id' to: (xt at: 2) args: {String new: 4000 withAll: $b}.
    c commit: s; roundtrip.
    c attach: (c buffer: 20 height: 20 color: 16r777777) to: s; damageAll: s; commit: s; roundtrip.
    (self expect: c error) to beNil.
    w := self locked: [server shell windows first].
    (self expect: w title size) to equal: 4000.
    (self expect: w appId size) to equal: 4000.
    (self expect: [c send: 'set_title' to: (xt at: 2) args: {String new: 5000 withAll: $a}]) to raise: WaylandError
  ]
  testPopupDepth [
    <timeout: 60000>
    | c s xt parent |
    self serve: 'wlh-popups'.
    c := self client.
    s := c surface. xt := c toplevel: s title: 'w'.
    c commit: s; roundtrip.
    c attach: (c buffer: 20 height: 20 color: 16r777777) to: s; damageAll: s; commit: s; roundtrip.
    parent := xt first.
    WlServer maxPopupDepth + 1 timesRepeat: [ | ps pos xs |
      ps := c surface.
      pos := c send: 'create_positioner' to: (c at: 'xdg_wm_base') new: 'xdg_positioner' args: #(#new).
      c send: 'set_size' to: pos args: #(10 10).
      c send: 'set_anchor_rect' to: pos args: #(0 0 5 5).
      xs := c send: 'get_xdg_surface' to: (c at: 'xdg_wm_base') new: 'xdg_surface' args: {#new. ps}.
      "the compositor may have disconnected it already"
      [c send: 'get_popup' to: xs new: 'xdg_popup' args: {#new. parent. pos}.
       c commit: ps; roundtrip] on: NetError do: [:e | e return: nil].
      parent := xs].
    self assertRefused: c text: 'wayland: popups nested too deep'
  ]
  "keys go to the focused client only; a client never sees another's keys or pointer"
  testInputIsolation [
    | a b sa sb ka kb pa pb wa |
    self serve: 'wlh-input'.
    a := self client. b := self client.
    ka := a send: 'get_keyboard' to: (a at: 'wl_seat') new: 'wl_keyboard' args: #(#new).
    kb := b send: 'get_keyboard' to: (b at: 'wl_seat') new: 'wl_keyboard' args: #(#new).
    pb := b send: 'get_pointer' to: (b at: 'wl_seat') new: 'wl_pointer' args: #(#new).
    sa := a surface. wa := a toplevel: sa title: 'a'. a commit: sa; roundtrip.
    a attach: (a buffer: 40 height: 30 color: 16rAA0000) to: sa; damageAll: sa; commit: sa; roundtrip.
    sb := b surface. b toplevel: sb title: 'b'. b commit: sb; roundtrip.
    b attach: (b buffer: 40 height: 30 color: 16r00AA00) to: sb; damageAll: sb; commit: sb; roundtrip.
    "b was mapped last: focused; then a"
    self locked: [server shell focus: (server shell windows detect: [:w | w title = 'a'])].
    self locked: [server seat keyName: 'q' codepoint: 113 pressed: true. server seat keyName: 'q' codepoint: 113 pressed: false].
    a roundtrip. b roundtrip.
    (self expect: (a eventsNamed: 'key' on: ka) size) to equal: 2.
    (self expect: ((b eventsNamed: 'key' on: kb) size)) to equal: 0.
    "the pointer over a only: b has no motion"
    self locked: [ | w | w := server shell windows detect: [:k | k title = 'a']. server seat pointerX: w x + 2 y: w y + 2].
    b roundtrip.
    (self expect: ((b eventsNamed: 'motion' on: pb) size)) to equal: 0
  ]
]
