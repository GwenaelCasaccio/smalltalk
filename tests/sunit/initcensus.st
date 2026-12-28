"Le nil, étape 0 (#495) : recensement de l'initialisation des variables d'instance (InitCensus,
 st/kernel/84-typeszinit.st) ; une petite classe par catégorie et par forme de constructeur."

Object subclass: IcPoint [
  | x y |
  IcPoint class >> x: a y: b [ ^self new setX: a y: b ]
  setX: a y: b [ x := a. y := b ]
]
Object subclass: IcLazy [
  | cache count conn |
  IcLazy class >> new [ ^super new init ]
  init [ count := 0 ]
  cache [ ^cache ifNil: [cache := OrderedCollection new] ]
  open [ conn := 3 ]
]
Object subclass: IcTwo [
  | a b |
  IcTwo class >> a: v [ | o | o := self new. o setA: v. ^o ]
  IcTwo class >> both: v [ ^self new setA: v; setB: v; yourself ]
  setA: v [ a := v ]
  setB: v [ b := v ]
]
Object subclass: IcChain [
  | p q |
  IcChain class >> new [ ^self basicNew initialize ]
  initialize [ p := 1. self more ]
  more [ q := 2 ]
]
Object subclass: IcNone [
  | z w |
  z: v [ z := v ]
]
Object subclass: IcBase [
  | b1 |
  IcBase class >> new [ ^super new initBase ]
  initBase [ b1 := 0 ]
]
IcBase subclass: IcDerived [
  | d1 d2 |
  IcDerived class >> on: v [ ^self new setD: v ]
  IcDerived class >> empty [ ^self new ]
  initBase [ super initBase. d1 := 1 ]
  setD: v [ d2 := v ]
]
IcPoint subclass: IcOwn [
  | r |
  IcOwn class >> radius: v [ ^self basicNew setR: v ]
  setR: v [ r := v ]
]

TestCase subclass: InitCensusTest [
  census [ ^InitCensus classes: {IcPoint. IcLazy. IcTwo. IcChain. IcNone. IcBase. IcDerived. IcOwn} ]
  check: aName in: aClass is: aCategory [ (self expect: (self census categoryOf: aName in: aClass)) to equal: aCategory ]
  testConstructedByKeywordConstructor [
    self check: 'x' in: IcPoint is: #constructed.
    self check: 'y' in: IcPoint is: #constructed
  ]
  testLazyAndOptional [
    self check: 'count' in: IcLazy is: #constructed.
    self check: 'cache' in: IcLazy is: #lazy.
    self check: 'conn' in: IcLazy is: #optional
  ]
  testTemporaryAndCascade [
    self check: 'a' in: IcTwo is: #constructed.
    self check: 'b' in: IcTwo is: #partly
  ]
  testInitializationFollowsSelfSends [
    self check: 'p' in: IcChain is: #constructed.
    self check: 'q' in: IcChain is: #constructed
  ]
  testWithoutConstructor [
    | rows |
    self check: 'z' in: IcNone is: #optional.
    self check: 'w' in: IcNone is: #neverWritten.
    rows := self census rowsOf: IcNone.
    (self expect: (rows allSatisfy: [:r | r at: 4])) to beTrue
  ]
  testInheritedConstructorAndSuperChain [
    self check: 'b1' in: IcBase is: #constructed.
    self check: 'd1' in: IcDerived is: #constructed.
    self check: 'd2' in: IcDerived is: #partly
  ]
  testOwnConstructorsHideInherited [
    "IcPoint class>>x:y: ne compte pas pour IcOwn, qui a le sien"
    self check: 'r' in: IcOwn is: #constructed.
    (self expect: ((self census ownConstructorsOf: IcOwn) collect: [:e | (e at: 1) selector]) asArray) to equal: #(#radius:)
  ]
  testTotalsAndReport [
    | c t |
    c := self census.
    t := c totals.
    (self expect: (t at: #total)) to equal: 15.
    (self expect: (InitCensus categories inject: 0 into: [:s :k | s + (t at: k)])) to equal: 15.
    (self expect: (t at: #noConstructor)) to equal: 2.
    (self expect: c nilAfterConstruction size) to equal: (t at: #optional) + (t at: #partly).
    (self expect: (c report includesSubstring: 'total : 15 variables')) to beTrue
  ]
]
