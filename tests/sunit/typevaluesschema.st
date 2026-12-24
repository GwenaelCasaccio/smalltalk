"Les types comme valeurs, étape 4 (#241) : schémas, migrations et compatibilité tirés des types
 (84-typesvaluesschema.st) ; le changelog produit est appliqué par la chaîne de migration des images
 (88-imagezmigrate.st) sur une image construite pour l'occasion."

Object subclass: SchemaPerson [
  | name age email |
  SchemaPerson class >> classTypes [
    <ivar: #name type: 'String'>
    <ivar: #age type: 'Integer'>
    <ivar: #email type: 'String | nil'>
  ]
]

"cible d'une migration avec conversion : la classe de l'hôte déclare la différence"
Object subclass: SchemaPoint [
  | x y label |
  SchemaPoint class >> classTypes [ <ivar: #x type: 'Integer'> <ivar: #y type: 'Integer'> <ivar: #label type: 'Integer | nil'> ]
  SchemaPoint class >> oldShape [ ^TypeShape className: 'SchemaPoint' fields: {'x' -> 'Integer'. 'y' -> 'Integer'. 'label' -> 'String'} ]
  SchemaPoint class >> shapeMigrations [ ^{(self oldShape diff: (TypeShape ofClass: self)) shapeMigration} ]
]

"méthodes typées dont la signature change ; un appelant typé"
Object subclass: SchemaApi [
  half: n [ <arg: #n type: 'Integer'> <returns: 'Integer'> ^n // 2 ]
  label [ <returns: 'String'> ^'a' ]
  lonely: n [ <arg: #n type: 'Integer'> <returns: 'Integer'> ^n ]
]
Object subclass: SchemaClient [
  | api |
  SchemaClient class >> classTypes [ <ivar: #api type: 'SchemaApi'> ]
  run [ ^(api half: 10) + api label size ]
]

TestCase subclass: TypeValuesSchemaTest [
  | b |
  TypeValuesSchemaTest class >> defaultTimeoutMs [ ^120000 ]

  old [ ^TypeShape className: 'Person' fields: {'nom' -> 'String'. 'age' -> 'Integer'. 'tmp' -> 'any'} ]
  kinds: aDiff [ ^(aDiff changes collect: [:c | c printString]) asArray ]

  testShapeOfAClass [
    | s |
    s := TypeShape ofClass: SchemaPerson.
    (self expect: s fieldNames) to equal: #('name' 'age' 'email').
    (self expect: s printString) to equal: 'SchemaPerson { name: String; age: Integer; email: String | nil }'.
    (self expect: (s problemsOf: (SchemaPerson new))) to equal: #('name : UndefinedObject au lieu de String' 'age : UndefinedObject au lieu de Integer')
  ]

  testDiffOperations [
    | n d |
    n := TypeShape className: 'Person' fields: {'name' -> 'String'. 'age' -> 'Integer | nil'. 'email' -> 'String | nil'}.
    d := self old diff: n renames: {'nom' -> 'name'}.
    (self expect: (self kinds: d)) to equal: #('renommer nom en name' 'élargir age de Integer à Integer | nil' 'retirer tmp' 'ajouter email : String | nil en 3').
    (self expect: d needsMigration) to equal: false.
    "un seul retiré et un seul ajouté de même type : renommage deviné"
    d := (TypeShape className: 'P' fields: {'nom' -> 'String'. 'age' -> 'Integer'}) diff: (TypeShape className: 'P' fields: {'name' -> 'String'. 'age' -> 'Integer'}).
    (self expect: (self kinds: d)) to equal: #('renommer nom en name').
    "conversion : l'ancien type n'est pas assignable au nouveau"
    d := (TypeShape className: 'P' fields: {'age' -> 'String'}) diff: (TypeShape className: 'P' fields: {'age' -> 'Integer'}).
    (self expect: (self kinds: d)) to equal: #('convertir age de String à Integer').
    (self expect: d needsMigration) to equal: true.
    "même forme : rien"
    (self expect: (self old diff: self old) isEmpty) to equal: true.
    (self expect: [self old diff: n renames: {'zzz' -> 'name'}]) to raise: MigrationError
  ]

  testShapeMigrationConverts [
    | d m r |
    d := (TypeShape className: 'P' fields: {'nom' -> 'String'. 'age' -> 'String'. 'size' -> 'Integer'})
      diff: (TypeShape className: 'P' fields: {'name' -> 'String'. 'age' -> 'Integer'. 'size' -> 'Float'. 'tag' -> 'Symbol | nil'})
      renames: {'nom' -> 'name'}.
    m := d shapeMigration.
    r := m apply: (ShapeRecord names: #('nom' 'age' 'size') values: #('Ann' '42' 3)).
    (self expect: r values) to equal: {'Ann'. 42. 3.0. nil}.
    (self expect: [m apply: (ShapeRecord names: #('nom' 'age' 'size') values: #('Ann' 'quarante' 3))]) to raise: MigrationError
  ]

  testConversions [
    (self expect: (TypeConversion convert: '12' from: 'String' to: 'Integer')) to equal: 12.
    (self expect: (TypeConversion convert: 12 from: 'Integer' to: 'String')) to equal: '12'.
    "un symbole est une chaîne : élargissement, rien à convertir"
    (self expect: (TypeConversion convert: #abc from: 'Symbol' to: 'String')) to equal: #abc.
    (self expect: (TypeConversion convert: 'abc' from: 'String' to: 'Symbol')) to equal: #abc.
    (self expect: (TypeConversion convert: 3 from: 'Integer' to: 'Float')) to equal: 3.0.
    (self expect: (TypeConversion convert: 'x' from: 'String' to: 'String | nil')) to equal: 'x'.
    (self expect: [TypeConversion convert: nil from: 'String | nil' to: 'String']) to raise: MigrationError.
    (self expect: [TypeConversion convert: 'x' from: 'String' to: 'Integer']) to raise: MigrationError
  ]

  "image minimale + une classe de forme ancienne (ses champs) et deux instances"
  imageWith: className ivars: names values: rows [
    | object cls |
    b := ImageBuilder minimal.
    object := b rootNamed: 'cls-object'.
    cls := b defineClass: className superclass: object ivars: names.
    b root: 'low-space-sem' put: (b array: (rows collect: [:r | b object: cls fields: (r collect: [:v | v isNil ifTrue: [b nilWord] ifFalse: [b int: v]])])).
    ^ImageEditor on: (ImageHeap on: (ImageFile fromBytes: b contents))
  ]
  resultOf: e [
    | h |
    h := ImageHeap on: (ImageFile fromBytes: e imageFile contents).
    (self expect: (ImageVerifier on: h) verify) to equal: OrderedCollection new.
    ^h
  ]
  rowsIn: h [ | holder | holder := h mirrorAt: (h rootNamed: 'low-space-sem'). ^(1 to: holder size) collect: [:i | | m | m := holder at: i. (1 to: m size) collect: [:j | m at: j]] ]

  "corpus de changements de forme : le changelog produit est appliqué par la chaîne de migration"
  testChangelogCorpusAppliesThroughTheMigrationChain [
    | corpus |
    corpus := {
      {#('a' 'b'). {'a' -> 'Integer'. 'b' -> 'Integer'}. {'a' -> 'Integer'. 'b' -> 'Integer'. 'c' -> 'Integer | nil'}. #(). #('a' 'b' 'c'). #(#(1 2 nil) #(3 4 nil))}.
      {#('a' 'b'). {'a' -> 'Integer'. 'b' -> 'Integer'}. {'z' -> 'Integer | nil'. 'a' -> 'Integer'. 'b' -> 'Integer'}. #(). #('z' 'a' 'b'). #(#(nil 1 2) #(nil 3 4))}.
      {#('a' 'b' 'c'). {'a' -> 'Integer'. 'b' -> 'Integer'. 'c' -> 'Integer'}. {'a' -> 'Integer'. 'c' -> 'Integer'}. #(). #('a' 'c'). #(#(1 5) #(3 6))}.
      {#('a' 'b'). {'a' -> 'Integer'. 'b' -> 'Integer'}. {'x' -> 'Integer'. 'b' -> 'Integer'}. {'a' -> 'x'}. #('x' 'b'). #(#(1 2) #(3 4))}.
      {#('a' 'b'). {'a' -> 'Integer'. 'b' -> 'Integer'}. {'a' -> 'Integer | nil'. 'b' -> 'Number'}. #(). #('a' 'b'). #(#(1 2) #(3 4))}.
      {#('a' 'b' 'c'). {'a' -> 'Integer'. 'b' -> 'Integer'. 'c' -> 'Integer'}. {'n' -> 'Integer'. 'b' -> 'Integer'. 'm' -> 'Integer | nil'}. {'a' -> 'n'}. #('n' 'b' 'm'). #(#(1 2 nil) #(3 4 nil))}}.
    corpus do: [:case | | e d log h values |
      e := self imageWith: 'Rec' ivars: (case at: 1) values: ((case at: 6) collect: [:r | self oldRowOf: r case: case]).
      d := (TypeShape className: 'Rec' fields: (case at: 2)) diff: (TypeShape className: 'Rec' fields: (case at: 3)) renames: (case at: 4).
      log := ImageChangelog fromText: (d changelogStepFrom: 0 to: 1).
      log steps first applyTo: e.
      h := self resultOf: e.
      (self expect: (h classNamed: 'Rec') instVarNames asArray) to equal: (case at: 5).
      values := self rowsIn: h.
      (self expect: values) to equal: (case at: 6).
      (self expect: (h image header at: 'schema')) to equal: '1']
  ]
  "les anciennes valeurs d'une ligne attendue : champs anciens dans l'ordre, retrouvés par leur nom"
  oldRowOf: newRow case: case [
    | oldNames newNames renames |
    oldNames := case at: 1. newNames := case at: 5.
    renames := Dictionary new. (case at: 4) do: [:a | renames at: a key put: a value].
    ^oldNames collect: [:n | | m i |
      m := renames at: n ifAbsent: [n].
      i := newNames indexOf: m.
      i = 0 ifTrue: [(oldNames indexOf: n) * 4 + 1] ifFalse: [newRow at: i]]
  ]

  testConversionGoesThroughMigrateClass [
    | e d text log h |
    "Integer -> Integer | nil élargit ; String -> Integer | nil convertirait : migrate class"
    e := self imageWith: 'SchemaPoint' ivars: #('x' 'y' 'label') values: #(#(1 2 7) #(3 4 nil)).
    d := SchemaPoint oldShape diff: (TypeShape ofClass: SchemaPoint).
    text := d changelogStepFrom: 0 to: 1.
    (self expect: text) to equal: 'step 0 1 types-SchemaPoint
require class SchemaPoint ivars x y label
migrate class SchemaPoint
'.
    log := ImageChangelog fromText: text.
    log steps first applyTo: e hostClasses: (Dictionary new at: 'SchemaPoint' put: SchemaPoint; yourself).
    h := self resultOf: e.
    (self expect: (self rowsIn: h)) to equal: #(#(1 2 7) #(3 4 nil))
  ]

  testSignatureCompatibility [
    (self expect: (TypeCompatibility sig: 'f: Number -> Integer' replaces: 'f: Integer -> Number')) to equal: #().
    (self expect: (TypeCompatibility sig: 'f: Integer -> Integer' replaces: 'f: Number -> Integer'))
      to equal: #('f: : argument 1 Integer n''accepte plus Number').
    (self expect: (TypeCompatibility sig: 'f: Integer -> String | nil' replaces: 'f: Integer -> String'))
      to equal: #('f: : résultat String | nil au lieu de String').
    (self expect: (TypeCompatibility sig: 'f: Integer -> any' replaces: 'f: Integer -> String')) to equal: #('f: : résultat any au lieu de String')
  ]

  testProtocolCompatibilityBetweenVersions [
    (self expect: (TypeCompatibility protocol: '{ balance -> Integer; owner -> String; deposit: Number -> nil }' replaces: '{ balance -> Integer; deposit: Integer -> nil }')) to equal: #().
    (self expect: (TypeCompatibility protocol: '{ balance -> Integer }' replaces: '{ balance -> Integer; deposit: Integer -> nil }')) to equal: #('deposit: : retiré')
  ]

  testIncompatibleDeploymentIsRefusedWithItsCallers [
    | r |
    r := TypeCompatibility checkSource: 'half: n [ <arg: #n type: ''Integer''> <returns: ''Integer | nil''> ^n // 2 ]' in: SchemaApi.
    (self expect: r notNil) to equal: true.
    (self expect: (r includesSubstring: 'résultat Integer | nil au lieu de Integer')) to equal: true.
    (self expect: (r includesSubstring: 'SchemaClient>>run')) to equal: true.
    "compatible (argument élargi) : accepté"
    (self expect: (TypeCompatibility checkSource: 'half: n [ <arg: #n type: ''Number''> <returns: ''Integer''> ^n // 2 ]' in: SchemaApi)) to equal: nil.
    "sans appelant : rien ne casse"
    (self expect: (TypeCompatibility checkSource: 'lonely: n [ <arg: #n type: ''Integer''> <returns: ''String''> ^''x'' ]' in: SchemaApi)) to equal: nil
  ]

  testDeployerRefusesAnIncompatibleChange [
    | env cl r |
    env := ModelEnvironment named: 'types-valeurs'.
    env base: LiveEnvironment default.
    env load: 'SchemaApi extend [ label [ <returns: ''Symbol | nil''> ^nil ] ]' unit: 'types-valeurs.st'.
    cl := ChangeList from: LiveEnvironment default to: env.
    r := [cl applyToLive. nil] on: DeployError do: [:e | e messageText].
    (self expect: (r includesSubstring: 'SchemaClient>>run')) to equal: true.
    (self expect: (SchemaApi new label)) to equal: 'a'
  ]

  testDbShapeIsTypedByTheLiveClass [
    | info s |
    info := DbClassInfo id: 1 className: 'SchemaPerson' fieldNames: #('name' 'age') format: 0.
    s := TypeShape ofDbInfo: info.
    (self expect: s printString) to equal: 'SchemaPerson { name: String; age: Integer }'.
    (self expect: ((s diff: (TypeShape ofClass: SchemaPerson)) changes collect: [:c | c printString]) asArray) to equal: #('ajouter email : String | nil en 3')
  ]
]
