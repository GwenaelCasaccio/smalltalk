"Le nil, étape 5 (#500) : objets créés sans constructeur, validés au décodage (InitRequirement,
 82-datareg.st) : registre de données (donc Wire et les conteneurs) et base objet."

Object subclass: IvPoint [
  | x y label |
  IvPoint class >> classTypes [
    <initStrict> <ivar: #x type: 'Integer'> <ivar: #y type: 'Integer'> <ivar: #label type: 'String | nil'>
  ]
  IvPoint class >> x: a y: b [ ^self new setX: a y: b ]
  setX: a y: b [ x := a. y := b ]
  x [ ^x ] y [ ^y ]
]
Object subclass: IvLate [
  | conn cache n |
  IvLate class >> classTypes [
    <initStrict> <lateInit: #conn>
    <ivar: #conn type: 'Integer'> <ivar: #cache type: 'Array'> <ivar: #n type: 'Integer'>
  ]
  IvLate class >> new [ ^super new setN ]
  setN [ n := 0 ]
  cache [ ^cache ifNil: [cache := #()] ]
]
Object subclass: IvLoose [
  | x |
  IvLoose class >> classTypes [ <ivar: #x type: 'Integer'> ]
]

TestCase subclass: InitDecodeTest [
  testRequired [
    | r |
    r := InitRequirement new.
    (self expect: (r requiredOf: IvPoint)) to equal: #(1 2).
    "<lateInit:> et paresseuse exemptées"
    (self expect: (r requiredOf: IvLate)) to equal: #(3).
    "classe qui ne demande rien"
    (self expect: (r requiredOf: IvLoose)) to equal: #()
  ]
  testAllowsNil [
    #('String | nil' 'nil | Integer' 'any' 'unknown') do: [:t | (self expect: (InitRequirement allowsNil: t)) to beTrue].
    #('String' 'Array<Integer | nil>' 'Dictionary<String, Integer | nil>') do: [:t | (self expect: (InitRequirement allowsNil: t)) to beFalse]
  ]
  testMissing [
    (self expect: (InitRequirement new missingIn: (IvPoint x: 1 y: 2))) to beNil.
    (self expect: (InitRequirement new missingIn: IvPoint new)) to equal: 'x'.
    (self expect: (InitRequirement new missingIn: IvPoint new except: #('x' 'y'))) to beNil
  ]
  "registerTyped: refuse déjà nil à l'encodage pour un champ Integer : ici des champs qui
   l'admettent, comme ceux d'un registre écrit à la main"
  registry [
    ^DataRegistry new
      register: IvPoint fields: {#x -> (DataType optional: DataType integer). #y -> (DataType optional: DataType integer). #label -> (DataType optional: DataType string)};
      yourself
  ]
  testRegistryAcceptsAConstructedObject [
    | r p |
    r := self registry.
    p := r decode: (r encode: (IvPoint x: 3 y: 4) as: (DataType object: IvPoint)) as: (DataType object: IvPoint).
    (self expect: {p x. p y}) to equal: #(3 4)
  ]
  testRegistryRefusesANilField [
    | r data |
    r := self registry.
    "un pair peut envoyer un objet que nul constructeur n'a fait"
    data := r encode: IvPoint new as: (DataType object: IvPoint).
    (self expect: [r decode: data as: (DataType object: IvPoint)]) to raise: DataError withMessage: 'invalid data: field x of IvPoint is nil'
  ]
  testObjectDbRefusesANilField [
    | db v |
    db := ObjectDB open: '/initdecode'.
    db begin.
    db at: #good put: (IvPoint x: 1 y: 2).
    db at: #bad put: IvPoint new.
    db commit.
    v := ObjectDB read: '/initdecode'.
    "#good se charge, même si #bad est dans le même lot (il y reste un stub)"
    [(self expect: (v at: #good) x) to equal: 1.
     (self expect: [(v at: #bad) x]) to raise: DbError withMessage: 'db: field x of IvPoint is nil']
      ensure: [v close]
  ]
]
