"avec rt"
"Étiquette des flottants immédiats (SmallFloat64, codage de Spur) : aller-retour exact des bits,
 classes, et objets qui contiennent des flottants à travers les collectes et le compactage ; les
 propriétés du test Lisp (gen-int) sont des tirages pseudo-aléatoires déterministes (xorshift)"
SysModule subclass: RtFloattag [
  One := 0.
  Seed := 88172645463325252.
  RtFloattag class >> setUp [
    Lisp call: 'om-init!' with: 65536.
    One := self imm: (self bits: '1.5').
    ^0
  ]
  "bits du flottant écrit dans la chaîne s"
  RtFloattag class >> bits: s [ ^Float read: s count: (Memory stringLength: s) ]
  "flottant immédiat de bits w, en mot"
  RtFloattag class >> imm: w [ ^(Lisp call: 'float-imm' with: w) as: 'Word' ]
  RtFloattag class >> immBits: o [ ^Lisp call: 'float-imm-bits' with: o ]
  RtFloattag class >> immOk: w [ ^Lisp call: 'float-imm-ok?' with: w ]
  RtFloattag class >> rt: s [
    | w |
    w := self bits: s.
    (self immOk: w) = 0 ifTrue: [^-1].
    ^(self immBits: (self imm: w)) = w
  ]
  RtFloattag class >> testRoundTripOfTheBits [
    Rt eq: (self rt: '1.0') to: 1.
    Rt eq: (self rt: '-1.0') to: 1.
    Rt eq: (self rt: '0.0') to: 1.
    Rt eq: (self rt: '-0.0') to: 1.
    Rt eq: (self rt: '3.141592653589793') to: 1.
    Rt eq: (self rt: '1e38') to: 1.
    Rt eq: (self rt: '-1e-38') to: -1.
    Rt eq: (self rt: '1.2e-38') to: 1.
    Rt eq: (self rt: '5e-324') to: -1.
    Rt eq: (self rt: '1e300') to: -1.
    Rt eq: (self rt: 'inf') to: -1.
    Rt eq: (self rt: 'NaN') to: -1.
    ^0
  ]
  "bornes de l'exposant : 897..1151 immédiats, 896 et 1152 non"
  RtFloattag class >> testExponentBounds [
    | w |
    Rt eq: (self immOk: 897 << 52) to: 1.
    Rt eq: (self immOk: 1151 << 52) to: 1.
    Rt eq: (self immOk: 896 << 52) to: 0.
    Rt eq: (self immOk: 1152 << 52) to: 0.
    w := (1151 << 52) bitOr: (Lisp at: 'float-low-mask').
    Rt eq: (self immBits: (self imm: w)) to: w.
    ^0
  ]
  "un flottant immédiat n'est ni un entier ni un pointeur ; sa classe est SmallFloat64 ; ±0 sont
   distincts"
  RtFloattag class >> testClasses [
    Rt eq: (Lisp call: 'float?' with: One) to: 1.
    Rt eq: (Lisp call: 'int?' with: One) to: 0.
    Rt eq: (Lisp call: 'ptr?' with: One) to: 0.
    Rt ne: (Lisp call: 'imm?' with: One) to: 0.
    Rt same: (Lisp call: 'oop-class' with: One) as: (Lisp at: 'cls-smallfloat').
    Rt same: (Lisp call: 'class-super' with: (Lisp at: 'cls-smallfloat')) as: (Lisp at: 'cls-float').
    Rt same: (Lisp call: 'oop-class' with: (Lisp call: 'st-int' with: 3)) as: (Lisp at: 'cls-smallint').
    Rt eq: (Lisp call: 'ptr?' with: (Lisp at: 'st-nil')) to: 1.
    Rt ne: (self imm: (self bits: '0.0')) to: (self imm: (self bits: '-0.0')).
    ^0
  ]
  "des flottants rangés dans des objets survivent aux collectes et au compactage"
  RtFloattag class >> testFloatsInObjectsSurviveCollections [
    | arr r a2 i |
    arr := Lisp call: 'array-new' with: 50.
    i := 0.
    [i < 50] whileTrue: [Lisp call: 'oop-at-put!' with: arr with: i with: (self imm: (self immBits: One)). i := i + 1].
    Lisp call: 'oop-at-put!' with: arr with: 7 with: (self imm: (self bits: '-0.0')).
    Lisp call: 'oop-at-put!' with: arr with: 8 with: (self imm: (self bits: '0.0')).
    r := Lisp call: 'root-add!' with: arr.
    i := 0.
    [i < 200] whileTrue: [Lisp call: 'array-new' with: 20. i := i + 1].
    Lisp call: 'gc!'.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Lisp call: 'gc-compact!'.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    a2 := Lisp call: 'root-get' with: r.
    Rt eq: ((Lisp call: 'oop-at' with: a2 with: 0) as: 'Word') to: One.
    Rt eq: ((Lisp call: 'oop-at' with: a2 with: 49) as: 'Word') to: One.
    Rt eq: (self immBits: ((Lisp call: 'oop-at' with: a2 with: 7) as: 'Word')) to: 1 << 63.
    Rt eq: (self immBits: ((Lisp call: 'oop-at' with: a2 with: 8) as: 'Word')) to: 0.
    ^0
  ]
  "tirage suivant (xorshift64)"
  RtFloattag class >> next [
    | x |
    x := Seed.
    x := x bitXor: x << 13.
    x := x bitXor: x >>> 7.
    x := x bitXor: x << 17.
    Seed := x.
    ^x
  ]
  "propriété : n'importe quels bits d'un flottant dont l'exposant est immédiat (ou ±0.0) font
   l'aller-retour, sont un flottant (ni entier ni pointeur) ; les autres sont refusés"
  RtFloattag class >> floatBitsOk: w [
    | e zero f |
    e := (w >>> 52) bitAnd: 2047.
    zero := (w bitAnd: 9223372036854775807) = 0.
    (self immOk: w) = 0 ifTrue: [^zero not and: [e < 897 or: [e > 1151]]].
    (zero or: [e >= 897 and: [e <= 1151]]) ifFalse: [^false].
    f := self imm: w.
    ^(self immBits: f) = w and: [(Lisp call: 'float?' with: f) ~= 0 and: [(Lisp call: 'int?' with: f) = 0 and: [(Lisp call: 'ptr?' with: f) = 0]]]
  ]
  RtFloattag class >> testFloatTagProperty [
    | k w |
    k := 0.
    [k < 2000] whileTrue: [
      w := self next.
      (self floatBitsOk: w) ifFalse: [Sys print: w. Sys trap: 7].
      k := k + 1].
    "exposants près des bornes : des bits bas au hasard, l'exposant dans [890, 1160], et ±0.0"
    k := 0.
    [k < 2000] whileTrue: [
      w := (self next bitAnd: (1 << 52) - 1) + ((890 + ((self next >>> 1) rem: 271)) << 52).
      (self next bitAnd: 1) = 1 ifTrue: [w := w bitOr: 1 << 63].
      (self floatBitsOk: w) ifFalse: [Sys print: w. Sys trap: 7].
      k := k + 1].
    Rt true: (self floatBitsOk: 0).
    Rt true: (self floatBitsOk: 1 << 63).
    ^0
  ]
  "SmallInteger : tout entier de 63 bits fait l'aller-retour et reste un entier"
  RtFloattag class >> smallIntOk: n [
    | o |
    o := Lisp call: 'st-int' with: n.
    ^(Lisp call: 'int-val' with: o) = n and: [(Lisp call: 'int?' with: o) ~= 0 and: [(Lisp call: 'float?' with: o) = 0 and: [(Lisp call: 'ptr?' with: o) = 0]]]
  ]
  RtFloattag class >> testSmallIntTagProperty [
    | k n |
    Rt true: (self smallIntOk: 4611686018427387903).
    Rt true: (self smallIntOk: -4611686018427387904).
    Rt true: (self smallIntOk: 0).
    k := 0.
    [k < 2000] whileTrue: [
      n := self next >> 1.
      (self smallIntOk: n) ifFalse: [Sys print: n. Sys trap: 7].
      k := k + 1].
    ^0
  ]
  RtFloattag class >> main [
    <lisp: 'rt-test!'>
    | k |
    k := Rt requested.
    k < 0 ifTrue: [Sys print: 6. ^0].
    self setUp.
    k caseOf: {
      [0] -> [self testRoundTripOfTheBits].
      [1] -> [self testExponentBounds].
      [2] -> [self testClasses].
      [3] -> [self testFloatsInObjectsSurviveCollections].
      [4] -> [self testFloatTagProperty].
      [5] -> [self testSmallIntTagProperty]} otherwise: [Sys trap: 7].
    ^0
  ]
]
