"Outils réseau 3 (#147) : enregistrement du flot d'une session, rejeu à part (pas à pas, par
 heure, retour en arrière), modèle à un instant, dichotomie sur les empreintes de deux
 enregistrements, enregistrement relu d'octets non fiables"
Eval [
  | waitFor r s1 s2 src recA recB rp v k t3 bad |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 100000000.
  r listenOn: 47663.
  src := 'Object subclass: RcCounter [
  | n |
  replicaInput: m [ n := (n ifNil: [0]) + (m at: 2). Replica publish: {#n. n} ]
  printOn: aStream [ aStream nextPutAll: ''compteur ''; print: n ]
]'.
  s1 := ReplicatedSession join: 'rec' at: 'localhost:47663' digestEvery: 0.
  s1 load: src.
  s1 model: 'RcCounter'.
  s2 := ReplicatedSession join: 'rec' at: 'localhost:47663' digestEvery: 0.
  (s2 waitReadyMs: 20000) printNl.
  (waitFor value: [s1 lastSeq = s2 lastSeq]) printNl.
  "les deux enregistrent depuis le même numéro du flot"
  recA := s1 startRecording: 100.
  recB := s2 startRecording: 100.
  (recA startSeq = recB startSeq) printNl.
  1 to: 6 do: [:i | s1 submit: {#add. i}].
  (waitFor value: [recA size >= 6 and: [recB size >= 6]]) printNl.
  {recA size. recB size. s1 isRecording} printNl.
  (recA events collect: [:e | (e at: 3) notNil]) asArray printNl.
  s1 stopRecording. s2 stopRecording.
  {s1 isRecording. recA isStopped. recA stopReason} printNl.
  "rejeu : modèle à un instant, en avant, en arrière, par heure"
  rp := SessionReplay on: recA.
  rp stepTo: 0. rp modelText printNl.
  rp stepTo: 3. rp modelText printNl.
  rp step. rp position printNl.
  rp modelText printNl.
  rp stepTo: 1. rp modelText printNl.
  t3 := recA timeAt: 3.
  rp toTime: t3. rp position printNl.
  rp stepTo: 99. rp position printNl.
  rp modelText printNl.
  rp close.
  "le rejeu ne parle pas à la session"
  ((s1 outputs collect: [:o | o first]) includes: #result) printNl.
  "deux répliques d'accord : pas de divergence"
  (SessionReplay firstDivergenceOf: recA and: recB) printNl.
  "un participant qui aurait reçu une autre entrée au 4e événement : trouvé par dichotomie"
  bad := recA withInput: (Wire encode: #(#in #(#add 1000))) at: 4.
  k := SessionReplay firstDivergenceOf: recA and: bad.
  k printNl.
  "les deux modèles à cet événement"
  {(SessionReplay on: recA) stepTo: k; modelText. (SessionReplay on: bad) stepTo: k; modelText} printNl.
  {(SessionReplay on: recA) stepTo: k - 1; modelText. (SessionReplay on: bad) stepTo: k - 1; modelText} printNl.
  "un top à la place d'une entrée, au premier événement"
  (SessionReplay firstDivergenceOf: recA and: (recA withInput: nil at: 1)) printNl.
  "enregistrements qui ne commencent pas au même numéro"
  [SessionReplay firstDivergenceOf: recA and: (SessionRecording snapshot: 'x' seq: recA startSeq + 1 time: 0 max: 1)]
    on: SessionRecordingError do: [:e | e messageText displayNl].
  "octets non fiables"
  #('abc' '') do: [:x | [SessionRecording fromBytes: x] on: SessionRecordingError do: [:e | e messageText displayNl]].
  [SessionRecording fromBytes: (Wire encode: {#recording1. nil. 1. 5. 0. 'x'. {{6. 0. nil}. {6. 1. nil}}})] on: SessionRecordingError do: [:e | e messageText displayNl].
  [SessionRecording fromBytes: (Wire encode: {#recording1. nil. 1. 5. 0. 'x'. {{6. 0. 42}}})] on: SessionRecordingError do: [:e | e messageText displayNl].
  ((SessionRecording fromBytes: ((SessionRecording snapshot: 'x' seq: 5 time: 0 max: 3) note: 6 at: 1 input: nil; note: 9 at: 2 input: 'y'; bytes))
    events) printNl.
  r close. s1 close. s2 close.
  'fin' displayNl
]
