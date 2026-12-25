"Les types comme valeurs, étape 2 (#239, st/kernel/84-typesvaluesgen.st) : générateurs tirés des
 types (dans le type, reproductibles), réduction des contre-exemples, propriétés, fuzz des méthodes
 typées, intégration à TestCase."
Object subclass: GenAccount [
  | owner balance |
  GenAccount class >> classTypes [ <ivar: #owner type: 'String'> <ivar: #balance type: 'Integer'> ]
  owner [ ^owner ]
  balance [ ^balance ]
  validate [ ^balance >= 0 ]
]

"des méthodes typées avec des défauts volontaires"
Object subclass: GenBuggy [
  half: n [
    <arg: #n type: 'Integer'>
    <returns: 'Integer'>
    "défaut : une fraction au-delà de 10 pour un nombre impair"
    ^n > 10 ifTrue: [n / 2] ifFalse: [n // 2]
  ]
  shout: s [
    <arg: #s type: 'String | nil'>
    <returns: 'String'>
    "défaut : nil n'est pas traité"
    ^s asUppercase
  ]
  safe: n [
    <arg: #n type: 'Integer'>
    <returns: 'Integer'>
    ^n * 2
  ]
  "maximum d'une liste, faux pour les négatifs (défaut volontaire)"
  maxOf: anArray [ ^anArray inject: 0 into: [:m :x | m max: x] ]
]

TestCase subclass: TypeValuesGenTest [
  failureOf: aBlock [ ^[aBlock value. nil] on: PropertyFailure do: [:e | e] ]

  testGeneratedValuesAreInTheirType [
    "26 types, 30 valeurs chacun ; l'environnement standard se construit (Comparable<T>)"
    <timeout: 120000>
    | wrong |
    wrong := OrderedCollection new.
    #('Integer' 'SmallInteger' 'LargePositiveInteger' 'Float' 'Fraction' 'Number' 'Boolean' 'Character' 'String' 'Symbol'
      'nil' 'Integer | nil' 'Array<Integer | String>' 'OrderedCollection<Symbol>' 'Set<Integer>' 'Dictionary<Symbol, Array<Integer>>'
      'Association<Symbol, Integer>' '(Integer, String, Boolean)' '[:Integer | String]' '[Integer]' 'Integer class'
      '{ size -> Integer }' 'Comparable<Integer>' 'GenAccount' 'Array<GenAccount>' 'any') do: [:s | | t |
      t := s asType.
      ((Arbitrary for: t) sample: 30) do: [:v | (t includes: v) ifFalse: [wrong add: s -> v]]].
    (self expect: wrong asArray) to equal: #()
  ]
  testSameSeedSameRun [
    | a b c |
    a := (Arbitrary for: 'Array<Integer | String | nil>') seed: 7; sample: 20.
    b := (Arbitrary for: 'Array<Integer | String | nil>') seed: 7; sample: 20.
    c := (Arbitrary for: 'Array<Integer | String | nil>') seed: 8; sample: 20.
    (self expect: a) to equal: b.
    (self expect: a = c) to equal: false.
    (self expect: (self failureOf: [Property forAll: 'Integer' seed: 3 check: [:x | x < 17]]) original)
      to equal: (self failureOf: [Property forAll: 'Integer' seed: 3 check: [:x | x < 17]]) original
  ]
  testSizesGrow [
    | s |
    s := (Arbitrary for: 'Array<Integer>') sample: 60.
    (self expect: ((s first: 5) inject: 0 into: [:m :x | m max: x size])) to beAtMost: 3.
    (self expect: ((s last: 20) inject: 0 into: [:m :x | m max: x size])) to beAtLeast: 10
  ]
  testTruePropertiesHold [
    (self expect: (Property forAll: 'String' check: [:s | s reverse reverse = s])) to equal: true.
    (self expect: (Property forAll: #('Integer' 'Integer') check: [:a :b | a + b = (b + a)])) to equal: true.
    (self expect: (Property forAll: 'GenAccount' check: [:a | a balance >= 0])) to equal: true
  ]
  "un défaut volontaire est trouvé et réduit à un contre-exemple minimal"
  testCounterexamplesAreMinimal [
    "cinq propriétés fausses, chacune réduite"
    <timeout: 60000>
    | f |
    f := self failureOf: [Property forAll: 'Integer' check: [:x | x < 17]].
    (self expect: f counterexample) to equal: #(17).
    f := self failureOf: [Property forAll: 'String' check: [:s | (s includes: $q) not]].
    (self expect: f counterexample) to equal: #('q').
    f := self failureOf: [Property forAll: 'Array<Integer>' check: [:a | (GenBuggy new maxOf: a) = (a inject: (a isEmpty ifTrue: [0] ifFalse: [a first]) into: [:m :x | m max: x])]].
    (self expect: f counterexample) to equal: #(#(-1)).
    f := self failureOf: [Property forAll: 'Array<Integer | nil>' check: [:a | a allSatisfy: [:x | x isNil or: [x even]]]].
    (self expect: f counterexample) to equal: #(#(1)).
    f := self failureOf: [Property forAll: 'GenAccount' check: [:a | a balance < 5]].
    (self expect: f counterexample first balance) to equal: 5.
    (self expect: f counterexample first owner) to equal: ''
  ]
  testErrorsAreFailuresWithTheirError [
    | f |
    f := self failureOf: [Property forAll: 'Array<Integer>' check: [:a | a isEmpty or: [a first ~= 3 or: [1 / 0]]]].
    (self expect: f counterexample) to equal: #(#(3)).
    (self expect: f error class) to equal: ZeroDivide.
    (self expect: (f messageText includesSubstring: 'graine 1')) to equal: true
  ]
  testShrinkStaysInTheType [
    | g |
    g := Arbitrary for: 'Integer | String'.
    (self expect: ((g shrink: 40) allSatisfy: [:x | x isInteger and: [x abs < 40]])) to equal: true.
    g := Arbitrary for: '(Integer, String)'.
    (self expect: ((g shrink: #(4 'ab')) allSatisfy: [:x | (Arbitrary for: '(Integer, String)') type includes: x])) to equal: true.
    (self expect: ((Arbitrary for: 'Integer | nil') shrink: 5) first) to equal: nil.
    (self expect: ((Arbitrary for: 'Integer') shrink: 0)) to equal: #()
  ]
  testMethodFuzzerFindsAndShrinks [
    "les signatures déclarées passent par l'environnement standard"
    <timeout: 120000>
    | f |
    f := MethodFuzzer new fuzz: GenBuggy selector: #half: receiver: [GenBuggy new].
    (self expect: f size) to equal: 1.
    (self expect: (f first at: 2)) to equal: #(11).
    (self expect: ((f first at: 3) includesSubstring: 'résultat hors du type Integer')) to equal: true.
    f := MethodFuzzer new fuzz: GenBuggy selector: #shout: receiver: [GenBuggy new].
    (self expect: (f first at: 2)) to equal: #(nil).
    (self expect: ((f first at: 3) includesSubstring: 'message non compris')) to equal: true.
    (self expect: (MethodFuzzer new fuzz: GenBuggy selector: #safe: receiver: [GenBuggy new])) to equal: #().
    (self expect: [MethodFuzzer new fuzz: GenBuggy selector: #maxOf:]) to raise: ArbitraryError
  ]
  "critère de l'étape 1 (#238) : aller-retour encodage puis décodage sur des valeurs générées"
  "un test par type (délai par type : sous la variante du GC vérifié, les quatorze types d'un seul test
   dépassaient 120 s)"
  encodedTypes [
    ^#('Integer' 'Float' 'String' 'Symbol' 'Boolean' 'Character' 'Integer | String | nil' 'Array<Array<Integer>>'
      'OrderedCollection<String | nil>' 'Dictionary<Symbol, Integer>' 'Dictionary<Integer, Array<Symbol>>' '(Integer, String, Boolean)'
      'GenAccount' 'Array<GenAccount>')
  ]
  testEncodingRoundTripsOnGeneratedValues: s [
    <data: #encodedTypes>
    <timeout: 120000>
    self forAll: s check: [:v | | t j |
      t := s asType.
      j := t toJson: v.
      (t toJson: (t fromJson: j)) = j and: [(t toJson: (t fromWire: (t toWire: v))) = j]]
  ]
  testTestCaseIntegration [
    | r |
    r := [self forAll: 'Integer' check: [:x | x < 17]. nil] on: TestFailure do: [:e | e messageText].
    (self expect: (r includesSubstring: 'pour 17')) to equal: true.
    (self expect: (r includesSubstring: 'graine 1')) to equal: true.
    (self expect: (self forAll: 'Integer' check: [:x | x + 0 = x])) to equal: true
  ]
  testNoGeneratorIsAnError [
    (self expect: [(Arbitrary for: 'never') generate]) to raise: ArbitraryError.
    (self expect: [(Arbitrary for: 'Semaphore') generate]) to raise: ArbitraryError.
    (self expect: [(Arbitrary for: '{ fooGenTest -> any }') generate]) to raise: ArbitraryError.
    (self expect: [Property forAll: #('Integer') check: [:a :b | true]]) to raise: ArbitraryError
  ]
]
