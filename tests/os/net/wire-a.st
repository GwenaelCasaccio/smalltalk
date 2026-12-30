"Two machines on one wire (QEMU socket network, static addresses): A (10.0.0.1) serves, B
 (10.0.0.2, wire-b.st) connects; each line B sends comes back with its length."
Eval [
  | srv c line |
  srv := ServerSocket listenOn: 8000.
  Transcript showCr: 'ready'.
  c := srv accept.
  Transcript showCr: 'peer ', (c peer readStream upTo: $:).
  [(line := c nextLine) notNil and: [line ~= 'bye']] whileTrue: [
    Transcript showCr: 'got ', line.
    c sendLine: line, ' ', line size printString].
  c close.
  srv close
]
