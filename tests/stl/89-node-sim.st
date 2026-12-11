"Distribution, étape 7 : réseau simulé — retard (ordre gardé), coupure courte (les messages
 attendent et passent), coupure longue (pair tenu pour mort des deux côtés), réinitialisation,
 même scénario deux fois : même suite de messages (hors libérations des références)"
Object subclass: NsRecorder [
  | notes |
  note: x [ (notes ifNil: [notes := OrderedCollection new]) add: x. ^x ]
  notes [ ^(notes ifNil: [#()]) asArray ]
  add: k [ ^k + 1 ]
]
Eval [
  | alpha beta net p q t elapsed ps pr waitFor scenario log1 log2 |
  Processor timeSlice: 0.
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 500]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  alpha := Node named: 'alpha'.
  beta := Node named: 'beta'.
  beta service: NsRecorder new.
  alpha heartbeatMs: 100; timeoutMs: 1000.
  beta heartbeatMs: 100; timeoutMs: 1000.
  net := SimNetwork new.
  p := net connect: alpha to: beta.
  p remoteName printNl.
  (p root add: 1) wait printNl.
  (beta peerNamed: 'alpha') notNil printNl.

  "--- retard de 200 ms dans chaque sens : un aller-retour en prend au moins 400"
  net delay: 200 between: alpha and: beta.
  t := Delay millisecondClock.
  (p root add: 2) wait printNl.
  elapsed := Delay millisecondClock - t.
  (elapsed >= 400 and: [elapsed < 700]) printNl.
  "l'ordre est gardé"
  ps := (1 to: 20) collect: [:i | p root note: i].
  ps last wait printNl.
  (p root notes) wait printNl.
  net delay: 0 between: alpha and: beta.

  "--- coupure courte (sous timeoutMs) : les messages attendent, puis passent"
  net partition: alpha from: beta.
  pr := p root add: 5.
  (Delay forMilliseconds: 400) wait.
  pr isResolved printNl.
  net heal: alpha with: beta.
  pr wait printNl.
  p isAlive printNl.

  "--- coupure longue : rien reçu depuis timeoutMs, le pair est tenu pour mort des deux côtés"
  q := beta peerNamed: 'alpha'.
  t := Delay millisecondClock.
  net partition: alpha from: beta.
  (waitFor value: [p isAlive not and: [q isAlive not]]) printNl.
  elapsed := Delay millisecondClock - t.
  (elapsed >= 1000 and: [elapsed < 1600]) printNl.
  {p downReason. q downReason} printNl.
  p root isBroken printNl.
  net heal: alpha with: beta.

  "--- réinitialisation : fin des deux côtés"
  p := net connect: alpha to: beta.
  q := beta peerNamed: 'alpha'.
  net reset: alpha with: beta.
  (waitFor value: [p isAlive not and: [q isAlive not]]) printNl.
  {p downReason. q downReason} printNl.

  "--- même scénario deux fois (nœuds neufs, sans battements de cœur) : même suite de messages"
  scenario := [| a b n r |
    a := Node named: 'a'. b := Node named: 'b'.
    a heartbeatMs: 100000. b heartbeatMs: 100000.
    b service: NsRecorder new.
    n := SimNetwork new.
    r := n connect: a to: b.
    n delay: 50 between: a and: b.
    (1 to: 5) do: [:i | r root note: i * i].
    (r root add: 1) wait.
    (r root notes) wait.
    r close.
    waitFor value: [b peers isEmpty].
    n log asArray].
  "les envois seulement ; les libérations (#rel) partent quand le GC finalise une FarRef : leur
   nombre dépend du moment des collectes, pas du scénario"
  log1 := scenario value select: [:e | e first == #send and: [e last ~~ #rel]].
  log2 := scenario value select: [:e | e first == #send and: [e last ~~ #rel]].
  (log1 = log2) printNl.
  log1 printNl.
  Transcript showCr: 'fin'
]
