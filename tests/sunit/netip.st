"The TCP/IP stack in Smalltalk, step 8 (#625; st/kernel/88-netip.st): Ethernet, ARP, IPv4 and ICMP.
 Each format written and read back, the Internet checksum against RFC 1071's example, what each
 parser refuses (NetFormatError only); then two stacks on a simulated wire, driven
 deterministically: ARP resolution, echo requests and replies, a router as next hop, unresolved
 addresses given up after three requests, the waiting queue bounded, echoes to a broadcast not
 answered, hostile ARP not learned, random frames counted and dropped."
"a link handing each frame to another stack's runner at once"
Object subclass: NetIpRunnerLink [
  | target |
  NetIpRunnerLink class >> to: aRunner [ ^self new setTarget: aRunner ]
  setTarget: r [ target := r ]
  transmit: bytes [ target deliver: bytes ]
]

TestCase subclass: NetIpTest [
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
  refuses: aBlock [ ^[aBlock value. false] on: NetFormatError do: [:e | true] ]
  ip: aString [ ^NetBytes parseIp: aString ]

  testBigEndianFields [
    | s |
    s := String new: 6.
    NetBytes put16: s at: 1 value: 16rABCD.
    NetBytes put32: s at: 3 value: 16rDEADBEEF.
    (self expect: (NetBytes u16: s at: 1)) to equal: 16rABCD.
    (self expect: (NetBytes u32: s at: 3)) to equal: 16rDEADBEEF.
    (self expect: (s basicAt: 3)) to equal: 16rDE
  ]
  testChecksumOfRfc1071 [
    | s |
    s := String new: 8.
    #(16r00 16r01 16rF2 16r03 16rF4 16rF5 16rF6 16rF7) doWithIndex: [:v :i | s basicAt: i put: v].
    (self expect: (NetBytes sum: s from: 1 to: 8 initial: 0)) to equal: 16r2DDF0.
    (self expect: (NetBytes checksum: s from: 1 to: 8)) to equal: 16r220D.
    "an odd length: the last byte padded"
    (self expect: (NetBytes checksum: s from: 1 to: 7)) to equal: (NetBytes fold: 16r2DDF0 - 16rF7)
  ]
  testAddressTexts [
    (self expect: (NetBytes ip: (self ip: '10.0.2.15'))) to equal: '10.0.2.15'.
    (self expect: (self ip: '255.255.255.255')) to equal: 16rFFFFFFFF.
    #('256.0.0.1' '1.2.3' '1.2.3.4.5' '1..2.3' '' 'a.b.c.d' '1.2.3.-4' '1234.1.1.1') do: [:t |
      (self expect: (self ip: t)) to beNil].
    (self expect: (NetBytes maskOf: 24)) to equal: 16rFFFFFF00.
    (self expect: (NetBytes maskOf: 0)) to equal: 0.
    (self expect: (NetBytes mac: (NetBytes macFrom: '52:54:00:12:34:5f'))) to equal: '52:54:00:12:34:5f'.
    (self expect: [NetBytes macFrom: '52:54:00:12:34'] ) to raise: NetError.
    (self expect: [NetBytes macFrom: '52:54:00:12:34:567'] ) to raise: NetError.
    (self expect: [NetBytes address: '10.0.0'] ) to raise: NetError
  ]
  testEthernetFrames [
    | f g |
    f := EthernetFrame dst: NetBytes broadcastMac src: a mac type: 16r0806 payload: 'abc'.
    (self expect: f bytes size) to equal: 60.
    g := EthernetFrame fromBytes: f bytes.
    (self expect: g dst) to equal: NetBytes broadcastMac.
    (self expect: g src) to equal: a mac.
    (self expect: g type) to equal: 16r0806.
    (self expect: (g payload copyFrom: 1 to: 3)) to equal: 'abc'.
    (self expect: g isBroadcast) to beTrue.
    (self expect: (self refuses: [EthernetFrame fromBytes: (String new: 13)])) to beTrue.
    (self expect: (self refuses: [EthernetFrame fromBytes: (String new: 1519)])) to beTrue.
    (self expect: (self refuses: [EthernetFrame fromBytes: (String new: 60)])) to beTrue.
    g := f bytes. NetBytes put16: g at: 13 value: 16r8100.
    (self expect: (self refuses: [EthernetFrame fromBytes: g])) to beTrue
  ]
  testArpPackets [
    | p q bytes |
    p := ArpPacket op: 1 senderMac: a mac senderIp: a ip targetMac: (String new: 6) targetIp: b ip.
    q := ArpPacket fromBytes: p bytes.
    (self expect: q isRequest) to beTrue.
    (self expect: q senderMac) to equal: a mac.
    (self expect: q senderIp) to equal: a ip.
    (self expect: q targetIp) to equal: b ip.
    (self expect: (self refuses: [ArpPacket fromBytes: (p bytes copyFrom: 1 to: 27)])) to beTrue.
    bytes := p bytes. bytes basicAt: 2 put: 6.
    (self expect: (self refuses: [ArpPacket fromBytes: bytes])) to beTrue.
    bytes := p bytes. NetBytes put16: bytes at: 7 value: 3.
    (self expect: (self refuses: [ArpPacket fromBytes: bytes])) to beTrue.
    bytes := p bytes. bytes basicAt: 5 put: 8.
    (self expect: (self refuses: [ArpPacket fromBytes: bytes])) to beTrue
  ]
  testIpv4Packets [
    | p q bytes padded |
    p := Ipv4Packet src: a ip dst: b ip protocol: 17 payload: 'hello'.
    bytes := p bytes.
    (self expect: bytes size) to equal: 25.
    (self expect: (NetBytes checksum: bytes from: 1 to: 20)) to equal: 0.
    q := Ipv4Packet fromBytes: bytes.
    (self expect: q src) to equal: a ip.
    (self expect: q dst) to equal: b ip.
    (self expect: q protocol) to equal: 17.
    (self expect: q payload) to equal: 'hello'.
    (self expect: q ttl) to equal: 64.
    "Ethernet padding after the total length is not payload"
    padded := bytes , (String new: 21).
    (self expect: (Ipv4Packet fromBytes: padded) payload) to equal: 'hello'.
    (self expect: (self refuses: [Ipv4Packet fromBytes: (bytes copyFrom: 1 to: 19)])) to beTrue.
    (self expect: (self refuses: [Ipv4Packet fromBytes: (bytes copyFrom: 1 to: 24)])) to beTrue.
    #(#(1 16r65) #(1 16r44) #(12 -1) #(4 26) #(4 19)) do: [:change | | c |
      c := bytes copy.
      c basicAt: change first put: (change last < 0 ifTrue: [(c basicAt: change first) bitXor: 1] ifFalse: [change last]).
      (self expect: (self refuses: [Ipv4Packet fromBytes: c])) to beTrue].
    "fragments: more fragments, or an offset (checksum made right)"
    #(16r2000 16r0001) do: [:frag | | c |
      c := bytes copy. NetBytes put16: c at: 7 value: frag. NetBytes put16: c at: 11 value: 0.
      NetBytes put16: c at: 11 value: (NetBytes checksum: c from: 1 to: 20).
      (self expect: (self refuses: [Ipv4Packet fromBytes: c])) to beTrue]
  ]
  testIcmpPackets [
    | m n bytes |
    m := IcmpPacket type: 8 code: 0 ident: 7 seq: 9 data: 'ping'.
    bytes := m bytes.
    (self expect: (NetBytes checksum: bytes from: 1 to: bytes size)) to equal: 0.
    n := IcmpPacket fromBytes: bytes.
    (self expect: n isEchoRequest) to beTrue.
    (self expect: n ident) to equal: 7.
    (self expect: n seq) to equal: 9.
    (self expect: n data) to equal: 'ping'.
    bytes basicAt: 9 put: 0.
    (self expect: (self refuses: [IcmpPacket fromBytes: bytes])) to beTrue.
    (self expect: (self refuses: [IcmpPacket fromBytes: (String new: 7)])) to beTrue
  ]

  testPingOnTheLink [
    | e |
    e := b ping: '10.0.0.10'.
    "an ARP request first, the echo waits for its answer"
    (self expect: (b statAt: #arpRequested)) to equal: 1.
    (self expect: e isAnswered) to beFalse.
    now := now + 3.
    wire flush.
    (self expect: e isAnswered) to beTrue.
    (self expect: e roundTripMs) to equal: 3.
    (self expect: (a statAt: #echoAnswered)) to equal: 1.
    (self expect: (b macFor: a ip)) to equal: a mac.
    (self expect: (a macFor: b ip)) to equal: b mac.
    "four frames: request, reply, echo, its reply; then two without ARP"
    (self expect: wire frames) to equal: 4.
    e := b ping: '10.0.0.10' size: 1000.
    wire flush.
    (self expect: e isAnswered) to beTrue.
    (self expect: wire frames) to equal: 6.
    (self expect: (a statAt: #malformed)) to equal: 0.
    (self expect: (b statAt: #malformed)) to equal: 0
  ]
  testPingThroughTheRouter [
    | e |
    "a's packets to another network go to its router's address (b), which is not their target"
    e := a ping: '192.0.2.1'.
    wire flush.
    (self expect: e isAnswered) to beFalse.
    (self expect: (a macFor: b ip)) to equal: b mac.
    (self expect: (a macFor: (self ip: '192.0.2.1'))) to beNil.
    (self expect: (b statAt: #notForUs)) to equal: 1.
    "without a router: unreachable"
    b ping: '192.0.2.1'.
    (self expect: (b statAt: #unreachable)) to equal: 1
  ]
  testUnresolvedAddressGivenUp [
    a ping: '10.0.0.99'.
    a ping: '10.0.0.99'.
    wire flush.
    (self expect: (a statAt: #arpRequested)) to equal: 1.
    1 to: 2 do: [:i | now := now + 1000. a tick. wire flush].
    (self expect: (a statAt: #arpRequested)) to equal: 3.
    (self expect: (a statAt: #unresolved)) to equal: 0.
    now := now + 1000. a tick.
    (self expect: (a statAt: #unresolved)) to equal: 2.
    (self expect: (a statAt: #arpRequested)) to equal: 3
  ]
  testWaitingQueueBounded [
    20 timesRepeat: [a ping: '10.0.0.99'].
    (self expect: (a statAt: #arpQueueFull)) to equal: 4.
    (self expect: (a statAt: #arpRequested)) to equal: 1.
    "64 addresses waiting at most"
    1 to: 70 do: [:i | a ping: '10.0.0.' , (100 + i) printString].
    (self expect: (a statAt: #arpRequested)) to equal: 64.
    (self expect: (a statAt: #arpQueueFull)) to equal: 4 + 7
  ]
  testArpCacheBounded [
    1 to: 300 do: [:i | | req |
      req := ArpPacket op: 1 senderMac: (NetBytes macFrom: {2. 0. 0. 0. i // 256. i \\ 256}) senderIp: (self ip: '10.0.0.1') + 1000 + i
        targetMac: (String new: 6) targetIp: a ip.
      a receiveFrame: (EthernetFrame dst: NetBytes broadcastMac src: b mac type: 16r0806 payload: req bytes) bytes].
    (self expect: a arpCache size) to equal: 256.
    (self expect: (a statAt: #arpCacheFull)) to equal: 44
  ]
  testEchoToBroadcastNotAnswered [
    | e |
    e := b ping: '10.0.0.255'.
    wire flush.
    "sent to the broadcast hardware address, without ARP"
    (self expect: (b statAt: #arpRequested)) to equal: 0.
    (self expect: (a statAt: #echoToBroadcast)) to equal: 1.
    (self expect: e isAnswered) to beFalse.
    (self expect: (a statAt: #echoAnswered)) to equal: 0
  ]
  testHostileArpNotLearned [
    | forged |
    "an unsolicited reply about a third address: not learned (neither for us nor known)"
    forged := ArpPacket op: 2 senderMac: (NetBytes macFrom: '02:00:00:00:00:66') senderIp: (self ip: '10.0.0.66')
      targetMac: a mac targetIp: (self ip: '10.0.0.77').
    a receiveFrame: (EthernetFrame dst: a mac src: (NetBytes macFrom: '02:00:00:00:00:66') type: 16r0806 payload: forged bytes) bytes.
    (self expect: (a macFor: (self ip: '10.0.0.66'))) to beNil.
    "a broadcast hardware address for an address: refused"
    forged := ArpPacket op: 1 senderMac: NetBytes broadcastMac senderIp: (self ip: '10.0.0.66') targetMac: (String new: 6) targetIp: a ip.
    a receiveFrame: (EthernetFrame dst: NetBytes broadcastMac src: b mac type: 16r0806 payload: forged bytes) bytes.
    (self expect: (a macFor: (self ip: '10.0.0.66'))) to beNil.
    (self expect: (a statAt: #arpMulticastRefused)) to equal: 1
  ]
  testRandomFramesCountedNotRaised [
    <timeout: 60000>
    | r n e |
    r := ReplicaRandom seed: 631.
    n := 0.
    1 to: 300 do: [:i | | f |
      f := String new: (r between: 10 and: 130).
      1 to: f size do: [:k | f basicAt: k put: (r between: 0 and: 255)].
      "half of them addressed to a, as IPv4 or ARP"
      i odd ifTrue: [
        f size >= 14 ifTrue: [f primReplaceFrom: 1 to: 6 with: a mac startingAt: 1. NetBytes put16: f at: 13 value: (i \\ 4 = 1 ifTrue: [16r0800] ifFalse: [16r0806])]].
      a receiveFrame: f.
      n := n + 1].
    (self expect: (a statAt: #received)) to equal: 300.
    (self expect: (a statAt: #malformed) + (a statAt: #notForUs) + (a statAt: #otherType) + (a statAt: #arp) + (a statAt: #ip) >= 300) to beTrue.
    "and the stack still answers"
    e := b ping: '10.0.0.10'.
    wire flush.
    (self expect: e isAnswered) to beTrue
  ]
  testRunnersInTheirOwnProcesses [
    | ra rb e |
    Processor timeSlice: 0.
    a clock: nil. b clock: nil.
    ra := IpStackRunner on: a.
    rb := IpStackRunner on: b.
    a link: (NetIpRunnerLink to: rb).
    b link: (NetIpRunnerLink to: ra).
    ra start. rb start.
    [e := rb sync: [:s | s ping: '10.0.0.10' size: 100].
     (self expect: (e waitTimeoutMs: 2000) notNil) to beTrue.
     (self expect: (ra sync: [:s | s statAt: #echoAnswered])) to equal: 1.
     "an error in the stack's process comes back as a NetError, and the runner goes on"
     (self expect: [ra sync: [:s | s foo]]) to raise: NetError.
     (self expect: (ra sync: [:s | s ip])) to equal: (self ip: '10.0.0.10').
     "requests run in order, after the frames before them"
     (self expect: (ra sync: [:s | s statAt: #received])) to equal: 2.
     (self expect: ra failures + rb failures) to equal: 0]
      ensure: [ra stop. rb stop]
  ]
  testRunnerDropsBeyondItsQueue [
    | r |
    r := IpStackRunner on: a.
    600 timesRepeat: [r deliver: (String new: 60)].
    (self expect: r dropped) to equal: 88
  ]
]
