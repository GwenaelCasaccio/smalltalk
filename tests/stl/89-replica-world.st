"Plan Croquet, étape 2 : conteneur répliqué (ReplicaWorld, Replica). Deux répliques reçoivent les
 mêmes entrées datées : l'une une à une, en laissant passer du temps entre deux, l'autre toutes d'un
 coup ; mêmes publications, même mémoire. Une entrée différente : mémoire différente. Les délais
 n'échoient qu'avec l'heure de la réplique ; aléa amorcé ; une erreur n'arrête pas la réplique."
Eval [
  | src t0 script run r1 r2 r3 o1 o2 d1 d2 |
  VmWorld makeTemplate.
  src := 'Object subclass: RwModel [
  | count ticker |
  replicaInput: msg [
    | k |
    k := msg first.
    k = #add ifTrue: [count := (count ifNil: [0]) + (msg at: 2). ^Replica publish: {#count. count. Replica seq}].
    k = #now ifTrue: [^Replica publish: {#now. Replica now}].
    k = #random ifTrue: [^Replica publish: {#random. (1 to: 4) collect: [:i | Replica random between: 1 and: 1000]. (Replica random next * 1000) truncated}].
    k = #animate ifTrue: [ticker := [1 to: (msg at: 2) do: [:i | (Delay forMilliseconds: 100) wait. Replica publish: {#frame. i. Replica now // 1000}]] fork. ^Replica publish: #animating].
    k = #work ifTrue: [[| s | s := 0. 1 to: (msg at: 2) do: [:i | s := s + i printString size]. Replica publish: {#work. s}] fork. ^self].
    k = #garbage ifTrue: [(1 to: 20000) collect: [:i | i printString]. Smalltalk gc. ^Replica publish: #gc].
    k = #fail ifTrue: [^1 / 0].
    Replica publish: {#unknown. k}
  ]
]'.
  t0 := 1000000.
  script := {
    {t0. {#load. src}}. {t0. #(#model 'RwModel')}. {t0 + 10. #(#add 5)}. {t0 + 20. #(#now)}. {t0 + 30. #(#random)}.
    {t0 + 40. #(#animate 3)}. {t0 + 50. #(#work 30000)}. {t0 + 60. #(#add 2)}.
    {t0 + 50000. #tick}. {t0 + 150000. #tick}. {t0 + 160000. #(#garbage)}. {t0 + 170000. #(#fail)}.
    {t0 + 250000. #tick}. {t0 + 260000. #(#eval '3 + 4')}. {t0 + 400000. #tick}. {t0 + 410000. #(#now)}}.
  run := [:r :slow :change |
    script do: [:e |
      e last == #tick ifTrue: [r tick: e first] ifFalse: [r input: ((change notNil and: [e last = #(#add 2)]) ifTrue: [change] ifFalse: [e last]) at: e first].
      slow ifTrue: [(Delay forMilliseconds: 30) wait]]].
  r1 := ReplicaWorld at: t0 seed: 42.
  r2 := ReplicaWorld at: t0 seed: 42.
  r3 := ReplicaWorld at: t0 seed: 42.
  run value: r1 value: true value: nil.
  run value: r2 value: false value: nil.
  run value: r3 value: false value: #(#add 3).
  d1 := r1 digest. d2 := r2 digest.
  o1 := r1 outputs. o2 := r2 outputs.
  '--- publications de la première' displayNl.
  o1 do: [:x | x printNl].
  '--- les deux répliques' displayNl.
  {o1 = o2. d1 = d2. d1 = r3 digest. r1 state. r2 state} printNl.
  "l'heure ne vient que des entrées : chaque image attend le premier top après son échéance"
  ((o1 collect: [:x | (x isKindOf: Array) ifTrue: [x first] ifFalse: [x]]) asArray) printNl.
  '--- encore des entrées, même mémoire' displayNl.
  r1 input: #(#add 100) at: t0 + 500000. r2 input: #(#add 100) at: t0 + 500000.
  r1 tick: t0 + 600000. r2 tick: t0 + 600000.
  {r1 digest = r2 digest. r1 outputs = r2 outputs} printNl.
  "l'heure ne recule pas : une entrée datée d'avant garde l'heure courante"
  r1 input: #(#now) at: 5.
  (r1 nextOutputTimeoutMs: 5000) printNl.
  '--- aléa amorcé' displayNl.
  {(ReplicaRandom seed: 7) next = (ReplicaRandom seed: 7) next. (ReplicaRandom seed: 7) next = (ReplicaRandom seed: 8) next.
   ((1 to: 1000) collect: [:i | (ReplicaRandom seed: 3) between: 1 and: 6]) asSet size.
   [:g | ((1 to: 2000) collect: [:i | g between: 1 and: 6]) asSet size] value: (ReplicaRandom seed: 3)} printNl.
  '--- réplique scellée : heure murale de la réplique, aléa amorcé, hôte refusé' displayNl.
  {r1. r2} do: [:r | r eval: '{Fs wallClock. Crypto randomHex: 8}' at: t0 + 700000].
  ((r1 nextOutputTimeoutMs: 5000) = (r2 nextOutputTimeoutMs: 5000)) printNl.
  r1 eval: 'Fs wallClock' at: t0 + 700000.
  (r1 nextOutputTimeoutMs: 5000) printNl.
  #('Fs readFile: ''/etc/passwd''' 'Fs writeFile: ''/x'' contents: ''y''' 'Smalltalk getenv: ''HOME''' 'Fs cwd'
    '(Socket connectAddress: ''localhost:1'' options: '''') waitConnectedMs: 10') do: [:src |
      r1 eval: '[' , src , '. #permis] on: Error do: [:e | #refuse]' at: t0 + 700000.
      (r1 nextOutputTimeoutMs: 5000) printNl].
  r1 kill. r2 kill. r3 kill
]
