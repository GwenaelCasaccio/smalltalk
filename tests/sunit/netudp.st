"The TCP/IP stack in Smalltalk, step 9 (#626; st/kernel/88-netip.st): UDP, the DHCP client and the
 DNS resolver. Each format written and read back and what its parser refuses (NetFormatError
 only); then two stacks on a simulated wire, driven deterministically with a clock of their own:
 datagrams between ports, port unreachable, a DHCP server and a name server written here (lease,
 renewal, refusal, expiry; answers, aliases, compression, unknown names, servers that do not
 answer, hostile answers)."
TestCase subclass: NetUdpTest [
  | now a b wire |
  setUp [
    now := 1000.
    a := IpStack mac: '52:54:00:00:00:0a'.
    a address: '10.0.0.10' prefix: 24 gateway: '10.0.0.1'.
    b := IpStack mac: '52:54:00:00:00:0b'.
    b address: '10.0.0.1' prefix: 24.
    a clock: [now]. b clock: [now].
    wire := SimulatedWire new.
    wire connect: a to: b
  ]
  ip: aString [ ^NetBytes parseIp: aString ]
  refuses: aBlock [ ^[aBlock value. false] on: NetFormatError do: [:e | true] ]
  advance: ms [ now := now + ms. a tick. b tick. wire flush ]

  testDatagrams [
    | d e bytes |
    d := UdpDatagram from: 1234 to: 53 data: 'hello'.
    bytes := d bytesFrom: a ip to: b ip.
    (self expect: bytes size) to equal: 13.
    e := UdpDatagram fromBytes: bytes src: a ip dst: b ip.
    (self expect: e srcPort) to equal: 1234.
    (self expect: e dstPort) to equal: 53.
    (self expect: e data) to equal: 'hello'.
    "the pseudo-header is in the checksum"
    (self expect: (self refuses: [UdpDatagram fromBytes: bytes src: a ip dst: (self ip: '10.0.0.2')])) to beTrue.
    "no checksum: accepted"
    NetBytes put16: bytes at: 7 value: 0.
    (self expect: (UdpDatagram fromBytes: bytes src: 0 dst: 0) data) to equal: 'hello'.
    "padding after the length ignored; a length beyond the bytes or under 8 refused"
    (self expect: (UdpDatagram fromBytes: bytes , 'xx' src: 0 dst: 0) data) to equal: 'hello'.
    NetBytes put16: bytes at: 5 value: 14.
    (self expect: (self refuses: [UdpDatagram fromBytes: bytes src: 0 dst: 0])) to beTrue.
    NetBytes put16: bytes at: 5 value: 7.
    (self expect: (self refuses: [UdpDatagram fromBytes: bytes src: 0 dst: 0])) to beTrue.
    (self expect: (self refuses: [UdpDatagram fromBytes: 'short' src: 0 dst: 0])) to beTrue
  ]
  testPortsOnTheWire [
    | pa pb r |
    pa := a udpBind: 0.
    pb := b udpBind: 7000.
    (self expect: pa port) to equal: 49152.
    (self expect: (a udpBind: 0) port) to equal: 49153.
    (self expect: [b udpBind: 7000]) to raise: NetError.
    (self expect: [b udpBind: 70000]) to raise: NetError.
    pa send: 'ping' to: '10.0.0.1' port: 7000.
    wire flush.
    r := pb tryReceive.
    (self expect: r data) to equal: 'ping'.
    (self expect: r srcIp) to equal: a ip.
    (self expect: r srcPort) to equal: 49152.
    pb send: 'pong' to: r srcIp port: r srcPort.
    wire flush.
    (self expect: pa tryReceive data) to equal: 'pong'.
    (self expect: pa tryReceive) to beNil.
    "a closed port: the sender is told (port unreachable), nothing queued"
    pb close.
    pa send: 'again' to: '10.0.0.1' port: 7000.
    wire flush.
    (self expect: (b statAt: #udpNoPort)) to equal: 1.
    (self expect: (a statAt: #icmpOther)) to equal: 1
  ]
  testPortQueueBounded [
    | pa pb |
    pa := a udpBind: 0.
    pb := b udpBind: 9.
    "the address resolved first (16 datagrams at most wait for it)"
    a ping: '10.0.0.1'.
    wire flush.
    70 timesRepeat: [pa send: 'x' to: '10.0.0.1' port: 9].
    wire flush.
    (self expect: pb dropped) to equal: 6.
    "a handler takes them instead"
    pb handler: [:r | pb send: r data , '!' to: r srcIp port: r srcPort].
    pa send: 'y' to: '10.0.0.1' port: 9.
    wire flush.
    (self expect: pa tryReceive data) to equal: 'y!'
  ]

  "a DHCP server on b: offers 10.0.0.50/24, router 10.0.0.1, name server 10.0.0.1, a lease of
   lease seconds; nak: true refuses requests"
  dhcpServerLease: lease nak: nak [
    | p |
    p := b udpBind: 67.
    p handler: [:r | | m o |
      m := DhcpMessage fromBytes: r data.
      o := DhcpMessage op: 2 xid: m xid chaddr: m chaddr.
      o yiaddr: (self ip: '10.0.0.50').
      o type: (m type = DhcpMessage discover
        ifTrue: [DhcpMessage offer]
        ifFalse: [nak ifTrue: [DhcpMessage nak] ifFalse: [DhcpMessage ack]]).
      o address: b ip option: 54.
      o address: (self ip: '255.255.255.0') option: 1.
      o address: b ip option: 3.
      o address: b ip option: 6.
      o address: lease option: 51.
      b udpSend: o bytes from: 67 to: 16rFFFFFFFF port: 68].
    ^p
  ]
  testDhcpMessages [
    | m n bytes |
    m := DhcpMessage op: 1 xid: 16r12345678 chaddr: a mac.
    m type: DhcpMessage discover.
    m address: (self ip: '10.0.0.7') option: 50.
    bytes := m bytes.
    (self expect: bytes size) to equal: 300.
    n := DhcpMessage fromBytes: bytes.
    (self expect: n xid) to equal: 16r12345678.
    (self expect: n type) to equal: 1.
    (self expect: n chaddr) to equal: a mac.
    (self expect: (n addressOption: 50)) to equal: (self ip: '10.0.0.7').
    (self expect: (n addressOption: 3)) to beNil.
    "the first of an option kept; cut options and a missing cookie refused"
    (self expect: (DhcpMessage fromBytes: (bytes copyFrom: 1 to: 240) , (String withAll: (#(53 1 5 53 1 6 255) collect: [:c | Character value: c]))) type) to equal: 5.
    (self expect: (self refuses: [DhcpMessage fromBytes: (bytes copyFrom: 1 to: 240) , (String with: (Character value: 53))])) to beTrue.
    (self expect: (self refuses: [DhcpMessage fromBytes: (bytes copyFrom: 1 to: 240) , (String withAll: (#(12 9 65) collect: [:c | Character value: c]))])) to beTrue.
    bytes basicAt: 237 put: 0.
    (self expect: (self refuses: [DhcpMessage fromBytes: bytes])) to beTrue.
    (self expect: (self refuses: [DhcpMessage fromBytes: (String new: 239)])) to beTrue
  ]
  testDhcpLeaseAndRenewal [
    | c |
    self dhcpServerLease: 100 nak: false.
    a unconfigure.
    c := a startDhcp.
    wire flush.
    (self expect: c state) to equal: #bound.
    (self expect: (NetBytes ip: a ip)) to equal: '10.0.0.50'.
    (self expect: a mask) to equal: 16rFFFFFF00.
    (self expect: a gateway) to equal: b ip.
    (self expect: a nameServers) to equal: {b ip}.
    (self expect: c lease) to equal: 100.
    "renewed at half the lease, to the server"
    self advance: 49000.
    (self expect: c state) to equal: #bound.
    self advance: 1000.
    (self expect: c state) to equal: #bound.
    (self expect: (a statAt: #dhcpBound)) to equal: 2
  ]
  testDhcpExpiresWithoutItsServer [
    | c p |
    p := self dhcpServerLease: 100 nak: false.
    a unconfigure.
    c := a startDhcp.
    wire flush.
    p close.
    (self expect: c isBound) to beTrue.
    1 to: 110 do: [:i | self advance: 1000].
    (self expect: (a statAt: #dhcpExpired)) to equal: 1.
    (self expect: c state) to equal: #selecting.
    (self expect: a ip) to equal: 0
  ]
  testDhcpRefused [
    | c |
    self dhcpServerLease: 100 nak: true.
    a unconfigure.
    c := a startDhcp.
    wire flush: 4.
    (self expect: (a statAt: #dhcpNak)) to equal: 1.
    (self expect: c isBound) to beFalse
  ]
  testDhcpIgnoresOtherClients [
    | c forged |
    a unconfigure.
    c := a startDhcp.
    wire flush.
    "an offer for another transaction, then one for another machine"
    forged := DhcpMessage op: 2 xid: 1 chaddr: a mac.
    forged type: DhcpMessage offer; yiaddr: 99; address: b ip option: 54.
    b udpSend: forged bytes from: 67 to: 16rFFFFFFFF port: 68.
    wire flush.
    (self expect: c state) to equal: #selecting.
    (self expect: (a statAt: #dhcpIgnored)) to equal: 1.
    b udpSend: 'garbage' from: 67 to: 16rFFFFFFFF port: 68.
    wire flush.
    (self expect: (a statAt: #dhcpMalformed)) to equal: 1.
    "repeated after 2, 4, 8 s"
    self advance: 2000.
    (self expect: (b statAt: #udpNoPort)) to equal: 2
  ]

  "a DNS name: labels"
  dnsName: aString [
    ^((NetBytes fields: aString separator: $.) inject: '' into: [:w :l | w , (String with: (Character value: l size)) , l]) , (String with: (Character value: 0))
  ]
  u16: n [ ^String with: (Character value: n // 256) with: (Character value: n \\ 256) ]
  u32: n [ ^(self u16: n // 65536) , (self u16: n \\ 65536) ]
  "an answer to query q (bytes) with records: {owner bytes. type. data}"
  answerTo: q flags: f records: records [
    | w |
    w := (q copyFrom: 1 to: 2) , (self u16: f) , (self u16: 1) , (self u16: records size) , (self u16: 0) , (self u16: 0).
    w := w , (q copyFrom: 13 to: q size).
    records do: [:r | w := w , (r at: 1) , (self u16: (r at: 2)) , (self u16: 1) , (self u32: 300) , (self u16: (r at: 3) size) , (r at: 3)].
    ^w
  ]
  "a name server on b answering with aBlock value: query bytes"
  nameServer: aBlock [
    | p |
    a nameServers: {b ip}.
    p := b udpBind: 53.
    p handler: [:r | | answer |
      answer := aBlock value: r data.
      answer isNil ifFalse: [b udpSend: answer from: 53 to: r srcIp port: r srcPort]].
    ^p
  ]
  testDnsAnswers [
    | q queries |
    queries := 0.
    self nameServer: [:query | queries := queries + 1.
      self answerTo: query flags: 16r8180 records: {{String with: (Character value: 16rC0) with: (Character value: 12). 1. self u32: (self ip: '192.0.2.7')}}].
    q := a resolve: 'Example.COM'.
    (self expect: q isDone) to beFalse.
    wire flush.
    (self expect: q addresses) to equal: {self ip: '192.0.2.7'}.
    "the cache answers, until the time to live"
    (self expect: (a resolve: 'example.com') addresses) to equal: {self ip: '192.0.2.7'}.
    (self expect: queries) to equal: 1.
    now := now + 301000.
    q := a resolve: 'example.com'.
    wire flush.
    (self expect: queries) to equal: 2.
    "an address is answered at once; a name that is not one is refused"
    (self expect: (a resolve: '10.1.2.3') addresses) to equal: {self ip: '10.1.2.3'}.
    (self expect: [(a resolve: 'bad name!') waitTimeoutMs: 1]) to raise: NetError.
    (self expect: [(a resolve: (String new: 64 withAll: $a) , '.com') waitTimeoutMs: 1]) to raise: NetError
  ]
  testDnsAliases [
    | q |
    self nameServer: [:query |
      self answerTo: query flags: 16r8180 records: {
        {self dnsName: 'www.example.com'. 5. self dnsName: 'host.example.net'}.
        {self dnsName: 'other.example.net'. 1. self u32: 1}.
        {self dnsName: 'host.example.net'. 1. self u32: (self ip: '198.51.100.1')}.
        {self dnsName: 'host.example.net'. 1. self u32: (self ip: '198.51.100.2')}}].
    q := a resolve: 'www.example.com'.
    wire flush.
    (self expect: q addresses asArray) to equal: {self ip: '198.51.100.1'. self ip: '198.51.100.2'}
  ]
  testDnsFailures [
    | q server |
    server := self nameServer: [:query | self answerTo: query flags: 16r8183 records: #()].
    q := a resolve: 'nowhere.example'.
    wire flush.
    (self expect: [q waitTimeoutMs: 1]) to raise: NetError.
    (self expect: q error) to equal: 'no such name: nowhere.example'.
    "no answer: asked three times a second apart, then given up"
    server handler: [:r | nil].
    q := a resolve: 'silent.example'.
    wire flush.
    1 to: 2 do: [:i | self advance: 1000].
    (self expect: q isDone) to beFalse.
    self advance: 1000.
    (self expect: q error) to equal: 'no answer for silent.example'.
    "no name server"
    a nameServers: #().
    (self expect: (a resolve: 'x.example') error) to equal: 'no name server'
  ]
  testDnsHostileAnswers [
    | q answers |
    answers := OrderedCollection new.
    self nameServer: [:query | answers isEmpty ifTrue: [nil] ifFalse: [answers removeFirst value: query]].
    "a pointer loop, a cut answer, another id, an answer from elsewhere: ignored, then the real one"
    answers add: [:query | self answerTo: query flags: 16r8180 records: {{String with: (Character value: 16rC0) with: (Character value: 30). 1. self u32: 1}}].
    q := a resolve: 'loop.example'.
    wire flush.
    (self expect: (a statAt: #dnsMalformed)) to equal: 1.
    (self expect: q isDone) to beFalse.
    answers add: [:query | (self answerTo: query flags: 16r8180 records: {{self dnsName: 'loop.example'. 1. self u32: 5}}) copyFrom: 1 to: 40].
    self advance: 1000.
    (self expect: (a statAt: #dnsMalformed)) to equal: 2.
    answers add: [:query | | r | r := self answerTo: query flags: 16r8180 records: #(). r basicAt: 1 put: ((r basicAt: 1) bitXor: 1). r].
    self advance: 1000.
    (self expect: (a statAt: #dnsIgnored)) to equal: 1.
    (self expect: q isDone) to beFalse.
    "messages that are not answers to a name are counted, never raised"
    #('' 'x' '0123456789ab') do: [:m | b udpSend: m from: 53 to: a ip port: 49152].
    wire flush.
    (self expect: (a statAt: #dnsMalformed)) to equal: 5
  ]
  testDnsNames [
    | m |
    m := DnsMessage fromBytes: (DnsMessage query: 'a.b.example' id: 7) bytes.
    (self expect: m id) to equal: 7.
    (self expect: m isResponse) to beFalse.
    (self expect: m question) to equal: 'a.b.example'.
    (self expect: (DnsMessage isHostName: 'a-1.example.com.')) to beTrue.
    #('' '.' 'a..b' 'a_b.c' 'x y') do: [:n | (self expect: (DnsMessage isHostName: n)) to beFalse].
    (self expect: (self refuses: [DnsMessage readName: (String with: (Character value: 64)) , (String new: 64) at: 1])) to beTrue.
    (self expect: (self refuses: [DnsMessage readName: (String with: (Character value: 5)) , 'ab' at: 1])) to beTrue
  ]
]
