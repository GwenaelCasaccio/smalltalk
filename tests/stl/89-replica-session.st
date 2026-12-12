"Croquet, étape 4 : session répliquée (réseau simulé de MemFs, horloge virtuelle) — le premier
 participant crée la réplique, les suivants arrivent plus tard et reprennent l'instantané de la
 réplique d'un présent (envois directs par morceaux), puis appliquent le flot reçu depuis leur
 arrivée ; à la fin du flot, les trois répliques ont la même mémoire ; un instantané forgé est
 refusé"
Eval [
  | waitFor r s1 s2 s3 d1 d2 d3 src k acc got |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 500]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  "les publications de chaque session gardées (outputs les rend une seule fois)"
  acc := IdentityDictionary new.
  got := [:s :v | waitFor value: [| l | l := acc at: s ifAbsentPut: [OrderedCollection new]. l addAll: s outputs. l anySatisfy: [:o | (o at: 2) = v]]].
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47610.
  src := 'Object subclass: SsCounter [
  | n log |
  replicaInput: m [
    n := (n ifNil: [0]) + (m at: 2).
    log := (log ifNil: [OrderedCollection new]) add: (Replica random between: 1 and: 1000); yourself.
    Replica publish: {#n. n. Replica seq}
  ]
]'.
  s1 := ReplicatedSession join: 'salle' at: 'localhost:47610'.
  {s1 state. s1 client id} printNl.
  s1 load: src.
  s1 model: 'SsCounter'.
  1 to: 5 do: [:i | s1 submit: {#add. i}].
  (got value: s1 value: 15) printNl.
  "deuxième participant, plus tard : par instantané (petits morceaux : plusieurs envois)"
  (Delay forMilliseconds: 120) wait.
  s2 := ReplicatedSession join: 'salle' at: 'localhost:47610'.
  s2 chunkSize: 100000.
  s1 chunkSize: 100000.
  {s2 state. s2 client id} printNl.
  (s2 waitReadyMs: 20000) printNl.
  s2 lastError printNl.
  s2 submit: #(#add 100).
  (got value: s2 value: 115) printNl.
  (got value: s1 value: 115) printNl.
  "troisième, demande au plus ancien (s1)"
  s3 := ReplicatedSession join: 'salle' at: 'localhost:47610'.
  (s3 waitReadyMs: 20000) printNl.
  1 to: 3 do: [:i | s3 submit: {#add. 1000}. s1 submit: {#add. 1}].
  (got value: s2 value: 3118) printNl.
  (Delay forMilliseconds: 200) wait.
  "fin du flot : réflecteur fermé ; les trois ont appliqué le même dernier événement"
  r close.
  (waitFor value: [s1 client isEnded and: [s2 client isEnded and: [s3 client isEnded]]]) printNl.
  (waitFor value: [s1 lastSeq = s2 lastSeq and: [s2 lastSeq = s3 lastSeq]]) printNl.
  d1 := s1 replica digest. d2 := s2 replica digest. d3 := s3 replica digest.
  {d1 = d2. d2 = d3} printNl.
  s1 outputs.
  s1 replica eval: 'ReplicaWorld model instVarNamed: ''n''' at: 1.
  (s1 replica nextOutputTimeoutMs: 5000) printNl.
  {s1 lastError. s2 lastError. s3 lastError} printNl.
  s1 close. s2 close. s3 close.
  "--- instantané forgé : refusé (pas une VM), refusé (pas une réplique)"
  k := ReplicaWorld snapshotNew.
  ReplicaWorld snapshotAppend: k data: 'VMSNAP1 pas un instantané'.
  ([ReplicaWorld fromSnapshot: k. #accepte] on: WorldError do: [:e | #refuse]) printNl.
  ([ReplicaWorld fromSnapshot: k. #accepte] on: WorldError do: [:e | #refuse]) printNl.
  ([ReplicaWorld snapshotAppend: 999 data: 'x'] on: WorldError do: [:e | e messageText]) printNl.
  VmWorld template kill.
  'fin' displayNl
]
