"Registre de données : sérialisation typée de graphes d'objets (références partagées et cycles
 compris), dans l'esprit de Jackson, par les miroirs d'objets. Un DataRegistry (instance) déclare
 les classes acceptées, leurs champs typés (DataType), un validateur et un crochet après décodage ;
 c'est la liste blanche : aucune autre classe ne peut être créée par le décodage.
 Format (données simples seulement, transportables entre conteneurs par world-copy) : nil, booléens,
 entiers, chaînes, symboles tels quels ; objet {#ref. id} ; collection {#arr. éléments…} ; le tout
 {#graph. racine. {enregistrements}}, un enregistrement {#obj. id. 'Classe'. {valeurs des champs}}
 par objet, dans l'ordre de rencontre : format plat, l'imbrication ne dépend que des types (pas de
 la profondeur du graphe ; world-copy ne copie que 64 niveaux).
 DataEncoder (côté producteur, non fiable) : parcours du graphe selon les types. DataDecoder (côté
 consommateur, qui fait autorité) : 1 crée les objets de la liste (ObjectMirror newInstanceOf:,
 classe cherchée dans le registre seulement), 2 décode et vérifie chaque champ (types, bornes,
 références), 3 crochets afterDecode puis validateurs ; plafonds : objets, valeurs, tailles."

Error subclass: DataError [ ]

"--- types"
Object subclass: DataType [
  DataType class >> string [ ^DataString new ]
  DataType class >> symbol [ ^DataSymbol new ]
  DataType class >> integer [ ^DataInteger new ]
  DataType class >> boolean [ ^DataBoolean new ]
  "flottant (Float) ; nombre : entier (grands compris), flottant ou fraction"
  DataType class >> float [ ^DataFloat new ]
  DataType class >> number [ ^DataNumber new ]
  DataType class >> optional: aType [ ^DataOptional new setType: aType ]
  DataType class >> arrayOf: aType [ ^DataArray new setType: aType collection: Array ]
  DataType class >> orderedOf: aType [ ^DataArray new setType: aType collection: OrderedCollection ]
  "instance de la classe (enregistrée) exactement"
  DataType class >> object: aClass [ ^DataObject new setClasses: (Array with: aClass) subclasses: false ]
  "instance d'une classe enregistrée qui est aClass ou en hérite (ensemble fermé : le registre)"
  DataType class >> kindOf: aClass [ ^DataObject new setClasses: (Array with: aClass) subclasses: true ]
  DataType class >> oneOf: classes [ ^DataObject new setClasses: classes asArray subclasses: false ]
  "le premier des types qui convient (valeurs de genres différents : date, entier ou texte…)"
  DataType class >> union: types [ ^DataUnion new setTypes: types asArray ]
  "encodage d'une valeur (codec : DataEncoder) ; décodage d'une donnée (codec : DataDecoder)"
  encode: v with: codec [ ^self subclassResponsibility ]
  decode: d with: codec [ ^self subclassResponsibility ]
  name [ ^self class name asString ]
]
Array extend [
  "vrai si chaque élément est une String (classe exacte) d'au plus n octets (prim 297)"
  primAllStringsMax: n [ <primitive: 297> ^self allSatisfy: [:e | e class == String and: [e size <= n]] ]
]
DataType subclass: DataString [
  | max |
  max: n [ max := n ]
  "même vérification qu'au décodage : une union passe à l'alternative suivante"
  encode: v with: codec [ ^self decode: v with: codec ]
  maxOrNil [ ^max ]
  decode: d with: codec [
    (d isString and: [d isSymbol not]) ifFalse: [^codec fail: 'string expected'].
    d size > (max ifNil: [codec maxString]) ifTrue: [^codec fail: 'string too long'].
    ^d
  ]
]
DataType subclass: DataSymbol [
  "même vérification qu'au décodage : une union passe à l'alternative suivante"
  encode: v with: codec [ ^self decode: v with: codec ]
  decode: d with: codec [
    (d isKindOf: Symbol) ifFalse: [^codec fail: 'symbol expected'].
    d size > codec maxString ifTrue: [^codec fail: 'symbol too long'].
    ^d
  ]
]
DataType subclass: DataInteger [
  | min max |
  min: a [ min := a ]
  max: b [ max := b ]
  min: a max: b [ min := a. max := b ]
  "même vérification qu'au décodage : une union passe à l'alternative suivante"
  encode: v with: codec [ ^self decode: v with: codec ]
  decode: d with: codec [
    d isInteger ifFalse: [^codec fail: 'integer expected'].
    (min notNil and: [d < min]) ifTrue: [^codec fail: 'integer below ' , min printString].
    (max notNil and: [d > max]) ifTrue: [^codec fail: 'integer above ' , max printString].
    ^d
  ]
]
DataType subclass: DataFloat [
  | min max |
  min: a max: b [ min := a. max := b ]
  "même vérification qu'au décodage : une union passe à l'alternative suivante"
  encode: v with: codec [ ^self decode: v with: codec ]
  decode: d with: codec [
    d isFloat ifFalse: [^codec fail: 'float expected'].
    (min notNil and: [d < min]) ifTrue: [^codec fail: 'float below ' , min printString].
    (max notNil and: [d > max]) ifTrue: [^codec fail: 'float above ' , max printString].
    ^d
  ]
]
DataType subclass: DataNumber [
  | min max |
  min: a max: b [ min := a. max := b ]
  encode: v with: codec [ ^self decode: v with: codec ]
  decode: d with: codec [
    (d isInteger or: [d isFloat or: [d isFraction]]) ifFalse: [^codec fail: 'number expected'].
    (min notNil and: [d < min]) ifTrue: [^codec fail: 'number below ' , min printString].
    (max notNil and: [d > max]) ifTrue: [^codec fail: 'number above ' , max printString].
    ^d
  ]
]
DataType subclass: DataBoolean [
  "même vérification qu'au décodage : une union passe à l'alternative suivante"
  encode: v with: codec [ ^self decode: v with: codec ]
  decode: d with: codec [ (d == true or: [d == false]) ifFalse: [^codec fail: 'boolean expected']. ^d ]
]
DataType subclass: DataOptional [
  | type |
  setType: t [ type := t ]
  type [ ^type ]
  encode: v with: codec [ ^v isNil ifTrue: [nil] ifFalse: [type encode: v with: codec] ]
  decode: d with: codec [ ^d isNil ifTrue: [nil] ifFalse: [type decode: d with: codec] ]
]
DataType subclass: DataArray [
  | type collection max |
  setType: t collection: c [ type := t. collection := c ]
  max: n [ max := n ]
  type [ ^type ]
  "tableau de chaînes (Array de String, toutes assez courtes) : vérifié d'un coup par une
   primitive et recopié en bloc (la liste des pseudos d'un serveur : un envoi par élément sinon)"
  fastStrings: v with: codec [
    | r |
    (type class == DataString and: [v class == Array]) ifFalse: [^nil].
    (v primAllStringsMax: (type maxOrNil ifNil: [codec maxString])) == true ifFalse: [^nil].
    r := Array new: v size + 1.
    r at: 1 put: #arr.
    r primReplaceFrom: 2 to: v size + 1 with: v startingAt: 1.
    ^r
  ]
  encode: v with: codec [
    | r k |
    ((v isKindOf: Collection) and: [v isString not]) ifFalse: [^codec fail: 'collection expected'].
    (r := self fastStrings: v with: codec) isNil ifFalse: [^r].
    r := Array new: v size + 1.
    r at: 1 put: #arr.
    k := 1.
    v do: [:x | k := k + 1. r at: k put: (type encode: x with: codec)].
    ^r
  ]
  decode: d with: codec [
    | r |
    ((d isKindOf: Array) and: [d notEmpty and: [(d at: 1) == #arr]]) ifFalse: [^codec fail: 'array expected'].
    d size - 1 > (max ifNil: [codec maxArray]) ifTrue: [^codec fail: 'array too long'].
    codec countValues: d size - 1.
    (type class == DataString and: [collection == Array and: [(d primAllStringsMax: (type maxOrNil ifNil: [codec maxString])) == true]])
      ifTrue: [^d copyFrom: 2 to: d size].
    r := OrderedCollection new.
    2 to: d size do: [:i | r add: (type decode: (d at: i) with: codec)].
    ^collection == Array ifTrue: [r asArray] ifFalse: [r]
  ]
]
DataType subclass: DataUnion [
  | types |
  setTypes: anArray [ types := anArray ]
  encode: v with: codec [ ^self first: [:t | t encode: v with: codec] with: codec ]
  decode: d with: codec [ ^self first: [:t | t decode: d with: codec] with: codec ]
  first: aBlock with: codec [
    | r ok |
    ok := false.
    types do: [:t | | mark | ok ifFalse: [mark := codec mark.
      r := [aBlock value: t] on: DataError do: [:e | codec rollback: mark. #'§none'].
      r == #'§none' ifFalse: [ok := true]]].
    ok ifFalse: [^codec fail: 'no alternative matches'].
    ^r
  ]
]
DataType subclass: DataObject [
  | classes subclasses |
  setClasses: anArray subclasses: aBoolean [ classes := anArray. subclasses := aBoolean ]
  accepts: aClass [
    ^classes anySatisfy: [:c | aClass == c or: [subclasses and: [aClass inheritsFrom: c]]]
  ]
  encode: v with: codec [ ^codec encodeObject: v as: self ]
  decode: d with: codec [ ^codec decodeObject: d as: self ]
]

"--- registre"
Object subclass: DataClassEntry [
  | dataClass fields indices validator after |
  dataClass [ ^dataClass ]
  "Array d'Associations nom de champ -> type, dans l'ordre du format"
  fields [ ^fields ]
  validator [ ^validator ]
  after [ ^after ]
  "numéros des champs (rangs des variables d'instance), résolus à l'enregistrement"
  indices [ ^indices ]
  setClass: aClass fields: anArray [
    | names |
    dataClass := aClass. fields := anArray asArray.
    names := aClass allInstVarNames asArray.
    indices := fields collect: [:a | names indexOf: a key asString]
  ]
  validate: aBlock [ validator := aBlock ]
  afterDecode: aBlock [ after := aBlock ]
]

Object subclass: DataRegistry [
  | entries roots |
  "registres nommés : le producteur (un conteneur) et le consommateur (l'hôte) ont chacun le leur,
   sous le même nom ; celui du consommateur fait autorité"
  Named := nil.
  DataRegistry class >> new [ ^self basicNew init ]
  DataRegistry class >> named: aSymbol [ ^(Named ifNil: [Named := Dictionary new]) at: aSymbol ifAbsent: [nil] ]
  DataRegistry class >> named: aSymbol put: aRegistry [ (Named ifNil: [Named := Dictionary new]) at: aSymbol put: aRegistry. ^aRegistry ]
  init [ entries := Dictionary new. roots := Dictionary new ]
  "types racines nommés (désignés de part et d'autre par leur nom)"
  root: aSymbol put: aType [ roots at: aSymbol put: aType. ^aType ]
  rootNamed: aSymbol [ ^roots at: aSymbol ifAbsent: [DataError signal: 'no root type ' , aSymbol printString] ]
  encode: anObject root: aSymbol [ ^self encode: anObject as: (self rootNamed: aSymbol) ]
  decode: data root: aSymbol [ ^self decode: data as: (self rootNamed: aSymbol) ]
  "déclare aClass : ses champs (noms de variables d'instance) typés ; rend l'entrée (validate:,
   afterDecode:)"
  register: aClass fields: anArray [
    | e names |
    aClass isPrivateToVat ifTrue: [^DataError signal: 'class ' , aClass name , ' is private to a vat (not registrable)'].
    names := aClass allInstVarNames.
    anArray do: [:a | (names includes: a key asString) ifFalse: [DataError signal: 'no field ' , a key asString , ' in ' , aClass name]].
    e := DataClassEntry new setClass: aClass fields: anArray.
    entries at: aClass name asString put: e.
    ^e
  ]
  register: aClass fields: anArray validate: aBlock [ ^(self register: aClass fields: anArray) validate: aBlock; yourself ]
  unregister: aClass [ entries removeKey: aClass name asString ifAbsent: [nil] ]
  "entrée par nom de classe (le format ne nomme que des classes du registre), nil sinon"
  entryNamed: aString [ ^aString isString ifTrue: [entries at: aString ifAbsent: [nil]] ifFalse: [nil] ]
  entryFor: aClass [ ^entries at: aClass name asString ifAbsent: [nil] ]
  includes: aClass [ ^(self entryFor: aClass) notNil ]
  classes [ ^entries values collect: [:e | e dataClass] ]
  "codage : objet → données ; données → objet (vérifié)"
  encode: anObject as: aType [ ^DataEncoder new registry: self; encode: anObject as: aType ]
  decode: data as: aType [ ^DataDecoder new registry: self; decode: data as: aType ]
]

"--- encodage (producteur) : parcours selon les types, identifiants à la première rencontre"
Object subclass: DataEncoder [
  | registry ids next records objects |
  registry: r [ registry := r. ids := IdentityDictionary new. next := 0. records := OrderedCollection new. objects := OrderedCollection new ]
  fail: aString [ ^DataError signal: 'cannot encode: ' , aString ]
  maxString [ ^SmallInteger maxVal ]
  maxArray [ ^SmallInteger maxVal ]
  countValues: n [ ]
  encode: anObject as: aType [
    | root |
    root := aType encode: anObject with: self.
    ^Array with: #graph with: root with: records asArray
  ]
  "une alternative d'union qui échoue ne laisse pas d'enregistrements"
  mark [ ^records size ]
  rollback: n [
    [records size > n] whileTrue: [records removeLast. ids removeKey: objects removeLast].
    next := n
  ]
  encodeObject: v as: aType [
    | id e m vals |
    id := ids at: v ifAbsent: [nil].
    id isNil ifFalse: [^Array with: #ref with: id].
    e := registry entryFor: v class.
    (e isNil or: [(aType accepts: v class) not]) ifTrue: [^self fail: v class name , ' not accepted here'].
    next := next + 1.
    id := next.
    ids at: v put: id.
    vals := Array new: e fields size.
    records add: (Array with: #obj with: id with: v class name asString with: vals).
    objects add: v.
    m := ObjectMirror on: v.
    "les champs après l'enregistrement de l'identifiant : les cycles deviennent des références"
    e fields doWithIndex: [:a :i | vals at: i put: (a value encode: (m fieldAt: (e indices at: i)) with: self)].
    ^Array with: #ref with: id
  ]
]

"--- décodage (consommateur) : la sécurité est ici"
Object subclass: DataDecoder [
  | registry objects records count maxObjects maxValues maxString maxArray |
  registry: r [
    registry := r. objects := Dictionary new. records := OrderedCollection new. count := 0.
    maxObjects := 100000. maxValues := 1000000. maxString := 1048576. maxArray := 100000
  ]
  maxObjects: n [ maxObjects := n ]
  maxValues: n [ maxValues := n ]
  maxString: n [ maxString := n ]
  maxArray: n [ maxArray := n ]
  maxString [ ^maxString ]
  maxArray [ ^maxArray ]
  fail: aString [ ^DataError signal: 'invalid data: ' , aString ]
  mark [ ^0 ]
  rollback: n [ ]
  "1 objets repérés et créés ; 2 champs décodés ; 3 crochets puis validateurs"
  decode: data as: aType [
    | root |
    ((data isKindOf: Array) and: [data size = 3 and: [(data at: 1) == #graph and: [(data at: 3) isKindOf: Array]]])
      ifFalse: [^self fail: 'graph expected'].
    (data at: 3) size > maxObjects ifTrue: [^self fail: 'too many objects'].
    (data at: 3) do: [:d | self collectRecord: d].
    records do: [:r | self fill: r].
    root := aType decode: (data at: 2) with: self.
    records do: [:r | (r at: 3) after isNil ifFalse: [(r at: 3) after value: (r at: 4)]].
    records do: [:r | (r at: 3) validator isNil ifFalse: [(r at: 3) validator value: (r at: 4)]].
    ^root
  ]
  "plafond du nombre de valeurs (champs et éléments), compté pendant le décodage"
  countValues: n [
    count := count + n.
    count > maxValues ifTrue: [self fail: 'too many values']
  ]
  "un enregistrement de la liste : objet créé (classe du registre seulement), champs remplis ensuite"
  collectRecord: d [
    | e id |
    ((d isKindOf: Array) and: [d size = 4 and: [(d at: 1) == #obj and: [(d at: 2) isInteger and: [(d at: 4) isKindOf: Array]]]])
      ifFalse: [^self fail: 'bad object'].
    id := d at: 2.
    (objects includesKey: id) ifTrue: [^self fail: 'duplicate object id ' , id printString].
    e := registry entryNamed: (d at: 3).
    e isNil ifTrue: [^self fail: 'class not accepted: ' , (d at: 3) printString].
    (d at: 4) size = e fields size ifFalse: [^self fail: 'bad field count for ' , (d at: 3)].
    objects at: id put: (ObjectMirror newInstanceOf: e dataClass) reflectee.
    records add: (Array with: id with: d with: e with: (objects at: id))
  ]
  "champs d'un objet, décodés selon leurs types"
  fill: r [
    | d e m |
    d := r at: 2. e := r at: 3.
    self countValues: e fields size.
    m := ObjectMirror on: (r at: 4).
    e fields doWithIndex: [:a :i | m fieldAt: (e indices at: i) put: (a value decode: ((d at: 4) at: i) with: self)]
  ]
  "une référence {#ref id} à un objet de la liste ; classe acceptée par le type"
  decodeObject: d as: aType [
    | o |
    ((d isKindOf: Array) and: [d size = 2 and: [(d at: 1) == #ref]]) ifFalse: [^self fail: 'object expected'].
    o := objects at: (d at: 2) ifAbsent: [nil].
    o isNil ifTrue: [^self fail: 'dangling reference ' , (d at: 2) printString].
    (aType accepts: o class) ifFalse: [^self fail: o class name , ' not accepted here'].
    ^o
  ]
]
