"The TCP/IP stack in Smalltalk, step 10 (#627; st/kernel/88-nettcp.st): TCP. The segment format
 and what its parser refuses (NetFormatError only), sequence numbers across 2^32, the rings; then
 two stacks on a simulated wire with a clock of their own: connections opened, used and closed
 (also both at once), refused, transfers byte for byte over a wire that loses, reorders and
 duplicates, fast retransmit, a peer that vanishes, a full window, resets and SYNs checked against
 the window (RFC 5961), a SYN flood and a full backlog, keep-alive, hostile segments; and two
 stacks run by their own processes with the blocking side of the connections."
"a link handing each frame to another stack's runner at once"
Object subclass: NetTcpRunnerLink [
  | target |
  NetTcpRunnerLink class >> to: aRunner [ ^self new setTarget: aRunner ]
  setTarget: r [ target := r ]
  transmit: bytes [ target deliver: bytes ]
]

TestCase subclass: NetTcpTest [
  | now a b wire |
  setUp [
    now := 1000.
    a := IpStack mac: '52:54:00:00:00:0a'.
    a address: '10.0.0.10' prefix: 24.
    b := IpStack mac: '52:54:00:00:00:0b'.
    b address: '10.0.0.1' prefix: 24.
    a clock: [now]. b clock: [now].
    a tcp secret: 1. b tcp secret: 2.
    wire := SimulatedWire new.
    wire connect: a to: b
  ]
  ip: aString [ ^NetBytes parseIp: aString ]
  refuses: aBlock [ ^[aBlock value. false] on: NetFormatError do: [:e | true] ]
  "time goes by ms in steps of 50 ms, the stacks' timers run and the wire is flushed"
  advance: ms [ ms // 50 timesRepeat: [now := now + 50. a tick. b tick. wire flush] ]
  "until aBlock is true, at most ms of virtual time: true if it became true"
  run: aBlock upTo: ms [
    wire flush.
    0 to: ms // 50 do: [:i | aBlock value ifTrue: [^true]. now := now + 50. a tick. b tick. wire flush].
    ^aBlock value
  ]
  "a connection from a to b's port 80: {a's connection. b's}"
  connected [
    | l ca cb |
    l := b tcpListen: 80.
    ca := a tcpConnect: '10.0.0.1' port: 80.
    wire flush.
    cb := l acceptNow.
    ^{ca. cb}
  ]
  pattern: n [ ^String new: n streamContents: [:w | 1 to: n do: [:i | w nextPut: (Character value: (i * 7 + (i // 251)) \\ 256)]] ]
  "n bytes from one connection to the other, read as they come: the bytes received"
  transfer: data from: src to: dst upTo: ms [
    | got off |
    got := WriteStream on: (String new: data size).
    off := 0.
    (self run: [
      off < data size ifTrue: [off := off + (src write: (data copyFrom: off + 1 to: (off + 65536 min: data size)))].
      got nextPutAll: dst receiveAvailable.
      got size >= data size] upTo: ms) ifFalse: [^got contents].
    ^got contents
  ]

  testSegments [
    | s bytes t |
    s := TcpSegment from: 1234 to: 80 seq: 16rFFFFFFF0 ack: 7 flags: TcpSegment syn + TcpSegment ack window: 5000 data: 'hello'.
    s mss: 1460; wscale: 7.
    bytes := s bytesFrom: (self ip: '10.0.0.10') to: (self ip: '10.0.0.1').
    (self expect: bytes size) to equal: 33.
    t := TcpSegment fromBytes: bytes src: (self ip: '10.0.0.10') dst: (self ip: '10.0.0.1').
    (self expect: {t srcPort. t dstPort. t seq. t ack. t window. t mss. t wscale. t data}) to equal: {1234. 80. 16rFFFFFFF0. 7. 5000. 1460. 7. 'hello'}.
    (self expect: t isSyn & t isAck & t isFin not & t isRst not) to beTrue.
    (self expect: t length) to equal: 6.
    "the pseudo-header is in the checksum"
    (self expect: (self refuses: [TcpSegment fromBytes: bytes src: (self ip: '10.0.0.10') dst: (self ip: '10.0.0.2')])) to beTrue.
    (self expect: (self refuses: [TcpSegment fromBytes: (bytes copyFrom: 1 to: 19) src: 0 dst: 0])) to beTrue.
    "a header longer than the bytes, shorter than 20"
    t := bytes copy. t basicAt: 13 put: 16rF0.
    (self expect: (self refuses: [TcpSegment fromBytes: t src: 0 dst: 0])) to beTrue.
    t := bytes copy. t basicAt: 13 put: 16r40.
    (self expect: (self refuses: [TcpSegment fromBytes: t src: 0 dst: 0])) to beTrue
  ]
  "options checked within the header (each refused segment is written with a right checksum)"
  testOptions [
    | seg |
    seg := [:opts | | b |
      b := String new: 20 + opts size.
      NetBytes put16: b at: 1 value: 1. NetBytes put16: b at: 3 value: 2.
      b basicAt: 13 put: (20 + opts size) // 4 * 16; basicAt: 14 put: 2.
      b primReplaceFrom: 21 to: b size with: opts startingAt: 1.
      NetBytes put16: b at: 17 value: (NetBytes fold: (NetBytes sum: b from: 1 to: b size initial: (TcpSegment pseudoSum: 0 dst: 0 length: b size))).
      b].
    "NOP, NOP, window scale 20 (kept at 14), end"
    (self expect: (TcpSegment fromBytes: (seg value: (String withAll: (#(1 1 3 3 20 0 0 0) collect: [:x | Character value: x]))) src: 0 dst: 0) wscale) to equal: 14.
    "an unknown option skipped, then MSS"
    (self expect: (TcpSegment fromBytes: (seg value: (String withAll: (#(8 4 0 0 2 4 5 180) collect: [:x | Character value: x]))) src: 0 dst: 0) mss) to equal: 1460.
    #(#(2 5 5 180) #(2 3 5 180) #(3 4 1 1) #(8 1 0 0) #(8 0 0 0) #(1 1 1 2) #(8 9 0 0)) do: [:o | | opts |
      opts := String withAll: (o collect: [:x | Character value: x]).
      opts := opts , (String new: (4 - (opts size \\ 4)) \\ 4 withAll: (Character value: 1)).
      (self expect: (self refuses: [TcpSegment fromBytes: (seg value: opts) src: 0 dst: 0])) to beTrue]
  ]
  testSequenceNumbers [
    (self expect: (TcpSeq add: 16r20 to: 16rFFFFFFF0)) to equal: 16r10.
    (self expect: (TcpSeq diff: 16r10 minus: 16rFFFFFFF0)) to equal: 16r20.
    (self expect: (TcpSeq diff: 16rFFFFFFF0 minus: 16r10)) to equal: -16r20.
    (self expect: (TcpSeq is: 16rFFFFFFF0 before: 16r10)) to beTrue.
    (self expect: (TcpSeq is: 16r10 in: 16rFFFFFFF0 size: 16r21)) to beTrue.
    (self expect: (TcpSeq is: 16r10 in: 16rFFFFFFF0 size: 16r20)) to beFalse.
    (self expect: (TcpSeq diff: 16r80000000 minus: 0)) to equal: -16r80000000
  ]
  testRing [
    | r |
    r := TcpRing new: 8.
    (self expect: (r write: 'abcdef' from: 1)) to equal: 6.
    (self expect: (r take: 4)) to equal: 'abcd'.
    (self expect: (r write: 'ghijklmn' from: 1)) to equal: 6.
    (self expect: r free) to equal: 0.
    (self expect: (r copyAt: 1 count: 6)) to equal: 'fghijk'.
    (self expect: (r indexOf: $i value from: 0)) to equal: 4.
    (self expect: (r take: 8)) to equal: 'efghijkl'.
    (self expect: r isEmpty) to beTrue
  ]
  testConnectSendClose [
    | c ca cb |
    c := self connected.
    ca := c first. cb := c last.
    (self expect: ca state) to equal: #established.
    (self expect: cb state) to equal: #established.
    (self expect: ca sndMss) to equal: 1460.
    (self expect: ca sndScale) to equal: 2.
    (self expect: cb peer) to equal: '10.0.0.10:' , ca localPort printString.
    ca write: 'GET / HTTP/1.0' , (String with: Character cr with: Character lf).
    wire flush.
    (self expect: cb nextLine) to equal: 'GET / HTTP/1.0'.
    cb write: 'hello'.
    cb close.
    wire flush.
    (self expect: ca receiveAvailable) to equal: 'hello'.
    (self expect: ca atEnd) to beTrue.
    (self expect: ca state) to equal: #closeWait.
    (self expect: cb state) to equal: #finWait2.
    ca close.
    wire flush.
    (self expect: ca state) to equal: #closed.
    (self expect: cb state) to equal: #timeWait.
    (self expect: [ca write: 'x']) to raise: NetError.
    "TIME-WAIT for twice the segment lifetime"
    self advance: 2 * b tcp msl + 100.
    (self expect: cb state) to equal: #closed.
    (self expect: a tcp connectionCount + b tcp connectionCount) to equal: 0
  ]
  testRefused [
    | c |
    c := a tcpConnect: '10.0.0.1' port: 81.
    wire flush.
    (self expect: c isClosed) to beTrue.
    (self expect: c error) to equal: 'connection refused'.
    (self expect: (b statAt: #tcpResetSent)) to equal: 1
  ]
  "both ends open to each other at once: SYN-RECEIVED on both sides, then established"
  testSimultaneousOpen [
    | ca cb |
    a tcpConnect: '10.0.0.1' port: 1. wire flush.
    ca := TcpConnection layer: a tcp localPort: 5000 remoteIp: (self ip: '10.0.0.1') remotePort: 6000.
    cb := TcpConnection layer: b tcp localPort: 6000 remoteIp: (self ip: '10.0.0.10') remotePort: 5000.
    a tcp add: ca. b tcp add: cb.
    ca openActive. cb openActive.
    wire flush.
    (self expect: ca state) to equal: #established.
    (self expect: cb state) to equal: #established.
    ca write: 'ab'. cb write: 'cd'.
    wire flush.
    (self expect: cb receiveAvailable , ca receiveAvailable) to equal: 'abcd'
  ]
  testSimultaneousClose [
    | c ca cb |
    c := self connected.
    ca := c first. cb := c last.
    ca close. cb close.
    wire flush.
    (self expect: ca state) to equal: #timeWait.
    (self expect: cb state) to equal: #timeWait
  ]
  testBulkTransferBothWays [
    <timeout: 120000>
    | c data back |
    c := self connected.
    data := self pattern: 300000.
    (self expect: (self transfer: data from: c first to: c last upTo: 20000) = data) to beTrue.
    back := self pattern: 70001.
    (self expect: (self transfer: back from: c last to: c first upTo: 20000) = back) to beTrue.
    (self expect: (c first counter: #timeout)) to equal: 0.
    "the window opened up to the ring, scaled"
    (self expect: c first sndWnd > 65535) to beTrue
  ]
  "a wire that loses, reorders and duplicates frames (each pass a different draw): the bytes
   arrive all, in order, once"
  testLossyWire [
    <timeout: 120000>
    #(7 11 13) do: [:seed | | c data back |
      self setUp.
      wire seed: seed loss: 8 reorder: 10 duplicate: 5.
      a tcp connections isEmpty ifFalse: [self error: 'not fresh'].
      b tcpListen: 80.
      c := {a tcpConnect: '10.0.0.1' port: 80. nil}.
      (self run: [(c at: 2) notNil or: [(c at: 2 put: (b tcp listeners at: 80) acceptNow) notNil]] upTo: 30000) ifFalse: [^self error: 'not connected'].
      data := self pattern: 100000.
      (self expect: (self transfer: data from: c first to: c last upTo: 300000) = data) to beTrue.
      back := self pattern: 30000.
      (self expect: (self transfer: back from: c last to: c first upTo: 300000) = back) to beTrue.
      c first close. c last close.
      (self expect: (self run: [c first isClosed and: [c last state = #timeWait or: [c last isClosed]]] upTo: 300000)) to beTrue]
  ]
  "one segment lost in a window full of them: three duplicate acknowledgements, retransmitted
   at once and NewReno recovery, no timeout"
  testFastRetransmit [
    | c data dropped |
    c := self connected.
    "the window opens first"
    self transfer: (self pattern: 60000) from: c first to: c last upTo: 10000.
    dropped := false.
    wire filter: [:f :fromA | (fromA and: [dropped not and: [f size > 1000]]) ifTrue: [dropped := true. false] ifFalse: [true]].
    data := self pattern: 40000.
    (self expect: (self transfer: data from: c first to: c last upTo: 10000) = data) to beTrue.
    (self expect: dropped) to beTrue.
    (self expect: (c first counter: #fastRetransmit)) to equal: 1.
    (self expect: (c first counter: #timeout)) to equal: 0.
    (self expect: (c last counter: #outOfOrder) > 0) to beTrue
  ]
  "the peer vanishes: retransmissions with the timeout doubled each time, then given up"
  testPeerVanishes [
    <timeout: 120000>
    | c ca rtos |
    c := self connected.
    ca := c first.
    "a few round trips measured first"
    self transfer: (self pattern: 5000) from: ca to: c last upTo: 5000.
    (self expect: ca srtt notNil) to beTrue.
    wire filter: [:f :fromA | false].
    ca write: 'lost'.
    rtos := OrderedCollection new.
    (self run: [(rtos isEmpty or: [rtos last ~= ca rto]) ifTrue: [rtos add: ca rto]. ca isClosed] upTo: 2000000) ifFalse: [^self error: 'still open'].
    (self expect: ca error) to equal: 'connection timed out'.
    (self expect: (ca counter: #timeout)) to equal: 13.
    (self expect: rtos size >= 8) to beTrue.
    (self expect: (rtos at: 3) = (2 * (rtos at: 2)) | ((rtos at: 3) = 60000)) to beTrue.
    (self expect: rtos last) to equal: 60000
  ]
  "the receiver reads nothing: its ring fills, the window closes, the sender probes it; read,
   the window opens and everything arrives"
  testWindowFull [
    <timeout: 120000>
    | c data got off |
    c := self connected.
    data := self pattern: 300000.
    off := 0.
    self run: [off := off + (c first write: (data copyFrom: off + 1 to: (off + 65536 min: data size))). false] upTo: 3000.
    (self expect: c last buffered) to equal: TcpConnection bufferSize.
    (self expect: c first sndWnd) to equal: 0.
    self advance: 10000.
    (self expect: (c first counter: #windowProbe) > 0) to beTrue.
    (self expect: c first isConnected) to beTrue.
    got := WriteStream on: String new.
    (self run: [
      got nextPutAll: c last receiveAvailable.
      off < data size ifTrue: [off := off + (c first write: (data copyFrom: off + 1 to: (off + 65536 min: data size)))].
      got size = data size] upTo: 120000) ifFalse: [^self error: 'stuck at ' , got size printString].
    (self expect: got contents = data) to beTrue
  ]
  "a reset or a SYN not exactly at the next expected number: a challenge acknowledgement, the
   connection kept; at it: reset"
  testResetsChecked [
    | c cb seg ackSeg |
    c := self connected.
    cb := c last.
    seg := [:seq :flags | | s |
      s := TcpSegment from: c first localPort to: 80 seq: seq ack: 0 flags: flags window: 1000 data: ''.
      b receiveFrame: (EthernetFrame dst: b mac src: a mac type: 16r0800
        payload: (Ipv4Packet src: a ip dst: b ip protocol: 6 payload: (s bytesFrom: a ip to: b ip)) bytes) bytes].
    ackSeg := c first counter: #unacceptable.
    seg value: (TcpSeq add: 100 to: c first sndNxt) value: TcpSegment rst.
    seg value: (TcpSeq add: 100 to: c first sndNxt) value: TcpSegment syn.
    wire flush.
    (self expect: cb state) to equal: #established.
    (self expect: (cb counter: #challengeAck)) to equal: 2.
    "out of the window: an acknowledgement, still established"
    seg value: (TcpSeq add: 16r40000000 to: c first sndNxt) value: TcpSegment rst.
    wire flush.
    (self expect: cb state) to equal: #established.
    seg value: c first sndNxt value: TcpSegment rst.
    (self expect: cb isClosed) to beTrue.
    (self expect: cb error) to equal: 'connection reset'
  ]
  "200 SYNs from ports nobody answers for: at most 64 half-open, a real client still served"
  testSynFlood [
    <timeout: 120000>
    | l c |
    l := b tcpListen: 80.
    wire filter: [:f :fromA | fromA].
    1 to: 200 do: [:i | | s |
      s := TcpSegment from: 1000 + i to: 80 seq: i * 1000 ack: 0 flags: TcpSegment syn window: 1000 data: ''.
      b receiveFrame: (EthernetFrame dst: b mac src: a mac type: 16r0800
        payload: (Ipv4Packet src: (self ip: '10.0.0.77') dst: b ip protocol: 6 payload: (s bytesFrom: (self ip: '10.0.0.77') to: b ip)) bytes) bytes].
    (self expect: l halfOpen size) to equal: 64.
    (self expect: (b statAt: #tcpSynDropped)) to equal: 136.
    wire filter: nil.
    c := a tcpConnect: '10.0.0.1' port: 80.
    (self expect: (self run: [c isConnected] upTo: 5000)) to beTrue.
    (self expect: l acceptNow notNil) to beTrue.
    "the half-open ones given up after their SYN-ACKs went unanswered"
    self advance: 200000.
    (self expect: l halfOpen size) to equal: 0.
    (self expect: b tcp connectionCount) to equal: 1
  ]
  testBacklog [
    | l cs |
    l := b tcpListen: 80 backlog: 2.
    cs := (1 to: 4) collect: [:i | a tcpConnect: '10.0.0.1' port: 80].
    wire flush.
    (self expect: l queued) to equal: 2.
    (self expect: (b statAt: #tcpListenOverflow) > 0) to beTrue.
    l acceptNow. l acceptNow.
    (self expect: (self run: [l queued = 2] upTo: 20000)) to beTrue.
    (self expect: (cs allSatisfy: [:c | c isConnected])) to beTrue.
    "closed: those not taken are reset"
    l close.
    wire flush.
    (self expect: (cs select: [:c | c isClosed]) size) to equal: 2
  ]
  testKeepAlive [
    <timeout: 120000>
    | c |
    c := self connected.
    c first keepAliveMs: 10000.
    self advance: 11000.
    (self expect: (c first counter: #keepAlive)) to equal: 1.
    (self expect: c first isConnected) to beTrue.
    wire filter: [:f :fromA | false].
    (self expect: (self run: [c first isClosed] upTo: 10000 + (10 * 75000))) to beTrue.
    (self expect: c first error) to equal: 'connection timed out (keep-alive)'
  ]
  "segments of random bytes with right checksums, to a listener and to a connection: counted or
   answered, nothing raised, the connection still works"
  testHostileSegments [
    | c x l2 |
    c := self connected.
    l2 := b tcpListen: 81.
    x := 12345.
    1 to: 400 do: [:i | | s n |
      n := 20 + (i \\ 60).
      s := String new: n.
      1 to: n do: [:k | x := (x * 1103515245 + 12345) bitAnd: 16r7FFFFFFF. s basicAt: k put: (x bitShift: -16) \\ 256].
      NetBytes put16: s at: 1 value: c first localPort.
      NetBytes put16: s at: 3 value: (i odd ifTrue: [80] ifFalse: [81]).
      s basicAt: 13 put: ((s basicAt: 13) bitAnd: 16r7F) + (i \\ 2 * 16r50).
      NetBytes put16: s at: 17 value: 0.
      NetBytes put16: s at: 17 value: (NetBytes fold: (NetBytes sum: s from: 1 to: n initial: (TcpSegment pseudoSum: a ip dst: b ip length: n))).
      b receiveFrame: (EthernetFrame dst: b mac src: a mac type: 16r0800 payload: (Ipv4Packet src: a ip dst: b ip protocol: 6 payload: s) bytes) bytes].
    wire flush.
    c last isClosed ifFalse: [
      c first write: 'still'.
      wire flush.
      (self expect: c last receiveAvailable) to equal: 'still'].
    (self expect: b tcp connectionCount <= 65) to beTrue.
    (self expect: l2 halfOpen size <= 64) to beTrue
  ]
  testRunnersInTheirOwnProcesses [
    <timeout: 120000>
    | ra rb l ca cb data got server |
    Processor timeSlice: 0.
    a clock: nil. b clock: nil.
    ra := IpStackRunner on: a.
    rb := IpStackRunner on: b.
    a link: (NetTcpRunnerLink to: rb).
    b link: (NetTcpRunnerLink to: ra).
    ra start. rb start.
    [l := rb sync: [:s | s tcpListen: 80].
     data := self pattern: 200000.
     server := [cb := l accept. cb send: (cb receive: 7) , ' back'. cb send: data. cb close] fork.
     ca := ra sync: [:s | s tcpConnect: '10.0.0.1' port: 80].
     ca waitConnected.
     ca send: 'request'.
     (self expect: (ca receive: 12)) to equal: 'request back'.
     got := WriteStream on: String new.
     [ca atEnd] whileFalse: [got nextPutAll: ca receive].
     (self expect: got contents = data) to beTrue.
     ca close.
     (self expect: (ca waitUntil: [ca isClosed] timeoutMs: 5000)) to beTrue.
     (self expect: ra failures + rb failures) to equal: 0]
      ensure: [ra stop. rb stop]
  ]
  "--- sockets over the stack (#628)"
  runners: aBlock [
    | ra rb |
    Processor timeSlice: 0.
    a clock: nil. b clock: nil.
    ra := IpStackRunner on: a.
    rb := IpStackRunner on: b.
    a link: (NetTcpRunnerLink to: rb).
    b link: (NetTcpRunnerLink to: ra).
    ra start. rb start.
    [aBlock value: ra value: rb] ensure: [TcpSockets use: nil. ra stop. rb stop]
  ]
  "Socket and ServerSocket through the stack of A: what it handles, a connection to B, a listener
   reached from B (the stack) and from the machine itself (the VM's sockets)"
  testSocketsOverTheStack [
    <timeout: 120000>
    self runners: [:ra :rb | | backend l s srv c local got |
      TcpSockets use: ra.
      backend := Socket backend.
      (self expect: (backend handles: '10.0.0.1:80')) to beTrue.
      (self expect: (backend handles: '127.0.0.1:80')) to beFalse.
      (self expect: (backend handles: 'localhost:80')) to beFalse.
      (self expect: (backend handles: '10.0.0.10:80')) to beFalse.
      (self expect: (backend handles: 'unix:/tmp/x')) to beFalse.
      "a connection to B"
      l := rb sync: [:st | st tcpListen: 80].
      [c := l accept. c sendLine: c nextLine reverse. c sendLine: c nextLine reverse. c close] fork.
      s := Socket connectTo: '10.0.0.1' port: 80.
      (self expect: s class) to equal: TcpConnection.
      s waitConnected.
      s sendLine: 'hello'.
      (self expect: s nextLine) to equal: 'olleh'.
      "Socket's buffered reading, as DbWebServer reads a request"
      s sendLine: 'abc'.
      (self expect: (s waitUntil: [s pull: 4. s buffered >= 4] timeoutMs: 5000)) to beTrue.
      (self expect: (s take: 2)) to equal: 'cb'.
      (self expect: (s take: 2)) to equal: 'a' , (String with: (Character value: 10)).
      s close.
      "refused, as a NetError"
      s := Socket connectTo: '10.0.0.1' port: 81.
      (self expect: [s waitConnectedMs: 5000]) to raise: NetError.
      "a listener: from B through the stack, and from the machine through the VM's sockets"
      srv := ServerSocket listenOn: 47450.
      (self expect: srv class) to equal: TcpSocketListener.
      (self expect: srv port) to equal: 47450.
      c := rb sync: [:st | st tcpConnect: '10.0.0.10' port: srv port].
      got := srv accept.
      (self expect: got class) to equal: TcpConnection.
      c sendLine: 'from B'.
      (self expect: got nextLine) to equal: 'from B'.
      "receive: more than the receive ring holds, whole (a Wire frame of 256 KiB)"
      [c send: (String new: 200000 withAll: $x)] fork.
      (self expect: (got receive: 200000) size) to equal: 200000.
      got close. c close.
      local := Socket connectTo: '127.0.0.1' port: srv port.
      (self expect: local class) to equal: Socket.
      got := srv accept.
      local sendLine: 'from here'.
      (self expect: got nextLine) to equal: 'from here'.
      got close. local close.
      srv close.
      (self expect: srv accept) to beNil.
      (self expect: ra failures + rb failures) to equal: 0]
  ]
  "TLS over the stack: a TlsStream on each side of a TcpConnection, the server's certificate
   pinned; then the same through Socket (options 'tls pin=') and a TLS ServerSocket"
  testTlsOverTheStack [
    <timeout: 120000>
    self runners: [:ra :rb | | fp l server client c srv got done |
      fp := Crypto newCertificateIn: '/tcp-tls' hosts: '10.0.0.1,10.0.0.10'.
      l := rb sync: [:st | st tcpListen: 443].
      done := Semaphore new.
      [server := TlsStream on: l accept config: (TlsConfig serverCert: '/tcp-tls/cert.pem' key: '/tcp-tls/key.pem').
       server sendLine: 'secret ' , server nextLine.
       done signal] fork.
      client := TlsStream on: (ra sync: [:st | st tcpConnect: '10.0.0.1' port: 443]) config: (TlsConfig client: '10.0.0.1' pin: fp).
      client waitConnectedMs: 10000.
      (self expect: client fingerprint) to equal: fp.
      client sendLine: 'hello'.
      (self expect: client nextLine) to equal: 'secret hello'.
      done wait.
      client close.
      TcpSockets use: ra.
      [[(TlsStream on: l accept config: (TlsConfig serverCert: '/tcp-tls/cert.pem' key: '/tcp-tls/key.pem')) waitConnectedMs: 10000]
        on: NetError do: [:e | nil]] fork.
      [c := Socket tlsTo: '10.0.0.1' port: 443 pin: 'wrong'.
       c waitConnectedMs: 10000] on: NetError do: [:e | c := nil].
      (self expect: c) to beNil.
      srv := ServerSocket tlsOn: 4443 host: '0.0.0.0' cert: '/tcp-tls/cert.pem' key: '/tcp-tls/key.pem'.
      [got := srv accept. got sendLine: got nextLine asUppercase. done signal] fork.
      client := TlsStream on: (rb sync: [:st | st tcpConnect: '10.0.0.10' port: 4443]) config: (TlsConfig client: '10.0.0.10' pin: fp).
      client sendLine: 'through ServerSocket'.
      (self expect: client nextLine) to equal: 'THROUGH SERVERSOCKET'.
      done wait.
      client close.
      "the listener's certificate; the machine's own connections are served with TLS too (the
       VM's listener in clear, each connection wrapped)"
      (self expect: srv fingerprint) to equal: fp.
      [got := srv accept. got sendLine: got nextLine reverse. done signal] fork.
      client := (Socket tlsTo: '127.0.0.1' port: 4443 pin: fp) waitConnected; yourself.
      client sendLine: 'from the machine'.
      (self expect: client nextLine) to equal: 'enihcam eht morf'.
      done wait.
      client close. srv close.
      "a key that is not one: the listen fails, its port free again"
      (self expect: [ServerSocket tlsOn: 4443 host: '0.0.0.0' cert: '/tcp-tls/cert.pem' key: '/tcp-tls/cert.pem']) to raise: NetError.
      srv := ServerSocket listenOn: 4443.
      srv close]
  ]
]
