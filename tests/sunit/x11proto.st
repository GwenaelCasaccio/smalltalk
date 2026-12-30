"X11 client protocol (epic #560, step 1; st/kernel/88-x11.st): request encoding against expected
 bytes, decoding of setups, events, errors and replies, the 16-bit sequence wrap-around, XID
 exhaustion, truncated and oversized input (only X11Error), Xauthority files, DISPLAY forms and
 property decoders. A capture server on a MemNet Unix socket answers the setup, then records what the
 client sends and plays the replies the test gives it."
Object subclass: X11CaptureServer [
  | listener socket ready reply |
  X11CaptureServer class >> listenOn: aPath mask: m [ ^self listenOn: aPath reply: (X11Setup replyBase: 16r400000 mask: m root: 16r100 width: 640 height: 480 visual: 16r21 vendor: 'capture') ]
  X11CaptureServer class >> listenOn: aPath reply: aString [ ^self basicNew setPath: aPath reply: aString ]
  setPath: aPath reply: aString [
    reply := aString. ready := Semaphore new.
    listener := ServerSocket listenOnUnix: aPath.
    [socket := listener accept. socket receive: 12. socket send: reply. ready signal] fork
  ]
  "the next n bytes sent by the client"
  take: n [ ^socket receive: n ]
  answer: aString [ socket send: aString ]
  close [ socket isNil ifFalse: [socket close]. listener close ]
  "a reply message (32 bytes and more) for a 16-bit sequence"
  X11CaptureServer class >> reply: seq data: d body: aString [
    | w b |
    b := aString , (String new: (24 - aString size max: 0) withAll: (Character value: 0)).
    w := X11Writer new.
    w u8: 1; u8: d; u16: seq; u32: (b size - 24 + 3) // 4; bytes: b.
    w zeros: ((b size - 24 + 3) // 4 * 4) - (b size - 24).
    ^w contents
  ]
  X11CaptureServer class >> error: code seq: seq resource: r major: m [
    | w |
    w := X11Writer new. w u8: 0; u8: code; u16: seq; u32: r; u16: 0; u8: m; zeros: 21. ^w contents
  ]
]

"a connection that slips its GetInputFocus every 10 void requests (instead of 65000)"
X11Connection subclass: X11SyncTestConnection [
  syncEvery [ ^10 ]
]

TestCase subclass: X11ProtocolTest [
  | server conn |
  tearDown [ conn isNil ifFalse: [conn close]. server isNil ifFalse: [server close] ]
  connect: aPath mask: m [
    server := X11CaptureServer listenOn: aPath mask: m.
    conn := X11Connection openUnix: aPath.
    ^conn
  ]
  hex: aString [
    | s t |
    s := WriteStream on: (String new: aString size // 2).
    t := aString reject: [:c | c = $ ].
    1 to: t size by: 2 do: [:i | s nextPut: (Character value: (Integer readFrom: (t copyFrom: i to: i + 1) radix: 16))].
    ^s contents
  ]
  testSetupIsDecoded [
    | c s |
    c := self connect: '/tmp/x11p-setup' mask: 16r1FFFFF.
    s := c setup.
    (self expect: s vendor) to equal: 'capture'.
    (self expect: s resourceBase) to equal: 16r400000.
    (self expect: s maxRequestLength) to equal: 65535.
    (self expect: {s minKeycode. s maxKeycode}) to equal: #(8 255).
    (self expect: c root) to equal: 16r100.
    (self expect: {c screen width. c screen height. c screen rootDepth}) to equal: #(640 480 24).
    (self expect: c screen rootVisualObject isTrueColorBGRX) to beTrue.
    (self expect: (s supportsFormPixels: c screen)) to beTrue.
    (self expect: (s bitsPerPixelOf: 24)) to equal: 32
  ]
  "each request against its bytes"
  testRequestEncoding [
    | c w f |
    c := self connect: '/tmp/x11p-enc' mask: 16r1FFFFF.
    w := c createWindowIn: c root x: 1 y: 2 width: 3 height: 4 border: 0 attributes: {#eventMask -> 16r20000. #backgroundPixel -> 16rAABBCC}.
    (self expect: w) to equal: 16r400001.
    (self expect: (server take: 40)) to equal: (self hex: '01000A00 01004000 00010000 01000200 03000400 00000100 00000000 02080000 CCBBAA00 00000200').
    c mapWindow: w.
    (self expect: (server take: 8)) to equal: (self hex: '08000200 01004000').
    c configure: w values: {#y -> -2. #x -> 10}.
    (self expect: (server take: 20)) to equal: (self hex: '0C000500 01004000 03000000 0A000000 FEFFFFFF').
    c changeProperty: w atom: 39 type: 31 format: 8 data: 'abc'.
    (self expect: (server take: 28)) to equal: (self hex: '12000700 01004000 27000000 1F000000 08000000 03000000 61626300').
    c internAtomAsync: 'WM_STATE'.
    (self expect: (server take: 16)) to equal: (self hex: '10000400 08000000') , 'WM_STATE'.
    c sendClientMessage: 300 to: w data: #(1 2).
    (self expect: (server take: 44)) to equal: (self hex: '19000B00 01004000 00000000 21200000 01004000 2C010000 01000000 02000000') , (String new: 12 withAll: (Character value: 0)).
    f := Form width: 2 height: 1 color: 16r112233.
    c putForm: f rect: f bounds gc: 7 on: w x: 3 y: 4.
    (self expect: (server take: 24)) to equal: (self hex: '48020800 01004000 07000000 02000100 03000400 00180000').
    (self expect: ((server take: 8) asArray collect: [:ch | ch value])) to equal: (f bits asArray).
    c changeProperty: w atom: 40 type: 41 format: 32 data: #(1 16rFFFFFFFF).
    (self expect: (server take: 32)) to equal: (self hex: '12000800 01004000 28000000 29000000 20000000 02000000 01000000 FFFFFFFF').
    (self expect: c sequence) to equal: 8
  ]
  "a request larger than the server's maximum is refused before sending"
  testOversizedRequestIsRefused [
    | c |
    c := self connect: '/tmp/x11p-big' mask: 16r1FFFFF.
    (self expect: [c changeProperty: c root atom: 39 type: 31 format: 8 data: (String new: 262140)]) to raise: X11Error.
    (self expect: c sequence) to equal: 0
  ]
  testRepliesErrorsAndEvents [
    | c p q ev e |
    c := self connect: '/tmp/x11p-reply' mask: 16r1FFFFF.
    p := c internAtomAsync: 'FOO'.
    q := c getGeometryAsync: 16r999.
    c mapWindow: 16r998.
    server take: 12 + 8 + 8.
    server answer: (X11CaptureServer reply: 1 data: 0 body: (self hex: '2C010000')).
    server answer: (X11CaptureServer error: 9 seq: 2 resource: 16r999 major: 14).
    server answer: (X11CaptureServer error: 3 seq: 3 resource: 16r998 major: 8).
    server answer: ((X11Event type: #ConfigureNotify fields: {#window -> 5. #x -> -7. #width -> 30}) sequence: 3; bytes).
    (self expect: p value) to equal: 300.
    (self expect: (c internAtom: 'FOO')) to equal: 300.
    e := [q value. nil] on: X11BadDrawable do: [:x | x return: x].
    (self expect: e notNil) to beTrue.
    (self expect: {e code. e resource. e majorOpcode. e sequence}) to equal: #(9 16r999 14 2).
    ev := c nextEventTimeoutMs: 1000.
    (self expect: ev isError) to beTrue.
    (self expect: {ev at: #errorCode. ev at: #resource. ev at: #majorOpcode}) to equal: #(3 16r998 8).
    ev := c nextEventTimeoutMs: 1000.
    (self expect: {ev type. ev window. ev x. ev width. ev isSent}) to equal: #(#ConfigureNotify 5 -7 30 false).
    (self expect: (c nextEventTimeoutMs: 10)) to beNil
  ]
  "16-bit sequences on the wire, 64-bit sequences in the connection"
  testSequenceWrapsAround [
    | c ps |
    c := self connect: '/tmp/x11p-wrap' mask: 16r1FFFFF.
    c sequence: 65533.
    ps := #('A' 'B' 'C') collect: [:n | c internAtomAsync: n].
    (self expect: (ps collect: [:p | p sequence])) to equal: #(65534 65535 65536).
    server take: 3 * 12.
    server answer: (X11CaptureServer reply: 65534 data: 0 body: (self hex: '64000000')).
    server answer: (X11CaptureServer reply: 65535 data: 0 body: (self hex: '65000000')).
    server answer: (X11CaptureServer reply: 0 data: 0 body: (self hex: '66000000')).
    (self expect: (ps collect: [:p | p value])) to equal: #(100 101 102)
  ]
  "65000 void requests in a row slip a GetInputFocus in, so the widening never slips"
  testManyVoidRequestsSlipASync [
    | c |
    server := X11CaptureServer listenOn: '/tmp/x11p-sync' mask: 16r1FFFFF.
    c := conn := X11SyncTestConnection openUnix: '/tmp/x11p-sync'.
    1 to: 11 do: [:i | c mapWindow: 16r400001].
    (self expect: c sequence) to equal: 12.
    server take: 10 * 8.
    (self expect: (server take: 4)) to equal: (self hex: '2B000100')
  ]
  testResourceIdsRunOut [
    | c ids |
    c := self connect: '/tmp/x11p-xid' mask: 16r3.
    ids := (1 to: 3) collect: [:i | c newId].
    (self expect: ids) to equal: #(16r400001 16r400002 16r400003).
    (self expect: [c newId]) to raise: X11Error.
    c freeId: 16r400002.
    (self expect: c newId) to equal: 16r400002.
    (self expect: [c newId]) to raise: X11Error
  ]
  testRefusedSetup [
    | w |
    w := X11Writer new. w u8: 0; u8: 6; u16: 11; u16: 0; u16: 2; bytes: 'denied'; pad.
    server := X11CaptureServer listenOn: '/tmp/x11p-refused' reply: w contents.
    (self expect: ([X11Connection openUnix: '/tmp/x11p-refused'] on: X11Error do: [:e | e return: e messageText])) to equal: 'x11: connection refused: denied'
  ]
  "a setup cut anywhere, or announcing more than it holds, raises X11Error only"
  testTruncatedAndForgedSetups [
    | good bad |
    good := X11Setup replyBase: 16r400000 mask: 16r1FFFFF root: 16r100 width: 64 height: 48 visual: 16r21 vendor: 'v'.
    (self expect: (X11Setup decode: good) vendor) to equal: 'v'.
    1 to: good size - 1 do: [:n |
      (self expect: ([X11Setup decode: (good copyFrom: 1 to: n)] on: X11Error do: [:e | e return: #refused])) to equal: #refused].
    bad := good copy. bad at: 8 + 21 put: (Character value: 255).
    (self expect: [X11Setup decode: bad]) to raise: X11Error.
    bad := good copy. bad at: 8 + 17 put: (Character value: 255); at: 8 + 18 put: (Character value: 255).
    (self expect: [X11Setup decode: bad]) to raise: X11Error.
    bad := good copy. bad at: 8 + 9 put: (Character value: 0); at: 8 + 10 put: (Character value: 0); at: 8 + 11 put: (Character value: 0); at: 8 + 12 put: (Character value: 0).
    (self expect: [X11Setup decode: bad]) to raise: X11Error
  ]
  testEventDecoding [
    | raw e |
    raw := self hex: '97000201 00010000 01004000 00000000 FEFF0500 64003200 00000F00 00000000'.
    e := X11Event decode: raw.
    (self expect: {e type. e isSent. e sequence. e parent. e window. e x. e y. e width. e height. e at: #valueMask}) to equal: #(#ConfigureRequest true 16r102 16r100 16r400001 -2 5 100 50 15).
    (self expect: e bytes) to equal: raw.
    (self expect: (X11Event decode: (String new: 32 withAll: (Character value: 120))) type) to equal: #Unknown.
    (self expect: [X11Event decode: (String new: 31)]) to raise: X11Error.
    (self expect: [X11Event decode: (String new: 33)]) to raise: X11Error.
    (self expect: [X11Event type: #NoSuchEvent fields: #()]) to raise: X11Error.
    e := X11Event type: #ClientMessage fields: {#format -> 32. #window -> 9. #messageType -> 77. #data -> (self hex: '01000000 02000000')}.
    (self expect: (X11Event decode: e bytes) data32) to equal: #(1 2 0 0 0)
  ]
  "a reply longer than the limit breaks the connection: every waiter gets X11ConnectionClosed"
  testOversizedReplyBreaksTheConnection [
    | c p q w |
    c := self connect: '/tmp/x11p-huge' mask: 16r1FFFFF.
    c maxReplyBytes: 1000.
    p := c queryTreeAsync: c root.
    q := c queryTreeAsync: c root.
    server take: 16.
    w := X11Writer new. w u8: 1; u8: 0; u16: 1; u32: 16r10000000; zeros: 24.
    server answer: w contents.
    (self expect: [p value]) to raise: X11ConnectionClosed.
    (self expect: [q value]) to raise: X11ConnectionClosed.
    (self expect: c isClosed) to beTrue.
    (self expect: [c mapWindow: 1]) to raise: X11ConnectionClosed.
    (self expect: (c nextEventTimeoutMs: 10)) to beNil
  ]
  "the server goes away while requests wait"
  testClosedServerWakesWaiters [
    | c p |
    c := self connect: '/tmp/x11p-gone' mask: 16r1FFFFF.
    p := c getInputFocusAsync.
    server take: 4.
    server close. server := nil.
    (self expect: [p value]) to raise: X11ConnectionClosed.
    (self expect: c nextEvent) to beNil
  ]
  "no reply in time: X11Timeout, and the connection stays usable"
  testRoundTripTimesOut [
    | c p |
    c := self connect: '/tmp/x11p-slow' mask: 16r1FFFFF.
    p := c getInputFocusAsync.
    (self expect: [p valueTimeoutMs: 50]) to raise: X11Timeout.
    server take: 4.
    server answer: (X11CaptureServer reply: 1 data: 1 body: (self hex: '05000000')).
    (self expect: (p valueTimeoutMs: 1000)) to equal: #(5 1)
  ]
  "property replies: a length beyond the message is refused"
  testPropertyReplyBounds [
    | r w |
    w := X11Writer new. w u8: 1; u8: 32; u16: 1; u32: 2; u32: 6; u32: 0; u32: 2; zeros: 12; u32: 7; u32: 8.
    r := X11Connection decodeProperty: (X11Reply on: w contents).
    (self expect: {r type. r format. r cardinals. r isTruncated}) to equal: #(6 32 #(7 8) false).
    w := X11Writer new. w u8: 1; u8: 32; u16: 1; u32: 2; u32: 6; u32: 0; u32: 16r40000000; zeros: 12; u32: 7; u32: 8.
    (self expect: [X11Connection decodeProperty: (X11Reply on: w contents)]) to raise: X11Error.
    w := X11Writer new. w u8: 1; u8: 7; u16: 1; u32: 0; u32: 6; u32: 0; u32: 0; zeros: 12.
    (self expect: [X11Connection decodeProperty: (X11Reply on: w contents)]) to raise: X11Error
  ]
  testPropertyDecoders [
    | p h s |
    p := X11Property type: 31 format: 8 value: 'caf' , (String with: (Character value: 233)) bytesAfter: 0.
    (self expect: (p textWithUtf8: 300)) to equal: 'café'.
    p := X11Property type: 300 format: 8 value: 'café' bytesAfter: 0.
    (self expect: (p textWithUtf8: 300)) to equal: 'café'.
    p := X11Property type: 31 format: 8 value: 'xterm' , (String with: (Character value: 0)) , 'XTerm' , (String with: (Character value: 0)) bytesAfter: 0.
    (self expect: p strings) to equal: #('xterm' 'XTerm').
    (self expect: p cardinals) to equal: #().
    h := X11WmHints fromProperty: (X11Property type: 35 format: 32 value: (self hex: '03000000 00000000 03000000') bytesAfter: 0).
    (self expect: {h input. h initialState. h isUrgent}) to equal: #(false 3 false).
    (self expect: (X11WmHints fromProperty: (X11Property type: 35 format: 8 value: 'x' bytesAfter: 0))) to beNil.
    s := X11SizeHints fromProperty: (X11Property type: 41 format: 32
      value: (self bytes32: #(16r170 0 0 0 0 100 50 400 300 10 5 0 0 0 0 20 10 0)) bytesAfter: 0).
    (self expect: (s constrainWidth: 147 height: 83)) to equal: #(140 80).
    (self expect: (s constrainWidth: 1000 height: 1000)) to equal: #(400 300).
    (self expect: (s constrainWidth: 1 height: 1)) to equal: #(100 50).
    s := X11SizeHints fromProperty: (X11Property type: 41 format: 32 value: (self bytes32: #(16r80 0 0 0 0 0 0 0 0 0 0 1 1 2 1)) bytesAfter: 0).
    (self expect: (s constrainWidth: 300 height: 100)) to equal: #(200 100).
    (self expect: (s constrainWidth: 50 height: 100)) to equal: #(50 50).
    "forged values are clamped, never fatal"
    s := X11SizeHints fromProperty: (X11Property type: 41 format: 32 value: (self bytes32: #(16rFFFFFFFF 0 0 0 0 16r7FFFFFFF 16r80000000 0 0 0 0 0 0 0 0 16r7FFFFFFF 3 99)) bytesAfter: 0).
    (self expect: ((s constrainWidth: 10 height: 10) allSatisfy: [:v | v between: 1 and: 32767 * 2])) to beTrue.
    (self expect: s gravity) to equal: 1
  ]
  bytes32: values [ | w | w := X11Writer new. values do: [:v | w u32: v]. ^w contents ]
  testDisplayAddresses [
    | a |
    a := X11Address parse: ':0'.
    (self expect: {a isLocal. a display. a screen. a socketAddress}) to equal: #(true 0 0 'unix:/tmp/.X11-unix/X0').
    a := X11Address parse: 'unix:2.1'.
    (self expect: {a isLocal. a display. a screen}) to equal: #(true 2 1).
    a := X11Address parse: 'example.org:3'.
    (self expect: {a isLocal. a socketAddress}) to equal: #(false 'example.org:6003').
    a := X11Address parse: '/tmp/launch-x/org.xquartz:0'.
    (self expect: a socketAddress) to equal: 'unix:/tmp/launch-x/org.xquartz:0'.
    a := X11Address parse: 'tcp/localhost:1'.
    (self expect: {a protocol. a socketAddress}) to equal: #('tcp' 'localhost:6001').
    #('' 'abc' ':x' ':123456' ':0.x' ':') do: [:d | (self expect: [X11Address parse: d]) to raise: X11Error]
  ]
  entry: fam address: a number: n name: nm data: d [
    ^(self be16: fam) , (self be16: a size) , a , (self be16: n size) , n , (self be16: nm size) , nm , (self be16: d size) , d
  ]
  be16: n [ ^String with: (Character value: n // 256) with: (Character value: n \\ 256) ]
  testXauthority [
    | bytes auth cookie |
    cookie := 'MIT-MAGIC-COOKIE-1'.
    bytes := (self entry: 256 address: 'box' number: '1' name: cookie data: 'AAAA') ,
      (self entry: 256 address: 'other' number: '0' name: cookie data: 'CCCC') ,
      (self entry: 65535 address: '' number: '0' name: cookie data: 'BBBB') ,
      (self entry: 256 address: 'box' number: '2' name: 'XDM-AUTHORIZATION-1' data: 'DDDD').
    auth := X11Auth fromBytes: bytes.
    (self expect: auth entries size) to equal: 4.
    (self expect: (auth credentialsFor: (X11Address parse: ':1') hostName: 'box')) to equal: {cookie. 'AAAA'}.
    (self expect: (auth credentialsFor: (X11Address parse: ':0') hostName: 'box')) to equal: {cookie. 'BBBB'}.
    (self expect: (auth credentialsFor: (X11Address parse: ':2') hostName: 'box')) to beNil.
    (self expect: (auth credentialsFor: (X11Address parse: ':0') hostName: 'other')) to equal: {cookie. 'CCCC'}.
    "a file cut in its third entry keeps the first two"
    auth := X11Auth fromBytes: (bytes copyFrom: 1 to: bytes size - 40).
    (self expect: auth entries size) to equal: 2.
    (self expect: (X11Auth fromBytes: '') entries) to equal: #().
    (self expect: (X11Auth fromBytes: (self be16: 256) , (self be16: 60000) , 'x') entries) to equal: #()
  ]
  "no DISPLAY in the harness: a clear X11Error; the web page has no X server"
  testNoDisplay [
    (self expect: ([X11Connection open] on: X11Error do: [:e | e return: e messageText])) to equal: 'x11: no X server on this platform (DISPLAY is not set)'.
    (self expect: WebPlatform new x11DisplayName) to beNil.
    (self expect: ([X11Connection openUnix: '/tmp/x11p-none'] on: X11Error do: [:e | e return: #failed])) to equal: #failed
  ]
  "keyboard mappings: keysym to keycode and modifier bit"
  testKeyboardMapping [
    | c w kc done |
    c := self connect: '/tmp/x11p-keys' mask: 16r1FFFFF.
    done := Semaphore new.
    [c keyboardMapping. done signal] fork.
    (self expect: (server take: 8)) to equal: (self hex: '65000200 08F80000').
    w := X11Writer new. w zeros: 24.
    8 to: 255 do: [:k | w u32: (k = 23 ifTrue: [16rFF09] ifFalse: [k = 64 ifTrue: [16rFFE9] ifFalse: [0]]); u32: 0].
    server answer: (X11CaptureServer reply: 1 data: 2 body: w contents).
    done wait.
    kc := c keycodesOf: 16rFF09.
    (self expect: kc) to equal: #(23).
    (self expect: (c keysymOf: 64)) to equal: 16rFFE9.
    [c modifierMapping. done signal] fork.
    server take: 4.
    w := X11Writer new. w zeros: 24. w u8: 50; u8: 0; u8: 66; u8: 0; u8: 37; u8: 0; u8: 64; u8: 0. w zeros: 8.
    server answer: (X11CaptureServer reply: 2 data: 2 body: w contents).
    done wait.
    (self expect: (c modifierOf: 16rFFE9)) to equal: 8.
    (self expect: (c modifierOf: 16rFF09)) to equal: 0
  ]
]
