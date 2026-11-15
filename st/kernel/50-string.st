"Noyau : String, Symbol"

String extend [
  "parties terminées chacune par un octet nul (Array de String), ou nil si la primitive échoue"
  primSplitNul [ <primitive: 250> ^nil ]
  "une entrée d'un résultat de Fs statAll: / namesAndStats: à l'octet i (voir FileEntry), ou nil"
  primStatFieldsAt: i named: b [ <primitive: 251> ^nil ]
  isString [ ^true ]
  "position (1-based) de aString à partir de i, 0 si absente (primitive)"
  indexOfSubstring: aString startingAt: i [
    <primitive: 178>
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
    <primitive: 212>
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
  hash [ <primitive: 30> ^0 ]
  = other [
    <primitive: 31>
    ^false
  ]
  "comparaison des octets (primitive) ; repli caractère par caractère"
  primCompare: other [ <primitive: 157> ^nil ]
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
  asSymbol [ <primitive: 34> ^self error: 'cannot convert to symbol' ]
  "UTF-8 : points de code dans les n premiers octets ; octet de début de la colonne c (0..)"
  primColumnsUpTo: n [ <primitive: 155> ^self error: 'bad argument' ]
  primByteIndexOfColumn: c [ <primitive: 156> ^self error: 'bad argument' ]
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
  asUppercase [ | r | r := self copyEmpty: self size. 1 to: self size do: [:i | r at: i put: (self at: i) asUppercase]. ^r ]
  asLowercase [ | r | r := self copyEmpty: self size. 1 to: self size do: [:i | r at: i put: (self at: i) asLowercase]. ^r ]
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
  substrings [
    | r s |
    r := OrderedCollection new.
    s := WriteStream on: (String new: 8).
    self do: [:c |
      c isSeparator
        ifTrue: [s isEmpty ifFalse: [r add: s contents. s reset]]
        ifFalse: [s nextPut: c]].
    s isEmpty ifFalse: [r add: s contents].
    ^r
  ]
  lines [ ^self substrings ]
]

String class extend [
  new [ ^self new: 0 ]
  new: n withAll: c [ | s | s := self new: n. 1 to: n do: [:i | s at: i put: c]. ^s ]
]

Symbol extend [
  isSymbol [ ^true ]
  isString [ ^true ]
  asSymbol [ ^self ]
  asString [ <primitive: 35> ^self ]
  = other [ ^self == other ]
  hash [ <primitive: 30> ^0 ]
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
