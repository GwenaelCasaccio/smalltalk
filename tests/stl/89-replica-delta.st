"Instantanés en delta : une réplique ne diffère de son modèle que de quelques pages ; son
 instantané en delta (ce qui diffère du modèle) est bien plus petit que le complet ; un arrivant de
 même modèle le reprend (même mémoire que la réplique d'origine) ; l'empreinte du modèle est stable
 tant qu'il attend ; un delta repris sans base, ou sur une base d'une autre empreinte, est refusé"
Eval [
  | waitFor r s1 s2 full delta fp k bytes off n got |
  Processor timeSlice: 0.
  waitFor := [:blk | | i | i := 0. [blk value or: [i >= 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. i := i + 1]. blk value].
  ReplicaWorld baseFingerprint printNl.
  VmWorld makeTemplate.
  fp := ReplicaWorld baseFingerprint.
  {fp size. fp = ReplicaWorld baseFingerprint} printNl.
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47661.
  s1 := ReplicatedSession join: 'delta' at: 'localhost:47661'.
  s1 eval: 'compte := 41'.
  got := OrderedCollection new.
  (waitFor value: [got addAll: s1 outputs. got anySatisfy: [:o | (o isKindOf: Array) and: [o first = #result]]]) printNl.
  "tailles : complet (toute la mémoire écrite du système) et delta"
  full := s1 replica takeFullSnapshot.
  s1 replica dropSnapshot.
  delta := s1 replica takeSnapshot.
  {full > 1000000. delta < (full quo: 20)} printNl.
  "le delta lu, repris sans base puis sur une autre base (une réplique, pas le modèle) : refusé"
  bytes := String new: delta.
  off := 0.
  [off < delta] whileTrue: [| part |
    part := s1 replica snapshotAt: off size: (delta - off min: 65536).
    bytes primReplaceFrom: off + 1 to: off + part size with: part startingAt: 1.
    off := off + part size].
  s1 replica dropSnapshot.
  k := ReplicaWorld snapshotNew.
  ReplicaWorld primVmOp: 93 args: 'append ' , k printString data: bytes.
  n := VmWorld primSpawn: 'snap=' , k printString , ' nospawn'.
  n isNil printNl.
  n := VmWorld primSpawn: 'snap=' , k printString , ' nospawn base=' , s1 replica id printString.
  n isNil printNl.
  ReplicaWorld snapshotForget: k.
  "un arrivant de même modèle : par delta, même mémoire"
  s2 := ReplicatedSession join: 'delta' at: 'localhost:47661'.
  (s2 waitReadyMs: 30000) printNl.
  s2 lastError printNl.
  s2 eval: 'compte := compte + 1'.
  (Delay forMilliseconds: 300) wait.
  r close.
  (waitFor value: [s1 client isEnded and: [s2 client isEnded]]) printNl.
  (waitFor value: [s1 lastSeq = s2 lastSeq]) printNl.
  (s1 replica digest = s2 replica digest) printNl.
  s1 close. s2 close
]
