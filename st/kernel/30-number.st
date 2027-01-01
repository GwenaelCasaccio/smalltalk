"Noyau : Magnitude, Number, Integer, Character, Interval"

SequenceableCollection subclass: Interval [
  | first last step |
  Interval class >> from: a to: b by: s [ ^self basicNew setFrom: a to: b by: s ]
  setFrom: a to: b by: s [ first := a. last := b. step := s ]
  do: aBlock [
    | i |
    i := first.
    step > 0
      ifTrue: [[i <= last] whileTrue: [aBlock value: i. i := i + step]]
      ifFalse: [[i >= last] whileTrue: [aBlock value: i. i := i + step]]
  ]
  size [
    step > 0
      ifTrue: [last < first ifTrue: [^0]. ^(last - first) // step + 1]
      ifFalse: [last > first ifTrue: [^0]. ^(first - last) // step negated + 1]
  ]
  at: i [ ^first + (i - 1 * step) ]
]

Magnitude extend [
  < other [ ^self subclassResponsibility ]
  > other [ ^other < self ]
  <= other [ ^(other < self) not ]
  >= other [ ^(self < other) not ]
  between: a and: b [ ^self >= a and: [self <= b] ]
  max: other [ ^self > other ifTrue: [self] ifFalse: [other] ]
  min: other [ ^self < other ifTrue: [self] ifFalse: [other] ]
]

Number extend [
  isNumber [ ^true ]
  negated [ ^0 - self ]
  abs [ ^self < 0 ifTrue: [self negated] ifFalse: [self] ]
  sign [ ^self < 0 ifTrue: [-1] ifFalse: [self > 0 ifTrue: [1] ifFalse: [0]] ]
  isZero [ ^self = 0 ]
  squared [ ^self * self ]
  positive [ ^self >= 0 ]
  strictlyPositive [ ^self > 0 ]
  negative [ ^self < 0 ]
  to: stop [ ^Interval from: self to: stop by: 1 ]
  to: stop by: step [ ^Interval from: self to: stop by: step ]
  to: stop do: aBlock [
    | i |
    i := self.
    [i <= stop] whileTrue: [aBlock value: i. i := i + 1]
  ]
  to: stop by: step do: aBlock [
    | i |
    i := self.
    step > 0
      ifTrue: [[i <= stop] whileTrue: [aBlock value: i. i := i + step]]
      ifFalse: [[i >= stop] whileTrue: [aBlock value: i. i := i + step]]
  ]
]

Integer extend [
  "entier écrit en base (2 à 36, chiffres 0-9 puis A-Z ou a-z, signe - en tête), nil si invalide ;
   prim 225 (repli : le même calcul en Smalltalk)"
  Integer class >> readFrom: aString radix: base [
    <primitive: #integerReadFromRadix>
    | n neg start d hi lo k |
    (base between: 2 and: 36) ifFalse: [^nil].
    aString isEmpty ifTrue: [^nil].
    neg := (aString at: 1) = $-.
    start := neg ifTrue: [2] ifFalse: [1].
    start > aString size ifTrue: [^nil].
    "long texte : la prim 225 n'en lit qu'une partie d'un coup ; haut * base^k + bas (k chiffres)"
    (aString isString and: [aString size > self readChars]) ifTrue: [
      k := aString size - start + 1 // 2.
      hi := self readFrom: (aString copyFrom: start to: aString size - k) radix: base.
      lo := self readFrom: (aString copyFrom: aString size - k + 1 to: aString size) radix: base.
      (hi isNil or: [lo isNil or: [lo < 0]]) ifTrue: [^nil].
      n := (hi * (base raisedTo: k)) + lo.
      ^neg ifTrue: [n negated] ifFalse: [n]].
    n := 0.
    start to: aString size do: [:i |
      d := (aString at: i) radixDigitValue.
      (d isNil or: [d >= base]) ifTrue: [^nil].
      n := neg ifTrue: [n * base - d] ifFalse: [n * base + d]].
    ^n
  ]
  isInteger [ ^true ]
  generality [ ^10 ]
  truncated [ ^self ]
  floor [ ^self ]
  ceiling [ ^self ]
  rounded [ ^self ]
  coerce: aNumber [ ^aNumber truncated ]
  "--- arithmétique générale (plan des nombres, étape 5) : SmallIntegers qui débordent et grands
   entiers. Les primitives 337-341 travaillent sur les magnitudes (valeurs absolues, SmallInteger ou
   grand entier) ; le signe est décidé ici. Un résultat qui tient est toujours un SmallInteger."
  + other [ other isInteger ifFalse: [^self retry: #+ coercing: other]. ^self sumWith: other negative: other negative ]
  - other [ other isInteger ifFalse: [^self retry: #- coercing: other]. ^self sumWith: other negative: other negative not ]
  "self + b, où b est compté avec le signe bneg"
  sumWith: b negative: bneg [
    | aneg c |
    aneg := self negative.
    aneg = bneg ifTrue: [^self primDigitAdd: b negative: aneg].
    c := self primDigitCompare: b.
    c = 0 ifTrue: [^0].
    c > 0 ifTrue: [^self primDigitSubtract: b negative: aneg].
    ^b primDigitSubtract: self negative: bneg
  ]
  * other [
    other isInteger ifFalse: [^self retry: #* coercing: other].
    ^self primDigitMultiply: other negative: self negative ~= other negative
  ]
  "{quotient tronqué vers zéro. reste du signe du receveur}"
  quoRem: other [
    other = 0 ifTrue: [^self divError: other].
    ^self primDigitDivide: other negative: self negative ~= other negative
  ]
  // other [
    | qr |
    other isInteger ifFalse: [^self retry: #// coercing: other].
    qr := self quoRem: other.
    ((qr at: 2) ~= 0 and: [self negative ~= other negative]) ifTrue: [^(qr at: 1) - 1].
    ^qr at: 1
  ]
  \\ other [
    | qr |
    other isInteger ifFalse: [^self retry: #\\ coercing: other].
    qr := self quoRem: other.
    ((qr at: 2) ~= 0 and: [self negative ~= other negative]) ifTrue: [^(qr at: 2) + other].
    ^qr at: 2
  ]
  quo: other [
    other isInteger ifFalse: [^self retry: #quo: coercing: other].
    ^(self quoRem: other) at: 1
  ]
  < other [
    other isInteger ifFalse: [^self retry: #< coercing: other].
    self negative = other negative ifFalse: [^self negative].
    ^self negative
      ifTrue: [(self primDigitCompare: other) > 0]
      ifFalse: [(self primDigitCompare: other) < 0]
  ]
  > other [ other isInteger ifFalse: [^self retry: #> coercing: other]. ^other < self ]
  <= other [ other isInteger ifFalse: [^self retry: #<= coercing: other]. ^(other < self) not ]
  >= other [ other isInteger ifFalse: [^self retry: #>= coercing: other]. ^(self < other) not ]
  = other [
    other isInteger ifFalse: [^self retryEqualityCoercing: other].
    ^self negative = other negative and: [(self primDigitCompare: other) = 0]
  ]
  ~= other [ ^(self = other) not ]
  negative [ ^self < 0 ]
  "décalage arithmétique (vers -infini à droite)"
  bitShift: n [
    n isInteger ifFalse: [^self arithError: n].
    n >= 0 ifTrue: [^self * (2 raisedTo: n)].
    ^self // (2 raisedTo: n negated)
  ]
  bitAnd: other [ ^self bitLogic: other op: 1 ]
  bitOr: other [ ^self bitLogic: other op: 2 ]
  bitXor: other [ ^self bitLogic: other op: 3 ]
  "opération bit à bit en complément à deux, octet par octet (un négatif x a les octets de
   l'inverse de |x| - 1)"
  bitLogic: other op: k [
    | n ra rb an bn neg bytes r |
    other isInteger ifFalse: [^self arithError: other].
    an := self negative. bn := other negative.
    n := (self digitLength max: other digitLength) + 1.
    ra := an ifTrue: [self abs - 1] ifFalse: [self].
    rb := bn ifTrue: [other abs - 1] ifFalse: [other].
    neg := k = 1 ifTrue: [an & bn] ifFalse: [k = 2 ifTrue: [an | bn] ifFalse: [an ~= bn]].
    bytes := ByteArray new: n.
    1 to: n do: [:i | | x y z |
      x := ra digitAt: i. an ifTrue: [x := 255 - x].
      y := rb digitAt: i. bn ifTrue: [y := 255 - y].
      z := k = 1 ifTrue: [x bitAnd: y] ifFalse: [k = 2 ifTrue: [x bitOr: y] ifFalse: [x bitXor: y]].
      bytes at: i put: (neg ifTrue: [255 - z] ifFalse: [z])].
    r := Integer fromBytes: bytes negative: false.
    ^neg ifTrue: [(r + 1) negated] ifFalse: [r]
  ]
  "magnitude : nombre d'octets, octet i (à partir de 1, 0 au-delà)"
  digitLength [
    | v n |
    v := self abs. n := 0.
    [v > 0] whileTrue: [n := n + 1. v := v bitShift: -8].
    ^n
  ]
  digitAt: i [ ^(self abs bitShift: (i - 1) * -8) bitAnd: 255 ]
  "entier de magnitude bytes (petit-boutiste)"
  Integer class >> fromBytes: bytes negative: aBoolean [
    | r |
    r := LargePositiveInteger basicNew: bytes size.
    1 to: bytes size do: [:i | r basicAt: i put: (bytes basicAt: i)].
    ^r primDigitAdd: 0 negative: aBoolean
  ]
  isLarge [ ^false ]
  primDigitAdd: b negative: aBoolean [ <primitive: #integerDigitAddNegative> ^self error: 'integer too large' ]
  primDigitSubtract: b negative: aBoolean [ <primitive: #integerDigitSubtractNegative> ^self error: 'integer too large' ]
  "prim 339 : produit d'un coup si le travail est borné (lg-mul-work produits de chiffres de 16 bits,
   ≈ une tranche de 10 ms : deux facteurs de 340 octets) ; au-delà, le repli découpe (Karatsuba) en appels bornés de la primitive,
   entre lesquels le processus peut être préempté. Même résultat, même erreur au-delà de 32 Ko."
  primDigitMultiply: b negative: aBoolean [
    <primitive: #integerDigitMultiplyNegative>
    | r |
    (b isInteger and: [aBoolean == true or: [aBoolean == false]]) ifFalse: [^self error: 'integer too large'].
    self byteSize + b byteSize > Integer maxBytes ifTrue: [^self error: 'integer too large'].
    r := Integer karatsuba: self abs with: b abs.
    ^r primDigitAdd: 0 negative: aBoolean
  ]
  "octets de la magnitude (sans octet nul en tête ; comme la lit le runtime)"
  byteSize [
    | v n |
    v := self abs. n := 0.
    [v > 0] whileTrue: [n := n + 1. v := v bitShift: -8].
    ^n
  ]
  "magnitude modulo 256^m, magnitude divisée par 256^m, magnitude fois 256^m (receveur positif ;
   par copies d'octets, en temps linéaire)"
  lowBytes: m [ ^m >= self byteSize ifTrue: [self] ifFalse: [self bitAnd: (1 bitShift: 8 * m) - 1] ]
  highBytes: m [ ^m >= self byteSize ifTrue: [0] ifFalse: [self bitShift: -8 * m] ]
  "k octets de la magnitude à partir de l'octet start (1 = le plus bas)"
  bytesFrom: start count: k [ ^(self highBytes: start - 1) lowBytes: k ]
  shiftBytes: m [
    | r v |
    (self = 0 or: [m = 0]) ifTrue: [^self].
    r := LargePositiveInteger basicNew: m + 8.
    v := self.
    1 to: 8 do: [:i | r basicAt: m + i put: (v bitAnd: 255). v := v bitShift: -8].
    ^r primDigitAdd: 0 negative: false
  ]
  "taille d'un grand entier au plus (octets : lg-max de 51-largeint.lisp)"
  Integer class >> maxBytes [ ^32768 ]
  "seuil (octets du plus petit facteur) sous lequel Karatsuba multiplie par la primitive"
  Integer class >> karatsubaBytes [ ^256 ]
  "produit des magnitudes a, b (positives) : Karatsuba au-dessus du seuil, la primitive en dessous
   (chaque appel borné : ses deux facteurs font au plus 2 seuils)"
  Integer class >> karatsuba: a with: b [ ^self karatsuba: a with: b threshold: self karatsubaBytes ]
  "seuil t (octets, au plus karatsubaBytes) : un seuil plus petit sert aux tests"
  Integer class >> karatsuba: a with: b threshold: t [
    | na nb m a0 a1 b0 b1 z0 z1 z2 |
    na := a byteSize. nb := b byteSize.
    na < nb ifTrue: [^self karatsuba: b with: a threshold: t].
    nb = 0 ifTrue: [^0].
    "assez petit pour un appel : le travail (produits de chiffres de 16 bits) d'un carré de t octets"
    (na + 1 // 2) * (nb + 1 // 2) <= ((t + 1 // 2) * (t + 1 // 2)) ifTrue: [^a primDigitMultiply: b negative: false].
    m := na + 1 // 2.
    a0 := a lowBytes: m. a1 := a highBytes: m.
    "facteur court : a en deux moitiés, chacune fois b"
    nb <= m ifTrue: [
      ^((self karatsuba: a1 with: b threshold: t) shiftBytes: m) + (self karatsuba: a0 with: b threshold: t)].
    b0 := b lowBytes: m. b1 := b highBytes: m.
    z0 := self karatsuba: a0 with: b0 threshold: t.
    z2 := self karatsuba: a1 with: b1 threshold: t.
    z1 := (self karatsuba: a0 + a1 with: b0 + b1 threshold: t) - z0 - z2.
    ^((z2 shiftBytes: m) + z1 shiftBytes: m) + z0
  ]
  "prim 340 : {quotient du signe donné. reste du signe du receveur} d'un coup si le travail est borné
   (lg-div-work : chiffres du quotient fois chiffres du diviseur, en 16 bits) ; au-delà, le repli
   divise par tranches d'octets du dividende, chaque appel de la primitive borné (division longue :
   le reste reste sous le diviseur, chaque tranche donne au plus ses octets de quotient)"
  primDigitDivide: b negative: aBoolean [
    <primitive: #integerDigitDivideNegative>
    | a d nd c pos q r qr chunk |
    (b isInteger and: [b ~= 0 and: [aBoolean == true or: [aBoolean == false]]])
      ifFalse: [^self error: 'integer too large'].
    a := self abs. d := b abs.
    nd := d byteSize + 1 // 2.
    "octets par tranche : c / 2 + 1 chiffres de quotient au plus (lg-div-too-long? de 51-largeint.lisp)"
    c := 2 * (((Integer divisionWork // nd) max: 2) - 1).
    q := 0. r := 0. pos := a byteSize.
    [pos > 0] whileTrue: [
      | k |
      k := c min: pos.
      chunk := a bytesFrom: pos - k + 1 count: k.
      pos := pos - k.
      r := (r shiftBytes: k) + chunk.
      qr := r primDigitDivide: d negative: false.
      q := (q shiftBytes: k) + (qr at: 1).
      r := qr at: 2].
    ^{q primDigitAdd: 0 negative: aBoolean. r primDigitAdd: 0 negative: self negative}
  ]
  "travail d'un appel de la prim 340 au plus (lg-div-work de 51-largeint.lisp)"
  Integer class >> divisionWork [ ^20000 ]
  primDigitCompare: b [ <primitive: #integerDigitCompare> ^self error: 'not an integer' ]
  "division exacte : un entier ; sinon une fraction réduite (7 / 2 = (7/2))"
  / other [
    other isInteger ifTrue: [^Fraction numerator: self denominator: other].
    ^self retry: #/ coercing: other
  ]
  divError: other [
    other = 0 ifTrue: [^self error: 'division by zero'].
    ^self arithError: other
  ]
  "reste du signe du receveur (quo:) ; calculé depuis \\ (du signe de l'argument) : minVal rem: -1
   vaut 0 alors que minVal quo: -1 déborde"
  rem: other [
    | m |
    m := self \\ other.
    (m ~= 0 and: [(m < 0) ~= (self < 0)]) ifTrue: [m := m - other].
    ^m
  ]
  hash [ ^self ]
  even [ ^self \\ 2 = 0 ]
  odd [ ^self \\ 2 = 1 ]
  isPrime [
    self < 2 ifTrue: [^false].
    2 to: self - 1 do: [:i | i * i > self ifTrue: [^true]. self \\ i = 0 ifTrue: [^false]].
    ^true
  ]
  factorial [
    | r |
    self < 0 ifTrue: [^self error: 'factorial of a negative number'].
    r := 1.
    2 to: self do: [:i | r := r * i].
    ^r
  ]
  gcd: other [
    | a b t |
    a := self abs. b := other abs.
    [b = 0] whileFalse: [t := a \\ b. a := b. b := t].
    ^a
  ]
  lcm: other [ ^self * other abs // (self gcd: other) ]
  "par carrés successifs ; exposant négatif : l'inverse (une fraction)"
  raisedTo: n [
    | r b k |
    n isInteger ifFalse: [^self asFloat raisedTo: n].
    n < 0 ifTrue: [^(self raisedTo: n negated) reciprocal].
    r := 1. b := self. k := n.
    [k > 0] whileTrue: [
      k odd ifTrue: [r := r * b].
      k := k // 2.
      k > 0 ifTrue: [b := b * b]].
    ^r
  ]
  timesRepeat: aBlock [
    | i |
    i := 1.
    [i <= self] whileTrue: [aBlock value. i := i + 1]
  ]
  asInteger [ ^self ]
  asCharacter [ ^Character value: self ]
  isVowelCode [ ^false ]
  printOn: aStream [ aStream nextPutAll: (self printString: 10) ]
  printString [ ^self printString: 10 ]
  displayString [ ^self printString: 10 ]
  "prim 223 (repli : le même calcul en Smalltalk)"
  printString: base [
    <primitive: #integerPrintString>
    | n s digits |
    (self isLarge and: [base isInteger and: [base between: 2 and: 36]]) ifTrue: [
      ^self negative ifTrue: ['-' , (self abs printMagnitude: base)] ifFalse: [self printMagnitude: base]].
    self = 0 ifTrue: [^'0'].
    n := self abs.
    s := WriteStream on: (String new: 8).
    digits := OrderedCollection new.
    [n > 0] whileTrue: [digits add: (n \\ base). n := n // base].
    self < 0 ifTrue: [s nextPut: $-].
    digits reverseDo: [:d | s nextPut: (Character value: (d < 10 ifTrue: [48 + d] ifFalse: [55 + d]))].
    ^s contents
  ]
  "écriture d'une magnitude (receveur positif) au-delà de ce que la prim 223 écrit d'un coup : des
   divisions courtes par base^c (c chiffres, base^c < 2^47 : un seul passage sur les octets par
   appel, le calcul de la primitive découpé) jusqu'à ce que le reste soit assez court pour elle"
  printMagnitude: base [
    | c p n chunks qr s |
    (self isLarge not or: [self byteSize <= Integer printBytes]) ifTrue: [^self printString: base].
    c := 0. p := 1.
    [p * base < 140737488355328] whileTrue: [p := p * base. c := c + 1].
    chunks := OrderedCollection new.
    n := self.
    [n isLarge and: [n byteSize > Integer printBytes]] whileTrue: [
      qr := n quoRem: p.
      chunks add: (qr at: 2).
      n := qr at: 1].
    s := WriteStream on: (String new: chunks size + 2 * c).
    s nextPutAll: (n printString: base).
    chunks reverseDo: [:d | | t |
      t := d printString: base.
      c - t size timesRepeat: [s nextPut: $0].
      s nextPutAll: t].
    ^s contents
  ]
  "octets d'un grand entier que la prim 223 écrit d'un coup (lg-print-max de 51-largeint.lisp)"
  Integer class >> printBytes [ ^512 ]
  "caractères que la prim 225 lit d'un coup (lg-read-max)"
  Integer class >> readChars [ ^1200 ]
  "16rFF (base 10 : sans préfixe)"
  printString: base radix: withPrefix [
    | s |
    withPrefix ifFalse: [^self printString: base].
    s := self printString: base.
    ^self < 0
      ifTrue: ['-' , (base printString: 10) , 'r' , (s copyFrom: 2 to: s size)]
      ifFalse: [(base printString: 10) , 'r' , s]
  ]
  radix: base [ ^self printString: base radix: true ]
  printStringRadix: base [ ^self printString: base radix: true ]
  storeString: base [ ^self printString: base radix: base ~= 10 ]
  printOn: aStream base: base [ aStream nextPutAll: (self printString: base) ]
  printPaddedWith: aCharacter to: width [ ^self printString: 10 paddedWith: aCharacter to: width ]
  printString: base paddedWith: aCharacter to: width [
    | s pad |
    s := self printString: base.
    self < 0 ifTrue: [s := s copyFrom: 2 to: s size].
    pad := width - s size - (self < 0 ifTrue: [1] ifFalse: [0]).
    pad > 0 ifTrue: [s := (String new: pad withAll: aCharacter) , s].
    ^self < 0 ifTrue: ['-' , s] ifFalse: [s]
  ]
  printNl [ Transcript showCr: self printString ]
]

SmallInteger extend [
  "bornes des SmallIntegers (63 bits) ; un résultat au-delà est un grand entier : le repli d'une
   primitive passe à l'arithmétique générale d'Integer (super)"
  SmallInteger class >> maxVal [ ^4611686018427387903 ]
  SmallInteger class >> minVal [ ^-4611686018427387904 ]
  + other [ <primitive: #smallIntegerAdd> <sealed> ^super + other ]
  - other [ <primitive: #smallIntegerSub> <sealed> ^super - other ]
  * other [ <primitive: #smallIntegerMul> <sealed> ^super * other ]
  // other [ <primitive: #smallIntegerFloorDiv> ^super // other ]
  \\ other [ <primitive: #smallIntegerRem> ^super \\ other ]
  < other [ <primitive: #smallIntegerLt> <sealed> ^super < other ]
  > other [ <primitive: #smallIntegerGt> <sealed> ^super > other ]
  <= other [ <primitive: #smallIntegerLe> <sealed> ^super <= other ]
  >= other [ <primitive: #smallIntegerGe> <sealed> ^super >= other ]
  = other [ <primitive: #smallIntegerEq> <sealed> ^super = other ]
  ~= other [ <primitive: #smallIntegerNe> <sealed> ^(self = other) not ]
  bitAnd: other [ <primitive: #smallIntegerBitAnd> ^super bitAnd: other ]
  bitOr: other [ <primitive: #smallIntegerBitOr> ^super bitOr: other ]
  bitXor: other [ <primitive: #smallIntegerBitXor> ^super bitXor: other ]
  bitShift: other [ <primitive: #smallIntegerBitShift> ^super bitShift: other ]
  quo: other [ <primitive: #smallIntegerQuo> ^super quo: other ]
]

"Grands entiers (plan des nombres, étape 5) : objets d'octets créés par le runtime (magnitude
 petit-boutiste, st/51-largeint.lisp), toujours hors des SmallIntegers ; LargeNegativeInteger hérite
 de LargePositiveInteger. L'arithmétique est celle d'Integer."
LargePositiveInteger extend [
  negative [ ^false ]
  sign [ ^1 ]
  isLarge [ ^true ]
  digitLength [ ^self basicSize ]
  digitAt: i [ i > self basicSize ifTrue: [^0]. ^self basicAt: i ]
  "magnitude : octets, découpe et décalage par copies d'octets (Karatsuba, Integer>>primDigitMultiply:)"
  byteSize [ ^self basicSize ]
  lowBytes: m [
    | r |
    m >= self basicSize ifTrue: [^self abs].
    m <= 0 ifTrue: [^0].
    r := LargePositiveInteger basicNew: m.
    r primBytesFrom: 1 to: m with: self startingAt: 1.
    ^r primDigitAdd: 0 negative: false
  ]
  highBytes: m [
    | n r |
    n := self basicSize - m.
    n <= 0 ifTrue: [^0].
    m <= 0 ifTrue: [^self abs].
    r := LargePositiveInteger basicNew: n.
    r primBytesFrom: 1 to: n with: self startingAt: m + 1.
    ^r primDigitAdd: 0 negative: false
  ]
  bytesFrom: start count: k [
    | n r |
    n := (self basicSize - start + 1) min: k.
    n <= 0 ifTrue: [^0].
    r := LargePositiveInteger basicNew: n.
    r primBytesFrom: 1 to: n with: self startingAt: start.
    ^r primDigitAdd: 0 negative: false
  ]
  shiftBytes: m [
    | r |
    m <= 0 ifTrue: [^self abs].
    r := LargePositiveInteger basicNew: self basicSize + m.
    r primBytesFrom: m + 1 to: m + self basicSize with: self startingAt: 1.
    ^r primDigitAdd: 0 negative: false
  ]
  "copie d'octets dans un grand entier neuf (pas encore une valeur : jamais gelé), prim 96"
  primBytesFrom: start to: stop with: src startingAt: srcStart [
    <primitive: #largePositiveIntegerBytesFromToWith>
    | j |
    j := srcStart.
    start to: stop do: [:i | self basicAt: i put: (src basicAt: j). j := j + 1]
  ]
  hash [ ^self \\ 1073741789 ]
  "inspecteur : la valeur écrite, pas les octets"
  inspectorFields [
    ^{'décimal' -> self printString. 'hexadécimal' -> (self printString: 16 radix: true).
      'octets' -> self digitLength. 'signe' -> self sign}
  ]
  "valeurs : jamais copiées"
  shallowCopy [ ^self ]
  copy [ ^self ]
  deepCopy [ ^self ]
]

LargeNegativeInteger extend [
  negative [ ^true ]
  sign [ ^-1 ]
]

"Flottants IEEE 754 64 bits (plan des nombres) : SmallFloat64 = valeur immédiate (la plupart des
 exposants), BoxedFloat64 = objet d'un mot brut (très grands, très petits, infinis, NaN) ; même
 protocole, défini dans Float. Créées par le runtime ; primitives 320-336 (st/50-float.lisp). Un
 argument SmallInteger est converti en flottant (généralité) ; une opération entre un entier et un
 flottant donne un flottant ; Integer>>/ rend une Fraction quand la division n'est pas exacte.
 + - * < > <= >= = ~= are sealed: SEND_ARITH runs them inline on a SmallFloat64 receiver (epic #654)."
Float extend [
  isFloat [ ^true ]
  + other [ <primitive: #floatAdd> <sealed> ^self retry: #+ coercing: other ]
  - other [ <primitive: #floatSub> <sealed> ^self retry: #- coercing: other ]
  * other [ <primitive: #floatMul> <sealed> ^self retry: #* coercing: other ]
  / other [ <primitive: #floatDiv> ^self retry: #/ coercing: other ]
  < other [ <primitive: #floatLt> <sealed> ^self retry: #< coercing: other ]
  > other [ <primitive: #floatGt> <sealed> ^self retry: #> coercing: other ]
  <= other [ <primitive: #floatLe> <sealed> ^self retry: #<= coercing: other ]
  >= other [ <primitive: #floatGe> <sealed> ^self retry: #>= coercing: other ]
  = other [ <primitive: #floatEq> <sealed> ^self retryEqualityCoercing: other ]
  ~= other [ <primitive: #floatNe> <sealed> ^(self = other) not ]
  hash [ <primitive: #floatHash> ^self truncated hash ]
  generality [ ^30 ]
  coerce: aNumber [ ^aNumber asFloat ]
  "tronqué vers zéro ; hors des SmallIntegers (ou NaN, infini) : erreur"
  truncated [
    <primitive: #floatTruncated>
    self isNaN ifTrue: [^self error: 'cannot truncate NaN'].
    self isInfinite ifTrue: [^self error: 'cannot truncate an infinite float'].
    ^self truncatedLarge
  ]
  "au-delà des SmallIntegers : divisé par 2 (exact) jusqu'à passer sous 2^62, où le flottant est
   encore entier ; le résultat est ce SmallInteger décalé d'autant"
  truncatedLarge [
    | m e |
    m := self abs. e := 0.
    [m >= 4611686018427387904.0] whileTrue: [m := m / 2.0. e := e + 1].
    ^(self < 0 ifTrue: [m truncated negated] ifFalse: [m truncated]) bitShift: e
  ]
  asInteger [ ^self truncated ]
  asFloat [ ^self ]
  "inspecteur : écriture, genre (immédiat ou objet), partie entière exacte"
  inspectorFields [
    | r |
    r := OrderedCollection new.
    r add: 'écriture' -> self printString.
    r add: 'immédiat' -> (self class == SmallFloat64).
    self isFinite ifTrue: [r add: 'tronqué' -> self truncated. r add: 'partie fractionnaire' -> self fractionPart].
    ^r asArray
  ]
  rounded [ ^(self primMath: 12) truncated ]
  floor [ ^(self primMath: 10) truncated ]
  ceiling [ ^(self primMath: 11) truncated ]
  fractionPart [ ^self - (self primMath: 13) ]
  integerPart [ ^self primMath: 13 ]
  // other [ ^(self / other) floor ]
  \\ other [ ^self - (((self / other) primMath: 10) * other) ]
  rem: other [ ^self primBin: 2 with: other ]
  quo: other [ ^(self / other) truncated ]
  raisedTo: other [ ^self primBin: 0 with: other ]
  arcTan: other [ ^self primBin: 1 with: other ]
  sqrt [ ^self primMath: 0 ]
  sin [ ^self primMath: 1 ]
  cos [ ^self primMath: 2 ]
  tan [ ^self primMath: 3 ]
  arcSin [ ^self primMath: 4 ]
  arcCos [ ^self primMath: 5 ]
  arcTan [ ^self primMath: 6 ]
  exp [ ^self primMath: 7 ]
  ln [ ^self primMath: 8 ]
  log [ ^self primMath: 9 ]
  log: base [ ^self ln / base asFloat ln ]
  negated [ ^self * -1 ]
  abs [ ^self < 0 ifTrue: [self negated] ifFalse: [self] ]
  isNaN [ ^self ~= self ]
  isInfinite [ ^self isNaN not and: [(self - self) isNaN] ]
  isFinite [ ^(self - self) = 0 ]
  "fonctions d'une variable (k : 0 sqrt 1 sin 2 cos 3 tan 4 asin 5 acos 6 atan 7 exp 8 ln 9 log10
   10 floor 11 ceil 12 round 13 trunc) et de deux (0 pow 1 atan2 2 reste)"
  primMath: k [ <primitive: #floatMath> ^self error: 'invalid float function' ]
  primBin: k with: other [
    <primitive: #floatBinWith>
    (other isKindOf: Number) ifTrue: [^self primBin: k with: other asFloat].
    ^self error: 'argument is not a number'
  ]
  "écriture la plus courte qui se relit à l'identique : 0.1, 1.0e16, -0.0, inf, NaN"
  primPrintString [ <primitive: #floatPrintString> ^'a Float' ]
  printOn: aStream [ aStream nextPutAll: self primPrintString ]
  printString [ ^self primPrintString ]
  displayString [ ^self primPrintString ]
  storeString [ ^self primPrintString ]
  Float class >> readFrom: aString [ <primitive: #floatReadFrom> ^nil ]
  Float class >> fromString: aString [ ^self readFrom: aString ]
  Float class >> pi [ ^self readFrom: '3.141592653589793' ]
  Float class >> e [ ^self readFrom: '2.718281828459045' ]
  Float class >> infinity [ ^self readFrom: 'inf' ]
  Float class >> negativeInfinity [ ^self readFrom: '-inf' ]
  Float class >> nan [ ^self readFrom: 'NaN' ]
]

Number extend [
  asFloat [ ^self error: 'cannot convert to a float' ]
  sqrt [ ^self asFloat sqrt ]
  ln [ ^self asFloat ln ]
  exp [ ^self asFloat exp ]
]

Integer extend [
  "grand entier : par son écriture décimale (40 chiffres significatifs au plus : erreur d'arrondi
   possible d'une unité du dernier rang pour un cas à mi-chemin) ; au-delà des doubles : infini"
  asFloat [
    <primitive: #integerAsFloat>
    | s e f |
    s := self abs printString.
    e := s size - 40 max: 0.
    f := (Float readFrom: (s copyFrom: 1 to: s size - e) , 'e' , e printString) ifNil: [^self error: 'cannot convert to a float'].
    ^self negative ifTrue: [f negated] ifFalse: [f]
  ]
]
SmallFloat64 extend [ ]
BoxedFloat64 extend [ ]

"Généralité (plan des nombres) : une opération entre deux nombres de genres différents est refaite
 dans le plus général des deux (Integer 10 < Fraction 20 < Float 30) ; coerce: convertit un nombre
 moins général. Appelée par le code de repli des primitives."
Number extend [
  generality [ ^self subclassResponsibility ]
  coerce: aNumber [ ^self subclassResponsibility ]
  retry: aSelector coercing: other [
    | g |
    (other isKindOf: Number) ifFalse: [^self error: 'argument is not a number'].
    g := other generality.
    self generality > g ifTrue: [^self perform: aSelector with: (self coerce: other)].
    self generality < g ifTrue: [^(other coerce: self) perform: aSelector with: other].
    ^self arithError: other
  ]
  "= avec un nombre d'un autre genre (faux pour ce qui n'est pas un nombre)"
  retryEqualityCoercing: other [
    | g |
    (other isKindOf: Number) ifFalse: [^false].
    g := other generality.
    self generality > g ifTrue: [^self = (self coerce: other)].
    self generality < g ifTrue: [^(other coerce: self) = other].
    ^false
  ]
  arithError: other [
    (other isKindOf: Number) ifFalse: [^self error: 'argument is not a number'].
    ^self error: 'arithmetic overflow'
  ]
  numerator [ ^self ]
  denominator [ ^1 ]
  reciprocal [ ^1 / self ]
]

"Fraction : numérateur et dénominateur entiers, toujours réduite (pgcd 1, dénominateur > 1) ; un
 résultat entier redevient un Integer. Integer>>/ en rend une quand la division n'est pas exacte :
 7 / 2 = (7/2), 6 / 3 = 2."
Number subclass: Fraction [
  | numerator denominator |
  Fraction class >> numerator: n denominator: d [
    | g a b |
    d = 0 ifTrue: [^ZeroDivide new signal: 'division by zero'].
    a := n. b := d.
    b < 0 ifTrue: [a := a negated. b := b negated].
    g := a gcd: b.
    g > 1 ifTrue: [a := a // g. b := b // g].
    b = 1 ifTrue: [^a].
    ^self basicNew setNumerator: a denominator: b
  ]
  "sans réduction : seulement pour une conversion (coerce:), jamais rendue à l'utilisateur"
  Fraction class >> raw: n [ ^self basicNew setNumerator: n denominator: 1 ]
  setNumerator: n denominator: d [ numerator := n. denominator := d ]
  numerator [ ^numerator ]
  denominator [ ^denominator ]
  isFraction [ ^true ]
  generality [ ^20 ]
  coerce: aNumber [ ^Fraction raw: aNumber ]
  + other [
    other isFraction ifFalse: [^self retry: #+ coercing: other].
    ^Fraction numerator: numerator * other denominator + (other numerator * denominator)
      denominator: denominator * other denominator
  ]
  - other [
    other isFraction ifFalse: [^self retry: #- coercing: other].
    ^Fraction numerator: numerator * other denominator - (other numerator * denominator)
      denominator: denominator * other denominator
  ]
  * other [
    other isFraction ifFalse: [^self retry: #* coercing: other].
    ^Fraction numerator: numerator * other numerator denominator: denominator * other denominator
  ]
  / other [
    other isFraction ifFalse: [^self retry: #/ coercing: other].
    ^Fraction numerator: numerator * other denominator denominator: denominator * other numerator
  ]
  < other [
    other isFraction ifFalse: [^self retry: #< coercing: other].
    ^numerator * other denominator < (other numerator * denominator)
  ]
  > other [ ^other isFraction ifTrue: [other < self] ifFalse: [self retry: #> coercing: other] ]
  <= other [ ^(self > other) not ]
  >= other [ ^(self < other) not ]
  = other [
    other isFraction ifFalse: [^self retryEqualityCoercing: other].
    ^numerator = other numerator and: [denominator = other denominator]
  ]
  ~= other [ ^(self = other) not ]
  hash [ ^(numerator hash bitXor: denominator hash) bitAnd: 1073741823 ]
  // other [ ^(self / other) floor ]
  \\ other [ ^self - ((self // other) * other) ]
  quo: other [ ^(self / other) truncated ]
  rem: other [ ^self - ((self quo: other) * other) ]
  negated [ ^Fraction numerator: numerator negated denominator: denominator ]
  reciprocal [ ^Fraction numerator: denominator denominator: numerator ]
  truncated [ ^numerator quo: denominator ]
  floor [ ^numerator // denominator ]
  ceiling [ ^(numerator + denominator - 1) // denominator ]
  "au plus proche, la moitié loin de zéro"
  rounded [ ^(self abs + (1 / 2)) floor * self sign ]
  asFloat [ ^numerator asFloat / denominator asFloat ]
  raisedTo: n [
    n isInteger ifFalse: [^self asFloat raisedTo: n].
    n < 0 ifTrue: [^(self raisedTo: n negated) reciprocal].
    ^Fraction numerator: (numerator raisedTo: n) denominator: (denominator raisedTo: n)
  ]
  printOn: aStream [
    aStream nextPut: $(; print: numerator; nextPut: $/; print: denominator; nextPut: $)
  ]
  displayString [ ^self printString ]
  storeString [ ^self printString ]
]

Character extend [
  Character class >> cr [ ^Character value: 13 ]
  Character class >> nl [ ^Character value: 10 ]
  Character class >> tab [ ^Character value: 9 ]
  Character class >> space [ ^Character value: 32 ]
  "caractères de contrôle (codes ASCII) ; lf = nl = newline, linefeed"
  Character class >> lf [ ^Character value: 10 ]
  Character class >> linefeed [ ^Character value: 10 ]
  Character class >> newline [ ^Character value: 10 ]
  Character class >> null [ ^Character value: 0 ]
  Character class >> bell [ ^Character value: 7 ]
  Character class >> backspace [ ^Character value: 8 ]
  Character class >> verticalTab [ ^Character value: 11 ]
  Character class >> newPage [ ^Character value: 12 ]
  Character class >> escape [ ^Character value: 27 ]
  Character class >> delete [ ^Character value: 127 ]
  value [ ^value ]
  asInteger [ ^value ]
  asCharacter [ ^self ]
  isCharacter [ ^true ]
  < other [ ^value < other value ]
  hash [ ^value ]
  isVowel [ ^'aeiouAEIOU' includes: self ]
  isDigit [ ^value >= 48 and: [value <= 57] ]
  isUppercase [ ^value >= 65 and: [value <= 90] ]
  isLowercase [ ^value >= 97 and: [value <= 122] ]
  isLetter [ ^self isUppercase or: [self isLowercase] ]
  isSeparator [ ^value = 32 or: [value = 10 or: [value = 9 or: [value = 13]]] ]
  asUppercase [ ^self isLowercase ifTrue: [Character value: value - 32] ifFalse: [self] ]
  asLowercase [ ^self isUppercase ifTrue: [Character value: value + 32] ifFalse: [self] ]
  "valeur d'un chiffre (0-9, A-Z, a-z), nil sinon"
  radixDigitValue [ self isDigit ifTrue: [^value - 48]. self isUppercase ifTrue: [^value - 55]. self isLowercase ifTrue: [^value - 87]. ^nil ]
  digitValue [ self isDigit ifTrue: [^value - 48]. self isLowercase ifTrue: [^value - 87]. ^value - 55 ]
  "un Character est un point de code ; ceux de 0 à 255 sont uniques, les autres sont comparés par
   leur valeur. Les tests isLetter, isUppercase, asUppercase… restent en ASCII (ils servent aussi
   aux octets rendus par String>>at:) ; les variantes isUnicode… / asUnicode… suivent la casse
   simple d'Unicode (latin, grec, cyrillique) et ses lettres (approximation par blocs)."
  = other [ <primitive: #characterEq> ^self == other or: [other isCharacter and: [value = other value]]]
  isAscii [ ^value < 128 ]
  "colonnes occupées à l'écran : 0 (marque combinante, largeur nulle), 1, ou 2 (caractère large)"
  displayWidth [ ^(self primUnicode: 6) ifNil: [1] ]
  primUnicode: k [ <primitive: #characterUnicode> ^nil ]
  isUnicodeLetter [ ^(self primUnicode: 3) ifNil: [self isLetter] ]
  isUnicodeUppercase [ ^(self primUnicode: 4) ifNil: [self isUppercase] ]
  isUnicodeLowercase [ ^(self primUnicode: 5) ifNil: [self isLowercase] ]
  asUnicodeUppercase [ ^(self primUnicode: 1) ifNil: [self asUppercase] ]
  asUnicodeLowercase [ ^(self primUnicode: 2) ifNil: [self asLowercase] ]
  "le caractère en UTF-8"
  asUtf8String [ ^String fromCodePoints: (Array with: value) ]
  printOn: aStream [ aStream nextPutAll: '$'; nextPutAll: self asUtf8String ]
  displayString [ ^self asUtf8String ]
  isNumber [ ^false ]
]

Character class extend [
  value: n [ <primitive: #characterValue> ^self error: 'bad character code' ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array BoxedFloat64 ByteArray Character Float Integer LargeNegativeInteger LargePositiveInteger
  Magnitude Number OrderedCollection SequenceableCollection SmallFloat64 SmallInteger String Transcript
  WriteStream ZeroDivide"
