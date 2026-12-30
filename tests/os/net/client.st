"Network (epic #81, step 5): DHCP from QEMU's user network, a connection to a server of the host
 (10.0.2.2, started by tests/os/run.sh: it answers a line in capitals), random bytes."
Eval [
  | s a b |
  s := Socket connectTo: '10.0.2.2' port: 47311.
  s waitConnected.
  s sendLine: 'hello from bare metal'.
  Transcript showCr: s nextLine.
  s close.
  a := Crypto randomHex: 16.
  b := Crypto randomHex: 16.
  Transcript showCr: 'random: ', a size printString, ' ', (a = b) printString
]
