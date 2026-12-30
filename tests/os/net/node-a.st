"Distributed nodes (docs/distribution.md) between two machines on one wire: A (10.0.0.1) is node
 beta, offering a collection; B (node-b.st) connects, checks the shared secret, sends to it.
 A stops once its peer has come and gone."
Eval [
  | beta seen |
  beta := Node named: 'beta'.
  beta secret: 'sesame'.
  beta service: (OrderedCollection with: 3 with: 4 with: 5).
  beta listenOn: 7000.
  Transcript showCr: 'ready'.
  seen := false.
  [seen and: [beta peers isEmpty]] whileFalse: [
    beta peers isEmpty ifFalse: [seen := true].
    (Delay forMilliseconds: 100) wait].
  Transcript showCr: 'peer came and went'.
  beta close
]
