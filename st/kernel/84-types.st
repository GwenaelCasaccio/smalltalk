"Typage structurel graduel, étape 2 : le langage des types. Un type s'écrit dans une chaîne (pragmas
 <arg: #x type: '…'>, <returns: '…'>, déclarations) ; TypeParser le lit en un TyType :
   any unknown never nil self      types spéciaux (any : on ne vérifie pas ; unknown : le plus large,
   instance                        sûr ; never : ne rend pas la main ; nil : la seule valeur nil ;
                                   self : le receveur ; instance : une instance de la classe du
                                   receveur, pour les méthodes de classe : new -> instance)
   Integer   Array<T>   Dictionary<K, V>          classe ou protocole nommé, avec arguments
   T | nil   A | B | C                            union (aplatie, sans doublon, triée, nil à la fin)
   [:Integer :T | Boolean]   [String]             bloc : types des arguments, type du résultat
   { size -> Integer; at: Integer -> T }          protocole anonyme (signatures de messages)
   (T | nil)                                      parenthèses
   Integer class                                  côté classe (la classe elle-même)
 Signature d'un message (TySig, TypeParser parseSignature:) : `size -> Integer`,
 `+ Number -> Number`, `at: Integer put: T -> T` ; `-> R` omis : any.
 Un nom (TyRef) n'est pas résolu ici : classe, protocole ou paramètre de type selon la portée
 (étape 3). Égalité structurelle par l'écriture canonique (printString)."

Error subclass: TypeSyntaxError [
  | position |
  position [ ^position ]
  position: n [ position := n ]
]

Object subclass: TyType [
  isAny [ ^false ]
  isUnknown [ ^false ]
  isNever [ ^false ]
  isNilType [ ^false ]
  isSelfType [ ^false ]
  isInstanceType [ ^false ]
  isRef [ ^false ]
  isUnion [ ^false ]
  isBlockType [ ^false ]
  isProtocol [ ^false ]
  isMeta [ ^false ]
  isType [ ^true ]
  "membres d'une union (soi-même pour un autre type)"
  members [ ^{self} ]
  "écriture canonique"
  printOn: aStream [ self printTypeOn: aStream ]
  printTypeOn: aStream [ ^self subclassResponsibility ]
  "écriture dans un argument de bloc ou de signature (union entre parenthèses)"
  printAtomOn: aStream [ self printTypeOn: aStream ]
  typeString [ ^self printString ]
  = other [ ^(other isKindOf: TyType) and: [self printString = other printString] ]
  hash [ ^self printString hash ]
  "union de deux types"
  | other [ ^TyType union: {self. other} ]
  "type sans nil (rétrécissement après isNil ifFalse:)"
  withoutNil [ ^self ]
  includesNil [ ^false ]

  TyType class >> any [ ^TyAny default ]
  TyType class >> unknown [ ^TyUnknown default ]
  TyType class >> never [ ^TyNever default ]
  TyType class >> nilType [ ^TyNil default ]
  TyType class >> selfType [ ^TySelf default ]
  TyType class >> instanceType [ ^TyInstance default ]
  TyType class >> named: aString [ ^TyRef name: aString args: #() ]
  TyType class >> named: aString args: types [ ^TyRef name: aString args: types ]
  TyType class >> block: argTypes result: aType [ ^TyBlock args: argTypes result: aType ]
  "union normalisée : aplatie, sans doublon ni never ; any ou unknown l'absorbent ; vide = never ;
   un seul membre = lui-même ; ordre : écriture canonique, nil à la fin"
  TyType class >> union: types [
    | flat seen hasAny hasUnknown hasNil sorted |
    flat := OrderedCollection new.
    seen := Set new.
    hasAny := false. hasUnknown := false. hasNil := false.
    types do: [:t | t members do: [:m |
      m isAny ifTrue: [hasAny := true].
      m isUnknown ifTrue: [hasUnknown := true].
      m isNilType ifTrue: [hasNil := true].
      (m isAny or: [m isUnknown or: [m isNilType or: [m isNever]]]) ifFalse: [
        (seen includes: m printString) ifFalse: [seen add: m printString. flat add: m]]]].
    hasAny ifTrue: [^self any].
    hasUnknown ifTrue: [^self unknown].
    sorted := (flat asArray sort: [:a :b | a printString <= b printString]; yourself) asOrderedCollection.
    hasNil ifTrue: [sorted add: self nilType].
    sorted isEmpty ifTrue: [^self never].
    sorted size = 1 ifTrue: [^sorted first].
    ^TyUnion new setMembers: sorted asArray
  ]
  "lit un type écrit (TypeSyntaxError si le texte est invalide)"
  TyType class >> fromString: aString [ ^TypeParser parse: aString ]
]

TyType subclass: TyAny [
  Default := nil.
  TyAny class >> default [ ^Default ifNil: [Default := self new] ]
  isAny [ ^true ]
  printTypeOn: aStream [ aStream nextPutAll: 'any' ]
]

TyType subclass: TyUnknown [
  Default := nil.
  TyUnknown class >> default [ ^Default ifNil: [Default := self new] ]
  isUnknown [ ^true ]
  printTypeOn: aStream [ aStream nextPutAll: 'unknown' ]
]

TyType subclass: TyNever [
  Default := nil.
  TyNever class >> default [ ^Default ifNil: [Default := self new] ]
  isNever [ ^true ]
  printTypeOn: aStream [ aStream nextPutAll: 'never' ]
]

TyType subclass: TyNil [
  Default := nil.
  TyNil class >> default [ ^Default ifNil: [Default := self new] ]
  isNilType [ ^true ]
  includesNil [ ^true ]
  withoutNil [ ^TyType never ]
  printTypeOn: aStream [ aStream nextPutAll: 'nil' ]
]

"le type du receveur (la classe où la méthode est définie, ou une sous-classe)"
TyType subclass: TySelf [
  Default := nil.
  TySelf class >> default [ ^Default ifNil: [Default := self new] ]
  isSelfType [ ^true ]
  printTypeOn: aStream [ aStream nextPutAll: 'self' ]
]

"une instance de la classe du receveur (côté classe : new -> instance)"
TyType subclass: TyInstance [
  Default := nil.
  TyInstance class >> default [ ^Default ifNil: [Default := self new] ]
  isInstanceType [ ^true ]
  printTypeOn: aStream [ aStream nextPutAll: 'instance' ]
]

"nom (classe, protocole ou paramètre de type) avec ses arguments"
TyType subclass: TyRef [
  | name args |
  TyRef class >> name: aString args: types [ ^self new setName: aString args: types ]
  setName: aString args: types [ name := aString asString. args := types asArray ]
  name [ ^name ]
  args [ ^args ]
  isRef [ ^true ]
  printTypeOn: aStream [
    aStream nextPutAll: name.
    args isEmpty ifFalse: [
      aStream nextPut: $<.
      args doWithIndex: [:t :i | i > 1 ifTrue: [aStream nextPutAll: ', ']. t printTypeOn: aStream].
      aStream nextPut: $>]
  ]
]

"côté classe : Integer class (le type de la classe Integer elle-même)"
TyType subclass: TyMeta [
  | instanceType |
  TyMeta class >> of: aRef [ ^self new setInstanceType: aRef ]
  setInstanceType: aRef [ instanceType := aRef ]
  instanceType [ ^instanceType ]
  name [ ^instanceType name ]
  isMeta [ ^true ]
  printTypeOn: aStream [ instanceType printTypeOn: aStream. aStream nextPutAll: ' class' ]
]

TyType subclass: TyUnion [
  | members |
  setMembers: types [ members := types ]
  members [ ^members ]
  isUnion [ ^true ]
  includesNil [ ^members anySatisfy: [:m | m isNilType] ]
  withoutNil [ ^TyType union: (members reject: [:m | m isNilType]) ]
  printTypeOn: aStream [ members doWithIndex: [:t :i | i > 1 ifTrue: [aStream nextPutAll: ' | ']. t printTypeOn: aStream] ]
  printAtomOn: aStream [ aStream nextPut: $(. self printTypeOn: aStream. aStream nextPut: $) ]
]

"bloc : [:A :B | R] ; sans argument : [R]"
TyType subclass: TyBlock [
  | args result |
  TyBlock class >> args: types result: aType [ ^self new setArgs: types result: aType ]
  setArgs: types result: aType [ args := types asArray. result := aType ]
  args [ ^args ]
  result [ ^result ]
  numArgs [ ^args size ]
  isBlockType [ ^true ]
  printTypeOn: aStream [
    aStream nextPut: $[.
    args do: [:t | aStream nextPut: $:. t printAtomOn: aStream. aStream space].
    args isEmpty ifFalse: [aStream nextPutAll: '| '].
    result printTypeOn: aStream.
    aStream nextPut: $]
  ]
]

"paramètre de type : nom, borne (type, nil : aucune) ; écrit `T` ou `T: Magnitude`"
Object subclass: TyParam [
  | name bound |
  TyParam class >> name: aString bound: aType [ ^self new setName: aString bound: aType ]
  setName: aString bound: aType [ name := aString asString. bound := aType ]
  name [ ^name ]
  bound [ ^bound ]
  printOn: aStream [ aStream nextPutAll: name. bound isNil ifFalse: [aStream nextPutAll: ': '. bound printTypeOn: aStream] ]
]

"signature d'un message : paramètres de type (génériques de la méthode), sélecteur, types des
 arguments, type du résultat ; `<R> collect: [:T | R] -> Array<R>`"
Object subclass: TySig [
  | selector args result params |
  TySig class >> selector: aSymbol args: types result: aType [ ^self new setSelector: aSymbol args: types result: aType ]
  TySig class >> params: someParams selector: aSymbol args: types result: aType [ ^(self new setSelector: aSymbol args: types result: aType) params: someParams; yourself ]
  setSelector: aSymbol args: types result: aType [ selector := aSymbol asSymbol. args := types asArray. result := aType. params := #() ]
  selector [ ^selector ]
  args [ ^args ]
  result [ ^result ]
  "paramètres de type de la méthode (TyParam)"
  params [ ^params ]
  params: someParams [ params := someParams asArray ]
  paramNames [ ^params collect: [:p | p name] ]
  isGeneric [ ^params notEmpty ]
  numArgs [ ^args size ]
  keywords [
    | r s |
    r := OrderedCollection new.
    s := WriteStream on: String new.
    selector do: [:ch | s nextPut: ch. ch = $: ifTrue: [r add: s contents. s := WriteStream on: String new]].
    ^r asArray
  ]
  printOn: aStream [
    params isEmpty ifFalse: [
      aStream nextPut: $<.
      params doWithIndex: [:p :i | i > 1 ifTrue: [aStream nextPutAll: ', ']. aStream print: p].
      aStream nextPutAll: '> '].
    args isEmpty
      ifTrue: [aStream nextPutAll: selector]
      ifFalse: [
        (selector last = $:)
          ifTrue: [self keywords doWithIndex: [:k :i | i > 1 ifTrue: [aStream space]. aStream nextPutAll: k; space. (args at: i) printAtomOn: aStream]]
          ifFalse: [aStream nextPutAll: selector; space. args first printAtomOn: aStream]].
    aStream nextPutAll: ' -> '.
    result printTypeOn: aStream
  ]
  = other [ ^(other isKindOf: TySig) and: [self printString = other printString] ]
  hash [ ^self printString hash ]
]

"protocole anonyme : { size -> Integer; at: Integer -> T } (signatures triées par sélecteur)"
TyType subclass: TyProtocol [
  | sigs |
  TyProtocol class >> sigs: aCollection [ ^self new setSigs: aCollection ]
  setSigs: aCollection [ sigs := (aCollection asArray copy sort: [:a :b | a selector <= b selector]; yourself) ]
  sigs [ ^sigs ]
  sigFor: aSymbol [ ^sigs detect: [:s | s selector == aSymbol] ifNone: [nil] ]
  isProtocol [ ^true ]
  printTypeOn: aStream [
    sigs isEmpty ifTrue: [^aStream nextPutAll: '{}'].
    aStream nextPutAll: '{ '.
    sigs doWithIndex: [:s :i | i > 1 ifTrue: [aStream nextPutAll: '; ']. aStream print: s].
    aStream nextPutAll: ' }'
  ]
]

"--- lecture des types écrits"
Object subclass: TypeParser [
  | src pos kind text start |
  TypeParser class >> parse: aString [ ^self new setSource: aString; parseWhole ]
  TypeParser class >> parseSignature: aString [ ^self new setSource: aString; parseWholeSignature ]
  "nil si le texte est invalide"
  TypeParser class >> parseOrNil: aString [ ^[self parse: aString] on: TypeSyntaxError do: [:e | nil] ]
  TypeParser class >> reservedNames [ ^#('any' 'unknown' 'never' 'nil' 'self' 'instance') ]
  setSource: aString [ src := aString asString. pos := 1. self next ]
  fail: aString [ ^(TypeSyntaxError new) position: start; signal: aString , ' (position ' , start printString , ' in ' , src printString , ')' ]
  binaryChars [ ^'+-*/\<>=~@%&?,|' ]
  "--- jetons : #ident #keyword (at:) #arrow (->) #eof, ou le caractère de ponctuation lui-même"
  next [
    | c |
    [pos <= src size and: [(src at: pos) isSeparator]] whileTrue: [pos := pos + 1].
    start := pos.
    pos > src size ifTrue: [kind := #eof. text := ''. ^self].
    c := src at: pos.
    (c isLetter or: [c = $_]) ifTrue: [
      [pos <= src size and: [(src at: pos) isLetter or: [(src at: pos) isDigit or: [(src at: pos) = $_]]]] whileTrue: [pos := pos + 1].
      (pos <= src size and: [(src at: pos) = $:])
        ifTrue: [pos := pos + 1. kind := #keyword]
        ifFalse: [kind := #ident].
      text := src copyFrom: start to: pos - 1.
      ^self].
    (c = $- and: [pos < src size and: [(src at: pos + 1) = $>]]) ifTrue: [pos := pos + 2. kind := #arrow. text := '->'. ^self].
    pos := pos + 1.
    kind := c.
    text := String with: c
  ]
  expect: aChar [ kind = aChar ifFalse: [^self fail: '''' , (String with: aChar) , ''' expected']. self next ]
  parseWhole [
    | t |
    t := self parseType.
    kind == #eof ifFalse: [^self fail: 'end of type expected'].
    ^t
  ]
  parseWholeSignature [
    | s |
    s := self parseSignature.
    kind == #eof ifFalse: [^self fail: 'end of signature expected'].
    ^s
  ]
  "union"
  parseType [
    | ts |
    ts := OrderedCollection with: self parsePrimary.
    [kind = $|] whileTrue: [self next. ts add: self parsePrimary].
    ^ts size = 1 ifTrue: [ts first] ifFalse: [TyType union: ts]
  ]
  parsePrimary [
    | t |
    kind = $( ifTrue: [self next. t := self parseType. self expect: $). ^t].
    kind = $[ ifTrue: [self next. ^self parseBlockRest].
    kind = ${ ifTrue: [self next. ^self parseProtocolRest].
    kind == #ident ifTrue: [^self parseNamed].
    kind == #eof ifTrue: [^self fail: 'type expected'].
    ^self fail: 'type expected'
  ]
  parseNamed [
    | name args at |
    name := text.
    at := start.
    self next.
    name = 'any' ifTrue: [^TyType any].
    name = 'unknown' ifTrue: [^TyType unknown].
    name = 'never' ifTrue: [^TyType never].
    name = 'nil' ifTrue: [^TyType nilType].
    name = 'self' ifTrue: [^TyType selfType].
    name = 'instance' ifTrue: [^TyType instanceType].
    (name first isUppercase or: [name first = $_]) ifFalse: [start := at. ^self fail: 'unknown type name ' , name].
    args := OrderedCollection new.
    kind = $< ifTrue: [
      self next.
      args add: self parseType.
      [kind = $,] whileTrue: [self next. args add: self parseType].
      self expect: $>].
    (kind == #ident and: [text = 'class']) ifTrue: [self next. ^TyMeta of: (TyRef name: name args: args)].
    ^TyRef name: name args: args
  ]
  "après [ : [:A :B | R] ou [R]"
  parseBlockRest [
    | args r |
    args := OrderedCollection new.
    [kind = $:] whileTrue: [self next. args add: self parsePrimary].
    args isEmpty ifFalse: [self expect: $|].
    r := self parseType.
    self expect: $].
    ^TyBlock args: args result: r
  ]
  "après { : signatures séparées par ; (une ; finale permise)"
  parseProtocolRest [
    | sigs dup |
    sigs := OrderedCollection new.
    [kind = $}] whileFalse: [
      kind == #eof ifTrue: [^self fail: '''}'' expected'].
      sigs add: (self parseSignatureUntil: #(#eof $; $})).
      kind = $; ifTrue: [self next]].
    self next.
    sigs doWithIndex: [:s :i | (i + 1 to: sigs size) do: [:j | (sigs at: j) selector == s selector ifTrue: [dup := s selector]]].
    dup isNil ifFalse: [^self fail: 'selector declared twice: ' , dup].
    ^TyProtocol sigs: sigs
  ]
  parseSignature [ ^self parseSignatureUntil: #(#eof) ]
  "paramètres de type : `T`, `K, V`, `T: Magnitude` (séparés par des virgules ou des blancs)"
  TypeParser class >> parseParams: aString [ ^self new setSource: aString; parseWholeParams ]
  parseWholeParams [
    | ps |
    ps := self parseParamsUntil: #eof.
    kind == #eof ifFalse: [^self fail: 'end of type parameters expected'].
    ^ps
  ]
  parseParamsUntil: stop [
    | ps |
    ps := OrderedCollection new.
    [kind ~= stop and: [kind ~~ #eof]] whileTrue: [| name bound |
      (kind == #ident or: [kind == #keyword]) ifFalse: [^self fail: 'type parameter expected'].
      name := kind == #keyword ifTrue: [text copyFrom: 1 to: text size - 1] ifFalse: [text].
      (name first isUppercase) ifFalse: [^self fail: 'type parameter expected'].
      bound := nil.
      kind == #keyword
        ifTrue: [self next. bound := self parsePrimary]
        ifFalse: [self next. kind = $: ifTrue: [self next. bound := self parsePrimary]].
      ps add: (TyParam name: name bound: bound).
      kind = $, ifTrue: [self next]].
    ^ps asArray
  ]
  "`<R, S>` en tête d'une signature, sinon (`< T -> Boolean` : sélecteur binaire) retour en arrière"
  tryParams [
    | state ps |
    state := {pos. kind. text. start}.
    ps := [self next. self parseParamsUntil: $>] on: TypeSyntaxError do: [:e | nil].
    (ps notNil and: [ps notEmpty and: [kind = $>]]) ifTrue: [self next. ^ps].
    pos := state at: 1. kind := state at: 2. text := state at: 3. start := state at: 4.
    ^#()
  ]
  parseSignatureUntil: stops [
    | sel args r b params |
    params := kind = $< ifTrue: [self tryParams] ifFalse: [#()].
    args := OrderedCollection new.
    kind == #keyword
      ifTrue: [
        b := WriteStream on: String new.
        [kind == #keyword] whileTrue: [b nextPutAll: text. self next. args add: self parseSigArg].
        sel := b contents]
      ifFalse: [
        kind == #ident
          ifTrue: [sel := text. self next]
          ifFalse: [
            kind == #arrow
              ifTrue: [sel := '->'. self next]
              ifFalse: [sel := self readBinarySelector].
            args add: self parseSigArg]].
    kind == #arrow
      ifTrue: [self next. r := self parseType]
      ifFalse: [r := TyType any].
    ^TySig params: params selector: sel asSymbol args: args result: r
  ]
  "type d'un argument de signature : une union s'arrête au mot-clé suivant ou à ->"
  parseSigArg [
    | ts |
    ts := OrderedCollection with: self parsePrimary.
    [kind = $|] whileTrue: [self next. ts add: self parsePrimary].
    ^ts size = 1 ifTrue: [ts first] ifFalse: [TyType union: ts]
  ]
  "sélecteur binaire au début d'une signature (caractères binaires collés)"
  readBinarySelector [
    | p sel |
    (kind isKindOf: Character) ifFalse: [^self fail: 'selector expected'].
    (self binaryChars includes: kind) ifFalse: [^self fail: 'selector expected'].
    p := start.
    [p <= src size and: [self binaryChars includes: (src at: p)]] whileTrue: [p := p + 1].
    pos := p.
    sel := src copyFrom: start to: p - 1.
    self next.
    ^sel
  ]
]

String extend [
  "le type écrit dans la chaîne (TypeSyntaxError s'il est invalide)"
  asType [ ^TypeParser parse: self ]
]
