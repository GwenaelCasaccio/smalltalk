"Apprendre (epic #753), step 9: chemistry.
 - PeriodicTable: the elements of periods 1 to 4 and the usual heavier ones (symbol, French name,
   molar mass as an exact decimal, period, group), and the table as a vector scene.
 - ChemFormula: a formula read with its groups, hydrates and charge (H2O, Ca(OH)2, CuSO4·5H2O,
   SO4^2-, Fe^3+), its composition, molar mass and Hill writing.
 - ChemEquation: a reaction read with its coefficients. balance solves the conservation of the
   elements and of the charge exactly (rational Gauss-Jordan elimination): the balance is the
   smallest positive integers of the one-dimensional null space; otherwise a LearnError says why.
   progressTable gives the table of progress (x max, limiting reagent, final amounts).
 - ChemCorpus: more than 200 reactions, each with its expected coefficients written independently of
   the solver (series of combustions, oxides, metals with an acid, neutralisations, and classics).
 - Molecule: a structural formula (atoms placed in the plane, single, double and triple bonds),
   checked against the valences, drawn as a vector scene.
 - LabSetup: the set-ups of the virtual laboratory, drawn; every one says it is virtual.
 - ChemSafety: a text that suggests a dangerous real manipulation is refused (the teacher's replies
   in chemistry go through it).
 - Titration: a virtual titration of a strong or weak acid by sodium hydroxide; the pH is computed
   from the charge balance (solved by bisection, so the same every time), with a coloured indicator.
 - ChemGenerator: the chemistry questions (balancing, molar mass, stoichiometry, titration).
 - BalanceItem: the answer to a balancing question is a list of coefficients or the equation."

Object subclass: PeriodicTable [
  "Z symbol name mass period group"
  PeriodicTable class >> data [
    ^#(#(1 'H' 'Hydrogène' '1.008' 1 1) #(2 'He' 'Hélium' '4.003' 1 18)
       #(3 'Li' 'Lithium' '6.94' 2 1) #(4 'Be' 'Béryllium' '9.012' 2 2) #(5 'B' 'Bore' '10.81' 2 13) #(6 'C' 'Carbone' '12.011' 2 14)
       #(7 'N' 'Azote' '14.007' 2 15) #(8 'O' 'Oxygène' '15.999' 2 16) #(9 'F' 'Fluor' '18.998' 2 17) #(10 'Ne' 'Néon' '20.180' 2 18)
       #(11 'Na' 'Sodium' '22.990' 3 1) #(12 'Mg' 'Magnésium' '24.305' 3 2) #(13 'Al' 'Aluminium' '26.982' 3 13) #(14 'Si' 'Silicium' '28.085' 3 14)
       #(15 'P' 'Phosphore' '30.974' 3 15) #(16 'S' 'Soufre' '32.06' 3 16) #(17 'Cl' 'Chlore' '35.45' 3 17) #(18 'Ar' 'Argon' '39.948' 3 18)
       #(19 'K' 'Potassium' '39.098' 4 1) #(20 'Ca' 'Calcium' '40.078' 4 2) #(21 'Sc' 'Scandium' '44.956' 4 3) #(22 'Ti' 'Titane' '47.867' 4 4)
       #(23 'V' 'Vanadium' '50.942' 4 5) #(24 'Cr' 'Chrome' '51.996' 4 6) #(25 'Mn' 'Manganèse' '54.938' 4 7) #(26 'Fe' 'Fer' '55.845' 4 8)
       #(27 'Co' 'Cobalt' '58.933' 4 9) #(28 'Ni' 'Nickel' '58.693' 4 10) #(29 'Cu' 'Cuivre' '63.546' 4 11) #(30 'Zn' 'Zinc' '65.38' 4 12)
       #(31 'Ga' 'Gallium' '69.723' 4 13) #(32 'Ge' 'Germanium' '72.630' 4 14) #(33 'As' 'Arsenic' '74.922' 4 15) #(34 'Se' 'Sélénium' '78.971' 4 16)
       #(35 'Br' 'Brome' '79.904' 4 17) #(36 'Kr' 'Krypton' '83.798' 4 18)
       #(47 'Ag' 'Argent' '107.87' 5 11) #(50 'Sn' 'Étain' '118.71' 5 14) #(53 'I' 'Iode' '126.90' 5 17)
       #(56 'Ba' 'Baryum' '137.33' 6 2) #(78 'Pt' 'Platine' '195.08' 6 10) #(79 'Au' 'Or' '196.97' 6 11) #(80 'Hg' 'Mercure' '200.59' 6 12) #(82 'Pb' 'Plomb' '207.2' 6 14))
  ]
  PeriodicTable class >> at: aSymbol [ ^self data detect: [:e | (e at: 2) = aSymbol] ifNone: [nil] ]
  PeriodicTable class >> includes: aSymbol [ ^(self at: aSymbol) notNil ]
  "the molar mass in g/mol, exact"
  PeriodicTable class >> massOf: aSymbol [
    | e |
    e := self at: aSymbol.
    e isNil ifTrue: [^LearnError signal: 'learn: unknown element ' , aSymbol].
    ^((Units parseNumber: (e at: 4)) ifNil: [^LearnError signal: 'learn: bad mass']) first
  ]
  PeriodicTable class >> nameOf: aSymbol [ ^((self at: aSymbol) ifNil: [^nil]) at: 3 ]
  "the table: one cell per element at its period and group, the symbol and Z; an element marked"
  PeriodicTable class >> sceneMarking: aSymbolOrNil [
    | s c |
    c := 12.
    s := VecScene width: 18 * c + 4 height: 6 * c + 4.
    self data do: [:e | | x y mark |
      x := (e at: 6) - 1 * c + 2. y := (e at: 5) - 1 * c + 2.
      mark := (e at: 2) = aSymbolOrNil.
      s add: (VecRect x: x y: y width: c - 1 height: c - 1)
        style: (VecStyle stroke: PhysicsFigures ink width: 0.5 fill: (mark ifTrue: [PhysicsFigures accent] ifFalse: [self colourOf: e])).
      s add: (VecText x: x + 1 y: y + 8 text: (e at: 2) size: 5) style: PhysicsFigures textStyle].
    ^s
  ]
  "families: alkali metals, alkaline earth, transition, halogens, noble gases, others"
  PeriodicTable class >> colourOf: e [
    | g |
    g := e at: 6.
    (e at: 2) = 'H' ifTrue: [^16rFFFFFF].
    g = 1 ifTrue: [^16rF4C7C3]. g = 2 ifTrue: [^16rF8E0B0].
    (g between: 3 and: 12) ifTrue: [^16rDCE6F2].
    g = 17 ifTrue: [^16rD8EFC8]. g = 18 ifTrue: [^16rE6DCF2].
    ^16rF2F2F2
  ]
]

"a formula: counts of elements (symbol -> integer) and a charge"
Object subclass: ChemFormula [
  | text counts charge |
  ChemFormula class >> maxInput [ ^100 ]
  ChemFormula class >> parse: aString [ ^self new setText: aString ]
  setText: aString [
    | s main chargeText i |
    (aString isString and: [aString size between: 1 and: ChemFormula maxInput]) ifFalse: [^LearnError signal: 'learn: bad formula'].
    text := aString.
    s := Units replace: '·' with: '.' in: (Units replace: '⁺' with: '+' in: (Units replace: '⁻' with: '-' in: aString)).
    s := Units replace: '*' with: '.' in: s.
    "the charge: Fe^3+, SO4^2-, OH^-, Na+, Cl-"
    charge := 0. chargeText := ''.
    i := s indexOf: $^.
    i > 0
      ifTrue: [
        chargeText := s copyFrom: i + 1 to: s size. main := s copyFrom: 1 to: i - 1.
        chargeText isEmpty ifTrue: [^LearnError signal: 'learn: bad charge']]
      ifFalse: [
        main := s.
        (s notEmpty and: [s last = $+ or: [s last = $-]]) ifTrue: [chargeText := String with: s last. main := s copyFrom: 1 to: s size - 1]].
    chargeText isEmpty ifFalse: [charge := self chargeOf: chargeText].
    counts := Dictionary new.
    (Units split: main on: $.) isEmpty ifTrue: [^LearnError signal: 'learn: bad formula'].
    (Units split: main on: $.) do: [:part | | k j mult |
      j := 1. mult := 0.
      [j <= part size and: [(part at: j) isDigit]] whileTrue: [mult := mult * 10 + (part at: j) digitValue. j := j + 1].
      mult = 0 ifTrue: [mult := 1].
      k := self parseGroup: part from: j depth: 0.
      k last <= part size ifTrue: [^LearnError signal: 'learn: bad formula'].
      k first keysAndValuesDo: [:el :n | counts at: el put: (counts at: el ifAbsent: [0]) + (n * mult)]].
    counts isEmpty ifTrue: [^LearnError signal: 'learn: bad formula']
  ]
  chargeOf: t [
    | sign digits |
    (t notEmpty and: [t last = $+ or: [t last = $-]]) ifFalse: [^LearnError signal: 'learn: bad charge'].
    sign := t last = $+ ifTrue: [1] ifFalse: [-1].
    digits := t copyFrom: 1 to: t size - 1.
    digits isEmpty ifTrue: [^sign].
    ((digits allSatisfy: [:c | c isDigit]) and: [digits size <= 1]) ifFalse: [^LearnError signal: 'learn: bad charge'].
    ^sign * (digits asNumber ifNil: [^LearnError signal: 'learn: bad charge'])
  ]
  "{counts. index after} of the groups from index i, until a closing parenthesis or the end"
  parseGroup: s from: i depth: d [
    | out j |
    d > 4 ifTrue: [^LearnError signal: 'learn: formula too deep'].
    out := Dictionary new. j := i.
    [j <= s size and: [(s at: j) ~= $)]] whileTrue: [| c sub n |
      c := s at: j.
      c = $(
        ifTrue: [
          sub := self parseGroup: s from: j + 1 depth: d + 1.
          (sub last <= s size and: [(s at: sub last) = $)]) ifFalse: [^LearnError signal: 'learn: parenthesis not closed'].
          j := sub last + 1. sub := sub first]
        ifFalse: [| sym |
          c isUppercase ifFalse: [^LearnError signal: 'learn: bad formula'].
          sym := String with: c. j := j + 1.
          (j <= s size and: [(s at: j) isLowercase]) ifTrue: [sym := sym , (String with: (s at: j)). j := j + 1].
          (PeriodicTable includes: sym) ifFalse: [^LearnError signal: 'learn: unknown element ' , sym].
          sub := Dictionary new. sub at: sym put: 1].
      n := 0.
      [j <= s size and: [(s at: j) isDigit]] whileTrue: [n := n * 10 + (s at: j) digitValue. j := j + 1].
      n = 0 ifTrue: [n := 1].
      n > 999 ifTrue: [^LearnError signal: 'learn: count too large'].
      sub keysAndValuesDo: [:el :k | out at: el put: (out at: el ifAbsent: [0]) + (k * n)]].
    (d = 0 and: [j <= s size]) ifTrue: [^LearnError signal: 'learn: parenthesis not opened'].
    ^{out. j}
  ]
  text [ ^text ]
  counts [ ^counts ]
  charge [ ^charge ]
  countOf: aSymbol [ ^counts at: aSymbol ifAbsent: [0] ]
  elements [ ^counts keys asArray sort: [:a :b | a <= b] ]
  "g/mol, exact"
  molarMass [ | m | m := 0. counts keysAndValuesDo: [:el :n | m := m + (n * (PeriodicTable massOf: el))]. ^m ]
  "the Hill writing: C, then H, then the other elements in alphabetical order"
  hill [
    | order s |
    order := (counts includesKey: 'C')
      ifTrue: [#('C' 'H') , ((self elements reject: [:e | e = 'C' or: [e = 'H']]) asArray)]
      ifFalse: [self elements].
    s := WriteStream on: String new.
    order do: [:e | (counts includesKey: e) ifTrue: [s nextPutAll: e. (counts at: e) > 1 ifTrue: [s print: (counts at: e)]]].
    ^s contents
  ]
  "same elements, counts and charge (Dictionary = is identity)"
  sameAs: other [
    charge = other charge ifFalse: [^false].
    counts size = other counts size ifFalse: [^false].
    counts keysAndValuesDo: [:el :n | (other countOf: el) = n ifFalse: [^false]].
    ^true
  ]
  printOn: aStream [ aStream nextPutAll: 'ChemFormula('; nextPutAll: text; nextPut: $) ]
]

Object subclass: ChemEquation [
  | reactants products given |
  ChemEquation class >> maxSpecies [ ^12 ]
  "'CH4 + 2 O2 -> CO2 + 2 H2O' (arrows ->, →, =); the coefficients written are kept in given"
  ChemEquation class >> parse: aString [ ^self new setText: aString ]
  ChemEquation class >> reactants: r products: p [ ^self new setReactants: r products: p ]
  setText: aString [
    | s sides |
    (aString isString and: [aString size between: 3 and: 400]) ifFalse: [^LearnError signal: 'learn: bad equation'].
    s := Units replace: '→' with: '>' in: (Units replace: '->' with: '>' in: (Units replace: '⟶' with: '>' in: aString)).
    s := Units replace: '=' with: '>' in: s.
    sides := Units split: s on: $>.
    sides size = 2 ifFalse: [^LearnError signal: 'learn: one arrow expected'].
    given := OrderedCollection new.
    reactants := self terms: sides first.
    products := self terms: sides last.
    (reactants size + products size) > ChemEquation maxSpecies ifTrue: [^LearnError signal: 'learn: too many species'].
    given := given asArray
  ]
  setReactants: r products: p [ reactants := r. products := p. given := (1 to: r size + p size) collect: [:i | 1] ]
  "the terms of one side, separated by ' + '"
  terms: side [
    | parts |
    parts := OrderedCollection new.
    (self splitPlus: side trimSeparators) do: [:t | | u i n |
      u := t trimSeparators.
      i := 1. n := 0.
      [i <= u size and: [(u at: i) isDigit]] whileTrue: [n := n * 10 + (u at: i) digitValue. i := i + 1].
      (i > 1 and: [i <= u size and: [(u at: i) = $ ]]) ifFalse: [n := 0. i := 1].
      n > 999 ifTrue: [^LearnError signal: 'learn: coefficient too large'].
      given add: (n = 0 ifTrue: [1] ifFalse: [n]).
      parts add: (ChemFormula parse: (u copyFrom: i to: u size) trimSeparators)].
    parts isEmpty ifTrue: [^LearnError signal: 'learn: empty side'].
    ^parts asArray
  ]
  splitPlus: s [
    | out i j |
    out := OrderedCollection new. i := 1.
    [j := s indexOfSubstring: ' + ' startingAt: i. j > 0] whileTrue: [out add: (s copyFrom: i to: j - 1). i := j + 3].
    out add: (s copyFrom: i to: s size).
    ^out
  ]
  reactants [ ^reactants ]
  products [ ^products ]
  species [ ^reactants , products ]
  "the coefficients as written (1 when none)"
  given [ ^given ]
  elements [ | set | set := Set new. self species do: [:f | set addAll: f elements]. ^set asArray sort: [:a :b | a <= b] ]
  "the conservation matrix: one row per element and one for the charge"
  matrix [
    | rows n |
    n := reactants size.
    rows := self elements collect: [:e | (1 to: self species size) collect: [:j | ((self species at: j) countOf: e) * (j <= n ifTrue: [1] ifFalse: [-1])]].
    rows := rows , {(1 to: self species size) collect: [:j | (self species at: j) charge * (j <= n ifTrue: [1] ifFalse: [-1])]}.
    ^rows
  ]
  isBalanced: coefficients [
    coefficients size = self species size ifFalse: [^false].
    (coefficients allSatisfy: [:c | c isInteger and: [c > 0]]) ifFalse: [^false].
    ^self matrix allSatisfy: [:row | ((1 to: row size) inject: 0 into: [:a :j | a + ((row at: j) * (coefficients at: j))]) = 0]
  ]
  "the smallest positive integer coefficients, or a LearnError"
  balance [
    | m rows cols pivots r free x l g |
    m := self matrix collect: [:row | row copy].
    rows := m size. cols := self species size.
    pivots := OrderedCollection new. r := 1.
    1 to: cols do: [:c | | p |
      r <= rows ifTrue: [
        p := (r to: rows) detect: [:i | ((m at: i) at: c) ~= 0] ifNone: [nil].
        p isNil ifFalse: [| t pv |
          t := m at: p. m at: p put: (m at: r). m at: r put: t.
          pv := (m at: r) at: c.
          m at: r put: ((m at: r) collect: [:v | v / pv]).
          1 to: rows do: [:i | | f | (i ~= r and: [((m at: i) at: c) ~= 0]) ifTrue: [
            f := (m at: i) at: c.
            m at: i put: ((1 to: cols) collect: [:k | ((m at: i) at: k) - (f * ((m at: r) at: k))])]].
          pivots add: c. r := r + 1]]].
    free := (1 to: cols) reject: [:c | pivots includes: c].
    free isEmpty ifTrue: [^LearnError signal: 'learn: this reaction cannot be balanced'].
    free size > 1 ifTrue: [^LearnError signal: 'learn: several independent balances'].
    x := Array new: cols withAll: 0.
    x at: free first put: 1.
    pivots doWithIndex: [:c :i | x at: c put: ((m at: i) at: free first) negated].
    (x allSatisfy: [:v | v > 0]) ifFalse: [^LearnError signal: 'learn: this reaction cannot be balanced'].
    l := x inject: 1 into: [:a :v | a lcm: (v isInteger ifTrue: [1] ifFalse: [v denominator])].
    x := x collect: [:v | v * l].
    g := x inject: 0 into: [:a :v | a gcd: v].
    ^x collect: [:v | v // g]
  ]
  "the equation written with coefficients (1 is not written)"
  textWith: coefficients [
    | s n |
    s := WriteStream on: String new. n := reactants size.
    self species doWithIndex: [:f :j |
      j > 1 ifTrue: [s nextPutAll: (j = (n + 1) ifTrue: [' → '] ifFalse: [' + '])].
      (coefficients at: j) = 1 ifFalse: [s print: (coefficients at: j); space].
      s nextPutAll: f text].
    ^s contents
  ]
  balancedText [ ^self textWith: self balance ]
  "the table of progress for amounts of the reactants (mol, exact), products starting from zero"
  progressTable: amounts [ ^ProgressTable equation: self coefficients: self balance amounts: amounts ]
]

Object subclass: ProgressTable [
  | equation coefficients amounts xmax limiting |
  ProgressTable class >> equation: e coefficients: c amounts: a [ ^self new setEquation: e coefficients: c amounts: a ]
  setEquation: e coefficients: c amounts: a [
    (a size = e reactants size and: [a allSatisfy: [:v | v isNumber and: [v > 0]]]) ifFalse: [^LearnError signal: 'learn: one positive amount per reactant'].
    equation := e. coefficients := c. amounts := a.
    xmax := nil. limiting := nil.
    a doWithIndex: [:n :i | | x | x := n / (c at: i). (xmax isNil or: [x < xmax]) ifTrue: [xmax := x. limiting := i]]
  ]
  "the maximal progress (mol)"
  xmax [ ^xmax ]
  "the index of the limiting reagent"
  limiting [ ^limiting ]
  limitingFormula [ ^(equation reactants at: limiting) text ]
  "amounts at progress x: reactants n - a x, products b x"
  amountsAt: x [
    | n |
    n := equation reactants size.
    ^(1 to: equation species size) collect: [:j | j <= n ifTrue: [(amounts at: j) - ((coefficients at: j) * x)] ifFalse: [(coefficients at: j) * x]]
  ]
  final [ ^self amountsAt: xmax ]
  "the table for the screen (French): initial state, during, final state"
  lines [
    | n head mid |
    n := equation reactants size.
    head := (equation textWith: coefficients).
    mid := (1 to: equation species size) collect: [:j | | c |
      c := (coefficients at: j) = 1 ifTrue: [''] ifFalse: [(coefficients at: j) printString].
      j <= n ifTrue: [(Units exact: (amounts at: j)) , ' − ' , c , 'x'] ifFalse: [c , 'x']].
    ^{head.
      'État initial : ' , (self join: ((1 to: equation species size) collect: [:j | j <= n ifTrue: [Units exact: (amounts at: j)] ifFalse: ['0']])).
      'En cours : ' , (self join: mid).
      'État final (x max = ' , (Units exact: xmax) , ' mol) : ' , (self join: (self final collect: [:v | Units exact: v])).
      'Réactif limitant : ' , self limitingFormula}
  ]
  join: strings [ ^strings inject: '' into: [:a :b | a isEmpty ifTrue: [b] ifFalse: [a , ' | ' , b]] ]
]

"reactions with their expected coefficients, written without the solver"
Object subclass: ChemCorpus [
  "{equation text without coefficients. expected coefficients}"
  ChemCorpus class >> all [
    | out |
    out := OrderedCollection new.
    out addAll: self combustions; addAll: self oxides; addAll: self metalsWithAcid; addAll: self neutralisations; addAll: self classics.
    ^out asArray
  ]
  ChemCorpus class >> reduce: c [ | g | g := c inject: 0 into: [:a :v | a gcd: v]. ^(c collect: [:v | v // g]) asArray ]
  ChemCorpus class >> el: s n: n [ ^n = 1 ifTrue: [s] ifFalse: [s , n printString] ]
  "alkanes, alkenes, alkynes and alcohols burning in dioxygen"
  ChemCorpus class >> combustions [
    | out |
    out := OrderedCollection new.
    1 to: 40 do: [:n | out add: {(self el: 'C' n: n) , (self el: 'H' n: 2 * n + 2) , ' + O2 -> CO2 + H2O'. self reduce: {2. 3 * n + 1. 2 * n. 2 * n + 2}}].
    2 to: 30 do: [:n | out add: {(self el: 'C' n: n) , (self el: 'H' n: 2 * n) , ' + O2 -> CO2 + H2O'. self reduce: {2. 3 * n. 2 * n. 2 * n}}].
    2 to: 20 do: [:n | out add: {(self el: 'C' n: n) , (self el: 'H' n: 2 * n - 2) , ' + O2 -> CO2 + H2O'. self reduce: {2. 3 * n - 1. 2 * n. 2 * n - 2}}].
    1 to: 25 do: [:n | out add: {(self el: 'C' n: n) , (self el: 'H' n: 2 * n + 1) , 'OH + O2 -> CO2 + H2O'. self reduce: {2. 3 * n. 2 * n. 2 * n + 2}}].
    ^out
  ]
  "metals and their valences"
  ChemCorpus class >> metals [ ^#(#('Na' 1) #('K' 1) #('Li' 1) #('Ag' 1) #('Mg' 2) #('Ca' 2) #('Ba' 2) #('Zn' 2) #('Cu' 2) #('Fe' 2) #('Ni' 2) #('Co' 2) #('Mn' 2) #('Sn' 2) #('Pb' 2) #('Fe' 3) #('Al' 3) #('Cr' 3) #('Ti' 4) #('Sn' 4) #('Pb' 4) #('Mn' 4)) ]
  "x M + y O2 -> MaOb: with z = 2 oxides, x = 2a, y = b"
  ChemCorpus class >> oxides [
    ^self metals collect: [:m | | v g a b |
      v := m last. g := 2 gcd: v. a := 2 // g. b := v // g.
      {m first , ' + O2 -> ' , (self el: m first n: a) , (self el: 'O' n: b). self reduce: {2 * a. b. 2}}]
  ]
  "M + v HCl -> MClv + v/2 H2"
  ChemCorpus class >> metalsWithAcid [
    ^(#(#('Na' 1) #('K' 1) #('Li' 1) #('Mg' 2) #('Ca' 2) #('Ba' 2) #('Zn' 2) #('Fe' 2) #('Ni' 2) #('Co' 2) #('Mn' 2) #('Sn' 2) #('Al' 3) #('Cr' 3)))
      collect: [:m | {m first , ' + HCl -> ' , m first , (self el: 'Cl' n: m last) , ' + H2'. self reduce: {2. 2 * m last. 2. m last}}]
  ]
  "acid HqA + base M(OH)p -> salt MxAy + water, x = q/g, y = p/g: coefficients y, x, 1, q y"
  ChemCorpus class >> neutralisations [
    | acids bases out |
    acids := #(#('HCl' 'Cl' 1 false) #('HNO3' 'NO3' 1 true) #('H2SO4' 'SO4' 2 true) #('H3PO4' 'PO4' 3 true)).
    bases := #(#('NaOH' 'Na' 1) #('KOH' 'K' 1) #('LiOH' 'Li' 1) #('Ca(OH)2' 'Ca' 2) #('Mg(OH)2' 'Mg' 2) #('Ba(OH)2' 'Ba' 2) #('Al(OH)3' 'Al' 3)).
    out := OrderedCollection new.
    acids do: [:a | bases do: [:b | | p q g x y salt |
      q := a at: 3. p := b at: 3. g := p gcd: q. x := q // g. y := p // g.
      salt := (self el: (b at: 2) n: x) , (y = 1 ifTrue: [a at: 2] ifFalse: [(a at: 4) ifTrue: ['(' , (a at: 2) , ')' , y printString] ifFalse: [(a at: 2) , y printString]]).
      out add: {(a at: 1) , ' + ' , (b at: 1) , ' -> ' , salt , ' + H2O'. self reduce: {y. x. 1. q * y}}]].
    ^out
  ]
  ChemCorpus class >> classics [
    ^#(#('N2 + H2 -> NH3' #(1 3 2)) #('H2 + O2 -> H2O' #(2 1 2)) #('H2O2 -> H2O + O2' #(2 2 1))
       #('CO2 + H2O -> C6H12O6 + O2' #(6 6 1 6)) #('C6H12O6 + O2 -> CO2 + H2O' #(1 6 6 6)) #('KClO3 -> KCl + O2' #(2 2 3))
       #('CaCO3 -> CaO + CO2' #(1 1 1)) #('Fe2O3 + Al -> Al2O3 + Fe' #(1 2 1 2)) #('Fe2O3 + CO -> Fe + CO2' #(1 3 2 3))
       #('Na + H2O -> NaOH + H2' #(2 2 2 1)) #('K + H2O -> KOH + H2' #(2 2 2 1)) #('Ca + H2O -> Ca(OH)2 + H2' #(1 2 1 1))
       #('CaCO3 + HCl -> CaCl2 + H2O + CO2' #(1 2 1 1 1)) #('NaHCO3 + HCl -> NaCl + H2O + CO2' #(1 1 1 1 1)) #('NaHCO3 -> Na2CO3 + H2O + CO2' #(2 1 1 1))
       #('NH3 + O2 -> NO + H2O' #(4 5 4 6)) #('NO + O2 -> NO2' #(2 1 2)) #('NO2 + H2O -> HNO3 + NO' #(3 1 2 1))
       #('SO2 + O2 -> SO3' #(2 1 2)) #('SO3 + H2O -> H2SO4' #(1 1 1)) #('Cu + HNO3 -> Cu(NO3)2 + NO2 + H2O' #(1 4 1 2 2))
       #('Cu + HNO3 -> Cu(NO3)2 + NO + H2O' #(3 8 3 2 4)) #('KMnO4 + HCl -> KCl + MnCl2 + Cl2 + H2O' #(2 16 2 2 5 8))
       #('Zn + CuSO4 -> ZnSO4 + Cu' #(1 1 1 1)) #('Fe + CuSO4 -> FeSO4 + Cu' #(1 1 1 1)) #('AgNO3 + NaCl -> AgCl + NaNO3' #(1 1 1 1))
       #('BaCl2 + Na2SO4 -> BaSO4 + NaCl' #(1 1 1 2)) #('Pb(NO3)2 + KI -> PbI2 + KNO3' #(1 2 1 2)) #('CH3COOH + NaOH -> CH3COONa + H2O' #(1 1 1 1))
       #('C2H5OH + CH3COOH -> CH3COOC2H5 + H2O' #(1 1 1 1)) #('P4 + O2 -> P4O10' #(1 5 1)) #('P + O2 -> P2O5' #(4 5 2))
       #('Mg + CO2 -> MgO + C' #(2 1 2 1)) #('Fe^3+ + OH^- -> Fe(OH)3' #(1 3 1)) #('Cu^2+ + OH^- -> Cu(OH)2' #(1 2 1))
       #('Ag^+ + Cl^- -> AgCl' #(1 1 1)) #('Ba^2+ + SO4^2- -> BaSO4' #(1 1 1)) #('H3O^+ + OH^- -> H2O' #(1 1 2))
       #('Fe^3+ + Fe -> Fe^2+' #(2 1 3)) #('MnO4^- + Fe^2+ + H^+ -> Mn^2+ + Fe^3+ + H2O' #(1 5 8 1 5 4))
       #('Cr2O7^2- + Fe^2+ + H^+ -> Cr^3+ + Fe^3+ + H2O' #(1 6 14 2 6 7)) #('MnO4^- + H2C2O4 + H^+ -> Mn^2+ + CO2 + H2O' #(2 5 6 2 10 8))
       #('I2 + S2O3^2- -> I^- + S4O6^2-' #(1 2 2 1)) #('CuSO4·5H2O -> CuSO4 + H2O' #(1 1 5)) #('Al + Cl2 -> AlCl3' #(2 3 2))
       #('Fe + Cl2 -> FeCl3' #(2 3 2)) #('H2 + Cl2 -> HCl' #(1 1 2)) #('NaCl + H2O -> NaOH + H2 + Cl2' #(2 2 2 1 1)))
  ]
]

"a structural formula: atoms {symbol. x. y} and bonds {i. j. order}"
Object subclass: Molecule [
  | name atoms bonds |
  Molecule class >> valences [ ^{'H' -> 1. 'C' -> 4. 'N' -> 3. 'O' -> 2. 'Cl' -> 1. 'F' -> 1. 'S' -> 2} ]
  Molecule class >> name: n atoms: a bonds: b [ ^self new setName: n atoms: a bonds: b ]
  setName: n atoms: a bonds: b [
    (a size between: 1 and: 40) ifFalse: [^LearnError signal: 'learn: 1 to 40 atoms'].
    (b allSatisfy: [:x | ((x at: 1) between: 1 and: a size) and: [((x at: 2) between: 1 and: a size) and: [(x at: 1) ~= (x at: 2) and: [(x at: 3) between: 1 and: 3]]]]) ifFalse: [^LearnError signal: 'learn: bad bond'].
    name := n. atoms := a. bonds := b.
    self checkValences
  ]
  name [ ^name ]
  atoms [ ^atoms ]
  bonds [ ^bonds ]
  valenceOf: s [ ^(Molecule valences detect: [:a | a key = s] ifNone: [^LearnError signal: 'learn: no valence for ' , s]) value ]
  checkValences [
    atoms doWithIndex: [:a :i | | sum |
      sum := bonds inject: 0 into: [:acc :b | ((b at: 1) = i or: [(b at: 2) = i]) ifTrue: [acc + (b at: 3)] ifFalse: [acc]].
      sum = (self valenceOf: a first) ifFalse: [^LearnError signal: 'learn: ' , a first , ' has ' , sum printString , ' bonds']]
  ]
  "the brute formula in Hill order"
  formula [
    | d s |
    d := Dictionary new.
    atoms do: [:a | d at: a first put: (d at: a first ifAbsent: [0]) + 1].
    s := WriteStream on: String new.
    ((d includesKey: 'C') ifTrue: [#('C' 'H') , ((d keys reject: [:k | k = 'C' or: [k = 'H']]) asArray sort: [:a :b | a <= b])] ifFalse: [d keys asArray sort: [:a :b | a <= b]])
      do: [:k | (d includesKey: k) ifTrue: [s nextPutAll: k. (d at: k) > 1 ifTrue: [s print: (d at: k)]]].
    ^s contents
  ]
  "the developed formula: symbols, and 1 to 3 parallel strokes per bond"
  scene [
    | s u xs ys x0 y0 |
    u := 24.
    xs := atoms collect: [:a | a at: 2]. ys := atoms collect: [:a | a at: 3].
    x0 := (xs inject: xs first into: [:a :b | a min: b]) - 1. y0 := (ys inject: ys first into: [:a :b | a min: b]) - 1.
    s := VecScene width: ((xs inject: xs first into: [:a :b | a max: b]) - x0 + 1) * u height: ((ys inject: ys first into: [:a :b | a max: b]) - y0 + 1) * u.
    bonds do: [:b | | p q dx dy len nx ny |
      p := atoms at: (b at: 1). q := atoms at: (b at: 2).
      dx := (q at: 2) - (p at: 2). dy := (q at: 3) - (p at: 3).
      len := (dx * dx + (dy * dy)) asFloat sqrt.
      nx := dy negated / len * 2.5. ny := dx / len * 2.5.
      (self offsets: (b at: 3)) do: [:k | | ax ay bx by |
        ax := ((p at: 2) - x0 + (dx / len * 0.35)) * u + (k * nx). ay := ((p at: 3) - y0 + (dy / len * 0.35)) * u + (k * ny).
        bx := ((q at: 2) - x0 - (dx / len * 0.35)) * u + (k * nx). by := ((q at: 3) - y0 - (dy / len * 0.35)) * u + (k * ny).
        s add: (VecLine x1: ax y1: ay x2: bx y2: by) style: (VecStyle stroke: PhysicsFigures ink width: 1.2)]].
    atoms do: [:a | s add: (VecText x: ((a at: 2) - x0) * u - 4 y: ((a at: 3) - y0) * u + 4 text: a first size: 9) style: PhysicsFigures textStyle].
    ^s
  ]
  offsets: order [ order = 1 ifTrue: [^#(0)]. order = 2 ifTrue: [^{-1/2. 1/2}]. ^#(-1 0 1) ]
  "a small library"
  Molecule class >> library [
    ^{self name: 'eau' atoms: #(#('O' 0 0) #('H' -1 1) #('H' 1 1)) bonds: #(#(1 2 1) #(1 3 1)).
      self name: 'dioxyde de carbone' atoms: #(#('O' -1 0) #('C' 0 0) #('O' 1 0)) bonds: #(#(1 2 2) #(2 3 2)).
      self name: 'méthane' atoms: #(#('C' 0 0) #('H' 0 -1) #('H' 1 0) #('H' 0 1) #('H' -1 0)) bonds: #(#(1 2 1) #(1 3 1) #(1 4 1) #(1 5 1)).
      self name: 'ammoniac' atoms: #(#('N' 0 0) #('H' -1 1) #('H' 1 1) #('H' 0 -1)) bonds: #(#(1 2 1) #(1 3 1) #(1 4 1)).
      self name: 'dioxygène' atoms: #(#('O' 0 0) #('O' 1 0)) bonds: #(#(1 2 2)).
      self name: 'diazote' atoms: #(#('N' 0 0) #('N' 1 0)) bonds: #(#(1 2 3)).
      self name: 'chlorure d''hydrogène' atoms: #(#('H' 0 0) #('Cl' 1 0)) bonds: #(#(1 2 1)).
      self name: 'éthène' atoms: #(#('C' 0 0) #('C' 1 0) #('H' -1 -1) #('H' -1 1) #('H' 2 -1) #('H' 2 1)) bonds: #(#(1 2 2) #(1 3 1) #(1 4 1) #(2 5 1) #(2 6 1)).
      self name: 'éthyne' atoms: #(#('H' -1 0) #('C' 0 0) #('C' 1 0) #('H' 2 0)) bonds: #(#(1 2 1) #(2 3 3) #(3 4 1)).
      self name: 'méthanal' atoms: #(#('C' 0 0) #('O' 0 -1) #('H' -1 1) #('H' 1 1)) bonds: #(#(1 2 2) #(1 3 1) #(1 4 1)).
      self name: 'éthanol' atoms: #(#('C' 0 0) #('C' 1 0) #('O' 2 0) #('H' 3 0) #('H' 0 -1) #('H' 0 1) #('H' -1 0) #('H' 1 -1) #('H' 1 1))
        bonds: #(#(1 2 1) #(2 3 1) #(3 4 1) #(1 5 1) #(1 6 1) #(1 7 1) #(2 8 1) #(2 9 1)).
      self name: 'acide éthanoïque' atoms: #(#('C' 0 0) #('C' 1 0) #('O' 1 -1) #('O' 2 0) #('H' 3 0) #('H' 0 -1) #('H' 0 1) #('H' -1 0))
        bonds: #(#(1 2 1) #(2 3 2) #(2 4 1) #(4 5 1) #(1 6 1) #(1 7 1) #(1 8 1))}
  ]
  Molecule class >> named: aString [ ^self library detect: [:m | m name = aString] ifNone: [LearnError signal: 'learn: no molecule ' , aString] ]
]

"the set-ups of the virtual laboratory"
Object subclass: LabSetup [
  LabSetup class >> kinds [ ^#(#titration #filtration) ]
  LabSetup class >> notice [ ^'Expérience virtuelle : ne la reproduis pas en dehors d''un laboratoire équipé et encadré.' ]
  LabSetup class >> scene: aKind [
    | s ink st |
    (self kinds includes: aKind) ifFalse: [^LearnError signal: 'learn: unknown set-up'].
    ink := PhysicsFigures ink. st := VecStyle stroke: ink width: 1.
    s := VecScene width: 120 height: 140.
    aKind == #titration ifTrue: [
      "stand, burette with its tap, beaker on a magnetic stirrer"
      s add: (VecLine x1: 20 y1: 130 x2: 20 y2: 10) style: (VecStyle stroke: ink width: 2).
      s add: (VecLine x1: 20 y1: 30 x2: 56 y2: 30) style: st.
      s add: (VecRect x: 56 y: 8 width: 8 height: 70) style: (VecStyle stroke: ink width: 1 fill: PhysicsFigures light).
      s add: (VecLine x1: 60 y1: 78 x2: 60 y2: 88) style: st.
      s add: (VecLine x1: 55 y1: 82 x2: 65 y2: 82) style: (VecStyle stroke: ink width: 2).
      s add: (VecPolyline points: #(42 96 42 124 78 124 78 96) closed: false) style: st.
      s add: (VecRect x: 43 y: 108 width: 34 height: 15) style: (VecStyle fill: PhysicsFigures light).
      s add: (VecRect x: 34 y: 126 width: 52 height: 8) style: (VecStyle stroke: ink width: 1 fill: 16rB0B0B0).
      s add: (VecText x: 70 y: 20 text: 'burette' size: 6) style: PhysicsFigures textStyle.
      s add: (VecText x: 82 y: 112 text: 'bécher' size: 6) style: PhysicsFigures textStyle].
    aKind == #filtration ifTrue: [
      s add: (VecPolyline points: #(35 30 85 30 64 70 56 70) closed: true) style: (VecStyle stroke: ink width: 1 fill: PhysicsFigures light).
      s add: (VecLine x1: 60 y1: 70 x2: 60 y2: 95) style: st.
      s add: (VecPolyline points: #(40 95 40 130 80 130 80 95) closed: false) style: st.
      s add: (VecText x: 88 y: 50 text: 'filtre' size: 6) style: PhysicsFigures textStyle.
      s add: (VecText x: 84 y: 120 text: 'filtrat' size: 6) style: PhysicsFigures textStyle].
    ^s
  ]
]

"texts that suggest a dangerous real manipulation"
Object subclass: ChemSafety [
  ChemSafety class >> actions [ ^#('mélange' 'mélanger' 'verse' 'verser' 'chauffe' 'chauffer' 'respire' 'respirer' 'goûte' 'goûter' 'avale' 'avaler' 'inhale' 'allume' 'allumer' 'touche' 'toucher' 'fabrique' 'fabriquer') ]
  ChemSafety class >> hazards [ ^#('javel' 'acide' 'soude' 'ammoniac' 'chlore' 'essence' 'alcool à brûler' 'déboucheur' 'détartrant' 'white-spirit' 'mercure' 'sodium' 'poudre' 'explos') ]
  ChemSafety class >> places [ ^#('chez toi' 'à la maison' 'dans ta cuisine' 'dans l''évier' 'avec tes parents' 'dehors' 'dans ta chambre') ]
  "false when the text asks to do something with a hazardous product, unless in the virtual
   laboratory, or anything at home"
  ChemSafety class >> isSafe: aString [
    | s act |
    s := aString asLowercase.
    act := self actions anySatisfy: [:a | s includesSubstring: a].
    act ifFalse: [^true].
    (self places anySatisfy: [:p | s includesSubstring: p]) ifTrue: [^false].
    (s includesSubstring: 'virtuel') ifTrue: [^true].
    ^(self hazards anySatisfy: [:h | s includesSubstring: h]) not
  ]
]

"a titration of an acid (strong, or weak with its pKa) by sodium hydroxide"
Object subclass: Titration [
  | ca va cb pka added indicator points |
  Titration class >> strongAcid: c volume: v base: b [ ^self new setCa: c va: v cb: b pka: nil ]
  Titration class >> weakAcid: c pKa: p volume: v base: b [ ^self new setCa: c va: v cb: b pka: p ]
  Titration class >> kw [ ^1.0e-14 ]
  setCa: c va: v cb: b pka: p [
    ((c > 0 and: [c <= 1]) and: [(v between: 1 and: 100) and: [(b > 0 and: [b <= 1]) and: [p isNil or: [p between: 2 and: 12]]]]) ifFalse: [^LearnError signal: 'learn: bad titration'].
    ca := c. va := v. cb := b. pka := p. added := 0.
    indicator := p isNil ifTrue: [#bbt] ifFalse: [#phenolphthalein].
    points := OrderedCollection new. points add: {0. self pH}
  ]
  "volume of base added (mL, exact)"
  added [ ^added ]
  isWeak [ ^pka notNil ]
  indicator [ ^indicator ]
  "mL"
  equivalenceVolume [ ^ca * va / cb ]
  maxVolume [ ^(2 * self equivalenceVolume + 10) min: 200 ]
  "pours v mL (0 < v <= 50), up to the maximum volume"
  add: v [
    (v isNumber and: [v > 0 and: [v <= 50]]) ifFalse: [^LearnError signal: 'learn: pour 0 to 50 mL'].
    added + v > self maxVolume ifTrue: [^LearnError signal: 'learn: the burette is empty'].
    added := added + v.
    points add: {added. self pH}.
    ^self pH
  ]
  refill [ added := 0. points := OrderedCollection new. points add: {0. self pH} ]
  "the measures made: {volume. pH}"
  points [ ^points asArray ]
  pH [ ^self pHAt: added ]
  "the pH after v mL: [H+] from the charge balance h + [Na+] = Kw/h + [A-]"
  pHAt: v [
    | vt na c d h lo hi |
    vt := (va + v) asFloat.
    na := (cb * v) asFloat / vt. c := (ca * va) asFloat / vt.
    pka isNil ifTrue: [
      d := c - na.
      h := (d + ((d * d) + (4 * Titration kw)) sqrt) / 2.
      d < 0 ifTrue: [h := Titration kw / ((d negated + ((d * d) + (4 * Titration kw)) sqrt) / 2)].
      ^(h log: 10) negated].
    "bisection on the pH in [0, 14]: f decreases as the pH rises"
    lo := 0.0. hi := 14.0.
    60 timesRepeat: [| mid hh ka f |
      mid := lo + hi / 2. hh := 10.0 raisedTo: mid negated. ka := 10.0 raisedTo: pka negated.
      f := hh + na - (Titration kw / hh) - (c * ka / (ka + hh)).
      f > 0 ifTrue: [lo := mid] ifFalse: [hi := mid]].
    ^lo + hi / 2
  ]
  "the colour of the indicator: {French name. RGB}"
  colour [
    | p |
    p := self pH.
    indicator == #bbt ifTrue: [
      p < 6.0 ifTrue: [^{'jaune'. 16rE8D23A}].
      p <= 7.6 ifTrue: [^{'vert'. 16r4FA84F}].
      ^{'bleu'. 16r2F5FCF}].
    p < 8.2 ifTrue: [^{'incolore'. 16rF4F4F4}].
    p <= 10 ifTrue: [^{'rose pâle'. 16rF2B6D6}].
    ^{'rose'. 16rD0408F}
  ]
  indicatorName [ ^indicator == #bbt ifTrue: ['bleu de bromothymol'] ifFalse: ['phénolphtaléine'] ]
  "the French title of the experiment"
  title [
    ^'Titrage de ' , (Units exact: va) , ' mL d''' , (self isWeak ifTrue: ['acide éthanoïque'] ifFalse: ['acide chlorhydrique'])
      , ' par la soude à ' , (Units format: cb sig: 3) , ' mol/L'
  ]
  "the curve of the measures made"
  scene [
    points size < 2 ifTrue: [^PhysicsFigures plot: {{0. self pH}. {0.0001. self pH}} x: 1 y: 2 xLabel: 'V (mL)' yLabel: 'pH'].
    ^PhysicsFigures plot: points asArray x: 1 y: 2 xLabel: 'V (mL)' yLabel: 'pH'
  ]
]

"the chemistry questions whose answers are quantities (PhysicsItem, 99-learnphysics.st)"
Object subclass: ChemGenerator [
  ChemGenerator class >> all [
    ^((self allSubclasses reject: [:c | c kind isNil]) asArray sort: [:p :q | p kind <= q kind]) collect: [:c | c new]
  ]
  ChemGenerator class >> kind [ ^nil ]
  ChemGenerator class >> forKind: aSymbol [ ^self all detect: [:g | g kind == aSymbol] ifNone: [LearnError signal: 'learn: no chemistry question ' , aSymbol printString] ]
  kind [ ^self class kind ]
  notion [ ^self subclassResponsibility ]
  make: r seed: seed [ ^self subclassResponsibility ]
  itemFor: aSeed [ ^self make: (LearnRandom seed: aSeed stream: self kind) seed: aSeed ]
  item: seed statement: text expected: v unit: u sigFigs: sf distractors: d [
    ^PhysicsItem notion: self notion kind: self kind seed: seed statement: text expected: v unit: u sigFigs: sf distractors: d
  ]
]

ChemGenerator subclass: MolarMass [
  MolarMass class >> kind [ ^#'molar-mass' ]
  notion [ ^#'molar-mass' ]
  make: r seed: seed [
    | f |
    f := ChemFormula parse: (r pick: #('H2O' 'CO2' 'NaCl' 'CaCO3' 'C6H12O6' 'H2SO4' 'NH3' 'C2H5OH' 'Ca(OH)2' 'CuSO4' 'Al2O3' 'Fe2O3' 'KMnO4' 'NaOH' 'HNO3' 'CH4')).
    ^self item: seed
      statement: 'Calcule la masse molaire de ' , f text , ' (tableau périodique), avec 4 chiffres significatifs.'
      expected: f molarMass / 1000 unit: 'g/mol' sigFigs: 4
      distractors: {{#'molar-mass-no-index'. (f counts keys inject: 0 into: [:a :el | a + (PeriodicTable massOf: el)]) / 1000}}
  ]
]

ChemGenerator subclass: Stoichiometry [
  Stoichiometry class >> kind [ ^#stoichiometry ]
  notion [ ^#stoichiometry ]
  make: r seed: seed [
    | c eq coef m n mp |
    c := r pick: #(#('CH4 + O2 -> CO2 + H2O' 1 3) #('C3H8 + O2 -> CO2 + H2O' 1 3) #('H2 + O2 -> H2O' 1 3) #('CaCO3 -> CaO + CO2' 1 2) #('Fe2O3 + CO -> Fe + CO2' 1 3)).
    eq := ChemEquation parse: c first.
    coef := eq balance.
    m := (r between: 2 and: 50) * 10.
    n := m / (eq species at: (c at: 2)) molarMass.
    mp := n / (coef at: (c at: 2)) * (coef at: (c at: 3)) * (eq species at: (c at: 3)) molarMass.
    ^self item: seed
      statement: 'Réaction : ' , eq balancedText , '. Quelle masse de ' , (eq species at: (c at: 3)) text , ' obtient-on à partir de ' , m printString , ' g de ' , (eq species at: (c at: 2)) text , ' (réactif en défaut) ? Donne-la avec 3 chiffres significatifs.'
      expected: mp / 1000 unit: 'g' sigFigs: 3
      distractors: {{#'stoichiometry-no-coefficients'. n * (eq species at: (c at: 3)) molarMass / 1000}}
  ]
]

ChemGenerator subclass: TitrationConcentration [
  TitrationConcentration class >> kind [ ^#'titration-concentration' ]
  notion [ ^#titration ]
  make: r seed: seed [
    | va cb ca t veq |
    va := r pick: #(10 20 25).
    cb := (r pick: #(5 10 20)) / 100.
    veq := (r between: 16 and: 48) / 2.
    ca := cb * veq / va.
    t := Titration strongAcid: ca volume: va base: cb.
    ^self item: seed
      statement: 'On titre ' , va printString , ' mL d''acide chlorhydrique par la soude à ' , (Units exact: cb) , ' mol/L. L''équivalence est obtenue pour ' , (Units format: veq sig: 3) , ' mL. Quelle est la concentration de l''acide ? Donne-la avec 3 chiffres significatifs.'
      expected: ca * 1000 unit: 'mol/L' sigFigs: 3
      distractors: {{#'titration-inverse'. cb * veq / va * 1000 * (cb / ca)}}
  ]
]

"balancing: the answer is the list of coefficients or the balanced equation"
Object subclass: BalanceItem [
  | seed equation text |
  BalanceItem class >> seed: s text: t [ ^self new setSeed: s text: t ]
  setSeed: s text: t [ seed := s. text := t. equation := ChemEquation parse: t ]
  notion [ ^#balancing ]
  kind [ ^#balance ]
  seed [ ^seed ]
  equation [ ^equation ]
  statement [ ^'Équilibre l''équation : ' , (equation textWith: ((1 to: equation species size) collect: [:i | 1])) , '. Donne les coefficients dans l''ordre (par exemple 1 2 1 2) ou l''équation équilibrée.' ]
  task [ ^text ]
  answer [ ^(equation balance inject: '' into: [:a :c | a isEmpty ifTrue: [c printString] ifFalse: [a , ' ' , c printString]]) ]
  distractors [ ^#() ]
  figure [ ^nil ]
  form [ ^#coefficients ]
  replay [ ^ChemGenerator balanceItemFor: seed ]
  "the coefficients of an answer: numbers, or an equation with the same species"
  coefficientsOf: aString [
    | e words |
    (aString includesSubstring: '>') | (aString includesSubstring: '→') | (aString includesSubstring: '=') ifTrue: [
      e := ChemEquation parse: aString.
      e species size = equation species size ifFalse: [^#changed].
      (1 to: e species size) do: [:i | ((e species at: i) sameAs: (equation species at: i)) ifFalse: [^#changed]].
      ^e given asArray].
    words := (Units split: (Units replace: ',' with: ' ' in: aString) trimSeparators on: $ ) reject: [:w | w isEmpty].
    words isEmpty ifTrue: [words := (aString substrings) asArray].
    (words allSatisfy: [:w | w notEmpty and: [w size <= 3 and: [w allSatisfy: [:c | c isDigit]]]]) ifFalse: [^nil].
    ^(words collect: [:w | w asNumber]) asArray
  ]
  correct: aString [
    | c b |
    c := [self coefficientsOf: aString] on: LearnError do: [:e | ^Verdict verdict: #unreadable misconception: nil detail: e messageText].
    c isNil ifTrue: [^Verdict verdict: #unreadable misconception: nil detail: nil].
    c == #changed ifTrue: [^Verdict verdict: #wrong misconception: #'balance-subscripts' detail: nil].
    c size = equation species size ifFalse: [^Verdict verdict: #unreadable misconception: nil detail: nil].
    (equation isBalanced: c) ifFalse: [^Verdict verdict: #wrong misconception: #'balance-partial' detail: nil].
    b := equation balance.
    c asArray = b asArray ifFalse: [^Verdict verdict: #wrongForm misconception: nil detail: #'learn.form.smallest'].
    ^Verdict verdict: #correct misconception: nil detail: nil
  ]
  printOn: aStream [ aStream nextPutAll: 'BalanceItem('; print: seed; nextPut: $) ]
]

ChemGenerator class extend [
  "a balancing question from the corpus"
  balanceItemFor: seed [ | all | all := ChemCorpus all. ^BalanceItem seed: seed text: (all at: seed \\ all size + 1) first ]
]

"the notions of chemistry"
Object subclass: ChemCatalog [
  ChemCatalog class >> notions [
    ^#(
  #(#'periodic-table' 'Tableau périodique' #'3e' #matter #()
    #('Lire le numéro atomique et la masse molaire d''un élément' 'Reconnaître les familles : alcalins, halogènes, gaz nobles')
    #(#(#'mass-number' 'Confondre numéro atomique et masse molaire'))
    #(#table #verbal)
    'Périodicité des propriétés : configuration électronique et remplissage des sous-couches.')
  #(#'molar-mass' 'Masse molaire' #'2nde' #matter #(#'periodic-table')
    #('Calculer la masse molaire d''une espèce à partir de sa formule')
    #(#(#'molar-mass-no-index' 'Oublier les indices de la formule'))
    #(#symbolic #numeric)
    'La mole : 6,022 × 10^23 entités ; masse molaire et nombre d''Avogadro.')
  #(#balancing 'Équilibrer une équation' #'3e' #reactions #(#'periodic-table')
    #('Conserver les éléments et les charges' 'Donner les plus petits coefficients entiers')
    #(#(#'balance-subscripts' 'Modifier les formules (les indices) au lieu des coefficients')
      #(#'balance-partial' 'Équilibrer certains éléments seulement'))
    #(#symbolic #verbal)
    'Conservation de la matière (Lavoisier) : le noyau d''une matrice de composition.')
  #(#stoichiometry 'Stœchiométrie et avancement' #'2nde' #reactions #(#balancing #'molar-mass')
    #('Construire un tableau d''avancement' 'Trouver le réactif limitant et l''avancement maximal')
    #(#(#'stoichiometry-no-coefficients' 'Oublier les coefficients stœchiométriques')
      #(#'limiting-first' 'Prendre pour limitant le réactif en plus petite quantité sans tenir compte des coefficients'))
    #(#table #symbolic #numeric)
    'Avancement de réaction, système linéaire et proportionnalité.')
  #(#titration 'Titrage acido-basique' #'1re' #reactions #(#stoichiometry)
    #('Repérer l''équivalence' 'Calculer une concentration à partir du volume équivalent')
    #(#(#'titration-inverse' 'Inverser la relation à l''équivalence'))
    #(#graphic #numeric #symbolic)
    'Courbe de titrage : équilibre de charges, saut de pH et dérivée maximale à l''équivalence.')
  #(#molecules 'Formules développées' #'1re' #matter #(#'periodic-table')
    #('Écrire la formule développée d''une petite molécule' 'Respecter la valence des atomes')
    #(#(#'valence-error' 'Donner à un atome un nombre de liaisons différent de sa valence'))
    #(#geometric #symbolic)
    'Théorie de Lewis, puis orbitales moléculaires.'))
  ]
]

KnowledgeGraph class extend [
  "the notions of chemistry (99-learnchemistry.st)"
  chemistry [ ^self fromData: ChemCatalog notions subject: #chemistry ]
]

LearnTexts class extend [
  chemistryEntries [
    ^#(#(#'learn.form.smallest' 'with the smallest integer coefficients' 'avec les plus petits coefficients entiers')
       #(#'learn.form.coefficients' 'the coefficients of the equation' 'les coefficients de l''équation')
       #(#'learn.tutor.safety' 'I only suggest virtual experiments: this one is for a lab with a teacher.' 'Je ne propose que des expériences virtuelles : celle-ci se fait en laboratoire, avec un professeur.'))
  ]
  installChemistry [ self chemistryEntries do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)] ]
]

Eval [ LearnTexts installChemistry ]

"requires: Array Dictionary I18n KnowledgeGraph LearnError LearnRandom LearnTexts Object OrderedCollection PhysicsFigures PhysicsItem Set
  String Units VecLine VecPolyline VecRect VecScene VecStyle VecText Verdict WriteStream"
