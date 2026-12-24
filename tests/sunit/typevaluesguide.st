"Les types comme valeurs, étape 10 (#247) : un exemple qui s'exécute pour chaque usage du guide
 (docs/types.md, « Les types comme valeurs »), dans l'ordre de ses sections."

Object subclass: GuidePerson [
  | name email age |
  GuidePerson class >> classTypes [
    <ivar: #name type: 'String'>
    <ivar: #email type: 'String | nil'>
    <ivar: #age type: 'Integer where [:n | n >= 0]'>
    <ivar: #age default: 0>
  ]
  name [ ^name ] age [ ^age ]
]

TestCase subclass: TypeValuesGuideTest [
  testMembershipAndSubtyping [
    <timeout: 60000>
    (self expect: (('Array<Integer | nil>' asType) includes: #(1 nil 3))) to beTrue.
    (self expect: (('{ size -> Integer }' asType) includes: 'abc')) to beTrue.
    (self expect: 'SmallInteger' asType <= 'Integer | nil' asType) to beTrue
  ]
  testGeneratorsAndProperties [
    <timeout: 60000>
    self forAll: 'Array<Integer>' check: [:a | a reverse reverse = a]
  ]
  testFacet [
    | f |
    f := (OrderedCollection withAll: #(3 1 2)) restrictedTo: '{ size -> Integer; first -> Integer }'.
    (self expect: f size) to equal: 3.
    (self expect: [f removeFirst]) to raise: FacetViolation
  ]
  testShapes [
    | d |
    d := (TypeShape className: 'GuidePerson' fields: {'nom' -> 'String'. 'age' -> 'Integer'})
      diff: (TypeShape ofClass: GuidePerson) renames: {'nom' -> 'name'}.
    (self expect: (d changes collect: [:c | c kind]) asArray) to equal: #(#rename #widen #add)
  ]
  testMatch [
    (self expect: (3 match: {'String' -> [:s | #texte]. 'Integer' -> [:n | n + 1]})) to equal: 4
  ]
  testRefinedTypes [
    (self expect: ('Integer where [:n | n > 0]' asType includes: 0)) to beFalse
  ]
  testForms [
    | f |
    f := TypedForm for: GuidePerson.
    f text: 'Alice' for: 'name'; text: '-1' for: 'age'.
    (self expect: ((f errorOf: 'age') startsWith: 'prédicat faux')) to beTrue.
    f text: '30' for: 'age'.
    (self expect: f apply age) to equal: 30.
    (self expect: (TypedReader read: 'GuidePerson build: [:b | b name: ''Bob'']' as: GuidePerson) name) to equal: 'Bob'
  ]
  testProviders [
    <timeout: 60000>
    TypeProvider declare: 'GuideVille' csv: 'nom,habitants
Brest,139000'.
    (self expect: ('GuideVille' asType fromCsv: 'nom,habitants
Lyon,522000') first habitants) to equal: 522000.
    (self expect: (((TypeSynthesis from: 'String' to: 'Integer') examples: {'abc' -> 3}; candidates)
      anySatisfy: [:c | c printString = 'x size'])) to beTrue
  ]
  testStorage [
    | a |
    a := Array ofType: 'Character' withAll: 'abc'.
    (self expect: a storageKind) to equal: #string.
    a at: 1 put: 7.
    (self expect: a storageKind) to equal: #general
  ]
  testDecodeAndBuild [
    | p |
    p := 'GuidePerson' asType fromJson: '{"name": "Carole", "age": 41}'.
    (self expect: p age) to equal: 41.
    (self expect: (p with: [:b | b age: 42]) age) to equal: 42.
    (self expect: ['GuidePerson' asType fromJson: '{"age": 41}']) to raise: TypeDecodeError
  ]
]
