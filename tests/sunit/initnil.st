"Le nil, étapes 3, 4 et 6 (#498, #499, #501) : optionnel explicite, initialisation paresseuse et nil
 initial des variables d'instance dans une classe <initStrict> ; base de faits (possibleIvarNils) ;
 paquets entiers (initStrictPackage:, paquets du noyau), constructeur qui rend nil ou une erreur."

Object subclass: InAccount [
  | owner balance cache conn label |
  InAccount class >> classTypes [
    <initStrict> <lateInit: #conn>
    <ivar: #owner type: 'String'> <ivar: #balance type: 'Integer'> <ivar: #cache type: 'Array'>
    <ivar: #conn type: 'String'> <ivar: #label type: 'String | nil'>
  ]
  InAccount class >> owner: s [ <args: #('String')> ^self new setOwner: s ]
  setOwner: s [ <args: #('String')> owner := s ]
  "paresseuse : par son accesseur, Array ; une lecture directe peut être nil"
  cache [ <returns: 'Array'> ^cache ifNil: [cache := #()] ]
  cacheSize [ ^self cache size ]
  rawCacheSize [ ^cache size ]
  rawCacheReverse [ ^cache reverse ]
  "affectée par le constructeur : String"
  ownerSize [ ^owner size ]
  "jamais affectée par un constructeur : peut être nil"
  balancePlusOne [ ^balance + 1 ]
  "affectée plus haut dans la méthode : rétrécie"
  resetPlusOne [ balance := 0. ^balance + 1 ]
  "testée plus haut : rétrécie"
  guardedPlusOne [ ^balance isNil ifTrue: [0] ifFalse: [balance + 1] ]
  "<lateInit:> : lue comme String"
  connSize [ ^conn size ]
  "optionnelle explicite"
  labelSize [ ^label size ]
  guardedLabelSize [ ^label isNil ifTrue: [0] ifFalse: [label size] ]
]
Object subclass: InLoose [
  | balance |
  InLoose class >> classTypes [ <ivar: #balance type: 'Integer'> ]
  balancePlusOne [ ^balance + 1 ]
]

"côté classe, ^nil et ^self error: ne construisent pas l'objet : x est affectée par tout constructeur"
Object subclass: InMaybe [
  | x |
  InMaybe class >> classTypes [ <initStrict> <ivar: #x type: 'String'> ]
  InMaybe class >> from: s [ <args: #('String | nil') returns: 'InMaybe | nil'>
    s isNil ifTrue: [^nil].
    s isEmpty ifTrue: [^self error: 'vide'].
    ^self new setX: s ]
  setX: s [ <args: #('String')> x := s ]
  xSize [ ^x size ]
]

TestCase subclass: InitNilTest [
  problemsOf: aClass [
    ^((TypeChecker checkClass: aClass env: TypeEnvironment standard fork) collect: [:p | p method , ' : ' , p message]) asSortedCollection asArray
  ]
  testReadsOfAStrictClass [
    <timeout: 120000>
    | ps |
    ps := self problemsOf: InAccount.
    (self expect: ps) to equal: #(
      'InAccount class>>owner: : initialisation : balance n''est pas affecté par InAccount class>>owner:'
      'InAccount>>balancePlusOne : #+ envoyé à une valeur peut-être nil (Integer | nil)'
      'InAccount>>labelSize : #size envoyé à une valeur peut-être nil (String | nil)'
      'InAccount>>rawCacheReverse : #reverse envoyé à une valeur peut-être nil (Array | nil)'
      'InAccount>>rawCacheSize : #size envoyé à une valeur peut-être nil (Array | nil)')
  ]
  testNotStrictUnchanged [
    <timeout: 120000>
    (self expect: (self problemsOf: InLoose)) to equal: #()
  ]
  testLazyAccessorRecognized [
    (self expect: ((InitCensus classes: #()) isLazy: 'cache' in: InAccount)) to beTrue.
    (self expect: ((InitCensus classes: #()) isLazy: 'owner' in: InAccount)) to beFalse
  ]
  testPossibleIvarNils [
    | r |
    r := ((InitCensus classes: {InAccount}) possibleNilReceivers collect: [:e | (e at: 1) selector -> (e at: 4)]) asArray.
    "nil comprend size (Object>>size) : comme possibleNils, seuls les messages qu'il ne comprend pas"
    (self expect: (r includes: #rawCacheReverse -> 'cache')) to beTrue.
    (self expect: (r anySatisfy: [:a | a key == #rawCacheSize])) to beFalse.
    (self expect: (r anySatisfy: [:a | a key == #ownerSize])) to beFalse
  ]
  testConstructorThatMayAnswerNil [
    <timeout: 120000>
    (self expect: ((InitCensus classes: {InMaybe}) categoryOf: 'x' in: InMaybe)) to equal: #constructed.
    (self expect: (self problemsOf: InMaybe)) to equal: #()
  ]
  testWholePackage [
    <timeout: 120000>
    | e |
    e := TypeEnvironment standard fork.
    (self expect: (e isInitStrict: 'InLoose')) to beFalse.
    e initStrictPackage: (InLoose category ifNil: ['']).
    (self expect: (e isInitStrict: 'InLoose')) to beTrue.
    (self expect: ((TypeChecker checkClass: InLoose env: e) collect: [:p | p message]) asArray)
      to equal: #('#+ envoyé à une valeur peut-être nil (Integer | nil)')
  ]
  testKernelPackages [
    | ps |
    ps := KernelInitTypes packages.
    (self expect: (ps includes: 'Noyau-Collections')) to beTrue.
    (self expect: (ps includes: 'Système-Images')) to beTrue.
    KernelInitTypes exempt do: [:p | (self expect: (ps includes: p)) to beFalse].
    (self expect: (TypeEnvironment standard isInitStrict: 'Date')) to beTrue.
    (self expect: (TypeEnvironment standard isInitStrict: 'InLoose')) to beFalse
  ]
  testExceptionSetWithoutAdd [
    "items venait du premier add: ; ExceptionSet new handles: envoyait anySatisfy: à nil"
    (self expect: (ExceptionSet new handles: Error new)) to beFalse.
    (self expect: ((ZeroDivide , Error) handles: Error new)) to beTrue
  ]
]
