"Optimiseur adaptatif, étape 6 (épique du JIT adaptatif ; st/kernel/85-optimizer.st) : itérateurs
 inlinés avec leurs blocs (do:, inject:into:, select:, collect:, detect:ifNone:, keysAndValuesDo:),
 retours non locaux, blocs qui s'échappent (site abandonné), variable partagée de to:do:, et
 désoptimisation au milieu d'un bloc inliné (cadres des itérateurs, des blocs et leurs fermetures
 recréés) : par le retour d'un envoi, par le parcours de la pile."
"profils des envois tenus pour les traductions qui suivent (sinon : seulement l'optimiseur actif)"
Eval [ Optimizer profileSends ]
Object subclass: OptbKeeper [
  | kept |
  do: aBlock [ kept := aBlock. ^aBlock value: 1 ]
  kept [ ^kept ]
]
Object subclass: OptbOther [ ]
Object subclass: OptbBench [
  | items arr hook log |
  setUp [ items := OrderedCollection new. 1 to: 10 do: [:i | items add: i]. arr := items asArray. log := OrderedCollection new ]
  hook: aBlock [ hook := aBlock ]
  log [ ^log ]
  resetLog [ log := OrderedCollection new ]
  sumDo [ | s | s := 0. items do: [:e | s := s + e]. ^s ]
  sumInject [ ^items inject: 0 into: [:a :e | a + e] ]
  odds [ ^(items select: [:e | e odd]) asArray ]
  doubles [ ^arr collect: [:e | e * 2] ]
  firstAbove: k [ ^items detect: [:e | e > k] ifNone: [#none] ]
  kv [ | s | s := 0. arr keysAndValuesDo: [:k :e | s := s + (k * e)]. ^s ]
  earlyReturn: k [ items do: [:e | e = k ifTrue: [^e * 100]]. ^#absent ]
  temps [ | s | s := 0. arr do: [:e | | t | t isNil ifFalse: [s := s + 1000]. t := e * e. s := s + t]. ^s ]
  shared [ | bs | bs := OrderedCollection new. 1 to: 3 do: [:i | bs add: [i]]. ^(bs collect: [:b | b value]) asArray ]
  escapes [ | saved | saved := OrderedCollection new. items do: [:e | saved add: [e * 3]]. ^saved ]
  keeper: k [ | s | s := 0. k do: [:e | s := s + e]. ^s ]
  hooked [ | s | s := 0. items do: [:e | hook value: e. s := s + e]. ^s ]
  hookedInject [ ^items inject: 0 into: [:a :e | hook value: e. a + (e * e)] ]
  hookedDetect [ ^items detect: [:e | hook value: e. e > 7] ifNone: [0] ]
  hookedSelect [ ^(items select: [:e | hook value: e. e even]) asArray ]
  probed [ | s | s := 0. items do: [:e | s := s + e. e = 5 ifTrue: [s := s + self probe]]. ^s ]
  probedInject [ ^items inject: 0 into: [:a :e | e = 6 ifTrue: [a + self probe] ifFalse: [a + e]] ]
  "thisContext : jamais inlinée ; note les méthodes des appelants après la désoptimisation"
  probe [
    | n c |
    n := Deoptimizer deoptimizeChainFrom: thisContext.
    c := thisContext sender.
    4 timesRepeat: [c isNil ifFalse: [log add: c method selector. c := c sender]].
    ^n * 1000
  ]
]

TestCase subclass: OptimizerBlocksTest [
  OptimizerBlocksTest class >> defaultTimeoutMs [ ^120000 ]
  tearDown [
    (OptbBench selectors) do: [:s | Optimizer mirror linkOptimized: nil for: OptbBench >> s dependencies: #()].
    (OptbOther selectors) do: [:s | OptbOther removeSelector: s]
  ]
  bench [ ^OptbBench new setUp; yourself ]
  "chauffe jusqu'à la traduction (saute le test si le JIT des méthodes est coupé), puis optimise"
  optimize: sel warm: aBlock [
    | m n |
    m := OptbBench >> sel.
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [aBlock value. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    5 timesRepeat: aBlock.
    Optimizer forget: m.
    ^Optimizer optimize: m
  ]
  "un bloc a été inliné : un point de la carte (après un envoi de son corps) a un cadre de bloc"
  "blocs inlinés : un point de reprise dans un bloc inliné (un cadre avec outer), dans la carte ou parmi
   les littéraux (points des gardes de l'IR abaissée : un bloc sans envoi, dont l'arithmétique est
   INT_ARITH, n'a plus de point dans la carte)"
  inlinesBlocks: opt [
    ^((Deoptimizer mapOf: opt) points , (opt literals select: [:l | l isKindOf: DeoptPoint]))
      anySatisfy: [:p | p frames anySatisfy: [:f | f outer notNil]]
  ]
  check: sel [
    | b expected opt |
    b := self bench.
    expected := b perform: sel.
    opt := self optimize: sel warm: [b perform: sel].
    (self expect: opt notNil) to beTrue.
    (self expect: (self inlinesBlocks: opt)) to beTrue.
    (self expect: (b perform: sel)) to equal: expected.
    (self expect: (b perform: sel)) to equal: expected
  ]
  testDo [ self check: #sumDo ]
  "étape 8 : le profileur attribue le temps d'un itérateur inliné à sa méthode (table de la carte),
   et le débogueur voit les méthodes d'origine (cadres désoptimisés)"
  testProfilerSeesInlinedIterators [
    | b opt r f |
    b := self bench.
    opt := self optimize: #sumDo warm: [b sumDo].
    (self expect: opt notNil) to beTrue.
    r := Profiler spyOn: [3000 timesRepeat: [b sumDo]] period: 997 counts: false.
    f := r data functions detect: [:x | (x name endsWith: '>>do:') and: [(x selfTotal at: 1) > 0]] ifNone: [nil].
    (self expect: f notNil) to beTrue
  ]
  testDebuggerFramesAreDeoptimized [
    | b opt frames |
    b := self bench.
    b hook: [:e | e].
    opt := self optimize: #hooked warm: [b hooked].
    (self expect: opt notNil) to beTrue.
    b hook: [:e | e = 5 ifTrue: [frames := (Debugger basicNew framesFrom: thisContext) collect: [:c | c method]]].
    b hooked.
    (self expect: (frames anySatisfy: [:m | m == (OptbBench >> #hooked)])) to beTrue.
    (self expect: (frames anySatisfy: [:m | m == opt])) to beFalse
  ]
  testInjectInto [ self check: #sumInject ]
  testSelect [ self check: #odds ]
  testCollect [ self check: #doubles ]
  testKeysAndValuesDo [ self check: #kv ]
  "les temporaires d'un bloc inliné repartent de nil à chaque tour"
  testBlockTemporariesAreFreshEachTime [ self check: #temps ]
  testDetectIfNone [
    | b opt |
    b := self bench.
    opt := self optimize: #firstAbove: warm: [b firstAbove: 3. b firstAbove: 20].
    (self expect: opt notNil) to beTrue.
    (self expect: (self inlinesBlocks: opt)) to beTrue.
    (self expect: (b firstAbove: 3)) to equal: 4.
    (self expect: (b firstAbove: 9)) to equal: 10.
    (self expect: (b firstAbove: 10)) to equal: #none
  ]
  "un ^ dans un bloc inliné rend de la méthode, depuis le milieu de la boucle de l'itérateur"
  testNonLocalReturn [
    | b opt |
    b := self bench.
    opt := self optimize: #earlyReturn: warm: [b earlyReturn: 4. b earlyReturn: 11].
    (self expect: opt notNil) to beTrue.
    (self expect: (b earlyReturn: 7)) to equal: 700.
    (self expect: (b earlyReturn: 1)) to equal: 100.
    (self expect: (b earlyReturn: 42)) to equal: #absent
  ]
  "to:do: inliné par le compilateur : tous les blocs partagent la variable, comme dans l'originale"
  testToDoSharedVariable [
    | b expected |
    b := self bench.
    expected := b shared.
    self optimize: #shared warm: [b shared].
    (self expect: b shared) to equal: expected
  ]
  "un bloc créé dans un bloc inliné et gardé : le site n'est pas inliné, les fermetures restent justes"
  testEscapingBlockKeepsTheSend [
    | b expected opt |
    b := self bench.
    expected := (b escapes collect: [:x | x value]) asArray.
    opt := self optimize: #escapes warm: [b escapes].
    opt isNil ifFalse: [(self expect: (self inlinesBlocks: opt)) to beFalse].
    (self expect: (b escapes collect: [:x | x value]) asArray) to equal: expected
  ]
  "l'itérateur garde le bloc : refusé, et le bloc gardé reste une vraie fermeture"
  testIteratorThatKeepsTheBlock [
    | b k opt |
    b := self bench. k := OptbKeeper new.
    opt := self optimize: #keeper: warm: [b keeper: k].
    opt isNil ifFalse: [(self expect: (self inlinesBlocks: opt)) to beFalse].
    (self expect: (b keeper: k)) to equal: 1.
    (self expect: (k kept value: 5)) to equal: 6
  ]
  "désoptimisation au retour d'un envoi du bloc inliné : l'itérateur et le bloc reprennent (avec une
   fermeture recréée) et finissent la boucle"
  deoptFrom: sel [
    | b expected |
    b := self bench.
    b hook: [:e | nil].
    expected := b perform: sel.
    (self expect: (self optimize: sel warm: [b perform: sel]) notNil) to beTrue.
    b hook: [:e | e = 4 ifTrue: [OptbOther compile: 'do: x [ ^x ]']].
    (self expect: (b perform: sel)) to equal: expected.
    (self expect: (OptbBench >> sel) optimizedVersion) to beNil.
    b hook: [:e | nil].
    (self expect: (b perform: sel)) to equal: expected
  ]
  testDeoptimizationInsideDo [ self deoptFrom: #hooked ]
  testDeoptimizationInsideInjectInto [ self deoptFrom: #hookedInject ]
  testDeoptimizationInsideDetect [ self deoptFrom: #hookedDetect ]
  testDeoptimizationInsideSelect [ self deoptFrom: #hookedSelect ]
  "parcours de la pile depuis un bloc inliné : les appelants redeviennent le bloc, l'itérateur et la
   méthode"
  testStackWalkInsideBlock [
    | b expected |
    b := self bench.
    expected := b probed.
    (self expect: (self optimize: #probed warm: [b probed]) notNil) to beTrue.
    b resetLog.
    (self expect: b probed) to equal: expected + 1000.
    (self expect: (b log copyFrom: 1 to: 3) asArray) to equal: {nil. #do:. #probed}
  ]
  testStackWalkInsideNestedIterators [
    | b expected |
    b := self bench.
    expected := b probedInject.
    (self expect: (self optimize: #probedInject warm: [b probedInject]) notNil) to beTrue.
    b resetLog.
    (self expect: b probedInject) to equal: expected + 1000.
    (self expect: (b log copyFrom: 1 to: 4) asArray) to equal: {nil. nil. #do:. #inject:into:}
  ]
]
