"Les types comme valeurs, étape 1 (#238) : le type sert de schéma. Décodage et validation de
 données (JSON, CSV, Wire) par un type, encodage inverse, à la manière de zod ou pydantic.

   t := '{ name -> String; age -> Integer | nil; tags -> Array<Symbol> }' asType.
   r := t fromJson: '{""name"": ""Alice"", ""tags"": [""a"", ""b""]}'.     un TypedRecord
   r name                                                          'Alice'
   t toJson: r                                                     '{""age"":null,""name"":""Alice"",""tags"":[""a"",""b""]}'
   t fromJson: '{""name"": 3, ""tags"": [""a"", 4]}'
     → TypeDecodeError : « name : String attendu, reçu 3 » (path #('name'))
   t decode: data ifInvalid: [:errors | …]                         toutes les erreurs, chacune avec son chemin
   (Person asType) fromJson: '{""name"": ""Bob""}'                 une instance (build:, #281)

 Données : l'arbre neutre des formats (nil, true, false, entiers, flottants, chaînes, Array,
 Dictionary à clés chaînes ; un Dictionary peut aussi venir en Array de paires (clé valeur), la
 forme de Wire qui n'a pas de tables). Selon le type :
   any, unknown              la donnée telle quelle
   nil, Boolean, Integer…    la donnée si elle est de ce type (Float accepte un entier, converti ;
                             Symbol et Character se lisent d'une chaîne)
   T | U                     le premier membre qui décode (ordre canonique, nil à la fin)
   Array<T>, OrderedCollection<T>, Set<T>, Collection<T>      un tableau, élément par élément
   Dictionary<K, V>          une table : clés (lues de leur chaîne pour Symbol ou Integer) et valeurs
   (A, B)                    un tableau de cette taille
   { a -> A; b -> B }        une table aux champs a et b (un champ absent seulement si son type
                             admet nil ; un champ en trop est refusé) : un TypedRecord
   Classe aux champs typés   une table des champs, construite par build: (champs obligatoires,
                             défauts, validate)
   autre classe              la donnée si elle en est déjà une instance (includes:)
 Le texte d'une case de CSV se lit selon le type (entier, flottant, true/false, vide = nil).

 Bornes : profondeur (64) et nombre d'éléments (100 000) au décodage comme à la lecture du JSON et du
 CSV ; au-delà, une erreur du format (JsonError, CsvError, TypeDecodeError), jamais une autre. Les
 octets et les textes viennent d'ailleurs : rien n'est évalué."

"une donnée qui ne respecte pas le type : son chemin (clés et indices depuis la racine)"
Error subclass: TypeDecodeError [
  | path problem |
  TypeDecodeError class >> path: anArray problem: aString [
    ^self new setPath: anArray problem: aString
  ]
  setPath: anArray problem: aString [
    path := anArray.
    problem := aString.
    self messageText: (self class describePath: anArray) , ' : ' , aString
  ]
  "clés (chaînes) et indices (entiers, à partir de 1)"
  path [ ^path ]
  "la faute sans le chemin"
  problem [ ^problem ]
  "écriture d'un chemin : name, tags/2 ; racine pour le vide"
  TypeDecodeError class >> describePath: anArray [
    | s |
    anArray isEmpty ifTrue: [^'racine'].
    s := WriteStream on: String new.
    anArray doWithIndex: [:k :i | i > 1 ifTrue: [s nextPut: $/]. s nextPutAll: (k isString ifTrue: [k] ifFalse: [k printString])].
    ^s contents
  ]
]

Error subclass: JsonError [ ]
Error subclass: CsvError [ ]

"objet décodé d'un protocole : ses champs (sélecteur unaire → valeur), lus comme des messages"
Object subclass: TypedRecord [
  | type fields |
  TypedRecord class >> type: aProtocol fields: aDictionary [ ^self new setType: aProtocol fields: aDictionary ]
  setType: aProtocol fields: aDictionary [ type := aProtocol. fields := aDictionary ]
  recordType [ ^type ]
  "noms des champs (chaînes) dans l'ordre des signatures"
  fieldNames [ ^type sigs collect: [:s | s selector asString] ]
  hasField: aName [ ^fields includesKey: aName asString ]
  at: aName [ ^fields at: aName asString ]
  doesNotUnderstand: aMessage [
    (aMessage arguments isEmpty and: [fields includesKey: aMessage selector asString]) ifTrue: [^fields at: aMessage selector asString].
    ^super doesNotUnderstand: aMessage
  ]
  respondsTo: aSymbol [ ^(fields includesKey: aSymbol asString) or: [super respondsTo: aSymbol] ]
  = other [ ^(other isKindOf: TypedRecord) and: [type = other recordType and: [self fieldNames allSatisfy: [:n | (fields at: n) = (other at: n)]]] ]
  hash [ ^type hash ]
  printOn: aStream [
    aStream nextPutAll: 'TypedRecord('.
    self fieldNames doWithIndex: [:n :i | i > 1 ifTrue: [aStream nextPutAll: ' ']. aStream nextPutAll: n; nextPutAll: ': '; print: (fields at: n)].
    aStream nextPut: $)
  ]
]

ResolvedType extend [
  "un TypedRecord fournit les sélecteurs unaires de ses champs"
  record: v understands: p [ ^p sigs allSatisfy: [:s | s numArgs = 0 and: [v hasField: s selector]] ]
]

"--- JSON (RFC 8259), borné"
Object subclass: Json [
  Json class >> maxDepth [ ^64 ]
  Json class >> maxElements [ ^100000 ]
  "arbre neutre d'un texte JSON (JsonError si invalide ou hors des bornes)"
  Json class >> parse: aString [ ^JsonReader new parse: aString ]
  "texte canonique : sans blanc, clés des tables triées (JsonError pour une valeur hors du format)"
  Json class >> print: aValue [
    | s |
    s := WriteStream on: String new.
    self print: aValue on: s depth: 0.
    ^s contents
  ]
  Json class >> print: v on: s depth: d [
    d > self maxDepth ifTrue: [^JsonError signal: 'json : trop profond'].
    v isNil ifTrue: [^s nextPutAll: 'null'].
    v == true ifTrue: [^s nextPutAll: 'true'].
    v == false ifTrue: [^s nextPutAll: 'false'].
    v isInteger ifTrue: [^s print: v].
    v isFloat ifTrue: [| t |
      t := v printString.
      (t = 'inf' or: [t = '-inf' or: [t = 'NaN']]) ifTrue: [^JsonError signal: 'json : flottant non fini'].
      ^s nextPutAll: t].
    v isString ifTrue: [^self printString: v on: s].
    (v isKindOf: Dictionary) ifTrue: [| keys |
      keys := v keys asArray.
      (keys allSatisfy: [:k | k isString]) ifFalse: [^JsonError signal: 'json : clé qui n''est pas une chaîne'].
      keys := keys asSortedCollection: [:a :b | a asString <= b asString].
      s nextPut: ${.
      keys doWithIndex: [:k :i |
        i > 1 ifTrue: [s nextPut: $,].
        self printString: k asString on: s.
        s nextPut: $:.
        self print: (v at: k) on: s depth: d + 1].
      ^s nextPut: $}].
    (v isKindOf: SequenceableCollection) ifTrue: [
      s nextPut: $[.
      v doWithIndex: [:e :i | i > 1 ifTrue: [s nextPut: $,]. self print: e on: s depth: d + 1].
      ^s nextPut: $]].
    ^JsonError signal: 'json : valeur hors du format : ' , v class name
  ]
  Json class >> printString: aString on: s [
    s nextPut: $".
    aString do: [:c | | v |
      v := c value.
      c = $" ifTrue: [s nextPutAll: '\"'] ifFalse: [
      c = $\ ifTrue: [s nextPutAll: '\\'] ifFalse: [
      v = 10 ifTrue: [s nextPutAll: '\n'] ifFalse: [
      v = 13 ifTrue: [s nextPutAll: '\r'] ifFalse: [
      v = 9 ifTrue: [s nextPutAll: '\t'] ifFalse: [
      v < 32 ifTrue: [s nextPutAll: '\u00'; nextPut: ('0123456789abcdef' at: v // 16 + 1); nextPut: ('0123456789abcdef' at: v \\ 16 + 1)]
        ifFalse: [s nextPut: c]]]]]]].
    s nextPut: $"
  ]
]

"lecteur JSON : sur les octets du texte (UTF-8 gardé tel quel, \u écrit en UTF-8)"
Object subclass: JsonReader [
  | src pos depth count |
  parse: aString [
    | v |
    aString isString ifFalse: [^JsonError signal: 'json : texte attendu'].
    src := aString. pos := 1. depth := 0. count := 0.
    v := self value.
    self skip.
    pos <= src size ifTrue: [^self fail: 'texte après la valeur'].
    ^v
  ]
  fail: aString [ ^JsonError signal: 'json, position ' , pos printString , ' : ' , aString ]
  skip [ [pos <= src size and: [#(32 9 10 13) includes: (src at: pos) value]] whileTrue: [pos := pos + 1] ]
  peek [ ^pos <= src size ifTrue: [src at: pos] ifFalse: [nil] ]
  count [ count := count + 1. count > Json maxElements ifTrue: [^self fail: 'trop d''éléments'] ]
  expect: aString [
    (pos + aString size - 1 <= src size and: [(src copyFrom: pos to: pos + aString size - 1) = aString]) ifFalse: [^self fail: aString , ' attendu'].
    pos := pos + aString size
  ]
  value [
    | c |
    self skip.
    self count.
    c := self peek.
    c isNil ifTrue: [^self fail: 'valeur attendue'].
    c = ${ ifTrue: [^self object].
    c = $[ ifTrue: [^self array].
    c = $" ifTrue: [^self string].
    c = $t ifTrue: [self expect: 'true'. ^true].
    c = $f ifTrue: [self expect: 'false'. ^false].
    c = $n ifTrue: [self expect: 'null'. ^nil].
    (c = $- or: [c isDigit]) ifTrue: [^self number].
    ^self fail: 'valeur attendue'
  ]
  nest [ depth := depth + 1. depth > Json maxDepth ifTrue: [^self fail: 'trop profond'] ]
  object [
    | d k |
    self nest.
    d := Dictionary new.
    pos := pos + 1.
    self skip.
    self peek = $} ifTrue: [pos := pos + 1. depth := depth - 1. ^d].
    [self skip.
     self peek = $" ifFalse: [^self fail: 'clé attendue'].
     k := self string.
     self skip.
     self peek = $: ifFalse: [^self fail: ': attendu'].
     pos := pos + 1.
     (d includesKey: k) ifTrue: [^self fail: 'clé en double : ' , k].
     d at: k put: self value.
     self skip.
     self peek = $,] whileTrue: [pos := pos + 1].
    self peek = $} ifFalse: [^self fail: '} attendu'].
    pos := pos + 1.
    depth := depth - 1.
    ^d
  ]
  array [
    | r |
    self nest.
    r := OrderedCollection new.
    pos := pos + 1.
    self skip.
    self peek = $] ifTrue: [pos := pos + 1. depth := depth - 1. ^#()].
    [r add: self value. self skip. self peek = $,] whileTrue: [pos := pos + 1].
    self peek = $] ifFalse: [^self fail: '] attendu'].
    pos := pos + 1.
    depth := depth - 1.
    ^r asArray
  ]
  string [
    | s c |
    s := WriteStream on: String new.
    pos := pos + 1.
    [c := self peek.
     c isNil ifTrue: [^self fail: 'chaîne non terminée'].
     c = $"] whileFalse: [
      c value < 32 ifTrue: [^self fail: 'caractère de contrôle dans une chaîne'].
      c = $\
        ifTrue: [pos := pos + 1. self escapeOn: s]
        ifFalse: [s nextPut: c. pos := pos + 1]].
    pos := pos + 1.
    ^s contents
  ]
  escapeOn: s [
    | c cp |
    c := self peek.
    c isNil ifTrue: [^self fail: 'échappement non terminé'].
    pos := pos + 1.
    ('"\/' includes: c) ifTrue: [^s nextPut: c].
    c = $b ifTrue: [^s nextPut: (Character value: 8)].
    c = $f ifTrue: [^s nextPut: (Character value: 12)].
    c = $n ifTrue: [^s nextPut: (Character value: 10)].
    c = $r ifTrue: [^s nextPut: (Character value: 13)].
    c = $t ifTrue: [^s nextPut: (Character value: 9)].
    c = $u ifFalse: [^self fail: 'échappement inconnu'].
    cp := self hex4.
    (cp between: 16rD800 and: 16rDBFF) ifTrue: [| lo |
      self expect: '\u'.
      lo := self hex4.
      (lo between: 16rDC00 and: 16rDFFF) ifFalse: [^self fail: 'paire de substitution invalide'].
      cp := 16r10000 + ((cp - 16rD800) * 1024) + (lo - 16rDC00)].
    (cp between: 16rDC00 and: 16rDFFF) ifTrue: [^self fail: 'paire de substitution invalide'].
    JsonReader utf8: cp on: s
  ]
  hex4 [
    | v |
    pos + 3 <= src size ifFalse: [^self fail: '\u incomplet'].
    v := 0.
    pos to: pos + 3 do: [:i | | d |
      d := '0123456789abcdef' indexOf: (src at: i) asLowercase.
      d = 0 ifTrue: [^self fail: 'chiffre hexadécimal attendu'].
      v := v * 16 + d - 1].
    pos := pos + 4.
    ^v
  ]
  JsonReader class >> utf8: cp on: s [
    cp < 128 ifTrue: [^s nextPut: (Character value: cp)].
    cp < 2048 ifTrue: [^s nextPut: (Character value: 192 + (cp // 64)); nextPut: (Character value: 128 + (cp \\ 64))].
    cp < 65536 ifTrue: [^s nextPut: (Character value: 224 + (cp // 4096)); nextPut: (Character value: 128 + (cp // 64 \\ 64)); nextPut: (Character value: 128 + (cp \\ 64))].
    s nextPut: (Character value: 240 + (cp // 262144)); nextPut: (Character value: 128 + (cp // 4096 \\ 64));
      nextPut: (Character value: 128 + (cp // 64 \\ 64)); nextPut: (Character value: 128 + (cp \\ 64))
  ]
  digits [
    | start |
    start := pos.
    [pos <= src size and: [(src at: pos) isDigit]] whileTrue: [pos := pos + 1].
    pos = start ifTrue: [^self fail: 'chiffre attendu']
  ]
  number [
    | start isFloat text v |
    start := pos.
    isFloat := false.
    self peek = $- ifTrue: [pos := pos + 1].
    self peek = $0
      ifTrue: [pos := pos + 1. (self peek notNil and: [self peek isDigit]) ifTrue: [^self fail: 'zéro en tête']]
      ifFalse: [self digits].
    self peek = $. ifTrue: [isFloat := true. pos := pos + 1. self digits].
    (self peek = $e or: [self peek = $E]) ifTrue: [
      isFloat := true.
      pos := pos + 1.
      (self peek = $+ or: [self peek = $-]) ifTrue: [pos := pos + 1].
      self digits].
    text := src copyFrom: start to: pos - 1.
    "un grand entier coûte en proportion de ses chiffres : borné comme une chaîne"
    text size > 4096 ifTrue: [^self fail: 'nombre trop long'].
    isFloat ifFalse: [^Integer readFrom: text radix: 10].
    v := Float readFrom: text asLowercase.
    v isNil ifTrue: [^self fail: 'nombre invalide'].
    ^v
  ]
]

"--- CSV (RFC 4180), borné : lignes de cases (chaînes)"
Object subclass: Csv [
  "lignes (tableaux de chaînes) ; guillemets doublés dans une case entre guillemets ; fin de ligne
   LF ou CRLF ; CsvError si invalide ou plus de 100 000 cases"
  Csv class >> parse: aString [
    | rows row cell i n c quoted count |
    aString isString ifFalse: [^CsvError signal: 'csv : texte attendu'].
    rows := OrderedCollection new. row := OrderedCollection new.
    cell := WriteStream on: String new.
    i := 1. n := aString size. quoted := false. count := 0.
    [i <= n] whileTrue: [
      c := aString at: i.
      quoted
        ifTrue: [
          c = $"
            ifTrue: [(i < n and: [(aString at: i + 1) = $"]) ifTrue: [cell nextPut: $". i := i + 1] ifFalse: [quoted := false]]
            ifFalse: [cell nextPut: c]]
        ifFalse: [
          c = $" ifTrue: [
            cell contents isEmpty ifFalse: [^CsvError signal: 'csv : guillemet au milieu d''une case'].
            quoted := true] ifFalse: [
          c = $, ifTrue: [row add: cell contents. cell := WriteStream on: String new. count := count + 1] ifFalse: [
          (c value = 10 or: [c value = 13]) ifTrue: [
            (c value = 13 and: [i < n and: [(aString at: i + 1) value = 10]]) ifTrue: [i := i + 1].
            row add: cell contents. cell := WriteStream on: String new. count := count + 1.
            rows add: row asArray. row := OrderedCollection new] ifFalse: [
          cell nextPut: c]]]].
      count > 100000 ifTrue: [^CsvError signal: 'csv : trop de cases'].
      i := i + 1].
    quoted ifTrue: [^CsvError signal: 'csv : guillemet non fermé'].
    (row notEmpty or: [cell contents notEmpty]) ifTrue: [row add: cell contents. rows add: row asArray].
    ^rows asArray
  ]
  Csv class >> print: rows [
    | s |
    s := WriteStream on: String new.
    rows do: [:r |
      r doWithIndex: [:cell :i | | t |
        i > 1 ifTrue: [s nextPut: $,].
        t := cell isString ifTrue: [cell] ifFalse: [cell isNil ifTrue: [''] ifFalse: [cell printString]].
        ((t includes: $,) or: [(t includes: $") or: [(t includes: (Character value: 10)) or: [t includes: (Character value: 13)]]])
          ifTrue: [s nextPut: $". t do: [:ch | ch = $" ifTrue: [s nextPut: $"]. s nextPut: ch]. s nextPut: $"]
          ifFalse: [s nextPutAll: t]].
      s nextPut: (Character value: 10)].
    ^s contents
  ]
]

"--- décodage et encodage par un type"
Object subclass: TypeCodec [
  | resolved path errors collectAll elements fromText |
  TypeCodec class >> maxDepth [ ^64 ]
  TypeCodec class >> maxElements [ ^100000 ]
  TypeCodec class >> for: aType [ ^self new setType: aType ]
  setType: aType [ resolved := aType resolved. path := OrderedCollection new. errors := OrderedCollection new. collectAll := false. elements := 0. fromText := false ]
  type [ ^resolved type ]
  "toutes les erreurs plutôt que la première"
  collectAll: aBoolean [ collectAll := aBoolean ]
  "données en texte (cases de CSV) : les scalaires se lisent de leur chaîne"
  fromText: aBoolean [ fromText := aBoolean ]
  errors [ ^errors asArray ]

  "--- décodage"
  decode: data [
    | v |
    path := OrderedCollection new. errors := OrderedCollection new. elements := 0.
    v := self decode: data as: resolved type.
    ^v
  ]
  "une faute au chemin courant : signalée (première), ou notée ; rend #invalid"
  fault: aString [
    | e |
    e := TypeDecodeError path: path asArray problem: aString.
    collectAll ifFalse: [^e signal].
    errors add: e.
    ^#invalid
  ]
  at: aKey do: aBlock [
    path addLast: aKey.
    path size > TypeCodec maxDepth ifTrue: [| e |
      e := TypeDecodeError path: path asArray problem: 'trop profond'.
      path removeLast.
      ^e signal].
    ^[aBlock value] ensure: [path removeLast]
  ]
  describe: data [
    | s |
    data isString ifTrue: [^(data size > 40 ifTrue: [(data copyFrom: 1 to: 40) , '…'] ifFalse: [data]) printString].
    (data isNil or: [data isNumber or: [data == true or: [data == false]]]) ifTrue: [^data printString].
    s := data class name asString.
    ^(s first isVowel ifTrue: ['un '] ifFalse: ['un ']) , s
  ]
  expected: t got: data [ ^self fault: t printString , ' attendu, reçu ' , (self describe: data) ]
  decode: data as: t [
    elements := elements + 1.
    elements > TypeCodec maxElements ifTrue: [^(TypeDecodeError path: path asArray problem: 'trop d''éléments') signal].
    "type raffiné (étape 6) : décodé selon la base, puis le prédicat"
    t isRefined ifTrue: [| v |
      elements := elements - 1.
      v := self decode: data as: t base.
      (t accepts: v) ifFalse: [^(TypeDecodeError path: path asArray problem: 'prédicat faux pour ' , (TypeConformance describeValue: v) , ' : ' , t source) signal].
      ^v].
    (t isAny or: [t isUnknown]) ifTrue: [^data].
    t isNilType ifTrue: [^(data isNil or: [fromText and: [data = '']]) ifTrue: [nil] ifFalse: [self expected: t got: data]].
    t isUnion ifTrue: [^self decode: data union: t].
    t isTuple ifTrue: [^self decode: data tuple: t].
    t isProtocol ifTrue: [^self decode: data record: t].
    t isRef ifTrue: [^self decode: data ref: t].
    ^self fault: t printString , ' : type non décodable'
  ]
  "premier membre qui décode, essayé sans noter ses fautes"
  decode: data union: t [
    t members do: [:m | | v ok |
      ok := true.
      v := [self quietly: [self decode: data as: m]] on: TypeDecodeError do: [:e | ok := false. nil].
      (ok and: [v ~~ #invalid]) ifTrue: [^v]].
    ^self expected: t got: data
  ]
  quietly: aBlock [
    | saved r |
    saved := collectAll.
    collectAll := false.
    r := [aBlock value] ensure: [collectAll := saved].
    ^r
  ]
  withoutEmptyCells: aDictionary [
    | r |
    r := Dictionary new.
    aDictionary keysAndValuesDo: [:k :v | v = '' ifFalse: [r at: k put: v]].
    ^r
  ]
  "les éléments d'une donnée tableau (l'Array de JSON, de Wire, d'une ligne)"
  items: data [ ^(data isKindOf: Array) ifTrue: [data] ifFalse: [(data isKindOf: OrderedCollection) ifTrue: [data asArray] ifFalse: [nil]] ]
  "paires (clé valeur) d'une donnée table : Dictionary, ou Array de paires (forme de Wire)"
  pairs: data [
    | r |
    (data isKindOf: Dictionary) ifTrue: [r := OrderedCollection new. data keysAndValuesDo: [:k :v | r add: {k. v}]. ^r asArray].
    (self items: data) ifNotNil: [:a |
      (a allSatisfy: [:p | (p isKindOf: Array) and: [p size = 2]]) ifTrue: [^a]].
    ^nil
  ]
  decode: data tuple: t [
    | a els r |
    a := self items: data.
    els := t elementTypes.
    (a notNil and: [a size = els size]) ifFalse: [^self expected: t got: data].
    r := Array new: els size.
    1 to: els size do: [:i | r at: i put: (self at: i do: [self decode: (a at: i) as: (els at: i)])].
    ^r
  ]
  decode: data record: t [
    | ps d known r |
    (t sigs allSatisfy: [:s | s numArgs = 0]) ifFalse: [^self fault: t printString , ' : seuls les protocoles de messages unaires se décodent'].
    ps := self pairs: data.
    ps isNil ifTrue: [^self expected: t got: data].
    d := Dictionary new.
    ps do: [:p | d at: (p at: 1) put: (p at: 2)].
    fromText ifTrue: [d := self withoutEmptyCells: d].
    known := t sigs collect: [:s | s selector asString].
    d keysDo: [:k | (k isString and: [known includes: k]) ifFalse: [self at: k do: [self fault: 'champ inconnu']]].
    r := Dictionary new.
    t sigs do: [:s | | k |
      k := s selector asString.
      r at: k put: (self at: k do: [
        (d includesKey: k)
          ifTrue: [self decode: (d at: k) as: s result]
          ifFalse: [(resolved value: nil in: s result) ifTrue: [nil] ifFalse: [self fault: 'champ obligatoire manquant']]])].
    ^TypedRecord type: t fields: r
  ]
  decode: data ref: t [
    | c as name |
    name := t name.
    c := resolved classOfRef: t.
    c isNil ifTrue: [^self decode: data record: (resolved protocolNamed: t)].
    as := t typeArguments.
    "scalaires"
    fromText ifTrue: [(self text: data as: c) ifNotNil: [:v | ^v == #nil ifTrue: [nil] ifFalse: [v]]].
    (c == Float and: [data isInteger]) ifTrue: [^data asFloat].
    (c == Symbol and: [data isString and: [data isSymbol not]]) ifTrue: [^data asSymbol].
    (c == Character and: [data isString and: [data size = 1]]) ifTrue: [^data first].
    "collections"
    ((c inheritsFrom: Collection) and: [(c inheritsFrom: Dictionary) not and: [(c == String or: [c inheritsFrom: String]) not
      and: [(c == Symbol) not and: [as size <= 1]]]]) ifTrue: [^self decode: data collection: c of: (as isEmpty ifTrue: [TyType any] ifFalse: [as first]) type: t].
    ((c == Dictionary or: [c inheritsFrom: Dictionary]) and: [as size = 2]) ifTrue: [^self decode: data dictionary: c keys: as first values: as last type: t].
    "classe aux champs typés"
    ((self pairs: data) notNil and: [(data isKindOf: c) not and: [(BuildShape of: c) fields notEmpty]]) ifTrue: [^self decode: data instanceOf: c].
    (resolved value: data in: t) ifTrue: [^data].
    ^self expected: t got: data
  ]
  "un scalaire écrit dans une case de texte ; nil si la classe n'est pas un scalaire lu du texte,
   #nil pour une case vide (nil)"
  text: data as: c [
    data isString ifFalse: [^nil].
    (c == String or: [c inheritsFrom: String]) ifTrue: [^nil].
    data isEmpty ifTrue: [^#nil].
    (c == Integer or: [c inheritsFrom: Integer]) ifTrue: [^(self integerIn: data) ifNil: [self expected: (TyType named: c name asString) got: data]].
    (c == Float or: [c == Number]) ifTrue: [
      ^(self integerIn: data) ifNil: [| f |
        f := ([JsonReader new parse: data] on: JsonError do: [:e | nil]).
        (f isNumber) ifTrue: [c == Float ifTrue: [f asFloat] ifFalse: [f]] ifFalse: [self expected: (TyType named: c name asString) got: data]]].
    (c == Boolean) ifTrue: [data = 'true' ifTrue: [^true]. data = 'false' ifTrue: [^false]. ^self expected: (TyType named: 'Boolean') got: data].
    ^nil
  ]
  integerIn: aString [
    | s |
    s := (aString notEmpty and: [aString first = $-]) ifTrue: [aString copyFrom: 2 to: aString size] ifFalse: [aString].
    (s notEmpty and: [s size <= 4096 and: [s allSatisfy: [:ch | ch isDigit]]]) ifFalse: [^nil].
    ^Integer readFrom: aString radix: 10
  ]
  decode: data collection: c of: et type: t [
    | a r |
    a := self items: data.
    a isNil ifTrue: [^self expected: t got: data].
    r := OrderedCollection new: a size.
    a doWithIndex: [:e :i | r add: (self at: i do: [self decode: e as: et])].
    (c == Array or: [c == Collection or: [c == SequenceableCollection or: [c == ArrayedCollection]]]) ifTrue: [^r asArray].
    c == OrderedCollection ifTrue: [^r].
    ^[c new addAll: r; yourself] on: Error do: [:e | self fault: t printString , ' : collection non constructible']
  ]
  decode: data dictionary: c keys: kt values: vt type: t [
    | ps r |
    ps := self pairs: data.
    ps isNil ifTrue: [^self expected: t got: data].
    r := c new.
    ps do: [:p | | k |
      k := self at: (p at: 1) do: [self decodeKey: (p at: 1) as: kt].
      r at: k put: (self at: (p at: 1) do: [self decode: (p at: 2) as: vt])].
    ^r
  ]
  "une clé de table : lue de sa chaîne (Symbol, Integer…)"
  decodeKey: k as: kt [
    | saved |
    saved := fromText.
    fromText := k isString.
    ^[self decode: k as: kt] ensure: [fromText := saved]
  ]
  decode: data instanceOf: c [
    | shape values d |
    shape := BuildShape of: c.
    d := Dictionary new.
    (self pairs: data) do: [:p | d at: (p at: 1) put: (p at: 2)].
    values := Dictionary new.
    "une case vide d'un CSV est un champ absent (sa valeur par défaut, ou nil)"
    fromText ifTrue: [d := self withoutEmptyCells: d].
    d keysAndValuesDo: [:k :v |
      (k isString and: [shape includesField: k])
        ifTrue: [values at: k put: (self at: k do: [self decode: v as: (shape typeOf: k)])]
        ifFalse: [self at: k do: [self fault: 'champ inconnu']]].
    (values anySatisfy: [:v | v == #invalid]) ifTrue: [^#invalid].
    ^[shape instanceWith: values] on: BuildError do: [:e |
      e field isNil
        ifTrue: [self fault: e messageText]
        ifFalse: [self at: e field do: [self fault: e problem]]]
  ]

  "--- encodage : la valeur (dans le type) en arbre neutre"
  encode: v [ ^self encode: v as: resolved type ]
  encode: v as: t [
    elements := elements + 1.
    elements > TypeCodec maxElements ifTrue: [^(TypeDecodeError path: path asArray problem: 'trop d''éléments') signal].
    (resolved value: v in: t) ifFalse: [^self fault: 'valeur hors du type ' , t printString , ' : ' , (self describe: v)].
    (t isAny or: [t isUnknown or: [t isNilType]]) ifTrue: [^self encodeAny: v].
    t isUnion ifTrue: [^self encode: v as: (t members detect: [:m | resolved value: v in: m])].
    t isTuple ifTrue: [| r | r := Array new: v size. 1 to: v size do: [:i | r at: i put: (self at: i do: [self encode: (v at: i) as: (t elementTypes at: i)])]. ^r].
    t isProtocol ifTrue: [^self encode: v record: t].
    t isRef ifTrue: [^self encode: v ref: t].
    ^self fault: t printString , ' : type non encodable'
  ]
  encode: v record: t [
    | d |
    d := Dictionary new.
    t sigs do: [:s | | k |
      k := s selector asString.
      d at: k put: (self at: k do: [self encode: ((v isKindOf: TypedRecord) ifTrue: [v at: k] ifFalse: [v perform: s selector]) as: s result])].
    ^d
  ]
  encode: v ref: t [
    | c as |
    c := resolved classOfRef: t.
    c isNil ifTrue: [^self encode: v record: (resolved protocolNamed: t)].
    as := t typeArguments.
    v isSymbol ifTrue: [^v asString].
    v isCharacter ifTrue: [^String with: v].
    (v isString or: [v isNumber or: [v isNil or: [v == true or: [v == false]]]]) ifTrue: [^v].
    ((v isKindOf: Dictionary) and: [as size = 2]) ifTrue: [| d |
      d := Dictionary new.
      v keysAndValuesDo: [:k :e | | ek |
        ek := self encode: k as: as first.
        ek isString ifFalse: [ek := ek printString].
        d at: ek put: (self at: ek do: [self encode: e as: as last])].
      ^d].
    ((v isKindOf: Collection) and: [as size <= 1]) ifTrue: [| et |
      et := as isEmpty ifTrue: [TyType any] ifFalse: [as first].
      ^self encodeItems: v asArray as: et].
    (BuildShape of: v class) fields notEmpty ifTrue: [| shape d |
      shape := BuildShape of: v class.
      d := Dictionary new.
      (shape valuesOf: v) keysAndValuesDo: [:k :e | d at: k put: (self at: k do: [self encode: e as: (shape typeOf: k)])].
      ^d].
    ^self encodeAny: v
  ]
  encodeItems: anArray as: et [
    | r |
    r := Array new: anArray size.
    1 to: anArray size do: [:i | r at: i put: (self at: i do: [self encode: (anArray at: i) as: et])].
    ^r
  ]
  "valeur sans type précis : seulement les valeurs du format"
  encodeAny: v [
    (v isNil or: [v isString or: [v isNumber or: [v == true or: [v == false]]]]) ifTrue: [^v isSymbol ifTrue: [v asString] ifFalse: [v]].
    (v isKindOf: Dictionary) ifTrue: [| d |
      d := Dictionary new.
      v keysAndValuesDo: [:k :e | d at: (k isString ifTrue: [k asString] ifFalse: [k printString]) put: (self encodeAny: e)].
      ^d].
    (v isKindOf: Collection) ifTrue: [^v asArray collect: [:e | self encodeAny: e]].
    ^self fault: 'valeur sans type encodable : ' , (self describe: v)
  ]
]

TyType extend [
  "--- décodage et encodage (étape 1 de #236)"
  "la donnée (arbre neutre) décodée selon le type ; TypeDecodeError à la première faute"
  decode: data [ ^(TypeCodec for: self) decode: data ]
  "toutes les fautes : aBlock reçoit leur tableau (ce qu'il rend est le résultat), sinon la valeur"
  decode: data ifInvalid: aBlock [
    | c v |
    c := (TypeCodec for: self) collectAll: true; yourself.
    v := c decode: data.
    c errors isEmpty ifFalse: [^aBlock value: c errors].
    ^v
  ]
  encode: aValue [ ^(TypeCodec for: self) encode: aValue ]
  fromJson: aString [ ^self decode: (Json parse: aString) ]
  toJson: aValue [ ^Json print: (self encode: aValue) ]
  "Wire n'a pas de tables : elles passent en tableaux de paires"
  fromWire: aString [ ^self decode: (Wire decode: aString) ]
  toWire: aValue [ ^Wire encode: (TypeCodec pairsForWire: (self encode: aValue)) ]
  "lignes d'un CSV avec en-tête (noms des champs) : un tableau des éléments décodés ; le type est
   celui d'une ligne (protocole ou classe aux champs typés)"
  fromCsv: aString [
    | rows header c items |
    rows := Csv parse: aString.
    rows isEmpty ifTrue: [^#()].
    header := rows first.
    c := (TypeCodec for: self) fromText: true; yourself.
    items := OrderedCollection new.
    (rows copyFrom: 2 to: rows size) doWithIndex: [:r :i | | d |
      r size = header size ifFalse: [^(TypeDecodeError path: {i} problem: 'ligne de ' , r size printString , ' cases au lieu de ' , header size printString) signal].
      d := Dictionary new.
      header doWithIndex: [:h :j | d at: h put: (r at: j)].
      items add: (c at: i do: [c decode: d as: self])].
    ^items asArray
  ]
  toCsv: aCollection [
    | c rows names |
    c := TypeCodec for: self.
    rows := aCollection asArray collect: [:v | c encode: v].
    names := rows isEmpty ifTrue: [#()] ifFalse: [rows first keys asSortedCollection asArray].
    ^Csv print: {names} , (rows collect: [:d | names collect: [:n | | x | x := d at: n ifAbsent: [nil]. x == true ifTrue: ['true'] ifFalse: [x == false ifTrue: ['false'] ifFalse: [x]]]])
  ]
]

TypeCodec class extend [
  "tables (Dictionary) en tableaux de paires triées par clé, à toute profondeur"
  pairsForWire: v [
    (v isKindOf: Dictionary) ifTrue: [
      ^(v keys asSortedCollection: [:a :b | a asString <= b asString]) asArray collect: [:k | {k. self pairsForWire: (v at: k)}]].
    (v isKindOf: Array) ifTrue: [^v collect: [:e | self pairsForWire: e]].
    ^v
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ArrayedCollection Boolean BuildError BuildShape Character Collection Dictionary Error Float Integer
  Number Object OrderedCollection ResolvedType SequenceableCollection String Symbol TyType TypeConformance Wire
  WriteStream"
