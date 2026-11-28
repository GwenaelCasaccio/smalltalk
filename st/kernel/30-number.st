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
    <primitive: 225>
    | n neg start d |
    (base between: 2 and: 36) ifFalse: [^nil].
    aString isEmpty ifTrue: [^nil].
    neg := (aString at: 1) = $-.
    start := neg ifTrue: [2] ifFalse: [1].
    start > aString size ifTrue: [^nil].
    n := 0.
    start to: aString size do: [:i |
      d := (aString at: i) radixDigitValue.
      (d isNil or: [d >= base]) ifTrue: [^nil].
      n := neg ifTrue: [n * base - d] ifFalse: [n * base + d]].
    ^n
  ]
  isInteger [ ^true ]
  arithError: other [
    (other isKindOf: Number) ifFalse: [^self error: 'argument is not a number'].
    ^self error: 'arithmetic overflow'
  ]
  divError: other [
    other = 0 ifTrue: [^self error: 'division by zero'].
    ^self arithError: other
  ]
  / other [ ^self // other ]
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
  raisedTo: n [
    | r |
    r := 1.
    n timesRepeat: [r := r * self].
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
    <primitive: 223>
    | n s digits |
    self = 0 ifTrue: [^'0'].
    n := self abs.
    s := WriteStream on: (String new: 8).
    digits := OrderedCollection new.
    [n > 0] whileTrue: [digits add: (n \\ base). n := n // base].
    self < 0 ifTrue: [s nextPut: $-].
    digits reverseDo: [:d | s nextPut: (Character value: (d < 10 ifTrue: [48 + d] ifFalse: [55 + d]))].
    ^s contents
  ]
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
  "bornes des SmallIntegers (63 bits) : toutes les opérations y restent, un résultat au-delà est une
   erreur de débordement (pas de grands entiers)"
  SmallInteger class >> maxVal [ ^4611686018427387903 ]
  SmallInteger class >> minVal [ ^-4611686018427387904 ]
  + other [ <primitive: 1> ^self arithError: other ]
  - other [ <primitive: 2> ^self arithError: other ]
  * other [ <primitive: 3> ^self arithError: other ]
  // other [ <primitive: 4> ^self divError: other ]
  \\ other [ <primitive: 5> ^self divError: other ]
  < other [ <primitive: 6> ^self arithError: other ]
  > other [ <primitive: 7> ^self arithError: other ]
  <= other [ <primitive: 8> ^self arithError: other ]
  >= other [ <primitive: 9> ^self arithError: other ]
  = other [ <primitive: 10> ^false ]
  ~= other [ <primitive: 11> ^true ]
  bitAnd: other [ <primitive: 12> ^self arithError: other ]
  bitOr: other [ <primitive: 13> ^self arithError: other ]
  bitXor: other [ <primitive: 14> ^self arithError: other ]
  bitShift: other [ <primitive: 15> ^self arithError: other ]
  quo: other [ <primitive: 16> ^self divError: other ]
]

"Flottants IEEE 754 64 bits (plan des nombres) : SmallFloat64 = valeur immédiate (la plupart des
 exposants), BoxedFloat64 = objet d'un mot brut (très grands, très petits, infinis, NaN). Créées par
 le runtime ; leur protocole vient avec les primitives des flottants."
Float extend [
  isFloat [ ^true ]
]
SmallFloat64 extend [ ]
BoxedFloat64 extend [ ]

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
  = other [ <primitive: 260> ^self == other or: [other isCharacter and: [value = other value]]]
  isAscii [ ^value < 128 ]
  "colonnes occupées à l'écran : 0 (marque combinante, largeur nulle), 1, ou 2 (caractère large)"
  displayWidth [ ^(self primUnicode: 6) ifNil: [1] ]
  primUnicode: k [ <primitive: 256> ^nil ]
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
  value: n [ <primitive: 60> ^self error: 'bad character code' ]
]
