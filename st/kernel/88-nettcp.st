"TCP in the stack written in Smalltalk (epic #631, step 10, #627; the rest of the stack is in
 88-netip.st). RFC 9293's state machine with sequence numbers modulo 2^32; retransmission with an
 estimate of the round trip and exponential backoff (RFC 6298, Karn's rule); receive and send
 windows with window scaling and the peer's MSS; Nagle and acknowledgements put off until the
 stack is idle or two full segments came; slow start, congestion avoidance, fast retransmit and
 NewReno recovery (RFC 5681, 6582); TIME-WAIT, keep-alive, zero-window probes; resets accepted
 only at the next expected number, otherwise answered by a challenge acknowledgement (RFC 5961).
 Everything is bounded: the buffers of a connection (rings of 128 KiB), the segments kept out of
 order (32), the connections of a stack (512), the half-open ones of a listener (64, the oldest
 dropped first under a flood of SYNs) and its accept queue (its backlog).
 The connections live in the stack's process; the application's processes only touch their
 buffers (under a lock) and ask the stack for the rest through IpStack>>later:. Not done: SACK,
 timestamps, TCP Fast Open, ECN, urgent data (the pointer ignored), ICMP errors interpreted."

"Sequence numbers modulo 2^32"
Object subclass: TcpSeq [
  "a - b as a signed distance (-2^31 to 2^31 - 1)"
  TcpSeq class >> diff: a minus: b [ | d | d := (a - b) bitAnd: 16rFFFFFFFF. ^d > 16r7FFFFFFF ifTrue: [d - 16r100000000] ifFalse: [d] ]
  TcpSeq class >> add: n to: a [ ^(a + n) bitAnd: 16rFFFFFFFF ]
  TcpSeq class >> is: a before: b [ ^(self diff: a minus: b) < 0 ]
  TcpSeq class >> is: a atMost: b [ ^(self diff: a minus: b) <= 0 ]
  "is a in [low, low + n)?"
  TcpSeq class >> is: a in: low size: n [ | d | d := self diff: a minus: low. ^d >= 0 and: [d < n] ]
]

"A TCP segment (RFC 9293 3.1): ports, numbers, flags, window, the MSS and window scale options,
 data. Read from an IPv4 packet's payload: the header 20 to 60 bytes inside the bytes, the
 checksum over the pseudo-header checked, every option's length bounded by the header; the MSS
 option must be 4 bytes, window scale 3 (its shift kept at most 14), the others skipped. Written
 with its checksum and the options set."
Object subclass: TcpSegment [
  | srcPort dstPort seq ack flags window mss wscale data |
  TcpSegment class >> fin [ ^1 ]
  TcpSegment class >> syn [ ^2 ]
  TcpSegment class >> rst [ ^4 ]
  TcpSegment class >> psh [ ^8 ]
  TcpSegment class >> ack [ ^16 ]
  TcpSegment class >> from: s to: d seq: q ack: a flags: f window: w data: bytes [ ^self new setFrom: s to: d seq: q ack: a flags: f window: w data: bytes ]
  TcpSegment class >> fromBytes: b src: srcIp dst: dstIp [
    | off s i |
    b size < 20 ifTrue: [^NetFormatError signal: 'TCP: ' , b size printString , ' bytes'].
    off := ((b basicAt: 13) bitShift: -4) * 4.
    (off between: 20 and: b size) ifFalse: [^NetFormatError signal: 'TCP: header of ' , off printString , ' in ' , b size printString].
    (NetBytes fold: (NetBytes sum: b from: 1 to: b size initial: (self pseudoSum: srcIp dst: dstIp length: b size))) = 0
      ifFalse: [^NetFormatError signal: 'TCP: checksum'].
    s := self new
      setFrom: (NetBytes u16: b at: 1) to: (NetBytes u16: b at: 3) seq: (NetBytes u32: b at: 5) ack: (NetBytes u32: b at: 9)
      flags: ((b basicAt: 14) bitAnd: 16r3F) window: (NetBytes u16: b at: 15) data: (b copyFrom: off + 1 to: b size).
    i := 21.
    [i <= off] whileTrue: [ | kind len |
      kind := b basicAt: i.
      kind = 0 ifTrue: [^s].
      kind = 1
        ifTrue: [i := i + 1]
        ifFalse: [
          i + 1 > off ifTrue: [^NetFormatError signal: 'TCP: option cut'].
          len := b basicAt: i + 1.
          (len >= 2 and: [i + len - 1 <= off]) ifFalse: [^NetFormatError signal: 'TCP: option ' , kind printString , ' of ' , len printString].
          kind = 2 ifTrue: [len = 4 ifFalse: [^NetFormatError signal: 'TCP: MSS option'].
            s mss: (NetBytes u16: b at: i + 2)].
          kind = 3 ifTrue: [len = 3 ifFalse: [^NetFormatError signal: 'TCP: window scale option'].
            s wscale: ((b basicAt: i + 2) min: 14)].
          i := i + len]].
    ^s
  ]
  "the sum of the IPv4 pseudo-header of a TCP segment of len bytes"
  TcpSegment class >> pseudoSum: srcIp dst: dstIp length: len [
    ^(srcIp bitShift: -16) + (srcIp bitAnd: 16rFFFF) + (dstIp bitShift: -16) + (dstIp bitAnd: 16rFFFF) + 6 + len
  ]
  setFrom: s to: d seq: q ack: a flags: f window: w data: bytes [ srcPort := s. dstPort := d. seq := q. ack := a. flags := f. window := w. data := bytes ]
  srcPort [ ^srcPort ]
  dstPort [ ^dstPort ]
  seq [ ^seq ]
  ack [ ^ack ]
  flags [ ^flags ]
  window [ ^window ]
  mss [ ^mss ]
  mss: n [ mss := n ]
  wscale [ ^wscale ]
  wscale: n [ wscale := n ]
  data [ ^data ]
  isSyn [ ^(flags bitAnd: 2) ~= 0 ]
  isFin [ ^(flags bitAnd: 1) ~= 0 ]
  isRst [ ^(flags bitAnd: 4) ~= 0 ]
  isAck [ ^(flags bitAnd: 16) ~= 0 ]
  "the sequence space it takes: data, SYN and FIN"
  length [ ^data size + ((flags bitAnd: 2) = 0 ifTrue: [0] ifFalse: [1]) + ((flags bitAnd: 1) = 0 ifTrue: [0] ifFalse: [1]) ]
  bytesFrom: srcIp to: dstIp [
    | b off len |
    off := 20 + (mss isNil ifTrue: [0] ifFalse: [4]) + (wscale isNil ifTrue: [0] ifFalse: [4]).
    len := off + data size.
    len > 65515 ifTrue: [^NetError signal: 'TCP: segment too long'].
    b := String new: len.
    NetBytes put16: b at: 1 value: srcPort.
    NetBytes put16: b at: 3 value: dstPort.
    NetBytes put32: b at: 5 value: seq.
    NetBytes put32: b at: 9 value: ack.
    b basicAt: 13 put: (off // 4) * 16; basicAt: 14 put: flags.
    NetBytes put16: b at: 15 value: window.
    off := 21.
    mss isNil ifFalse: [b basicAt: off put: 2; basicAt: off + 1 put: 4. NetBytes put16: b at: off + 2 value: mss. off := off + 4].
    wscale isNil ifFalse: [b basicAt: off put: 1; basicAt: off + 1 put: 3; basicAt: off + 2 put: 3; basicAt: off + 3 put: wscale. off := off + 4].
    data isEmpty ifFalse: [b primReplaceFrom: off to: len with: data startingAt: 1].
    NetBytes put16: b at: 17 value: (NetBytes fold: (NetBytes sum: b from: 1 to: len initial: (self class pseudoSum: srcIp dst: dstIp length: len))).
    ^b
  ]
  printOn: aStream [
    aStream nextPutAll: 'TCP '; print: srcPort; nextPutAll: ' > '; print: dstPort; nextPutAll: ' ['.
    #('F' 'S' 'R' 'P' '.') doWithIndex: [:n :i | (flags bitAnd: (1 bitShift: i - 1)) = 0 ifFalse: [aStream nextPutAll: n]].
    aStream nextPutAll: '] seq '; print: seq; nextPutAll: ' ack '; print: ack; nextPutAll: ' win '; print: window; nextPutAll: ', '; print: data size; nextPutAll: ' bytes'
  ]
]

"A ring of bytes of a fixed capacity: what is written goes at the end (as much as fits), what is
 read or dropped leaves the start"
Object subclass: TcpRing [
  | buf start count |
  TcpRing class >> new: n [ ^self new setCapacity: n ]
  setCapacity: n [ buf := String new: n. start := 1. count := 0 ]
  capacity [ ^buf size ]
  size [ ^count ]
  free [ ^buf size - count ]
  isEmpty [ ^count = 0 ]
  "what fits of aString from index i on: the bytes taken"
  write: aString from: i [
    | n at first |
    n := (aString size - i + 1) min: buf size - count.
    n <= 0 ifTrue: [^0].
    at := (start - 1 + count) \\ buf size + 1.
    first := n min: buf size - at + 1.
    buf primReplaceFrom: at to: at + first - 1 with: aString startingAt: i.
    first < n ifTrue: [buf primReplaceFrom: 1 to: n - first with: aString startingAt: i + first].
    count := count + n.
    ^n
  ]
  "n bytes from offset off (0: the first)"
  copyAt: off count: n [
    | r at first |
    r := String new: n.
    n = 0 ifTrue: [^r].
    at := (start - 1 + off) \\ buf size + 1.
    first := n min: buf size - at + 1.
    r primReplaceFrom: 1 to: first with: buf startingAt: at.
    first < n ifTrue: [r primReplaceFrom: first + 1 to: n with: buf startingAt: 1].
    ^r
  ]
  "the index of the first byte b from offset off, nil if none"
  indexOf: b from: off [
    off to: count - 1 do: [:k | (buf basicAt: (start - 1 + k) \\ buf size + 1) = b ifTrue: [^k]].
    ^nil
  ]
  drop: n [ start := (start - 1 + n) \\ buf size + 1. count := count - n. count = 0 ifTrue: [start := 1] ]
  take: n [ | r | r := self copyAt: 0 count: n. self drop: n. ^r ]
]

"The TCP of an IpStack (IpStack>>tcp): its connections by local port and peer, its listeners,
 ports, the secret of the initial sequence numbers (RFC 6528), and the limits. Segments come from
 the stack (receive:), timers from its tick, acknowledgements put off go when it is idle."
Object subclass: TcpLayer [
  | stack connections all count listeners nextPort secret maxConnections msl stats |
  TcpLayer class >> on: anIpStack [ ^self new setStack: anIpStack ]
  setStack: s [
    stack := s. connections := Dictionary new. all := OrderedCollection new. count := 0. listeners := Dictionary new. nextPort := 49152.
    secret := (s now * 2654435761 + s mac hash + self identityHash) bitAnd: 16rFFFFFFFF.
    maxConnections := 512. msl := 30000
  ]
  stack [ ^stack ]
  now [ ^stack now ]
  "the secret of the initial sequence numbers (tests set it)"
  secret: n [ secret := n ]
  maxConnections [ ^maxConnections ]
  maxConnections: n [ maxConnections := n ]
  "the maximum segment lifetime in ms (TIME-WAIT lasts twice that)"
  msl [ ^msl ]
  msl: ms [ msl := ms ]
  count: aKey [ stack count: aKey ]
  "the connections (TcpConnection), oldest first; also kept in a list, which the timers and the
   delayed ACKs walk (a dictionary walk cost a quarter of a fuzz input)"
  connections [ ^all copy ]
  connectionCount [ ^count ]
  listeners [ ^listeners ]
  connectionAt: localPort ip: remoteIp port: remotePort [
    ^(connections at: localPort ifAbsent: [^nil]) at: (remoteIp bitShift: 16) + remotePort ifAbsent: [nil]
  ]
  add: aConnection [
    (connections at: aConnection localPort ifAbsentPut: [Dictionary new]) at: aConnection peerKey put: aConnection.
    all add: aConnection.
    count := count + 1
  ]
  remove: aConnection [
    | d |
    d := connections at: aConnection localPort ifAbsent: [^self].
    (d at: aConnection peerKey ifAbsent: [nil]) == aConnection ifFalse: [^self].
    d removeKey: aConnection peerKey.
    d isEmpty ifTrue: [connections removeKey: aConnection localPort].
    all remove: aConnection ifAbsent: [nil].
    count := count - 1
  ]
  "room for one more connection: if the stack is full, the oldest in TIME-WAIT goes"
  makeRoom [
    | old |
    count < maxConnections ifTrue: [^true].
    old := nil.
    self connections do: [:c | (c state = #timeWait and: [old isNil or: [c lastHeard < old lastHeard]]) ifTrue: [old := c]].
    old isNil ifTrue: [self count: #tcpTooManyConnections. ^false].
    old finish.
    ^true
  ]
  isPortUsed: n [ ^(listeners includesKey: n) or: [connections includesKey: n] ]
  freePort [
    16000 timesRepeat: [ | p |
      p := nextPort.
      nextPort := nextPort = 65535 ifTrue: [49152] ifFalse: [nextPort + 1].
      (self isPortUsed: p) ifFalse: [^p]].
    ^NetError signal: 'TCP: no free port'
  ]
  "an initial sequence number for a connection (RFC 6528: a clock of 4 us and a hash of the
   connection's addresses and a secret)"
  issFor: localPort ip: remoteIp port: remotePort [
    | h |
    h := (((remoteIp bitXor: secret) * 2654435761) + (remotePort * 40503) + (localPort * 69069) + stack ip) bitAnd: 16rFFFFFFFF.
    h := ((h bitXor: (h bitShift: -15)) * 2246822519) bitAnd: 16rFFFFFFFF.
    ^(self now * 250 + h) bitAnd: 16rFFFFFFFF
  ]
  "a TcpConnection opened to address:port (a.b.c.d or an Integer): its SYN sent"
  connect: anAddress port: aPort [
    | ip c lp |
    ip := NetBytes address: anAddress.
    (aPort between: 1 and: 65535) ifFalse: [^NetError signal: 'TCP: port ' , aPort printString].
    stack ip = 0 ifTrue: [^NetError signal: 'TCP: no address'].
    self makeRoom ifFalse: [^NetError signal: 'TCP: too many connections'].
    lp := self freePort.
    c := TcpConnection layer: self localPort: lp remoteIp: ip remotePort: aPort.
    self add: c.
    c openActive.
    ^c
  ]
  "a TcpListener on port n (0: a free one), accepting backlog connections before accept takes them"
  listen: n backlog: backlog [
    | p l |
    p := n = 0 ifTrue: [self freePort] ifFalse: [n].
    (p between: 1 and: 65535) ifFalse: [^NetError signal: 'TCP: port ' , p printString].
    (listeners includesKey: p) ifTrue: [^NetError signal: 'TCP: port ' , p printString , ' in use'].
    l := TcpListener layer: self port: p backlog: ((backlog max: 1) min: 128).
    listeners at: p put: l.
    ^l
  ]
  listen: n [ ^self listen: n backlog: 16 ]
  removeListener: aListener [ (listeners at: aListener port ifAbsent: [nil]) == aListener ifTrue: [listeners removeKey: aListener port] ]
  "a segment to the peer of a connection (or to anyone: answers to segments without one)"
  send: aSegment to: remoteIp [
    self count: #tcpSent.
    stack sendIp: (aSegment bytesFrom: stack ip to: remoteIp) protocol: Ipv4Packet tcp to: remoteIp
  ]
  "an IPv4 packet for TCP"
  receive: p [
    | s c l |
    (p dst = stack ip and: [stack ip ~= 0]) ifFalse: [^self count: #tcpNotForUs].
    s := TcpSegment fromBytes: p payload src: p src dst: p dst.
    self count: #tcpReceived.
    c := self connectionAt: s dstPort ip: p src port: s srcPort.
    c notNil ifTrue: [^c receiveSegment: s].
    l := listeners at: s dstPort ifAbsent: [nil].
    l notNil ifTrue: [^l receive: s from: p src].
    self count: #tcpNoConnection.
    self reset: s from: p src
  ]
  "the reset answering a segment that reached nothing (RFC 9293 3.10.7.1)"
  reset: s from: remoteIp [
    | r |
    s isRst ifTrue: [^self].
    self count: #tcpResetSent.
    r := s isAck
      ifTrue: [TcpSegment from: s dstPort to: s srcPort seq: s ack ack: 0 flags: TcpSegment rst window: 0 data: '']
      ifFalse: [TcpSegment from: s dstPort to: s srcPort seq: 0 ack: (TcpSeq add: s length to: s seq) flags: TcpSegment rst + TcpSegment ack window: 0 data: ''].
    self send: r to: remoteIp
  ]
  idle [ all do: [:c | c sendAckIfOwed] ]
  tick: t [
    self connections do: [:c | c tick: t].
    listeners do: [:l | l tick: t]
  ]
]

"A listening port: SYNs make connections (half-open, 64 at most, the oldest dropped first),
 which wait in its accept queue once established (backlog at most; SYNs refused meanwhile)"
Object subclass: TcpListener [
  | layer port backlog halfOpen queue sem closed watcher |
  TcpListener class >> layer: aLayer port: p backlog: n [ ^self new setLayer: aLayer port: p backlog: n ]
  setLayer: l port: p backlog: n [ layer := l. port := p. backlog := n. halfOpen := OrderedCollection new. queue := SharedQueue new. sem := Semaphore new. closed := false ]
  port [ ^port ]
  backlog [ ^backlog ]
  halfOpen [ ^halfOpen ]
  queued [ ^queue size ]
  isClosed [ ^closed ]
  receive: s from: remoteIp [
    | c |
    s isRst ifTrue: [^self].
    s isAck ifTrue: [^layer reset: s from: remoteIp].
    s isSyn ifFalse: [^self].
    queue size >= backlog ifTrue: [^layer count: #tcpListenOverflow].
    halfOpen size >= 64 ifTrue: [layer count: #tcpSynDropped. halfOpen removeFirst finish].
    layer makeRoom ifFalse: [^self].
    c := TcpConnection layer: layer localPort: port remoteIp: remoteIp remotePort: s srcPort.
    c listener: self.
    halfOpen add: c.
    layer add: c.
    c openPassive: s
  ]
  "a half-open connection established, or gone"
  established: c [
    halfOpen remove: c ifAbsent: [^self].
    closed ifTrue: [^c abort].
    queue nextPut: c.
    sem signal.
    watcher isNil ifFalse: [watcher wake]
  ]
  "anObject is sent wake when a connection is queued or the listener closed (TcpSocketListener)"
  watcher: anObject [ watcher := anObject ]
  forget: c [ halfOpen remove: c ifAbsent: [nil] ]
  "a connection that wants to be queued: is there room?"
  hasRoom [ ^queue size < backlog ]
  "an established connection, without waiting (nil if none)"
  acceptNow [ ^queue tryNext ]
  "waits for one (nil after ms, or once closed)"
  acceptTimeoutMs: ms [
    | end c |
    end := Delay millisecondClock + ms.
    [closed or: [(c := queue tryNext) notNil or: [Delay millisecondClock >= end]]] whileFalse: [
      sem waitTimeoutMs: (end - Delay millisecondClock max: 1)].
    ^c
  ]
  accept [ | c | [closed or: [(c := queue tryNext) notNil]] whileFalse: [sem wait]. ^c ]
  "no more connections: those not yet taken are reset"
  close [ closed := true. sem signal. watcher isNil ifFalse: [watcher wake]. layer stack later: [:s | self closeInStack] ]
  closeInStack [
    | c |
    layer removeListener: self.
    halfOpen asArray do: [:x | x abort].
    [(c := queue tryNext) notNil] whileTrue: [c abort]
  ]
  tick: t [ ]
  printOn: aStream [ aStream nextPutAll: 'TcpListener on '; print: port ]
]

"A TCP connection (its control block, RFC 9293 3.3.1): the state, both sides' numbers and windows,
 the send and receive rings, the segments that came out of order, the timers. The stack's process
 runs everything but the application's side (send:, receive..., close), which only touches the
 rings under the lock and asks the stack for the rest (IpStack>>later:). States: #synSent
 #synReceived #established #finWait1 #finWait2 #closeWait #closing #lastAck #timeWait #closed."
Object subclass: TcpConnection [
  | layer state localPort remoteIp remotePort iss irs sndUna sndNxt sndMax sndWnd sndWl1 sndWl2 sndScale sndMss maxSndWnd
    rcvNxt rcvScale rcvRight wantScale tx txBase rx ooo finQueued finSent finAcked gotFin
    srtt rttvar rto rtoAt retries timedSeq timedAt cwnd ssthresh dupAcks recover inRecovery
    ackOwed segsOwed persistAt persistBackoff closeAt lastHeard keepIdle keepProbes listener
    lock sem error nodelay counters lastOddAck |
  TcpConnection class >> layer: l localPort: lp remoteIp: ip remotePort: rp [ ^self new setLayer: l localPort: lp remoteIp: ip remotePort: rp ]
  TcpConnection class >> mss [ ^1460 ]
  TcpConnection class >> bufferSize [ ^131072 ]
  setLayer: l localPort: lp remoteIp: ip remotePort: rp [
    layer := l. localPort := lp. remoteIp := ip. remotePort := rp. state := #closed.
    tx := TcpRing new: self class bufferSize. rx := TcpRing new: self class bufferSize. ooo := OrderedCollection new.
    finQueued := false. finSent := false. finAcked := false. gotFin := false.
    rto := 1000. retries := 0. dupAcks := 0. inRecovery := false. ackOwed := false. segsOwed := 0.
    sndScale := 0. rcvScale := 0. wantScale := 2. sndMss := 536. sndWnd := 0. maxSndWnd := 0.
    lock := Semaphore forMutualExclusion. sem := Semaphore new. nodelay := false. lastHeard := l now.
    counters := Dictionary new
  ]
  layer [ ^layer ]
  state [ ^state ]
  localPort [ ^localPort ]
  remoteIp [ ^remoteIp ]
  remotePort [ ^remotePort ]
  peerKey [ ^(remoteIp bitShift: 16) + remotePort ]
  listener: l [ listener := l ]
  lastHeard [ ^lastHeard ]
  now [ ^layer now ]
  "--- what tests and measurements look at"
  sndUna [ ^sndUna ]
  sndNxt [ ^sndNxt ]
  rcvNxt [ ^rcvNxt ]
  rto [ ^rto ]
  srtt [ ^srtt ]
  cwnd [ ^cwnd ]
  ssthresh [ ^ssthresh ]
  sndWnd [ ^sndWnd ]
  sndMss [ ^sndMss ]
  sndScale [ ^sndScale ]
  rcvScale [ ^rcvScale ]
  oooCount [ ^ooo size ]
  counters [ ^counters ]
  counter: k [ ^counters at: k ifAbsent: [0] ]
  bump: k [ counters at: k put: (counters at: k ifAbsent: [0]) + 1 ]
  "the window scale offered in our SYN (0 to 14; nil: none offered)"
  wantScale: n [ wantScale := n ]
  "keep-alive: a probe after ms without hearing the peer, then every 75 s; 9 unanswered and the
   connection is reset (nil: none, the default)"
  keepAliveMs: ms [ keepIdle := ms. keepProbes := 0 ]
  "no Nagle: small segments go at once"
  nodelay: aBoolean [ nodelay := aBoolean ]
  isSynchronized [ ^#(#established #finWait1 #finWait2 #closeWait #closing #lastAck #timeWait) includes: state ]
  "what is in flight from sndNxt (after a timeout, sndNxt went back to sndUna)"
  flight [ ^TcpSeq diff: sndNxt minus: sndUna ]
  outstanding [ ^TcpSeq diff: sndMax minus: sndUna ]

  "--- opening"
  openActive [
    iss := layer issFor: localPort ip: remoteIp port: remotePort.
    self initSendAt: iss.
    state := #synSent.
    self sendSyn
  ]
  openPassive: s [
    iss := layer issFor: localPort ip: remoteIp port: remotePort.
    self initSendAt: iss.
    self takeSyn: s.
    state := #synReceived.
    self sendSyn
  ]
  initSendAt: n [ sndUna := n. sndNxt := TcpSeq add: 1 to: n. sndMax := sndNxt. txBase := sndNxt ]
  "the peer's SYN: its number and options (window scaling only if both offer it)"
  takeSyn: s [
    irs := s seq. rcvNxt := TcpSeq add: 1 to: s seq.
    sndMss := s mss isNil ifTrue: [536] ifFalse: [(s mss max: 88) min: self class mss].
    (s wscale notNil and: [wantScale notNil])
      ifTrue: [sndScale := s wscale. rcvScale := wantScale]
      ifFalse: [sndScale := 0. rcvScale := 0. wantScale := nil].
    sndWnd := s window. maxSndWnd := sndWnd. sndWl1 := s seq. sndWl2 := s ack.
    cwnd := sndMss * (sndMss > 1095 ifTrue: [3] ifFalse: [4]). ssthresh := 16r3FFFFFFF.
    rcvRight := rcvNxt
  ]
  "SYN (synSent) or SYN-ACK (synReceived), with our MSS and window scale"
  sendSyn [
    | s |
    s := TcpSegment from: localPort to: remotePort seq: iss ack: (state = #synSent ifTrue: [0] ifFalse: [rcvNxt])
      flags: (state = #synSent ifTrue: [TcpSegment syn] ifFalse: [TcpSegment syn + TcpSegment ack])
      window: (rx free min: 65535) data: ''.
    s mss: self class mss.
    wantScale isNil ifFalse: [s wscale: wantScale].
    timedSeq isNil ifTrue: [retries = 0 ifTrue: [timedSeq := iss. timedAt := self now]].
    rtoAt := self now + rto.
    layer send: s to: remoteIp
  ]

  "--- segments out"
  "the right edge of the window the receive ring allows (at most 65535 once scaled)"
  potentialRight [ ^TcpSeq add: (((rx free bitShift: 0 - rcvScale) min: 65535) bitShift: rcvScale) to: rcvNxt ]
  "the window we offer: the free room of the receive ring, scaled, never moving its right edge
   back (RFC 9293 3.8.6.2.2)"
  windowField [
    | r |
    r := self potentialRight.
    (TcpSeq is: rcvRight before: r) ifTrue: [rcvRight := r].
    ^((TcpSeq diff: rcvRight minus: rcvNxt) bitShift: 0 - rcvScale) min: 65535
  ]
  segmentSeq: q flags: f data: d [
    ^TcpSegment from: localPort to: remotePort seq: q ack: rcvNxt flags: f + TcpSegment ack window: self windowField data: d
  ]
  "an ACK answering an odd segment (outside the window, a SYN or RST to challenge, the ACK of
   nothing sent): one per 500 ms at most (RFC 5961 10), else two ends disagreeing on the numbers
   (a segment forged with them) answer each other's ACKs for ever"
  sendOddAck [
    (lastOddAck notNil and: [self now - lastOddAck < 500]) ifTrue: [^self bump: #oddAckLimited].
    lastOddAck := self now.
    self sendAck
  ]
  sendAck [
    ackOwed := false. segsOwed := 0.
    layer send: (self segmentSeq: sndNxt flags: 0 data: '') to: remoteIp
  ]
  sendAckIfOwed [ ackOwed ifTrue: [self isSynchronized ifTrue: [self sendAck] ifFalse: [ackOwed := false]] ]
  "the segment from number q, of n bytes at most (and the FIN when it ends the data): the
   sequence space it took"
  transmitAt: q max: n [
    | off size k d fin f |
    off := TcpSeq diff: q minus: txBase.
    size := lock critical: [tx size].
    k := ((size - off) max: 0) min: n.
    d := k = 0 ifTrue: [''] ifFalse: [lock critical: [tx copyAt: off count: k]].
    fin := finQueued and: [off + k = size].
    (k = 0 and: [fin not]) ifTrue: [^0].
    f := fin ifTrue: [TcpSegment fin] ifFalse: [0].
    (k > 0 and: [off + k = size]) ifTrue: [f := f + TcpSegment psh].
    ackOwed := false. segsOwed := 0.
    layer send: (self segmentSeq: q flags: f data: d) to: remoteIp.
    fin ifTrue: [finSent := true. ^k + 1].
    ^k
  ]
  "sends what the windows, Nagle and the data allow"
  output [
    | size |
    self isSynchronized ifFalse: [^self].
    [self outputOne] whileTrue.
    size := lock critical: [tx size].
    "the peer's window closed with data waiting: probe it"
    (sndWnd = 0 and: [self outstanding = 0 and: [size > (TcpSeq diff: sndNxt minus: txBase)]])
      ifTrue: [persistAt isNil ifTrue: [persistBackoff := rto. persistAt := self now + rto]]
      ifFalse: [sndWnd > 0 ifTrue: [persistAt := nil]]
  ]
  "one segment if the windows, Nagle (RFC 896) and the sender's silly-window rule allow it: a
   piece shorter than a segment goes only when it ends the data and nothing is in flight (or
   nodelay, or with the FIN), or when nothing is in flight; true if one went"
  outputOne [
    | size off avail usable n finNow k |
    size := lock critical: [tx size].
    off := TcpSeq diff: sndNxt minus: txBase.
    off > size ifTrue: [^false].
    avail := size - off.
    usable := ((sndWnd min: cwnd) - self flight) max: 0.
    n := (avail min: sndMss) min: usable.
    finNow := finQueued and: [n = avail].
    (n = 0 and: [finNow not]) ifTrue: [^false].
    (n = sndMss or: [(n = avail and: [nodelay or: [finNow or: [self flight = 0]]]) or: [self flight = 0 and: [n > 0]]])
      ifFalse: [^false].
    (timedSeq isNil and: [sndNxt = sndMax and: [n > 0]]) ifTrue: [timedSeq := sndNxt. timedAt := self now].
    k := self transmitAt: sndNxt max: n.
    k = 0 ifTrue: [^false].
    sndNxt := TcpSeq add: k to: sndNxt.
    (TcpSeq is: sndMax before: sndNxt) ifTrue: [sndMax := sndNxt].
    rtoAt isNil ifTrue: [rtoAt := self now + rto].
    ^true
  ]

  "--- segments in (RFC 9293 3.10.7)"
  receiveSegment: s [
    lastHeard := self now. keepProbes := 0.
    state = #synSent ifTrue: [^self receiveInSynSent: s].
    "the peer's SYN again (our SYN-ACK lost): answered again"
    (state = #synReceived and: [s isSyn and: [s isAck not and: [s seq = irs]]]) ifTrue: [^self sendSyn].
    (self acceptable: s) ifFalse: [
      self bump: #unacceptable.
      s isRst ifFalse: [self sendOddAck].
      ^self].
    s isRst ifTrue: [^self receiveRst: s].
    s isSyn ifTrue: [
      (state = #synReceived and: [listener notNil]) ifTrue: [^self finish].
      "RFC 5961 4.2: a challenge acknowledgement"
      self bump: #challengeAck.
      ^self sendOddAck].
    s isAck ifFalse: [^self].
    state = #synReceived ifTrue: [
      ((TcpSeq is: sndUna before: s ack) and: [TcpSeq is: s ack atMost: sndMax])
        ifFalse: [^layer reset: s from: remoteIp].
      (listener notNil and: [listener hasRoom not]) ifTrue: [^layer count: #tcpListenOverflow].
      state := #established.
      sndWnd := s window bitShift: sndScale. sndWl1 := s seq. sndWl2 := s ack.
      listener isNil ifFalse: [listener established: self. listener := nil]].
    (self receiveAck: s) ifFalse: [^self].
    state = #closed ifTrue: [^self].
    (s data notEmpty or: [s isFin]) ifTrue: [self receiveData: s].
    self output.
    self wake
  ]
  "is the segment inside our window (RFC 9293 3.10.7.4, first check)?"
  acceptable: s [
    | len wnd |
    len := s length.
    wnd := (TcpSeq diff: rcvRight minus: rcvNxt) max: rx free.
    len = 0 ifTrue: [^wnd = 0 ifTrue: [s seq = rcvNxt] ifFalse: [TcpSeq is: s seq in: rcvNxt size: wnd]].
    wnd = 0 ifTrue: [^false].
    ^(TcpSeq is: s seq in: rcvNxt size: wnd) or: [TcpSeq is: (TcpSeq add: len - 1 to: s seq) in: rcvNxt size: wnd]
  ]
  receiveInSynSent: s [
    s isAck ifTrue: [
      ((TcpSeq is: iss before: s ack) and: [TcpSeq is: s ack atMost: sndMax])
        ifFalse: [^s isRst ifFalse: [layer reset: s from: remoteIp]]].
    s isRst ifTrue: [
      s isAck ifTrue: [self fail: 'connection refused'].
      ^self].
    s isSyn ifFalse: [^self].
    self takeSyn: s.
    s isAck
      ifTrue: [
        sndUna := s ack.
        self sample.
        rtoAt := nil. retries := 0.
        state := #established.
        self sendAck.
        self output.
        self wake]
      ifFalse: [
        "simultaneous open: our SYN again, with the acknowledgement of theirs"
        state := #synReceived.
        self sendSyn]
  ]
  receiveRst: s [
    "RFC 1337: no assassination of TIME-WAIT"
    state = #timeWait ifTrue: [^self bump: #resetIgnored].
    s seq = rcvNxt ifFalse: [self bump: #challengeAck. ^self sendOddAck].
    self bump: #reset.
    (state = #synReceived and: [listener notNil]) ifTrue: [^self finish].
    self fail: 'connection reset'
  ]
  "the acknowledgement of a segment: false if the segment goes no further"
  receiveAck: s [
    | acked a |
    a := s ack.
    (TcpSeq is: sndMax before: a) ifTrue: [self sendOddAck. ^false].
    (TcpSeq is: sndUna before: a)
      ifTrue: [
        acked := TcpSeq diff: a minus: sndUna.
        self ackedTo: a count: acked.
        dupAcks := 0]
      ifFalse: [
        (a = sndUna and: [s data isEmpty and: [s isFin not and: [(s window bitShift: sndScale) = sndWnd and: [self outstanding > 0]]]])
          ifTrue: [self duplicateAck]].
    "the send window (RFC 9293 3.10.7.4, fifth check)"
    ((TcpSeq is: sndWl1 before: s seq) or: [sndWl1 = s seq and: [TcpSeq is: sndWl2 atMost: a]]) ifTrue: [
      sndWnd := s window bitShift: sndScale. sndWl1 := s seq. sndWl2 := a.
      maxSndWnd := maxSndWnd max: sndWnd].
    finAcked ifTrue: [
      state = #finWait1 ifTrue: [state := #finWait2. closeAt := self now + (2 * layer msl)].
      state = #closing ifTrue: [self enterTimeWait. ^false].
      state = #lastAck ifTrue: [self finish. ^false]].
    ^true
  ]
  "sndUna moves to a: the bytes acknowledged leave the send ring, the round trip is sampled,
   the congestion window grows (or NewReno recovery goes on)"
  ackedTo: a count: acked [
    | bytes |
    bytes := (TcpSeq diff: a minus: txBase) min: (lock critical: [tx size]).
    bytes > 0 ifTrue: [lock critical: [tx drop: bytes]. txBase := TcpSeq add: bytes to: txBase].
    (finSent and: [(lock critical: [tx isEmpty]) and: [a = (TcpSeq add: 1 to: txBase)]]) ifTrue: [finAcked := true].
    sndUna := a.
    (TcpSeq is: sndNxt before: sndUna) ifTrue: [sndNxt := sndUna].
    (timedSeq notNil and: [TcpSeq is: timedSeq before: a]) ifTrue: [self sample].
    retries := 0.
    inRecovery
      ifTrue: [
        (TcpSeq is: a before: recover)
          ifTrue: [
            "a partial acknowledgement: the next hole retransmitted, the window deflated"
            self bump: #partialAck.
            self transmitAt: sndUna max: sndMss.
            cwnd := (cwnd - acked + sndMss) max: sndMss]
          ifFalse: [cwnd := ssthresh. inRecovery := false]]
      ifFalse: [
        cwnd < ssthresh
          ifTrue: [cwnd := cwnd + (acked min: sndMss)]
          ifFalse: [cwnd := cwnd + ((sndMss * sndMss // cwnd) max: 1)].
        cwnd := cwnd min: 4 * self class bufferSize].
    rtoAt := sndUna = sndMax ifTrue: [nil] ifFalse: [self now + rto].
    self wake
  ]
  "a round trip measured (RFC 6298 2): srtt, rttvar, the timeout between 200 ms and 60 s"
  sample [
    | r |
    timedSeq isNil ifTrue: [^self].
    r := (self now - timedAt) max: 0.
    timedSeq := nil.
    srtt isNil
      ifTrue: [srtt := r. rttvar := r // 2]
      ifFalse: [rttvar := (3 * rttvar + (srtt - r) abs) // 4. srtt := (7 * srtt + r) // 8].
    rto := ((srtt + (100 max: 4 * rttvar)) max: 200) min: 60000
  ]
  duplicateAck [
    dupAcks := dupAcks + 1.
    self bump: #dupAck.
    (dupAcks = 3 and: [inRecovery not and: [recover isNil or: [TcpSeq is: recover atMost: sndUna]]]) ifTrue: [
      "fast retransmit (RFC 5681 3.2, RFC 6582)"
      self bump: #fastRetransmit.
      ssthresh := (self outstanding // 2) max: 2 * sndMss.
      recover := sndMax.
      inRecovery := true.
      timedSeq := nil.
      self transmitAt: sndUna max: sndMss.
      cwnd := ssthresh + (3 * sndMss).
      ^self].
    (dupAcks > 3 and: [inRecovery]) ifTrue: [cwnd := cwnd + sndMss]
  ]
  "data and FIN, in order (what came early kept, 32 segments at most, inside the window)"
  receiveData: s [
    | q d fin |
    (#(#established #finWait1 #finWait2) includes: state) ifFalse: [^self].
    q := s seq. d := s data. fin := s isFin.
    "the part already received cut (a FIN already received too)"
    (TcpSeq is: q before: rcvNxt) ifTrue: [ | cut |
      cut := TcpSeq diff: rcvNxt minus: q.
      cut >= d size
        ifTrue: [fin := fin and: [cut = d size]. d := '']
        ifFalse: [d := d copyFrom: cut + 1 to: d size].
      q := rcvNxt].
    q = rcvNxt
      ifFalse: [
        self keepEarly: q data: d fin: fin.
        ^self sendAck].
    self take: d fin: fin.
    self takeEarly.
    (ooo notEmpty or: [d size < s data size or: [ackOwed and: [d isEmpty and: [fin not]]]]) ifTrue: [^self sendAck].
    ackOwed := true.
    segsOwed := segsOwed + 1.
    (segsOwed >= 2 or: [gotFin]) ifTrue: [self sendAck]
  ]
  "in-order bytes into the receive ring (what does not fit is dropped: the peer sends it again)"
  take: d fin: fin [
    | n |
    n := d isEmpty ifTrue: [0] ifFalse: [lock critical: [rx write: d from: 1]].
    rcvNxt := TcpSeq add: n to: rcvNxt.
    (TcpSeq is: rcvRight before: rcvNxt) ifTrue: [rcvRight := rcvNxt].
    n < d size ifTrue: [^self bump: #receiveRingFull].
    (fin and: [gotFin not]) ifTrue: [self receiveFin]
  ]
  keepEarly: q data: d fin: fin [
    | i |
    (TcpSeq diff: q minus: rcvNxt) >= rx free ifTrue: [^self bump: #beyondWindow].
    (ooo anySatisfy: [:e | (e at: 1) = q and: [(e at: 2) size >= d size]]) ifTrue: [^self bump: #duplicate].
    ooo size >= 32 ifTrue: [^self bump: #oooFull].
    i := 1.
    [i <= ooo size and: [TcpSeq is: ((ooo at: i) at: 1) before: q]] whileTrue: [i := i + 1].
    ooo add: {q. d. fin} beforeIndex: i.
    self bump: #outOfOrder
  ]
  takeEarly [
    [ooo notEmpty and: [TcpSeq is: (ooo first at: 1) atMost: rcvNxt]] whileTrue: [ | e cut d |
      e := ooo removeFirst.
      cut := TcpSeq diff: rcvNxt minus: (e at: 1).
      d := e at: 2.
      cut < d size
        ifTrue: [self take: (d copyFrom: cut + 1 to: d size) fin: (e at: 3)]
        ifFalse: [(cut = d size and: [e at: 3]) ifTrue: [self take: '' fin: true]]]
  ]
  receiveFin [
    gotFin := true.
    rcvNxt := TcpSeq add: 1 to: rcvNxt.
    (TcpSeq is: rcvRight before: rcvNxt) ifTrue: [rcvRight := rcvNxt].
    ooo := OrderedCollection new.
    state = #established ifTrue: [state := #closeWait].
    state = #finWait1 ifTrue: [finAcked ifTrue: [self enterTimeWait] ifFalse: [state := #closing]].
    state = #finWait2 ifTrue: [self enterTimeWait].
    ackOwed := true.
    self wake
  ]
  enterTimeWait [ state := #timeWait. closeAt := self now + (2 * layer msl). rtoAt := nil. persistAt := nil. self wake ]

  "--- timers"
  tick: t [
    (closeAt notNil and: [t >= closeAt]) ifTrue: [
      state = #finWait2 ifTrue: [self bump: #finWait2Timeout].
      ^self finish].
    (rtoAt notNil and: [t >= rtoAt]) ifTrue: [^self timeout].
    (persistAt notNil and: [t >= persistAt]) ifTrue: [
      self bump: #windowProbe.
      layer send: (self segmentSeq: (TcpSeq add: -1 to: sndUna) flags: 0 data: '') to: remoteIp.
      persistBackoff := (persistBackoff * 2) min: 60000.
      persistAt := t + persistBackoff].
    (keepIdle notNil and: [self isSynchronized and: [t - lastHeard >= (keepIdle + (keepProbes * 75000))]]) ifTrue: [
      keepProbes >= 9 ifTrue: [^self abortWith: 'connection timed out (keep-alive)'].
      keepProbes := keepProbes + 1.
      self bump: #keepAlive.
      layer send: (self segmentSeq: (TcpSeq add: -1 to: sndUna) flags: 0 data: '') to: remoteIp]
  ]
  "the retransmission timer went off: everything from sndUna again (go back), the congestion
   window to one segment, the timeout doubled; given up after 6 SYNs or 12 retransmissions"
  timeout [
    retries := retries + 1.
    self bump: #timeout.
    retries > ((#(#synSent #synReceived) includes: state) ifTrue: [6] ifFalse: [12]) ifTrue: [
      (state = #synReceived and: [listener notNil]) ifTrue: [^self finish].
      ^self abortWith: 'connection timed out'].
    rto := (rto * 2) min: 60000.
    timedSeq := nil.
    (#(#synSent #synReceived) includes: state) ifTrue: [^self sendSyn].
    ssthresh := (self outstanding // 2) max: 2 * sndMss.
    cwnd := sndMss.
    inRecovery := false. dupAcks := 0. recover := sndMax.
    sndNxt := sndUna.
    rtoAt := nil.
    self output.
    rtoAt isNil ifTrue: [rtoAt := self now + rto]
  ]

  "--- ending"
  "an error: the application told, the connection gone"
  fail: text [ error := text. self finish ]
  "a reset to the peer, then gone"
  abortWith: text [
    (self isSynchronized or: [state = #synReceived]) ifTrue: [
      layer send: (TcpSegment from: localPort to: remotePort seq: sndNxt ack: 0 flags: TcpSegment rst window: 0 data: '') to: remoteIp].
    self fail: text
  ]
  finish [
    state := #closed. rtoAt := nil. persistAt := nil. closeAt := nil.
    listener isNil ifFalse: [listener forget: self. listener := nil].
    layer remove: self.
    self wake
  ]
  wake [ sem signal ]

  "--- the application's side (any process; the stack's work goes through IpStack>>later:)"
  isConnected [ ^#(#established #finWait1 #finWait2 #closeWait #closing #lastAck #timeWait) includes: state ]
  isConnecting [ ^state = #synSent or: [state = #synReceived] ]
  hasError [ ^error notNil ]
  error [ ^error ]
  isClosed [ ^state = #closed ]
  "nothing more will come: the peer sent its FIN, or an error, or gone"
  ended [ ^gotFin or: [state = #closed] ]
  atEnd [ ^self buffered = 0 and: [self ended] ]
  peer [ ^(NetBytes ip: remoteIp) , ':' , remotePort printString ]
  "no certificate: TLS is a TlsStream on the connection"
  fingerprint [ ^nil ]
  localAddress [ ^(NetBytes ip: layer stack ip) , ':' , localPort printString ]
  buffered [ ^lock critical: [rx size] ]
  "the bytes the send ring can still take"
  sendRoom [ ^lock critical: [tx free] ]
  "what fits of aString into the send ring, without waiting: the bytes taken (the stack sends
   them)"
  write: aString [
    | n |
    (finQueued or: [state = #closed]) ifTrue: [^NetError signal: 'send: ' , (error ifNil: ['connection closed'])].
    aString isEmpty ifTrue: [^0].
    n := lock critical: [tx write: aString from: 1].
    n > 0 ifTrue: [layer stack later: [:st | self output]].
    ^n
  ]
  "aString queued whole: waits while the send ring is full (never call it from the stack's process)"
  send: aString [
    | off |
    off := 0.
    [off < aString size] whileTrue: [ | n |
      (finQueued or: [state = #closed]) ifTrue: [^NetError signal: 'send: ' , (error ifNil: ['connection closed'])].
      n := lock critical: [tx write: aString from: off + 1].
      n > 0 ifTrue: [off := off + n. layer stack later: [:st | self output]] ifFalse: [
        self waitUntil: [self sendRoom > 0 or: [finQueued or: [state = #closed]]]]].
    ^aString
  ]
  sendLine: aString [ ^self send: aString , (String with: (Character value: 10)) ]
  "the receive ring read: when the window it offers grows by two segments or half the ring, the
   peer is told"
  "the receive ring read: if the window offered had shrunk under half the ring and can now grow
   by two segments, the peer is told (RFC 1122 4.2.3.3)"
  taken [
    (TcpSeq diff: rcvRight minus: rcvNxt) < (rx capacity // 2) ifFalse: [^self].
    (TcpSeq diff: (lock critical: [self potentialRight]) minus: rcvRight) >= (2 * self class mss)
      ifTrue: [layer stack later: [:st | self isSynchronized ifTrue: [self sendAck]]]
  ]
  receiveAvailable [ | r | r := lock critical: [rx take: rx size]. r isEmpty ifFalse: [self taken]. ^r ]
  "at most n bytes of what came"
  receiveAtMost: n [ | r | r := lock critical: [rx take: (n min: rx size)]. r isEmpty ifFalse: [self taken]. ^r ]
  "Socket's buffered reading (DbWebServer, X11): the stack fills the ring, nothing to pull; take:
   answers at most n bytes of what came"
  pull [ ]
  pull: n [ ]
  take: n [ ^self receiveAtMost: n ]
  "waits for data; '' at the end"
  receive [ self waitUntil: [self buffered > 0 or: [self ended]]. ^self receiveAvailable ]
  "exactly n bytes (fewer at the end), also more than the ring holds (a Wire frame of 256 KiB)"
  receive: n [
    | w got part |
    self waitUntil: [self buffered >= (n min: rx capacity) or: [self ended]].
    part := self receiveAtMost: n.
    part size = n ifTrue: [^part].
    w := WriteStream on: (String new: n).
    w nextPutAll: part.
    got := part size.
    [got < n] whileTrue: [
      self waitUntil: [self buffered >= (n - got min: rx capacity) or: [self ended]].
      part := self receiveAtMost: n - got.
      (part isEmpty and: [self ended]) ifTrue: [^w contents].
      w nextPutAll: part.
      got := got + part size].
    ^w contents
  ]
  "the next line (without its line feed or carriage return), nil at the end"
  nextLine [
    | i l |
    self waitUntil: [(lock critical: [rx indexOf: 10 from: 0]) notNil or: [self ended or: [rx free = 0]]].
    i := lock critical: [rx indexOf: 10 from: 0].
    i isNil ifTrue: [^self buffered > 0 ifTrue: [self receiveAvailable] ifFalse: [nil]].
    l := self receiveAtMost: i + 1.
    l := l copyFrom: 1 to: l size - 1.
    (l notEmpty and: [l last value = 13]) ifTrue: [l := l copyFrom: 1 to: l size - 1].
    ^l
  ]
  waitUntil: aBlock [ [sem setSignals: 0. aBlock value] whileFalse: [sem wait] ]
  waitUntil: aBlock timeoutMs: ms [
    | end ok |
    end := Delay millisecondClock + ms.
    [sem setSignals: 0. (ok := aBlock value) or: [Delay millisecondClock >= end]]
      whileFalse: [sem waitTimeoutMs: (end - Delay millisecondClock max: 1)].
    ^ok
  ]
  waitConnected [ ^self waitConnectedMs: 30000 ]
  waitConnectedMs: ms [
    (self waitUntil: [self isConnected or: [self isClosed]] timeoutMs: ms) ifFalse: [self abort. ^NetError signal: 'connect: timeout'].
    self isClosed ifTrue: [^NetError signal: 'connect: ' , (error ifNil: ['closed'])].
    ^self
  ]
  "no more data from us: the FIN goes after what is queued (unread data received: a reset)"
  close [ layer stack later: [:st | self closeInStack] ]
  closeInStack [
    state = #closed ifTrue: [^self].
    state = #synSent ifTrue: [^self finish].
    state = #synReceived ifTrue: [^self abortWith: 'closed'].
    (lock critical: [rx isEmpty]) ifFalse: [^self abortWith: 'closed with unread data'].
    finQueued ifTrue: [^self].
    finQueued := true.
    state = #established ifTrue: [state := #finWait1].
    state = #closeWait ifTrue: [state := #lastAck].
    self output
  ]
  "a reset to the peer, the connection gone at once"
  abort [ layer stack later: [:st | state = #closed ifFalse: [self abortWith: 'aborted']] ]
  printOn: aStream [ aStream nextPutAll: 'TcpConnection '; nextPutAll: self localAddress; nextPutAll: ' > '; nextPutAll: self peer; space; print: state ]
]

IpStack extend [
  "a TcpConnection to address:port (its SYN sent; waitConnected waits for it)"
  tcpConnect: anAddress port: aPort [ ^self tcp connect: anAddress port: aPort ]
  "a TcpListener on port n (0: a free one)"
  tcpListen: n [ ^self tcp listen: n ]
  tcpListen: n backlog: k [ ^self tcp listen: n backlog: k ]
]

"Sockets over the stack in Smalltalk (#628). TcpSockets use: anIpStackRunner makes Socket and
 ServerSocket send through its stack the TCP connections and listeners of the card: a connection
 to another machine is a TcpConnection (with 'tls' in its options, a TlsStream on it); a listener
 is a TcpSocketListener, which accepts from the card and from the machine itself. What stays on
 the VM's own sockets: Unix sockets, loopback and 'localhost', the machine's own address, and
 the child VMs (Backend is per VM). Names are resolved by the stack's resolver."
Object subclass: TcpSockets [
  | runner |
  TcpSockets class >> on: anIpStackRunner [ ^self new setRunner: anIpStackRunner ]
  "the sockets of this VM through the stack of anIpStackRunner (nil: the VM's own sockets again)"
  TcpSockets class >> use: anIpStackRunnerOrNil [ Socket backend: (anIpStackRunnerOrNil ifNotNil: [:r | self on: r]) ]
  setRunner: r [ runner := r ]
  runner [ ^runner ]
  "{host. port} of 'host:port', nil for a Unix socket or no port"
  hostAndPort: anAddress [
    | i |
    (anAddress startsWith: 'unix:') ifTrue: [^nil].
    i := anAddress size.
    [i > 0 and: [(anAddress at: i) ~= $:]] whileTrue: [i := i - 1].
    i <= 1 ifTrue: [^nil].
    ^{anAddress copyFrom: 1 to: i - 1. (anAddress copyFrom: i + 1 to: anAddress size) asInteger}
  ]
  "the machine itself: loopback, 'localhost', its own address"
  isLocal: host [
    | ip |
    (host = 'localhost' or: [host startsWith: '127.']) ifTrue: [^true].
    ip := NetBytes parseIp: host.
    ^ip notNil and: [ip = (runner sync: [:st | st ip])]
  ]
  handles: anAddress [
    | hp |
    hp := self hostAndPort: anAddress.
    ^hp notNil and: [(hp at: 2) notNil and: [(self isLocal: (hp at: 1)) not]]
  ]
  "the address of a host name (dotted, or asked of the stack's name servers, 5 s at most)"
  resolve: host [
    (NetBytes parseIp: host) ifNotNil: [:ip | ^ip].
    ^((runner sync: [:st | st resolve: host]) waitTimeoutMs: 5000) first
  ]
  "the value of key= among the words of opts, or nil"
  option: key in: words [ | w | w := words detect: [:x | x startsWith: key , '='] ifNone: [^nil]. ^w copyFrom: key size + 2 to: w size ]
  connect: anAddress options: opts [
    | hp ip c words |
    hp := self hostAndPort: anAddress.
    hp isNil ifTrue: [^NetError signal: 'not a host:port address: ' , anAddress].
    ip := self resolve: (hp at: 1).
    c := runner sync: [:st | st tcpConnect: ip port: (hp at: 2)].
    words := opts substrings.
    (words includes: 'tls') ifFalse: [^c].
    ^TlsStream on: c config: (TlsConfig client: (hp at: 1) pin: (self option: 'pin' in: words))
  ]
  "a listener on the card and on the VM's sockets (the same port; 0: the VM's choice); with TLS,
   each connection from the card is wrapped in a server TlsStream. When the VM's sockets refuse
   TLS (a bare-metal kernel without it), the VM's listener is in clear and its connections are
   wrapped the same way. Not through ServerSocket's own fallback (tlsOver:), which would listen
   through this backend again: the card's port taken twice ('TCP: port N in use')"
  listen: anAddress options: opts [
    | local words tls wrapLocal |
    words := opts substrings.
    tls := (words includes: 'tls')
      ifTrue: [TlsConfig serverCert: (self option: 'cert' in: words) key: (self option: 'key' in: words)]
      ifFalse: [nil].
    wrapLocal := false.
    local := ServerSocket vmListenAddress: anAddress options: opts ifNoTls: [
      wrapLocal := true.
      ServerSocket vmListenAddress: anAddress options: ((words reject: [:w | w = 'tls' or: [(w startsWith: 'cert=') or: [w startsWith: 'key=']]]) inject: '' into: [:a :w | a , ' ' , w])].
    ^(TcpSocketListener local: local stack: (runner sync: [:st | st tcpListen: local port backlog: 32]) tls: tls) wrapLocal: wrapLocal
  ]
]

"A ServerSocket's protocol over two listeners: the VM's (connections from the machine itself)
 and the stack's (from the card; with TLS, a TlsStream on each connection taken)"
Object subclass: TcpSocketListener [
  | local stack tls sem fingerprint wrapLocal |
  TcpSocketListener class >> local: aServerSocket stack: aTcpListener tls: aTlsConfigOrNil [ ^self new setLocal: aServerSocket stack: aTcpListener tls: aTlsConfigOrNil ]
  setLocal: l stack: t tls: c [
    local := l. stack := t. tls := c. sem := Semaphore new. wrapLocal := false. stack watcher: self.
    "the certificate and its key read once here: a bad one fails the listen, not each accept"
    tls isNil ifFalse: [fingerprint := [TlsStream fingerprintOf: tls] ifCurtailed: [local close. stack close]]
  ]
  "the VM's listener is in clear although the listener is TLS: its connections are wrapped too"
  wrapLocal: aBoolean [ wrapLocal := aBoolean ]
  wake [ sem signal ]
  port [ ^local port ]
  localAddress [ ^local localAddress ]
  "with TLS, SHA-256 of our certificate"
  fingerprint [ ^tls isNil ifTrue: [local fingerprint] ifFalse: [fingerprint] ]
  isClosed [ ^local isClosed ]
  hasPending [ ^local hasPending or: [stack queued > 0] ]
  acceptNow [
    | c |
    c := local acceptNow.
    c isNil
      ifTrue: [c := stack acceptNow]
      ifFalse: [wrapLocal ifFalse: [^c]].
    (c isNil or: [tls isNil]) ifTrue: [^c].
    ^TlsStream on: c config: tls
  ]
  accept [
    | c |
    [sem setSignals: 0. Job addWaiter: self key: local waitKey. local isClosed or: [(c := self acceptNow) notNil]] whileFalse: [sem wait].
    Job removeWaiter: self key: local waitKey.
    ^c
  ]
  close [ local close. stack close. sem signal ]
  printOn: aStream [ aStream nextPutAll: 'TcpSocketListener('; print: self port; nextPut: $) ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Delay Dictionary IpStack Ipv4Packet Job NetBytes NetError NetFormatError Object OrderedCollection Semaphore ServerSocket SharedQueue Socket String TlsConfig TlsStream WriteStream"
