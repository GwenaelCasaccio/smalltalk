"Les types comme valeurs, étape 6 (#243) : types raffinés, un type de base et un prédicat
 (84-typesvaluesrefined.st)."

Object subclass: RefinedAccount [
  | owner balance |
  RefinedAccount class >> classTypes [
    <ivar: #owner type: 'String where [:s | s notEmpty]'>
    <ivar: #balance type: 'Integer where [:n | n >= 0]'>
  ]
  owner [ ^owner ]
  balance [ ^balance ]
]

TestCase subclass: TypeValuesRefinedTest [
  TypeValuesRefinedTest class >> defaultTimeoutMs [ ^120000 ]
  positive [ ^'Integer where [:n | n > 0]' asType ]
  refusal: aString [ ^[aString asType. nil] on: TypeSyntaxError do: [:e | e return: e messageText] ]

  testSyntaxAndCanonicalText [
    | t |
    t := self positive.
    (self expect: t isRefined) to equal: true.
    (self expect: t printString) to equal: 'Integer where [:n | n > 0]'.
    (self expect: t base printString) to equal: 'Integer'.
    (self expect: t printString asType printString) to equal: t printString.
    "où qu'un type se lise ; crochets dans une chaîne ou un caractère du prédicat"
    (self expect: 'Array<String where [:s | s notEmpty]>' asType printString) to equal: 'Array<String where [:s | s notEmpty]>'.
    (self expect: '{ f: Integer where [:n | n > 0] -> String }' asType printString) to equal: '{ f: Integer where [:n | n > 0] -> String }'.
    (self expect: ('String where [:s | (s includes: $]) not and: [(s includesSubstring: '']'') not]]' asType includes: 'ab')) to equal: true.
    (self expect: (self refusal: 'Integer where n > 0')) to startWith: 'predicate block expected'.
    (self expect: (self refusal: 'Integer where [:n | n > 0')) to startWith: 'unterminated predicate block'
  ]

  testMembership [
    | t |
    t := self positive.
    (self expect: (t includes: 3)) to equal: true.
    (self expect: (t includes: 0)) to equal: false.
    (self expect: (t includes: 'x')) to equal: false.
    (self expect: (t includes: nil)) to equal: false.
    (self expect: ('Integer | nil where [:x | x isNil or: [x even]]' asType includes: nil)) to equal: true.
    (self expect: ('Array<String where [:s | s notEmpty]>' asType includes: #('a' ''))) to equal: false.
    "une erreur dans le prédicat vaut faux"
    (self expect: ('Integer where [:n | n // 0 > 1]' asType includes: 3)) to equal: false
  ]

  testPredicatesMustBeClosedAndPure [
    (self expect: (self refusal: 'Integer where [:n | n > k]')) to startWith: 'non clos : k'.
    (self expect: (self refusal: 'Integer where [:n | self > 1]')) to startWith: 'non clos : self'.
    (self expect: (self refusal: 'Integer where [:n | thisContext notNil]')) to startWith: 'non clos : thisContext'.
    (self expect: (self refusal: 'Integer where [:n | ^true]')) to startWith: 'effet : ^'.
    (self expect: (self refusal: 'Integer where [:n | k := n. true]')) to startWith: 'effet : affectation à k'.
    (self expect: (self refusal: 'Integer where [:n | Transcript show: ''x''. true]')) to startWith: 'effet : #show:'.
    (self expect: (self refusal: 'Array where [:a | a at: 1 put: 0. true]')) to startWith: 'effet : #at:put:'.
    (self expect: (self refusal: 'Integer where [:n | n perform: #printNl. true]')) to startWith: 'effet : #perform:'.
    (self expect: (self refusal: 'Integer where [:a :b | true]')) to startWith: 'le prédicat prend un argument'.
    (self expect: (self refusal: 'Integer where [:n | n > 0]. 3')) to startWith: 'end of type expected'.
    "ses propres variables, les classes et les constantes sont permises"
    (self expect: ('Integer where [:n | | t | t := n * 2. t > 4 and: [n isKindOf: Integer]]' asType includes: 3)) to equal: true
  ]

  testDecoding [
    | t e |
    t := self positive.
    (self expect: (t decode: 4)) to equal: 4.
    e := [t decode: 0. nil] on: TypeDecodeError do: [:x | x return: x messageText].
    (self expect: (e includesSubstring: 'prédicat faux')) to equal: true.
    (self expect: ('Array<Integer where [:n | n > 0]>' asType fromJson: '[1,2]')) to equal: #(1 2).
    e := ['Array<Integer where [:n | n > 0]>' asType fromJson: '[1,-2]'. nil] on: TypeDecodeError do: [:x | x return: x path].
    (self expect: e) to equal: #(2).
    (self expect: ['RefinedAccount' asType decode: (Dictionary new at: 'owner' put: ''; at: 'balance' put: 3; yourself)]) to raise: TypeDecodeError
  ]

  testGeneratorsRespectThePredicate [
    | g |
    g := (Arbitrary for: self positive) seed: 5.
    (self expect: ((g sample: 50) allSatisfy: [:n | n > 0])) to equal: true.
    g := (Arbitrary for: 'Array<String where [:s | s size >= 2]>') seed: 2.
    (self expect: ((g sample: 20) allSatisfy: [:a | a allSatisfy: [:s | s size >= 2]])) to equal: true.
    g := (Arbitrary for: 'RefinedAccount') seed: 9.
    (self expect: ((g sample: 10) allSatisfy: [:a | a owner notEmpty and: [a balance >= 0]])) to equal: true.
    "budget borné : un prédicat qu'aucune valeur ne satisfait"
    (self expect: [((Arbitrary for: 'Integer where [:n | n isString]') seed: 1) generate]) to raise: ArbitraryError
  ]

  testShrinkingStaysInTheRefinedType [
    | e |
    e := [Property forAll: self positive check: [:n | n < 30]. nil] on: PropertyFailure do: [:x | x return: x].
    (self expect: e counterexample) to equal: #(30).
    e := [Property forAll: 'Integer where [:n | n even]' check: [:n | n abs < 9]. nil] on: PropertyFailure do: [:x | x return: x].
    (self expect: e counterexample) to equal: #(10)
  ]

  testCheckerSeesTheBaseType [
    | p |
    p := [:src | ((TypeChecker checkMethod: src in: Object) collect: [:x | x message]) asArray].
    (self expect: (p value: 'f: x [ <arg: #x type: ''Integer where [:n | n > 0]''> ^x + 1 ]')) to equal: #().
    (self expect: (p value: 'f: x [ <arg: #x type: ''Integer where [:n | n > 0]''> ^x , ''a'' ]')) to equal: #('Integer ne comprend pas #,').
    (self expect: (p value: 'f: x [ <arg: #x type: ''Integer''> <returns: ''Integer where [:n | n > 0]''> ^x ]')) to equal: #()
  ]
]
