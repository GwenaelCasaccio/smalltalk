"Distribution, étape 2 : nœuds (réseau simulé de MemFs, horloge virtuelle) — connexion et service
 offert, service par pair, secret partagé (juste, faux, d'un seul côté), refus et délais de la
 poignée de main, fermeture vue des deux côtés, pair muet tenu pour mort (battements de cœur), TLS,
 rendez-vous dans une salle"
Object subclass: NdCounter [
  | n who |
  who: aString [ who := aString ]
  who [ ^who ]
  add: k [ n := (n ifNil: [0]) + k. ^n ]
]
Eval [
  | alpha beta srv p q ok raw done reasons waitFor a b |
  Processor timeSlice: 0.
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 200]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  "--- connexion, service offert"
  alpha := Node named: 'alpha'.
  beta := Node named: 'beta'.
  beta service: NdCounter new.
  srv := beta listenOn: 47510.
  srv port printNl.
  p := alpha connect: 'localhost:47510'.
  p remoteName printNl.
  p isAlive printNl.
  (p root add: 2) wait printNl.
  (p root add: 3) wait printNl.
  (waitFor value: [beta peers size = 1]) printNl.
  (beta peerNamed: 'alpha') remoteName printNl.
  (alpha peers collect: [:x | x remoteName]) printNl.
  "rien d'offert par alpha : beta n'obtient rien"
  ok := [(beta peerNamed: 'alpha') root add: 1. ((beta peerNamed: 'alpha') root add: 1) wait. #tenue]
    on: BrokenPromise do: [:e | e reason messageText].
  ok printNl.
  "--- fermeture : vue des deux côtés"
  reasons := OrderedCollection new.
  q := beta peerNamed: 'alpha'.
  q whenDown: [:r | reasons add: 'beta voit ' , r].
  p whenDown: [:r | reasons add: 'alpha voit ' , r].
  p close.
  p downReason printNl.
  (waitFor value: [q isAlive not]) printNl.
  q downReason printNl.
  (waitFor value: [reasons size = 2]) printNl.
  reasons asSortedCollection asArray printNl.
  p root isBroken printNl.
  alpha peers size printNl.
  (waitFor value: [beta peers isEmpty]) printNl.
  "déjà fermé : le rappel vient tout de suite (dans un tour)"
  p whenDown: [:r | reasons add: 'après ' , r].
  (waitFor value: [reasons size = 3]) printNl.

  "--- service par pair : un objet à chacun, qui connaît son nom"
  beta service: [:peer | NdCounter new who: peer remoteName; yourself].
  p := alpha connect: 'localhost:47510'.
  p root who wait printNl.
  q := (Node named: 'gamma') connect: 'localhost:47510'.
  q root who wait printNl.
  (p root add: 1) wait printNl.
  (q root add: 10) wait printNl.
  p close. q close.

  "--- secret partagé"
  beta secret: 'sésame'.
  ok := [alpha connect: 'localhost:47510'. #connecte] on: NodeError do: [:e | e messageText].
  ok printNl.
  alpha secret: 'faux'.
  ok := [alpha connect: 'localhost:47510'. #connecte] on: NodeError do: [:e | e messageText].
  ok printNl.
  alpha secret: 'sésame'.
  p := alpha connect: 'localhost:47510'.
  (p root add: 5) wait printNl.
  p close.
  (waitFor value: [srv refusedCount = 2]) printNl.

  "--- connexion refusée (personne n'écoute)"
  ok := [alpha connect: 'localhost:47599'. #connecte] on: NodeError do: [:e | #refusee].
  ok printNl.

  "--- poignée de main : un client muet est coupé après handshakeMs, un client qui envoie n'importe
   quoi est refusé ; le serveur continue"
  beta handshakeMs: 300.
  raw := (Socket connectTo: 'localhost' port: 47510) waitConnected; yourself.
  (waitFor value: [raw receiveAvailable. raw ended]) printNl.
  raw close.
  raw := (Socket connectTo: 'localhost' port: 47510) waitConnected; yourself.
  Framing send: 'Hpas du wire' on: raw.
  (waitFor value: [raw receiveAvailable. raw ended]) printNl.
  raw close.
  (waitFor value: [srv refusedCount = 4]) printNl.
  p := alpha connect: 'localhost:47510'.
  (p root add: 1) wait printNl.

  "--- pair muet : plus rien reçu depuis timeoutMs, tenu pour mort des deux côtés"
  alpha heartbeatMs: 100; timeoutMs: 400.
  beta heartbeatMs: 100000; timeoutMs: 100000.
  b := (Node named: 'muet') secret: 'sésame'; heartbeatMs: 100000; timeoutMs: 100000; yourself.
  b service: NdCounter new.
  b listenOn: 47511.
  q := alpha connect: 'localhost:47511'.
  (q root add: 1) wait printNl.
  (waitFor value: [q isAlive not]) printNl.
  q downReason printNl.
  q root isBroken printNl.
  p close.
  b close.

  "--- TLS (certificat simulé par MemNet)"
  b := Node named: 'tls'.
  b service: NdCounter new.
  b listenOn: 47512 host: '0.0.0.0' options: 'tls'.
  p := (Node named: 'client') connect: 'localhost:47512' options: 'tls'.
  (p root add: 7) wait printNl.
  p close.
  b close.
  beta close.
  srv socket isClosed printNl.

  "--- rendez-vous dans une salle (comme le relais de la page) : symétrique, avec secret"
  a := (Node named: 'page-a') secret: 'salle secrète'; yourself.
  a service: NdCounter new.
  b := (Node named: 'page-b') secret: 'salle secrète'; yourself.
  b service: (NdCounter new who: 'b'; yourself).
  done := Semaphore new.
  [q := a rendezvous: 'salon'. done signal] fork.
  (Delay forMilliseconds: 50) wait.
  p := b rendezvous: 'salon'.
  done wait.
  {p remoteName. q remoteName} printNl.
  (q root who) wait printNl.
  (p root add: 3) wait printNl.
  p close.
  (waitFor value: [q isAlive not]) printNl.
  ok := [(Node named: 'seul') rendezvous: 'vide' timeoutMs: 200. #rejoint] on: NodeError do: [:e | #personne].
  ok printNl.
  Transcript showCr: 'fin'
]
