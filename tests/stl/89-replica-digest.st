"Croquet, étape 5 : empreintes périodiques d'une session répliquée — tous les 5 événements, chaque
 participant prend l'empreinte de sa réplique au même point du flot et la met dans le flot ; les
 empreintes s'accordent ; une réplique faussée hors du flot est vue au point suivant, jetée et
 reprise de l'instantané du plus ancien présent ; ensuite tout s'accorde de nouveau"
Eval [
  | waitFor r s1 s2 src common same v1 v2 target |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  common := [| ks | ks := s1 digests keys select: [:k | s2 digests includesKey: k]. ks asSortedCollection asArray].
  same := [common value allSatisfy: [:k | (s1 digests at: k) = (s2 digests at: k)]].
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47620.
  src := 'Object subclass: DgCounter [
  | n |
  replicaInput: m [ n := (n ifNil: [0]) + (m at: 2). Replica publish: {#n. n} ]
]'.
  s1 := ReplicatedSession join: 'salle' at: 'localhost:47620' digestEvery: 5.
  s1 load: src.
  s1 model: 'DgCounter'.
  1 to: 3 do: [:i | s1 submit: {#add. i}].
  s2 := ReplicatedSession join: 'salle' at: 'localhost:47620' digestEvery: 5.
  (s2 waitReadyMs: 20000) printNl.
  "des empreintes en commun, toutes égales"
  (waitFor value: [common value size >= 3]) printNl.
  same value printNl.
  {s1 divergences. s2 divergences. s1 lastError. s2 lastError} printNl.
  (common value allSatisfy: [:k | k \\ 5 = 0]) printNl.
  "réplique de s2 faussée hors du flot : vue au point suivant, puis reprise"
  s2 replica input: #(#add 1000) at: 1.
  (waitFor value: [s2 divergences = 1 and: [s2 isReady]]) printNl.
  ((s2 lastError ifNil: ['']) startsWith: 'divergence au numéro') printNl.
  s1 divergences printNl.
  "de nouveau d'accord : empreintes et valeur"
  (waitFor value: [common value size >= 2]) printNl.
  same value printNl.
  "s1's eval follows its add on the same link; s2's eval is sent once s1's result is back, so the
   reflector has ordered the add before it (a fixed wait raced the two links)"
  s1 outputs. s2 outputs.
  s1 submit: #(#add 10).
  s1 eval: '(ReplicaWorld model instVarNamed: #n) printString'.
  v1 := nil. v2 := nil.
  waitFor value: [s1 outputs do: [:o | o first = #result ifTrue: [v1 := o]]. v1 notNil].
  s2 eval: '(ReplicaWorld model instVarNamed: #n) printString'.
  waitFor value: [s2 outputs do: [:o | o first = #result ifTrue: [v2 := o]]. v2 notNil].
  {v1. v2} printNl.
  s2 divergences printNl.
  "longtemps après la reprise (au-delà des premières étapes du GC : une réplique reprise d'un
   instantané qui n'avait pas son temps virtuel divergeait vers le numéro 160)"
  target := s1 lastSeq + 300.
  1 to: 300 do: [:i | (i \\ 2 = 0 ifTrue: [s1] ifFalse: [s2]) submit: {#add. 1}].
  (waitFor value: [s1 lastSeq >= target and: [s2 lastSeq >= target]]) printNl.
  (waitFor value: [(common value select: [:k | k >= (target - 100)]) size >= 2]) printNl.
  (target > 200) printNl.
  same value printNl.
  {s1 divergences. s2 divergences} printNl.
  r close. s1 close. s2 close.
  'fin' displayNl
]
