"Le nil, étapes 3 et 4 (#498, #499) : optionnel explicite, initialisation paresseuse et nil initial
 des variables d'instance dans une classe <initStrict> ; base de faits (possibleIvarNils)."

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
]
