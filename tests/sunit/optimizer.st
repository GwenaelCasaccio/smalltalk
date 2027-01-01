"Optimiseur adaptatif (épique du JIT adaptatif, étape 5 ; st/kernel/85-optimizer.st). Les méthodes
 sont chauffées sous le JIT des méthodes au seuil 1 (profil des envois), puis optimisées et liées par
 Optimizer optimize: ; mêmes résultats que l'originale, gardes qui retombent sur l'envoi normal,
 invalidation par une redéfinition pendant une boucle (piège au retour des envois, contrôles aux sauts
 arrière), refus, déclenchement par la file du runtime. Les blocs inlinés : optimizerblocks.st."
"profils des envois tenus pour les traductions qui suivent (sinon : seulement l'optimiseur actif)"
Eval [ Optimizer profileSends ]
Object subclass: OptzPoint [
  | x y |
  x [ ^x ] y [ ^y ]
  x: ax [ x := ax ]
  setX: ax y: ay [ x := ax. y := ay ]
  dot: p [ ^(x * p x) + (y * p y) ]
  norm1 [ | t | t := x abs. t := t + y abs. ^t ]
  bump [ x := x + 1 ]
  size [ ^2 ]
  poke: aBlock with: i [ aBlock value: i. ^y ]
  "inlining sur plusieurs niveaux (épique #69, étape 5) : envois à self sans bloc, site d'une appelée
   guidé par son propre profil, trois niveaux jusqu'à un envoi qui reste"
  norm2 [ ^self x abs + self y abs ]
  dist: q [ ^(x - q x) abs + (y - q y) abs ]
  deep: b [ ^(self deeper: b) + 0 ]
  deeper: b [ b tick. ^x ]
]
OptzPoint subclass: OptzPoint3 [
  | z |
  x [ ^x * 10 ]
  setZ: az [ z := az ]
]
Object subclass: OptzOther [
  x [ ^-1 ]
  size [ ^7 ]
]
Object subclass: OptzFourth [
  x [ ^1000 ]
]
Object subclass: OptzFifth [
  x [ ^5 ]
]
Object subclass: OptzBench [
  | hook stop budget count |
  hook: aBlock [ hook := aBlock ]
  stop: aBoolean [ stop := aBoolean ]
  budget: n [ budget := n. stop := false ]
  loop: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (p dot: p) + p x]. ^s ]
  "la même, pour un seul test (les profils restent d'un test à l'autre)"
  invariant: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (p dot: p) + p x]. ^s ]
  entryGuarded: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (p dot: p) + p x]. ^s ]
  "garde sur une valeur (étape 5) : TypedArray>>at:put:, spécialisée par la valeur de kind"
  fillChars: t n: n [ 1 to: n do: [:i | t at: i put: $b]. ^t ]
  mixed: t n: n [ 1 to: n do: [:i | t at: i put: (i = 5 ifTrue: [300] ifFalse: [$c])]. ^t ]
  poly: c [ | s | s := 0. 1 to: c size do: [:i | s := s + (c at: i) x]. ^s ]
  sizes: c [ | s | s := 0. 1 to: c size do: [:i | s := s + (c at: i) size]. ^s ]
  norms: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + p norm1]. ^s ]
  bumps: p n: n [ 1 to: n do: [:i | p bump]. ^p x ]
  chain: p [ ^(p x: 5) x ]
  hooked: p n: n [ | s | s := 0. 1 to: n do: [:i | hook value: i. s := s + p x]. ^s ]
  spin: p [ | s | s := 0. [stop] whileFalse: [s := s + p x. budget := budget - 1. budget = 0 ifTrue: [stop := true]]. ^s ]
  "thisContext : jamais inlinée (une activation arrêtée dans un envoi d'un corps inliné n'a pas encore
   de point dans la carte)"
  probe [ ^Deoptimizer deoptimizeChainFrom: thisContext ]
  body: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (p poke: hook with: i) + p x]. ^s ]
  walked: p [ | r | r := p x. r := r + self probe. ^r + p x ]
  doubling: p n: n [ | i | i := 1. 1 to: n do: [:k | i := i + i. p x]. ^i ]
  "produits de champs : entiers attendus par le profil (site jamais passé par le chemin lent) ou non"
  areas: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (p x * p y)]. ^s ]
  mixedAreas: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (p x * p y)]. ^s ]
  floatAreas: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (p x * p y)]. ^s ]
  "seul site du profil : printString, mégamorphe (size et at: passent par leur chemin rapide)"
  mega: c [ | s | 1 to: c size do: [:i | s := (c at: i) printString]. ^s ]
  tick [ count := count + 1. hook value: count ]
  norms2: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + p norm2]. ^s ]
  dists: p to: q n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (p dist: q)]. ^s ]
  deeps: p n: n [ | s | s := 0. count := 0. 1 to: n do: [:i | s := s + (p deep: self)]. ^s ]
]

"corps par classe de self (épique #413, étape 3) : total, héritée, envoie itemAt: à self dans sa boucle"
Object subclass: OptzBase [
  | items |
  setItems: a [ items := a ]
  total [ | s | s := 0. 1 to: self count do: [:i | s := s + (self itemAt: i)]. ^s ]
]
OptzBase subclass: OptzA [ count [ ^items size ] itemAt: i [ ^items at: i ] ]
OptzBase subclass: OptzB [ count [ ^items size ] itemAt: i [ ^(items at: i) * 2 ] ]
OptzBase subclass: OptzC [ count [ ^items size - 1 ] itemAt: i [ ^(items at: i) + 1 ] ]
OptzBase subclass: OptzD [ count [ ^2 ] itemAt: i [ ^100 ] ]
OptzA subclass: OptzSuper [ total [ ^super total + 1000 ] ]

TestCase subclass: OptimizerTest [
  | saved |
  OptimizerTest class >> defaultTimeoutMs [ ^120000 ]
  setUp [
    saved := OrderedCollection new.
    OptzPoint compile: 'x [ ^x ]'.
    OptzPoint3 compile: 'x [ ^x * 10 ]'
  ]
  tearDown [
    (OptzBench selectors) do: [:s | Optimizer mirror linkOptimized: nil for: OptzBench >> s dependencies: #()].
    OptzPoint compile: 'x [ ^x ]'.
    OptzPoint3 compile: 'x [ ^x * 10 ]'
  ]
  pt: ax y: ay [ ^OptzPoint new setX: ax y: ay; yourself ]
  "chauffe jusqu'à la traduction par le JIT des méthodes (saute le test s'il est coupé), remplit le
   profil, puis optimise et lie ; rend la version optimisée"
  optimize: sel warm: aBlock [
    | m n |
    m := OptzBench >> sel.
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [aBlock value. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    5 timesRepeat: aBlock.
    Optimizer forget: m.
    ^Optimizer optimize: m
  ]
  "instructions de la VM d'un bloc (le compteur lui-même déduit)"
  instructionsOf: aBlock [
    | e c0 c1 |
    e := Lisp call: 'instr-count'. e := (Lisp call: 'instr-count') - e.
    "collecte finie avant : un marquage incrémental en cours (laissé par les tests d'avant) ferait compter
     ses pas dans la mesure (ST_GC_STEP=200 : refus mesuré à 2,5 millions au lieu de 0,24)"
    Smalltalk gcAtOnce.
    c0 := Lisp call: 'instr-count'. aBlock value. c1 := Lisp call: 'instr-count'.
    ^c1 - c0 - e
  ]
  "méthodes inlinées dans opt (portées de sa carte) et nombre de portées de la plus longue chaîne"
  inlinedIn: opt [ ^((Deoptimizer mapOf: opt) instVarAt: 4) collect: [:sc | sc at: 1] ]
  scopeDepthOf: opt [
    | scs |
    scs := (Deoptimizer mapOf: opt) instVarAt: 4.
    ^(1 to: scs size) inject: 0 into: [:m :k | | d j |
      d := 1. j := k.
      [((scs at: j) at: 2) >= 0] whileTrue: [j := ((scs at: j) at: 2) + 1. d := d + 1].
      m max: d]
  ]
  "appelée traduite (son profil guide l'inlining sur plusieurs niveaux) : au seuil par défaut du JIT,
   une appelée d'une boucle est moins activée que la méthode qui la contient"
  heat: aMethod with: aBlock [
    | n |
    n := 0.
    [aMethod sendProfile isNil and: [n < 30000]] whileTrue: [aBlock value. n := n + 1].
    5 timesRepeat: aBlock
  ]
  warm: sel with: aBlock [
    | m n |
    m := OptzBench >> sel.
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [aBlock value. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    5 timesRepeat: aBlock.
    ^m
  ]
  "cliquets du coût de l'optimiseur (épique #69, étape 1) : une version de loop:n: (dot: et x inlinés)
   coûtait 11,2 millions d'instructions au seuil par défaut du JIT (7 au seuil 1), 17 avant l'étape ;
   un refus sans site à une ou deux classes, 0,2 million (0,7 avant : lecteur de bytecodes et analyse
   des sites). Étape 5 : 11,7 et 0,24 millions, les mêmes sous les variantes du GC (collecte finie avant
   la mesure). Épique #413 (étapes 3 à 6 : corps par classe, gardes d'entrée, garde sur une valeur,
   types) : 11,8 millions au seuil par défaut, 8,8 au seuil 1, mais 15,4 sous une jeune génération de
   64 Ko (les collectes mineures pendant la construction comptent) : limite à 16 millions"
  "raisons comptées (épique #413, étape 0) : site inliné, site mégamorphe"
  testReasonsAreCounted [
    | b p c m |
    b := OptzBench new. p := self pt: 3 y: 4.
    Optimizer resetReasons.
    (self optimize: #loop:n: warm: [b loop: p n: 5]) isNil ifTrue: [^self fail: 'loop:n: non optimisée'].
    (self expect: ((Optimizer reasons detect: [:a | a key == #inlined] ifNone: [nil]) ifNil: [0] ifNotNil: [:a | a value])) to beAtLeast: 1.
    c := {1. 'a'. #b. 2.5. nil. $c. 3/4. Object new}.
    m := self warm: #mega: with: [b mega: c].
    Optimizer forget: m.
    Optimizer optimize: m.
    (self expect: (Optimizer reasons anySatisfy: [:a | a key == #megamorphic])) to beTrue.
    Optimizer resetReasons.
    (self expect: Optimizer reasons) to beEmpty
  ]
  testOptimizationCostRatchet [
    | b p m v |
    b := OptzBench new. p := self pt: 3 y: 4.
    m := self warm: #loop:n: with: [b loop: p n: 5].
    Optimizer versionOf: m.
    (self expect: (self instructionsOf: [v := Optimizer versionOf: m])) to beAtMost: 16000000.
    (self expect: v notNil) to beTrue
  ]
  "épique #413, étape 7 : le code de l'optimiseur est interprété (ses traductions coûtaient bien plus
   que ce qu'il fait) ; un refus mesuré à 431 000 instructions au lieu d'environ 240 000"
  testRefusalWithoutSiteIsCheap [
    | b c m v |
    b := OptzBench new. c := {1. 'a'. #b. 2.5. nil. true. $c. 3 / 4}.
    m := self warm: #mega: with: [b mega: c].
    ((m sendProfile collect: [:s | s at: 3]) includes: true) ifFalse: [^self skip: 'profil sans site mégamorphe'].
    Optimizer versionOf: m.
    (self expect: (self instructionsOf: [v := Optimizer versionOf: m])) to beAtMost: 500000.
    (self expect: v) to beNil
  ]
  testMonomorphicSitesAreInlined [
    | b p expected opt |
    b := OptzBench new. p := self pt: 3 y: 4.
    expected := b loop: p n: 500.
    opt := self optimize: #loop:n: warm: [b loop: p n: 5].
    (self expect: opt notNil) to beTrue.
    (self expect: (OptzBench >> #loop:n:) optimizedVersion) to beIdenticalTo: opt.
    (self expect: (b loop: p n: 500)) to equal: expected.
    (self expect: (opt literals includes: OptzPoint)) to beTrue
  ]
  "deux classes au site : deux gardes ; une troisième classe après coup : l'envoi normal"
  testPolymorphicSitesAndGuardFallback [
    | b c expected opt |
    b := OptzBench new.
    c := {self pt: 1 y: 2. OptzPoint3 new setX: 2 y: 3; yourself. self pt: 4 y: 0}.
    expected := b poly: c.
    opt := self optimize: #poly: warm: [b poly: c].
    (self expect: opt notNil) to beTrue.
    (self expect: (b poly: c)) to equal: expected.
    (self expect: (b poly: c , {OptzOther new})) to equal: expected - 1
  ]
  "quatre classes au site : quatre gardes ; une cinquième après coup : l'envoi normal"
  testFourClassSites [
    | b c expected opt |
    b := OptzBench new.
    c := {self pt: 1 y: 2. OptzPoint3 new setX: 2 y: 3; yourself. OptzOther new. OptzFourth new}.
    expected := b poly: c.
    opt := self optimize: #poly: warm: [b poly: c].
    (self expect: opt notNil) to beTrue.
    (self expect: ({OptzPoint. OptzPoint3. OptzOther. OptzFourth} allSatisfy: [:k | opt literals includes: k])) to beTrue.
    (self expect: (b poly: c)) to equal: expected.
    (self expect: (b poly: c , {OptzFifth new})) to equal: expected + 5
  ]
  "envois à self d'une appelée (classe exacte : sans garde), et site d'une appelée guidé par le profil
   de sa traduction : deux niveaux"
  testNestedInliningOfSelfSendsAndProfiledSites [
    | b p q opt |
    b := OptzBench new. p := self pt: -3 y: 4. q := self pt: 1 y: 1.
    opt := self optimize: #norms2:n: warm: [b norms2: p n: 3].
    (self expect: opt notNil) to beTrue.
    (self expect: ((self inlinedIn: opt) includes: OptzPoint >> #x)) to beTrue.
    (self expect: (self scopeDepthOf: opt)) to beAtLeast: 3.
    (self expect: (b norms2: p n: 10)) to equal: 70.
    "redéfinition : la version est défaite, la suite voit la nouvelle"
    OptzPoint compile: 'x [ ^x + 100 ]'.
    (self expect: (b norms2: p n: 10)) to equal: 1010.
    OptzPoint compile: 'x [ ^x ]'.
    self heat: OptzPoint >> #dist: with: [p dist: q].
    opt := self optimize: #dists:to:n: warm: [b dists: p to: q n: 3].
    (self expect: opt notNil) to beTrue.
    (self expect: (self scopeDepthOf: opt)) to beAtLeast: 3.
    (self expect: (b dists: p to: q n: 10)) to equal: 70.
    "une autre classe à l'argument : la garde de l'appelée inlinée retombe sur l'envoi"
    (self expect: (b dists: p to: (OptzPoint3 new setX: 1 y: 1; yourself) n: 10)) to equal: 160
  ]
  "un envoi qui reste à trois niveaux d'inlining (deep: → deeper: → tick → value:) redéfinit une
   méthode inlinée active : au retour, la version défaite se désoptimise en cinq cadres (deeps:n:,
   deep:, deeper:, tick)"
  testDeoptimizationThroughSeveralInlinedLevels [
    | b p opt before |
    b := OptzBench new. p := self pt: 2 y: 0.
    b hook: [:i | nil].
    self heat: OptzPoint >> #deeper: with: [b deeps: p n: 1. p deeper: b].
    opt := self optimize: #deeps:n: warm: [b deeps: p n: 3].
    (self expect: opt notNil) to beTrue.
    (self expect: (self scopeDepthOf: opt)) to beAtLeast: 4.
    (self expect: (b deeps: p n: 10)) to equal: 20.
    before := (Lisp globalNamed: 'opt-deopts') value.
    b hook: [:i | i = 5 ifTrue: [OptzPoint compile: 'deeper: b [ b tick. ^x + 100 ]']].
    "le tour 5 finit l'ancien deeper: (activation en cours, cadre recréé par la désoptimisation) : la
     nouvelle méthode répond à partir du tour 6"
    (self expect: (b deeps: p n: 10)) to equal: (5 * 2) + (5 * 102).
    (self expect: (OptzBench >> #deeps:n:) optimizedVersion) to beNil.
    (self expect: ((Lisp globalNamed: 'opt-deopts') value) > before) to beTrue.
    OptzPoint compile: 'deeper: b [ b tick. ^x ]'
  ]
  "SEND_SPECIAL (size) vers des méthodes du programme"
  testSpecialSendsAreInlined [
    | b c expected |
    b := OptzBench new.
    c := {self pt: 1 y: 2. OptzOther new}.
    expected := b sizes: c.
    (self expect: (self optimize: #sizes: warm: [b sizes: c]) notNil) to beTrue.
    (self expect: (b sizes: c)) to equal: expected
  ]
  "temporaires de l'appelée remis à nil à chaque tour, écriture des variables d'instance"
  testCalleeTempsAndInstanceVariableWrites [
    | b p q |
    b := OptzBench new. p := self pt: -3 y: 4. q := self pt: 0 y: 0.
    (self expect: (self optimize: #norms:n: warm: [b norms: p n: 3]) notNil) to beTrue.
    (self expect: (b norms: p n: 10)) to equal: 70.
    (self expect: (self optimize: #bumps:n: warm: [b bumps: (self pt: 0 y: 0) n: 3]) notNil) to beTrue.
    (self expect: (b bumps: q n: 1000)) to equal: 1000.
    (self expect: (self optimize: #chain: warm: [b chain: (self pt: 0 y: 0)]) notNil) to beTrue.
    (self expect: (b chain: q)) to equal: 5
  ]
  "un envoi qui reste (hook) redéfinit l'appelée au milieu de la boucle : la suite voit la nouvelle"
  testRedefinitionDuringALoopIsSeenAfterTheSend [
    | b p before |
    b := OptzBench new. p := self pt: 2 y: 0.
    b hook: [:i | nil].
    (self expect: (self optimize: #hooked:n: warm: [b hooked: p n: 3]) notNil) to beTrue.
    before := (Lisp globalNamed: 'opt-deopts') value.
    b hook: [:i | i = 5 ifTrue: [OptzPoint compile: 'x [ ^x + 100 ]']].
    (self expect: (b hooked: p n: 10)) to equal: (4 * 2) + (6 * 102).
    (self expect: (OptzBench >> #hooked:n:) optimizedVersion) to beNil.
    (self expect: ((Lisp globalNamed: 'opt-deopts') value) > before) to beTrue
  ]
  "la redéfinition vient d'un envoi du corps inliné (poke:with:) : au retour, la version défaite se
   désoptimise en deux cadres (l'originale et poke:with:), et la suite voit la nouvelle méthode"
  "gardes de classe (TEST_CLASS) de la version"
  "gardes de classe d'objets (TEST_CLASS, 29) ; les gardes d'entier (TEST_CLASS SmallInteger : l'IR abaissée
   garde un opérande d'INT_ARITH qui n'est pas un entier prouvé) n'en sont pas"
  guardsIn: opt [ ^((StBytecodeReader on: opt) instructions select: [:i | (i at: 2) = 29 and: [(opt literals at: (i at: 3) + 1) ~~ SmallInteger]]) size ]
  "garde d'entrée (épique #413, étape 4) : p, argument jamais réaffecté, receveur de deux sites de la
   boucle qui n'ont vu qu'OptzPoint, est gardé une fois en tête de la version ; dans le corps inliné
   de dot:, son argument (p encore) n'est plus gardé non plus (quatre gardes par tour avant)"
  testLoopInvariantReceiverIsGuardedOnceAtEntry [
    | b p opt |
    b := OptzBench new. p := self pt: 3 y: 4.
    opt := self optimize: #invariant:n: warm: [b invariant: p n: 5].
    (self expect: opt notNil) to beTrue.
    (self expect: (self guardsIn: opt)) to equal: 1.
    (self expect: (self shapeOf: opt)) to equal: #('gardes d''entrée :  p OptzPoint').
    (self expect: (b invariant: p n: 10)) to equal: 280.
    (self expect: (OptzBench >> #invariant:n:) optimizedVersion notNil) to beTrue
  ]
  "la garde d'entrée échoue (sous-classe qui redéfinit x) : la version est déliée et l'activation
   reprend l'originale au début ; même résultat qu'elle"
  testEntryGuardFailureFinishesInTheOriginal [
    | b p q before |
    b := OptzBench new. p := self pt: 3 y: 4.
    (self expect: (self optimize: #entryGuarded:n: warm: [b entryGuarded: p n: 5]) notNil) to beTrue.
    before := (Lisp globalNamed: 'opt-deopts') value.
    q := OptzPoint3 new setX: 3 y: 4; yourself.
    (self expect: (b entryGuarded: q n: 10)) to equal: 10 * ((3 * 30) + (4 * 4) + 30).
    (self expect: (OptzBench >> #entryGuarded:n:) optimizedVersion) to beNil.
    (self expect: ((Lisp globalNamed: 'opt-deopts') value) > before) to beTrue.
    (self expect: (b entryGuarded: p n: 10)) to equal: 280
  ]
  "trois classes au profil des envois à self de la boucle : un corps par classe (sans garde dans la
   boucle) et le corps ordinaire ; une classe hors du profil et un envoi à super (recherche depuis
   OptzA, receveur OptzSuper) passent par le corps ordinaire, même résultat"
  testCustomBodiesPerReceiverClass [
    | xs m opt |
    xs := {OptzA. OptzB. OptzC} collect: [:k | k new setItems: (1 to: 10) asArray].
    m := OptzBase >> #total.
    self heat: m with: [xs do: [:x | x total]].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    Optimizer mirror linkOptimized: nil for: m dependencies: #().
    Optimizer forget: m.
    Optimizer resetReasons.
    opt := Optimizer optimize: m.
    (self expect: opt notNil) to beTrue.
    (self expect: (Optimizer reasons detect: [:a | a key == #customBody] ifNone: [nil -> 0]) value) to equal: 3.
    (self expect: ((self shapeOf: opt) includes: 'corps par classe de self :  OptzA OptzB OptzC')) to beTrue.
    (self expect: (xs collect: [:x | x total])) to equal: #(55 110 54).
    (self expect: (OptzD new setItems: #()) total) to equal: 200.
    (self expect: (OptzSuper new setItems: (1 to: 10) asArray) total) to equal: 1055.
    (self expect: m optimizedVersion notNil) to beTrue.
    Optimizer mirror linkOptimized: nil for: m dependencies: #()
  ]
  "ce que l'outil « Optimiseur » dit de la version (épique #413, étape 8)"
  shapeOf: opt [ ^(Optimizer events detect: [:e | e version == opt] ifNone: [^#()]) shape ]
  chars: n [ ^Array ofType: 'Character' withAll: (String new: n withAll: $a) ]
  "garde sur une valeur (épique #413, étape 5) : at:put: d'un TypedArray, trop grande pour l'inlining
   ordinaire, est inlinée une fois par valeur de kind qu'elle teste, sous une garde sur cette valeur ;
   dans chaque copie, les tests de kind sont pliés"
  testValueGuardSpecializesTheRepresentation [
    | b spec opt t |
    b := OptzBench new.
    spec := Optimizer new valueSpecOf: TypedArray >> #at:put:.
    (self expect: spec notNil) to beTrue.
    (self expect: (spec at: 2) asSortedCollection asArray) to equal: #(#general #string).
    opt := self optimize: #fillChars:n: warm: [b fillChars: (self chars: 4) n: 4].
    (self expect: opt notNil) to beTrue.
    (self expect: (opt literals includes: #string)) to beTrue.
    (self expect: ((self shapeOf: opt) anySatisfy: [:t | t startsWith: 'gardes sur une valeur'])) to beTrue.
    t := b fillChars: (self chars: 6) n: 6.
    (self expect: t asArray) to equal: (String new: 6 withAll: $b) asArray.
    (self expect: t storageKind) to equal: #string
  ]
  "bascule de représentation pendant la boucle optimisée : au cinquième tour, 300 ne tient pas dans
   une String ; la copie #string appelle generalize, les tours suivants passent la garde #general"
  testRepresentationSwitchDuringAnOptimizedLoop [
    | b t |
    b := OptzBench new.
    (self expect: (self optimize: #mixed:n: warm: [b mixed: (self chars: 4) n: 4]) notNil) to beTrue.
    t := b mixed: (self chars: 8) n: 8.
    (self expect: t storageKind) to equal: #general.
    (self expect: t asArray) to equal: {$c. $c. $c. $c. 300. $c. $c. $c}.
    (self expect: (OptzBench >> #mixed:n:) optimizedVersion notNil) to beTrue
  ]
  testRedefinitionFromAnInlinedBodyIsSeenAfterItsSend [
    | b p opt |
    b := OptzBench new. p := self pt: 2 y: 1.
    b hook: [:i | nil].
    opt := self optimize: #body:n: warm: [b body: p n: 3].
    (self expect: opt notNil) to beTrue.
    "poke:with: inliné : son envoi de value: a un point à deux cadres"
    (self expect: ((Deoptimizer mapOf: opt) points anySatisfy: [:pt | pt frames size >= 2])) to beTrue.
    b hook: [:i | i = 5 ifTrue: [OptzPoint compile: 'x [ ^x + 100 ]']].
    (self expect: (b body: p n: 10)) to equal: (4 * 3) + (6 * 103).
    (self expect: (OptzBench >> #body:n:) optimizedVersion) to beNil
  ]
  "compteurs entiers (étape 7) : INT_ARITH, dont le repli exact donne les grands entiers au-delà de
   SmallInteger maxVal"
  testIntegerArithmeticFallsBackToLargeIntegers [
    | b p opt |
    b := OptzBench new. p := self pt: 1 y: 2.
    opt := self optimize: #doubling:n: warm: [b doubling: p n: 5].
    (self expect: opt notNil) to beTrue.
    "INT_ARITH : 33 ; une version abaissée par l'IR (épique #437) en fait un envoi, SEND_ARITH : 26"
    (self expect: ((StBytecodeReader on: opt) instructions anySatisfy: [:i |
      (i at: 2) = 33 or: [(i at: 2) = 26 and: [(Deoptimizer mapOf: opt) ssaMethod notNil]]])) to beTrue.
    (self expect: (b doubling: p n: 10)) to equal: 1024.
    (self expect: (b doubling: p n: 70)) to equal: (2 raisedTo: 70).
    (self expect: (b doubling: p n: 62)) to equal: (2 raisedTo: 62).
    (self expect: (b doubling: p n: 0)) to equal: 1
  ]
  "profil des sites arithmétiques : un SEND_ARITH dont le site n'a jamais pris son chemin lent (deux
   SmallInteger, sans débordement) devient INT_ARITH, * compris ; un site qui a vu un flottant reste un
   envoi ; le repli d'INT_ARITH donne les grands entiers"
  testQuietArithmeticSitesBecomeIntArith [
    | b p q opt ssa f |
    b := OptzBench new. p := self pt: 3 y: 4. f := self pt: 1.5 y: 2.
    opt := self optimize: #areas:n: warm: [b areas: p n: 5].
    (self expect: opt notNil) to beTrue.
    (self expect: (self multipliesIntegers: opt)) to beTrue.
    (self expect: (b areas: p n: 10)) to equal: 120.
    q := self pt: SmallInteger maxVal y: 4.
    (self expect: (b areas: q n: 3)) to equal: SmallInteger maxVal * 12.
    (self expect: (b areas: f n: 2)) to equal: 6.0.
    opt := self optimize: #mixedAreas:n: warm: [b mixedAreas: p n: 5. b mixedAreas: f n: 5].
    (self expect: opt notNil) to beTrue.
    (self expect: (self multipliesIntegers: opt)) to beFalse.
    (self expect: (b mixedAreas: f n: 2)) to equal: 6.0
  ]
  "a site that sees only floats takes the float fast path of SEND_ARITH (epic #654), yet its profile
   notes SmallFloat64: it is not quiet, so the version keeps the send (no INT_ARITH)"
  testFloatOnlyArithmeticSitesAreNotQuiet [
    | b f opt |
    b := OptzBench new. f := self pt: 1.5 y: 2.
    opt := self optimize: #floatAreas:n: warm: [b floatAreas: f n: 5].
    (self expect: opt notNil) to beTrue.
    (self expect: (self multipliesIntegers: opt)) to beFalse.
    (self expect: (b floatAreas: f n: 2)) to equal: 6.0.
    (self expect: (b floatAreas: (self pt: 3 y: 4) n: 2)) to equal: 24
  ]
  "un produit entier dans la version : imul dans son IR, sinon INT_ARITH de * (33, opération 8)"
  multipliesIntegers: opt [
    | ssa |
    ssa := (Deoptimizer mapOf: opt) ssaMethod.
    ssa notNil ifTrue: [^ssa disassembly includesSubstring: 'imul'].
    ^(StBytecodeReader on: opt) instructions anySatisfy: [:i | (i at: 2) = 33 and: [(i at: 4) = 8]]
  ]
  "une redéfinition par un autre processus pendant une boucle sans envoi restant (sauf l'arithmétique) :
   la boucle passe au nouveau code"
  testRedefinitionByAnotherProcessIsSeenInTheLoop [
    | b p done result n |
    b := OptzBench new. p := self pt: 1 y: 0.
    (self expect: (self optimize: #spin: warm: [b budget: 3. b spin: p]) notNil) to beTrue.
    b budget: -1.
    done := Semaphore new.
    [result := b spin: p. done signal] forkAt: Processor activePriority - 1.
    (Delay forMilliseconds: 2) wait.
    OptzPoint compile: 'x [ y := #seen. ^0 ]'.
    "attend que la boucle ait repris (le rythme dépend des variantes)"
    n := 0.
    [p y == #seen or: [n > 500]] whileFalse: [(Delay forMilliseconds: 1) wait. n := n + 1].
    b stop: true.
    done wait.
    (self expect: result > 0) to beTrue.
    (self expect: p y) to equal: #seen.
    (self expect: (OptzBench >> #spin:) optimizedVersion) to beNil
  ]
  "activation optimisée arrêtée dans un envoi : désoptimisée par le parcours de la pile (carte)"
  testOptimizedActivationIsDeoptimizedByTheStackWalk [
    | b p opt |
    b := OptzBench new. p := self pt: 3 y: 0.
    opt := self optimize: #walked: warm: [b walked: p].
    (self expect: opt notNil) to beTrue.
    "probe : une activation désoptimisée (la version de walked:), puis la fin dans l'originale"
    (self expect: (b walked: p)) to equal: 7
  ]
  "étape 8 : rapport (Smalltalk optimizer), réoptimisations bornées par méthode"
  testReportListsOptimizedMethods [
    | b opt r |
    b := OptzBench new.
    opt := self optimize: #loop:n: warm: [b loop: (self pt: 3 y: 4) n: 5].
    (self expect: opt notNil) to beTrue.
    r := Smalltalk optimizer.
    (self expect: (r methods includes: OptzBench >> #loop:n:)) to beTrue.
    (self expect: r live >= 1 & (r linksMade >= 1)) to beTrue.
    (self expect: (r printString includesSubstring: 'OptzBench>>loop:n:')) to beTrue.
    Optimizer mirror linkOptimized: nil for: OptzBench >> #loop:n: dependencies: #().
    r := Smalltalk optimizer.
    (self expect: (r methods includes: OptzBench >> #loop:n:)) to beFalse.
    (self expect: r invalidations >= 1) to beTrue
  ]
  testReoptimizationIsBounded [
    | b m opt n k expected |
    b := OptzBench new.
    expected := b loop: (self pt: 3 y: 4) n: 500.
    opt := self optimize: #loop:n: warm: [b loop: (self pt: 3 y: 4) n: 5].
    (self expect: opt notNil) to beTrue.
    m := OptzBench >> #loop:n:.
    "chaque tour : lien défait (invalidation), activations de l'originale jusqu'à un profil, réoptimisation"
    n := 1.
    [n <= 10 and: [
      Optimizer mirror linkOptimized: nil for: m dependencies: #().
      k := 0.
      [m sendProfile isNil and: [k < 30000]] whileTrue: [b loop: (self pt: 3 y: 4) n: 5. k := k + 1].
      5 timesRepeat: [b loop: (self pt: 3 y: 4) n: 5].
      (Optimizer optimize: m) notNil]] whileTrue: [n := n + 1].
    (self expect: n) to equal: Optimizer maxOptimizations.
    (self expect: (Optimizer isExhausted: m)) to beTrue.
    "la version liée reste juste"
    (self expect: (b loop: (self pt: 3 y: 4) n: 500)) to equal: expected
  ]
  testRefusals [
    (self expect: (Optimizer versionOf: SmallInteger >> #+)) to beNil.
    (self expect: (Optimizer versionOf: Optimizer class >> #optimize:)) to beNil.
    "aucun site profilé : rien à gagner"
    (self expect: (Optimizer versionOf: OptzBench >> #probe)) to beNil
  ]
  "file du runtime : la méthode chaude est optimisée par le processus de l'optimiseur
   (seuil 25 et non 1 : au seuil 1, toute méthode exécutée une fois entre dans la file, et l'optimiseur,
   en priorité 7, affame le test pendant des dizaines de secondes virtuelles, plus encore sous
   ST_GC_VERIFY ; norms2:n: est appelée jusqu'à ce que sa version arrive, au plus 20 000 fois)"
  "budget (#475) : un travail de priorité 7 plus long que BurstMicros s'arrête par moments ; un processus
   de priorité 4 avance pendant ses pauses, pas pendant un travail plus court"
  testBudgetLetsLowerPrioritiesRun [
    <timeout: 60000>
    Processor timeSlice: 0.
    (self expect: (self lowPriorityStepsDuring: 12 itemsOf: 3) > 0) to beTrue.
    (self expect: (self lowPriorityStepsDuring: 3 itemsOf: 2) = 0) to beTrue
  ]
  "pas d'un processus de priorité 4 pendant que Optimizer budgeted:do: fait, à la priorité 7, n travaux
   de ms millisecondes (horloge des Delay)"
  lowPriorityStepsDuring: n itemsOf: ms [
    | steps items done counter |
    steps := 0.
    items := (1 to: n) asOrderedCollection.
    done := Semaphore new.
    counter := [[true] whileTrue: [steps := steps + 1. Processor yield]] newProcess.
    counter priority: 4; resume.
    [[Optimizer budgeted: [items isEmpty ifTrue: [nil] ifFalse: [items removeFirst]]
        do: [:k | | t | t := Delay clock + (ms * 1000). [Delay clock < t] whileTrue]]
      ensure: [done signal]] forkAt: 7.
    done wait.
    counter terminate.
    ^steps
  ]
  testRuntimeQueueTriggersTheOptimizer [
    | b p wasRunning k |
    wasRunning := Optimizer isRunning.
    wasRunning ifFalse: [Optimizer startFromRuntime: 25].
    [b := OptzBench new. p := self pt: 1 y: 1.
     self optimize: #norms:n: warm: [b norms: p n: 2].
     Optimizer mirror linkOptimized: nil for: OptzBench >> #norms:n: dependencies: #().
     "la traduction déjà vue par l'échantillonnage n'y revient pas : une méthode neuve"
     OptzBench compile: 'norms2: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + p norm1]. ^s ]'.
     k := 0.
     [(OptzBench >> #norms2:n:) optimizedVersion isNil and: [k < 20000]] whileTrue: [
       b norms2: p n: 2.
       k := k + 1.
       k \\ 100 = 0 ifTrue: [(Delay forMilliseconds: 1) wait]].
     (self expect: (OptzBench >> #norms2:n:) optimizedVersion notNil) to beTrue.
     (self expect: (Optimizer stats at: #optimized) > 0) to beTrue]
      ensure: [wasRunning ifFalse: [Optimizer stop]. OptzBench removeSelector: #norms2:n:]
  ]
]
