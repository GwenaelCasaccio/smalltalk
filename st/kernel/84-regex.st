"Regex : expressions régulières réduites (par retour arrière) : . * + ? [abc] [^a-z] ^ $ | \d \w \s \D \W \S \n \t et \x pour protéger un caractère"
Error subclass: RegexError [
  description [ ^'Regex error' ]
  defaultAction [ ^self primFail: self messageText ]
]

"un élément du motif : kind 1 point, 2 caractère, 3 ensemble, 4 début de ligne, 5 fin de ligne"
Object subclass: RxNode [
  | kind arg ranges negate minCount maxCount quantified |
  RxNode class >> kind: k arg: a [ ^self basicNew setKind: k arg: a ]
  setKind: k arg: a [ kind := k. arg := a. ranges := OrderedCollection new. negate := false. minCount := 1. maxCount := 1. quantified := false ]
  kind [ ^kind ]
  minCount [ ^minCount ]
  maxCount [ ^maxCount ]
  quantified [ ^quantified ]
  quantifyMin: lo max: hi [ minCount := lo. maxCount := hi. quantified := true ]
  negate: b [ negate := b ]
  addRangeFrom: lo to: hi [ ranges add: lo; add: hi ]
  "classes prédéfinies : d w s"
  addClass: code [
    code = 100 ifTrue: [^self addRangeFrom: 48 to: 57].
    code = 119 ifTrue: [self addRangeFrom: 48 to: 57. self addRangeFrom: 65 to: 90. self addRangeFrom: 95 to: 95. ^self addRangeFrom: 97 to: 122].
    self addRangeFrom: 9 to: 13. self addRangeFrom: 32 to: 32
  ]
  lower: c [ c < 128 ifTrue: [^(c >= 65 and: [c <= 90]) ifTrue: [c + 32] ifFalse: [c]]. ^(Character value: c) asUnicodeLowercase value ]
  upper: c [ c < 128 ifTrue: [^(c >= 97 and: [c <= 122]) ifTrue: [c - 32] ifFalse: [c]]. ^(Character value: c) asUnicodeUppercase value ]
  inRanges: c [
    | i |
    i := 1.
    [i < ranges size] whileTrue: [
      ((c >= (ranges at: i)) and: [c <= (ranges at: i + 1)]) ifTrue: [^true].
      i := i + 2].
    ^false
  ]
  accepts: c ignoreCase: ic [
    | in |
    kind = 1 ifTrue: [^c ~= 10].
    kind = 2 ifTrue: [^(c = arg) or: [ic and: [(self lower: c) = (self lower: arg)]]].
    in := self inRanges: c.
    (in not and: [ic]) ifTrue: [in := (self inRanges: (self lower: c)) or: [self inRanges: (self upper: c)]].
    ^in == negate not
  ]
]

Object subclass: Regex [
  | source alts ignoreCase |
  Regex class >> on: pattern [ ^self on: pattern ignoreCase: false ]
  Regex class >> on: pattern ignoreCase: b [ ^self basicNew setSource: pattern ignoreCase: b ]
  setSource: p ignoreCase: b [ source := p. ignoreCase := b. self parse: p ]
  source [ ^source ]
  ignoreCase [ ^ignoreCase ]
  printOn: aStream [ aStream nextPutAll: 'Regex('; nextPutAll: source; nextPut: $) ]

  "--- analyse du motif"
  "le motif est lu par points de code (un caractère UTF-8 = un élément, quantifiable)"
  parse: pattern [
    | p cur i n c d node |
    p := pattern codePoints.
    alts := OrderedCollection new. cur := OrderedCollection new. i := 1. n := p size.
    [i <= n] whileTrue: [
      c := p at: i.
      c = 124 ifTrue: [alts add: cur. cur := OrderedCollection new]
        ifFalse: [
      c = 94 ifTrue: [cur add: (RxNode kind: 4 arg: 0)]
        ifFalse: [
      c = 36 ifTrue: [cur add: (RxNode kind: 5 arg: 0)]
        ifFalse: [
      c = 46 ifTrue: [cur add: (RxNode kind: 1 arg: 0)]
        ifFalse: [
      c = 91 ifTrue: [
        node := RxNode kind: 3 arg: 0.
        i := self parseSet: p from: i + 1 into: node.
        cur add: node]
        ifFalse: [
      (c = 42 or: [c = 43 or: [c = 63]]) ifTrue: [
        (cur notEmpty and: [cur last quantified not and: [cur last kind < 4]])
          ifFalse: [^RegexError signal: 'nothing to repeat at ' , i printString , ' in ' , pattern].
        c = 42 ifTrue: [cur last quantifyMin: 0 max: 1000000].
        c = 43 ifTrue: [cur last quantifyMin: 1 max: 1000000].
        c = 63 ifTrue: [cur last quantifyMin: 0 max: 1]]
        ifFalse: [
      c = 92 ifTrue: [
        i = n ifTrue: [^RegexError signal: 'trailing backslash in ' , pattern].
        i := i + 1.
        d := p at: i.
        cur add: (self escaped: d)]
        ifFalse: [cur add: (RxNode kind: 2 arg: c)]]]]]]].
      i := i + 1].
    alts add: cur
  ]
  "noeud pour \d : classes, \n, \t ou caractère littéral"
  escaped: d [
    | node |
    (d = 100 or: [d = 119 or: [d = 115]]) ifTrue: [node := RxNode kind: 3 arg: 0. node addClass: d. ^node].
    (d = 68 or: [d = 87 or: [d = 83]]) ifTrue: [node := RxNode kind: 3 arg: 0. node addClass: d + 32. node negate: true. ^node].
    d = 110 ifTrue: [^RxNode kind: 2 arg: 10].
    d = 116 ifTrue: [^RxNode kind: 2 arg: 9].
    ^RxNode kind: 2 arg: d
  ]
  "lit un ensemble après le [ ; renvoie l'indice du ] fermant"
  parseSet: p from: start into: node [
    | i n c lo hi first |
    i := start. n := p size. first := true.
    (i <= n and: [(p at: i) = 94]) ifTrue: [node negate: true. i := i + 1].
    [i <= n and: [first or: [(p at: i) ~= 93]]] whileTrue: [
      first := false.
      c := (p at: i).
      (c = 92 and: [i < n])
        ifTrue: [
          i := i + 1. c := (p at: i).
          (c = 100 or: [c = 119 or: [c = 115]])
            ifTrue: [node addClass: c]
            ifFalse: [
              c = 110 ifTrue: [c := 10].
              c = 116 ifTrue: [c := 9].
              node addRangeFrom: c to: c]]
        ifFalse: [
          (i + 2 <= n and: [(p at: i + 1) = 45 and: [(p at: i + 2) ~= 93]])
            ifTrue: [
              hi := (p at: i + 2).
              hi < c ifTrue: [^RegexError signal: 'bad range in ' , source].
              node addRangeFrom: c to: hi.
              i := i + 2]
            ifFalse: [node addRangeFrom: c to: c]].
      i := i + 1].
    i > n ifTrue: [^RegexError signal: 'unterminated [ in ' , source].
    ^i
  ]

  "--- recherche (positions en octets ; chaque élément consomme un caractère UTF-8 entier)"
  "point de code à l'octet i de s et sa longueur en octets : code * 8 + longueur"
  cpAt: i in: s [
    | b |
    b := s basicAt: i.
    b < 128 ifTrue: [^b * 8 + 1].
    ^(s primCodePointAt: i) ifNil: [b * 8 + 1]
  ]
  "position suivant la fin du filtrage de nodes[k..] à partir de i, ou 0"
  matchNodes: nodes at: k pos: i in: s [
    | node cnt size r p x ends |
    k > nodes size ifTrue: [^i].
    node := nodes at: k.
    node kind = 4 ifTrue: [^i = 1 ifTrue: [self matchNodes: nodes at: k + 1 pos: i in: s] ifFalse: [0]].
    node kind = 5 ifTrue: [^i = (s size + 1) ifTrue: [self matchNodes: nodes at: k + 1 pos: i in: s] ifFalse: [0]].
    size := s size. cnt := 0. p := i.
    "ends : position après chaque répétition (les caractères n'ont pas tous un octet)"
    [cnt < node maxCount and: [p <= size and: [x := self cpAt: p in: s. node accepts: x // 8 ignoreCase: ignoreCase]]]
      whileTrue: [
        cnt := cnt + 1. p := p + (x \\ 8).
        node maxCount > 1 ifTrue: [(ends ifNil: [ends := OrderedCollection new]) add: p]].
    [cnt >= node minCount] whileTrue: [
      r := self matchNodes: nodes at: k + 1 pos: (cnt = 0 ifTrue: [i] ifFalse: [ends isNil ifTrue: [p] ifFalse: [ends at: cnt]]) in: s.
      r > 0 ifTrue: [^r].
      cnt := cnt - 1].
    ^0
  ]
  "(début fin) de la première occurrence à partir de start (fin exclue : copyFrom: début to: fin - 1), ou nil ;
   les débuts essayés sont ceux des caractères"
  search: s from: start [
    | i r |
    i := start.
    [i <= (s size + 1)] whileTrue: [
      1 to: alts size do: [:a |
        r := self matchNodes: (alts at: a) at: 1 pos: i in: s.
        r > 0 ifTrue: [^Array with: i with: r]].
      i := i > s size ifTrue: [i + 1] ifFalse: [i + ((self cpAt: i in: s) \\ 8)]].
    ^nil
  ]
  search: s [ ^self search: s from: 1 ]
  "vrai si le motif apparaît quelque part dans s"
  matches: s [ ^(self search: s from: 1) notNil ]
  "vrai si le motif couvre toute la chaîne"
  fullMatches: s [
    1 to: alts size do: [:a | ((self matchNodes: (alts at: a) at: 1 pos: 1 in: s) = (s size + 1)) ifTrue: [^true]].
    ^false
  ]
  "toutes les occurrences successives sans recouvrement : liste de (début fin)"
  allMatches: s [
    | out i m |
    out := OrderedCollection new. i := 1.
    [i <= (s size + 1) and: [(m := self search: s from: i) notNil]] whileTrue: [
      out add: m.
      i := (m at: 2) > (m at: 1) ifTrue: [m at: 2] ifFalse: [(m at: 2) + 1]].
    ^out
  ]
]
