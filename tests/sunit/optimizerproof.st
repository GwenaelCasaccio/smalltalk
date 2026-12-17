"Sites prouvés (épique #258, étape 5 ; OptProof dans st/kernel/85-optimizer.st) : la classe exacte du
 receveur sûre quels que soient les appelants (self dans une classe sans sous-classe, littéraux,
 temporaires qui ne tiennent qu'eux) : l'appelée est inlinée sans garde ni envoi de repli. Mêmes
 résultats ; moins d'instructions que la même méthode gardée ; une sous-classe nouvelle qui redéfinit
 l'appelée défait la version liée, une activation en cours garde son self."
Eval [ Optimizer profileSends ]
Object subclass: OpfLeaf [
  | x |
  setX: a [ x := a ]
  step: i [ | t | t := x + i. ^t ]
  run: n [ | s | s := 0. 1 to: n do: [:i | s := s + (self step: i)]. ^s ]
  "self rangé dans une temporaire : toujours prouvé ; un argument : jamais"
  viaTemp: n [ | s me | s := 0. me := self. 1 to: n do: [:i | s := s + (me step: i)]. ^s ]
  viaArg: o n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (o step: i)]. ^s ]
  "une temporaire écrite par un bloc : pas prouvée"
  viaBlock: n [ | s me | s := 0. me := self. #(1) do: [:e | me := e]. ^me ]
]
"même code, mais la classe a une sous-classe : self n'est pas d'une classe exacte, la garde reste"
Object subclass: OpfBase [
  | x |
  setX: a [ x := a ]
  step: i [ | t | t := x + i. ^t ]
  run: n [ | s | s := 0. 1 to: n do: [:i | s := s + (self step: i)]. ^s ]
]
OpfBase subclass: OpfBaseSub [ ]
"feuille dont on fera une sous-classe pendant le test"
Object subclass: OpfGrow [
  | x |
  setX: a [ x := a ]
  step: i [ | t | t := x + i. ^t ]
  hooked: n with: aBlock [ | s | s := 0. 1 to: n do: [:i | aBlock value: i. s := s + (self step: i)]. ^s ]
]

TestCase subclass: OptimizerProofTest [
  OptimizerProofTest class >> defaultTimeoutMs [ ^120000 ]
  "pc de l'envoi de sel dans m"
  pcOf: sel in: m [
    | r |
    r := StBytecodeReader on: m.
    r instructions do: [:i | (((i at: 2) = 15 or: [(i at: 2) = 28]) and: [(m literals at: (i at: 3) + 1) == sel]) ifTrue: [^i at: 1]].
    ^nil
  ]
  warm: m with: aBlock [
    | n |
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [aBlock value. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    5 timesRepeat: aBlock.
    Optimizer forget: m.
    ^Optimizer optimize: m
  ]
  instructionsOf: aBlock [
    | e c0 c1 |
    e := Lisp evaluate: '(instr-count)'. e := (Lisp evaluate: '(instr-count)') - e.
    Smalltalk gcAtOnce.
    c0 := Lisp evaluate: '(instr-count)'. aBlock value. c1 := Lisp evaluate: '(instr-count)'.
    ^c1 - c0 - e
  ]
  testProvenSites [
    | m |
    m := OpfLeaf >> #run:.
    (self expect: ((OptProof sitesOf: m) at: (self pcOf: #step: in: m) ifAbsent: [nil])) to equal: OpfLeaf.
    m := OpfLeaf >> #viaTemp:.
    (self expect: ((OptProof sitesOf: m) at: (self pcOf: #step: in: m) ifAbsent: [nil])) to equal: OpfLeaf.
    m := OpfLeaf >> #viaArg:n:.
    (self expect: ((OptProof sitesOf: m) includesKey: (self pcOf: #step: in: m))) to beFalse.
    m := OpfBase >> #run:.
    (self expect: ((OptProof sitesOf: m) includesKey: (self pcOf: #step: in: m))) to beFalse.
    "littéral : sa classe ; temporaire écrite par un bloc : rien (do: sur le littéral est prouvé)"
    m := OpfLeaf >> #viaBlock:.
    (self expect: ((OptProof sitesOf: m) at: (self pcOf: #do: in: m) ifAbsent: [nil])) to equal: Array
  ]
  "inliné sans garde : mêmes résultats, moins d'instructions que la même méthode gardée"
  testProvenSiteWithoutGuard [
    | leaf base before vl vb il ib |
    leaf := OpfLeaf new setX: 1; yourself.
    base := OpfBase new setX: 1; yourself.
    before := Optimizer stats at: #provenSites.
    vl := self warm: OpfLeaf >> #run: with: [leaf run: 3].
    vb := self warm: OpfBase >> #run: with: [base run: 3].
    (self expect: vl notNil) to beTrue.
    (self expect: vb notNil) to beTrue.
    (self expect: (Optimizer stats at: #provenSites) > before) to beTrue.
    (self expect: (leaf run: 10)) to equal: 65.
    (self expect: (base run: 10)) to equal: 65.
    (self expect: ((OpfBaseSub new setX: 1; yourself) run: 10)) to equal: 65.
    20 timesRepeat: [leaf run: 100. base run: 100].
    il := self instructionsOf: [leaf run: 1000].
    ib := self instructionsOf: [base run: 1000].
    (self expect: il < ib) to beTrue
  ]
  "une sous-classe qui redéfinit l'appelée, créée pendant une boucle : l'activation en cours garde
   son self (résultat de la feuille) ; la version liée est défaite ; la sous-classe voit sa méthode"
  testNewSubclassUndoesTheLink [
    | g v r |
    g := OpfGrow new setX: 1; yourself.
    v := self warm: OpfGrow >> #hooked:with: with: [g hooked: 3 with: [:i | nil]].
    (self expect: v notNil) to beTrue.
    r := g hooked: 10 with: [:i | i = 5 ifTrue: [Smalltalk loadSource: 'OpfGrow subclass: OpfGrowSub [ step: i [ ^1000 ] ]']].
    (self expect: r) to equal: 65.
    (self expect: (OpfGrow >> #hooked:with:) optimizedVersion) to beNil.
    (self expect: (((Smalltalk at: #OpfGrowSub) new setX: 1; yourself) hooked: 3 with: [:i | nil])) to equal: 3000.
    (self expect: (g hooked: 3 with: [:i | nil])) to equal: 9
  ]
]
