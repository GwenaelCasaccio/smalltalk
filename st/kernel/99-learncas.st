"Apprendre (epic #753), step 1: computer algebra in Smalltalk (Cas).
 - CasParser reads what a learner types: integers, decimals with a comma or a point (1,5), single-letter
   variables, + - * / ^, the signs × · ÷ − ² ³ √, sqrt(…), parentheses, implicit products (2x, 2(x + 1),
   (x + 1)(x - 1), ab) and one = (an equation). Implicit products bind like *: 1/2x is (1/2)x.
   Input is untrusted: its length, nesting, number size and exponents are bounded, and every failure is
   a CasError.
 - The tree (CasExpr) keeps what was written, so the form of an answer can be checked (expanded,
   reduced, factored, simplified number) as well as its value.
 - Normal form: a quotient of two polynomials with rational coefficients (CasRational of CasPoly),
   using the kernel's fractions and large integers. Square roots of rational constants are atoms with
   √m² = m (m square-free), so 1/√2 and √2/2 are recognised as equal. Two expressions are equivalent
   when a.num × b.den - b.num × a.den is the zero polynomial (the domain of definition is ignored).
   Expansion is bounded (terms, degree): past the bounds, CasError.
 - Cas, the facade: parse:, normalize:, equivalent:to:, solve:for: (first-degree equations),
   evaluate:at: (exact evaluation of the tree, independent of the normal form: the tests' oracle),
   printString of the normal form (canonical: parses back to an equivalent expression), form tests."

Error subclass: CasError [ ]

"--- the tree of an expression, as written"
Object subclass: CasExpr [
  isLiteral [ ^false ]
  isVariable [ ^false ]
  isSum [ ^false ]
  isProduct [ ^false ]
  isNegation [ ^false ]
  isQuotient [ ^false ]
  isPower [ ^false ]
  isSqrt [ ^false ]
  isEquation [ ^false ]
  "no sum below this node (a sum may only be at the top of an expanded expression)"
  isSumFree [ ^self subclassResponsibility ]
  "written as one monomial: at most one number, each variable once (3x²y, -x/2, 2√3x)"
  isMonomialWritten [ ^false ]
  variablesInto: aSet [ ]
  printString [ | s | s := WriteStream on: String new. self printOn: s. ^s contents ]
  "precedence for printing: 1 sum, 2 product or quotient, 3 negation, 4 power, 5 atom"
  precedence [ ^5 ]
  print: anExpr on: aStream above: p [
    anExpr precedence < p
      ifTrue: [aStream nextPut: $(. anExpr printOn: aStream. aStream nextPut: $)]
      ifFalse: [anExpr printOn: aStream]
  ]
]

CasExpr subclass: CasNumber [
  | value |
  CasNumber class >> value: aNumber [ ^self new setValue: aNumber ]
  setValue: aNumber [ value := aNumber ]
  value [ ^value ]
  isLiteral [ ^true ]
  isSumFree [ ^true ]
  isMonomialWritten [ ^true ]
  normalizeIn: aCas [ ^CasRational constant: value ]
  evaluateIn: bindings [ ^value ]
  precedence [ ^value isFraction ifTrue: [2] ifFalse: [5] ]
  printOn: aStream [
    value isFraction
      ifTrue: [aStream print: value numerator; nextPut: $/; print: value denominator]
      ifFalse: [aStream print: value]
  ]
]

CasExpr subclass: CasVariable [
  | name |
  CasVariable class >> name: aString [ ^self new setName: aString ]
  setName: aString [ name := aString ]
  name [ ^name ]
  isVariable [ ^true ]
  isSumFree [ ^true ]
  isMonomialWritten [ ^true ]
  variablesInto: aSet [ aSet add: name ]
  normalizeIn: aCas [ ^CasRational poly: (CasPoly variable: name) ]
  evaluateIn: bindings [ ^bindings at: name ifAbsent: [CasError signal: 'cas: no value for ' , name] ]
  printOn: aStream [ aStream nextPutAll: name ]
]

CasExpr subclass: CasSum [
  | terms |
  CasSum class >> terms: anArray [ ^self new setTerms: anArray ]
  setTerms: anArray [ terms := anArray ]
  terms [ ^terms ]
  isSum [ ^true ]
  isSumFree [ ^false ]
  variablesInto: aSet [ terms do: [:t | t variablesInto: aSet] ]
  normalizeIn: aCas [ ^terms inject: (CasRational constant: 0) into: [:acc :t | aCas check: acc + (t normalizeIn: aCas)] ]
  evaluateIn: bindings [ ^terms inject: 0 into: [:acc :t | acc + (t evaluateIn: bindings)] ]
  precedence [ ^1 ]
  printOn: aStream [
    terms doWithIndex: [:t :i |
      (t isNegation and: [i > 1])
        ifTrue: [aStream nextPutAll: ' - '. self print: t arg on: aStream above: 2]
        ifFalse: [
          i > 1 ifTrue: [aStream nextPutAll: ' + '].
          self print: t on: aStream above: 2]]
  ]
]

CasExpr subclass: CasProduct [
  | factors |
  CasProduct class >> factors: anArray [ ^self new setFactors: anArray ]
  setFactors: anArray [ factors := anArray ]
  factors [ ^factors ]
  isProduct [ ^true ]
  isSumFree [ ^factors allSatisfy: [:f | f isSumFree] ]
  isMonomialWritten [
    | numbers names |
    numbers := 0. names := Set new.
    factors do: [:f | | v |
      f isLiteral ifTrue: [numbers := numbers + 1] ifFalse: [
        f isSqrt ifTrue: [f arg isLiteral ifFalse: [^false]] ifFalse: [
          v := f isPower ifTrue: [(f base isVariable and: [f exponent isLiteral]) ifFalse: [^false]. f base] ifFalse: [f].
          v isVariable ifFalse: [^false].
          (names includes: v name) ifTrue: [^false].
          names add: v name]]].
    ^numbers <= 1
  ]
  variablesInto: aSet [ factors do: [:f | f variablesInto: aSet] ]
  normalizeIn: aCas [ ^factors inject: (CasRational constant: 1) into: [:acc :f | aCas check: acc * (f normalizeIn: aCas)] ]
  evaluateIn: bindings [ ^factors inject: 1 into: [:acc :f | acc * (f evaluateIn: bindings)] ]
  precedence [ ^2 ]
  printOn: aStream [
    factors doWithIndex: [:f :i |
      i > 1 ifTrue: [aStream nextPutAll: ' × '].
      self print: f on: aStream above: 3]
  ]
]

CasExpr subclass: CasNegation [
  | arg |
  CasNegation class >> arg: anExpr [ ^self new setArg: anExpr ]
  setArg: anExpr [ arg := anExpr ]
  arg [ ^arg ]
  isNegation [ ^true ]
  isSumFree [ ^arg isSumFree ]
  isMonomialWritten [ ^arg isMonomialWritten ]
  variablesInto: aSet [ arg variablesInto: aSet ]
  normalizeIn: aCas [ ^(arg normalizeIn: aCas) negated ]
  evaluateIn: bindings [ ^(arg evaluateIn: bindings) negated ]
  precedence [ ^3 ]
  printOn: aStream [ aStream nextPut: $-. self print: arg on: aStream above: 3 ]
]

CasExpr subclass: CasQuotient [
  | num den |
  CasQuotient class >> num: a den: b [ ^self new setNum: a den: b ]
  setNum: a den: b [ num := a. den := b ]
  num [ ^num ]
  den [ ^den ]
  isQuotient [ ^true ]
  isSumFree [ ^num isSumFree and: [den isSumFree] ]
  isMonomialWritten [ ^num isMonomialWritten and: [den isLiteral] ]
  variablesInto: aSet [ num variablesInto: aSet. den variablesInto: aSet ]
  normalizeIn: aCas [
    | d |
    d := den normalizeIn: aCas.
    d isZero ifTrue: [^CasError signal: 'cas: division by zero'].
    ^aCas check: (num normalizeIn: aCas) * d reciprocal
  ]
  evaluateIn: bindings [
    | d |
    d := den evaluateIn: bindings.
    d = 0 ifTrue: [^CasError signal: 'cas: division by zero'].
    ^(num evaluateIn: bindings) / d
  ]
  precedence [ ^2 ]
  printOn: aStream [ self print: num on: aStream above: 2. aStream nextPut: $/. self print: den on: aStream above: 3 ]
]

CasExpr subclass: CasPower [
  | base exponent |
  CasPower class >> base: a exponent: b [ ^self new setBase: a exponent: b ]
  setBase: a exponent: b [ base := a. exponent := b ]
  base [ ^base ]
  exponent [ ^exponent ]
  isPower [ ^true ]
  isSumFree [ ^base isSumFree and: [exponent isSumFree] ]
  isMonomialWritten [ ^base isVariable and: [exponent isLiteral] ]
  variablesInto: aSet [ base variablesInto: aSet. exponent variablesInto: aSet ]
  exponentIn: aCas [
    | e |
    e := exponent normalizeIn: aCas.
    (e isConstant and: [e constantValue isInteger]) ifFalse: [^CasError signal: 'cas: the exponent must be an integer'].
    e := e constantValue.
    e abs > Cas maxExponent ifTrue: [^CasError signal: 'cas: exponent too large'].
    ^e
  ]
  normalizeIn: aCas [
    | e b |
    e := self exponentIn: aCas.
    b := base normalizeIn: aCas.
    (e < 0 and: [b isZero]) ifTrue: [^CasError signal: 'cas: division by zero'].
    ^b raisedTo: e in: aCas
  ]
  evaluateIn: bindings [
    | e b |
    e := exponent evaluateIn: bindings.
    e isInteger ifFalse: [^CasError signal: 'cas: the exponent must be an integer'].
    e abs > Cas maxExponent ifTrue: [^CasError signal: 'cas: exponent too large'].
    b := base evaluateIn: bindings.
    (e < 0 and: [b = 0]) ifTrue: [^CasError signal: 'cas: division by zero'].
    ^b raisedTo: e
  ]
  precedence [ ^4 ]
  printOn: aStream [ self print: base on: aStream above: 5. aStream nextPut: $^. self print: exponent on: aStream above: 5 ]
]

"square root of a rational constant"
CasExpr subclass: CasSqrt [
  | arg |
  CasSqrt class >> arg: anExpr [ ^self new setArg: anExpr ]
  setArg: anExpr [ arg := anExpr ]
  arg [ ^arg ]
  isSqrt [ ^true ]
  isSumFree [ ^arg isSumFree ]
  isMonomialWritten [ ^arg isLiteral ]
  variablesInto: aSet [ arg variablesInto: aSet ]
  radicandIn: aCas [
    | r |
    r := arg normalizeIn: aCas.
    r isConstant ifFalse: [^CasError signal: 'cas: square root of a variable expression'].
    r := r constantValue.
    r < 0 ifTrue: [^CasError signal: 'cas: square root of a negative number'].
    ^r
  ]
  normalizeIn: aCas [ ^CasRational poly: (CasPoly sqrt: (self radicandIn: aCas)) ]
  evaluateIn: bindings [
    | r s |
    r := arg evaluateIn: bindings.
    r < 0 ifTrue: [^CasError signal: 'cas: square root of a negative number'].
    s := Cas exactSqrt: r.
    s isNil ifTrue: [^CasError signal: 'cas: irrational value'].
    ^s
  ]
  printOn: aStream [ aStream nextPutAll: '√'. self print: arg on: aStream above: 5 ]
]

Object subclass: CasEquation [
  | left right |
  CasEquation class >> left: a right: b [ ^self new setLeft: a right: b ]
  setLeft: a right: b [ left := a. right := b ]
  left [ ^left ]
  right [ ^right ]
  isEquation [ ^true ]
  isLiteral [ ^false ]
  variablesInto: aSet [ left variablesInto: aSet. right variablesInto: aSet ]
  printString [ ^left printString , ' = ' , right printString ]
  printOn: aStream [ aStream nextPutAll: self printString ]
]

"--- polynomials with rational coefficients: monomial key -> {monomial. coefficient}; a monomial is
 an Array of name, exponent pairs sorted by name; a square-root atom is named '#m' (m square-free)"
Object subclass: CasPoly [
  | terms |
  CasPoly class >> new [ ^self basicNew setTerms: Dictionary new ]
  CasPoly class >> constant: aNumber [ ^self new addMono: #() coefficient: aNumber; yourself ]
  CasPoly class >> variable: aString [ ^self new addMono: {aString. 1} coefficient: 1; yourself ]
  "√r of a non-negative rational: k √m with m square-free"
  CasPoly class >> sqrt: r [
    | p q k m split |
    p := r isFraction ifTrue: [r numerator * r denominator] ifFalse: [r].
    q := r isFraction ifTrue: [r denominator] ifFalse: [1].
    p > Cas maxRadicand ifTrue: [^CasError signal: 'cas: square root too large'].
    split := Cas squareSplit: p.
    k := split first. m := split last.
    m = 1 ifTrue: [^self constant: k / q].
    ^self new addMono: {'#' , m printString. 1} coefficient: k / q; yourself
  ]
  setTerms: aDictionary [ terms := aDictionary ]
  terms [ ^terms ]
  size [ ^terms size ]
  keyOf: mono [
    | s |
    s := WriteStream on: String new.
    1 to: mono size by: 2 do: [:i | s nextPutAll: (mono at: i); nextPut: $^; print: (mono at: i + 1); nextPut: $*].
    ^s contents
  ]
  addMono: mono coefficient: c [
    | k old v |
    c = 0 ifTrue: [^self].
    k := self keyOf: mono.
    old := terms at: k ifAbsent: [nil].
    v := old isNil ifTrue: [c] ifFalse: [(old at: 2) + c].
    v = 0 ifTrue: [terms removeKey: k] ifFalse: [terms at: k put: {mono. v}]
  ]
  isZero [ ^terms isEmpty ]
  isConstant [ ^terms isEmpty or: [terms size = 1 and: [terms includesKey: '']] ]
  constantValue [ ^(terms at: '' ifAbsent: [nil]) ifNil: [0] ifNotNil: [:t | t at: 2] ]
  monomialsDo: aBlock [ terms do: [:t | aBlock value: (t at: 1) value: (t at: 2)] ]
  + other [
    | r |
    r := self copy.
    other monomialsDo: [:m :c | r addMono: m coefficient: c].
    ^r
  ]
  negated [ ^self scaled: -1 ]
  - other [ ^self + other negated ]
  scaled: aNumber [
    | r |
    r := CasPoly new.
    aNumber = 0 ifTrue: [^r].
    self monomialsDo: [:m :c | r addMono: m coefficient: c * aNumber].
    ^r
  ]
  copy [ | d | d := Dictionary new. terms keysAndValuesDo: [:k :v | d at: k put: v]. ^CasPoly basicNew setTerms: d ]
  * other [
    | r |
    self size * other size > (Cas maxTerms * 4) ifTrue: [^CasError signal: 'cas: expression too complex'].
    self totalDegree + other totalDegree > Cas maxDegree ifTrue: [^CasError signal: 'cas: degree too high'].
    r := CasPoly new.
    self monomialsDo: [:m1 :c1 |
      other monomialsDo: [:m2 :c2 | | prod |
        prod := self multiplyMono: m1 by: m2.
        r addMono: prod first coefficient: c1 * c2 * prod last]].
    ^r
  ]
  "{monomial. coefficient factor}: the square-root atoms are merged into one, √a √b = √(ab) = k √m"
  multiplyMono: a by: b [
    | out i j factor rad push split |
    out := OrderedCollection new. factor := 1. rad := 1.
    push := [:name :e | | n |
      name first = $#
        ifTrue: [
          n := (Integer readFrom: (name copyFrom: 2 to: name size) radix: 10) ifNil: [^CasError signal: 'cas: bad root'].
          factor := factor * (n raisedTo: e // 2).
          e odd ifTrue: [rad := rad * n]]
        ifFalse: [out add: name; add: e]].
    i := 1. j := 1.
    [i <= a size or: [j <= b size]] whileTrue: [
      (j > b size or: [i <= a size and: [(a at: i) < (b at: j)]])
        ifTrue: [push value: (a at: i) value: (a at: i + 1). i := i + 2]
        ifFalse: [
          (i > a size or: [(b at: j) < (a at: i)])
            ifTrue: [push value: (b at: j) value: (b at: j + 1). j := j + 2]
            ifFalse: [push value: (a at: i) value: (a at: i + 1) + (b at: j + 1). i := i + 2. j := j + 2]]].
    rad = 1 ifTrue: [^{out asArray. factor}].
    split := Cas squareSplit: rad.
    factor := factor * split first.
    split last = 1 ifTrue: [^{out asArray. factor}].
    ^{{'#' , split last printString. 1} , out asArray. factor}
  ]
  degreeOf: mono [ | d | d := 0. 2 to: mono size by: 2 do: [:i | (mono at: i - 1) first = $# ifFalse: [d := d + (mono at: i)]]. ^d ]
  totalDegree [ | d | d := 0. self monomialsDo: [:m :c | d := d max: (self degreeOf: m)]. ^d ]
  "degree in one variable"
  degreeIn: aName [
    | d |
    d := 0.
    self monomialsDo: [:m :c | 1 to: m size by: 2 do: [:i | (m at: i) = aName ifTrue: [d := d max: (m at: i + 1)]]].
    ^d
  ]
  "the polynomial that multiplies aName^k (aName removed from the monomials)"
  coefficientIn: aName power: k [
    | r |
    r := CasPoly new.
    self monomialsDo: [:m :c | | e rest |
      e := 0. rest := OrderedCollection new.
      1 to: m size by: 2 do: [:i | (m at: i) = aName ifTrue: [e := m at: i + 1] ifFalse: [rest add: (m at: i); add: (m at: i + 1)]].
      e = k ifTrue: [r addMono: rest asArray coefficient: c]].
    ^r
  ]
  variables [
    | s |
    s := Set new.
    self monomialsDo: [:m :c | 1 to: m size by: 2 do: [:i | (m at: i) first = $# ifFalse: [s add: (m at: i)]]].
    ^s
  ]
  = other [ ^(other isKindOf: CasPoly) and: [(self - other) isZero] ]
  hash [ ^terms size ]
  "monomials in canonical order: higher degree first, then the earlier variable with the higher
   exponent (a^2 + 2ab + b^2), square roots last"
  sortedMonomials [
    | all |
    all := terms keys asArray collect: [:k | terms at: k].
    ^all sort: [:p :q | self mono: (p at: 1) before: (q at: 1)]
  ]
  mono: a before: b [
    | da db va vb n |
    da := self degreeOf: a. db := self degreeOf: b.
    da = db ifFalse: [^da > db].
    va := self variablePart: a. vb := self variablePart: b.
    n := va size min: vb size.
    1 to: n by: 2 do: [:i |
      (va at: i) = (vb at: i)
        ifTrue: [(va at: i + 1) = (vb at: i + 1) ifFalse: [^(va at: i + 1) > (vb at: i + 1)]]
        ifFalse: [^(va at: i) < (vb at: i)]].
    va size = vb size ifFalse: [^va size > vb size].
    ^a size <= b size
  ]
  variablePart: mono [
    | r |
    r := OrderedCollection new.
    1 to: mono size by: 2 do: [:i | (mono at: i) first = $# ifFalse: [r add: (mono at: i); add: (mono at: i + 1)]].
    ^r asArray
  ]
  printMono: mono on: aStream [
    1 to: mono size by: 2 do: [:i | | name e |
      name := mono at: i. e := mono at: i + 1.
      name first = $#
        ifTrue: [aStream nextPutAll: '√'; nextPutAll: (name copyFrom: 2 to: name size)]
        ifFalse: [
          aStream nextPutAll: name.
          e = 2 ifTrue: [aStream nextPutAll: '²'] ifFalse: [
            e = 3 ifTrue: [aStream nextPutAll: '³'] ifFalse: [e = 1 ifFalse: [aStream nextPut: $^; print: e]]]]]
  ]
  "canonical text: parses back to this polynomial (3x² - x/2 + 1, x^4, 2√3x)"
  printOn: aStream [
    | first |
    terms isEmpty ifTrue: [^aStream nextPut: $0].
    first := true.
    self sortedMonomials do: [:t | | m c a num den |
      m := t at: 1. c := t at: 2.
      first
        ifTrue: [c < 0 ifTrue: [aStream nextPut: $-]]
        ifFalse: [aStream nextPutAll: (c < 0 ifTrue: [' - '] ifFalse: [' + '])].
      first := false.
      a := c abs.
      num := a isFraction ifTrue: [a numerator] ifFalse: [a].
      den := a isFraction ifTrue: [a denominator] ifFalse: [1].
      (m isEmpty or: [num ~= 1]) ifTrue: [aStream print: num].
      self printMono: m on: aStream.
      den = 1 ifFalse: [aStream nextPut: $/; print: den]]
  ]
  printString [ | s | s := WriteStream on: String new. self printOn: s. ^s contents ]
]

"a quotient of polynomials"
Object subclass: CasRational [
  | num den |
  CasRational class >> num: a den: b [ ^self new setNum: a den: b ]
  CasRational class >> poly: aPoly [ ^self num: aPoly den: (CasPoly constant: 1) ]
  CasRational class >> constant: aNumber [ ^self poly: (CasPoly constant: aNumber) ]
  setNum: a den: b [
    | conj |
    num := a. den := b.
    "a + b√m below: times its conjugate a - b√m"
    (den isConstant not and: [den variables isEmpty and: [den size <= 2]]) ifTrue: [
      conj := CasPoly new.
      den monomialsDo: [:m :c | conj addMono: m coefficient: (m isEmpty ifTrue: [c] ifFalse: [c negated])].
      num := num * conj. den := den * conj].
    (den isConstant and: [den constantValue ~= 1]) ifTrue: [
      num := num scaled: 1 / den constantValue. den := CasPoly constant: 1]
  ]
  num [ ^num ]
  den [ ^den ]
  isZero [ ^num isZero ]
  isPolynomial [ ^den isConstant ]
  isConstant [ ^num isConstant and: [den isConstant] ]
  constantValue [ ^num constantValue / den constantValue ]
  + other [
    den = other den ifTrue: [^CasRational num: num + other num den: den].
    ^CasRational num: num * other den + (other num * den) den: den * other den
  ]
  negated [ ^CasRational num: num negated den: den ]
  * other [ ^CasRational num: num * other num den: den * other den ]
  reciprocal [ num isZero ifTrue: [^CasError signal: 'cas: division by zero']. ^CasRational num: den den: num ]
  raisedTo: n in: aCas [
    | r b k |
    n < 0 ifTrue: [^(self raisedTo: n negated in: aCas) reciprocal].
    r := CasRational constant: 1. b := self. k := n.
    [k > 0] whileTrue: [
      k odd ifTrue: [r := aCas check: r * b].
      k := k // 2.
      k > 0 ifTrue: [b := aCas check: b * b]].
    ^r
  ]
  equivalentTo: other [ ^(num * other den - (other num * den)) isZero ]
  size [ ^num size + den size ]
  totalDegree [ ^num totalDegree max: den totalDegree ]
  printOn: aStream [
    den isConstant ifTrue: [^num printOn: aStream].
    aStream nextPut: $(; print: num; nextPutAll: ')/('; print: den; nextPut: $)
  ]
  printString [ | s | s := WriteStream on: String new. self printOn: s. ^s contents ]
]

"--- reading what a learner types"
Object subclass: CasParser [
  | tokens pos depth |
  CasParser class >> parse: aString [ ^self new parse: aString ]
  parse: aString [
    | e |
    aString isString ifFalse: [^CasError signal: 'cas: not a text'].
    aString size > Cas maxInput ifTrue: [^CasError signal: 'cas: input too long'].
    tokens := self tokenize: aString.
    tokens isEmpty ifTrue: [^CasError signal: 'cas: empty input'].
    pos := 1. depth := 0.
    e := self expression.
    (self peekIs: #eq) ifTrue: [
      self next.
      e := CasEquation left: e right: self expression].
    pos <= tokens size ifTrue: [^CasError signal: 'cas: unexpected ' , (self describe: self peek)].
    ^e
  ]
  "--- tokens: {#num. value} {#id. name} {#op. char} {#lp} {#rp} {#eq} {#sqrt}"
  tokenize: aString [
    | cps out i n |
    cps := aString codePoints.
    cps isNil ifTrue: [^CasError signal: 'cas: bad text'].
    out := OrderedCollection new.
    i := 1. n := cps size.
    [i <= n] whileTrue: [| c |
      c := cps at: i.
      (c = 32 or: [c = 9 or: [c = 160 or: [c = 8201 or: [c = 8239]]]]) ifTrue: [i := i + 1] ifFalse: [
      (c between: 48 and: 57) ifTrue: [i := self number: cps at: i into: out] ifFalse: [
      ((c between: 97 and: 122) or: [c between: 65 and: 90]) ifTrue: [i := self word: cps at: i into: out] ifFalse: [
        (self symbolToken: c) ifNil: [^CasError signal: 'cas: unexpected character']
          ifNotNil: [:toks | out addAll: toks].
        i := i + 1]]]].
    ^out asArray
  ]
  symbolToken: c [
    c = 43 ifTrue: [^{{#op. $+}}].
    (c = 45 or: [c = 8722 or: [c = 8211]]) ifTrue: [^{{#op. $-}}].
    (c = 42 or: [c = 215 or: [c = 183 or: [c = 8901]]]) ifTrue: [^{{#op. $*}}].
    (c = 47 or: [c = 247 or: [c = 58]]) ifTrue: [^{{#op. $/}}].
    c = 94 ifTrue: [^{{#op. $^}}].
    c = 178 ifTrue: [^{{#op. $^}. {#num. 2}}].
    c = 179 ifTrue: [^{{#op. $^}. {#num. 3}}].
    (c = 40 or: [c = 91]) ifTrue: [^{{#lp}}].
    (c = 41 or: [c = 93]) ifTrue: [^{{#rp}}].
    c = 61 ifTrue: [^{{#eq}}].
    c = 8730 ifTrue: [^{{#sqrt}}].
    ^nil
  ]
  number: cps at: start into: out [
    | i n v digits fracDigits |
    i := start. n := cps size. v := 0. digits := 0. fracDigits := 0.
    [i <= n and: [(cps at: i) between: 48 and: 57]] whileTrue: [v := v * 10 + ((cps at: i) - 48). digits := digits + 1. i := i + 1].
    (i < n and: [((cps at: i) = 44 or: [(cps at: i) = 46]) and: [(cps at: i + 1) between: 48 and: 57]]) ifTrue: [
      i := i + 1.
      [i <= n and: [(cps at: i) between: 48 and: 57]] whileTrue: [
        v := v * 10 + ((cps at: i) - 48). digits := digits + 1. fracDigits := fracDigits + 1. i := i + 1]].
    digits > Cas maxDigits ifTrue: [^CasError signal: 'cas: number too long'].
    out add: {#num. v / (10 raisedTo: fracDigits)}.
    ^i
  ]
  "letters: sqrt, or single-letter variables (ab is a × b)"
  word: cps at: start into: out [
    | i n w |
    i := start. n := cps size.
    [i <= n and: [((cps at: i) between: 97 and: 122) or: [(cps at: i) between: 65 and: 90]]] whileTrue: [i := i + 1].
    w := String fromCodePoints: (cps copyFrom: start to: i - 1).
    ((w copyFrom: 1 to: (w size min: 4)) asLowercase = 'sqrt' and: [w size >= 4])
      ifTrue: [
        out add: {#sqrt}.
        w := w copyFrom: 5 to: w size].
    w do: [:ch | out add: {#id. String with: ch}].
    ^i
  ]
  peek [ ^pos <= tokens size ifTrue: [tokens at: pos] ifFalse: [nil] ]
  peekIs: aSymbol [ ^self peek notNil and: [self peek first == aSymbol] ]
  peekOp: aChar [ ^(self peekIs: #op) and: [(self peek at: 2) = aChar] ]
  next [ | t | t := self peek. pos := pos + 1. ^t ]
  describe: aToken [
    aToken isNil ifTrue: [^'end'].
    aToken first == #op ifTrue: [^String with: (aToken at: 2)].
    aToken first == #num ifTrue: [^'number'].
    aToken first == #id ifTrue: [^aToken at: 2].
    ^aToken first asString
  ]
  enter [ depth := depth + 1. depth > Cas maxDepth ifTrue: [^CasError signal: 'cas: expression too deep'] ]
  leave [ depth := depth - 1 ]
  "expression := [+|-] term {(+|-) term}"
  expression [
    | terms t |
    terms := OrderedCollection new.
    self enter.
    (self peekOp: $-)
      ifTrue: [self next. terms add: (CasNegation arg: self term)]
      ifFalse: [(self peekOp: $+) ifTrue: [self next]. terms add: self term].
    [(self peekOp: $+) or: [self peekOp: $-]] whileTrue: [
      (self next at: 2) = $-
        ifTrue: [t := CasNegation arg: self term]
        ifFalse: [t := self term].
      terms add: t].
    self leave.
    ^terms size = 1 ifTrue: [terms first] ifFalse: [CasSum terms: terms asArray]
  ]
  startsPrimary [ ^(self peekIs: #id) or: [(self peekIs: #lp) or: [(self peekIs: #sqrt) or: [self peekIs: #num]]] ]
  "term := unary {(* | / | implicit) unary}; an implicit product never starts with a number"
  term [
    | cur factors |
    factors := OrderedCollection with: self unary.
    cur := nil.
    [(self peekOp: $*) or: [(self peekOp: $/) or: [self startsPrimary and: [(self peekIs: #num) not]]]] whileTrue: [
      (self peekOp: $/)
        ifTrue: [
          self next.
          cur := CasQuotient num: (cur ifNil: [self productOf: factors]) den: self unary.
          factors := OrderedCollection new]
        ifFalse: [
          (self peekOp: $*) ifTrue: [self next].
          cur isNil
            ifTrue: [factors add: self unary]
            ifFalse: [factors := OrderedCollection with: cur with: self unary. cur := nil]]].
    (self peekIs: #num) ifTrue: [^CasError signal: 'cas: a number after a factor needs an operator'].
    ^cur ifNil: [self productOf: factors]
  ]
  productOf: factors [ ^factors size = 1 ifTrue: [factors first] ifFalse: [CasProduct factors: factors asArray] ]
  unary [
    | e |
    (self peekOp: $-) ifTrue: [self next. self enter. e := CasNegation arg: self unary. self leave. ^e].
    (self peekOp: $+) ifTrue: [self next. self enter. e := self unary. self leave. ^e].
    ^self power
  ]
  "power := primary [^ signed-power]"
  power [
    | b e |
    b := self primary.
    (self peekOp: $^) ifFalse: [^b].
    self next.
    self enter.
    (self peekOp: $-)
      ifTrue: [self next. e := CasNegation arg: self power]
      ifFalse: [(self peekOp: $+) ifTrue: [self next]. e := self power].
    self leave.
    ^CasPower base: b exponent: e
  ]
  primary [
    | t e |
    t := self next.
    t isNil ifTrue: [^CasError signal: 'cas: unexpected end'].
    t first == #num ifTrue: [^CasNumber value: (t at: 2)].
    t first == #id ifTrue: [^CasVariable name: (t at: 2)].
    t first == #lp ifTrue: [
      self enter.
      e := self expression.
      (self peekIs: #rp) ifFalse: [^CasError signal: 'cas: missing )'].
      self next. self leave.
      ^e].
    t first == #sqrt ifTrue: [self enter. e := CasSqrt arg: self primary. self leave. ^e].
    ^CasError signal: 'cas: unexpected ' , (self describe: t)
  ]
]

"--- the facade"
Object subclass: Cas [
  Cas class >> maxInput [ ^400 ]
  Cas class >> maxDepth [ ^40 ]
  Cas class >> maxDigits [ ^30 ]
  Cas class >> maxExponent [ ^64 ]
  Cas class >> maxTerms [ ^2000 ]
  Cas class >> maxDegree [ ^128 ]
  Cas class >> maxRadicand [ ^100000000 ]
  "runs aBlock; any failure is a CasError (large integers past their bound, division by zero…)"
  Cas class >> guard: aBlock [
    ^aBlock on: Error do: [:e |
      (e isKindOf: CasError) ifTrue: [e pass].
      CasError signal: 'cas: cannot compute (' , e class name , ')']
  ]
  Cas class >> parse: aString [ ^self guard: [CasParser parse: aString] ]
  Cas class >> expr: aStringOrExpr [ ^aStringOrExpr isString ifTrue: [self parse: aStringOrExpr] ifFalse: [aStringOrExpr] ]
  Cas class >> normalize: aStringOrExpr [
    | e |
    e := self expr: aStringOrExpr.
    e isEquation ifTrue: [^CasError signal: 'cas: an equation is not an expression'].
    ^self guard: [e normalizeIn: self new]
  ]
  "the canonical text of an expression"
  Cas class >> canonical: aStringOrExpr [ ^(self normalize: aStringOrExpr) printString ]
  Cas class >> equivalent: a to: b [
    | ea eb |
    ea := self expr: a. eb := self expr: b.
    (ea isEquation or: [eb isEquation]) ifTrue: [^self equation: ea equivalentTo: eb].
    ^self guard: [(self normalize: ea) equivalentTo: (self normalize: eb)]
  ]
  "two equations in one unknown with the same solutions (first degree)"
  Cas class >> equation: a equivalentTo: b [
    | sa sb |
    (a isEquation and: [b isEquation]) ifFalse: [^false].
    sa := self solve: a. sb := self solve: b.
    ^sa = sb
  ]
  "the unknown of an equation: its only variable (CasError otherwise)"
  Cas class >> unknownOf: anEquation [
    | vars |
    vars := Set new.
    anEquation variablesInto: vars.
    vars size = 1 ifFalse: [^CasError signal: 'cas: the equation must have one unknown'].
    ^vars anyOne
  ]
  Cas class >> solve: anEquation [ | e | e := self expr: anEquation. ^self solve: e for: (self unknownOf: e) ]
  "solutions of a first-degree equation: a number, #none or #all"
  Cas class >> solve: anEquation for: aName [
    | e r p a b |
    e := self expr: anEquation.
    e isEquation ifFalse: [^CasError signal: 'cas: not an equation'].
    r := self guard: [(e left normalizeIn: self new) + (e right normalizeIn: self new) negated].
    p := r num.
    (p variables allSatisfy: [:v | v = aName]) ifFalse: [^CasError signal: 'cas: more than one unknown'].
    (p degreeIn: aName) > 1 ifTrue: [^CasError signal: 'cas: not a first-degree equation'].
    (r den variables includes: aName) ifTrue: [^CasError signal: 'cas: not a first-degree equation'].
    a := (p coefficientIn: aName power: 1).
    b := (p coefficientIn: aName power: 0).
    (a isConstant and: [b isConstant]) ifFalse: [^CasError signal: 'cas: irrational coefficients'].
    a := a constantValue. b := b constantValue.
    a = 0 ifTrue: [^b = 0 ifTrue: [#all] ifFalse: [#none]].
    ^b negated / a
  ]
  "exact value of the tree for variable values (a Dictionary name -> rational)"
  Cas class >> evaluate: aStringOrExpr at: bindings [
    | e |
    e := self expr: aStringOrExpr.
    e isEquation ifTrue: [^CasError signal: 'cas: an equation is not an expression'].
    ^self guard: [e evaluateIn: bindings]
  ]
  "--- forms of a written answer"
  Cas class >> isExpanded: aStringOrExpr [
    | e |
    e := self expr: aStringOrExpr.
    e isEquation ifTrue: [^false].
    ^e isSum ifTrue: [e terms allSatisfy: [:t | t isSumFree]] ifFalse: [e isSumFree]
  ]
  "expanded, each term one monomial, no two terms alike, no zero term"
  Cas class >> isReduced: aStringOrExpr [
    | e terms seen |
    e := self expr: aStringOrExpr.
    (self isExpanded: e) ifFalse: [^false].
    terms := e isSum ifTrue: [e terms] ifFalse: [{e}].
    seen := Set new.
    terms do: [:t | | p k |
      t isMonomialWritten ifFalse: [^false].
      p := (self normalize: t) num.
      p size = 1 ifFalse: [^false].
      k := p terms keys anyOne.
      (seen includes: k) ifTrue: [^false].
      seen add: k].
    ^true
  ]
  "a product (or the power of a sum) with a factor that is a non-constant sum"
  Cas class >> isFactored: aStringOrExpr [
    | e nonTrivial hasSum |
    e := self expr: aStringOrExpr.
    e isEquation ifTrue: [^false].
    [e isNegation] whileTrue: [e := e arg].
    e isPower ifTrue: [^e base isSum and: [(self normalize: e base) isConstant not]].
    e isProduct ifFalse: [^false].
    nonTrivial := e factors reject: [:f | f isLiteral and: [f value abs = 1]].
    hasSum := e factors anySatisfy: [:f | | b |
      b := f isPower ifTrue: [f base] ifFalse: [f].
      b isSum and: [(self normalize: b) isConstant not]].
    ^hasSum and: [nonTrivial size >= 2]
  ]
  "a number written in its simplest form: an integer, a decimal or an irreducible fraction"
  Cas class >> isSimplifiedNumber: aStringOrExpr [
    | e n d |
    e := self expr: aStringOrExpr.
    e isEquation ifTrue: [^false].
    e isNegation ifTrue: [e := e arg].
    e isLiteral ifTrue: [^true].
    e isQuotient ifFalse: [^false].
    n := e num. d := e den.
    n isNegation ifTrue: [n := n arg].
    (n isLiteral and: [d isLiteral and: [n value isInteger and: [d value isInteger]]]) ifFalse: [^false].
    ^d value > 1 and: [(n value gcd: d value) = 1]
  ]
  "--- integers"
  "{k. m} with n = k² m and m square-free"
  Cas class >> squareSplit: n [
    | k m p |
    k := 1. m := n. p := 2.
    n = 0 ifTrue: [^{0. 1}].
    [p * p <= m] whileTrue: [
      [m \\ (p * p) = 0] whileTrue: [m := m // (p * p). k := k * p].
      p := p = 2 ifTrue: [3] ifFalse: [p + 2]].
    ^{k. m}
  ]
  Cas class >> isqrt: n [
    | x y |
    n < 2 ifTrue: [^n].
    x := n. y := (x + 1) // 2.
    [y < x] whileTrue: [x := y. y := (x + (n // x)) // 2].
    ^x
  ]
  "the exact square root of a non-negative rational, or nil"
  Cas class >> exactSqrt: r [
    | p q sp sq |
    p := r isFraction ifTrue: [r numerator] ifFalse: [r].
    q := r isFraction ifTrue: [r denominator] ifFalse: [1].
    sp := self isqrt: p. sq := self isqrt: q.
    (sp * sp = p and: [sq * sq = q]) ifFalse: [^nil].
    ^sp / sq
  ]
  "--- instance: bounds checked after each step of a normalization"
  check: aRational [
    aRational size > Cas maxTerms ifTrue: [^CasError signal: 'cas: expression too complex'].
    aRational totalDegree > Cas maxDegree ifTrue: [^CasError signal: 'cas: degree too high'].
    ^aRational
  ]
]

"requires: Array Dictionary Error Integer Object OrderedCollection Set String WriteStream"
