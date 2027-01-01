"The TCP/IP stack in Smalltalk (#625) on QEMU's user network: the card's driver handing its
 frames to an IpStack instead of the kernel's stack, a static address (no DHCP yet), echoes to the
 router (10.0.2.2: ARP then ICMP, answered by QEMU), an address nobody has (three ARP requests,
 then given up) and one outside the network (through the router, which QEMU answers or not).
 The requests for the router are only said to be some: the ARP timer runs on the virtual clock,
 which moves by the real time of the device waits (#679), so a slow runner can repeat the first
 request before the answer is read (5 requests in all on CI, 4 here)."
Eval [
  | stack runner e r arp |
  stack := IpStack mac: '00:00:00:00:00:00'.
  stack address: '10.0.2.15' prefix: 24 gateway: '10.0.2.2'.
  runner := IpStackLink takeCardFor: stack.
  Transcript showCr: 'the stack on ' , (runner sync: [:s | NetBytes mac: s mac]).
  1 to: 3 do: [:i |
    e := runner sync: [:s | s ping: '10.0.2.2' size: 56 * i].
    r := e waitTimeoutMs: 3000.
    Transcript showCr: 'echo ' , i printString , ' to 10.0.2.2: ' , (r notNil ifTrue: ['answered'] ifFalse: ['no answer'])].
  Transcript showCr: 'router known: ' , (runner sync: [:s | (s macFor: (NetBytes parseIp: '10.0.2.2')) notNil]) printString.
  arp := runner sync: [:s | s statAt: #arpRequested].
  Transcript showCr: 'ARP requests for the router: ' , (arp >= 1) printString.
  e := runner sync: [:s | s ping: '10.0.2.77'].
  Transcript showCr: 'echo to 10.0.2.77: ' , ((e waitTimeoutMs: 5000) isNil ifTrue: ['no answer'] ifFalse: ['answered']).
  Transcript showCr: 'ARP requests for 10.0.2.77: ' , ((runner sync: [:s | s statAt: #arpRequested]) - arp) printString
    , ', given up: ' , (runner sync: [:s | s statAt: #unresolved]) printString.
  Transcript showCr: 'malformed frames: ' , (runner sync: [:s | s statAt: #malformed]) printString.
  Transcript showCr: 'runner failures: ' , runner failures printString
]
