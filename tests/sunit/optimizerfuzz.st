"Optimiseur adaptatif, étape 7 (épique du JIT adaptatif) : fuzz. Des méthodes tirées au hasard (graine
 fixe : itérateurs et leurs blocs, boucles de compteurs, at: aux index limites, arithmétique aux
 bornes de SmallInteger, retours depuis un bloc, variables d'instance d'un autre objet) sont
 appelées sur des entrées aux bornes (collections vides, SmallInteger maxVal et minVal, nil…) ;
 chaque résultat (valeur, ou classe de l'erreur) doit être le même avant et après optimisation."
"profils des envois tenus pour les traductions qui suivent (sinon : seulement l'optimiseur actif)"
Eval [ Optimizer profileSends ]
Object subclass: OptfAcc [
  | total count |
  init [ total := 0. count := 0 ]
  add: e [ total := total + e. count := count + 1 ]
  total [ ^total ]
  count [ ^count ]
]
Object subclass: OptfSubject [ ]

TestCase subclass: OptimizerFuzzTest [
  | seed |
  OptimizerFuzzTest class >> defaultTimeoutMs [ ^600000 ]
  tearDown [
    OptfSubject selectors do: [:s |
      Optimizer mirror linkOptimized: nil for: OptfSubject >> s dependencies: #().
      OptfSubject removeSelector: s]
  ]
  "générateur congruentiel (reste dans les SmallIntegers)"
  next: n [
    seed := (seed * 1103515245 + 12345) \\ 2147483648.
    ^(seed // 65536) \\ n + 1
  ]
  pick: anArray [ ^anArray at: (self next: anArray size) ]
  literal [ ^self pick: #('0' '1' '-1' '7' 'SmallInteger maxVal' 'SmallInteger minVal' '3') ]
  arith [ ^self pick: #('+' '-' '*' '//' '\\' 'max:') ]
  compare [ ^self pick: #('<' '<=' '>' '=' '~=') ]
  index [ ^self pick: #('0' '1' 'c size' 'c size + 1' '2') ]
  "source de la méthode n"
  methodSource: n [
    | k sel |
    sel := 'm', n printString, ': c'.
    k := self next: 12.
    k = 1 ifTrue: [^sel, ' [ | s | s := ', self literal, '. c do: [:e | s := s ', self arith, ' e]. ^s ]'].
    k = 2 ifTrue: [^sel, ' [ ^c inject: ', self literal, ' into: [:a :e | a ', self arith, ' e] ]'].
    k = 3 ifTrue: [^sel, ' [ ^(c collect: [:e | e ', self arith, ' ', self literal, ']) asArray ]'].
    k = 4 ifTrue: [^sel, ' [ ^(c select: [:e | e ', self compare, ' ', self literal, ']) size ]'].
    k = 5 ifTrue: [^sel, ' [ ^c detect: [:e | e ', self compare, ' ', self literal, '] ifNone: [#none] ]'].
    k = 6 ifTrue: [^sel, ' [ c do: [:e | (e ', self compare, ' ', self literal, ') ifTrue: [^e]]. ^#absent ]'].
    k = 7 ifTrue: [^sel, ' [ | s | s := 0. 1 to: c size do: [:i | s := s ', self arith, ' (c at: i)]. ^s ]'].
    k = 8 ifTrue: [^sel, ' [ ^c at: ', self index, ' ]'].
    k = 9 ifTrue: [^sel, ' [ | p | p := OptfAcc new init; yourself. c do: [:e | p add: e]. ^p total ', self arith, ' p count ]'].
    k = 10 ifTrue: [^sel, ' [ | s | s := 0. c keysAndValuesDo: [:i :e | s := s + (i ', self arith, ' e)]. ^s ]'].
    k = 11 ifTrue: [^sel, ' [ | s | s := 0. 1 to: 5 do: [:i | s := s + (c ', self arith, ' i)]. ^s ]'].
    ^sel, ' [ | s i | s := 0. i := 1. [i <= c size] whileTrue: [s := s ', self arith, ' (c at: i). i := i + 1]. ^s ]'
  ]
  inputs [
    ^{#(). #(1 2 3). {SmallInteger maxVal. 1}. {SmallInteger minVal. -1}. (OrderedCollection new add: 4; add: 0; yourself).
      (1 to: 0). (3 to: 6). 'ab'. SmallInteger maxVal. SmallInteger minVal. 0. -1. nil}
  ]
  outcome: sel on: x [
    ^[(OptfSubject new perform: sel with: x) printString] on: Error do: [:e | 'E:', e class name]
  ]
  outcomes: sel [ ^self inputs collect: [:x | self outcome: sel on: x] ]
  testRandomMethodsKeepTheirResults [
    | sels optimized |
    seed := 20261213.
    sels := (1 to: 36) collect: [:n | | src |
      src := self methodSource: n.
      OptfSubject compile: src.
      ('m', n printString, ':') asSymbol].
    optimized := 0.
    sels do: [:sel | | m before after tries opt |
      m := OptfSubject >> sel.
      before := self outcomes: sel.
      tries := 0.
      [m sendProfile isNil and: [tries < 2000]] whileTrue: [self outcomes: sel. tries := tries + 1].
      m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes au seuil par défaut : fuzz trop long'].
      3 timesRepeat: [self outcomes: sel].
      Optimizer forget: m.
      opt := Optimizer optimize: m.
      opt isNil ifFalse: [optimized := optimized + 1].
      after := self outcomes: sel.
      (self expect: after) to equal: before.
      (self expect: (self outcomes: sel)) to equal: before].
    (self expect: optimized) to beAtLeast: 12
  ]
]
