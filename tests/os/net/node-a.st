"Distributed nodes (docs/distribution.md) between two machines on one wire: A (10.0.0.1) is node
 beta, offering a collection; B (node-b.st) connects, checks the shared secret, sends to it.
 A stops once its peer has used the service and gone."
Eval [
  | beta service |
  beta := Node named: 'beta'.
  beta secret: 'sesame'.
  service := OrderedCollection with: 3 with: 4 with: 5.
  beta service: service.
  beta listenOn: 7000.
  Transcript showCr: 'ready'.
  "B adds 6 to the service just before it closes: waiting for that, and not for B to show up in
   the peers between two polls, cannot miss a peer that comes and goes within one poll"
  [service size = 4 and: [beta peers isEmpty]] whileFalse: [(Delay forMilliseconds: 100) wait].
  Transcript showCr: 'peer came and went'.
  beta close
]
