"TLS over any byte stream (epic #587, step 2): TlsStream over an in-image pipe, a simulated TCP
 socket pair (MemNet) and a Unix socket pair; data both ways at every size up to and beyond the
 engine's read limit; a reader and a writer in two processes; clean close, truncation, wrong pins, corrupted records; the session ops
 with bad arguments; billing."

"A stream between a TlsStream and its pipe end that corrupts the byte number n it sends (an
 attacker on the path)"
Object subclass: TlsTestFlipper [
  | inner n seen |
  TlsTestFlipper class >> on: aStream flipping: k [ ^self new setInner: aStream flipping: k ]
  setInner: aStream flipping: k [ inner := aStream. n := k. seen := 0 ]
  send: aString [
    | s |
    s := aString.
    (seen < n and: [seen + s size >= n]) ifTrue: [
      s := s copy.
      s at: n - seen put: (Character value: ((s at: n - seen) value bitXor: 1))].
    seen := seen + s size.
    ^inner send: s
  ]
  receiveAvailable [ ^inner receiveAvailable ]
  ended [ ^inner ended ]
  atEnd [ ^inner atEnd ]
  waitUntil: aBlock [ ^inner waitUntil: aBlock ]
  waitUntil: aBlock timeoutMs: ms [ ^inner waitUntil: aBlock timeoutMs: ms ]
  close [ inner close ]
]

"A byte stream end that gives the processor away before every other send, when yielding (a TCP
 connection waiting for its window): the TlsStream's sender loses the processor between taking
 ciphertext from the session and handing it to the stream"
Object subclass: TlsYieldingEnd [
  | end yielding sends |
  TlsYieldingEnd class >> on: anEnd [ ^self new setEnd: anEnd ]
  setEnd: anEnd [ end := anEnd. yielding := false. sends := 0 ]
  yielding: aBoolean [ yielding := aBoolean ]
  send: aString [
    sends := sends + 1.
    (yielding and: [sends odd]) ifTrue: [Processor yield].
    ^end send: aString
  ]
  receiveAvailable [ ^end receiveAvailable ]
  atEnd [ ^end atEnd ]
  ended [ ^end ended ]
  waitUntil: aBlock [ ^end waitUntil: aBlock ]
  waitUntil: aBlock timeoutMs: ms [ ^end waitUntil: aBlock timeoutMs: ms ]
  close [ ^end close ]
]

TestCase subclass: TlsStreamTest [
  | fp |
  setUp [
    Processor timeSlice: 0.
    fp := Crypto newCertificateIn: '/tls-test' hosts: 'localhost,127.0.0.1'
  ]
  serverConfig [ ^TlsConfig serverCert: '/tls-test/cert.pem' key: '/tls-test/key.pem' ]
  "client and server TlsStreams on two streams, the server's handshake in its own process;
   answers {client. server. the server's error or nil}"
  connect: clientConfig over: ends [
    | client server done serverError clientError |
    done := Semaphore new.
    server := TlsStream on: (ends at: 2) config: self serverConfig.
    [[server waitConnectedMs: 2000] on: TlsError do: [:e | serverError := e messageText]. done signal] fork.
    client := TlsStream on: (ends at: 1) config: clientConfig.
    [client waitConnectedMs: 2000] on: TlsError do: [:e | clientError := e messageText].
    done wait.
    ^{client. server. serverError. clientError}
  ]
  pipePair [
    | r |
    r := self connect: (TlsConfig client: 'localhost' pin: fp) over: BytePipe pair.
    (self expect: (r at: 4)) to beNil.
    (self expect: (r at: 3)) to beNil.
    ^r
  ]
  "--- nominal"
  testHandshakeOverAPipe [
    | r c s |
    r := self pipePair.
    c := r at: 1. s := r at: 2.
    (self expect: c isConnected) to beTrue.
    (self expect: c version) to equal: 'TLSv1.3'.
    (self expect: c fingerprint) to equal: fp.
    (self expect: s fingerprint) to equal: fp.
    (self expect: c suite) to equal: s suite.
    (self expect: (c info: 'provider')) to equal: 'rust'.
    c sendLine: 'hello'.
    (self expect: s nextLine) to equal: 'hello'.
    s send: 'and back'.
    (self expect: (c receive: 8)) to equal: 'and back'.
    c close. s close
  ]
  sizes [ ^#(1 100 16383 16384 16385 65536 300000 1100000) ]
  testDataBothWays: n [
    <data: #sizes>
    <timeout: 60000>
    | r c s data got done |
    r := self pipePair.
    c := r at: 1. s := r at: 2.
    data := String new: n withAll: $x.
    data at: 1 put: $a; at: n put: $z.
    done := Semaphore new.
    [c send: data. done signal] fork.
    got := s receive: n.
    done wait.
    (self expect: got size) to equal: n.
    (self expect: got = data) to beTrue.
    s send: data.
    (self expect: (c receive: n) = data) to beTrue.
    c close. s close
  ]
  "a reader process and a writer process on the same stream (a chat client: its reader, and the
   process that posts), preempted at many places by short time slices: one process at a time
   moves the session's records, so no ciphertext is given to the session twice (badRecord) and
   nothing is lost"
  testReaderAndWriterInTwoProcesses [
    <timeout: 60000>
    #(2003 3001 4001 5003 6007 7001 8009 9001 10007 12007 15013) doWithIndex: [:slice :k |
      self exchange: 20 slice: slice port: 47620 + k]
  ]
  "a writer and a pumping process on one end (a node's link over TLS, #679): the writer loses
   the processor between taking ciphertext from the session and sending it, and the other
   process pumps meanwhile; the ciphertext still goes out whole and in order (the server read
   BadRecordMac when the pump was not serialized with the writer: exclusive:)"
  testPumpWhileTheWriterSendsCiphertext [
    <timeout: 60000>
    | ends r c s msg got |
    ends := BytePipe pair.
    r := self connect: (TlsConfig client: 'localhost' pin: fp) over: {TlsYieldingEnd on: (ends at: 1). ends at: 2}.
    (self expect: (r at: 4)) to beNil.
    c := r at: 1. s := r at: 2.
    msg := String new: 150000 withAll: $m.
    c stream yielding: true.
    [c send: msg] fork.
    [20 timesRepeat: [c pump. Processor yield]] fork.
    got := s receive: msg size.
    (self expect: s error) to beNil.
    (self expect: got size) to equal: msg size.
    (self expect: got = msg) to beTrue.
    c stream yielding: false.
    c close. s close
  ]
  exchange: n slice: slice port: port [
    | srv server c got done |
    srv := ServerSocket listenOn: port.
    got := OrderedCollection new.
    done := Semaphore new.
    [server := TlsStream on: srv accept config: self serverConfig.
     n timesRepeat: [server sendLine: server nextLine].
     done signal] fork.
    c := TlsStream connectTo: 'localhost' port: port pin: fp.
    c waitConnected.
    [n timesRepeat: [got add: c nextLine]. done signal] fork.
    Processor timeSlice: slice.
    [1 to: n do: [:i | c sendLine: 'line ' , i printString]] ensure: [Processor timeSlice: 0].
    done wait. done wait.
    (self expect: got asArray) to equal: ((1 to: n) collect: [:i | 'line ' , i printString]) asArray.
    c close. server close. srv close
  ]
  testCleanCloseIsTheEnd [
    | r c s |
    r := self pipePair.
    c := r at: 1. s := r at: 2.
    c send: 'last words'.
    c close.
    (self expect: s receive) to equal: 'last words'.
    (self expect: s receive) to equal: ''.
    (self expect: s atEnd) to beTrue.
    (self expect: s error) to beNil.
    (self expect: [c send: 'x']) to raise: TlsError.
    s close
  ]
  "the transport ends without close_notify: a truncation, reported as an error"
  testTruncation [
    | r c s |
    r := self pipePair.
    c := r at: 1. s := r at: 2.
    c send: 'partial'.
    c stream close.
    (self expect: s receive) to equal: 'partial'.
    s receive.
    (self expect: s atEnd) to beTrue.
    (self expect: s hasError) to beTrue.
    (self expect: (s error indexOfSubstring: 'truncated')) to beGreaterThan: 0.
    s close
  ]
  "--- failures"
  testWrongPinFailsBothSides [
    | r |
    r := self connect: (TlsConfig client: 'localhost' pin: (String new: 64 withAll: $0)) over: BytePipe pair.
    (self expect: ((r at: 4) indexOfSubstring: 'fingerprint mismatch')) to beGreaterThan: 0.
    (self expect: (r at: 3) notNil) to beTrue
  ]
  testWithoutPinTheFingerprintIsSeen [
    | r |
    r := self connect: (TlsConfig client: 'localhost') over: BytePipe pair.
    (self expect: (r at: 4)) to beNil.
    (self expect: (r at: 1) fingerprint) to equal: fp
  ]
  "a byte of the client's first record flipped: the server refuses the handshake"
  testCorruptedHandshake [
    | ends r |
    ends := BytePipe pair.
    r := self connect: (TlsConfig client: 'localhost' pin: fp) over: {TlsTestFlipper on: (ends at: 1) flipping: 60. ends at: 2}.
    (self expect: (r at: 3) notNil) to beTrue.
    (self expect: (r at: 4) notNil) to beTrue
  ]
  "a byte of an application record flipped: the receiver fails (bad record MAC), nothing read"
  testCorruptedRecord [
    | ends r c s |
    ends := BytePipe pair.
    r := self connect: (TlsConfig client: 'localhost' pin: fp) over: {TlsTestFlipper on: (ends at: 1) flipping: 100000. ends at: 2}.
    c := r at: 1. s := r at: 2.
    c send: (String new: 120000 withAll: $q).
    s receive.
    (self expect: s hasError) to beTrue.
    (self expect: s buffered) to beLessThan: 120000.
    c close. s close
  ]
  "the peer is not a TLS server"
  testPlainPeer [
    | ends c |
    ends := BytePipe pair.
    c := TlsStream on: (ends at: 1) config: (TlsConfig client: 'localhost').
    (ends at: 2) send: 'HTTP/1.0 400 Bad Request', (String with: (Character value: 10)).
    (self expect: [c waitConnectedMs: 1000]) to raise: TlsError
  ]
  testBadConfigurations [
    (self expect: [TlsStream on: BytePipe pair first config: (TlsConfig serverCert: '/absent.pem' key: '/tls-test/key.pem')]) to raise: TlsError.
    (self expect: [TlsStream on: BytePipe pair first config: (TlsConfig client: 'two words')]) to raise: TlsError.
    (self expect: [TlsStream on: BytePipe pair first config: (TlsConfig client: '')]) to raise: TlsError.
    (self expect: [TlsStream on: BytePipe pair first config: ((TlsConfig client: 'localhost') provider: 'nope'; yourself)]) to raise: TlsError
  ]
  "--- the session ops themselves: unknown sessions, bad and huge sizes, double close"
  testSessionOpsRefuseBadArguments [
    | st id |
    (self expect: (Fs primSys: 98 a: '999999999' b: 'x')) to beLessThan: 0.
    (self expect: (Fs primSys: 99 a: '999999999 10' b: nil)) to beLessThan: 0.
    (self expect: (Fs primSys: 101 a: '-1 10' b: nil)) to beLessThan: 0.
    (self expect: (Fs primSys: 101 a: 'x' b: nil)) to beLessThan: 0.
    (self expect: (Fs primSys: 102 a: '' b: nil)) to beLessThan: 0.
    (self expect: (Fs primSys: 97 a: 'neither' b: nil)) to beLessThan: 0.
    (self expect: (Fs primSys: 97 a: 'client' b: nil)) to beLessThan: 0.
    id := (Fs primSys: 97 a: 'client name=localhost first-use' b: nil) printString.
    "a size beyond the limits is clamped, not an error; a negative one is"
    st := Fs primSys: 99 a: id , ' 99999999999999999999' b: nil.
    (self expect: st) to beGreaterThan: 0.
    (self expect: (Fs primSys: 99 a: id , ' -5' b: nil)) to beLessThan: 0.
    (self expect: (Fs primSys: 104 a: id b: 'sideways')) to beLessThan: 0.
    (self expect: (Fs primSys: 104 a: id b: 'eof')) to equal: 0.
    (self expect: ((Fs primSys: 102 a: id b: nil) bitAnd: 16)) to equal: 16.
    (self expect: (Fs primSys: 100 a: id b: 'late')) to beLessThan: 0.
    (self expect: (Fs primSys: 98 a: id b: 'late')) to equal: 0.
    (self expect: (Fs primSys: 104 a: id b: nil)) to equal: 0.
    (self expect: (Fs primSys: 104 a: id b: nil)) to beLessThan: 0
  ]
  "--- other transports"
  testOverSimulatedTcp [
    | srv done server client got |
    srv := ServerSocket listenOn: 47610.
    done := Semaphore new.
    [server := TlsStream on: srv accept config: self serverConfig.
     server waitConnected.
     got := server nextLine.
     server sendLine: got reversed.
     done signal] fork.
    client := TlsStream connectTo: 'localhost' port: 47610 pin: fp.
    client waitConnected.
    client sendLine: 'over tcp'.
    (self expect: client nextLine) to equal: 'pct revo'.
    done wait.
    (self expect: client peer notNil) to beTrue.
    client close. server close. srv close
  ]
  testOverUnixSockets [
    | srv done server client |
    srv := ServerSocket listenOnUnix: '/tmp/tls.sock'.
    done := Semaphore new.
    [server := TlsStream on: srv accept config: self serverConfig.
     server waitConnected.
     server sendLine: server nextLine , '!'.
     done signal] fork.
    client := TlsStream on: (Socket connectToUnix: '/tmp/tls.sock') config: (TlsConfig client: 'localhost' pin: fp).
    client waitConnected.
    client sendLine: 'unix'.
    (self expect: client nextLine) to equal: 'unix!'.
    done wait.
    client close. server close. srv close
  ]
  "--- billing: beyond a fixed cost, the virtual time of a session op grows with its bytes (one
   instruction per 8 bytes, as CRYPTO)"
  timeOfWrite: n session: id [
    | data t |
    data := String new: n withAll: $a.
    t := Delay clock.
    Fs primSys: 100 a: id b: data.
    ^Delay clock - t
  ]
  testBillingIsLinear [
    <timeout: 60000>
    | id t1 t2 t3 |
    id := (Fs primSys: 97 a: 'client name=localhost first-use' b: nil) printString.
    t1 := self timeOfWrite: (1 bitShift: 16) session: id.
    t2 := self timeOfWrite: (1 bitShift: 17) session: id.
    t3 := self timeOfWrite: (1 bitShift: 18) session: id.
    "65536 more bytes = 8192 instructions = about 82 virtual microseconds"
    (self expect: t2 - t1) to beAtLeast: 70.
    (self expect: t2 - t1) to beAtMost: 95.
    (self expect: t3 - t2) to beAtLeast: (t2 - t1) * 2 - 10.
    (self expect: t3 - t2) to beAtMost: (t2 - t1) * 2 + 10.
    Fs primSys: 104 a: id b: nil
  ]
]
