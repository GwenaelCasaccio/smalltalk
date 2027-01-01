"The clipboard of the Wayland compositor (epic #616, step 12; docs/wayland.md): selections between
 test clients through pipes (op FD pipe), only the focused client setting or seeing the selection,
 text of the image given to clients and read from them (WlClipboard as the SystemClipboard backend),
 and hostile sources: too many types, a source used twice, one that never writes, one that writes
 bytes that are not text, a stale offer."
TestCase subclass: WlClipboardTest [
  | output server clients |
  setUp [ clients := OrderedCollection new ]
  tearDown [ clients do: [:c | c close]. server isNil ifFalse: [server stop] ]
  serve: aName [
    output := WlHeadlessOutput width: 200 height: 120.
    server := WlServer listenOn: '/tmp/' , aName output: output.
    server beManual; background: 16r101010; start.
    ^server
  ]
  locked: aBlock [ ^server lock critical: aBlock ]
  "a client with a mapped window titled aString and a data device: {client. device}"
  client: aString [
    | c s dev |
    c := WlTestClient connect: server path. clients add: c.
    c bindAll: #('wl_compositor' 'wl_shm' 'xdg_wm_base' 'wl_seat' 'wl_data_device_manager'). c roundtrip.
    dev := c send: 'get_data_device' to: (c at: 'wl_data_device_manager') new: 'wl_data_device' args: {#new. c at: 'wl_seat'}.
    s := c surface. c toplevel: s title: aString. c commit: s; roundtrip.
    c attach: (c buffer: 30 height: 20 color: 16r336699) to: s; damageAll: s; commit: s; roundtrip.
    ^{c. dev}
  ]
  focus: aString [ self locked: [server shell focus: (server shell windows detect: [:w | w title = aString])] ]
  source: c types: types [
    | src |
    src := c send: 'create_data_source' to: (c at: 'wl_data_device_manager') new: 'wl_data_source' args: #(#new).
    types do: [:t | c send: 'offer' to: src args: {t}].
    ^src
  ]
  "the offer of the last selection event on dev (nil: a cleared selection, or none)"
  offerOf: c device: dev [ | e | e := c eventsNamed: 'selection' on: dev. e isEmpty ifTrue: [^nil]. ^(e last arg: 1) = 0 ifTrue: [nil] ifFalse: [e last arg: 1] ]
  typesOf: c offer: anId [ ^((c eventsNamed: 'offer' on: anId) collect: [:m | m arg: 1]) asArray ]
  "the source client answers its send events with aString (and closes the pipe)"
  serve: c text: aString [
    | sends |
    sends := c eventsNamed: 'send'.
    sends do: [:m | | fd | fd := m arg: 2. aString isEmpty ifFalse: [fd writeSome: aString]. fd close].
    sends do: [:m | c events remove: m]
  ]
  "what a receive of anOffer gives c, the source client answering with aString"
  receive: c offer: anOffer type: aType from: src text: aString [
    | p |
    p := Descriptor pipe.
    c send: 'receive' to: anOffer args: {aType. p last}.
    p last close.
    c roundtrip.
    src roundtrip.
    self serve: src text: aString.
    ^self readAll: p first
  ]
  readAll: aDescriptor [
    | out tries |
    out := WriteStream on: String new. tries := 0.
    [ | chunk |
      chunk := aDescriptor readSome: 4096.
      chunk isNil ifTrue: [tries := tries + 1. tries > 500 ifTrue: [aDescriptor close. ^nil]. (Delay forMilliseconds: 2) wait].
      (chunk notNil and: [chunk isEmpty]) ifTrue: [aDescriptor close. ^out contents].
      chunk isNil ifFalse: [out nextPutAll: chunk]] repeat
  ]
  testSelectionBetweenClients [
    | a b src offer |
    self serve: 'wlc-between'.
    a := self client: 'a'. b := self client: 'b'.
    self focus: 'a'. a first roundtrip.
    src := self source: a first types: #('text/plain;charset=utf-8' 'text/html').
    a first send: 'set_selection' to: (a at: 2) args: {src. 1}; roundtrip.
    (self expect: (self locked: [server clipboard source]) notNil) to beTrue.
    "b has no offer until it has the focus"
    b first roundtrip.
    (self expect: (self offerOf: b first device: (b at: 2))) to beNil.
    self focus: 'b'. b first roundtrip.
    offer := self offerOf: b first device: (b at: 2).
    (self expect: offer notNil) to beTrue.
    (self expect: (self typesOf: b first offer: offer)) to equal: #('text/plain;charset=utf-8' 'text/html').
    (self expect: (self receive: b first offer: offer type: 'text/plain;charset=utf-8' from: a first text: 'été')) to equal: 'été'
  ]
  testOnlyTheFocusedClientSetsTheSelection [
    | a b src |
    self serve: 'wlc-focus'.
    a := self client: 'a'. b := self client: 'b'.
    self focus: 'a'.
    src := self source: b first types: #('text/plain').
    b first send: 'set_selection' to: (b at: 2) args: {src. 1}; roundtrip.
    (self expect: (self locked: [server clipboard isEmpty])) to beTrue.
    (self expect: (b first eventsNamed: 'cancelled' on: src) size) to equal: 1
  ]
  testANewSelectionCancelsTheOldAndDestroyClears [
    | a s1 s2 |
    self serve: 'wlc-cancel'.
    a := self client: 'a'.
    self focus: 'a'.
    s1 := self source: a first types: #('text/plain').
    a first send: 'set_selection' to: (a at: 2) args: {s1. 1}; roundtrip.
    s2 := self source: a first types: #('text/plain').
    a first send: 'set_selection' to: (a at: 2) args: {s2. 2}; roundtrip.
    (self expect: (a first eventsNamed: 'cancelled' on: s1) size) to equal: 1.
    (self expect: (self locked: [server clipboard source]) id) to equal: s2.
    a first destroy: s2. a first roundtrip.
    (self expect: (self locked: [server clipboard isEmpty])) to beTrue.
    (self expect: (self offerOf: a first device: (a at: 2))) to beNil
  ]
  "text copied in the image is offered to the focused client; a client's text is pasted in the image"
  testBridgeWithTheImage [
    | a offer src pasted done |
    self serve: 'wlc-bridge'.
    a := self client: 'a'.
    self focus: 'a'.
    server clipboard copy: 'from the image ✓'.
    a first roundtrip.
    offer := self offerOf: a first device: (a at: 2).
    (self expect: (self typesOf: a first offer: offer)) to equal: WlClipboard textTypes.
    (self expect: (self receive: a first offer: offer type: 'UTF8_STRING' from: a first text: '')) to equal: 'from the image ✓'.
    "a client's selection read by the image: the client answers in its own process"
    src := self source: a first types: #('image/png' 'text/plain').
    a first send: 'set_selection' to: (a at: 2) args: {src. 3}; roundtrip.
    done := Semaphore new.
    [a first dispatchUntil: [(a first eventsNamed: 'send') notEmpty]. self serve: a first text: 'from a client'. done signal] fork.
    pasted := server clipboard paste: 2000.
    done wait.
    (self expect: pasted) to equal: 'from a client'
  ]
  "through SystemClipboard, as the desktop copies and pastes"
  testSystemClipboardBackend [
    | a old offer |
    self serve: 'wlc-system'.
    a := self client: 'a'.
    self focus: 'a'.
    old := SystemClipboard backend.
    [SystemClipboard backend: server clipboard.
     (self expect: (SystemClipboard copyNow: 'copied')) to beTrue.
     (self expect: SystemClipboard pasteNow) to equal: 'copied'] ensure: [SystemClipboard backend: old].
    a first roundtrip.
    offer := self offerOf: a first device: (a at: 2).
    (self expect: (self receive: a first offer: offer type: 'text/plain' from: a first text: '')) to equal: 'copied'
  ]
  testHostileSources [
    <timeout: 30000>
    | a src p old |
    self serve: 'wlc-hostile'.
    a := self client: 'a'.
    self focus: 'a'.
    "a source that never writes: the paste gives up"
    src := self source: a first types: #('text/plain').
    a first send: 'set_selection' to: (a at: 2) args: {src. 1}; roundtrip.
    (self expect: (server clipboard paste: 200)) to beNil.
    "(the pipe of that paste, closed by the client at last)"
    a first roundtrip.
    (self expect: (a first eventsNamed: 'send') size) to equal: 1.
    self serve: a first text: ''.
    "bytes that are not text"
    [a first dispatchUntil: [(a first eventsNamed: 'send') notEmpty]. self serve: a first text: (String with: (Character value: 0) with: $x)] fork.
    (self expect: (server clipboard paste: 2000)) to beNil.
    "no text type"
    src := self source: a first types: #('image/png').
    a first send: 'set_selection' to: (a at: 2) args: {src. 2}; roundtrip.
    (self expect: (server clipboard paste: 200)) to beNil.
    "a stale offer receives nothing: its pipe is closed at once"
    old := self offerOf: a first device: (a at: 2).
    src := self source: a first types: #('text/plain').
    a first send: 'set_selection' to: (a at: 2) args: {src. 3}; roundtrip.
    p := Descriptor pipe.
    a first send: 'receive' to: old args: {'image/png'. p last}.
    p last close.
    a first roundtrip.
    (self expect: (self readAll: p first)) to equal: ''.
    "a source used twice"
    a first send: 'set_selection' to: (a at: 2) args: {0. 4}; roundtrip.
    a first send: 'set_selection' to: (a at: 2) args: {src. 5}; roundtrip.
    (self expect: a first error notNil) to beTrue.
    (self expect: (a first error at: 3)) to equal: 'wayland: the source was already used'
  ]
  testTooManyTypes [
    | a src |
    self serve: 'wlc-types'.
    a := self client: 'a'.
    src := self source: a first types: ((1 to: WlClipboard maxTypes + 1) collect: [:i | 'type/' , i printString]).
    a first roundtrip.
    (self expect: (a first error at: 3)) to equal: 'wayland: too many MIME types'.
    (self expect: a first isClosed) to beTrue
  ]
]
