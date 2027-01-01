"Two machines on one wire, TCP in Smalltalk against the kernel's smoltcp (#627): A (10.0.0.1) keeps
 the kernel's stack. It serves B (tcp-b.st): each line comes back with its length, 'bulk N' is
 answered by N bytes; then, when B says it listens, A connects to B's listener (port 8001) and
 sends 256 KiB, which B answers with their SHA-256. A keeps a long Delay pending: under the
 virtual clock, without one, A's side of the bulk transfer (the kernel's stack, A's VM waiting in
 a send with no deadline) was seen to stall for good in 3 runs out of 3, never with the real clock
 (journal os-drivers.md, step 10)."
Eval [
  | srv c line s data |
  [(Delay forSeconds: 100) wait] forkAt: Processor userSchedulingPriority + 2.
  srv := ServerSocket listenOn: 8000.
  Transcript showCr: 'ready'.
  c := srv accept.
  Transcript showCr: 'peer ' , (c peer readStream upTo: $:).
  [(line := c nextLine) notNil and: [line ~= 'listening']] whileTrue: [
    (line startsWith: 'bulk ')
      ifTrue: [c send: (String new: (line copyFrom: 6 to: line size) asInteger withAll: $b)]
      ifFalse: [c sendLine: line , ' ' , line size printString]].
  s := Socket connectTo: '10.0.0.2' port: 8001.
  s waitConnected.
  data := String new: 262144 streamContents: [:w | 1 to: 262144 do: [:i | w nextPut: (Character value: i * 13 \\ 256)]].
  s send: data.
  Transcript showCr: 'B read it all: ' , (s nextLine = (Crypto sha256: data)) printString.
  s close.
  c close.
  srv close
]
