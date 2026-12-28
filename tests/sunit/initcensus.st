"Le nil, étapes 0 et 1 (#495, #496) : recensement de l'initialisation des variables d'instance (InitCensus,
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

Object subclass: IcWith [
  | items |
  IcWith class >> withAll: c [ <args: #('Array')> ^self new setItems: c ]
  IcWith class >> with: e [ ^self withAll: {e} ]
  IcWith class >> make [ <constructor> ^IcWith basicNew setItems: #() ]
  IcWith class >> sizeOf: c [ ^(self withAll: c) size ]
  IcWith class >> other [ ^42 ]
  setItems: c [ items := c ]
  size [ ^items size ]
]
Object subclass: IcWithUser [
  first [ ^(IcWith with: 3) zork ]
  second: aClass [ <args: #('IcWith class')> ^(aClass withAll: #()) zork ]
  third [ ^(IcWith sizeOf: #()) zork ]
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
  "--- étape 1 : constructeurs reconnus et typés"
  method: s of: aClass [ ^aClass class compiledMethodAt: s ]
  testConstructorForms [
    | c |
    c := self census.
    #(#withAll: #with: #make #sizeOf:) do: [:s | (self expect: (c isConstructor: (self method: s of: IcWith) for: IcWith)) to beTrue].
    (self expect: (c isConstructor: (self method: #other of: IcWith) for: IcWith)) to beFalse.
    "with: appelle le constructeur withAll: : elle en reprend les entrées"
    (self expect: (c entriesOf: (self method: #with: of: IcWith) for: IcWith visiting: IdentitySet new) asArray) to equal: #(#setItems:)
  ]
  testConstructorResult [
    | c |
    c := self census.
    #(#withAll: #with: #make) do: [:s | (self expect: (c returnsInstance: (self method: s of: IcWith) for: IcWith)) to beTrue].
    "sizeOf: rend le résultat d'un message à l'objet construit, pas l'objet"
    (self expect: (c returnsInstance: (self method: #sizeOf: of: IcWith) for: IcWith)) to beFalse.
    (self expect: (c returnsInstance: (self method: #x:y: of: IcPoint) for: IcPoint)) to beTrue
  ]
  testConstructorResultIsTyped [
    <timeout: 120000>
    | ps |
    ps := (TypeChecker checkClass: IcWithUser) collect: [:p | p message].
    (self expect: (ps select: [:m | m = 'IcWith ne comprend pas #zork']) size) to equal: 2.
    (self expect: (ps anySatisfy: [:m | m = 'Integer ne comprend pas #zork'])) to beFalse
  ]
  testArgumentFlowAndTypes [
    <timeout: 120000>
    | c flow types |
    c := self census.
    flow := (c argumentFlowOf: IcPoint) collect: [:f | {f at: 1. (f at: 2) selector. f at: 3}].
    (self expect: (flow includes: #('x' #x:y: 1))) to beTrue.
    (self expect: (flow includes: #('y' #x:y: 2))) to beTrue.
    types := c constructorTypesOf: IcWith env: TypeEnvironment standard.
    (self expect: (types at: 'items') printString) to equal: 'Array'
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
