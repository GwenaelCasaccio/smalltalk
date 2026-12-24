"Les types comme valeurs, étape 1 (#238, st/kernel/84-typesvaluesdecode.st) : décodage et encodage
 par un type (JSON, CSV, Wire), chemins des erreurs, première ou toutes, bornes, lecteur JSON."
Object subclass: DecodePerson [
  | name email age |
  DecodePerson class >> classTypes [
    <ivar: #name type: 'String'>
    <ivar: #email type: 'String | nil'>
    <ivar: #age type: 'Integer' default: 0>
  ]
  name [ ^name ]
  email [ ^email ]
  age [ ^age ]
  validate [ ^age >= 0 or: ['âge négatif'] ]
  = other [ ^(other isKindOf: DecodePerson) and: [name = other name and: [email = other email and: [age = other age]]] ]
  hash [ ^name hash ]
]

TestCase subclass: TypeValuesDecodeTest [
  person [ ^'{ name -> String; age -> Integer | nil; tags -> Array<Symbol> }' asType ]
  errorOf: aBlock [ ^[aBlock value. nil] on: TypeDecodeError do: [:e | e] ]

  testDecodeARecordFromJson [
    | r |
    r := self person fromJson: '{"name": "Alice", "tags": ["a", "b"]}'.
    (self expect: r name) to equal: 'Alice'.
    (self expect: r age) to equal: nil.
    (self expect: r tags) to equal: #(#a #b).
    (self expect: (self person includes: r)) to equal: true.
    (self expect: (self person toJson: r)) to equal: '{"age":null,"name":"Alice","tags":["a","b"]}'
  ]
  testFirstErrorHasItsPath [
    | e |
    e := self errorOf: [self person fromJson: '{"name": "A", "tags": ["a", 4]}'].
    (self expect: e path) to equal: #('tags' 2).
    (self expect: e messageText) to equal: 'tags/2 : Symbol attendu, reçu 4'.
    (self expect: e problem) to equal: 'Symbol attendu, reçu 4'.
    e := self errorOf: [self person fromJson: '[1]'].
    (self expect: e path) to equal: #().
    (self expect: e messageText) to equal: 'racine : { age -> Integer | nil; name -> String; tags -> Array<Symbol> } attendu, reçu un Array'
  ]
  testAllErrors [
    | es |
    es := self person decode: (Json parse: '{"name": 3, "tags": ["a", 4, 5], "x": 1}') ifInvalid: [:all | all].
    (self expect: (es collect: [:e | e messageText]) asSortedCollection asArray)
      to equal: #('name : String attendu, reçu 3' 'tags/2 : Symbol attendu, reçu 4' 'tags/3 : Symbol attendu, reçu 5' 'x : champ inconnu').
    (self expect: (self person decode: (Json parse: '{"name": "a", "tags": []}') ifInvalid: [:all | #bad]) name) to equal: 'a'
  ]
  testMissingAndOptionalFields [
    (self expect: (self errorOf: [self person fromJson: '{"tags": []}']) messageText) to equal: 'name : champ obligatoire manquant'.
    (self expect: (self person fromJson: '{"name": "a", "tags": [], "age": null}') age) to equal: nil.
    (self expect: (self errorOf: [self person fromJson: '{"name": "a", "tags": [], "age": 1.5}']) path) to equal: #('age')
  ]
  testInstancesOfTypedClasses [
    | p e |
    p := 'DecodePerson' asType fromJson: '{"name": "Bob"}'.
    (self expect: p name) to equal: 'Bob'.
    (self expect: p age) to equal: 0.
    (self expect: ('DecodePerson' asType toJson: p)) to equal: '{"age":0,"email":null,"name":"Bob"}'.
    e := self errorOf: ['Array<DecodePerson>' asType fromJson: '[{"name": "A"}, {"name": "B", "age": "x"}]'].
    (self expect: e messageText) to equal: '2/age : Integer attendu, reçu ''x'''.
    e := self errorOf: ['DecodePerson' asType fromJson: '{"name": "A", "age": -1}'].
    (self expect: e messageText) to equal: 'racine : DecodePerson : invariant violé : âge négatif'.
    (self expect: (self errorOf: ['DecodePerson' asType fromJson: '{"nom": "A"}']) path) to equal: #('nom')
  ]
  testScalarsCollectionsAndTables [
    (self expect: ('Float' asType fromJson: '3')) to equal: 3.0.
    (self expect: ('Integer' asType fromJson: '123456789012345678901234567890')) to equal: 123456789012345678901234567890.
    (self expect: ('Character' asType fromJson: '"x"')) to equal: $x.
    (self expect: ('OrderedCollection<Integer>' asType fromJson: '[1, 2]') class) to equal: OrderedCollection.
    (self expect: ('Set<Integer>' asType fromJson: '[1, 2, 2]') size) to equal: 2.
    (self expect: (('Dictionary<Symbol, Integer>' asType fromJson: '{"a": 1}') at: #a)) to equal: 1.
    (self expect: (('Dictionary<Integer, String>' asType fromJson: '{"7": "x"}') at: 7)) to equal: 'x'.
    (self expect: ('(Integer, String)' asType fromJson: '[1, "x"]')) to equal: #(1 'x').
    (self expect: (self errorOf: ['(Integer, String)' asType fromJson: '[1]']) problem) to equal: '(Integer, String) attendu, reçu un Array'.
    (self expect: ('Integer | String | nil' asType fromJson: '"x"')) to equal: 'x'.
    (self expect: ('any' asType fromJson: '[1, {"a": null}]') first) to equal: 1.
    (self expect: ('any' asType toJson: ('any' asType fromJson: '{"": "", "s": [1], "a": null}'))) to equal: '{"":"","a":null,"s":[1]}'.
    (self expect: (self errorOf: ['[:Integer | any]' asType decode: 3]) problem) to equal: '[:Integer | any] : type non décodable'.
    (self expect: (self errorOf: ['{ at: Integer -> any }' asType decode: Dictionary new]) problem)
      to equal: '{ at: Integer -> any } : seuls les protocoles de messages unaires se décodent'
  ]
  "aller-retour encodage puis décodage, par JSON et par Wire"
  testRoundTrips [
    | cases |
    cases := {
      {'Integer'. SmallInteger maxVal}. {'Integer'. SmallInteger minVal - 1}. {'Float'. 0.1}. {'String'. 'é😀"\'}.
      {'Symbol'. #abc}. {'Boolean'. false}. {'Integer | nil'. nil}. {'Array<Integer | String>'. #(1 'a' 2)}.
      {'Dictionary<Symbol, Array<Integer>>'. Dictionary new at: #a put: #(1 2); at: #b put: #(); yourself}.
      {'(Integer, String)'. #(3 'x')}. {'DecodePerson'. DecodePerson build: [:b | b name: 'A'; email: 'a@b'; age: 5]}.
      {'Array<DecodePerson>'. {DecodePerson build: [:b | b name: 'A']}}}.
    "(l'égalité d'un Dictionary est l'identité : la valeur relue est comparée par son encodage)"
    cases do: [:c | | t v |
      t := (c at: 1) asType. v := c at: 2.
      (self expect: (t toJson: (t fromJson: (t toJson: v)))) to equal: (t toJson: v).
      (self expect: (t toJson: (t fromWire: (t toWire: v)))) to equal: (t toJson: v).
      (v isKindOf: Dictionary) ifFalse: [
        (self expect: (t fromJson: (t toJson: v))) to equal: v.
        (self expect: (t fromWire: (t toWire: v))) to equal: v]].
    (self expect: (self person fromJson: (self person toJson: (self person fromJson: '{"name": "A", "age": 3, "tags": ["x"]}'))) age) to equal: 3
  ]
  testEncodingRefusesValuesOutsideTheType [
    (self expect: (self errorOf: ['Integer' asType encode: 'x']) problem) to equal: 'valeur hors du type Integer : ''x'''.
    (self expect: (self errorOf: ['Array<Integer>' asType toJson: #(1 nil)]) problem) to equal: 'valeur hors du type Array<Integer> : un Array'
  ]
  testCsv [
    | ps |
    ps := 'DecodePerson' asType fromCsv: 'name,age,email
Ann,3,
"Bo, ""b""",,b@x
'.
    (self expect: (ps collect: [:p | p name])) to equal: #('Ann' 'Bo, "b"').
    (self expect: (ps collect: [:p | p age])) to equal: #(3 0).
    (self expect: (ps collect: [:p | p email])) to equal: #(nil 'b@x').
    (self expect: ('DecodePerson' asType toCsv: ps)) to equal: 'age,email,name
3,,Ann
0,b@x,"Bo, ""b"""
'.
    (self expect: (self errorOf: ['DecodePerson' asType fromCsv: 'name,age
Ann,x
']) messageText) to equal: '1/age : Integer attendu, reçu ''x'''.
    (self expect: (self errorOf: ['DecodePerson' asType fromCsv: 'name,age
Ann
']) messageText) to equal: '1 : ligne de 1 cases au lieu de 2'.
    (self expect: [Csv parse: 'a,"b'] ) to raise: CsvError
  ]
  testJsonReader [
    "(l'égalité d'un Dictionary est l'identité : comparés par leur texte canonique)"
    (self expect: (Json print: (Json parse: '[1, -2.5e3, "\u00e9\ud83d\ude00\n", true, null, {"a": []}]')))
      to equal: '[1,-2500.0,"é😀\n",true,null,{"a":[]}]'.
    (self expect: (Json print: (Json parse: ' { "b" : 1 , "a" : "x\u0001" } '))) to equal: '{"a":"x\u0001","b":1}'.
    #('[1,]' '01' '{"a" 1}' '{"a": 1, "a": 2}' '"\ud800"' '"x' '[1] 2' 'nul' '1.' '-' '"\q"' '') do: [:bad |
      (self expect: [Json parse: bad]) to raise: JsonError].
    (self expect: [Json parse: (String new: 100 withAll: $[)]) to raise: JsonError.
    (self expect: [Json print: 1.0e308 * 10]) to raise: JsonError
  ]
  testDepthIsBounded [
    | deep t |
    deep := 1.
    70 timesRepeat: [deep := {deep}].
    t := 'any' asType.
    70 timesRepeat: [t := TyType named: 'Array' args: {t}].
    (self expect: (self errorOf: [t decode: deep]) problem) to equal: 'trop profond'
  ]
]
