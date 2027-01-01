"TCP in Smalltalk (#627) on QEMU's user network: the address by DHCP, a connection to a server of
 the host (tests/os/run.sh, port 47316: 'echo' lines answered, 'sink N' answers the SHA-256 of the
 N bytes it read, 'source N' sends N bytes of a known pattern), 256 KiB each way checked byte for
 byte, a refused port, and a listener of the machine reached by the host through port forwarding
 (host port 47317 to port 7: the line it sends comes back reversed)."
Eval [
  | stack runner s data got l c line pattern |
  stack := IpStack mac: '00:00:00:00:00:00'.
  runner := IpStackLink takeCardFor: stack.
  Transcript showCr: 'bound: ' , ((runner sync: [:st | st startDhcp]) waitBoundTimeoutMs: 10000) printString.
  s := runner sync: [:st | st tcpConnect: '10.0.2.2' port: 47316].
  s waitConnected.
  Transcript showCr: 'connected to ' , s peer.
  s sendLine: 'echo hello from Smalltalk TCP'.
  Transcript showCr: s nextLine.
  data := String new: 262144 streamContents: [:w | 1 to: 262144 do: [:i | w nextPut: (Character value: (i * 31 + (i // 4096)) \\ 251)]].
  s sendLine: 'sink ' , data size printString.
  s send: data.
  Transcript showCr: 'sent 256 KiB, the host read: ' , (s nextLine = (Crypto sha256: data)) printString.
  s sendLine: 'source 262144'.
  got := WriteStream on: (String new: 262144).
  [got size < 262144 and: [s ended not or: [s buffered > 0]]] whileTrue: [got nextPutAll: (s receiveAtMost: 262144 - got size). got size < 262144 ifTrue: [s waitUntil: [s buffered > 0 or: [s ended]] timeoutMs: 5000]].
  pattern := String new: 262144 streamContents: [:w | 1 to: 262144 do: [:i | w nextPut: (Character value: i \\ 256)]].
  Transcript showCr: 'received 256 KiB, the same: ' , (got contents = pattern) printString.
  s sendLine: 'end'.
  s close.
  Transcript showCr: 'closed: ' , (s waitUntil: [s ended] timeoutMs: 5000) printString.
  c := runner sync: [:st | st tcpConnect: '10.0.2.2' port: 47399].
  Transcript showCr: 'port 47399: ' , ([c waitConnectedMs: 5000. 'connected'] on: NetError do: [:e | e messageText]).
  l := runner sync: [:st | st tcpListen: 7].
  Transcript showCr: 'ready'.
  c := l acceptTimeoutMs: 30000.
  line := c nextLine.
  Transcript showCr: 'received ' , line.
  c sendLine: line reverse.
  c close.
  l close.
  (Delay forMilliseconds: 500) wait.
  Transcript showCr: 'malformed: ' , (runner sync: [:st | st statAt: #malformed]) printString , ', runner failures: ' , runner failures printString
]
