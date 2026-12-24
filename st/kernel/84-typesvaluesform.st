"Les types comme valeurs, étape 7 (#244) : formulaires générés depuis les types des champs.

   f := TypedForm for: Account.                  nouveau compte (Account build:)
   f := TypedForm for: unCompte.                 copie modifiée (unCompte with:)
   f text: '42' for: 'balance'.                  saisie, en texte
   f errorOf: 'balance'                          nil, ou le message (« nombre attendu », « … au lieu de T »)
   f apply                                       l'objet construit, ou BuildError
   f dialog                                      FormDialog (console et IHM native) ; OK rend l'objet

 Un champ par variable déclarée (<ivar: #x type: 'T'>, BuildShape de 84-typesvaluesbuild.st), dans
 l'ordre ; son genre vient du type :
   #text    String, Symbol                       le texte
   #number  Integer, Float, Number…              un nombre écrit (entier, décimal)
   #check   Boolean                              true ou false (case à cocher)
   #list    Array<String | Symbol | nombres>     éléments séparés par des blancs ou des virgules
   #form    classe aux champs déclarés           sous-formulaire (subformOf:)
   #json    tout autre type                      la valeur en JSON, décodée par le type (étape 1)
 Un type « T | nil » ajoute une case « vide » : un texte vide vaut nil. La saisie est validée par
 includes: (types raffinés compris : « prédicat faux ») ; apply passe par build: / with:, qui
 vérifient tout de nouveau (champs obligatoires, invariant validate)."

Object subclass: TypedFormField [
  | name type base kind nullable |
  TypedFormField class >> name: aString type: aType [ ^self new setName: aString type: aType ]
  setName: aString type: aType [
    name := aString. type := aType.
    nullable := aType includesNil.
    "un type raffiné garde son prédicat (« where » porte sur toute l'union, nil compris)"
    base := (nullable and: [aType isRefined not]) ifTrue: [aType withoutNil] ifFalse: [aType].
    kind := self kindOf: base
  ]
  name [ ^name ]
  type [ ^type ]
  "le type sans nil"
  base [ ^base ]
  kind [ ^kind ]
  isNullable [ ^nullable ]
  label [ ^name ]
  "genre de saisie d'un type (sans nil)"
  kindOf: t [
    | n |
    t isRefined ifTrue: [^self kindOf: t base withoutNil].
    (t isRef and: [t typeArguments isEmpty]) ifTrue: [
      n := t name.
      (#('String' 'Symbol') includes: n) ifTrue: [^#text].
      (#('Integer' 'SmallInteger' 'LargePositiveInteger' 'LargeNegativeInteger' 'Float' 'SmallFloat64' 'Number' 'Fraction') includes: n) ifTrue: [^#number].
      n = 'Boolean' ifTrue: [^#check].
      ((TypeEnvironment live liveClassNamed: n) ifNotNil: [:c | (BuildShape of: c) fields notEmpty] ifNil: [false]) ifTrue: [^#form]].
    (t isRef and: [(#('Array' 'OrderedCollection') includes: t name) and: [t typeArguments size = 1
      and: [#(#text #number) includes: (self kindOf: t typeArguments first)]]]) ifTrue: [^#list].
    ^#json
  ]
  "le texte d'une valeur dans ce champ"
  textOf: v [
    v isNil ifTrue: [^''].
    kind == #text ifTrue: [^v asString].
    kind == #number ifTrue: [^v printString].
    kind == #check ifTrue: [^v printString].
    kind == #list ifTrue: [^(v inject: '' into: [:a :x | a isEmpty ifTrue: [self itemText: x] ifFalse: [a , ' ' , (self itemText: x)]])].
    kind == #form ifTrue: [^''].
    ^[base toJson: v] on: Error do: [:e | '']
  ]
  itemText: x [ ^x isString ifTrue: [x asString] ifFalse: [x printString] ]
  "la valeur écrite dans aString : {true. valeur} ou {false. message}"
  read: aString [
    | s v |
    s := aString trimSeparators.
    (s isEmpty and: [nullable]) ifTrue: [^(type includes: nil) ifTrue: [{true. nil}] ifFalse: [{false. self outOfType: nil}]].
    v := self readValue: s as: base kind: kind.
    (v at: 1) ifFalse: [^v].
    ^(type includes: (v at: 2))
      ifTrue: [v]
      ifFalse: [{false. self outOfType: (v at: 2)}]
  ]
  outOfType: v [
    (base isRefined and: [base base includes: v]) ifTrue: [^'prédicat faux : ' , base source].
    ^(TypeConformance describeValue: v) , ' au lieu de ' , type printString
  ]
  readValue: s as: t kind: k [
    | n |
    k == #text ifTrue: [^{true. (self baseName: t) = 'Symbol' ifTrue: [s asSymbol] ifFalse: [s]}].
    k == #number ifTrue: [
      n := TypeConversion numberIn: s.
      n isNil ifTrue: [^{false. 'nombre attendu'}].
      ((self baseName: t) = 'Float' and: [n isInteger]) ifTrue: [n := n asFloat].
      ^{true. n}].
    k == #check ifTrue: [
      s = 'true' ifTrue: [^{true. true}].
      s = 'false' ifTrue: [^{true. false}].
      ^{false. 'true ou false attendu'}].
    k == #list ifTrue: [| items et ek r |
      et := (t isRefined ifTrue: [t base withoutNil] ifFalse: [t]) typeArguments first.
      ek := self kindOf: et.
      items := (s copyReplacing: $, with: $ ) substrings.
      r := items collect: [:x | self readValue: x as: et kind: ek].
      (r detect: [:x | (x at: 1) not] ifNone: [nil]) ifNotNil: [:bad | ^bad].
      ^{true. (r collect: [:x | x at: 2]) asArray}].
    k == #form ifTrue: [^{false. 'sous-formulaire'}].
    ^[{true. t fromJson: s}] on: Error do: [:e | {false. e messageText}]
  ]
  baseName: t [ ^t isRefined ifTrue: [self baseName: t base withoutNil] ifFalse: [t isRef ifTrue: [t name] ifFalse: ['']] ]
]

Object subclass: TypedForm [
  | formClass object shape fields texts subforms touched |
  TypedForm class >> for: aClassOrObject [
    ^aClassOrObject isClass
      ifTrue: [self new setClass: aClassOrObject object: nil]
      ifFalse: [self new setClass: aClassOrObject class object: aClassOrObject]
  ]
  setClass: aClass object: anObject [
    | values |
    formClass := aClass. object := anObject. touched := false.
    shape := BuildShape of: aClass.
    shape fields isEmpty ifTrue: [^BuildError new signal: aClass name , ' : aucun champ déclaré (<ivar: #x type: ''T''>)'].
    fields := (shape fields collect: [:n | TypedFormField name: n type: (shape typeOf: n)]) asArray.
    texts := Dictionary new.
    subforms := Dictionary new.
    values := anObject isNil ifTrue: [Dictionary new] ifFalse: [shape valuesOf: anObject].
    fields do: [:f | | v |
      v := values at: f name ifAbsent: [(shape hasDefault: f name) ifTrue: [shape defaultOf: f name] ifFalse: [nil]].
      f kind == #form
        ifTrue: [subforms at: f name put: (v isNil
          ifTrue: [TypedForm for: (TypeEnvironment live liveClassNamed: f base name)]
          ifFalse: [TypedForm for: v])]
        ifFalse: [texts at: f name put: (f textOf: v)]]
  ]
  "message si v ne va pas dans la variable d'instance de rang k de aClass (déclarée), sinon nil"
  TypedForm class >> errorOf: v field: k of: aClass [
    | names sh n t |
    names := aClass allInstVarNames.
    (k between: 1 and: names size) ifFalse: [^nil].
    n := (names at: k) asString.
    sh := [BuildShape of: aClass] on: Error do: [:e | e return: nil].
    (sh isNil or: [(sh includesField: n) not]) ifTrue: [^nil].
    t := sh typeOf: n.
    ^(t includes: v) ifTrue: [nil] ifFalse: [n , ' : ' , ((TypedFormField name: n type: t) outOfType: v)]
  ]
  formClass [ ^formClass ]
  object [ ^object ]
  fields [ ^fields ]
  field: aName [ ^fields detect: [:f | f name = aName asString] ifNone: [BuildError new signal: formClass name , ' : pas de champ ' , aName asString] ]
  textOf: aName [ ^texts at: (self field: aName) name ifAbsent: [''] ]
  text: aString for: aName [ texts at: (self field: aName) name put: aString. touched := true ]
  "rien n'a été saisi (ni dans un sous-formulaire) : un sous-formulaire « | nil » laissé tel quel vaut nil"
  isUntouched [ ^touched not and: [subforms allSatisfy: [:f | f isUntouched]] ]
  "un champ « | nil » vidé"
  clear: aName [ self text: '' for: aName ]
  subformOf: aName [ ^subforms at: (self field: aName) name ]
  "valeur du champ ({true. v} ou {false. message})"
  readField: f [
    f kind == #form ifTrue: [| sub |
      sub := subforms at: f name.
      (f isNullable and: [sub object isNil and: [sub isUntouched]]) ifTrue: [^{true. nil}].
      ^[{true. sub apply}] on: BuildError do: [:e | e return: {false. e messageText}]].
    ^f read: (texts at: f name ifAbsent: [''])
  ]
  valueOf: aName [ | r | r := self readField: (self field: aName). ^(r at: 1) ifTrue: [r at: 2] ifFalse: [nil] ]
  errorOf: aName [ | r | r := self readField: (self field: aName). ^(r at: 1) ifTrue: [nil] ifFalse: [r at: 2] ]
  "champ -> message, pour chaque saisie refusée"
  errors [
    | d |
    d := Dictionary new.
    fields do: [:f | (self errorOf: f name) ifNotNil: [:m | d at: f name put: m]].
    ^d
  ]
  isValid [ ^self errors isEmpty ]
  "l'objet : construit (formulaire d'une classe) ou copie modifiée ; BuildError qui nomme le champ"
  apply [
    | vals fill |
    vals := OrderedCollection new.
    fields do: [:f | | r |
      r := self readField: f.
      (r at: 1) ifFalse: [^(BuildError class: formClass field: f name text: f name , ' : ' , (r at: 2) problem: (r at: 2)) signal].
      vals add: f name -> (r at: 2)].
    fill := [:b | vals do: [:a | b set: a key asSymbol to: a value]].
    ^object isNil ifTrue: [formClass build: fill] ifFalse: [object with: fill]
  ]
  "--- dialogue (93-dialogs.st) : un champ de saisie par champ (une case pour un booléen, une case
   « vide » pour un champ | nil, un bouton qui ouvre le sous-formulaire) ; OK rend l'objet, une
   saisie invalide garde le dialogue ouvert avec son message"
  dialog [
    | d |
    d := TypedFormDialog typedTitle: formClass name.
    d form: self.
    fields do: [:f | d addField: f].
    ^d
  ]
]

"DSL typé relu sans exécution : la forme écrite d'un objet aux champs déclarés,
   Account build: [:b | b owner: 'Alice'; balance: 30; tags: #(#vip)]
 analysée (StParser) et appliquée par build: ; seuls les messages des champs sur des valeurs
 littérales (nombres, chaînes, symboles, tableaux littéraux et {…} de littéraux, nil, true, false)
 sont acceptés : un texte venu d'ailleurs ne peut rien exécuter. Toute autre forme, comme une valeur
 hors de son type, lève BuildError."
Object subclass: TypedReader [
  | shape budget |
  "l'objet écrit dans aString, de la classe aClass"
  TypedReader class >> read: aString as: aClass [ ^self new setClass: aClass; read: aString ]
  "la forme canonique (relue par read:as:)"
  TypedReader class >> dslStringOf: anObject [
    | sh vals w first |
    sh := BuildShape of: anObject class.
    vals := sh valuesOf: anObject.
    w := WriteStream on: (String new: 64).
    w nextPutAll: anObject class name; nextPutAll: ' build: [:b | b'.
    first := true.
    sh fields do: [:n | | v |
      v := vals at: n.
      v isNil ifFalse: [
        first ifFalse: [w nextPut: $;].
        first := false.
        w space; nextPutAll: n; nextPutAll: ': '; nextPutAll: (self literalText: v)]].
    w nextPut: $].
    ^w contents
  ]
  TypedReader class >> literalText: v [
    (v isString and: [v isSymbol not]) ifTrue: [^v quotedLiteral].
    v isSymbol ifTrue: [^v printString].
    v isArray ifTrue: [^(v inject: '#(' into: [:a :x | a , (a = '#(' ifTrue: [''] ifFalse: [' ']) , (self literalText: x)]) , ')'].
    ^v printString
  ]
  setClass: aClass [ shape := BuildShape of: aClass. budget := 10000 ]
  fail: aString at: aNode [
    ^(BuildError class: shape buildClass field: nil
      text: 'ligne ' , ((aNode isNil or: [aNode line isNil]) ifTrue: [0] ifFalse: [aNode line]) printString , ' : ' , aString) signal
  ]
  read: aString [
    | tree stmts m blk name vals |
    aString isString ifFalse: [^self fail: 'texte attendu' at: nil].
    tree := [StParser parseDoIt: aString] on: StParseError do: [:e | e return: (self fail: e messageText at: nil)].
    stmts := tree body statements.
    stmts size = 1 ifFalse: [^self fail: shape buildClass name , ' build: [:b | …] attendu' at: nil].
    m := stmts first.
    (m isMessage and: [m selector == #build: and: [m receiver isVariable and: [m receiver name asString = shape buildClass name asString]]])
      ifFalse: [^self fail: shape buildClass name , ' build: [:b | …] attendu' at: m].
    blk := m arguments first.
    (blk isBlock and: [blk arguments size = 1 and: [blk body temporaries isEmpty]]) ifFalse: [^self fail: 'bloc [:b | …] attendu' at: blk].
    name := blk arguments first.
    name isString ifFalse: [name := name name].
    vals := OrderedCollection new.
    blk body statements do: [:st |
      (st isCascade ifTrue: [st messages] ifFalse: [{st}]) do: [:msg | self field: msg receiver: name asString into: vals]].
    ^shape buildClass build: [:b | vals do: [:a | b set: a key asSymbol to: a value]]
  ]
  field: msg receiver: name into: vals [
    | sel n |
    budget := budget - 1. budget < 0 ifTrue: [^self fail: 'texte trop grand' at: msg].
    (msg isMessage and: [msg receiver isVariable and: [msg receiver name asString = name]]) ifFalse: [^self fail: 'message à ' , name , ' attendu' at: msg].
    sel := msg selector asString.
    n := sel copyFrom: 1 to: sel size - 1.
    ((sel endsWith: ':') and: [msg arguments size = 1 and: [shape includesField: n]]) ifFalse: [^self fail: 'champ inconnu : ' , sel at: msg].
    vals add: n -> (self valueOf: msg arguments first depth: 0)
  ]
  valueOf: aNode depth: d [
    | v |
    d > 32 ifTrue: [^self fail: 'littéral trop profond' at: aNode].
    budget := budget - 1. budget < 0 ifTrue: [^self fail: 'texte trop grand' at: aNode].
    aNode isLiteral ifTrue: [^aNode isLiteralArray ifTrue: [aNode literalArrayValue] ifFalse: [aNode value]].
    aNode isVariable ifTrue: [
      v := aNode name asString.
      v = 'nil' ifTrue: [^nil]. v = 'true' ifTrue: [^true]. v = 'false' ifTrue: [^false]].
    aNode isBrace ifTrue: [^(aNode elements collect: [:e | self valueOf: e depth: d + 1]) asArray].
    ^self fail: 'littéral attendu' at: aNode
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array BuildError BuildShape Dictionary Error Object OrderedCollection StParseError StParser String
  TypeConformance TypeConversion TypeEnvironment TypedFormDialog WriteStream"
