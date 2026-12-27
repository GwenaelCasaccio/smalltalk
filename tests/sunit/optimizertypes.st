"Typage, épique #214, étape 8 : les types comme points de départ de l'optimiseur adaptatif
 (TypeSpeculation, Optimizer typeHints:). Un site d'une branche froide pendant la chauffe n'est pas
 dans le profil : sans types il reste un envoi (ici la méthode n'a même rien à inliner : refusée) ;
 avec la base de faits, il est inliné derrière ses gardes de classe. Mêmes résultats que
 l'originale, une garde qui ne passe pas retombe sur l'envoi, 55 % d'instructions en moins quand
 la branche chauffe (une appelée qui a un cadre ; un retour rapide inliné derrière deux gardes
 coûte plus que son envoi : 380 851 -> 441 944)"
Eval [ Optimizer profileSends ]
Object subclass: OtPoint [
  | x |
  "pas un retour rapide : un envoi qui coûte un cadre"
  x [ | t | t := x. ^t + 0 ]
  setX: a [ x := a ]
]
Object subclass: OtOther [
  x [ | t | t := 100. ^t + 0 ]
]
Object subclass: OtBench [
  cold: p flag: f n: n [ | s | s := 0. 1 to: n do: [:i | s := s + i. f ifTrue: [s := s + p x]]. ^s ]
]
"seul envoyeur de cold:flag:n: (monde clos des faits) : la suite passe par lui"
Object subclass: OtDriver [
  | bench point |
  setUp [ bench := OtBench new. point := OtPoint new. point setX: 2 ]
  hot: f n: n [ ^bench cold: point flag: f n: n ]
  other: n [ ^bench cold: OtOther new flag: true n: n ]
]

"retours rapides (épique #258, étape 4) : un site typé vers eux n'est pas proposé"
Object subclass: OtQuickA [ | x | qx [ ^x ] setX: a [ x := a ] ]
Object subclass: OtQuickB [ qx [ ^7 ] ]
Object subclass: OtQuickBench [
  qcold: p flag: f n: n [ | s | s := 0. 1 to: n do: [:i | s := s + i. f ifTrue: [s := s + p qx]]. ^s ]
]
Object subclass: OtQuickDriver [
  | bench point |
  setUp [ bench := OtQuickBench new. point := OtQuickA new. point setX: 2 ]
  hot: f n: n [ ^bench qcold: point flag: f n: n ]
  other: n [ ^bench qcold: OtQuickB new flag: true n: n ]
]

"épique #413, étape 6 : make, trop grande pour être inlinée, rend un OtMPoint (sans sous-classe) ;
 les faits le prouvent, le site x de use: n'a pas besoin de garde"
Object subclass: OtMPoint [ | x | x [ ^x ] setX: a [ x := a ] ]
Object subclass: OtMaker [
  make [ | p | p := OtMPoint new. p setX: 1. p setX: 2. p setX: 3. p setX: 4. p setX: 5. p setX: 6. p setX: 4. ^p ]
  use: n [ | s | s := 0. 1 to: n do: [:i | s := s + self make x]. ^s ]
]

TestCase subclass: OptimizerTypesTest [
  | d |
  OptimizerTypesTest class >> defaultTimeoutMs [ ^120000 ]
  setUp [ d := OtDriver new. d setUp ]
  "la méthode, sans son sélecteur en littéral (un symbole littéral ouvre le sélecteur pour les faits :
   perform: possible)"
  cold [ ^OtBench >> 'cold:flag:n:' asSymbol ]
  tearDown [
    TypeSpeculation uninstall.
    Optimizer mirror linkOptimized: nil for: self cold dependencies: #().
    Optimizer mirror linkOptimized: nil for: self use dependencies: #().
    OtMPoint compile: 'x [ ^x ]'
  ]
  use [ ^OtMaker >> 'use:' asSymbol ]
  "gardes de classe d'objets (TEST_CLASS, 29) ; les gardes d'entier (TEST_CLASS SmallInteger : l'IR abaissée
   garde un opérande d'INT_ARITH qui n'est pas un entier prouvé) n'en sont pas"
  guardsIn: opt [ ^((StBytecodeReader on: opt) instructions select: [:i | (i at: 2) = 29 and: [(opt literals at: (i at: 3) + 1) ~~ SmallInteger]]) size ]
  "un type prouvé par les faits remplace la garde ; la version dépend de toute installation d'une
   méthode (#'*facts*') : désoptimisation exacte quand le fait est démenti, et des faits périmés ne
   prouvent plus rien (la garde revient)"
  testFactProvenSiteDropsItsGuard [
    | m mk opt n |
    mk := OtMaker new.
    m := self use.
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [mk use: 3. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    5 timesRepeat: [mk use: 3].
    TypeSpeculation install: ((TypeFacts on: {OtMPoint. OtMaker}) run; yourself).
    (self expect: TypeSpeculation isFresh) to beTrue.
    Optimizer mirror linkOptimized: nil for: m dependencies: #().
    Optimizer forget: m.
    opt := Optimizer optimize: m.
    (self expect: opt notNil) to beTrue.
    (self expect: (self guardsIn: opt)) to equal: 0.
    (self expect: (mk use: 10)) to equal: 40.
    OtMPoint compile: 'x [ ^x * 100 ]'.
    (self expect: m optimizedVersion) to beNil.
    (self expect: TypeSpeculation isFresh) to beFalse.
    (self expect: (mk use: 10)) to equal: 4000.
    Optimizer forget: m.
    opt := Optimizer optimize: m.
    (self expect: opt notNil) to beTrue.
    (self expect: (self guardsIn: opt)) to equal: 1.
    (self expect: (mk use: 10)) to equal: 4000
  ]
  instructionsOf: aBlock [
    | e c0 c1 |
    "coût de la mesure, pris au troisième tour : au premier, les méthodes du chemin peuvent être
     traduites (au seuil 1), et une traduction compte ses instructions"
    3 timesRepeat: [e := Lisp call: 'instr-count'. e := (Lisp call: 'instr-count') - e].
    Smalltalk gcAtOnce.
    c0 := Lisp call: 'instr-count'. aBlock value. c1 := Lisp call: 'instr-count'.
    ^c1 - c0 - e
  ]
  warmed [
    | m n |
    m := self cold.
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [d hot: false n: 3. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    5 timesRepeat: [d hot: false n: 3].
    ^m
  ]
  facts [
    | f |
    f := TypeFacts on: {OtPoint. OtOther. OtBench. OtDriver}.
    f run.
    ^f
  ]
  testClassesOfTypes [
    | s |
    s := TypeSpeculation on: self facts.
    (self expect: (s classesOf: (TypeParser parse: 'OtPoint'))) to equal: {OtPoint}.
    (self expect: (s classesOf: (TypeParser parse: 'OtPoint | nil'))) to equal: {OtPoint}.
    (self expect: (s classesOf: (TypeParser parse: 'Boolean'))) to equal: {True. False}.
    (self expect: (s classesOf: TyType any) isNil) to beTrue.
    (self expect: (s classesOf: (TypeParser parse: 'Object')) isNil) to beTrue.
    (self expect: ((s sitesOf: self cold) values includes: {OtOther. OtPoint})) to beTrue
  ]
  testQuickSiteNotProposed [
    | q m n f |
    q := OtQuickDriver new. q setUp.
    m := OtQuickBench >> 'qcold:flag:n:' asSymbol.
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [q hot: false n: 3. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    5 timesRepeat: [q hot: false n: 3].
    Optimizer forget: m.
    f := TypeFacts on: {OtQuickA. OtQuickB. OtQuickBench. OtQuickDriver}.
    f run.
    "les faits voient bien les deux classes au site"
    (self expect: ((TypeSpeculation on: f) sitesOf: m) values notEmpty) to beTrue.
    TypeSpeculation install: f.
    (self expect: (Optimizer versionOf: m) isNil) to beTrue.
    (self expect: (q hot: true n: 10)) to equal: 75
  ]
  testColdSiteInlinedFromTypes [
    | m v before after |
    m := self warmed.
    Optimizer forget: m.
    (self expect: (Optimizer versionOf: m) isNil) to beTrue.
    TypeSpeculation install: self facts.
    v := Optimizer versionOf: m.
    (self expect: v isNil) to beFalse.
    (self expect: (((Deoptimizer mapOf: v) instVarAt: 4) collect: [:sc | sc at: 1]) asArray) to equal: {m. OtOther >> #x. OtPoint >> #x}.
    "la branche chauffe : l'originale (traduite), puis la version optimisée, chacune après 20 tours"
    20 timesRepeat: [d hot: true n: 1000].
    before := self instructionsOf: [d hot: true n: 1000].
    Optimizer forget: m.
    (self expect: (Optimizer optimize: m) isNil) to beFalse.
    (self expect: (d hot: true n: 1000)) to equal: 502500.
    (self expect: (d hot: false n: 1000)) to equal: 500500.
    (self expect: (d other: 10)) to equal: 1055.
    "p, argument jamais réaffecté, n'a vu qu'OtPoint dans la boucle : une garde d'entrée (épique #413,
     étape 4). OtOther la fait échouer : la version est déliée, l'activation finie dans l'originale ;
     la suivante a les deux classes au profil, une garde par classe au site"
    (self expect: m optimizedVersion isNil) to beTrue.
    Optimizer forget: m.
    (self expect: (Optimizer optimize: m) isNil) to beFalse.
    (self expect: (d other: 10)) to equal: 1055.
    (self expect: m optimizedVersion isNil) to beFalse.
    20 timesRepeat: [d hot: true n: 1000].
    after := self instructionsOf: [d hot: true n: 1000].
    "mesuré : 1 095 038 -> 494 075 instructions (le site froid inliné d'après les types) ; depuis les
     envois et primitives plus légers du code traduit (2026-12-19), 902 219 -> 473 140, et sous
     ST_JIT_THRESHOLD=1 705 969 -> 473 868 : un tiers de moins, le seuil est à un quart"
    (self expect: after * 4 < (before * 3)) to beTrue
  ]
]
