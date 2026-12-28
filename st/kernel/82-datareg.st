"Registre de données : sérialisation typée de graphes d'objets (références partagées et cycles
 compris), dans l'esprit de Jackson, par les miroirs d'objets. Un DataRegistry (instance) déclare
 les classes acceptées, leurs champs typés (DataType), un validateur et un crochet après décodage ;
 c'est la liste blanche : aucune autre classe ne peut être créée par le décodage.
 Format (données simples seulement, transportables entre conteneurs par world-copy) : nil, booléens,
 entiers, chaînes, symboles tels quels ; objet {#ref. id} ; collection {#arr. éléments…} ; le tout
 {#graph. racine. {enregistrements}. {formes}}, un enregistrement {#obj. id. 'Classe'. {valeurs des
 champs}} par objet, dans l'ordre de rencontre : format plat, l'imbrication ne dépend que des types
 (pas de la profondeur du graphe ; world-copy ne copie que 64 niveaux).
 Formes (hash des classes, 82-classhash.st) : {'Classe'. empreinte. …}, une fois par classe présente
 (pas par objet) ; empreinte de la déclaration de l'entrée (nom de la classe, format, champs dans
 l'ordre avec la signature de leur type, bornes exclues : elles ne changent pas l'interprétation).
 Descriptions : {'Classe'. {noms des champs déclarés}. …}, cinquième élément, pour les mêmes classes
 que les formes. Le décodeur refuse un graphe dont une classe est déclarée autrement chez lui
 (DataError « shape mismatch ») : les valeurs, positionnelles, seraient mal rangées ; sauf si la
 classe déclare des migrations (shapeMigrations, 89-classmigrate.st) qui mènent de la liste des
 champs décrite par le producteur (ou de son empreinte) à celle de sa propre déclaration : les
 valeurs sont alors décodées sans type (valeurs simples, références aux objets du graphe, tableaux ;
 mêmes plafonds), migrées, puis vérifiées par les types du consommateur (checkValue:with:). Un graphe
 sans formes (ancien format, trois éléments) est accepté sans cette vérification ; sans descriptions
 (quatre éléments), sans migration. Sur un canal ordonné (MessageChannel,
 88-wire.st), une forme n'est annoncée qu'une fois : l'encodeur garde les classes déjà annoncées
 (announced:), le décodeur celles déjà vérifiées avec leur empreinte (verified:).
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
  "description canonique du type pour l'empreinte des déclarations (structure seulement, sans les
   bornes)"
  signature [ ^self name ]
  "vérifie une valeur déjà décodée (résultat d'une migration) : la valeur à ranger, ou codec fail:
   (types simples : la même vérification qu'au décodage)"
  checkValue: v with: codec [ ^self decode: v with: codec ]
]
Array extend [
  "vrai si chaque élément est une String (classe exacte) d'au plus n octets (prim 297)"
  primAllStringsMax: n [ <primitive: #arrayAllStringsMax> ^self allSatisfy: [:e | e class == String and: [e size <= n]] ]
]
DataType subclass: DataString [
  | max |
  signature [ ^'string' ]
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
  signature [ ^'symbol' ]
  "même vérification qu'au décodage : une union passe à l'alternative suivante"
  "un sélecteur privé d'un module n'a pas de nom hors du module (relu, il deviendrait le symbole
   global du même texte)"
  encode: v with: codec [
    | m |
    ((v isKindOf: Symbol) and: [(Symbol globalNamed: v) ~~ v]) ifTrue: [
      m := (v respondsTo: #privateModule) ifTrue: [v privateModule] ifFalse: [nil].
      m isNil ifFalse: [^codec fail: v printString , ' is a private selector of module ' , m unit name]].
    ^self decode: v with: codec
  ]
  decode: d with: codec [
    (d isKindOf: Symbol) ifFalse: [^codec fail: 'symbol expected'].
    d size > codec maxString ifTrue: [^codec fail: 'symbol too long'].
    ^d
  ]
]
DataType subclass: DataInteger [
  | min max |
  signature [ ^'integer' ]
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
  signature [ ^'float' ]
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
  signature [ ^'number' ]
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
  signature [ ^'boolean' ]
  "même vérification qu'au décodage : une union passe à l'alternative suivante"
  encode: v with: codec [ ^self decode: v with: codec ]
  decode: d with: codec [ (d == true or: [d == false]) ifFalse: [^codec fail: 'boolean expected']. ^d ]
]
DataType subclass: DataOptional [
  | type |
  setType: t [ type := t ]
  type [ ^type ]
  signature [ ^'optional(' , type signature , ')' ]
  encode: v with: codec [ ^v isNil ifTrue: [nil] ifFalse: [type encode: v with: codec] ]
  decode: d with: codec [ ^d isNil ifTrue: [nil] ifFalse: [type decode: d with: codec] ]
  checkValue: v with: codec [ ^v isNil ifTrue: [nil] ifFalse: [type checkValue: v with: codec] ]
]
DataType subclass: DataArray [
  | type collection max |
  setType: t collection: c [ type := t. collection := c ]
  max: n [ max := n ]
  type [ ^type ]
  signature [ ^(collection == Array ifTrue: ['array('] ifFalse: ['ordered(']) , type signature , ')' ]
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
  checkValue: v with: codec [
    | r |
    ((v isKindOf: Collection) and: [v isString not]) ifFalse: [^codec fail: 'collection expected'].
    v size > (max ifNil: [codec maxArray]) ifTrue: [^codec fail: 'array too long'].
    codec countValues: v size.
    r := OrderedCollection new.
    v do: [:x | r add: (type checkValue: x with: codec)].
    ^collection == Array ifTrue: [r asArray] ifFalse: [r]
  ]
]
DataType subclass: DataUnion [
  | types |
  setTypes: anArray [ types := anArray ]
  "l'ordre des alternatives compte (la première qui convient)"
  signature [
    | s |
    s := WriteStream on: (String new: 64).
    s nextPutAll: 'union('.
    types doWithIndex: [:t :i | i > 1 ifTrue: [s nextPutAll: ',']. s nextPutAll: t signature].
    s nextPutAll: ')'.
    ^s contents
  ]
  encode: v with: codec [ ^self first: [:t | t encode: v with: codec] with: codec ]
  decode: d with: codec [ ^self first: [:t | t decode: d with: codec] with: codec ]
  checkValue: v with: codec [ ^self first: [:t | t checkValue: v with: codec] with: codec ]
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
  classes [ ^classes ]
  "classes acceptées par leur nom (triées : un ensemble)"
  signature [
    | s names |
    names := (classes collect: [:c | DataClassEntry nameOf: c]) asArray sort; yourself.
    s := WriteStream on: (String new: 64).
    s nextPutAll: (subclasses ifTrue: ['kindOf('] ifFalse: ['object(']).
    names doWithIndex: [:n :i | i > 1 ifTrue: [s nextPutAll: ',']. s nextPutAll: n].
    s nextPutAll: ')'.
    ^s contents
  ]
  accepts: aClass [
    ^classes anySatisfy: [:c | aClass == c or: [subclasses and: [aClass inheritsFrom: c]]]
  ]
  encode: v with: codec [ ^codec encodeObject: v as: self ]
  decode: d with: codec [ ^codec decodeObject: d as: self ]
  checkValue: v with: codec [
    (v notNil and: [self accepts: v class]) ifFalse: [^codec fail: v class name , ' not accepted here'].
    ^v
  ]
]

"--- registre"
Object subclass: DataClassEntry [
  | dataClass fields indices validator after digest key |
  dataClass [ ^dataClass ]
  "nom persistant (82-units.st) ; le noyau réduit des bacs à sable n'a pas de modules : le nom"
  DataClassEntry class >> nameOf: aClass [
    ^(aClass respondsTo: #persistentName) ifTrue: [aClass persistentName] ifFalse: [aClass name asString]
  ]
  "nom de la classe dans les données : canonique, ou unité::Classe pour une classe privée d'un module"
  key [ ^key ]
  "Array d'Associations nom de champ -> type, dans l'ordre du format"
  fields [ ^fields ]
  validator [ ^validator ]
  after [ ^after ]
  "numéros des champs (rangs des variables d'instance), résolus à l'enregistrement"
  indices [ ^indices ]
  setClass: aClass fields: anArray [
    | names |
    dataClass := aClass. fields := anArray asArray.
    key := DataClassEntry nameOf: aClass.
    names := aClass allInstVarNames asArray.
    indices := fields collect: [:a | names indexOf: a key asString]
  ]
  validate: aBlock [ validator := aBlock ]
  afterDecode: aBlock [ after := aBlock ]
  "forme de la déclaration (ClassShape à plat : champs « nom:signature » dans l'ordre du format)
   et son empreinte (calculée une fois : une entrée ne change pas après register:fields:)"
  shape [
    ^ClassShape name: key format: (dataClass instVarAt: 3)
      fieldNames: (fields collect: [:a | a key asString , ':' , a value signature]) parentHash: nil
  ]
  shapeHash [ ^digest ifNil: [digest := self shape digest] ]
  "noms des champs déclarés, dans l'ordre du format"
  fieldNames [ ^(fields collect: [:a | a key asString]) asArray ]
]

Object subclass: DataRegistry [
  | entries roots initRequirement |
  "registres nommés : le producteur (un conteneur) et le consommateur (l'hôte) ont chacun le leur,
   sous le même nom ; celui du consommateur fait autorité"
  Named := nil.
  DataRegistry class >> new [ ^self basicNew init ]
  DataRegistry class >> named: aSymbol [ ^(Named ifNil: [Named := Dictionary new]) at: aSymbol ifAbsent: [nil] ]
  DataRegistry class >> named: aSymbol put: aRegistry [ (Named ifNil: [Named := Dictionary new]) at: aSymbol put: aRegistry. ^aRegistry ]
  init [ entries := Dictionary new. roots := Dictionary new ]
  "types racines nommés (désignés de part et d'autre par leur nom)"
  root: aSymbol put: aType [ roots at: aSymbol put: aType. ^aType ]
  "variables requises des objets décodés (le nil, #500), gardées pour le registre"
  initRequirement [ <returns: 'InitRequirement'> ^initRequirement ifNil: [initRequirement := InitRequirement new] ]
  rootNamed: aSymbol [ ^roots at: aSymbol ifAbsent: [DataError signal: 'no root type ' , aSymbol printString] ]
  encode: anObject root: aSymbol [ ^self encode: anObject as: (self rootNamed: aSymbol) ]
  decode: data root: aSymbol [ ^self decode: data as: (self rootNamed: aSymbol) ]
  "déclare aClass : ses champs (noms de variables d'instance) typés ; rend l'entrée (validate:,
   afterDecode:)"
  register: aClass fields: anArray [
    | e names |
    aClass isPrivateToVat ifTrue: [^DataError signal: 'class ' , aClass name , ' is private to a vat (not registrable)'].
    "variante cachée d'un composite : ses instances s'encodent par le composite visible"
    ((aClass respondsTo: #isVariant) and: [aClass isVariant]) ifTrue: [^DataError signal: 'class ' , aClass name , ' is a hidden variant (register ' , aClass visibleComposite name , ')'].
    names := aClass allInstVarNames.
    anArray do: [:a | (names includes: a key asString) ifFalse: [DataError signal: 'no field ' , a key asString , ' in ' , aClass name]].
    e := DataClassEntry new setClass: aClass fields: anArray.
    "empreinte calculée tout de suite : un registre bâti dans le modèle d'un conteneur l'emporte
     calculée (le conteneur est remis au modèle à chaque usage)"
    e shapeHash.
    entries at: e key put: e.
    ^e
  ]
  register: aClass fields: anArray validate: aBlock [ ^(self register: aClass fields: anArray) validate: aBlock; yourself ]
  unregister: aClass [ (self entryFor: aClass) ifNotNil: [:e | entries removeKey: e key] ]
  "--- champs tirés des types écrits (épique #258, étape 7) : une classe dont les variables
   d'instance sont déclarées (<ivar: #x type: 'T'> dans la méthode classTypes de la classe ou d'une
   superclasse) se déclare une fois : les champs (toutes ses variables d'instance, dans leur ordre)
   viennent des types. Les mêmes types et le même ordre que register:fields: écrit à la main donnent
   la même empreinte de forme. Types représentables : String, Symbol, Integer (SmallInteger),
   Boolean, Float, Number, T | nil, Array<T>, OrderedCollection<T>, une classe (object:), une union
   de classes (oneOf:) ou de types (union:) ; une classe nommée est la classe elle-même, une de ses
   superclasses ou une classe déjà enregistrée ; une variable sans type ou d'un autre type : DataError.
   Lu dans le texte de classTypes, sans le compilateur : marche aussi dans le noyau réduit des
   conteneurs."
  registerTyped: aClass [
    ^self register: aClass fields: (DataRegistry fieldsFromTypesOf: aClass resolver: [:n |
      (DataRegistry class: aClass named: n) ifNil: [(self entryNamed: n) ifNotNil: [:e | e dataClass]]])
  ]
  registerTyped: aClass validate: aBlock [ ^(self registerTyped: aClass) validate: aBlock; yourself ]
  DataRegistry class >> fieldsFromTypesOf: aClass [ ^self fieldsFromTypesOf: aClass resolver: [:n | self class: aClass named: n] ]
  "aClass ou sa superclasse de ce nom, nil sinon"
  DataRegistry class >> class: aClass named: aString [
    | k |
    k := aClass.
    [k notNil] whileTrue: [k name asString = aString ifTrue: [^k]. k := k superclass].
    ^nil
  ]
  DataRegistry class >> fieldsFromTypesOf: aClass resolver: aBlock [
    | decl chain k |
    decl := Dictionary new.
    chain := OrderedCollection new.
    k := aClass.
    [k notNil] whileTrue: [chain addFirst: k. k := k superclass].
    chain do: [:c | self ivarTypesIn: c into: decl].
    ^aClass allInstVarNames asArray collect: [:n | | t |
      t := decl at: n asString ifAbsent: [DataError signal: 'field ' , n asString , ' of ' , aClass name , ' has no declared type'].
      n asSymbol -> (self dataTypeOf: t field: n asString resolver: aBlock)]
  ]
  "déclarations <ivar: #nom type: 'T'> du texte de classTypes de la classe elle-même"
  "texte de la méthode classTypes de la classe elle-même, nil sans elle. Par des miroirs en lecture
   seule (81-objectmirror.st, dans le noyau réduit des conteneurs) : table des méthodes de la
   métaclasse (champ 2 du runtime, paires sélecteur, méthode), texte de la méthode trouvée"
  DataRegistry class >> classTypesSourceOf: aClass [
    <args: #('Behavior') returns: 'String | nil'>
    | m src t |
    m := nil.
    t := (LiveObjectMirror readOnlyOn: aClass class) fieldAt: 2.
    t isNil ifFalse: [1 to: t size - 1 by: 2 do: [:x | (t at: x) == #classTypes ifTrue: [m := t at: x + 1]]].
    m isNil ifTrue: [^nil].
    src := (LiveObjectMirror readOnlyOn: m) fieldNamed: 'source'.
    ^src isString ifTrue: [src] ifFalse: [nil]
  ]
  DataRegistry class >> ivarTypesIn: aClass into: aDictionary [
    | src i |
    src := self classTypesSourceOf: aClass.
    src isNil ifTrue: [^self].
    i := 1.
    [(i := src indexOfSubstring: '<ivar: #' startingAt: i) > 0] whileTrue: [| j name q e |
      j := i + 8.
      e := j.
      [e <= src size and: [(src at: e) isLetter or: [(src at: e) isDigit or: [(src at: e) = $_]]]] whileTrue: [e := e + 1].
      name := src copyFrom: j to: e - 1.
      q := src indexOfSubstring: 'type: ''' startingAt: e.
      q = 0 ifTrue: [^DataError signal: 'classTypes of ' , aClass name , ' : bad <ivar:type:>'].
      j := q + 7.
      e := src indexOfSubstring: '''' startingAt: j.
      e = 0 ifTrue: [^DataError signal: 'classTypes of ' , aClass name , ' : bad <ivar:type:>'].
      aDictionary at: name put: (src copyFrom: j to: e - 1).
      i := e]
  ]
  "type de donnée d'un type écrit"
  DataRegistry class >> dataTypeOf: aString field: aName resolver: aBlock [
    | parts hasNil rest |
    parts := ((aString splitOn: $|) collect: [:p | p trimSeparators]) asArray.
    hasNil := parts includes: 'nil'.
    rest := parts reject: [:p | p = 'nil'].
    rest isEmpty ifTrue: [^DataError signal: 'field ' , aName , ' : type ' , aString , ' is not representable'].
    ^hasNil
      ifTrue: [DataType optional: (self dataTypeOfMembers: rest field: aName whole: aString resolver: aBlock)]
      ifFalse: [self dataTypeOfMembers: rest field: aName whole: aString resolver: aBlock]
  ]
  DataRegistry class >> dataTypeOfMembers: names field: aName whole: aString resolver: aBlock [
    | types classes |
    names size = 1 ifTrue: [^self dataTypeOfName: names first field: aName whole: aString resolver: aBlock].
    types := names collect: [:n | self dataTypeOfName: n field: aName whole: aString resolver: aBlock].
    (types allSatisfy: [:t | t isKindOf: DataObject]) ifTrue: [
      classes := OrderedCollection new.
      types do: [:t | classes addAll: t classes].
      ^DataType oneOf: classes].
    ^DataType union: types
  ]
  DataRegistry class >> dataTypeOfName: n field: aName whole: aString resolver: aBlock [
    | i base arg c |
    n = 'String' ifTrue: [^DataType string].
    n = 'Symbol' ifTrue: [^DataType symbol].
    (n = 'Integer' or: [n = 'SmallInteger']) ifTrue: [^DataType integer].
    n = 'Boolean' ifTrue: [^DataType boolean].
    n = 'Float' ifTrue: [^DataType float].
    n = 'Number' ifTrue: [^DataType number].
    i := n indexOf: $<.
    i > 0 ifTrue: [
      (n last = $>) ifFalse: [^DataError signal: 'field ' , aName , ' : type ' , aString , ' is not representable'].
      base := n copyFrom: 1 to: i - 1.
      arg := self dataTypeOf: (n copyFrom: i + 1 to: n size - 1) field: aName resolver: aBlock.
      base = 'Array' ifTrue: [^DataType arrayOf: arg].
      base = 'OrderedCollection' ifTrue: [^DataType orderedOf: arg].
      ^DataError signal: 'field ' , aName , ' : type ' , aString , ' is not representable'].
    c := aBlock value: n.
    c isNil ifTrue: [^DataError signal: 'field ' , aName , ' : type ' , aString , ' is not representable (a class must be registered first)'].
    ^DataType object: c
  ]
  "entrée par nom de classe (le format ne nomme que des classes du registre), nil sinon"
  entryNamed: aString [ ^aString isString ifTrue: [entries at: aString ifAbsent: [nil]] ifFalse: [nil] ]
  "par le nom d'abord (le cas courant), puis par le nom persistant (classe privée d'un module,
   homonyme d'une autre)"
  entryFor: aClass [
    | e |
    e := entries at: aClass name asString ifAbsent: [nil].
    (e notNil and: [e dataClass == aClass]) ifTrue: [^e].
    ^entries at: (DataClassEntry nameOf: aClass) ifAbsent: [nil]
  ]
  includes: aClass [ ^(self entryFor: aClass) notNil ]
  classes [ ^entries values collect: [:e | e dataClass] ]
  "codage : objet → données ; données → objet (vérifié)"
  encode: anObject as: aType [ ^DataEncoder new registry: self; encode: anObject as: aType ]
  decode: data as: aType [ ^DataDecoder new registry: self; decode: data as: aType ]
]

"--- encodage (producteur) : parcours selon les types, identifiants à la première rencontre"
Object subclass: DataEncoder [
  | registry ids next records objects announced |
  registry: r [ registry := r. ids := IdentityDictionary new. next := 0. records := OrderedCollection new. objects := OrderedCollection new ]
  fail: aString [ ^DataError signal: 'cannot encode: ' , aString ]
  maxString [ ^SmallInteger maxVal ]
  maxArray [ ^SmallInteger maxVal ]
  countValues: n [ ]
  encode: anObject as: aType [
    | root shapes |
    root := aType encode: anObject with: self.
    shapes := self shapes.
    ^{#graph. root. records asArray. shapes. self descriptionsFor: shapes}
  ]
  "{'Classe'. noms des champs déclarés. …} des classes de shapes"
  descriptionsFor: shapes [
    | r |
    r := OrderedCollection new.
    1 to: shapes size by: 2 do: [:i | r add: (shapes at: i); add: (registry entryNamed: (shapes at: i)) fieldNames].
    ^r asArray
  ]
  "classes déjà annoncées sur un canal ordonné (Set de noms, complété par cet encodage)"
  announced: aSet [ announced := aSet ]
  "{'Classe'. empreinte. …} des classes des enregistrements, une fois chacune, dans l'ordre de
   première rencontre (sans celles déjà annoncées)"
  shapes [
    | seen r |
    seen := Set new. r := OrderedCollection new.
    records do: [:rec | | n |
      n := rec at: 3.
      ((seen includes: n) or: [announced notNil and: [announced includes: n]]) ifFalse: [
        seen add: n.
        r add: n; add: (registry entryNamed: n) shapeHash]].
    announced isNil ifFalse: [announced addAll: seen].
    ^r asArray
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
    records add: (Array with: #obj with: id with: e key with: vals).
    objects add: v.
    m := ObjectMirror on: v.
    "les champs après l'enregistrement de l'identifiant : les cycles deviennent des références ;
     variante cachée d'un composite (vraie classe différente de celle de l'entrée) : par nom"
    v basicClass == e dataClass
      ifTrue: [e fields doWithIndex: [:a :i | vals at: i put: (a value encode: (m fieldAt: (e indices at: i)) with: self)]]
      ifFalse: [e fields doWithIndex: [:a :i |
        (m hasField: a key) ifFalse: [^self fail: v basicClass name , ' has no field ' , a key asString].
        vals at: i put: (a value encode: (m fieldNamed: a key) with: self)]].
    ^Array with: #ref with: id
  ]
]

"--- décodage (consommateur) : la sécurité est ici"
Object subclass: DataDecoder [
  | registry objects records count maxObjects maxValues maxString maxArray shapes verified descriptions migrating |
  registry: r [
    registry := r. objects := Dictionary new. records := OrderedCollection new. count := 0.
    maxObjects := 100000. maxValues := 1000000. maxString := 1048576. maxArray := 100000
  ]
  maxObjects: n [ maxObjects := n ]
  "classes déjà vérifiées sur un canal ordonné (Dictionary nom -> empreinte, complété ici)"
  verified: aDictionary [ verified := aDictionary ]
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
    ((data isKindOf: Array) and: [(data size between: 3 and: 5) and: [(data at: 1) == #graph and: [(data at: 3) isKindOf: Array]]])
      ifFalse: [^self fail: 'graph expected'].
    (data at: 3) size > maxObjects ifTrue: [^self fail: 'too many objects'].
    migrating := Dictionary new.
    data size = 5 ifTrue: [self checkDescriptions: (data at: 5)].
    data size >= 4 ifTrue: [self checkShapes: (data at: 4)].
    (data at: 3) do: [:d | self collectRecord: d].
    records do: [:r | self fill: r].
    root := aType decode: (data at: 2) with: self.
    records do: [:r | (r at: 3) after isNil ifFalse: [(r at: 3) after value: (r at: 4)]].
    records do: [:r | (r at: 3) validator isNil ifFalse: [(r at: 3) validator value: (r at: 4)]].
    "le nil (#500) : variables déclarées sans nil d'une classe <initStrict> (aucun constructeur ne
     les a affectées)"
    records do: [:r | | n |
      n := registry initRequirement missingIn: (r at: 4).
      n isNil ifFalse: [^self fail: 'field ' , n , ' of ' , (r at: 4) class name , ' is nil']].
    ^root
  ]
  "plafond du nombre de valeurs (champs et éléments), compté pendant le décodage"
  countValues: n [
    count := count + n.
    count > maxValues ifTrue: [self fail: 'too many values']
  ]
  "formes annoncées : chaque classe déclarée chez nous de la même façon (même empreinte) ; ensuite
   tout enregistrement doit être d'une classe annoncée"
  checkShapes: anArray [
    | e |
    ((anArray isKindOf: Array) and: [anArray size even and: [anArray size // 2 <= maxObjects]])
      ifFalse: [^self fail: 'bad shapes'].
    shapes := Set new.
    1 to: anArray size by: 2 do: [:i | | n h |
      n := anArray at: i. h := anArray at: i + 1.
      (n isString and: [h isString and: [n isSymbol not and: [h size = 32]]]) ifFalse: [^self fail: 'bad shapes'].
      e := registry entryNamed: n.
      e isNil ifTrue: [^self fail: 'class not accepted: ' , n printString].
      e shapeHash = h
        ifTrue: [verified isNil ifFalse: [verified at: n put: h]]
        ifFalse: [| names |
          names := descriptions isNil ifTrue: [nil] ifFalse: [descriptions at: n ifAbsent: [nil]].
          (self migrate: n entry: e names: names hash: h)
            ifFalse: [^self fail: 'shape mismatch for ' , n , ' (declared differently by the producer)'].
          "sur un canal : la migration vaut pour les graphes suivants de cette classe"
          verified isNil ifFalse: [verified at: n put: {h. names}]].
      shapes add: n]
  ]
  "descriptions annoncées : {'Classe'. {noms}. …}, bornées"
  checkDescriptions: anArray [
    ((anArray isKindOf: Array) and: [anArray size even and: [anArray size // 2 <= maxObjects]])
      ifFalse: [^self fail: 'bad descriptions'].
    descriptions := Dictionary new.
    1 to: anArray size by: 2 do: [:i | | n names |
      n := anArray at: i. names := anArray at: i + 1.
      ((n isString and: [n isSymbol not]) and: [(names isKindOf: Array) and: [names size <= 1024
        and: [names allSatisfy: [:x | x class == String and: [x size <= 256]]]]])
        ifFalse: [^self fail: 'bad descriptions'].
      descriptions at: n put: names]
  ]
  "migrations de la classe de l'entrée e depuis la forme décrite (noms, empreinte h de la
   déclaration du producteur) vers sa déclaration ; vrai s'il y en a un chemin (noté dans migrating)"
  migrate: aName entry: e names: names hash: h [
    | m |
    "sans les noms, on ne saurait pas ranger les valeurs : il faut la description"
    names isNil ifTrue: [^false].
    m := ShapeMigrator for: e dataClass target: e fieldNames.
    "mêmes champs, types différents : pas de migration implicite (le refus reste)"
    ((m pathFrom: names hash: h) ifNil: [#()]) isEmpty ifTrue: [^false].
    migrating at: aName put: {names. h. m}.
    ^true
  ]
  "classe annoncée par ce graphe, ou déjà vérifiée sur le canal (et toujours déclarée de même, ou
   migrée de même)"
  hasShape: aName entry: e [
    | v |
    (shapes includes: aName) ifTrue: [^true].
    verified isNil ifTrue: [^false].
    v := verified at: aName ifAbsent: [nil].
    v = e shapeHash ifTrue: [^true].
    ^(v isKindOf: Array) and: [self migrate: aName entry: e names: (v at: 2) hash: (v at: 1)]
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
    (shapes isNil or: [self hasShape: (d at: 3) entry: e]) ifFalse: [^self fail: 'class without shape: ' , (d at: 3)].
    (d at: 4) size = ((migrating at: (d at: 3) ifAbsent: [nil]) ifNil: [e fields size] ifNotNil: [:mg | (mg at: 1) size])
      ifFalse: [^self fail: 'bad field count for ' , (d at: 3)].
    objects at: id put: (ObjectMirror newInstanceOf: e dataClass) reflectee.
    records add: (Array with: id with: d with: e with: (objects at: id))
  ]
  "champs d'un objet, décodés selon leurs types"
  fill: r [
    | d e m mg |
    d := r at: 2. e := r at: 3.
    mg := migrating at: (d at: 3) ifAbsent: [nil].
    mg isNil ifFalse: [^self fill: r migrating: mg].
    self countValues: e fields size.
    m := ObjectMirror on: (r at: 4).
    e fields doWithIndex: [:a :i | m fieldAt: (e indices at: i) put: (a value decode: ((d at: 4) at: i) with: self)]
  ]
  "forme du producteur migrée : valeurs décodées sans type, migrées, vérifiées par nos types"
  fill: r migrating: mg [
    | d e m raw vals |
    d := r at: 2. e := r at: 3.
    raw := d at: 4.
    self countValues: raw size.
    vals := [(mg at: 3) migrate: (raw collect: [:x | self decodeGeneric: x]) names: (mg at: 1) hash: (mg at: 2)]
      on: MigrationError do: [:ex | ^self fail: ex messageText].
    vals isNil ifTrue: [^self fail: 'shape mismatch for ' , (d at: 3)].
    m := ObjectMirror on: (r at: 4).
    e fields doWithIndex: [:a :i | m fieldAt: (e indices at: i) put: (a value checkValue: (vals at: i) with: self)]
  ]
  "valeur d'un champ sans type (forme migrée) : valeurs simples, référence à un objet du graphe,
   tableau ; mêmes plafonds"
  decodeGeneric: x [
    (x isNil or: [x == true or: [x == false or: [x isInteger or: [x isFloat or: [x isFraction]]]]]) ifTrue: [^x].
    x isString ifTrue: [x size > maxString ifTrue: [^self fail: 'string too long']. ^x].
    (x isKindOf: Array) ifFalse: [^self fail: 'bad value'].
    (x size = 2 and: [(x at: 1) == #ref]) ifTrue: [^self decodeObject: x as: (DataType kindOf: Object)].
    (x notEmpty and: [(x at: 1) == #arr]) ifFalse: [^self fail: 'bad value'].
    x size - 1 > maxArray ifTrue: [^self fail: 'array too long'].
    self countValues: x size - 1.
    ^(2 to: x size) collect: [:i | self decodeGeneric: (x at: i)]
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

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"le nil, étape 5 (épique #280, #500) : un objet décodé (registre de données, donc Wire et les
 conteneurs ; base objet) ne passe par aucun constructeur. Pour une classe qui demande les
 vérifications de l'initialisation (<initStrict> ou <typeStrict> dans son classTypes), chaque variable
 déclarée sans nil (<ivar: #x type: 'T'>, T sans nil, any ni unknown), hors <lateInit:>, variables
 paresseuses (lues et écrites par leur accesseur) et champs exclus par l'appelant (transitoires de la
 base objet), doit être non nil une fois l'objet décodé et migré. Lu dans le texte de classTypes
 (comme registerTyped:), sans le vérificateur : marche aussi dans le noyau réduit des conteneurs.
 Gardé par classe pour la durée de l'objet (un décodage, une session)."
Object subclass: InitRequirement [
  | cache |
  InitRequirement class >> classTypes [ <ivar: #cache type: 'IdentityDictionary'> ]
  InitRequirement class >> new [ ^super new setCache ]
  setCache [ cache := IdentityDictionary new ]
  "indices (à partir de 1) des variables requises de aClass ; vide si la classe ne le demande pas"
  requiredOf: aClass [ <args: #('Behavior') returns: 'Array<Integer>'> ^cache at: aClass ifAbsentPut: [self computeRequiredOf: aClass] ]
  computeRequiredOf: aClass [
    <args: #('Behavior') returns: 'Array<Integer>'>
    | own decl late chain k r |
    own := DataRegistry classTypesSourceOf: aClass.
    (own notNil and: [(own indexOfSubstring: '<initStrict>') > 0 or: [(own indexOfSubstring: '<typeStrict>') > 0]]) ifFalse: [^#()].
    decl := Dictionary new.
    late := Set new.
    chain := OrderedCollection new.
    k := aClass.
    [k notNil] whileTrue: [chain addFirst: k. k := k superclass].
    chain do: [:c | | src |
      DataRegistry ivarTypesIn: c into: decl.
      src := DataRegistry classTypesSourceOf: c.
      src isNil ifFalse: [self lateInitsIn: src into: late]].
    r := OrderedCollection new.
    aClass allInstVarNames doWithIndex: [:n :i | | t |
      t := decl at: n asString ifAbsent: [nil].
      (t notNil and: [(self class allowsNil: t) not and: [(late includes: n asString) not and: [(self isLazy: n in: aClass) not]]])
        ifTrue: [r add: i]].
    ^r asArray
  ]
  lateInitsIn: src into: aSet [
    <args: #('String' 'Set<String>')>
    | i |
    i := 1.
    [(i := src indexOfSubstring: '<lateInit: #' startingAt: i) > 0] whileTrue: [| j e |
      j := i + 12.
      e := j.
      [e <= src size and: [(src at: e) isLetter or: [(src at: e) isDigit or: [(src at: e) = $_]]]] whileTrue: [e := e + 1].
      aSet add: (src copyFrom: j to: e - 1).
      i := e]
  ]
  "le type écrit admet-il nil ? (| nil au premier niveau, any, unknown ; pas celui des arguments de
   type : Array<T | nil>)"
  InitRequirement class >> allowsNil: aString [
    <args: #('String') returns: 'Boolean'>
    | depth start parts |
    parts := OrderedCollection new.
    depth := 0. start := 1.
    1 to: aString size do: [:i | | ch |
      ch := aString at: i.
      ('<([{' includes: ch) ifTrue: [depth := depth + 1].
      ('>)]}' includes: ch) ifTrue: [depth := depth - 1].
      (ch = $| and: [depth = 0]) ifTrue: [parts add: (aString copyFrom: start to: i - 1) trimSeparators. start := i + 1]].
    parts add: (aString copyFrom: start to: aString size) trimSeparators.
    ^parts anySatisfy: [:p | p = 'nil' or: [p = 'any' or: [p = 'unknown' or: [p = 'UndefinedObject']]]]
  ]
  "accesseur paresseux : méthode de même nom, sans argument, qui lit et écrit la variable
   (PUSH_IVAR et STORE_IVAR de son indice, dans son code ou ses blocs)"
  isLazy: aName in: aClass [
    <args: #('String | Symbol' 'Behavior') returns: 'Boolean'>
    | m x |
    x := (aClass allInstVarNames collect: [:v | v asString]) indexOf: aName asString.
    x = 0 ifTrue: [^false].
    m := self lookup: aName asSymbol in: aClass.
    (m isNil or: [m numArgs ~= 0]) ifTrue: [^false].
    ^(self method: m uses: 6 on: x - 1) and: [self method: m uses: 10 on: x - 1]
  ]
  lookup: aSymbol in: aClass [
    <args: #('Symbol' 'Behavior') returns: 'CompiledMethod | nil'>
    | k |
    k := aClass.
    [k notNil] whileTrue: [(k includesSelector: aSymbol) ifTrue: [^k compiledMethodAt: aSymbol]. k := k superclass].
    ^nil
  ]
  method: m uses: anOp on: x [
    <args: #('CompiledMethod' 'Integer' 'Integer') returns: 'Boolean'>
    | code n pc |
    code := m instVarAt: 5. n := code size. pc := 1.
    [pc < n] whileTrue: [| op |
      op := code at: pc.
      (op = anOp and: [(code at: pc + 1) = x]) ifTrue: [^true].
      (op = 23 and: [| b | b := m literals at: (code at: pc + 1) + 1 ifAbsent: [nil]. b class == CompiledMethod and: [self method: b uses: anOp on: x]]) ifTrue: [^true].
      pc := pc + (self class lengthOf: op)].
    ^false
  ]
  "longueur d'une instruction (opcode et opérandes ; StBytecodes Kinds : 0 aucun, 1 un octet, 2
   deux, 3 adresse sur 16 bits)"
  InitRequirement class >> lengthOf: op [
    <args: #('Integer') returns: 'Integer'>
    op < 34 ifTrue: [^#(1 1 1 1 2 2 2 2 3 2 2 2 3 1 1 3 3 1 1 1 3 3 3 2 1 1 3 1 3 2 3 3 1 3) at: op + 1].
    ^3
  ]
  "première variable requise restée nil dans anObject (son nom), nil s'il n'y en a pas ; exclude :
   noms à ne pas exiger"
  missingIn: anObject except: exclude [
    <args: #('any' 'Collection<String>') returns: 'String | nil'>
    | c |
    c := anObject class.
    (self requiredOf: c) do: [:i | | n |
      n := (c allInstVarNames at: i) asString.
      ((anObject instVarAt: i) isNil and: [(exclude includes: n) not]) ifTrue: [^n]].
    ^nil
  ]
  missingIn: anObject [ <args: #('any') returns: 'String | nil'> ^self missingIn: anObject except: #() ]
]

"requires: Array ClassShape Collection CompiledMethod Dictionary Error IdentityDictionary LiveObjectMirror
  MigrationError Object ObjectMirror OrderedCollection Set ShapeMigrator SmallInteger String Symbol
  WriteStream"
