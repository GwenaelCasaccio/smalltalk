"The stack in Smalltalk, step 9 (#626), on QEMU's user network: the address by DHCP from QEMU (the
 lease, router and name server it gives), a datagram echoed by the host (tests/os/run.sh: a UDP
 server on port 47314, reached through the router), and names resolved by a name server of the
 host on port 47315 (tests/os/run.sh answers host.test with 192.0.2.1 and 192.0.2.2 through an
 alias, and no such name for the rest)."
Eval [
  | stack runner dhcp p r q |
  stack := IpStack mac: '00:00:00:00:00:00'.
  runner := IpStackLink takeCardFor: stack.
  dhcp := runner sync: [:s | s startDhcp].
  Transcript showCr: 'bound: ' , (dhcp waitBoundTimeoutMs: 10000) printString.
  runner sync: [:s |
    Transcript showCr: 'address ' , (NetBytes ip: s ip) , '/' , ((0 to: 32) detect: [:k | (NetBytes maskOf: k) = s mask]) printString
      , ', router ' , (NetBytes ip: s gateway) , ', name servers ' , (s nameServers collect: [:a | NetBytes ip: a]) printString
      , ', lease of a day: ' , (dhcp lease = 86400) printString].
  p := runner sync: [:s | s udpBind: 0].
  #('one' 'two' 'three') do: [:w |
    runner do: [:s | p send: w to: '10.0.2.2' port: 47314].
    r := p receiveTimeoutMs: 3000.
    Transcript showCr: 'echo: ' , (r isNil ifTrue: ['none'] ifFalse: [r data , ' from ' , (NetBytes ip: r srcIp) , ':' , r srcPort printString])].
  runner sync: [:s | s nameServers: #('10.0.2.2'). s resolver serverPort: 47315].
  q := runner sync: [:s | s resolve: 'host.test'].
  Transcript showCr: 'host.test: ' , ((q waitTimeoutMs: 5000) collect: [:a | NetBytes ip: a]) printString.
  q := runner sync: [:s | s resolve: 'HOST.test'].
  Transcript showCr: 'again, from the cache: ' , q isDone printString.
  q := runner sync: [:s | s resolve: 'nowhere.test'].
  Transcript showCr: 'nowhere.test: ' , ([q waitTimeoutMs: 5000. 'found'] on: NetError do: [:e | e messageText]).
  Transcript showCr: 'malformed: ' , (runner sync: [:s | (s statAt: #malformed) + (s statAt: #dnsMalformed) + (s statAt: #dhcpMalformed)]) printString
    , ', runner failures: ' , runner failures printString
]
