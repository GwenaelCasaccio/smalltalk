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

"lecture d'un motif : OrderedCollection d'alternatives (OrderedCollection de RxNode). Le motif est lu
 par caractères (un caractère UTF-8 = un élément, quantifiable). La grammaire est totale : tout motif
 est lu, ou refusé par une RegexError (signalée par une action, là où aucune autre alternative ne peut
 réussir)."
Grammar subclass: RegexGrammar [
  RegexGrammar class >> grammar [ ^'
pattern   = alt:a ("|" alt)*:as -> [(OrderedCollection with: a) addAll: as; yourself]
alt       = item*
-- le cas le plus fréquent en premier : un caractère ordinaire
item      = atom:n quant?:q -> [q isNil ifFalse: [n quantifyMin: (q at: 1) max: (q at: 2)]. n]
          | "^" -> [RxNode kind: 4 arg: 0]
          | "$" -> [RxNode kind: 5 arg: 0]
          | ![pos]:p [*+?] -> [self nothingToRepeatAt: p]
quant     = [*+?]:c -> [c == $* ifTrue: [#(0 1000000)] ifFalse: [c == $+ ifTrue: [#(1 1000000)] ifFalse: [#(0 1)]]]
atom      = [^.[\\|^$*+?]:c -> [RxNode kind: 2 arg: c value]
          | "." -> [RxNode kind: 1 arg: 0]
          | set
          | "\\" (:d -> [self escaped: d value] | end -> [self signal: ''trailing backslash in ''])
-- ensemble : un ] en tête est un caractère ; \d \w \s \n \t ; a-z (pas a-])
set       = "[" "^"?:neg (elem(true):e elem(false)*:es -> [(OrderedCollection with: e) addAll: es; yourself] | -> [#()]):els
            ( "]" -> [| node | node := RxNode kind: 3 arg: 0. node negate: neg notNil.
                      els do: [:r | (r at: 1) == #class ifTrue: [node addClass: (r at: 2)] ifFalse: [node addRangeFrom: (r at: 1) to: (r at: 2)]].
                      node]
            | end -> [self signal: ''unterminated [ in ''] )
elem(first) = "\\" :c -> [self setEscape: c value]
          | (?[first] . | ~"]" .):lo "-" ~"]" :hi -> [hi value < lo value ifTrue: [self signal: ''bad range in '']. {lo value. hi value}]
          | (?[first] . | ~"]" .):c -> [{c value. c value}]
' ]
  signal: aString [ ^RegexError signal: aString , source ]
  nothingToRepeatAt: p [ ^RegexError signal: 'nothing to repeat at ' , p printString , ' in ' , source ]
  "nœud pour \d : classes, \n, \t ou caractère littéral"
  escaped: d [
    | node |
    (d = 100 or: [d = 119 or: [d = 115]]) ifTrue: [node := RxNode kind: 3 arg: 0. node addClass: d. ^node].
    (d = 68 or: [d = 87 or: [d = 83]]) ifTrue: [node := RxNode kind: 3 arg: 0. node addClass: d + 32. node negate: true. ^node].
    d = 110 ifTrue: [^RxNode kind: 2 arg: 10].
    d = 116 ifTrue: [^RxNode kind: 2 arg: 9].
    ^RxNode kind: 2 arg: d
  ]
  "\x dans un ensemble : {#class. code} ou un intervalle d'un caractère"
  setEscape: c [
    (c = 100 or: [c = 119 or: [c = 115]]) ifTrue: [^{#class. c}].
    c = 110 ifTrue: [^#(10 10)].
    c = 116 ifTrue: [^#(9 9)].
    ^{c. c}
  ]
]
Eval [ RegexGrammar compileGrammar ]

Object subclass: Regex [
  | source alts ignoreCase |
  Regex class >> on: pattern [ ^self on: pattern ignoreCase: false ]
  Regex class >> on: pattern ignoreCase: b [ ^self basicNew setSource: pattern ignoreCase: b ]
  setSource: p ignoreCase: b [ source := p. ignoreCase := b. self parse: p ]
  source [ ^source ]
  ignoreCase [ ^ignoreCase ]
  printOn: aStream [ aStream nextPutAll: 'Regex('; nextPutAll: source; nextPut: $) ]

  "--- analyse du motif (RegexGrammar)"
  parse: pattern [ alts := RegexGrammar parse: pattern ]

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

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Error Grammar Object OrderedCollection"
