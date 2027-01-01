"Two machines on one wire: B (10.0.0.2) with the stack in Smalltalk (#625) pings A (10.0.0.1,
 ip-a.st, the kernel's smoltcp stack): ARP both ways, echoes of several sizes."
Eval [
  | stack runner |
  stack := IpStack mac: '52:54:00:00:00:02'.
  stack address: '10.0.0.2' prefix: 24.
  runner := IpStackLink takeCardFor: stack.
  #(0 56 1472) do: [:n | | e |
    e := runner sync: [:s | s ping: '10.0.0.1' size: n].
    Transcript showCr: 'echo of ' , n printString , ' bytes: ' , ((e waitTimeoutMs: 3000) isNil ifTrue: ['no answer'] ifFalse: ['answered'])].
  Transcript showCr: 'A at ' , (runner sync: [:s | NetBytes mac: (s macFor: (NetBytes parseIp: '10.0.0.1'))]).
  Transcript showCr: 'malformed frames: ' , (runner sync: [:s | s statAt: #malformed]) printString
]
