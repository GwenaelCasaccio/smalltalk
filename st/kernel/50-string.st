"Noyau : String, Symbol"

String extend [
  "parties terminées chacune par un octet nul (Array de String), ou nil si la primitive échoue"
  primSplitNul [ <primitive: #stringSplitNul> ^nil ]
  "une entrée d'un résultat de Fs statAll: / namesAndStats: à l'octet i (voir FileEntry), ou nil"
  primStatFieldsAt: i named: b [ <primitive: #stringStatFieldsAtNamed> ^nil ]
  isString [ ^true ]
  "position (1-based) de aString à partir de i, 0 si absente (primitive)"
  indexOfSubstring: aString startingAt: i [
    <primitive: #stringIndexOfSubstringStartingAt>
    | n m |
    n := self size. m := aString size.
    m = 0 ifTrue: [^0].
    (i max: 1) to: n - m + 1 do: [:k |
      (self copyFrom: k to: k + m - 1) = aString ifTrue: [^k]].
    ^0
  ]
  indexOfSubstring: aString [ ^self indexOfSubstring: aString startingAt: 1 ]
  "position de aString sans tenir compte de la casse (lettres ASCII), 0 si absente (primitive)"
  indexOfSubstringIgnoringCase: aString [
    <primitive: #stringIndexOfSubstringIgnoringCase>
    ^aString isEmpty ifTrue: [0] ifFalse: [self asLowercase indexOfSubstring: aString asLowercase]
  ]
  "lignes séparées par des sauts de ligne (une ligne vide finale pour un saut de ligne final) :
   un envoi par ligne, pas par caractère"
  linesWithFinal [
    | r start i nl |
    r := OrderedCollection new.
    start := 1.
    nl := String new: 1 withAll: (Character value: 10).
    [(i := self indexOfSubstring: nl startingAt: start) > 0] whileTrue: [
      r add: (self copyFrom: start to: i - 1).
      start := i + 1].
    r add: (self copyFrom: start to: self size).
    ^r
  ]
  at: i [ ^Character value: (self basicAt: i) ]
  at: i put: c [ self basicAt: i put: c value. ^c ]
  size [ ^self basicSize ]
  hash [ <primitive: #stringHash> ^0 ]
  = other [
    <primitive: #stringEq>
    ^false
  ]
  "comparaison des octets (primitive) ; repli caractère par caractère"
  primCompare: other [ <primitive: #stringCompare> ^nil ]
  < other [
    | n c |
    c := self primCompare: other.
    c isNil ifFalse: [^c < 0].
    n := self size min: other size.
    1 to: n do: [:i |
      (self at: i) = (other at: i) ifFalse: [^(self at: i) < (other at: i)]].
    ^self size < other size
  ]
  <= other [ ^(other < self) not ]
  > other [ ^other < self ]
  >= other [ ^(self < other) not ]
  asSymbol [ <primitive: #stringAsSymbol> ^self error: 'cannot convert to symbol' ]
  "UTF-8 : largeur d'affichage des n premiers octets ; octet de début du caractère affiché en colonne c (0..)"
  primColumnsUpTo: n [ <primitive: #stringColumnsUpTo> ^self error: 'bad argument' ]
  primByteIndexOfColumn: c [ <primitive: #stringByteIndexOfColumn> ^self error: 'bad argument' ]
  "position (octet 0..size) du caractère suivant (d = 1 : après le caractère en i et ses marques
   combinantes) ou précédent (d = -1)"
  primCharStep: i by: d [ <primitive: #stringCharStepBy> ^nil ]
  "colonnes occupées à l'écran (caractères larges : 2, marques combinantes : 0)"
  displayWidth [ ^self primColumnsUpTo: self size ]
  asString [ ^self ]
  displayString [ ^self ]
  printOn: aStream [ aStream nextPut: $'; nextPutAll: self; nextPut: $' ]
  displayNl [ Transcript showCr: self ]
  isEmpty [ ^self size = 0 ]
  copyEmpty: n [ ^String new: n ]
  includes: c [
    1 to: self size do: [:i | (self at: i) = c ifTrue: [^true]].
    ^false
  ]
  "casse simple d'Unicode (même longueur en octets : chaque caractère garde sa position)"
  asUppercase [ ^(self primUtf8Case: 1) ifNil: [| r | r := self copyEmpty: self size. 1 to: self size do: [:i | r at: i put: (self at: i) asUppercase]. r] ]
  asLowercase [ ^(self primUtf8Case: 2) ifNil: [| r | r := self copyEmpty: self size. 1 to: self size do: [:i | r at: i put: (self at: i) asLowercase]. r] ]
  startsWith: p [
    p size > self size ifTrue: [^false].
    1 to: p size do: [:i | (self at: i) = (p at: i) ifFalse: [^false]].
    ^true
  ]
  "sans les blancs (espaces, tabulations, sauts de ligne) de début et de fin"
  trimSeparators [
    | a b |
    a := 1. b := self size.
    [a <= b and: [(self at: a) isSeparator]] whileTrue: [a := a + 1].
    [b >= a and: [(self at: b) isSeparator]] whileTrue: [b := b - 1].
    ^self copyFrom: a to: b
  ]
  asInteger [ ^Integer readFrom: self radix: 10 ]
  "entier décimal ou en base (`255`, `-12`, `16rFF`, `-16rff`, `16r-FF`), nil si invalide"
  asNumber [
    | r neg body base |
    r := self indexOf: $r.
    r = 0 ifTrue: [^self asInteger].
    neg := self notEmpty and: [(self at: 1) = $-].
    base := (self copyFrom: (neg ifTrue: [2] ifFalse: [1]) to: r - 1) asInteger.
    (base isNil or: [(base between: 2 and: 36) not]) ifTrue: [^nil].
    body := self copyFrom: r + 1 to: self size.
    (neg and: [body notEmpty and: [(body at: 1) = $-]]) ifTrue: [^nil].
    ^Integer readFrom: (neg ifTrue: ['-' , body] ifFalse: [body]) radix: base
  ]
  "mots séparés par des blancs (espace, tabulation, LF, CR : Character>>isSeparator) ; lus sur les
   octets et copiés d'un coup (un caractère à la fois par un flot coûtait environ 60 µs virtuelles par
   caractère : 21 s pour une ligne de 350 Ko de l'index d'un snapshot)"
  substrings [
    | r n i j b w |
    r := OrderedCollection new.
    n := self size.
    i := 1.
    [i <= n] whileTrue: [
      [i <= n and: [(b := self basicAt: i) = 32 or: [b = 10 or: [b = 9 or: [b = 13]]]]] whileTrue: [i := i + 1].
      i <= n ifTrue: [
        j := i.
        [j <= n and: [((b := self basicAt: j) = 32 or: [b = 10 or: [b = 9 or: [b = 13]]]) not]] whileTrue: [j := j + 1].
        w := String new: j - i.
        w primReplaceFrom: 1 to: j - i with: self startingAt: i.
        r add: w.
        i := j]].
    ^r
  ]
  lines [ ^self substrings ]

  "--- UTF-8 : une String est une suite d'octets (at:, size, do: : octets) ; les messages suivants
   travaillent sur ses points de code (un octet invalide compte pour un point de code, sa valeur)"
  primUtf8Info: k [ <primitive: #stringUtf8Info> ^nil ]
  primCodePoints [ <primitive: #stringCodePoints> ^nil ]
  primUtf8Case: k [ <primitive: #stringUtf8Case> ^nil ]
  primUtf8Reverse [ <primitive: #stringUtf8Reverse> ^nil ]
  primByteIndexOfCodePoint: k [ <primitive: #stringByteIndexOfCodePoint> ^nil ]
  "point de code qui commence à l'octet i (1..size) * 8 + nombre de ses octets"
  primCodePointAt: i [ <primitive: #stringCodePointAt> ^nil ]
  "nombre de points de code"
  utf8Size [ ^self primUtf8Info: 1 ]
  isValidUtf8 [ ^self primUtf8Info: 2 ]
  isAscii [ ^self primUtf8Info: 3 ]
  "points de code (Array d'entiers), caractères (Array de Character)"
  codePoints [ ^self primCodePoints ]
  characters [ ^self codePoints collect: [:c | Character value: c] ]
  codePointsDo: aBlock [ self codePoints do: aBlock ]
  charactersDo: aBlock [ self codePoints do: [:c | aBlock value: (Character value: c)] ]
  "octet (0..size) où commence le point de code d'indice k (0..)"
  byteIndexOfCodePoint: k [ ^self primByteIndexOfCodePoint: k ]
  "le n-ième caractère (1..utf8Size)"
  utf8At: n [
    | cs |
    cs := (self copyFrom: (self byteIndexOfCodePoint: n - 1) + 1 to: (self byteIndexOfCodePoint: n)) codePoints.
    cs size = 1 ifFalse: [^self error: 'index out of bounds: ' , n printString].
    ^Character value: cs first
  ]
  "caractères a..b (indices de points de code)"
  utf8CopyFrom: a to: b [ ^self copyFrom: (self byteIndexOfCodePoint: a - 1) + 1 to: (self byteIndexOfCodePoint: b) ]
  "points de code en ordre inverse"
  reverse [ ^self primUtf8Reverse ifNil: [String fromCodePoints: self codePoints reverse] ]
]

String class extend [
  new [ ^self new: 0 ]
  new: n withAll: c [ | s | s := self new: n. 1 to: n do: [:i | s at: i put: c]. ^s ]
  primFromCodePoints: anArray [ <primitive: #stringFromCodePoints> ^nil ]
  "chaîne UTF-8 des points de code (entiers) ou des caractères"
  fromCodePoints: aCollection [
    ^(self primFromCodePoints: aCollection asArray) ifNil: [self error: 'invalid code point']
  ]
  fromCharacters: aCollection [ ^self fromCodePoints: (aCollection asArray collect: [:c | c value]) ]
  "chaînes d'un caractère de contrôle (et crlf)"
  cr [ ^self with: Character cr ]
  lf [ ^self with: Character lf ]
  newline [ ^self with: Character lf ]
  crlf [ ^self with: Character cr with: Character lf ]
  tab [ ^self with: Character tab ]
  space [ ^self with: Character space ]
]

Symbol extend [
  "le symbole global de ce texte, quel que soit le processus (prim 313 ; dans un vat, asSymbol
   donne celui de sa table)"
  Symbol class >> globalNamed: aString [ <primitive: #symbolGlobalNamed> ^self error: 'globalNamed: needs a String' ]
  isSymbol [ ^true ]
  isString [ ^true ]
  asSymbol [ ^self ]
  asString [ <primitive: #symbolAsString> ^self ]
  = other [ ^self == other ]
  hash [ <primitive: #stringHash> ^0 ]
  copyEmpty: n [ ^String new: n ]
  printOn: aStream [ aStream nextPut: $#; nextPutAll: self ]
  displayString [ ^self asString ]
  numArgs [
    | n |
    n := 0.
    1 to: self size do: [:i | (self at: i) = $: ifTrue: [n := n + 1]].
    n = 0 ifTrue: [(self at: 1) isLetter ifFalse: [^1]].
    ^n
  ]
]

"littéraux Smalltalk (écriture de code : changesets, DSL des plans)"
String extend [
  "'…' avec les apostrophes doublées (aussi pour un symbole : son texte)"
  quotedLiteral [
    | s |
    s := WriteStream on: (String new: self size + 8).
    s nextPut: $'.
    self do: [:ch | ch = $' ifTrue: [s nextPut: $']. s nextPut: ch].
    s nextPut: $'.
    ^s contents
  ]
]
Symbol extend [
  "#foo:bar: ou #+ ; sinon #'…'"
  symbolLiteral [
    | ok |
    ok := self notEmpty.
    self do: [:ch | (ch isLetter or: [ch isDigit or: [ch = $: or: [ch = $_]]]) ifFalse: [ok := false]].
    (ok and: [(self at: 1) isLetter]) ifTrue: [^'#' , self].
    ok := self notEmpty.
    self do: [:ch | ('+-*/\<>=~@%|&?,' includes: ch) ifFalse: [ok := false]].
    ok ifTrue: [^'#' , self].
    ^'#' , self quotedLiteral
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Character Integer OrderedCollection String Symbol Transcript WriteStream"
