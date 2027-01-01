"The TCP/IP stack written in Smalltalk (epic #631, steps 8-11), to replace the bare-metal
 kernel's smoltcp: Ethernet frames in and out of a link (a network card's driver on bare metal,
 a simulated wire in tests), ARP, IPv4 and ICMP (step 8, #625), UDP, a DHCP client and a DNS
 resolver (step 9, #626); TCP is in 88-nettcp.st (step 10, #627). Everything received is untrusted:
 each parser bounds every field by the bytes there are and raises only NetFormatError; the stack
 drops what does not parse and counts it (stats). The stack itself has no process and no clock of
 its own: its owner gives it frames (receiveFrame:), calls tick for its timers and gives it a link
 (anything answering transmit:), so a test drives two stacks over a SimulatedWire
 deterministically. Addresses: an IPv4 address is an Integer (NetBytes ip:, NetBytes parseIp:), a
 hardware address a String of 6 bytes."

NetError subclass: NetFormatError [ ]

"Big-endian fields in Strings of bytes, the Internet checksum, address texts"
Object subclass: NetBytes [
  "the 16-bit and 32-bit big-endian numbers at byte i (from 1)"
  NetBytes class >> u16: s at: i [ ^((s basicAt: i) bitShift: 8) + (s basicAt: i + 1) ]
  NetBytes class >> u32: s at: i [
    ^((((s basicAt: i) bitShift: 24) + ((s basicAt: i + 1) bitShift: 16)) + ((s basicAt: i + 2) bitShift: 8)) + (s basicAt: i + 3)
  ]
  NetBytes class >> put16: s at: i value: v [ s basicAt: i put: ((v bitShift: -8) bitAnd: 255). s basicAt: i + 1 put: (v bitAnd: 255). ^v ]
  NetBytes class >> put32: s at: i value: v [
    s basicAt: i put: ((v bitShift: -24) bitAnd: 255).
    s basicAt: i + 1 put: ((v bitShift: -16) bitAnd: 255).
    s basicAt: i + 2 put: ((v bitShift: -8) bitAnd: 255).
    s basicAt: i + 3 put: (v bitAnd: 255).
    ^v
  ]
  "the one's complement sum of the 16-bit big-endian words of bytes a to b (an odd last byte
   padded with zero), added to sum, not folded"
  NetBytes class >> sum: s from: a to: b initial: sum [ ^s internetSumFrom: a to: b initial: sum ]
  "the Internet checksum (RFC 1071) of a sum: folded to 16 bits and complemented"
  NetBytes class >> fold: sum [
    | t |
    t := sum.
    [t > 16rFFFF] whileTrue: [t := (t bitAnd: 16rFFFF) + (t bitShift: -16)].
    ^16rFFFF - t
  ]
  NetBytes class >> checksum: s from: a to: b [ ^self fold: (self sum: s from: a to: b initial: 0) ]
  "the parts of aString between separators (empty ones included)"
  NetBytes class >> fields: aString separator: aCharacter [
    | r start |
    r := OrderedCollection new.
    start := 1.
    1 to: aString size do: [:i | (aString at: i) = aCharacter ifTrue: [r add: (aString copyFrom: start to: i - 1). start := i + 1]].
    r add: (aString copyFrom: start to: aString size).
    ^r
  ]
  "a.b.c.d of an address"
  NetBytes class >> ip: n [
    ^((n bitShift: -24) bitAnd: 255) printString , '.' , ((n bitShift: -16) bitAnd: 255) printString , '.'
      , ((n bitShift: -8) bitAnd: 255) printString , '.' , (n bitAnd: 255) printString
  ]
  "the address of a.b.c.d, nil if it is not one"
  NetBytes class >> parseIp: aString [
    | parts n |
    parts := self fields: aString separator: $..
    parts size = 4 ifFalse: [^nil].
    n := 0.
    parts do: [:p | | v |
      (p notEmpty and: [p size <= 3 and: [p allSatisfy: [:c | c isDigit]]]) ifFalse: [^nil].
      v := p asInteger ifNil: [^nil].
      v > 255 ifTrue: [^nil].
      n := (n bitShift: 8) + v].
    ^n
  ]
  "an address given as a.b.c.d or as an Integer"
  NetBytes class >> address: x [
    | n |
    x isInteger ifTrue: [(x between: 0 and: 16rFFFFFFFF) ifTrue: [^x]. ^NetError signal: 'not an IPv4 address'].
    n := self parseIp: x asString.
    n isNil ifTrue: [^NetError signal: 'not an IPv4 address: ' , x asString].
    ^n
  ]
  "the mask of a prefix length (0 to 32)"
  NetBytes class >> maskOf: bits [ ^16rFFFFFFFF - ((1 bitShift: 32 - bits) - 1) ]
  "xx:xx:xx:xx:xx:xx of a hardware address"
  NetBytes class >> mac: s [
    ^String new: 17 streamContents: [:w |
      1 to: s size do: [:i | | b |
        i > 1 ifTrue: [w nextPut: $:].
        b := s basicAt: i.
        b < 16 ifTrue: [w nextPut: $0].
        w nextPutAll: (b printString: 16) asLowercase]]
  ]
  "6 bytes of a hardware address from xx:xx:xx:xx:xx:xx, from its 6 bytes, or from an Array of 6
   integers"
  NetBytes class >> macFrom: x [
    | s parts |
    (x isString and: [x size = 6]) ifTrue: [^x copy].
    s := String new: 6.
    x isString
      ifTrue: [
        parts := self fields: x separator: $:.
        parts size = 6 ifFalse: [^NetError signal: 'not a hardware address'].
        parts doWithIndex: [:p :i | | v |
          (p size between: 1 and: 2) ifFalse: [^NetError signal: 'not a hardware address'].
          v := Integer readFrom: p radix: 16.
          (v isInteger and: [v between: 0 and: 255]) ifFalse: [^NetError signal: 'not a hardware address'].
          s basicAt: i put: v]]
      ifFalse: [x doWithIndex: [:b :i | s basicAt: i put: b]].
    ^s
  ]
  NetBytes class >> broadcastMac [ ^String new: 6 withAll: (Character value: 255) ]
]

"An Ethernet II frame: destination, source, type, payload (what follows the 14-byte header,
 padding included). 802.1Q tags and 802.3 lengths (types below 1536) are refused."
Object subclass: EthernetFrame [
  | dst src type payload |
  EthernetFrame class >> typeArp [ ^16r0806 ]
  EthernetFrame class >> typeIpv4 [ ^16r0800 ]
  EthernetFrame class >> dst: d src: s type: t payload: p [ ^self new setDst: d src: s type: t payload: p ]
  "the frame of bytes (NetFormatError if it is not one)"
  EthernetFrame class >> fromBytes: b [
    | t |
    (b isString and: [b size between: 14 and: 1518]) ifFalse: [^NetFormatError signal: 'Ethernet: frame of ' , b size printString , ' bytes'].
    t := NetBytes u16: b at: 13.
    t = 16r8100 ifTrue: [^NetFormatError signal: 'Ethernet: VLAN tag'].
    t < 1536 ifTrue: [^NetFormatError signal: 'Ethernet: 802.3 length'].
    ^self new setDst: (b copyFrom: 1 to: 6) src: (b copyFrom: 7 to: 12) type: t payload: (b copyFrom: 15 to: b size)
  ]
  setDst: d src: s type: t payload: p [ dst := d. src := s. type := t. payload := p ]
  dst [ ^dst ]
  src [ ^src ]
  type [ ^type ]
  payload [ ^payload ]
  isBroadcast [ ^dst = NetBytes broadcastMac ]
  "the bytes on the wire (without the CRC, which the card adds); short frames padded to 60"
  bytes [
    | b |
    b := String new: (14 + payload size max: 60).
    b primReplaceFrom: 1 to: 6 with: dst startingAt: 1.
    b primReplaceFrom: 7 to: 12 with: src startingAt: 1.
    NetBytes put16: b at: 13 value: type.
    b primReplaceFrom: 15 to: 14 + payload size with: payload startingAt: 1.
    ^b
  ]
  printOn: aStream [ aStream nextPutAll: 'EthernetFrame '; nextPutAll: (NetBytes mac: src); nextPutAll: ' > '; nextPutAll: (NetBytes mac: dst); nextPutAll: ' type '; print: type ]
]

"An ARP packet for IPv4 over Ethernet (RFC 826): request (1) or reply (2)"
Object subclass: ArpPacket [
  | op senderMac senderIp targetMac targetIp |
  ArpPacket class >> op: o senderMac: sm senderIp: si targetMac: tm targetIp: ti [ ^self new setOp: o senderMac: sm senderIp: si targetMac: tm targetIp: ti ]
  ArpPacket class >> fromBytes: b [
    b size < 28 ifTrue: [^NetFormatError signal: 'ARP: ' , b size printString , ' bytes'].
    ((NetBytes u16: b at: 1) = 1 and: [(NetBytes u16: b at: 3) = 16r0800 and: [(b basicAt: 5) = 6 and: [(b basicAt: 6) = 4]]])
      ifFalse: [^NetFormatError signal: 'ARP: not IPv4 over Ethernet'].
    ((NetBytes u16: b at: 7) between: 1 and: 2) ifFalse: [^NetFormatError signal: 'ARP: operation ' , (NetBytes u16: b at: 7) printString].
    ^self new setOp: (NetBytes u16: b at: 7) senderMac: (b copyFrom: 9 to: 14) senderIp: (NetBytes u32: b at: 15)
      targetMac: (b copyFrom: 19 to: 24) targetIp: (NetBytes u32: b at: 25)
  ]
  setOp: o senderMac: sm senderIp: si targetMac: tm targetIp: ti [ op := o. senderMac := sm. senderIp := si. targetMac := tm. targetIp := ti ]
  op [ ^op ]
  isRequest [ ^op = 1 ]
  isReply [ ^op = 2 ]
  senderMac [ ^senderMac ]
  senderIp [ ^senderIp ]
  targetMac [ ^targetMac ]
  targetIp [ ^targetIp ]
  bytes [
    | b |
    b := String new: 28.
    NetBytes put16: b at: 1 value: 1.
    NetBytes put16: b at: 3 value: 16r0800.
    b basicAt: 5 put: 6; basicAt: 6 put: 4.
    NetBytes put16: b at: 7 value: op.
    b primReplaceFrom: 9 to: 14 with: senderMac startingAt: 1.
    NetBytes put32: b at: 15 value: senderIp.
    b primReplaceFrom: 19 to: 24 with: targetMac startingAt: 1.
    NetBytes put32: b at: 25 value: targetIp.
    ^b
  ]
  printOn: aStream [
    aStream nextPutAll: (op = 1 ifTrue: ['ARP who-has '] ifFalse: ['ARP reply ']); nextPutAll: (NetBytes ip: targetIp);
      nextPutAll: ' from '; nextPutAll: (NetBytes ip: senderIp)
  ]
]

"An IPv4 packet (RFC 791). Read: version 4, a header of 20 to 60 bytes inside the total length,
 which is inside the bytes (Ethernet padding after it ignored), a valid header checksum;
 fragments are refused (no reassembly), options kept but not interpreted. Written: no options,
 don't-fragment set."
Object subclass: Ipv4Packet [
  | tos ident flags ttl protocol src dst options payload |
  Ipv4Packet class >> icmp [ ^1 ]
  Ipv4Packet class >> tcp [ ^6 ]
  Ipv4Packet class >> udp [ ^17 ]
  Ipv4Packet class >> src: s dst: d protocol: p payload: b [ ^self new setSrc: s dst: d protocol: p payload: b ]
  Ipv4Packet class >> fromBytes: b [
    | ihl total frag |
    b size < 20 ifTrue: [^NetFormatError signal: 'IPv4: ' , b size printString , ' bytes'].
    ((b basicAt: 1) bitShift: -4) = 4 ifFalse: [^NetFormatError signal: 'IPv4: version ' , ((b basicAt: 1) bitShift: -4) printString].
    ihl := ((b basicAt: 1) bitAnd: 15) * 4.
    total := NetBytes u16: b at: 3.
    (ihl >= 20 and: [ihl <= total and: [total <= b size]]) ifFalse: [^NetFormatError signal: 'IPv4: header ' , ihl printString , ', length ' , total printString , ' of ' , b size printString].
    (NetBytes checksum: b from: 1 to: ihl) = 0 ifFalse: [^NetFormatError signal: 'IPv4: header checksum'].
    frag := NetBytes u16: b at: 7.
    ((frag bitAnd: 16r3FFF) = 0) ifFalse: [^NetFormatError signal: 'IPv4: fragment'].
    ^self new
      setTos: (b basicAt: 2) ident: (NetBytes u16: b at: 5) flags: (frag bitShift: -13) ttl: (b basicAt: 9) protocol: (b basicAt: 10)
      src: (NetBytes u32: b at: 13) dst: (NetBytes u32: b at: 17) options: (b copyFrom: 21 to: ihl) payload: (b copyFrom: ihl + 1 to: total)
  ]
  setSrc: s dst: d protocol: p payload: b [
    tos := 0. ident := 0. flags := 2. ttl := 64. protocol := p. src := s. dst := d. options := ''. payload := b
  ]
  setTos: t ident: i flags: f ttl: l protocol: p src: s dst: d options: o payload: b [
    tos := t. ident := i. flags := f. ttl := l. protocol := p. src := s. dst := d. options := o. payload := b
  ]
  tos [ ^tos ]
  ident [ ^ident ]
  ident: n [ ident := n ]
  flags [ ^flags ]
  ttl [ ^ttl ]
  ttl: n [ ttl := n ]
  protocol [ ^protocol ]
  src [ ^src ]
  dst [ ^dst ]
  options [ ^options ]
  payload [ ^payload ]
  bytes [
    | b total |
    total := 20 + payload size.
    total > 16rFFFF ifTrue: [^NetError signal: 'IPv4: packet too long'].
    b := String new: total.
    b basicAt: 1 put: 16r45; basicAt: 2 put: tos.
    NetBytes put16: b at: 3 value: total.
    NetBytes put16: b at: 5 value: ident.
    NetBytes put16: b at: 7 value: (flags bitShift: 13).
    b basicAt: 9 put: ttl; basicAt: 10 put: protocol.
    NetBytes put32: b at: 13 value: src.
    NetBytes put32: b at: 17 value: dst.
    NetBytes put16: b at: 11 value: (NetBytes checksum: b from: 1 to: 20).
    b primReplaceFrom: 21 to: total with: payload startingAt: 1.
    ^b
  ]
  printOn: aStream [
    aStream nextPutAll: 'IPv4 '; nextPutAll: (NetBytes ip: src); nextPutAll: ' > '; nextPutAll: (NetBytes ip: dst);
      nextPutAll: ' protocol '; print: protocol; nextPutAll: ', '; print: payload size; nextPutAll: ' bytes'
  ]
]

"An ICMP message (RFC 792): type, code, the 4 bytes after the checksum (identifier and sequence
 number of an echo), data; its checksum checked when read"
Object subclass: IcmpPacket [
  | type code rest data |
  IcmpPacket class >> echoRequest [ ^8 ]
  IcmpPacket class >> echoReply [ ^0 ]
  IcmpPacket class >> type: t code: c ident: i seq: s data: d [ ^self new setType: t code: c rest: (i bitShift: 16) + s data: d ]
  IcmpPacket class >> fromBytes: b [
    b size < 8 ifTrue: [^NetFormatError signal: 'ICMP: ' , b size printString , ' bytes'].
    (NetBytes checksum: b from: 1 to: b size) = 0 ifFalse: [^NetFormatError signal: 'ICMP: checksum'].
    ^self new setType: (b basicAt: 1) code: (b basicAt: 2) rest: (NetBytes u32: b at: 5) data: (b copyFrom: 9 to: b size)
  ]
  setType: t code: c rest: r data: d [ type := t. code := c. rest := r. data := d ]
  type [ ^type ]
  code [ ^code ]
  ident [ ^rest bitShift: -16 ]
  seq [ ^rest bitAnd: 16rFFFF ]
  data [ ^data ]
  isEchoRequest [ ^type = 8 and: [code = 0] ]
  isEchoReply [ ^type = 0 and: [code = 0] ]
  bytes [
    | b |
    b := String new: 8 + data size.
    b basicAt: 1 put: type; basicAt: 2 put: code.
    NetBytes put32: b at: 5 value: rest.
    b primReplaceFrom: 9 to: b size with: data startingAt: 1.
    NetBytes put16: b at: 3 value: (NetBytes checksum: b from: 1 to: b size).
    ^b
  ]
  printOn: aStream [ aStream nextPutAll: 'ICMP type '; print: type; nextPutAll: ' code '; print: code ]
]

"An echo request sent by IpStack>>ping:: answered when its reply comes back"
Object subclass: IcmpEcho [
  | dst ident seq sentAt answeredAt sem |
  IcmpEcho class >> to: d ident: i seq: s at: t [ ^self new setDst: d ident: i seq: s at: t ]
  setDst: d ident: i seq: s at: t [ dst := d. ident := i. seq := s. sentAt := t. sem := Semaphore new ]
  dst [ ^dst ]
  key [ ^(ident bitShift: 16) + seq ]
  sentAtMs [ ^sentAt ]
  answeredAt: t [ answeredAt := t. sem signal ]
  isAnswered [ ^answeredAt notNil ]
  "the round trip in milliseconds, nil while unanswered"
  roundTripMs [ ^answeredAt isNil ifTrue: [nil] ifFalse: [answeredAt - sentAt] ]
  "waits for the reply (the stack driven by another process): the round trip, nil after ms"
  waitTimeoutMs: ms [ answeredAt isNil ifTrue: [sem waitTimeoutMs: ms]. ^self roundTripMs ]
  printOn: aStream [ aStream nextPutAll: 'echo to '; nextPutAll: (NetBytes ip: dst); nextPutAll: ' seq '; print: seq ]
]

"The IP layer of one interface: its hardware address, IPv4 address, mask and router; ARP (a
 cache of 256 addresses, three requests a second apart, the packets waiting for an address queued,
 16 at most per address, 64 addresses at most); ICMP echo answered and sent; the other protocols given to handlers
 (protocol: n handler: [:ipPacket | …]). Frames come in by receiveFrame: and go out through its
 link's transmit:. tick runs its timers; now is the clock (milliseconds) unless one is given."
Object subclass: IpStack [
  | mac ip mask gateway link arp waiting handlers echoes stats ident clock udpPorts nextPort nameServers timers dhcp resolver tcp scheduler sweepAt |
  IpStack class >> mac: aMac [ ^self new setMac: (NetBytes macFrom: aMac) ]
  setMac: m [
    mac := m. ip := 0. mask := 0. gateway := nil.
    arp := Dictionary new. waiting := Dictionary new. handlers := Dictionary new. echoes := Dictionary new.
    stats := Dictionary new. ident := 0.
    udpPorts := Dictionary new. nextPort := 49152. nameServers := #(). timers := OrderedCollection new
  ]
  mac [ ^mac ]
  "the hardware address, once the card gives it"
  mac: aMac [ mac := NetBytes macFrom: aMac ]
  ip [ ^ip ]
  mask [ ^mask ]
  gateway [ ^gateway ]
  "address: '10.0.2.15' prefix: 24 [gateway: '10.0.2.2']"
  address: anAddress prefix: bits [ ip := NetBytes address: anAddress. mask := NetBytes maskOf: bits ]
  address: anAddress prefix: bits gateway: g [ self address: anAddress prefix: bits. gateway := g isNil ifTrue: [nil] ifFalse: [NetBytes address: g] ]
  "no address any more (a lease lost): the cache and the waiting packets forgotten"
  unconfigure [ ip := 0. mask := 0. gateway := nil. arp := Dictionary new. waiting := Dictionary new ]
  nameServers [ ^nameServers ]
  nameServers: addresses [ nameServers := (addresses collect: [:a | NetBytes address: a]) asArray ]
  "an object told tick: now with the stack's timers"
  addTimer: anObject [ (timers includes: anObject) ifFalse: [timers add: anObject] ]
  "the DHCP client (started by startDhcp)"
  dhcp [ ^dhcp ]
  startDhcp [ dhcp isNil ifTrue: [dhcp := DhcpClient on: self. self addTimer: dhcp]. dhcp start. ^dhcp ]
  "the resolver of names, over the name servers"
  resolver [ resolver isNil ifTrue: [resolver := DnsResolver on: self. self addTimer: resolver]. ^resolver ]
  "a DnsQuery for aName"
  resolve: aName [ ^self resolver resolve: aName ]
  link [ ^link ]
  link: aLink [ link := aLink ]
  "the TCP layer (88-nettcp.st), made at the first use"
  tcp [ tcp isNil ifTrue: [tcp := TcpLayer on: self. self protocol: Ipv4Packet tcp handler: [:p | tcp receive: p]. self addTimer: tcp]. ^tcp ]
  "what runs the stack (an IpStackRunner): later: hands it a block; without one (tests), the
   block runs at once"
  scheduler: anObject [ scheduler := anObject ]
  later: aBlock [ scheduler isNil ifTrue: [^aBlock value: self]. scheduler do: aBlock ]
  "nothing more to read for now: what was put off until then (acknowledgements owed) goes"
  idle [ tcp isNil ifFalse: [tcp idle] ]
  "a block answering milliseconds (tests); Delay millisecondClock otherwise"
  clock: aBlock [ clock := aBlock ]
  now [ ^clock isNil ifTrue: [Delay millisecondClock] ifFalse: [clock value] ]
  "the counters: frames received, sent, malformed (and why), dropped..."
  stats [ ^stats ]
  count: aKey [ stats at: aKey put: (stats at: aKey ifAbsent: [0]) + 1 ]
  statAt: aKey [ ^stats at: aKey ifAbsent: [0] ]
  protocol: n handler: aBlock [ handlers at: n put: aBlock ]
  arpCache [ ^arp ]
  "the hardware address known for an IPv4 address, nil if none"
  macFor: anAddress [ ^(arp at: anAddress ifAbsent: [nil]) ifNotNil: [:e | e first] ]
  isLocal: anAddress [ ^ip ~= 0 and: [(anAddress bitAnd: mask) = (ip bitAnd: mask)] ]
  "the limited broadcast, or the directed one of our network"
  isBroadcast: anAddress [
    ^anAddress = 16rFFFFFFFF or: [ip ~= 0 and: [mask ~= 16rFFFFFFFF and: [anAddress = (ip bitOr: (16rFFFFFFFF - mask))]]]
  ]
  isForUs: anAddress [ ^anAddress = ip or: [self isBroadcast: anAddress] ]
  "a hardware address of a group (its first byte odd: broadcast, multicast)"
  isGroupMac: aMac [ ^((aMac basicAt: 1) bitAnd: 1) = 1 ]

  "a frame from the link: what does not parse is counted and dropped, never raised"
  receiveFrame: bytes [
    | f |
    self count: #received.
    [f := EthernetFrame fromBytes: bytes.
     (f dst = mac or: [f isBroadcast]) ifFalse: [^self count: #notForUs].
     f type = EthernetFrame typeArp ifTrue: [^self receiveArp: (ArpPacket fromBytes: f payload)].
     f type = EthernetFrame typeIpv4 ifTrue: [^self receiveIp: (Ipv4Packet fromBytes: f payload) from: f].
     self count: #otherType]
      on: NetFormatError do: [:e | self count: #malformed. self count: e messageText]
  ]
  receiveArp: p [
    | known |
    self count: #arp.
    (self isGroupMac: p senderMac) ifTrue: [^self count: #arpMulticastRefused].
    (ip = 0 or: [p senderIp = 0]) ifTrue: [^self].
    known := arp includesKey: p senderIp.
    (known or: [p targetIp = ip]) ifTrue: [self learn: p senderMac for: p senderIp].
    (p isRequest and: [p targetIp = ip]) ifTrue: [
      self sendFrameTo: p senderMac type: EthernetFrame typeArp
        payload: (ArpPacket op: 2 senderMac: mac senderIp: ip targetMac: p senderMac targetIp: p senderIp) bytes]
  ]
  "an address learned: the packets that waited for it go"
  learn: aMac for: anAddress [
    | q |
    (self isGroupMac: aMac) ifTrue: [^self count: #arpMulticastRefused].
    ((arp includesKey: anAddress) not and: [arp size >= 256]) ifTrue: [^self count: #arpCacheFull].
    arp at: anAddress put: {aMac. self now}.
    q := waiting removeKey: anAddress ifAbsent: [nil].
    q isNil ifFalse: [(q at: 3) do: [:packet | self sendFrameTo: aMac type: EthernetFrame typeIpv4 payload: packet]]
  ]
  receiveIp: p from: aFrame [
    | h |
    self count: #ip.
    "without an address, UDP is taken whatever its destination (a DHCP offer may be sent to the
     address offered)"
    ((self isForUs: p dst) or: [ip = 0 and: [p protocol = Ipv4Packet udp]]) ifFalse: [^self count: #notForUs].
    p protocol = Ipv4Packet icmp ifTrue: [^self receiveIcmp: (IcmpPacket fromBytes: p payload) in: p].
    p protocol = Ipv4Packet udp ifTrue: [^self receiveUdp: p].
    h := handlers at: p protocol ifAbsent: [nil].
    h isNil ifTrue: [^self count: #noProtocol].
    h value: p
  ]
  receiveIcmp: m in: p [
    | e |
    self count: #icmp.
    m isEchoRequest ifTrue: [
      "not to a broadcast (no smurf amplification)"
      p dst = ip ifFalse: [^self count: #echoToBroadcast].
      self count: #echoAnswered.
      ^self sendIp: (IcmpPacket type: 0 code: 0 ident: m ident seq: m seq data: m data) bytes protocol: Ipv4Packet icmp to: p src].
    m isEchoReply ifTrue: [
      e := echoes removeKey: (m ident bitShift: 16) + m seq ifAbsent: [^self count: #echoUnexpected].
      e dst = p src ifFalse: [echoes at: e key put: e. ^self count: #echoUnexpected].
      ^e answeredAt: self now].
    self count: #icmpOther
  ]

  receiveUdp: p [
    | d port |
    self count: #udp.
    d := UdpDatagram fromBytes: p payload src: p src dst: p dst.
    port := udpPorts at: d dstPort ifAbsent: [nil].
    port isNil ifTrue: [
      self count: #udpNoPort.
      "port unreachable, to a datagram sent to us only"
      (p dst = ip and: [ip ~= 0]) ifTrue: [self sendUnreachable: 3 for: p].
      ^self].
    port received: (UdpReceived data: d data from: p src port: d srcPort)
  ]
  "an ICMP destination unreachable (code) about packet p: its header and 8 bytes"
  sendUnreachable: code for: p [
    | orig |
    orig := p bytes.
    self sendIp: (IcmpPacket type: 3 code: code ident: 0 seq: 0 data: (orig copyFrom: 1 to: (28 min: orig size))) bytes protocol: Ipv4Packet icmp to: p src
  ]
  "a UdpPort on port n (0: a free one from 49152)"
  udpBind: n [
    | k |
    k := n.
    k = 0 ifTrue: [
      udpPorts size >= 16000 ifTrue: [^NetError signal: 'UDP: no free port'].
      [udpPorts includesKey: nextPort] whileTrue: [nextPort := nextPort = 65535 ifTrue: [49152] ifFalse: [nextPort + 1]].
      k := nextPort.
      nextPort := nextPort = 65535 ifTrue: [49152] ifFalse: [nextPort + 1]].
    (k between: 1 and: 65535) ifFalse: [^NetError signal: 'UDP: port ' , k printString].
    (udpPorts includesKey: k) ifTrue: [^NetError signal: 'UDP: port ' , k printString , ' in use'].
    ^udpPorts at: k put: (UdpPort on: self port: k)
  ]
  udpClose: aPort [ (udpPorts at: aPort port ifAbsent: [nil]) == aPort ifTrue: [udpPorts removeKey: aPort port] ]
  udpPorts [ ^udpPorts ]
  "data in a UDP datagram from port sport to dst, port dport"
  udpSend: data from: sport to: dst port: dport [
    ^self sendIp: ((UdpDatagram from: sport to: dport data: data) bytesFrom: ip to: dst) protocol: Ipv4Packet udp to: dst
  ]
  "the next hop of an address: itself on the link, the router otherwise (nil: unreachable)"
  nextHop: dst [
    (dst = 16rFFFFFFFF or: [self isLocal: dst]) ifTrue: [^dst].
    ^gateway
  ]
  "an IPv4 packet with this payload, to dst; queued while its next hop's address is resolved"
  sendIp: payload protocol: p to: dst [
    | packet hop m |
    (ip = 0 and: [dst ~= 16rFFFFFFFF]) ifTrue: [^self count: #noAddress].
    hop := self nextHop: dst.
    hop isNil ifTrue: [^self count: #unreachable].
    ident := ident + 1 \\ 65536.
    packet := ((Ipv4Packet src: ip dst: dst protocol: p payload: payload) ident: ident; yourself) bytes.
    (self isBroadcast: dst) ifTrue: [^self sendFrameTo: NetBytes broadcastMac type: EthernetFrame typeIpv4 payload: packet].
    m := self macFor: hop.
    m notNil ifTrue: [^self sendFrameTo: m type: EthernetFrame typeIpv4 payload: packet].
    self queue: packet for: hop
  ]
  queue: packet for: hop [
    | q |
    q := waiting at: hop ifAbsent: [nil].
    (q isNil and: [waiting size >= 64]) ifTrue: [^self count: #arpQueueFull].
    q isNil ifTrue: [
      q := {self now. 0. OrderedCollection new}.
      waiting at: hop put: q.
      self requestArp: hop. q at: 2 put: 1].
    (q at: 3) size >= 16 ifTrue: [(q at: 3) removeFirst. self count: #arpQueueFull].
    (q at: 3) add: packet
  ]
  requestArp: anAddress [
    self count: #arpRequested.
    self sendFrameTo: NetBytes broadcastMac type: EthernetFrame typeArp
      payload: (ArpPacket op: 1 senderMac: mac senderIp: ip targetMac: (String new: 6) targetIp: anAddress) bytes
  ]
  sendFrameTo: aMac type: t payload: p [
    self count: #sent.
    link isNil ifTrue: [^self count: #noLink].
    link transmit: (EthernetFrame dst: aMac src: mac type: t payload: p) bytes
  ]
  "an echo request to dst (a.b.c.d or an Integer), data of n bytes: an IcmpEcho, answered when
   the reply comes"
  ping: dst size: n [
    | d e |
    d := NetBytes address: dst.
    e := IcmpEcho to: d ident: 16r5354 seq: (ident + 1 \\ 65536) at: self now.
    echoes at: e key put: e.
    self sendIp: (IcmpPacket type: 8 code: 0 ident: 16r5354 seq: (e key bitAnd: 16rFFFF) data: (String new: n withAll: $x)) bytes
      protocol: Ipv4Packet icmp to: d.
    ^e
  ]
  ping: dst [ ^self ping: dst size: 56 ]
  "the timers: ARP requested again every second, the waiting packets dropped a second after the
   third request;
   cache entries forgotten after 10 minutes; echoes forgotten after 30 s"
  tick [
    | t |
    t := self now.
    waiting isEmpty ifFalse: [waiting keys asArray do: [:a | | q |
      q := waiting at: a.
      t - (q at: 1) >= 1000 ifTrue: [
        (q at: 2) >= 3
          ifTrue: [waiting removeKey: a. (q at: 3) size timesRepeat: [self count: #unresolved]]
          ifFalse: [q at: 1 put: t. q at: 2 put: (q at: 2) + 1. self requestArp: a]]]].
    "the ARP cache and the echoes swept once a second (each tick cost two dictionary walks)"
    (sweepAt isNil or: [t >= sweepAt]) ifTrue: [
      sweepAt := t + 1000.
      arp keys asArray do: [:a | t - ((arp at: a) at: 2) > 600000 ifTrue: [arp removeKey: a]].
      echoes isEmpty ifFalse: [echoes keys asArray do: [:k | (t - (echoes at: k) sentAtMs) > 30000 ifTrue: [echoes removeKey: k]]]].
    timers do: [:x | x tick: t]
  ]
  printOn: aStream [ aStream nextPutAll: 'IpStack '; nextPutAll: (NetBytes mac: mac); space; nextPutAll: (NetBytes ip: ip) ]
]

"A UDP datagram (RFC 768): ports, data. Read from an IPv4 packet's payload: the length inside
 the payload (what follows ignored), at least 8; the checksum checked over the pseudo-header unless
 it is 0 (none). Written with its checksum (0 written as 16rFFFF)."
Object subclass: UdpDatagram [
  | srcPort dstPort data |
  UdpDatagram class >> from: s to: d data: bytes [ ^self new setSrc: s dst: d data: bytes ]
  UdpDatagram class >> fromBytes: b src: srcIp dst: dstIp [
    | len sum |
    b size < 8 ifTrue: [^NetFormatError signal: 'UDP: ' , b size printString , ' bytes'].
    len := NetBytes u16: b at: 5.
    (len between: 8 and: b size) ifFalse: [^NetFormatError signal: 'UDP: length ' , len printString , ' of ' , b size printString].
    (NetBytes u16: b at: 7) = 0 ifFalse: [
      sum := self pseudoSum: srcIp dst: dstIp length: len.
      (NetBytes fold: (NetBytes sum: b from: 1 to: len initial: sum)) = 0 ifFalse: [^NetFormatError signal: 'UDP: checksum']].
    ^self new setSrc: (NetBytes u16: b at: 1) dst: (NetBytes u16: b at: 3) data: (b copyFrom: 9 to: len)
  ]
  "the sum of the IPv4 pseudo-header of a UDP datagram of len bytes"
  UdpDatagram class >> pseudoSum: srcIp dst: dstIp length: len [
    ^(srcIp bitShift: -16) + (srcIp bitAnd: 16rFFFF) + (dstIp bitShift: -16) + (dstIp bitAnd: 16rFFFF) + 17 + len
  ]
  setSrc: s dst: d data: bytes [ srcPort := s. dstPort := d. data := bytes ]
  srcPort [ ^srcPort ]
  dstPort [ ^dstPort ]
  data [ ^data ]
  bytesFrom: srcIp to: dstIp [
    | b len c |
    len := 8 + data size.
    len > 65515 ifTrue: [^NetError signal: 'UDP: datagram too long'].
    b := String new: len.
    NetBytes put16: b at: 1 value: srcPort.
    NetBytes put16: b at: 3 value: dstPort.
    NetBytes put16: b at: 5 value: len.
    b primReplaceFrom: 9 to: len with: data startingAt: 1.
    c := NetBytes fold: (NetBytes sum: b from: 1 to: len initial: (self class pseudoSum: srcIp dst: dstIp length: len)).
    NetBytes put16: b at: 7 value: (c = 0 ifTrue: [16rFFFF] ifFalse: [c]).
    ^b
  ]
  printOn: aStream [ aStream nextPutAll: 'UDP '; print: srcPort; nextPutAll: ' > '; print: dstPort; nextPutAll: ', '; print: data size; nextPutAll: ' bytes' ]
]

"A datagram received on a UdpPort: its data and where it came from"
Object subclass: UdpReceived [
  | data srcIp srcPort |
  UdpReceived class >> data: d from: ip port: p [ ^self new setData: d from: ip port: p ]
  setData: d from: ip port: p [ data := d. srcIp := ip. srcPort := p ]
  data [ ^data ]
  srcIp [ ^srcIp ]
  srcPort [ ^srcPort ]
  printOn: aStream [ aStream nextPutAll: 'from '; nextPutAll: (NetBytes ip: srcIp); nextPut: $:; print: srcPort; nextPutAll: ', '; print: data size; nextPutAll: ' bytes' ]
]

"A UDP port bound on a stack: the datagrams received wait in order (64 at most, the next ones
 dropped and counted) for receiveTimeoutMs: (another process) or a handler (handler:, run in the
 stack's process instead of queuing)"
Object subclass: UdpPort [
  | stack port queue handler dropped |
  UdpPort class >> on: aStack port: n [ ^self new setStack: aStack port: n ]
  setStack: s port: n [ stack := s. port := n. queue := SharedQueue new. dropped := 0 ]
  port [ ^port ]
  dropped [ ^dropped ]
  handler: aBlock [ handler := aBlock ]
  received: aUdpReceived [
    handler isNil ifFalse: [^handler value: aUdpReceived].
    queue size >= 64 ifTrue: [^dropped := dropped + 1].
    queue nextPut: aUdpReceived
  ]
  "the next datagram received (a UdpReceived), nil after ms"
  receiveTimeoutMs: ms [ ^queue nextTimeoutMs: ms ]
  tryReceive [ ^queue tryNext ]
  "data to anAddress (a.b.c.d or an Integer), port n, from this port"
  send: data to: anAddress port: n [ ^stack udpSend: data from: port to: (NetBytes address: anAddress) port: n ]
  close [ stack udpClose: self ]
]

"A DHCP message (RFC 2131 and 2132): the fixed part and the options (code -> bytes; the first of
 a code kept, pad and end understood, each length bounded by what remains)"
Object subclass: DhcpMessage [
  | op xid ciaddr yiaddr siaddr chaddr options |
  DhcpMessage class >> discover [ ^1 ]
  DhcpMessage class >> offer [ ^2 ]
  DhcpMessage class >> request [ ^3 ]
  DhcpMessage class >> ack [ ^5 ]
  DhcpMessage class >> nak [ ^6 ]
  DhcpMessage class >> magic [ ^16r63825363 ]
  DhcpMessage class >> op: o xid: x chaddr: mac [ ^self new setOp: o xid: x chaddr: mac ]
  DhcpMessage class >> fromBytes: b [
    | m i |
    b size < 240 ifTrue: [^NetFormatError signal: 'DHCP: ' , b size printString , ' bytes'].
    ((b basicAt: 1) between: 1 and: 2) ifFalse: [^NetFormatError signal: 'DHCP: operation'].
    ((b basicAt: 2) = 1 and: [(b basicAt: 3) = 6]) ifFalse: [^NetFormatError signal: 'DHCP: not Ethernet'].
    (NetBytes u32: b at: 237) = self magic ifFalse: [^NetFormatError signal: 'DHCP: no magic cookie'].
    m := self new setOp: (b basicAt: 1) xid: (NetBytes u32: b at: 5) chaddr: (b copyFrom: 29 to: 34).
    m ciaddr: (NetBytes u32: b at: 13); yiaddr: (NetBytes u32: b at: 17); siaddr: (NetBytes u32: b at: 21).
    i := 241.
    [i <= b size] whileTrue: [ | code n |
      code := b basicAt: i.
      code = 255 ifTrue: [^m].
      code = 0
        ifTrue: [i := i + 1]
        ifFalse: [
          i + 1 > b size ifTrue: [^NetFormatError signal: 'DHCP: option cut'].
          n := b basicAt: i + 1.
          i + 1 + n > b size ifTrue: [^NetFormatError signal: 'DHCP: option ' , code printString , ' cut'].
          (m options includesKey: code) ifFalse: [m options at: code put: (b copyFrom: i + 2 to: i + 1 + n)].
          i := i + 2 + n]].
    ^m
  ]
  setOp: o xid: x chaddr: mac [ op := o. xid := x. chaddr := mac. ciaddr := 0. yiaddr := 0. siaddr := 0. options := Dictionary new ]
  op [ ^op ]
  xid [ ^xid ]
  chaddr [ ^chaddr ]
  ciaddr [ ^ciaddr ]
  ciaddr: n [ ciaddr := n ]
  yiaddr [ ^yiaddr ]
  yiaddr: n [ yiaddr := n ]
  siaddr [ ^siaddr ]
  siaddr: n [ siaddr := n ]
  options [ ^options ]
  "the message type (option 53), nil if none"
  type [ | v | v := options at: 53 ifAbsent: [^nil]. v size = 1 ifFalse: [^nil]. ^v basicAt: 1 ]
  type: t [ options at: 53 put: (String with: (Character value: t)) ]
  "an option holding one address or more: the first, nil if absent or malformed"
  addressOption: code [ | a | a := self addressesOption: code. a isEmpty ifTrue: [^nil]. ^a first ]
  addressesOption: code [
    | v |
    v := options at: code ifAbsent: [^#()].
    (v size >= 4 and: [v size \\ 4 = 0]) ifFalse: [^#()].
    ^(1 to: v size by: 4) collect: [:i | NetBytes u32: v at: i]
  ]
  "an option of 32 bits (lease times): nil if absent or malformed"
  numberOption: code [ | v | v := options at: code ifAbsent: [^nil]. v size = 4 ifFalse: [^nil]. ^NetBytes u32: v at: 1 ]
  address: n option: code [ | v | v := String new: 4. NetBytes put32: v at: 1 value: n. options at: code put: v ]
  bytes [
    | b w |
    w := WriteStream on: (String new: 300).
    b := String new: 240.
    b basicAt: 1 put: op; basicAt: 2 put: 1; basicAt: 3 put: 6.
    NetBytes put32: b at: 5 value: xid.
    NetBytes put32: b at: 13 value: ciaddr.
    NetBytes put32: b at: 17 value: yiaddr.
    NetBytes put32: b at: 21 value: siaddr.
    b primReplaceFrom: 29 to: 34 with: chaddr startingAt: 1.
    NetBytes put32: b at: 237 value: self class magic.
    w nextPutAll: b.
    (options keys asSortedCollection: [:x :y | x <= y]) do: [:k | | v |
      v := options at: k.
      w nextPut: (Character value: k); nextPut: (Character value: v size); nextPutAll: v].
    w nextPut: (Character value: 255).
    b := w contents.
    "at least 300 bytes, as BOOTP relays expect"
    b size < 300 ifTrue: [b := b , (String new: 300 - b size)].
    ^b
  ]
  printOn: aStream [ aStream nextPutAll: 'DHCP type '; print: self type; nextPutAll: ' xid '; print: xid ]
]

"The DHCP client of a stack (RFC 2131, without relays or INIT-REBOOT): discover, request the
 offer, bound with the server's mask, router and name servers; renewed from half the lease (to
 the server), rebinding from 7/8 (broadcast), the address dropped when it expires. Messages
 repeated after 2, 4, 8, 16 then 16 s; a stack's timers drive it. state: #selecting #requesting
 #bound #renewing #rebinding #stopped."
Object subclass: DhcpClient [
  | stack port state xid server offered lease boundAt nextSend tries sem |
  DhcpClient class >> on: aStack [ ^self new setStack: aStack ]
  setStack: s [ stack := s. state := #stopped. sem := Semaphore new. tries := 0 ]
  state [ ^state ]
  isBound [ ^state = #bound or: [state = #renewing or: [state = #rebinding]] ]
  server [ ^server ]
  lease [ ^lease ]
  "waits (another process) until bound: true, false after ms"
  waitBoundTimeoutMs: ms [
    | end |
    end := Delay millisecondClock + ms.
    [self isBound or: [Delay millisecondClock >= end]] whileFalse: [sem waitTimeoutMs: (end - Delay millisecondClock max: 1)].
    ^self isBound
  ]
  start [
    port isNil ifTrue: [port := stack udpBind: 68. port handler: [:r | self received: r]].
    self discover
  ]
  stop [ state := #stopped. port isNil ifFalse: [port close. port := nil] ]
  newXid [ xid := (stack now * 2654435761 + stack mac hash) bitAnd: 16rFFFFFFFF ]
  discover [
    state := #selecting. tries := 0. server := nil. offered := nil.
    self newXid.
    self sendKind: DhcpMessage discover
  ]
  message: kind [
    | m |
    m := DhcpMessage op: 1 xid: xid chaddr: stack mac.
    m type: kind.
    m options at: 55 put: (String withAll: (#(1 3 6 51 54 58 59) collect: [:c | Character value: c])).
    ^m
  ]
  sendKind: kind [
    | m |
    m := self message: kind.
    kind = DhcpMessage request ifTrue: [
      state = #requesting
        ifTrue: [m address: offered option: 50. m address: server option: 54]
        ifFalse: [m ciaddr: stack ip]].
    (state = #renewing and: [server notNil])
      ifTrue: [stack udpSend: m bytes from: 68 to: server port: 67]
      ifFalse: [stack udpSend: m bytes from: 68 to: 16rFFFFFFFF port: 67].
    tries := tries + 1.
    nextSend := stack now + ((1000 bitShift: (tries min: 4)) min: 16000)
  ]
  received: r [
    | m |
    m := [DhcpMessage fromBytes: r data] on: NetFormatError do: [:e | ^stack count: #dhcpMalformed].
    (m op = 2 and: [m xid = xid and: [m chaddr = stack mac]]) ifFalse: [^stack count: #dhcpIgnored].
    (state = #selecting and: [m type = DhcpMessage offer]) ifTrue: [
      (m yiaddr ~= 0 and: [(m addressOption: 54) notNil]) ifFalse: [^stack count: #dhcpIgnored].
      offered := m yiaddr. server := m addressOption: 54. state := #requesting. tries := 0.
      ^self sendKind: DhcpMessage request].
    (#(#requesting #renewing #rebinding) includes: state) ifFalse: [^stack count: #dhcpIgnored].
    m type = DhcpMessage nak ifTrue: [stack count: #dhcpNak. stack unconfigure. ^self discover].
    m type = DhcpMessage ack ifTrue: [^self bound: m].
    stack count: #dhcpIgnored
  ]
  bound: m [
    | mask bits l |
    m yiaddr = 0 ifTrue: [^stack count: #dhcpIgnored].
    mask := (m addressOption: 1) ifNil: [16rFFFFFF00].
    bits := (0 to: 32) detect: [:k | (NetBytes maskOf: k) = mask] ifNone: [24].
    stack address: m yiaddr prefix: bits gateway: (m addressOption: 3).
    stack nameServers: (m addressesOption: 6).
    (m addressOption: 54) ifNotNil: [:s | server := s].
    l := (m numberOption: 51) ifNil: [86400].
    lease := (l max: 10) min: 16r7FFFFFFF.
    boundAt := stack now.
    state := #bound. tries := 0.
    nextSend := boundAt + ((((m numberOption: 58) ifNil: [lease // 2]) min: lease) * 1000).
    stack count: #dhcpBound.
    sem signal
  ]
  "the stack's timers"
  tick: now [
    | age |
    (state = #stopped or: [nextSend isNil]) ifTrue: [^self].
    self isBound ifTrue: [
      age := now - boundAt.
      age >= (lease * 1000) ifTrue: [stack count: #dhcpExpired. stack unconfigure. ^self discover].
      (state ~= #rebinding and: [age >= (lease * 875)]) ifTrue: [state := #rebinding. tries := 0. self newXid. ^self sendKind: DhcpMessage request].
      now >= nextSend ifTrue: [
        state = #bound ifTrue: [state := #renewing. tries := 0. self newXid].
        self sendKind: DhcpMessage request].
      ^self].
    now >= nextSend ifFalse: [^self].
    (state = #requesting and: [tries >= 4]) ifTrue: [^self discover].
    self sendKind: (state = #selecting ifTrue: [DhcpMessage discover] ifFalse: [DhcpMessage request])
  ]
]

"A DNS message (RFC 1035) as far as a resolver needs it: a query for one name's A records
 written; an answer read (header, questions skipped, the answers' A and CNAME records; names with
 compression, at most 16 pointers and 255 bytes, labels of 63)"
Object subclass: DnsMessage [
  | id flags question answers |
  DnsMessage class >> query: aName id: n [ ^self new setId: n flags: 16r0100 question: aName ]
  DnsMessage class >> fromBytes: b [
    | m qd an pos |
    b size < 12 ifTrue: [^NetFormatError signal: 'DNS: ' , b size printString , ' bytes'].
    m := self new setId: (NetBytes u16: b at: 1) flags: (NetBytes u16: b at: 3) question: nil.
    qd := NetBytes u16: b at: 5.
    an := NetBytes u16: b at: 7.
    pos := 13.
    qd timesRepeat: [ | r |
      r := self readName: b at: pos.
      m question isNil ifTrue: [m question: r first].
      pos := r last + 4.
      pos - 1 > b size ifTrue: [^NetFormatError signal: 'DNS: question cut']].
    an timesRepeat: [ | r type len |
      r := self readName: b at: pos.
      pos := r last.
      pos + 9 > b size ifTrue: [^NetFormatError signal: 'DNS: answer cut'].
      type := NetBytes u16: b at: pos.
      len := NetBytes u16: b at: pos + 8.
      pos + 9 + len > b size ifTrue: [^NetFormatError signal: 'DNS: data cut'].
      ((NetBytes u16: b at: pos + 2) = 1) ifTrue: [
        (type = 1 and: [len = 4]) ifTrue: [m answers add: {r first. #a. NetBytes u32: b at: pos + 10. NetBytes u32: b at: pos + 4}].
        type = 5 ifTrue: [m answers add: {r first. #cname. (self readName: b at: pos + 10) first. NetBytes u32: b at: pos + 4}]].
      pos := pos + 10 + len].
    ^m
  ]
  "{name (lowercase, dotted). the position after it in b}"
  DnsMessage class >> readName: b at: start [
    | pos jumps after w total |
    pos := start. jumps := 0. after := nil. total := 0.
    "total > 0: a label written"
    w := WriteStream on: (String new: 64).
    [pos > b size ifTrue: [^NetFormatError signal: 'DNS: name cut'].
     (b basicAt: pos) = 0] whileFalse: [ | n |
      n := b basicAt: pos.
      (n bitAnd: 16rC0) = 16rC0
        ifTrue: [
          pos + 1 > b size ifTrue: [^NetFormatError signal: 'DNS: pointer cut'].
          (jumps := jumps + 1) > 16 ifTrue: [^NetFormatError signal: 'DNS: too many pointers'].
          after isNil ifTrue: [after := pos + 2].
          pos := ((n bitAnd: 16r3F) bitShift: 8) + (b basicAt: pos + 1) + 1]
        ifFalse: [
          n > 63 ifTrue: [^NetFormatError signal: 'DNS: label of ' , n printString].
          pos + n > b size ifTrue: [^NetFormatError signal: 'DNS: label cut'].
          total + n + 1 > 255 ifTrue: [^NetFormatError signal: 'DNS: name too long'].
          total > 0 ifTrue: [w nextPut: $.].
          w nextPutAll: (b copyFrom: pos + 1 to: pos + n) asLowercase.
          total := total + n + 1.
          pos := pos + 1 + n]].
    ^{w contents. after isNil ifTrue: [pos + 1] ifFalse: [after]}
  ]
  "is aString a host name (labels of letters, digits and hyphens, 1 to 63 each, 253 in all)?"
  DnsMessage class >> isHostName: aString [
    | labels |
    (aString isString and: [aString size between: 1 and: 253]) ifFalse: [^false].
    labels := NetBytes fields: aString separator: $..
    (labels last isEmpty and: [labels size > 1]) ifTrue: [labels removeLast].
    ^labels allSatisfy: [:l | (l size between: 1 and: 63) and: [l allSatisfy: [:c | c isLetter or: [c isDigit or: [c = $-]]]]]
  ]
  setId: n flags: f question: q [ id := n. flags := f. question := q. answers := OrderedCollection new ]
  id [ ^id ]
  flags [ ^flags ]
  isResponse [ ^(flags bitAnd: 16r8000) ~= 0 ]
  rcode [ ^flags bitAnd: 15 ]
  question [ ^question ]
  question: q [ question := q ]
  "{name. #a or #cname. address or name. ttl}"
  answers [ ^answers ]
  "the addresses of aName: its A records, through its CNAME records (8 at most)"
  addressesOf: aName [
    | n hops |
    n := aName asLowercase. hops := 0.
    [ | c |
     c := answers detect: [:r | (r at: 1) = n and: [(r at: 2) = #cname]] ifNone: [nil].
     c notNil and: [(hops := hops + 1) <= 8]] whileTrue: [n := (answers detect: [:r | (r at: 1) = n and: [(r at: 2) = #cname]]) at: 3].
    ^(answers select: [:r | (r at: 1) = n and: [(r at: 2) = #a]]) collect: [:r | r at: 3]
  ]
  "the smallest time to live of the answers (seconds)"
  ttl [ ^answers inject: 3600 into: [:m :r | m min: (r at: 4)] ]
  bytes [
    | w |
    w := WriteStream on: (String new: 64).
    w nextPut: (Character value: id // 256); nextPut: (Character value: id \\ 256).
    w nextPut: (Character value: flags // 256); nextPut: (Character value: flags \\ 256).
    #(0 1 0 0 0 0 0 0) do: [:b | w nextPut: (Character value: b)].
    ((NetBytes fields: question separator: $.) reject: [:l | l isEmpty]) do: [:l |
      w nextPut: (Character value: l size); nextPutAll: l].
    w nextPut: (Character value: 0).
    #(0 1 0 1) do: [:b | w nextPut: (Character value: b)].
    ^w contents
  ]
]

"A name resolved by DnsResolver: answered when the addresses come (or the servers fail)"
Object subclass: DnsQuery [
  | name id addresses error sem sentAt tries server |
  DnsQuery class >> name: n id: i [ ^self new setName: n id: i ]
  setName: n id: i [ name := n. id := i. tries := 0. sem := Semaphore new ]
  name [ ^name ]
  id [ ^id ]
  tries [ ^tries ]
  sentAt [ ^sentAt ]
  sent: t to: s [ sentAt := t. server := s. tries := tries + 1 ]
  server [ ^server ]
  isDone [ ^addresses notNil or: [error notNil] ]
  addresses [ ^addresses ]
  error [ ^error ]
  answer: a [ addresses := a asArray. sem signal ]
  fail: text [ error := text. sem signal ]
  "waits (another process): the addresses (possibly none); NetError if the name has none or no
   server answered within ms"
  waitTimeoutMs: ms [
    self isDone ifFalse: [sem waitTimeoutMs: ms].
    addresses notNil ifTrue: [^addresses].
    ^NetError signal: (error ifNil: ['no answer for ' , name])
  ]
]

"The stub resolver of a stack: A records from its name servers (given by DHCP or set), over
 one UDP port, a query repeated every second, three times per server; answers kept for their time
 to live (an hour at most); 32 queries in flight at most"
Object subclass: DnsResolver [
  | stack port pending cache nextId serverPort |
  DnsResolver class >> on: aStack [ ^self new setStack: aStack ]
  setStack: s [ stack := s. pending := Dictionary new. cache := Dictionary new. nextId := (s now bitAnd: 16rFFFF). serverPort := 53 ]
  "the name servers' port (53; another for tests)"
  serverPort: n [ serverPort := n ]
  cache [ ^cache ]
  "a DnsQuery for aName (a.b.c.d answered at once)"
  resolve: aName [
    | q n c |
    n := NetBytes parseIp: aName.
    n notNil ifTrue: [^(DnsQuery name: aName id: 0) answer: {n}; yourself].
    (DnsMessage isHostName: aName) ifFalse: [^(DnsQuery name: aName id: 0) fail: 'not a host name: ' , aName printString; yourself].
    c := cache at: aName asLowercase ifAbsent: [nil].
    (c notNil and: [stack now < c last]) ifTrue: [^(DnsQuery name: aName id: 0) answer: c first; yourself].
    stack nameServers isEmpty ifTrue: [^(DnsQuery name: aName id: 0) fail: 'no name server'; yourself].
    pending size >= 32 ifTrue: [^(DnsQuery name: aName id: 0) fail: 'too many names being resolved'; yourself].
    port isNil ifTrue: [port := stack udpBind: 0. port handler: [:r | self received: r]].
    [nextId := nextId + 1 \\ 65536. pending includesKey: nextId] whileTrue.
    q := DnsQuery name: aName asLowercase id: nextId.
    pending at: q id put: q.
    self send: q.
    ^q
  ]
  send: q [
    | servers s |
    servers := stack nameServers.
    s := servers at: (q tries // 3 \\ servers size) + 1.
    q sent: stack now to: s.
    stack udpSend: (DnsMessage query: q name id: q id) bytes from: port port to: s port: serverPort
  ]
  received: r [
    | m q a |
    r srcPort = serverPort ifFalse: [^stack count: #dnsIgnored].
    m := [DnsMessage fromBytes: r data] on: NetFormatError do: [:e | ^stack count: #dnsMalformed].
    q := pending at: m id ifAbsent: [^stack count: #dnsIgnored].
    (m isResponse and: [r srcIp = q server and: [m question = q name]]) ifFalse: [^stack count: #dnsIgnored].
    pending removeKey: m id.
    m rcode = 3 ifTrue: [^q fail: 'no such name: ' , q name].
    m rcode = 0 ifFalse: [^q fail: 'name server error ' , m rcode printString].
    a := m addressesOf: q name.
    a isEmpty ifTrue: [^q fail: 'no address for ' , q name].
    cache size >= 256 ifTrue: [cache := Dictionary new].
    cache at: q name put: {a. stack now + ((m ttl min: 3600) * 1000)}.
    q answer: a
  ]
  tick: now [
    pending values do: [:q |
      now - q sentAt >= 1000 ifTrue: [
        q tries >= (3 * stack nameServers size max: 3)
          ifTrue: [pending removeKey: q id. q fail: 'no answer for ' , q name]
          ifFalse: [self send: q]]]
  ]
]

"Two links joined by a simulated wire, for tests: each end's transmit: queues the frame for the
 other end; flush delivers until both are quiet, in order, deterministically. A filter
 (filter: [:frame :fromA | true to deliver]) drops, and a tap sees every frame."
Object subclass: SimulatedWire [
  | a b toA toB filter frames seed loss reorder duplicate |
  SimulatedWire class >> new [ ^super new init ]
  init [ toA := OrderedCollection new. toB := OrderedCollection new. frames := 0 ]
  "the stacks on each end (each given its end as link)"
  connect: stackA to: stackB [
    a := stackA. b := stackB.
    stackA link: (SimulatedWireEnd wire: self side: true).
    stackB link: (SimulatedWireEnd wire: self side: false)
  ]
  filter: aBlock [ filter := aBlock ]
  frames [ ^frames ]
  "a bad wire, deterministic from aSeed: each frame lost, delivered before the one queued ahead of
   it, or delivered twice, with these chances in percent"
  seed: aSeed loss: l reorder: r duplicate: d [ seed := aSeed. loss := l. reorder := r. duplicate := d ]
  "the next number of a linear congruential generator, 0 to 99"
  chance [ seed := (seed * 1103515245 + 12345) bitAnd: 16r7FFFFFFF. ^(seed bitShift: -16) \\ 100 ]
  from: sideA transmit: bytes [
    | q |
    frames := frames + 1.
    (filter isNil or: [filter value: bytes value: sideA]) ifFalse: [^self].
    q := sideA ifTrue: [toB] ifFalse: [toA].
    seed isNil ifTrue: [^q add: bytes].
    self chance < loss ifTrue: [^self].
    (q notEmpty and: [self chance < reorder]) ifTrue: [q add: bytes beforeIndex: q size] ifFalse: [q add: bytes].
    self chance < duplicate ifTrue: [q add: bytes copy]
  ]
  "delivers until nothing is in flight (at most n frames): the frames delivered. When both
   ends are quiet they are told they are idle (what they put off then goes), as a runner does when
   its inbox is empty"
  flush: n [
    | k |
    k := 0.
    [[k < n and: [toA notEmpty or: [toB notEmpty]]] whileTrue: [
      toB notEmpty ifTrue: [k := k + 1. b receiveFrame: toB removeFirst].
      toA notEmpty ifTrue: [k := k + 1. a receiveFrame: toA removeFirst]].
     k < n and: [a idle. b idle. toA notEmpty or: [toB notEmpty]]] whileTrue.
    ^k
  ]
  flush [ ^self flush: 100000 ]
]

Object subclass: SimulatedWireEnd [
  | wire side |
  SimulatedWireEnd class >> wire: w side: s [ ^self new setWire: w side: s ]
  setWire: w side: s [ wire := w. side := s ]
  transmit: bytes [ wire from: side transmit: bytes ]
]

"A stack run by one process of its own (on a machine): frames from the driver's process
 (deliver:, 512 waiting at most, the rest dropped and counted) and requests from other processes
 (do:, sync:) are taken in order by that process, which also runs the stack's timers every 100
 ms; so the stack is only ever touched by it. A request that fails is counted, not raised there."
Object subclass: IpStackRunner [
  | stack inbox process dropped failures |
  IpStackRunner class >> on: anIpStack [ ^self new setStack: anIpStack ]
  setStack: s [ stack := s. inbox := SharedQueue new. dropped := 0. failures := 0 ]
  stack [ ^stack ]
  dropped [ ^dropped ]
  failures [ ^failures ]
  deliver: aFrame [ inbox size >= 512 ifTrue: [^dropped := dropped + 1]. inbox nextPut: aFrame ]
  "aBlock value: the stack, later, in the stack's process"
  do: aBlock [ inbox nextPut: aBlock ]
  "aBlock value: the stack in the stack's process, waited for (ms at most): its value, or the
   error it raised signalled here again"
  sync: aBlock timeoutMs: ms [
    | sem r err |
    sem := Semaphore new.
    inbox nextPut: [:s | [r := aBlock value: s] on: Error do: [:e | err := e messageText. nil]. sem signal].
    (sem waitTimeoutMs: ms) ifFalse: [^NetError signal: 'the network stack does not answer'].
    err isNil ifFalse: [^NetError signal: err].
    ^r
  ]
  sync: aBlock [ ^self sync: aBlock timeoutMs: 5000 ]
  isRunning [ ^process notNil ]
  start [ self startAt: Processor userSchedulingPriority + 1 ]
  startAt: aPriority [ process isNil ifTrue: [stack scheduler: self. process := [self loop] forkAt: aPriority] ]
  stop [ process isNil ifFalse: [process terminate. process := nil. stack scheduler: nil] ]
  loop [
    | next |
    next := stack now + 100.
    [true] whileTrue: [ | x |
      x := inbox nextTimeoutMs: (next - stack now max: 1).
      x isNil ifFalse: [
        [x isString ifTrue: [stack receiveFrame: x] ifFalse: [x value: stack]]
          on: Error do: [:e | failures := failures + 1]].
      inbox isEmpty ifTrue: [[stack idle] on: Error do: [:e | failures := failures + 1]].
      stack now >= next ifTrue: [
        [stack tick] on: Error do: [:e | failures := failures + 1].
        next := stack now + 100]]
  ]
]

ArrayedCollection extend [
  "the one's complement sum of the 16-bit big-endian words of bytes a to b (an odd last byte
   padded with zero), added to sum, not folded (RFC 1071). The primitive (#627: in Smalltalk it
   cost about 360 k VM instructions for a 1460-byte segment, most of the stack's time per segment)
   takes 64 KiB at most and a sum under 2^40; the fallback gives the same result"
  internetSumFrom: a to: b initial: sum [
    <primitive: #bytesInternetSum>
    | t i |
    t := sum.
    i := a.
    [i < b] whileTrue: [t := t + ((self basicAt: i) bitShift: 8) + (self basicAt: i + 1). i := i + 2].
    i = b ifTrue: [t := t + ((self basicAt: i) bitShift: 8)].
    ^t
  ]
]

SharedQueue extend [
  "the first element, waited for ms milliseconds at most (nil then)"
  nextTimeoutMs: ms [ (available waitTimeoutMs: ms) ifFalse: [^nil]. ^self takeFirst ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ArrayedCollection Character Delay Dictionary Error Integer NetError Object OrderedCollection Processor Semaphore SharedQueue String TcpLayer WriteStream"
