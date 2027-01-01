"Two machines on one wire: B (10.0.0.2) with TCP in Smalltalk (#627) connects to A (10.0.0.1,
 tcp-a.st, the kernel's smoltcp), then listens for A's connection."
Eval [
  | stack runner s l c got |
  stack := IpStack mac: '52:54:00:00:00:02'.
  stack address: '10.0.0.2' prefix: 24.
  runner := IpStackLink takeCardFor: stack.
  l := runner sync: [:st | st tcpListen: 8001].
  s := runner sync: [:st | st tcpConnect: '10.0.0.1' port: 8000].
  s waitConnected.
  #('one' 'two' 'three') do: [:w | s sendLine: w. Transcript showCr: s nextLine].
  s sendLine: 'bulk 300000'.
  got := 0.
  [got < 300000] whileTrue: [got := got + s receive size].
  Transcript showCr: 'bulk: ' , got printString , ' bytes'.
  s sendLine: 'listening'.
  c := l acceptTimeoutMs: 20000.
  got := WriteStream on: String new.
  [got size < 262144 and: [c atEnd not]] whileTrue: [got nextPutAll: c receive].
  c sendLine: (Crypto sha256: got contents).
  Transcript showCr: 'from A: ' , got size printString , ' bytes'.
  (c waitUntil: [c ended] timeoutMs: 10000).
  c close.
  s close.
  Transcript showCr: 'runner failures: ' , runner failures printString
]
