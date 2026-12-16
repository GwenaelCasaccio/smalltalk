"Compilateur Smalltalk écrit en Smalltalk, étape 1 : analyse lexicale.
 StScanner découpe un texte en jetons, exactement comme le lexer du runtime (st/60-lexer.lisp,
 qui sert d'oracle : StScanner class>>lispTokensOf:). Un seul jeton courant (kind text value
 line start), avancé par next. Positions en octets à partir de 0 (comme le Lisp) ; la fin du texte
 est sa taille ou son premier octet nul.
 Genres : #ident #keyword #binary #int #large #float #string #symbol #char #assign #caret #dot #semi #lpar #rpar
 #lbrack #rbrack #lbrace #rbrace #colon #bar #hashpar #bang #hashbrack #error #eof ; text = Symbol
 (identifiant, mot-clé avec son « : », opérateur, symbole), String (chaîne ; message d'une
 erreur) ou nil ; value = entier (#int : SmallInteger, #large : grand entier), Float (#float) ou code de l'octet (#char).
 Vitesse : le Smalltalk est interprété deux fois (quelques µs par envoi) ; les boucles sur les
 octets passent par des primitives génériques de String (primSpan:mask:from:to:,
 primCount:from:to:, primSymbolFrom:to:, indexOfSubstring:startingAt:), chacune avec son repli
 Smalltalk, et le premier octet d'un jeton choisit sa méthode dans une table (Dispatch)."
Object subclass: StScanner [
  | source end pos line operand kind text value tokLine tokStart |
  "classes des octets : 1 alphanumérique (lettre, chiffre, _), 2 opérateur binaire, 4 blanc"
  Classes := nil.
  "sélecteur de lecture selon le premier octet d'un jeton"
  Dispatch := nil.
  "genres des jetons d'un seul caractère de ponctuation"
  Punct := nil.
  "genres dans l'ordre des numéros du lexer Lisp (t-eof 0 … t-error 23, t-float 24, t-large 25)"
  LispKinds := #(#eof #ident #keyword #binary #int #string #symbol #char #assign #caret #dot #semi
    #lpar #rpar #lbrack #rbrack #lbrace #rbrace #colon #bar #hashpar #bang #hashbrack #error #float #large).
  MaxExponent := 10000.
  Quote := String with: $'.
  DoubleQuote := String with: $".

  StScanner class >> on: aString [ ^self new setSource: aString ]
  StScanner class >> classes [ ^Classes ifNil: [self buildTables. Classes] ]
  StScanner class >> dispatch [ ^Dispatch ifNil: [self buildTables. Dispatch] ]
  StScanner class >> buildTables [
    | t d p |
    t := ByteArray new: 256.
    d := Array new: 256 withAll: #scanBad.
    p := Array new: 256.
    0 to: 255 do: [:c |
      t at: c + 1 put: ((self isAlnum: c) ifTrue: [1] ifFalse: [0])
        + ((self isBinaryChar: c) ifTrue: [2] ifFalse: [0])
        + ((self isSpace: c) ifTrue: [4] ifFalse: [0]).
      (self isBinaryChar: c) ifTrue: [d at: c + 1 put: #scanBinary].
      (self isLetter: c) ifTrue: [d at: c + 1 put: #scanIdentifier].
      (self isDigit: c) ifTrue: [d at: c + 1 put: #scanNumber]].
    "paires (code, sélecteur) : chaque position garde son type"
    #(#(39 #scanString) #(36 #scanCharacter) #(35 #scanHash) #(58 #scanColon) #(45 #scanMinus) #(124 #scanBar))
      do: [:e | d at: e first + 1 put: e last].
    #(#(94 #caret) #(46 #dot) #(59 #semi) #(40 #lpar) #(41 #rpar) #(91 #lbrack) #(93 #rbrack) #(123 #lbrace) #(125 #rbrace) #(33 #bang))
      do: [:e | d at: e first + 1 put: #scanPunct. p at: e first + 1 put: e last].
    Punct := p.
    Dispatch := d.
    Classes := t
  ]
  StScanner class >> isDigit: c [ ^c >= 48 and: [c <= 57] ]
  StScanner class >> isLetter: c [ ^(c >= 65 and: [c <= 90]) or: [(c >= 97 and: [c <= 122]) or: [c = 95]] ]
  StScanner class >> isAlnum: c [ ^(self isLetter: c) or: [self isDigit: c] ]
  StScanner class >> isSpace: c [ ^c = 32 or: [c = 9 or: [c = 10 or: [c = 13 or: [c = 12]]]] ]
  StScanner class >> isBinaryChar: c [ ^#(43 45 42 47 92 60 62 61 126 64 37 124 38 63 44) includes: c ]
  StScanner class >> lispKinds [ ^LispKinds ]
  "valeur d'un chiffre (0-9, A-Z, a-z), 99 sinon"
  StScanner class >> digitValue: c [
    (c >= 48 and: [c <= 57]) ifTrue: [^c - 48].
    (c >= 65 and: [c <= 90]) ifTrue: [^c - 55].
    (c >= 97 and: [c <= 122]) ifTrue: [^c - 87].
    ^99
  ]

  "--- oracle : jetons du lexer du runtime, et les mêmes par StScanner, sous la même forme :
   Array de #(genre texte valeur ligne début) jusqu'à #eof ou la première #error comprise"
  StScanner class >> primLispTokens: aString [ <primitive: #stScannerLispTokens> ^self error: 'primLispTokens: needs a String' ]
  StScanner class >> lispTokensOf: aString [
    ^(self primLispTokens: aString) collect: [:t |
      {LispKinds at: (t at: 1) + 1. t at: 2. t at: 3. t at: 4. t at: 5}]
  ]
  StScanner class >> tokensOf: aString [
    | s r |
    s := self on: aString.
    r := OrderedCollection new.
    [r add: s tokenArray. s kind == #eof or: [s kind == #error]] whileFalse: [s next].
    ^r asArray
  ]
  "#(genre texte valeur ligne début) du jeton courant (texte en String, comme l'oracle)"
  tokenArray [ ^{kind. text isNil ifTrue: [nil] ifFalse: [text asString]. value. tokLine. tokStart} ]

  setSource: aString [
    | z |
    source := aString.
    z := aString indexOfSubstring: (String new: 1) startingAt: 1.
    end := z = 0 ifTrue: [aString size] ifFalse: [z - 1].
    pos := 0. line := 1. operand := false.
    self class dispatch.
    self next
  ]
  source [ ^source ]
  kind [ ^kind ]
  text [ ^text ]
  value [ ^value ]
  "ligne et début (octet, à partir de 0) du jeton courant"
  line [ ^tokLine ]
  start [ ^tokStart ]
  "position (octet, à partir de 0) juste après le jeton courant"
  position [ ^pos ]
  "ligne courante de lecture (après le jeton courant)"
  currentLine [ ^line ]
  atEnd [ ^kind == #eof ]
  "fin du texte ; le parser s'en sert pour abandonner après une erreur"
  stop [ pos := end. kind := #eof ]

  "--- lecture"
  charAt: k [ | i | i := pos + k. ^i < end ifTrue: [source basicAt: i + 1] ifFalse: [0] ]
  char [ ^pos < end ifTrue: [source basicAt: pos + 1] ifFalse: [0] ]
  advance [ (pos < end and: [(source basicAt: pos + 1) = 10]) ifTrue: [line := line + 1]. pos := pos + 1 ]
  "avance de n octets en comptant les sauts de ligne"
  jump: n [
    n > 0 ifTrue: [line := line + (source primCount: 10 from: pos + 1 to: pos + n)].
    pos := pos + n
  ]
  "position après les octets de pos dont la classe a un bit de mask (1 alphanumériques,
   2 opérateurs, 4 blancs)"
  span: mask [ ^pos < end ifTrue: [(source primSpan: Classes mask: mask from: pos + 1 to: end) - 1] ifFalse: [pos] ]
  "symbole après # : alphanumériques et « : » non suivi de « = »"
  symbolSpan [
    | i c |
    i := self span: 1.
    [c := i < end ifTrue: [source basicAt: i + 1] ifFalse: [0].
     c = 58 and: [(i + 1 < end ifTrue: [source basicAt: i + 2] ifFalse: [0]) ~= 61]]
      whileTrue: [
        i := i + 1.
        i := i < end ifTrue: [(source primSpan: Classes mask: 1 from: i + 1 to: end) - 1] ifFalse: [i]].
    ^i
  ]
  "symbole des octets de pos à stop (exclu), pos avancé (pas de saut de ligne dedans)"
  symbolTo: stop [ | s | s := source primSymbolFrom: pos + 1 to: stop. pos := stop. ^s ]
  "jeton qui peut être suivi d'un opérateur binaire (un « - » qui suit est alors une soustraction)"
  operand: aKind text: t [ kind := aKind. text := t. operand := true. ^aKind ]
  token: aKind text: t [ kind := aKind. text := t. operand := false. ^aKind ]
  fail: msg [ ^self token: #error text: msg ]
  "blancs et commentaires"
  skip [
    | p k |
    [p := self span: 4.
     p > pos ifTrue: [self jump: p - pos].
     pos < end and: [(source basicAt: pos + 1) = 34]] whileTrue: [
      pos := pos + 1.
      k := source indexOfSubstring: DoubleQuote startingAt: pos + 1.
      (k = 0 or: [k > end]) ifTrue: [self jump: end - pos] ifFalse: [self jump: k - pos]]
  ]

  "jeton suivant ; rend son genre"
  next [
    | c |
    self skip.
    tokLine := line. tokStart := pos. value := 0. text := nil.
    pos < end ifFalse: [^self token: #eof text: nil].
    c := source basicAt: pos + 1.
    ^self perform: (Dispatch at: c + 1)
  ]
  scanIdentifier [
    | s |
    s := self span: 1.
    (s < end and: [(source basicAt: s + 1) = 58 and: [(s + 1 < end ifTrue: [source basicAt: s + 2] ifFalse: [0]) ~= 61]])
      ifTrue: [s := source primSymbolFrom: pos + 1 to: s + 1. pos := pos + s size. ^self token: #keyword text: s].
    ^self operand: #ident text: (self symbolTo: s)
  ]
  scanNumber [ ^self number: false ]
  scanPunct [ | k | k := Punct at: (source basicAt: pos + 1) + 1. pos := pos + 1. ^(k == #rpar or: [k == #rbrack or: [k == #rbrace]]) ifTrue: [self operand: k text: nil] ifFalse: [self token: k text: nil] ]
  scanBinary [ ^self token: #binary text: (self symbolTo: (self span: 2)) ]
  scanBad [ self advance. ^self fail: 'unexpected character' ]
  scanCharacter [
    | piece |
    pos := pos + 1.
    self char = 0 ifTrue: [^self fail: 'character expected after $'].
    value := self char.
    value < 128 ifTrue: [self advance. ^self operand: #char text: nil].
    "un caractère UTF-8 entier ($é = 233) ; un octet invalide vaut lui-même"
    piece := source copyFrom: pos + 1 to: (pos + 4 min: end).
    value := piece codePoints first.
    pos := pos + (piece byteIndexOfCodePoint: 1).
    ^self operand: #char text: nil
  ]
  scanColon [
    pos := pos + 1.
    self char = 61 ifTrue: [pos := pos + 1. ^self token: #assign text: nil].
    ^self token: #colon text: nil
  ]
  scanMinus [
    ((self class isDigit: (self charAt: 1)) and: [operand not]) ifTrue: [pos := pos + 1. ^self number: true].
    ^self scanBinary
  ]
  scanBar [
    (self class isBinaryChar: (self charAt: 1)) ifTrue: [^self scanBinary].
    pos := pos + 1.
    ^self token: #bar text: nil
  ]

  "chaîne entre apostrophes (une apostrophe doublée en vaut une)"
  scanString [
    | out open k |
    out := nil.
    pos := pos + 1.
    open := true.
    [open] whileTrue: [
      k := source indexOfSubstring: Quote startingAt: pos + 1.
      k := (k = 0 or: [k > end]) ifTrue: [end - pos] ifFalse: [k - 1 - pos].
      out := out isNil
        ifTrue: [source copyFrom: pos + 1 to: pos + k]
        ifFalse: [out , (source copyFrom: pos + 1 to: pos + k)].
      self jump: k.
      pos < end
        ifFalse: [open := false]
        ifTrue: [
          (self charAt: 1) = 39
            ifTrue: [out := out , Quote. pos := pos + 2]
            ifFalse: [pos := pos + 1. open := false]]].
    (pos > 0 and: [(source basicAt: pos) = 39]) ifTrue: [^self operand: #string text: out].
    ^self fail: 'unterminated string'
  ]

  "entier décimal ou en base Nr (2 <= N <= 36 ; -16rFF, 16r-FF) ; negative : un « - » a été lu.
   Décimal suivi de e et de chiffres : exposant (1e10, au plus MaxExponent). La valeur est
   accumulée avec son signe (w) ; au-delà des SmallIntegers, un grand entier (#large)."
  number: negative [
    | w radix bad msg neg d c k |
    w := 0. radix := 10. bad := false. msg := 'invalid digit for radix'. neg := negative.
    [(c := self char) >= 48 and: [c <= 57]] whileTrue: [
      d := c - 48.
      w := neg ifTrue: [w * 10 - d] ifFalse: [w * 10 + d].
      pos := pos + 1].
    (c = 46 and: [StScanner isDigit: (self charAt: 1)]) ifTrue: [^self float].
    (c = 101 and: [StScanner isDigit: (self charAt: 1)]) ifTrue: [
      pos := pos + 1. k := 0.
      [StScanner isDigit: self char] whileTrue: [
        k <= MaxExponent ifTrue: [k := k * 10 + (self char - 48)].
        pos := pos + 1].
      k > MaxExponent ifTrue: [^self fail: 'exponent too large'].
      ^self integer: w * (10 raisedTo: k)].
    (c = 114 and: [w abs <= 36 and: [w abs >= 2]]) ifTrue: [
      radix := w abs. w := 0.
      pos := pos + 1.
      (self char = 45 and: [neg not]) ifTrue: [neg := true. pos := pos + 1].
      (self class digitValue: self char) >= radix ifTrue: [bad := true].
      [(d := self class digitValue: self char) < radix] whileTrue: [
        w := neg ifTrue: [w * radix - d] ifFalse: [w * radix + d].
        pos := pos + 1].
      (bad not and: [((Classes at: self char + 1) bitAnd: 1) = 1]) ifTrue: [bad := true]].
    bad ifTrue: [
      pos := self span: 1.
      ^self fail: msg].
    ^self integer: w
  ]
  integer: w [
    value := w.
    ^self operand: (w class == SmallInteger ifTrue: [#int] ifFalse: [#large]) text: nil
  ]
  "flottant (pos sur le point) : chiffres, puis exposant facultatif e [-] chiffres ; le texte du
   jeton, signe compris, est lu par Float readFrom: (comme text->float du lexer Lisp)"
  float [
    pos := pos + 1.
    [StScanner isDigit: self char] whileTrue: [pos := pos + 1].
    (self char = 101 and: [(StScanner isDigit: (self charAt: 1))
        or: [(self charAt: 1) = 45 and: [StScanner isDigit: (self charAt: 2)]]]) ifTrue: [
      pos := pos + 1.
      self char = 45 ifTrue: [pos := pos + 1].
      [StScanner isDigit: self char] whileTrue: [pos := pos + 1]].
    value := Float readFrom: (source copyFrom: tokStart + 1 to: pos).
    ^self operand: #float text: nil
  ]
  "après # : symbole, #(, #[ ou #'texte'"
  scanHash [
    | c |
    pos := pos + 1.
    c := self char.
    c = 40 ifTrue: [pos := pos + 1. ^self token: #hashpar text: nil].
    c = 91 ifTrue: [pos := pos + 1. ^self token: #hashbrack text: nil].
    (self class isLetter: c) ifTrue: [^self operand: #symbol text: (self symbolTo: self symbolSpan)].
    (self class isBinaryChar: c) ifTrue: [^self operand: #symbol text: (self symbolTo: (self span: 2))].
    c = 39 ifTrue: [
      self next = #string ifTrue: [^self operand: #symbol text: text asSymbol].
      ^self fail: 'bad symbol'].
    ^self fail: 'bad symbol'
  ]
]

String extend [
  "premier indice k (i <= k <= j) dont l'octet b vérifie ((table at: b + 1) bitAnd: mask) = 0,
   ou j + 1 (table : ByteArray de 256 classes) ; prim 233"
  primSpan: table mask: mask from: i to: j [
    <primitive: #stringSpanMaskFrom>
    | k |
    k := i.
    [k <= j and: [((table at: (self basicAt: k) + 1) bitAnd: mask) ~= 0]] whileTrue: [k := k + 1].
    ^k
  ]
  "nombre d'octets égaux à b entre i et j ; prim 234"
  primCount: b from: i to: j [
    <primitive: #stringCountFromTo>
    | n |
    n := 0.
    i to: j do: [:k | (self basicAt: k) = b ifTrue: [n := n + 1]].
    ^n
  ]
  "symbole des octets i..j ; prim 235"
  primSymbolFrom: i to: j [
    <primitive: #stringSymbolFromTo>
    ^(self copyFrom: i to: j) asSymbol
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ByteArray Float Object OrderedCollection SmallInteger String"
