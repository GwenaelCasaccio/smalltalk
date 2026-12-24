"Les types comme valeurs, étape 2 (#239) : générateurs tirés des types, réduction des
 contre-exemples, propriétés, fuzz des méthodes typées.

   (Arbitrary for: 'Array<Integer | nil>') sample: 100.
   Property forAll: 'String' check: [:s | s reverse reverse = s].
   Property forAll: #('Integer' 'Integer') check: [:a :b | a + b = (b + a)].
   MethodFuzzer new fuzz: Interval selector: #at: receiver: [1 to: 10]

 Générateurs : reproductibles par graine (TypeRandom, xorshift128), tailles croissantes d'une
 exécution à l'autre (taille : longueur des collections, grandeur des entiers ; les éléments
 prennent une taille moindre, la profondeur reste bornée). Cas limites tirés de temps en temps
 (0, -1, SmallInteger maxVal, maxVal + 1, '', #()). Une classe aux champs typés est construite par
 build: (#281) ; une autre classe peut répondre à arbitrary: aGeneration (rendre une instance) ;
 un protocole est servi par la première valeur d'une liste de types courants qui le fournit.
 Réduction (shrink:) guidée par le type : entiers vers 0, collections plus courtes, éléments
 réduits, membre nil d'une union, champs réduits par with: ; un candidat hors du type est écarté.
 Une propriété en échec (faux ou erreur) est réduite jusqu'à un contre-exemple minimal ;
 PropertyFailure donne la graine, l'exécution, la valeur d'origine et la valeur réduite."

Error subclass: ArbitraryError [ ]

"générateur déterministe (xorshift128 sur des mots de 32 bits)"
Object subclass: TypeRandom [
  | a b c d seed |
  TypeRandom class >> seed: anInteger [ ^self new seed: anInteger ]
  seed [ ^seed ]
  seed: anInteger [
    | x next |
    seed := anInteger.
    x := anInteger abs \\ 4294967296.
    next := [x := (x * 1103515245 + 12345) \\ 2147483648. x * 2 + (x bitShift: -30) bitAnd: 4294967295].
    a := next value. b := next value. c := next value. d := next value.
    (a bitOr: (b bitOr: (c bitOr: d))) = 0 ifTrue: [a := 1].
    1 to: 8 do: [:i | self nextWord]
  ]
  nextWord [
    | t |
    t := a bitXor: ((a bitShift: 11) bitAnd: 4294967295).
    a := b. b := c. c := d.
    d := (d bitXor: (d bitShift: -19)) bitXor: (t bitXor: (t bitShift: -8)).
    ^d
  ]
  "entier dans [low, high]"
  between: low and: high [ high < low ifTrue: [^low]. ^low + (self nextWord \\ (high - low + 1)) ]
  "vrai une fois sur n"
  oneIn: n [ ^(self between: 1 and: n) = 1 ]
  choose: aCollection [ ^aCollection at: (self between: 1 and: aCollection size) ]
  "flottant dans [0, 1)"
  next [ ^(self nextWord bitShift: -6) / 67108864.0 ]
]

"une génération : le hasard, la taille, la classe de self, les paramètres de type libres (any)"
Object subclass: Arbitrary [
  | type resolved random size selfClass params maxSize |
  "essais d'une valeur d'un type raffiné (étape 6)"
  Arbitrary class >> refinedBudget [ ^200 ]
  Arbitrary class >> for: aType [ ^self new setType: (TyType coerce: aType) ]
  setType: aType [
    type := aType.
    resolved := aType resolved.
    random := TypeRandom seed: 1.
    size := 10.
    maxSize := 30.
    params := #()
  ]
  type [ ^type ]
  random [ ^random ]
  seed: anInteger [ random := TypeRandom seed: anInteger ]
  size [ ^size ]
  size: n [ size := n ]
  maxSize: n [ maxSize := n ]
  selfClass: aClass [ selfClass := aClass. resolved selfClass: aClass ]
  "noms de paramètres de type (génériques d'une méthode) : any"
  params: names [ params := names asArray ]
  "n valeurs, tailles croissantes de 1 à maxSize"
  sample: n [ ^(1 to: n) collect: [:i | size := 1 + (i - 1 * maxSize // (n max: 1)). self generate] ]
  generate [ ^self generate: type size: size ]
  includes: v in: t [ ^resolved value: v in: t ]

  "type raffiné : valeurs de la base filtrées par le prédicat, au plus RefinedBudget essais (tailles
   variées) ; au-delà, ArbitraryError (prédicat trop rare : écrire un générateur, arbitrary:)"
  refined: t size: n [
    1 to: self class refinedBudget do: [:i | | v |
      v := self generate: t base size: (n + i - 1 min: maxSize).
      (t accepts: v) ifTrue: [^v]].
    ^ArbitraryError signal: 'aucune valeur de ' , t printString , ' en ' , self class refinedBudget printString , ' essais'
  ]
  "--- génération"
  generate: t size: n [
    t isRefined ifTrue: [^self refined: t size: n].
    (t isAny or: [t isUnknown]) ifTrue: [^self generate: (random choose: self anyTypes) size: n].
    t isNever ifTrue: [^ArbitraryError signal: 'never : aucune valeur'].
    t isNilType ifTrue: [^nil].
    t isUnion ifTrue: [^self generate: (random choose: t members) size: n].
    t isTuple ifTrue: [^t elementTypes collect: [:e | self generate: e size: n // 2]].
    t isBlockType ifTrue: [^self block: t size: n].
    t isMeta ifTrue: [^self classFor: t].
    (t isSelfType or: [t isInstanceType]) ifTrue: [
      selfClass isNil ifTrue: [^ArbitraryError signal: 'self sans classe'].
      ^self generate: (TyType named: selfClass name asString) size: n].
    t isProtocol ifTrue: [^self protocol: t size: n].
    t isRef ifTrue: [^self ref: t size: n].
    ^ArbitraryError signal: t printString , ' : pas de générateur'
  ]
  anyTypes [ ^#('Integer' 'String' 'nil' 'Boolean' 'Symbol' 'Float' 'Array<Integer>') collect: [:s | s asType] ]
  ref: t size: n [
    | c as name |
    name := t name.
    (params includes: name) ifTrue: [^self generate: TyType any size: n].
    c := resolved classOfRef: t.
    c isNil ifTrue: [^self protocol: (resolved protocolNamed: t) size: n].
    as := t typeArguments.
    c == UndefinedObject ifTrue: [^nil].
    (c == Boolean or: [c == True or: [c == False]]) ifTrue: [c == True ifTrue: [^true]. c == False ifTrue: [^false]. ^random oneIn: 2].
    c == SmallInteger ifTrue: [^self smallInteger: n].
    (c == LargePositiveInteger or: [c == LargeNegativeInteger]) ifTrue: [| v |
      v := SmallInteger maxVal + 1 + (random between: 0 and: n * 1000).
      ^c == LargePositiveInteger ifTrue: [v] ifFalse: [v negated - 1]].
    (c == Integer) ifTrue: [^self integer: n].
    c == Float ifTrue: [^self float: n].
    c == Fraction ifTrue: [^self fraction: n].
    (c == Number or: [c == Magnitude]) ifTrue: [^random choose: {self integer: n. self float: n. self fraction: n}].
    c == Character ifTrue: [^self character].
    c == Symbol ifTrue: [^self symbol: n].
    c == String ifTrue: [^self string: n].
    c == Object ifTrue: [^self generate: TyType any size: n].
    ((c == Dictionary or: [c inheritsFrom: Dictionary]) and: [as size = 2]) ifTrue: [^self dictionary: c keys: as first values: as last size: n].
    (c == Association and: [as size = 2]) ifTrue: [^(self generate: as first size: n // 2) -> (self generate: as last size: n // 2)].
    ((c inheritsFrom: Collection) and: [as size <= 1]) ifTrue: [
      ^self collection: c of: (as isEmpty ifTrue: [TyType any] ifFalse: [as first]) size: n].
    (c class canUnderstand: #arbitrary:) ifTrue: [^c arbitrary: self].
    (BuildShape of: c) fields notEmpty ifTrue: [^self instanceOf: c size: n].
    ^ArbitraryError signal: c name , ' : pas de générateur (champs typés ou arbitrary:)'
  ]
  smallInteger: n [
    (random oneIn: 10) ifTrue: [^random choose: {0. 1. -1. SmallInteger maxVal. SmallInteger minVal}].
    ^random between: n negated and: n
  ]
  integer: n [
    (random oneIn: 10) ifTrue: [^random choose: {0. 1. -1. SmallInteger maxVal. SmallInteger minVal. SmallInteger maxVal + 1. SmallInteger minVal - 1}].
    ^random between: n negated and: n
  ]
  float: n [
    (random oneIn: 10) ifTrue: [^random choose: #(0.0 1.0 -1.0 0.5)].
    ^(random next * 2 - 1) * n
  ]
  fraction: n [
    | d |
    d := random between: 2 and: (n max: 2).
    "k + r/d avec 0 < r < d : jamais un entier"
    ^((random between: n negated and: n) * d + (random between: 1 and: d - 1)) / d
  ]
  character [
    (random oneIn: 10) ifTrue: [^random choose: {Character value: 233. Character value: 32. $'. $"}].
    ^Character value: (random between: 97 and: 122)
  ]
  string: n [
    | k s |
    (random oneIn: 10) ifTrue: [^''].
    k := random between: 0 and: n.
    s := WriteStream on: String new.
    k timesRepeat: [| ch | ch := self character. ch value > 127 ifTrue: [s nextPutAll: 'é'] ifFalse: [s nextPut: ch]].
    ^s contents
  ]
  "symboles d'un petit alphabet (aucune croissance démesurée de la table des symboles)"
  symbol: n [
    | k s |
    k := random between: 1 and: ((n max: 1) min: 3).
    s := WriteStream on: String new.
    k timesRepeat: [s nextPut: (Character value: (random between: 97 and: 101))].
    ^s contents asSymbol
  ]
  collection: c of: et size: n [
    | k r |
    k := (random oneIn: 10) ifTrue: [0] ifFalse: [random between: 0 and: n].
    r := (1 to: k) collect: [:i | self generate: et size: n // 2].
    (c == Array or: [c == Collection or: [c == SequenceableCollection or: [c == ArrayedCollection]]]) ifTrue: [^r asArray].
    c == OrderedCollection ifTrue: [^r asOrderedCollection].
    ^[c new addAll: r; yourself] on: Error do: [:e | ArbitraryError signal: c name , ' : collection non constructible']
  ]
  dictionary: c keys: kt values: vt size: n [
    | d k |
    d := c new.
    k := random between: 0 and: n.
    k timesRepeat: [d at: (self generate: kt size: n // 2) put: (self generate: vt size: n // 2)].
    ^d
  ]
  "un bloc du bon nombre d'arguments (0 à 3) qui rend une valeur du type du résultat"
  block: t size: n [
    | r |
    r := self generate: t resultType size: n // 2.
    t argumentTypes size = 0 ifTrue: [^[r]].
    t argumentTypes size = 1 ifTrue: [^[:x | r]].
    t argumentTypes size = 2 ifTrue: [^[:x :y | r]].
    t argumentTypes size = 3 ifTrue: [^[:x :y :z | r]].
    ^ArbitraryError signal: t printString , ' : trop d''arguments'
  ]
  classFor: t [
    | c subs |
    t instanceType isRef ifFalse: [^ArbitraryError signal: t printString , ' : pas de générateur'].
    c := resolved classOfRef: t instanceType.
    c isNil ifTrue: [^ArbitraryError signal: t printString , ' : pas de générateur'].
    subs := ({c} , c allSubclasses asArray) reject: [:k | k isMeta].
    ^random choose: subs
  ]
  "un protocole : la première valeur d'un type courant qui le fournit"
  protocol: t size: n [
    #('Integer' 'String' 'Symbol' 'Array<Integer>' 'OrderedCollection<Integer>' 'Float' 'Character' 'Boolean' 'nil'
      'Dictionary<Symbol, Integer>' 'Set<Integer>') do: [:s | | v |
      v := self generate: s asType size: n.
      (resolved value: v in: t) ifTrue: [^v]].
    ^ArbitraryError signal: t printString , ' : aucune valeur courante ne fournit ce protocole'
  ]
  "une instance aux champs générés (build:) ; un invariant refusé fait recommencer (20 fois)"
  instanceOf: c size: n [
    | shape |
    shape := BuildShape of: c.
    20 timesRepeat: [| values r |
      values := Dictionary new.
      shape fields do: [:f |
        ((shape isRequired: f) or: [random oneIn: 2]) ifTrue: [values at: f put: (self generate: (shape typeOf: f) size: n // 2)]].
      r := [shape instanceWith: values] on: BuildError do: [:e | nil].
      r isNil ifFalse: [^r]].
    ^ArbitraryError signal: c name , ' : invariant jamais satisfait en 20 essais'
  ]

  "--- réduction : candidats plus simples, dans le type"
  shrink: v [ ^((self shrink: v as: type) select: [:x | self includes: x in: type]) asArray ]
  shrink: v as: t [
    | r k |
    "type raffiné : les réductions de la base qui satisfont encore le prédicat"
    t isRefined ifTrue: [^(self shrink: v as: t base) select: [:x | t accepts: x]].
    r := OrderedCollection new.
    t isUnion ifTrue: [
      (t includesNil and: [v notNil]) ifTrue: [r add: nil].
      t members do: [:m | (m isNilType not and: [self includes: v in: m]) ifTrue: [r addAll: (self shrink: v as: m)]].
      ^r].
    t isTuple ifTrue: [
      1 to: v size do: [:i | (self shrink: (v at: i) as: (t elementTypes at: i)) do: [:x | r add: (v copy at: i put: x; yourself)]].
      ^r].
    v isInteger ifTrue: [
      v = 0 ifTrue: [^r].
      r add: 0.
      "un négatif essaie son opposé : -1 et 1 se réduisent tous deux vers 1"
      v < 0 ifTrue: [r add: v negated].
      "vers 0 par moitiés, puis par petits pas (un minimum local d'un pas de 1 est franchi par 2, 3, 4)"
      v abs > 1 ifTrue: [r add: v abs // 2 * v sign].
      #(1 2 3 4) do: [:k | k <= v abs ifTrue: [r add: v - (k * v sign)]].
      k := v abs // 4.
      [k > 4] whileTrue: [r add: v - (k * v sign). k := k // 2].
      ^r asSet asArray asSortedCollection: [:x :y | x abs < y abs or: [x abs = y abs and: [x >= y]]]].
    v isFloat ifTrue: [v = 0.0 ifFalse: [r add: 0.0. r add: v truncated asFloat]. ^r].
    (v isString and: [v isSymbol not]) ifTrue: [^self shrinkSequence: v as: nil empty: ''].
    v isSymbol ifTrue: [v = #a ifFalse: [r add: #a]. ^r].
    v isCharacter ifTrue: [v = $a ifFalse: [r add: $a]. ^r].
    v == true ifTrue: [^{false}].
    (t isRef and: [v isKindOf: Dictionary]) ifTrue: [
      v keys do: [:k | r add: (v copy removeKey: k; yourself)].
      ^r].
    (t isRef and: [(v isKindOf: SequenceableCollection) and: [t typeArguments size <= 1]]) ifTrue: [
      ^self shrinkSequence: v as: (t typeArguments isEmpty ifTrue: [TyType any] ifFalse: [t typeArguments first]) empty: (v copyFrom: 1 to: 0)].
    (t isRef and: [(BuildShape of: v class) fields notEmpty]) ifTrue: [^self shrinkInstance: v].
    ^r
  ]
  "suites : vide, moitiés, un élément en moins, un élément réduit"
  shrinkSequence: v as: et empty: e [
    | r n |
    r := OrderedCollection new.
    n := v size.
    n = 0 ifTrue: [^r].
    r add: e.
    n > 1 ifTrue: [r add: (v copyFrom: 1 to: n // 2). r add: (v copyFrom: n // 2 + 1 to: n)].
    1 to: (n min: 32) do: [:i | r add: (v copyFrom: 1 to: i - 1) , (v copyFrom: i + 1 to: n)].
    et isNil
      ifTrue: [1 to: (n min: 32) do: [:i | (v at: i) = $a ifFalse: [r add: (v copy at: i put: $a; yourself)]]]
      ifFalse: [1 to: (n min: 32) do: [:i | (self shrink: (v at: i) as: et) do: [:x | r add: (v copy at: i put: x; yourself)]]].
    ^r
  ]
  shrinkInstance: v [
    | shape r values |
    shape := BuildShape of: v class.
    r := OrderedCollection new.
    values := shape valuesOf: v.
    shape fields do: [:f |
      (self shrink: (values at: f) as: (shape typeOf: f)) do: [:x |
        ([v with: [:b | b set: f to: x]] on: BuildError do: [:e | nil]) ifNotNil: [:w | r add: w]]].
    ^r
  ]
]

"une propriété fausse : graine, numéro de l'exécution, valeurs d'origine et réduites, erreur éventuelle"
Error subclass: PropertyFailure [
  | seed run original shrunk error steps |
  PropertyFailure class >> seed: s run: n original: o shrunk: m error: e steps: k [ ^self new setSeed: s run: n original: o shrunk: m error: e steps: k ]
  setSeed: s run: n original: o shrunk: m error: e steps: k [
    seed := s. run := n. original := o. shrunk := m. error := e. steps := k.
    self messageText: 'propriété fausse (graine ' , s printString , ', exécution ' , n printString , ') pour '
      , (PropertyFailure describe: m) , (e isNil ifTrue: [''] ifFalse: [' : ' , e class name , ' ' , (e messageText ifNil: [''])])
      , ' ; avant réduction : ' , (PropertyFailure describe: o)
  ]
  PropertyFailure class >> describe: args [ ^args size = 1 ifTrue: [args first printString] ifFalse: [args printString] ]
  seed [ ^seed ]
  run [ ^run ]
  "arguments d'origine et réduits (tableaux)"
  original [ ^original ]
  counterexample [ ^shrunk ]
  error [ ^error ]
  "pas de réduction faits"
  shrinkSteps [ ^steps ]
]

"une propriété vérifiée sur des valeurs générées : forAll: types check: aBlock"
Object subclass: Property [
  | generators runs seed block maxShrinks |
  Property class >> forAll: types [ ^self new setTypes: types ]
  "vérifie tout de suite (100 exécutions, graine 1) ; PropertyFailure si elle est fausse"
  Property class >> forAll: types check: aBlock [ ^(self forAll: types) check: aBlock ]
  Property class >> forAll: types seed: n check: aBlock [ ^(self forAll: types) seed: n; check: aBlock ]
  setTypes: types [
    | ts |
    ts := (types isString or: [types isKindOf: TyType]) ifTrue: [{types}] ifFalse: [types asArray].
    generators := ts collect: [:t | Arbitrary for: t].
    runs := 100. seed := 1. maxShrinks := 1000
  ]
  runs: n [ runs := n ]
  seed: n [ seed := n ]
  seed [ ^seed ]
  generators [ ^generators ]
  maxShrinks: n [ maxShrinks := n ]
  "faux ou erreur : un échec (nil si la propriété tient)"
  failureOf: args [
    | r |
    r := [block valueWithArguments: args] on: Error do: [:e | ^e].
    ^r == false ifTrue: [#false] ifFalse: [nil]
  ]
  check: aBlock [
    block := aBlock.
    aBlock numArgs = generators size ifFalse: [^ArbitraryError signal: 'le bloc prend ' , aBlock numArgs printString , ' arguments, il y a ' , generators size printString , ' types'].
    generators doWithIndex: [:g :i | g seed: seed * 7919 + i].
    1 to: runs do: [:n | | args f |
      args := generators collect: [:g | g size: 1 + (n - 1 * 30 // (runs max: 1)). g generate].
      f := self failureOf: args.
      f isNil ifFalse: [^self fail: args run: n failure: f]].
    ^true
  ]
  "réduction gloutonne : premier candidat plus simple qui échoue encore"
  fail: args run: n failure: f [
    | cur fail steps progress |
    cur := args. fail := f. steps := 0. progress := true.
    [progress and: [steps < maxShrinks]] whileTrue: [
      progress := false.
      1 to: cur size do: [:i |
        progress ifFalse: [
          ((generators at: i) shrink: (cur at: i)) do: [:x |
            (progress or: [steps >= maxShrinks]) ifFalse: [| next g |
              steps := steps + 1.
              next := cur copy at: i put: x; yourself.
              g := self failureOf: next.
              g isNil ifFalse: [cur := next. fail := g. progress := true]]]]]].
    ^(PropertyFailure seed: seed run: n original: args shrunk: cur error: (fail == #false ifTrue: [nil] ifFalse: [fail]) steps: steps) signal
  ]
]

"fuzz d'une méthode typée : arguments générés selon sa signature déclarée ; constats : message non
 compris, résultat hors du type déclaré (et toute erreur avec reportErrors: true), réduits"
Object subclass: MethodFuzzer [
  | runs seed reportErrors findings |
  MethodFuzzer class >> new [ ^super new init ]
  init [ runs := 100. seed := 1. reportErrors := false. findings := OrderedCollection new ]
  runs: n [ runs := n ]
  seed: n [ seed := n ]
  reportErrors: aBoolean [ reportErrors := aBoolean ]
  "signature déclarée de sel pour aClass (pragmas, déclarations), nil sinon"
  sigOf: sel in: aClass [ ^(TypedBoundary named: 'fuzz') declaredSigOf: sel asSymbol for: aClass ]
  "constats (tableaux {sélecteur. arguments réduits. description}) ; le receveur vient de
   aBlock (un bloc sans argument), sinon d'un générateur de la classe"
  fuzz: aClass selector: sel receiver: aBlock [
    | sig gens rcv |
    sig := self sigOf: sel in: aClass.
    sig isNil ifTrue: [^ArbitraryError signal: aClass name , '>>' , sel , ' : pas de signature déclarée'].
    gens := sig args collect: [:t | (Arbitrary for: t) params: sig paramNames; selfClass: aClass instanceClass; yourself].
    gens doWithIndex: [:g :i | g seed: seed * 7919 + i].
    rcv := aBlock ifNil: [| g | g := (Arbitrary for: (TyType named: aClass instanceClass name asString)) seed: seed; yourself. [g generate]].
    1 to: runs do: [:n | | args f |
      gens do: [:g | g size: 1 + (n - 1 * 30 // (runs max: 1))].
      args := gens collect: [:g | g generate].
      f := self problemOf: sel args: args receiver: rcv result: sig result class: aClass.
      f isNil ifFalse: [
        findings add: {sel. self shrink: args gens: gens selector: sel receiver: rcv result: sig result class: aClass. f}.
        ^findings asArray]].
    ^findings asArray
  ]
  fuzz: aClass selector: sel [ ^self fuzz: aClass selector: sel receiver: nil ]
  findings [ ^findings asArray ]
  problemOf: sel args: args receiver: rcvBlock result: rt class: aClass [
    | r rcv |
    rcv := rcvBlock value.
    r := [rcv perform: sel withArguments: args] on: Error do: [:e |
      (e isKindOf: MessageNotUnderstood) ifTrue: [^'message non compris : ' , e messageText].
      reportErrors ifTrue: [^e class name , ' : ' , (e messageText ifNil: [''])].
      ^nil].
    ([rt includes: r self: rcv class] on: TypeNameError do: [:e | true]) ifFalse: [
      ^'résultat hors du type ' , rt printString , ' : ' , (TypeConformance describeValue: r)].
    ^nil
  ]
  shrink: args gens: gens selector: sel receiver: rcv result: rt class: aClass [
    | cur progress steps |
    cur := args. progress := true. steps := 0.
    [progress and: [steps < 500]] whileTrue: [
      progress := false.
      1 to: cur size do: [:i |
        progress ifFalse: [
          ((gens at: i) shrink: (cur at: i)) do: [:x |
            (progress or: [steps >= 500]) ifFalse: [| next |
              steps := steps + 1.
              next := cur copy at: i put: x; yourself.
              (self problemOf: sel args: next receiver: rcv result: rt class: aClass) isNil ifFalse: [cur := next. progress := true]]]]]].
    ^cur
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ArrayedCollection Association Boolean BuildError BuildShape Character Collection
  Dictionary Error False Float Fraction Integer LargeNegativeInteger LargePositiveInteger Magnitude MessageNotUnderstood
  Number Object OrderedCollection SequenceableCollection SmallInteger String Symbol True TyType TypeConformance
  TypeNameError TypedBoundary UndefinedObject WriteStream"
