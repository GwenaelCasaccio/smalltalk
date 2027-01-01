"Wayland wire protocol (epic #616, step 2; st/kernel/88-wayland.st): tables generated from the
 protocol XML (and up to date), message encoding against expected bytes, every argument type both
 ways, bounds (4096-byte messages, strings, arrays), malformed input (only WaylandError), the checks
 of a connection (unknown object or opcode, version, wrong interface, new ids), and a client and a
 server on a MemNet Unix socket passing shared memory with wl_shm.create_pool. The harness copies
 tests/wayland/protocols/*.xml and the generated file under /wayland/."
TestCase subclass: WlProtocolTest [
  | listener client server |
  tearDown [ {client. server. listener} do: [:s | s isNil ifFalse: [s close]] ]
  hex: aString [
    | s t |
    s := WriteStream on: (String new: aString size // 2).
    t := aString reject: [:c | c = $ ].
    1 to: t size by: 2 do: [:i | s nextPut: (Character value: (Integer readFrom: (t copyFrom: i to: i + 1) radix: 16))].
    ^s contents
  ]
  conn: aSide [ ^WlConnection side: aSide protocol: WlProtocol standard ]
  "a server-side connection that already knows the objects a client made: registry 2, compositor 3,
   shm 4, surface 5"
  serverWithObjects [
    | c |
    c := self conn: #server.
    c register: 2 as: 'wl_registry' version: 1.
    c register: 3 as: 'wl_compositor' version: 6.
    c register: 4 as: 'wl_shm' version: 1.
    c register: 5 as: 'wl_surface' version: 4.
    ^c
  ]
  errorOf: aBlock [ ^aBlock on: WaylandError do: [:e | e return: e messageText] ]
  "reading 220 KB of XML costs about LIMIT virtual seconds"
  testGeneratedTablesAreUpToDate [
    <timeout: 120000>
    (self expect: (WlProtocolGenerator sourceFor: (WlProtocolGenerator files collect: [:f | Fs read: '/wayland/protocols/' , f]))) to equal: (Fs read: '/wayland/88-waylandprotocols.st')
  ]
  testTablesHoldTheCoreInterfaces [
    | p |
    p := WlProtocol standard.
    (self expect: (p at: 'wl_compositor') version) to equal: 6.
    (self expect: ((p at: 'wl_registry') request: 'bind') types) to equal: #(#uint #string #uint #newId).
    (self expect: ((p at: 'wl_shm') request: 'create_pool') types) to equal: #(#newId #fd #int).
    (self expect: ((p at: 'wl_callback') event: 'done') isDestructor) to beTrue.
    (self expect: ((p at: 'xdg_toplevel') event: 'configure') types) to equal: #(#int #int #array).
    (self expect: ((p at: 'wl_surface') request: 'attach') nullable) to equal: #(true false false).
    (self expect: ((p at: 'wl_surface') request: 'offset') since) to equal: 5.
    (self expect: ((p at: 'wl_shm') enum: 'format' entry: 'xrgb8888')) to equal: 1.
    (self expect: ((p at: 'wl_display') enum: 'error' entry: 'no_memory')) to equal: 2.
    (self expect: p names size) to equal: 29
  ]
  testEncodingMatchesTheWire [
    | c |
    c := self conn: #client.
    c send: 'get_registry' to: 1 new: 'wl_registry' args: #(#new).
    (self expect: c takeOutbox) to equal: (self hex: '01000000 01000c00 02000000').
    c send: 'bind' to: 2 new: 'wl_shm' args: {1. 'wl_shm'. 1. #new}.
    (self expect: c takeOutbox) to equal: (self hex: '02000000 00002000 01000000 07000000 776c5f73686d0000 01000000 03000000').
    (self expect: (c interfaceOf: 3) name) to equal: 'wl_shm'.
    (self expect: (c interfaceOf: 2) name) to equal: 'wl_registry'
  ]
  testEveryArgumentTypeRoundTrips [
    | p c s spec bytes msg |
    p := WlProtocol standard.
    c := self conn: #client. s := self conn: #server.
    #(2 3) do: [:id | s register: id as: 'xdg_toplevel' version: 6].
    spec := (p at: 'xdg_toplevel') event: 'configure'.
    bytes := WlCodec encode: 2 spec: spec args: {-5. 2147483647. (self hex: '01000000 04000000')}.
    c register: 2 as: 'xdg_toplevel' version: 6.
    c feed: bytes fds: #().
    msg := c nextBuffered.
    (self expect: msg args) to equal: {-5. 2147483647. self hex: '01000000 04000000'}.
    (self expect: (WlCodec encode: 2 spec: spec args: msg args)) to equal: bytes.
    "fixed point and a nullable string"
    s register: 6 as: 'wl_pointer' version: 9.
    c register: 6 as: 'wl_pointer' version: 9.
    spec := (p at: 'wl_pointer') event: 'motion'.
    bytes := WlCodec encode: 6 spec: spec args: {7. -3/2. 1000}.
    (self expect: (bytes copyFrom: 13 to: 16)) to equal: (self hex: '80feffff').
    c feed: bytes fds: #().
    (self expect: c nextBuffered args) to equal: {7. -3/2. 1000}.
    spec := (p at: 'xdg_toplevel') request: 'set_title'.
    (self expect: (self errorOf: [WlCodec encode: 2 spec: spec args: {nil}])) to equal: 'wayland: null string'.
    (self expect: (self errorOf: [WlCodec encode: 2 spec: spec args: {'a' , (String with: (Character value: 0))}])) to equal: 'wayland: string with a NUL byte'.
    (self expect: (self errorOf: [WlCodec encode: 2 spec: spec args: #()])) to equal: 'wayland: set_title takes 1 arguments'.
    (self expect: (self errorOf: [WlCodec encode: 2 spec: ((p at: 'xdg_toplevel') request: 'set_min_size') args: {2147483648. 0}]))
      to equal: 'wayland: int out of range: 2147483648'
  ]
  testMessageSizeBounds [
    | p spec longest |
    p := WlProtocol standard.
    spec := (p at: 'xdg_toplevel') request: 'set_title'.
    "header 8 + length 4 + string and NUL padded: 4084 bytes of text is the longest"
    longest := String new: 4083 withAll: $a.
    (self expect: (WlCodec encode: 2 spec: spec args: {longest}) size) to equal: 4096.
    (self expect: (self errorOf: [WlCodec encode: 2 spec: spec args: {longest , 'aaaa'}])) to equal: 'wayland: set_title message larger than 4096 bytes'.
    (self expect: (self errorOf: [WlCodec header: (self hex: '01000000 00001010') at: 1])) to equal: 'wayland: message larger than 4096 bytes'.
    (self expect: (self errorOf: [WlCodec header: (self hex: '01000000 00000400') at: 1])) to equal: 'wayland: bad message size 4'.
    (self expect: (self errorOf: [WlCodec header: (self hex: '01000000 00000a00') at: 1])) to equal: 'wayland: bad message size 10'.
    (self expect: (WlCodec header: (self hex: '01000000 0000') at: 1)) to beNil
  ]
  "a message is decoded only when all its bytes are there"
  testPartialMessagesWait [
    | s bytes |
    s := self serverWithObjects.
    bytes := self hex: '03000000 00000c00 06000000'.
    s feed: (bytes copyFrom: 1 to: 5) fds: #().
    (self expect: s nextBuffered) to beNil.
    s feed: (bytes copyFrom: 6 to: 11) fds: #().
    (self expect: s nextBuffered) to beNil.
    s feed: (bytes copyFrom: 12 to: 12) , bytes fds: #().
    (self expect: s nextBuffered printString) to equal: '3.create_surface(6)'.
    (self expect: (s interfaceOf: 6) name) to equal: 'wl_surface'.
    (self expect: (self errorOf: [s nextBuffered])) to equal: 'wayland: id 6 already in use'
  ]
  testMalformedMessagesRaiseOnlyWaylandError [
    #(
      #('09000000 00000800' 'wayland: unknown object 9')
      #('03000000 07000800' 'wayland: wl_compositor has no opcode 7')
      #('03000000 00000800' 'wayland: argument past the end of the message')
      #('03000000 00001000 06000000 06000000' 'wayland: create_surface message longer than its arguments')
      #('03000000 00000c00 00000000' 'wayland: null new_id')
      #('03000000 00000c00 000000ff' 'wayland: new id 4278190080 out of range')
      #('05000000 01001400 03000000 00000000 00000000' 'wayland: object 3 is not a wl_buffer')
      #('05000000 01001400 63000000 00000000 00000000' 'wayland: unknown object 99')
      #('05000000 0a001000 01000000 02000000' 'wayland: offset needs version 5')
      #('02000000 00001800 01000000 04000000 61626364 07000000' 'wayland: string not NUL-terminated')
      #('02000000 00001800 01000000 04000000 61620063 07000000' 'wayland: string not NUL-terminated')
      #('02000000 00001800 01000000 04000000 61620000 07000000' 'wayland: string with a NUL byte')
      #('02000000 00001800 01000000 0c000000 61626300 07000000' 'wayland: argument past the end of the message')
      #('02000000 00001800 01000000 04000000 78797a00 07000000' 'wayland: argument past the end of the message')
      #('02000000 00001c00 01000000 04000000 78797a00 01000000 07000000' 'wayland: unknown interface ''xyz''')
      #('02000000 00002000 01000000 07000000 776c5f73686d0000 09000000 07000000' 'wayland: wl_shm version 9 unsupported')
      #('04000000 00001000 07000000 00010000' 'wayland: missing file descriptor')
    ) do: [:case | | s |
      s := self serverWithObjects.
      s feed: (self hex: case first) fds: #().
      (self expect: (self errorOf: [s nextBuffered])) to equal: (case at: 2)]
  ]
  testProtocolErrorsCarryObjectAndCode [
    | s e |
    s := self serverWithObjects.
    s feed: (self hex: '03000000 07000800') fds: #().
    e := [s nextBuffered. nil] on: WaylandProtocolError do: [:x | x return: x].
    (self expect: e objectId) to equal: 3.
    (self expect: e code) to equal: 1
  ]
  testClientIdsAreReusedAfterDeleteId [
    | c a b |
    c := self conn: #client.
    a := c newId: 'wl_callback' version: 1.
    b := c newId: 'wl_callback' version: 1.
    (self expect: {a. b}) to equal: #(2 3).
    c released: a.
    (self expect: (c newId: 'wl_callback' version: 1)) to equal: 2.
    (self expect: (c newId: 'wl_callback' version: 1)) to equal: 4.
    (self expect: ((self conn: #server) newId: 'wl_callback' version: 1)) to equal: 16rFF000000
  ]
  testXmlReaderIsBounded [
    | root |
    root := WlXmlReader parse: '<?xml version="1.0"?><!-- c --><protocol name="p&amp;q"><interface name="i" version="0x2"/><![CDATA[<x>]]></protocol>'.
    (self expect: (root at: 'name')) to equal: 'p&q'.
    (self expect: (root elements: 'interface') size) to equal: 1.
    #('<a>' '<a></b>' '<a x="1></a>' '<a x=1/>' '<a/><b/>' '' 'text' '<a>&bogus;</a><b' '<a x="&#xFFFFFFFF;"/>' '<!-- open')
      do: [:t | (self expect: ([WlXmlReader parse: t. #parsed] on: WaylandError do: [:e | e return: #refused])) to equal: #refused].
    (self expect: ([WlXmlReader parse: ((String new: 40 withAll: $x) inject: '' into: [:acc :c | '<a>' , acc , '</a>'])] on: WaylandError do: [:e | e return: #refused]))
      to equal: #refused
  ]
  "a client and a server on a Unix socket: registry, bind, and a pool of shared memory passed with
   wl_shm.create_pool"
  testClientAndServerPassAPool [
    | c s m msg fd reg |
    listener := ServerSocket listenOnUnix: '/tmp/wayland-0'.
    client := Socket connectToUnix: '/tmp/wayland-0'.
    client waitConnected.
    server := listener accept.
    c := WlConnection client: client.
    s := WlConnection server: server.
    reg := c send: 'get_registry' to: 1 new: 'wl_registry' args: #(#new).
    (self expect: s nextMessage printString) to equal: '1.get_registry(2)'.
    s send: 'global' to: 2 args: {1. 'wl_shm'. 1}.
    msg := c nextMessage.
    (self expect: msg args) to equal: #(1 'wl_shm' 1).
    c send: 'bind' to: 2 new: 'wl_shm' args: {1. 'wl_shm'. 1. #new}.
    (self expect: (s nextMessage arg: 4)) to equal: 3.
    m := Descriptor sharedMemory: 64.
    m write: 'pixels' at: 8.
    c send: 'create_pool' to: 3 new: 'wl_shm_pool' args: {#new. m. 64}.
    msg := s nextMessage.
    (self expect: msg name) to equal: 'create_pool'.
    fd := msg arg: 2.
    (self expect: (fd read: 6 at: 8)) to equal: 'pixels'.
    (self expect: (msg arg: 3)) to equal: 64.
    (self expect: (s interfaceOf: 4) name) to equal: 'wl_shm_pool'.
    fd close. m close
  ]
]
