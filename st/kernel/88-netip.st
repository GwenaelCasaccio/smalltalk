"The TCP/IP stack written in Smalltalk (epic #631, steps 8-11), to replace the bare-metal
 kernel's smoltcp: Ethernet frames in and out of a link (a network card's driver on bare metal,
 a simulated wire in tests), ARP, IPv4 and ICMP (step 8, #625). Everything received is untrusted:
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
  NetBytes class >> sum: s from: a to: b initial: sum [
    | t i |
    t := sum.
    i := a.
    [i < b] whileTrue: [t := t + ((s basicAt: i) bitShift: 8) + (s basicAt: i + 1). i := i + 2].
    i = b ifTrue: [t := t + ((s basicAt: i) bitShift: 8)].
    ^t
  ]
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
      v := p asInteger.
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
  | mac ip mask gateway link arp waiting handlers echoes stats ident clock |
  IpStack class >> mac: aMac [ ^self new setMac: (NetBytes macFrom: aMac) ]
  setMac: m [
    mac := m. ip := 0. mask := 0. gateway := nil.
    arp := Dictionary new. waiting := Dictionary new. handlers := Dictionary new. echoes := Dictionary new.
    stats := Dictionary new. ident := 0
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
  link [ ^link ]
  link: aLink [ link := aLink ]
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
    (self isForUs: p dst) ifFalse: [^self count: #notForUs].
    p protocol = Ipv4Packet icmp ifTrue: [^self receiveIcmp: (IcmpPacket fromBytes: p payload) in: p].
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

  "the next hop of an address: itself on the link, the router otherwise (nil: unreachable)"
  nextHop: dst [
    (dst = 16rFFFFFFFF or: [self isLocal: dst]) ifTrue: [^dst].
    ^gateway
  ]
  "an IPv4 packet with this payload, to dst; queued while its next hop's address is resolved"
  sendIp: payload protocol: p to: dst [
    | packet hop m |
    ip = 0 ifTrue: [^self count: #noAddress].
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
    waiting keys asArray do: [:a | | q |
      q := waiting at: a.
      t - (q at: 1) >= 1000 ifTrue: [
        (q at: 2) >= 3
          ifTrue: [waiting removeKey: a. (q at: 3) size timesRepeat: [self count: #unresolved]]
          ifFalse: [q at: 1 put: t. q at: 2 put: (q at: 2) + 1. self requestArp: a]]].
    arp keys asArray do: [:a | t - ((arp at: a) at: 2) > 600000 ifTrue: [arp removeKey: a]].
    echoes keys asArray do: [:k | (t - (echoes at: k) sentAtMs) > 30000 ifTrue: [echoes removeKey: k]]
  ]
  printOn: aStream [ aStream nextPutAll: 'IpStack '; nextPutAll: (NetBytes mac: mac); space; nextPutAll: (NetBytes ip: ip) ]
]

"Two links joined by a simulated wire, for tests: each end's transmit: queues the frame for the
 other end; flush delivers until both are quiet, in order, deterministically. A filter
 (filter: [:frame :fromA | true to deliver]) drops, and a tap sees every frame."
Object subclass: SimulatedWire [
  | a b toA toB filter frames |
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
  from: sideA transmit: bytes [
    frames := frames + 1.
    (filter isNil or: [filter value: bytes value: sideA]) ifFalse: [^self].
    sideA ifTrue: [toB add: bytes] ifFalse: [toA add: bytes]
  ]
  "delivers until nothing is in flight (at most n frames): the frames delivered"
  flush: n [
    | k |
    k := 0.
    [k < n and: [toA notEmpty or: [toB notEmpty]]] whileTrue: [
      toB notEmpty ifTrue: [k := k + 1. b receiveFrame: toB removeFirst].
      toA notEmpty ifTrue: [k := k + 1. a receiveFrame: toA removeFirst]].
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
  startAt: aPriority [ process isNil ifTrue: [process := [self loop] forkAt: aPriority] ]
  stop [ process isNil ifFalse: [process terminate. process := nil] ]
  loop [
    | next |
    next := stack now + 100.
    [true] whileTrue: [ | x |
      x := inbox nextTimeoutMs: (next - stack now max: 1).
      x isNil ifFalse: [
        [x isString ifTrue: [stack receiveFrame: x] ifFalse: [x value: stack]]
          on: Error do: [:e | failures := failures + 1]].
      stack now >= next ifTrue: [
        [stack tick] on: Error do: [:e | failures := failures + 1].
        next := stack now + 100]]
  ]
]

SharedQueue extend [
  "the first element, waited for ms milliseconds at most (nil then)"
  nextTimeoutMs: ms [ (available waitTimeoutMs: ms) ifFalse: [^nil]. ^self takeFirst ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Delay Dictionary Error Integer NetError Object OrderedCollection Processor Semaphore SharedQueue String"
