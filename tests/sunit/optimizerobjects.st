"Optimiseur rentable, étape 4 (épique #69 ; st/kernel/85-optimizer.st) : objets temporaires remplacés
 par des cases. Un basicNew inliné (classe exacte) que rien ne garde devient des cases de la méthode
 optimisée ; ses méthodes sont inlinées sans garde. S'il s'échappe (gardé, passé à un envoi qui reste,
 rendu), le site recommence sans remplacement. Une garde qui échoue à un site dont la suite garde un
 tel objet est un piège : désoptimisation à l'envoi, version déliée. La désoptimisation recrée l'objet,
 une seule fois même s'il paraît dans plusieurs cadres."
"profils des envois tenus pour les traductions qui suivent (sinon : seulement l'optimiseur actif)"
Eval [ Optimizer profileSends ]
Object subclass: OzoP [
  | x y |
  OzoP class >> x: ax y: ay [ ^self basicNew setX: ax y: ay ]
  setX: ax y: ay [ x := ax. y := ay ]
  x [ ^x ] y [ ^y ]
  x: ax [ x := ax ] y: ay [ y := ay ]
  sum [ ^x + y ]
  poke: aBlock [ aBlock value. ^self sum ]
  bump: aBlock [ aBlock value. x := x + 1 ]
]
OzoP subclass: OzoP2 [
  x [ ^x * 10 ]
]
Object subclass: OzoBench [
  | hook last count seen |
  hook: aBlock [ hook := aBlock. count := 0 ]
  tick [ count := count + 1. ^count ]
  pts: n [ | s | s := 0. 1 to: n do: [:i | s := s + (OzoP x: i y: 1) x]. ^s ]
  casc: n [ | s | s := 0. 1 to: n do: [:i | s := s + (OzoP new x: i; y: 2; yourself) y]. ^s ]
  keep: n [ 1 to: n do: [:i | last := OzoP x: i y: 0]. ^last x ]
  hand: n [ | s | s := 0. 1 to: n do: [:i | s := s + (hook value: (OzoP x: i y: 0))]. ^s ]
  poked: n [ | s | s := 0. 1 to: n do: [:i | s := s + ((OzoP x: i y: 1) poke: hook)]. ^s ]
  bumps: n [ | s | s := 0. 1 to: n do: [:i | s := s + ((OzoP x: i y: 0) bump: hook; bump: hook; x)]. ^s ]
  ivl: n [ | s | s := 0. 1 to: n do: [:i | (i to: i + 2) do: [:k | s := s + k]]. ^s ]
  ivlProbe: n [ | s | s := 0. 1 to: n do: [:i | (i to: i + 2) do: [:k | s := s + k. k = 2 ifTrue: [s := s + self probe]]]. ^s ]
  seen [ ^seen ]
  "thisContext : jamais inlinée ; désoptimise la chaîne, puis note le receveur du cadre de do: (au premier
   appel : celui qui désoptimise)"
  probe [
    | n c |
    n := Deoptimizer deoptimizeChainFrom: thisContext.
    c := thisContext sender.
    [c notNil and: [c method selector ~~ #do:]] whileTrue: [c := c sender].
    (seen isNil and: [c notNil]) ifTrue: [seen := c receiver].
    ^n * 1000
  ]
  make: aClass n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (aClass x: i y: 1) x]. ^s ]
]

TestCase subclass: OptimizerObjectsTest [
  OptimizerObjectsTest class >> defaultTimeoutMs [ ^120000 ]
  setUp [ OzoP compile: 'sum [ ^x + y ]'. OzoP compile: 'x [ ^x ]' ]
  tearDown [
    (OzoBench selectors) do: [:s | Optimizer mirror linkOptimized: nil for: OzoBench >> s dependencies: #()].
    OzoP compile: 'sum [ ^x + y ]'.
    OzoP compile: 'x [ ^x ]'
  ]
  "chauffe jusqu'à la traduction (saute le test si le JIT des méthodes est coupé), puis optimise"
  optimize: sel warm: aBlock [
    | m n |
    m := OzoBench >> sel.
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [aBlock value. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    5 timesRepeat: aBlock.
    Optimizer forget: m.
    ^Optimizer optimize: m
  ]
  "un objet remplacé par des cases : plus d'allocation dans la version (basicNew absent), un piège à la
   garde du site qui le crée"
  replaced: opt [ ^(opt literals includes: #basicNew) not and: [opt literals includes: #deoptimizeUncommon] ]
  testConstructorBecomesSlots [
    | b expected opt |
    b := OzoBench new.
    expected := b pts: 300.
    opt := self optimize: #pts: warm: [b pts: 5].
    (self expect: opt notNil) to beTrue.
    (self expect: (self replaced: opt)) to beTrue.
    (self expect: (b pts: 300)) to equal: expected
  ]
  "cascade (DUP de l'objet), new par Behavior>>new"
  testCascadeBecomesSlots [
    | b expected opt |
    b := OzoBench new.
    expected := b casc: 300.
    opt := self optimize: #casc: warm: [b casc: 5].
    (self expect: opt notNil) to beTrue.
    (self expect: (self replaced: opt)) to beTrue.
    (self expect: (b casc: 300)) to equal: expected
  ]
  "gardé dans une variable d'instance, passé à un envoi qui reste : l'allocation reste, le résultat aussi"
  testEscapingObjectsKeepTheirAllocation [
    | b opt seen |
    b := OzoBench new.
    opt := self optimize: #keep: warm: [b keep: 5].
    (self expect: opt notNil) to beTrue.
    (self expect: (opt literals includes: #basicNew)) to beTrue.
    (self expect: (b keep: 30)) to equal: 30.
    seen := OrderedCollection new.
    b hook: [:p | seen add: p. p x].
    opt := self optimize: #hand: warm: [b hand: 5].
    (self expect: opt notNil) to beTrue.
    seen := OrderedCollection new.
    (self expect: (b hand: 4)) to equal: 10.
    (self expect: (seen collect: [:p | p class]) asArray) to equal: {OzoP. OzoP. OzoP. OzoP}.
    (self expect: (seen collect: [:p | p x]) asArray) to equal: #(1 2 3 4)
  ]
  "un envoi qui reste (hook) dans une appelée dont self est remplacé par des cases redéfinit une méthode
   inlinée : la version se désoptimise, l'objet est recréé avec ses variables (receveur du cadre de
   poke:), la suite voit la nouvelle méthode"
  testDeoptimizationRecreatesTheObject [
    | b opt before |
    b := OzoBench new.
    b hook: [nil].
    opt := self optimize: #poked: warm: [b poked: 5].
    (self expect: opt notNil) to beTrue.
    (self expect: (self replaced: opt)) to beTrue.
    (self expect: (b poked: 10)) to equal: 65.
    before := (Lisp globalNamed: 'opt-deopts') value.
    b hook: [b tick = 5 ifTrue: [OzoP compile: 'sum [ ^(x * 10) + y ]']].
    "tours 1 à 4 : x + 1 ; 5 à 10 : 10 x + 1"
    (self expect: (b poked: 10)) to equal: (2 + 3 + 4 + 5) + (51 + 61 + 71 + 81 + 91 + 101).
    (self expect: (OzoBench >> #poked:) optimizedVersion) to beNil.
    (self expect: ((Lisp globalNamed: 'opt-deopts') value) > before) to beTrue
  ]
  "l'objet de la cascade est à la fois sur la pile de la méthode et receveur de bump: : recréé une seule
   fois, les deux bump: changent le même objet"
  testObjectRecreatedOnceForSeveralFrames [
    | b opt |
    b := OzoBench new.
    b hook: [nil].
    opt := self optimize: #bumps: warm: [b bumps: 5].
    (self expect: opt notNil) to beTrue.
    (self expect: (self replaced: opt)) to beTrue.
    (self expect: (b bumps: 10)) to equal: 75.
    "premier bump: du tour 5 : x redéfini (même code), la version est défaite"
    b hook: [b tick = 9 ifTrue: [OzoP compile: 'x [ ^x ]']].
    (self expect: (b bumps: 10)) to equal: 75.
    (self expect: (OzoBench >> #bumps:) optimizedVersion) to beNil
  ]
  "Interval de (a to: b) do: (classe lue dans une globale, sous une garde : inlinée sans profil)"
  testIntervalBecomesSlots [
    | b expected opt |
    b := OzoBench new.
    expected := b ivl: 50.
    opt := self optimize: #ivl: warm: [b ivl: 5].
    (self expect: opt notNil) to beTrue.
    (self expect: (self replaced: opt)) to beTrue.
    (self expect: (opt literals includes: #from:to:by:)) to beFalse.
    (self expect: (b ivl: 50)) to equal: expected
  ]
  "désoptimisation par le parcours de la pile pendant que l'Interval est des cases : le cadre de do:
   reprend avec un Interval recréé égal (1 to: 3, au premier probe), la boucle continue"
  testDeoptimizationRecreatesTheInterval [
    | b opt n |
    b := OzoBench new.
    opt := self optimize: #ivlProbe: warm: [b ivlProbe: 1].
    (self expect: opt notNil) to beTrue.
    (self expect: (self replaced: opt)) to beTrue.
    n := b ivlProbe: 3.
    "tour 1 : 1 2 3, k = 2 ; tours 2 et 3 : 2 3 4, 3 4 5 (k = 2 au tour 2) ; une désoptimisation au plus par probe"
    (self expect: n \\ 1000) to equal: (6 + 9 + 12).
    (self expect: n // 1000 >= 1) to beTrue.
    (self expect: b seen class) to equal: Interval.
    (self expect: b seen asArray) to equal: #(1 2 3)
  ]
  "garde du site qui crée l'objet : une autre classe fait désoptimiser à l'envoi et délie la version"
  testGuardFailureDeoptimizesAndUnlinks [
    | b opt |
    b := OzoBench new.
    opt := self optimize: #make:n: warm: [b make: OzoP n: 5].
    (self expect: opt notNil) to beTrue.
    (self expect: (self replaced: opt)) to beTrue.
    (self expect: (b make: OzoP n: 10)) to equal: 55.
    (self expect: (b make: OzoP2 n: 10)) to equal: 550.
    (self expect: (OzoBench >> #make:n:) optimizedVersion) to beNil.
    (self expect: (b make: OzoP n: 10)) to equal: 55
  ]
]
