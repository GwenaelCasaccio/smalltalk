"Sockets over TCP in Smalltalk (#628; kernel word net=smalltalk, the address by DHCP at boot) on
 QEMU's user network: Socket to a line server of the host (tests/os/run.sh, port 47316), TLS to a
 TLS server of the host (47318; no pin: its fingerprint is taken), a ServerSocket reached from the
 machine itself (the VM's sockets) and from the host (port forwarding, host port 47319 to port 7),
 and a refused port."
Eval [
  | s t srv local c line |
  Transcript showCr: 'backend: ' , Socket backend class name.
  s := Socket connectTo: '10.0.2.2' port: 47316.
  s waitConnected.
  Transcript showCr: 'connection: ' , s class name.
  s sendLine: 'echo through Socket'.
  Transcript showCr: s nextLine.
  s sendLine: 'end'.
  s close.
  t := Socket connectTo: '10.0.2.2' port: 47318 options: 'tls'.
  t waitConnected.
  Transcript showCr: 'tls: ' , t class name , ' over ' , t stream class name , ', fingerprint of ' , t fingerprint size printString , ' digits'.
  t sendLine: 'hello over tls'.
  Transcript showCr: t nextLine.
  t close.
  c := Socket connectTo: '10.0.2.2' port: 47399.
  Transcript showCr: 'port 47399: ' , ([c waitConnectedMs: 5000. 'connected'] on: NetError do: [:e | e messageText]).
  srv := ServerSocket listenOn: 7.
  Transcript showCr: 'listener: ' , srv class name.
  local := Socket connectTo: '127.0.0.1' port: 7.
  c := srv accept.
  local sendLine: 'from the machine'.
  Transcript showCr: c nextLine , ' (' , c class name , ')'.
  c close. local close.
  Transcript showCr: 'ready'.
  c := srv accept.
  line := c nextLine.
  Transcript showCr: 'received ' , line , ' (' , c class name , ')'.
  c sendLine: line reverse.
  c close.
  srv close.
  (Delay forMilliseconds: 500) wait
]
