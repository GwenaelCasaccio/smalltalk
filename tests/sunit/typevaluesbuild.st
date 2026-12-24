"Les types comme valeurs, étape 11 (#281, st/kernel/84-typesvaluesbuild.st) : build: et with:
 tirés des types des variables d'instance — champs obligatoires, inconnus, hors type, invariants,
 valeurs par défaut, héritage, copie modifiée qui ne touche pas l'original, forme relue après un
 changement de classTypes."
Object subclass: BuildPerson [
  | name email age note |
  BuildPerson class >> classTypes [
    <ivar: #name type: 'String'>
    <ivar: #email type: 'String | nil'>
    <ivar: #age type: 'Integer' default: 0>
  ]
  name [ ^name ]
  email [ ^email ]
  age [ ^age ]
  note [ ^note ]
  note: x [ note := x ]
  validate [
    age < 0 ifTrue: [^'age : négatif'].
    ^(email notNil and: [email isEmpty]) not
  ]
]

BuildPerson subclass: BuildEmployee [
  | company |
  BuildEmployee class >> classTypes [ <ivar: #company type: 'String'> ]
  company [ ^company ]
]

Object subclass: BuildValue [
  | value |
  BuildValue class >> classTypes [ <ivar: #value type: 'Integer'> ]
  BuildValue class >> new [ ^self buildOnly ]
  value [ ^value ]
]

TestCase subclass: TypeValuesBuildTest [
  errorOf: aBlock [ ^[aBlock value. nil] on: BuildError do: [:e | e] ]

  testBuildWithDefaultsAndOptionalFields [
    | p |
    p := BuildPerson build: [:b | b name: 'Alice'; age: 30].
    (self expect: p name) to equal: 'Alice'.
    (self expect: p age) to equal: 30.
    (self expect: p email) to equal: nil.
    p := BuildPerson build: [:b | b name: 'Bob'].
    (self expect: p age) to equal: 0.
    (self expect: (BuildPerson build: [:b | b name: 'C'; email: 'c@x']) email) to equal: 'c@x'
  ]
  testMissingRequiredField [
    | e |
    e := self errorOf: [BuildPerson build: [:b | b age: 3]].
    (self expect: e field) to equal: 'name'.
    (self expect: e buildClass) to equal: BuildPerson.
    (self expect: e messageText) to equal: 'BuildPerson : champ obligatoire manquant : name'
  ]
  testUnknownField [
    | e |
    e := self errorOf: [BuildPerson build: [:b | b name: 'x'; salary: 3]].
    (self expect: e field) to equal: 'salary'.
    (self expect: e messageText) to equal: 'BuildPerson : champ inconnu : salary'.
    "une variable d'instance sans type déclaré n'est pas un champ du constructeur"
    (self expect: (self errorOf: [BuildPerson build: [:b | b name: 'x'; note: 3]]) field) to equal: 'note'.
    (self expect: (self errorOf: [BuildPerson build: [:b | b name]]) field) to equal: 'name'
  ]
  testValueOutsideItsType [
    | e |
    e := self errorOf: [BuildPerson build: [:b | b name: 3]].
    (self expect: e field) to equal: 'name'.
    (self expect: e messageText) to equal: 'BuildPerson : champ name : SmallInteger au lieu de String'.
    (self expect: (self errorOf: [BuildPerson build: [:b | b name: 'x'; age: nil]]) field) to equal: 'age'
  ]
  testInvariants [
    | e |
    e := self errorOf: [BuildPerson build: [:b | b name: 'x'; age: -1]].
    (self expect: e messageText) to equal: 'BuildPerson : invariant violé : age : négatif'.
    e := self errorOf: [BuildPerson build: [:b | b name: 'x'; email: '']].
    (self expect: e messageText) to equal: 'BuildPerson : invariant violé'.
    (self expect: e field) to equal: nil
  ]
  testWithNeverModifiesTheOriginal [
    | p q r |
    p := BuildPerson build: [:b | b name: 'Alice'; age: 30].
    p note: #garde.
    q := p with: [:b | b age: 31].
    (self expect: p age) to equal: 30.
    (self expect: q age) to equal: 31.
    (self expect: q name) to equal: 'Alice'.
    (self expect: q == p) to equal: false.
    "une variable non déclarée est recopiée"
    (self expect: q note) to equal: #garde.
    "aller-retour : mêmes champs"
    r := p with: [:b | ].
    (self expect: ({r name. r email. r age. r note})) to equal: {p name. p email. p age. p note}.
    "une copie refusée laisse l'original intact"
    (self expect: (self errorOf: [p with: [:b | b name: nil]]) field) to equal: 'name'.
    (self expect: p name) to equal: 'Alice'
  ]
  testSubclassAddsItsFields [
    | e |
    e := BuildEmployee build: [:b | b name: 'A'; company: 'Acme'].
    (self expect: e company) to equal: 'Acme'.
    (self expect: e age) to equal: 0.
    (self expect: (self errorOf: [BuildEmployee build: [:b | b name: 'A']]) field) to equal: 'company'.
    (self expect: (BuildShape of: BuildEmployee) fields) to equal: #('name' 'email' 'age' 'company')
  ]
  testFieldNamedLikeAnObjectMessage [
    | v |
    v := BuildValue build: [:b | b set: #value to: 4].
    (self expect: v value) to equal: 4.
    (self expect: (self errorOf: [BuildValue build: [:b | b set: #other to: 4]]) field) to equal: 'other'
  ]
  testBuildOnly [
    (self expect: (self errorOf: [BuildValue new]) messageText) to equal: 'BuildValue : se construit par build:'
  ]
  testShapeFollowsClassTypes [
    | before |
    before := BuildShape of: BuildValue.
    (self expect: (BuildShape of: BuildValue) == before) to equal: true.
    BuildValue class compile: 'classTypes [ <ivar: #value type: ''Integer | nil''> ]'.
    [(self expect: (BuildValue build: [:b | ]) value) to equal: nil.
     (self expect: (BuildShape of: BuildValue) == before) to equal: false]
      ensure: [BuildValue class compile: 'classTypes [ <ivar: #value type: ''Integer''> ]'].
    (self expect: (self errorOf: [BuildValue build: [:b | ]]) field) to equal: 'value'
  ]
]
