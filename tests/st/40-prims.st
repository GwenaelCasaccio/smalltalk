"avec rt"
"Primitives : arithmétique et comparaisons des SmallInteger (échecs : le code de repli rend le
 receveur), identité, classe, taille, accès indexés, création d'instances, perform:, sortie ; les
 objets gardés d'un test à l'autre le sont par des racines"
SysModule subclass: RtPrims [
  Str := 0.
  Arr := 0.
  ClsP := 0.
  InstP := 0.
  Vec := 0.
  Bytes := 0.
  RtPrims class >> sym: s [
    <returns: 'Oop'>
    ^Lisp call: 'st-symbol' with: s
  ]
  RtPrims class >> root: r [
    <returns: 'Oop'>
    ^Lisp call: 'root-get' with: r
  ]
  RtPrims class >> int: o [
    <args: #('Oop')>
    ^Lisp call: 'int-val' with: o
  ]
  RtPrims class >> keep: o [
    <args: #('Oop')>
    ^Lisp call: 'root-add!' with: o
  ]
  "envoi à la racine r ; argument x : un entier étiqueté (ou nil, true, false : créés par om-init!
   dans l'ancien tas, ils ne bougent pas)"
  RtPrims class >> send: r sel: s [
    <returns: 'Oop'>
    | sel |
    sel := self sym: s.
    ^Lisp call: 'st-send0' with: (self root: r) with: sel
  ]
  RtPrims class >> send: r sel: s with: x [
    <returns: 'Oop'>
    | sel |
    sel := self sym: s.
    ^Lisp call: 'st-send1' with: (self root: r) with: sel with: x
  ]
  "argument : la racine a"
  RtPrims class >> send: r sel: s withRoot: a [
    <returns: 'Oop'>
    | sel |
    sel := self sym: s.
    ^Lisp call: 'st-send1' with: (self root: r) with: sel with: (self root: a)
  ]
  RtPrims class >> send: r sel: s with: x with: y [
    <returns: 'Oop'>
    | sel |
    sel := self sym: s.
    ^Lisp call: 'st-send2' with: (self root: r) with: sel with: x with: y
  ]
  RtPrims class >> send: r sel: s with: x withRoot: a [
    <returns: 'Oop'>
    | sel |
    sel := self sym: s.
    ^Lisp call: 'st-send2' with: (self root: r) with: sel with: x with: (self root: a)
  ]
  "envoi à l'entier rcv"
  RtPrims class >> int: rcv sel: s with: x [
    <returns: 'Oop'>
    | sel |
    sel := self sym: s.
    ^Lisp call: 'st-send1' with: (Lisp call: 'st-int' with: rcv) with: sel with: x
  ]
  RtPrims class >> int: rcv sel: s withRoot: a [
    <returns: 'Oop'>
    | sel |
    sel := self sym: s.
    ^Lisp call: 'st-send1' with: (Lisp call: 'st-int' with: rcv) with: sel with: (self root: a)
  ]
  RtPrims class >> check: rcv sel: s arg: arg int: expected [
    Rt eq: (self int: (self int: rcv sel: s with: (Lisp call: 'st-int' with: arg))) to: expected.
    ^0
  ]
  RtPrims class >> check: rcv sel: s arg: arg bool: expected [
    | r |
    r := self int: rcv sel: s with: (Lisp call: 'st-int' with: arg).
    expected = 1 ifTrue: [Rt same: r as: (Lisp at: 'st-true')] ifFalse: [Rt same: r as: (Lisp at: 'st-false')].
    ^0
  ]
  RtPrims class >> setUp [
    | a |
    Lisp call: 'om-init!' with: 262144.
    Str := self keep: (Lisp call: 'st-string' with: 'abc').
    Arr := self keep: (Lisp call: 'array-new' with: 2).
    ClsP := self keep: (Lisp call: 'make-class' with: 'P' with: (Lisp at: 'cls-object') with: (Lisp at: 'fmt-ptr') with: 2).
    InstP := self keep: (self send: ClsP sel: 'basicNew').
    Vec := self keep: (self send: (self keep: (Lisp at: 'cls-array')) sel: 'basicNew:' with: (Lisp call: 'st-int' with: 5)).
    Bytes := self keep: (self send: (self keep: (Lisp at: 'cls-string')) sel: 'basicNew:' with: (Lisp call: 'st-int' with: 4)).
    "P>>pp ^20 perform: #- with: 5"
    a := Lisp call: 'asm-new' with: 0 with: 0.
    Lisp call: 'asm-op!' with: a with: (Lisp at: 'op-push-lit') with: (Lisp call: 'asm-lit!' with: a with: (Lisp call: 'st-int' with: 20)) with: 0.
    Lisp call: 'asm-op!' with: a with: (Lisp at: 'op-push-lit') with: (Lisp call: 'asm-lit!' with: a with: (self sym: '-')) with: 0.
    Lisp call: 'asm-op!' with: a with: (Lisp at: 'op-push-lit') with: (Lisp call: 'asm-lit!' with: a with: (Lisp call: 'st-int' with: 5)) with: 0.
    Lisp call: 'asm-op!' with: a with: (Lisp at: 'op-send') with: (Lisp call: 'asm-lit!' with: a with: (self sym: 'perform:with:')) with: 2.
    Lisp call: 'asm-op!' with: a with: (Lisp at: 'op-return-top') with: 0 with: 0.
    self install: a in: ClsP sel: 'pp'.
    "état laissé par le niveau principal du test Lisp, avant les tests suivants"
    self send: Str sel: 'basicAt:put:' with: (Lisp call: 'st-int' with: 1) with: (Lisp call: 'st-int' with: 122).
    self send: Arr sel: 'basicAt:put:' with: (Lisp call: 'st-int' with: 2) withRoot: Str.
    ^0
  ]
  RtPrims class >> install: a in: owner sel: s [
    | m sel |
    m := self keep: (Lisp call: 'asm-finish!' with: a with: (self sym: s) with: (self root: owner)).
    sel := self sym: s.
    ^Lisp call: 'method-install!' with: (self root: owner) with: sel with: (self root: m)
  ]
  RtPrims class >> testArithmetique [
    self check: 3 sel: '+' arg: 4 int: 7.
    self check: -3 sel: '-' arg: 4 int: -7.
    self check: 6 sel: '*' arg: -7 int: -42.
    self check: 7 sel: '//' arg: 2 int: 3.
    self check: -7 sel: '//' arg: 2 int: -4.
    self check: 7 sel: '//' arg: -2 int: -4.
    self check: -7 sel: 'quo:' arg: 2 int: -3.
    self check: 7 sel: '\\' arg: 3 int: 1.
    self check: -7 sel: '\\' arg: 3 int: 2.
    self check: 7 sel: '\\' arg: -3 int: -2.
    self check: 12 sel: 'bitAnd:' arg: 10 int: 8.
    self check: 12 sel: 'bitOr:' arg: 10 int: 14.
    self check: 12 sel: 'bitXor:' arg: 10 int: 6.
    self check: 3 sel: 'bitShift:' arg: 4 int: 48.
    self check: 48 sel: 'bitShift:' arg: -4 int: 3.
    self check: -48 sel: 'bitShift:' arg: -4 int: -3.
    self check: -5 sel: 'bitShift:' arg: -100 int: -1.
    "comparaisons"
    self check: 1 sel: '<' arg: 2 bool: 1.
    self check: 2 sel: '<' arg: 2 bool: 0.
    self check: 2 sel: '<=' arg: 2 bool: 1.
    self check: 3 sel: '>' arg: 2 bool: 1.
    self check: 2 sel: '>=' arg: 3 bool: 0.
    self check: 5 sel: '=' arg: 5 bool: 1.
    self check: 5 sel: '~=' arg: 5 bool: 0.
    "échecs : le code de repli rend le receveur (division par zéro, mauvais argument)"
    self check: 5 sel: '//' arg: 0 int: 5.
    self check: 5 sel: '\\' arg: 0 int: 5.
    self check: 5 sel: 'quo:' arg: 0 int: 5.
    Rt eq: ((self int: 5 sel: '+' with: ((Lisp at: 'st-nil') as: 'Word')) as: 'Word') to: (Lisp call: 'st-int' with: 5).
    Rt eq: ((self int: 5 sel: '<' withRoot: (self keep: (self sym: 'x'))) as: 'Word') to: (Lisp call: 'st-int' with: 5).
    ^0
  ]
  RtPrims class >> testArithmetique2 [
    | big |
    big := 4611686018427387903.
    self check: big sel: '+' arg: 1 int: big.
    self check: big sel: '*' arg: 2 int: big.
    self check: 3 sel: 'bitShift:' arg: 62 int: 3.
    self check: 3 sel: 'bitShift:' arg: 70 int: 3.
    self check: 0 - big - 1 sel: '-' arg: 1 int: 0 - big - 1.
    "* sur 63 bits : un produit qui tient réussit, sinon la primitive échoue (repli : le receveur)"
    self check: 3000000000 sel: '*' arg: 3 int: 9000000000.
    self check: 2147483648 sel: '*' arg: 2147483647 int: 4611686016279904256.
    self check: 2147483648 sel: '*' arg: 2147483648 int: 2147483648.
    self check: 0 - big - 1 sel: '*' arg: -1 int: 0 - big - 1.
    self check: 0 - big - 1 sel: '*' arg: 1 int: 0 - big - 1.
    "quotients qui ne tiennent pas (minVal par -1) : échec"
    self check: 0 - big - 1 sel: '//' arg: -1 int: 0 - big - 1.
    self check: 0 - big - 1 sel: 'quo:' arg: -1 int: 0 - big - 1.
    self check: 0 - big - 1 sel: '\\' arg: -1 int: 0.
    ^0
  ]
  "identité, classe, taille, accès indexés"
  RtPrims class >> testIdentiteClasseTailleAccesIndexes [
    | other |
    Rt same: (self send: Str sel: '==' withRoot: Str) as: (Lisp at: 'st-true').
    other := self keep: (Lisp call: 'st-string' with: 'abc').
    Rt same: (self send: Str sel: '==' withRoot: other) as: (Lisp at: 'st-false').
    Rt same: (self send: Str sel: 'class') as: (Lisp at: 'cls-string').
    Rt same: (self int: 3 sel: 'class') as: (Lisp at: 'cls-smallint').
    Rt eq: (self int: (self send: Str sel: 'basicSize')) to: 3.
    Rt eq: (self int: (self send: Str sel: 'basicAt:' with: (Lisp call: 'st-int' with: 2))) to: 98.
    Rt same: (self send: Str sel: 'basicAt:' with: (Lisp call: 'st-int' with: 4)) as: (self root: Str).
    Rt same: (self send: Str sel: 'basicAt:' with: (Lisp call: 'st-int' with: 0)) as: (self root: Str).
    ^0
  ]
  RtPrims class >> int: rcv sel: s [
    <returns: 'Oop'>
    | sel |
    sel := self sym: s.
    ^Lisp call: 'st-send0' with: (Lisp call: 'st-int' with: rcv) with: sel
  ]
  RtPrims class >> testIdentiteClasseTailleAccesIndexes2 [
    Rt eq: (Lisp call: 'oop-byte-at' with: (self root: Str) with: 0) to: 122.
    Rt same: (self send: Str sel: 'basicAt:put:' with: (Lisp call: 'st-int' with: 1) with: (Lisp call: 'st-int' with: 300)) as: (self root: Str).
    ^0
  ]
  RtPrims class >> testIdentiteClasseTailleAccesIndexes3 [
    Rt same: (Lisp call: 'oop-at' with: (self root: Arr) with: 1) as: (self root: Str).
    Rt same: (self send: Arr sel: 'basicAt:' with: (Lisp call: 'st-int' with: 2)) as: (self root: Str).
    Rt same: (self send: Arr sel: 'basicAt:' with: (Lisp call: 'st-int' with: 1)) as: (Lisp at: 'st-nil').
    ^0
  ]
  "création d'instances"
  RtPrims class >> testCreationDInstances [
    Rt same: (Lisp call: 'oop-class' with: (self root: InstP)) as: (self root: ClsP).
    Rt eq: (Lisp call: 'oop-size' with: (self root: InstP)) to: 2.
    Rt eq: (self int: (self send: InstP sel: 'basicSize')) to: 0.
    ^0
  ]
  RtPrims class >> testCreationDInstances2 [
    Rt eq: (Lisp call: 'oop-size' with: (self root: Vec)) to: 5.
    Rt same: (Lisp call: 'oop-class' with: (self root: Vec)) as: (Lisp at: 'cls-array').
    ^0
  ]
  RtPrims class >> testCreationDInstances3 [
    | arr cls |
    Rt eq: (Lisp call: 'oop-size' with: (self root: Bytes)) to: 4.
    arr := self keep: (Lisp at: 'cls-array').
    Rt same: (self send: arr sel: 'basicNew:' with: (Lisp call: 'st-int' with: -1)) as: (Lisp at: 'cls-array').
    "perform:"
    cls := self keep: (self sym: 'class').
    Rt same: (self int: 3 sel: 'perform:' withRoot: cls) as: (Lisp at: 'cls-smallint').
    Rt eq: (self int: (self perform: 3 plus: 4)) to: 7.
    ^0
  ]
  "3 perform: #+ with: 4"
  RtPrims class >> perform: rcv plus: arg [
    <returns: 'Oop'>
    | plus sel |
    plus := self keep: (self sym: '+').
    sel := self sym: 'perform:with:'.
    ^Lisp call: 'st-send2' with: (Lisp call: 'st-int' with: rcv) with: sel with: (self root: plus) with: (Lisp call: 'st-int' with: arg)
  ]
  RtPrims class >> testCreationDInstances4 [
    Rt eq: (self int: (self send: InstP sel: 'pp')) to: 15.
    ^0
  ]
  "sortie (le test Lisp vérifiait le texte écrit, Hi puis -1205 : ici seulement que les primitives
   rendent leur receveur)"
  RtPrims class >> testSortie [
    Rt eq: ((self int: 0 sel: 'primPutChar:' with: (Lisp call: 'st-int' with: 72)) as: 'Word') to: (Lisp call: 'st-int' with: 0).
    Rt eq: ((self int: 0 sel: 'primPutChar:' with: (Lisp call: 'st-int' with: 105)) as: 'Word') to: (Lisp call: 'st-int' with: 0).
    Rt eq: ((self int: 0 sel: 'primPutChar:' with: (Lisp call: 'st-int' with: 10)) as: 'Word') to: (Lisp call: 'st-int' with: 0).
    Rt eq: ((self int: 0 sel: 'primPrintInt:' with: (Lisp call: 'st-int' with: -1205)) as: 'Word') to: (Lisp call: 'st-int' with: 0).
    ^0
  ]
  RtPrims class >> main [
    <lisp: 'rt-test!'>
    | k |
    k := Rt requested.
    k < 0 ifTrue: [Sys print: 10. ^0].
    self setUp.
    k caseOf: {
      [0] -> [self testArithmetique].
      [1] -> [self testArithmetique2].
      [2] -> [self testIdentiteClasseTailleAccesIndexes].
      [3] -> [self testIdentiteClasseTailleAccesIndexes2].
      [4] -> [self testIdentiteClasseTailleAccesIndexes3].
      [5] -> [self testCreationDInstances].
      [6] -> [self testCreationDInstances2].
      [7] -> [self testCreationDInstances3].
      [8] -> [self testCreationDInstances4].
      [9] -> [self testSortie]} otherwise: [Sys trap: 7].
    ^0
  ]
]
