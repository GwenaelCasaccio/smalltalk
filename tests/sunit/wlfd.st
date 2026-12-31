"Descriptors over Unix sockets and shared memory (epic #616, step 1; op FD 105, Descriptor and
 Socket>>send:fds: in st/kernel/88-net.st): on the MemNet of the harness, a pair of Unix sockets
 passes shared memory, the receiver reads what the sender wrote before and after, a truncated memory
 gives short reads, errors raise DescriptorError with their code, and FileAccess lets a light vat use
 only the sockets and handles it opened."
TestCase subclass: WlFdTest [
  | listener client server |
  tearDown [
    {client. server. listener} do: [:s | s isNil ifFalse: [s close]]
  ]
  pair: aPath [
    listener := ServerSocket listenOnUnix: aPath.
    client := Socket connectToUnix: aPath.
    client waitConnected.
    server := listener accept
  ]
  testMemoryIsPassedAndShared [
    | m r |
    self pair: '/tmp/wlfd-shared'.
    m := Descriptor sharedMemory: 4096.
    m write: 'hello' at: 100.
    client send: 'msg' fds: {m}.
    (self expect: (server receive: 3)) to equal: 'msg'.
    (self expect: server fdCount) to equal: 1.
    r := server nextFd.
    (self expect: r isNil) to beFalse.
    (self expect: server nextFd) to beNil.
    (self expect: (r read: 5 at: 100)) to equal: 'hello'.
    (self expect: r info first) to equal: 'file'.
    (self expect: (r info at: 2)) to equal: 4096.
    (self expect: r isWritable) to beFalse.
    (self expect: m isWritable) to beTrue.
    m write: 'ab..cd..ef' at: 0.
    (self expect: (r readRows: 3 of: 2 at: 0 stride: 4)) to equal: 'abcdef'.
    m close. r close
  ]
  testTruncatedMemoryGivesShortReads [
    | m r |
    self pair: '/tmp/wlfd-trunc'.
    m := Descriptor sharedMemory: 64.
    m write: 'abcdef' at: 0.
    client send: 'x' fds: {m}.
    server receive: 1.
    r := server nextFd.
    m resize: 3.
    (self expect: r size) to equal: 3.
    (self expect: (r read: 6 at: 0)) to equal: 'abc'.
    (self expect: (r read: 6 at: 10)) to equal: ''.
    (self expect: (r readRows: 4 of: 2 at: 0 stride: 2)) to equal: 'abc'.
    m close. r close
  ]
  testReceivedDescriptorIsReadOnly [
    | m r |
    self pair: '/tmp/wlfd-ro'.
    m := Descriptor sharedMemory: 16.
    client send: 'x' fds: {m}.
    server receive: 1.
    r := server nextFd.
    (self expect: [r write: 'x' at: 0]) to raise: DescriptorError.
    (self expect: ([r resize: 4. nil] on: DescriptorError do: [:e | e code])) to equal: 13.
    (self expect: ([m write: 'too far' at: 12. nil] on: DescriptorError do: [:e | e code])) to equal: 22.
    m close. r close
  ]
  testLimitsAndErrors [
    | m many |
    self pair: '/tmp/wlfd-limits'.
    m := Descriptor sharedMemory: 8.
    many := (1 to: 28) collect: [:i | m].
    client send: 'm' fds: many.
    server receive: 1.
    (self expect: server fdCount) to equal: 28.
    (self expect: [client send: 'm' fds: many , {m}]) to raise: DescriptorError.
    (self expect: [client send: '' fds: {m}]) to raise: DescriptorError.
    (self expect: ([Descriptor sharedMemory: (1 bitShift: 30) + 1. nil] on: DescriptorError do: [:e | e code])) to equal: 27.
    (self expect: ([m read: (16 bitShift: 20) + 1 at: 0. nil] on: DescriptorError do: [:e | e code])) to equal: 22.
    (self expect: ([(Descriptor handle: 999999) size. nil] on: DescriptorError do: [:e | e code])) to equal: 9.
    m close.
    (self expect: m isClosed) to beTrue.
    (self expect: [m size] ) to raise: DescriptorError.
    [server nextFd notNil] whileTrue: []
  ]
  testTcpCarriesNoDescriptors [
    | l c s m |
    l := ServerSocket listenOn: 7123 host: '127.0.0.1' options: ''.
    c := Socket connectTo: '127.0.0.1' port: 7123.
    c waitConnected.
    m := Descriptor sharedMemory: 8.
    [(self expect: ([c send: 'x' fds: {m}. nil] on: DescriptorError do: [:e | e code])) to equal: 22]
      ensure: [m close. c close. l close]
  ]
  "a light vat's FileAccess: descriptors only with the network, on its own sockets and handles"
  testFileAccessOwnsItsHandles [
    | acc h |
    acc := FileAccess new.
    (self expect: (acc permits: 105 a: 'memfd 16' b: nil)) to beFalse.
    acc allowNetwork: #any.
    (self expect: (acc permits: 105 a: 'memfd 16' b: nil)) to beTrue.
    (self expect: (acc permits: 105 a: 'recv 1' b: nil)) to beFalse.
    h := acc run: 105 a: 'memfd 16' b: nil dir: nil env: nil.
    (self expect: h > 0) to beTrue.
    (self expect: (acc permits: 105 a: 'size ' , h printString b: nil)) to beTrue.
    (self expect: (acc permits: 105 a: 'size ' , (h + 1) printString b: nil)) to beFalse.
    (self expect: (acc permits: 105 a: 'send 5 ' , h printString b: 'x')) to beFalse.
    (self expect: (acc permits: 105 a: '' b: nil)) to beFalse.
    acc run: 105 a: 'close ' , h printString b: nil dir: nil env: nil
  ]
]
