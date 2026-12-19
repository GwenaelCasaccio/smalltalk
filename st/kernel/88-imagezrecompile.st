"Migration des images préservées, étape 5 (épique #70) : les méthodes d'une image, converties sans
 l'exécuter.

 - Recompilation croisée : la source d'une méthode de l'image est compilée par le compilateur de
   l'hôte (StCompiler) contre la classe de l'image (ses variables d'instance, ses variables de classe,
   les globales de l'image : ImageCrossCompiler), puis la CompiledMethod obtenue est recopiée en objets
   de la cible (littéraux, blocs, liaisons de l'image) et remplace l'ancienne dans la table de la classe.
 - Traduction (méthodes sans source) : les bytecodes d'une version du contrat à l'autre, par les noms
   (opcodes, primitives), avec les changements du code produit (SEND_SPECIAL, méthodes rapides).
 - Le runtime Lisp : l'image ne désigne aucune de ses fonctions (décision de l'étape 0 : primitives par
   numéro, traduites par leur nom ; jitState remis à l'import) : rien d'autre à relocaliser."

"liaison (Association) de l'image, vue par le compilateur de l'hôte : variable de classe ou globale"
Object subclass: ImageBinding [
  | address key |
  ImageBinding class >> address: a key: aString [ ^self new setAddress: a key: aString ]
  setAddress: a key: aString [ address := a. key := aString ]
  address [ ^address ]
  key [ ^key asSymbol ]
  printOn: aStream [ aStream nextPutAll: 'ImageBinding('; nextPutAll: key; nextPut: $) ]
]

"compilateur de l'hôte dont les noms viennent d'une classe de l'image : variables d'instance de la
 classe, variables de classe (chaîne des superclasses), globales de l'image ; un nom inconnu de l'image
 est une erreur (rien n'est créé)"
StCompiler subclass: ImageCrossCompiler [
  | editor targetClass bindings |
  ImageCrossCompiler class >> editor: anEditor class: c [ ^self new setEditor: anEditor class: c ]
  setEditor: anEditor class: c [ editor := anEditor. targetClass := c. bindings := Dictionary new. self strict: true ]
  reset: aClass [
    super reset: nil.
    "côté classe : les variables de la métaclasse (celles de Class et les variables d'instance de classe)"
    ivars := ((editor ivarNamesOf: targetClass) collect: [:n | n asSymbol]) asArray
  ]
  bindingAt: a [ ^bindings at: a ifAbsent: [bindings at: a put: (ImageBinding address: a key: (editor stringOf: (editor field: 1 of: a)))] ]
  classVarAt: aSymbol [
    | c |
    c := (editor isMetaclass: targetClass) ifTrue: [editor classField: 'this' of: targetClass] ifFalse: [targetClass].
    [c notNil] whileTrue: [| d |
      d := editor classField: 'cvars' of: c.
      d = editor nilAddress ifFalse: [
        (editor sizeOf: d) to: 1 by: -1 do: [:i | | a |
          a := editor field: i of: d.
          (editor stringOf: (editor field: 1 of: a)) = aSymbol asString ifTrue: [^self bindingAt: a]]].
      c := editor superclassOf: c].
    ^nil
  ]
  globalAssociation: aSymbol [
    | a |
    a := self classVarAt: aSymbol.
    a isNil ifFalse: [^a].
    a := editor globalAssociationNamed: aSymbol asString.
    a isNil ifFalse: [^self bindingAt: a].
    ^self fail: 'undeclared variable ' , aSymbol , ' in the image'
  ]
  isComponentClass: aClass [ ^false ]
]

ImageEditor extend [
  "--- recompilation croisée"
  "CompiledMethod de l'hôte compilée depuis aString contre la classe c de l'image"
  crossCompile: aString in: c [
    | node comp m |
    node := [StParser parseMethod: aString] on: StParseError do: [:e |
      ^self fail: (self nameOf: c) , ': parse error line ' , e line printString , ': ' , e messageText].
    comp := ImageCrossCompiler editor: self class: c.
    m := comp compileMethod: node in: nil install: false.
    m isNil ifTrue: [^self fail: (self nameOf: c) , ': ' , comp errorMessage].
    ^m
  ]
  "mot de la cible pour un littéral de l'hôte (objets recopiés, un seul par objet de l'hôte : seen)"
  export: x in: c seen: seen [
    | w |
    x isNil ifTrue: [^nilAddr].
    x == true ifTrue: [^trueAddr].
    x == false ifTrue: [^falseAddr].
    x class == SmallInteger ifTrue: [^self int: x].
    x class == SmallFloat64 ifTrue: [^ImageWords immediateFloat: (ImageWords bitsOf: x)].
    x class == Character ifTrue: [
      x value < 256 ifFalse: [^self fail: 'a Character literal above 255'].
      ^self field: x value + 1 of: (self rootNamed: 'st-chartab')].
    (x isKindOf: Symbol) ifTrue: [^self internSymbol: x asString].
    (x isKindOf: ImageBinding) ifTrue: [^x address].
    (seen includesKey: x) ifTrue: [^seen at: x].
    w := self exportObject: x in: c seen: seen.
    seen at: x put: w.
    ^w
  ]
  exportObject: x in: c seen: seen [
    | frozen |
    frozen := x isReadOnlyObject.
    x class == String ifTrue: [^self newObject: stringClass format: 1 contents: x frozen: frozen].
    x class == ByteArray ifTrue: [^self newObject: byteArrayClass format: 1 contents: (self stringFromBytes: x) frozen: frozen].
    x class == LargePositiveInteger ifTrue: [^self exportLarge: x class: 'cls-lpi'].
    x class == LargeNegativeInteger ifTrue: [^self exportLarge: x class: 'cls-lni'].
    x class == BoxedFloat64 ifTrue: [^self newObject: (self rootNamed: 'cls-boxedfloat') format: 2 contents: {ImageWords bitsOf: x} frozen: frozen].
    x class == Array ifTrue: [^self newObject: arrayClass format: 0 contents: (x collect: [:e | self export: e in: c seen: seen]) frozen: frozen].
    x class == CompiledMethod ifTrue: [^self exportMethod: x in: c seen: seen].
    (x isKindOf: Association) ifTrue: [
      "liaison de l'hôte (globale nommée par le compilateur, ex. Array des accolades) : celle de l'image"
      ^(self globalAssociationNamed: x key asString) ifNil: [self fail: 'no global ' , x key asString , ' in the image']].
    ^self fail: 'a literal that does not go into an image: a ' , x class name
  ]
  exportLarge: x class: aRoot [
    | s |
    s := String new: x digitLength.
    1 to: s size do: [:i | s at: i put: (Character value: (x digitAt: i))].
    ^self newObject: (self rootNamed: aRoot) format: 1 contents: s frozen: x isReadOnlyObject
  ]
  "la méthode (ou le bloc) de l'hôte en objets de la cible, de la classe c ; gelés comme le runtime
   les gèle à l'installation (méthode, bytecodes, littéraux, lignes, noms) ; rend son adresse"
  exportMethod: cm in: c seen: seen [
    | names vals |
    names := (contract layoutOf: 'CompiledMethod') at: 3.
    vals := names collect: [:n | | v |
      v := cm instVarAt: (names indexOf: n).
      n = 'literals' ifTrue: [self newObject: arrayClass format: 0 contents: (v collect: [:e | self export: e in: c seen: seen]) frozen: true]
      ifFalse: [n = 'bytecodes' ifTrue: [self newObject: byteArrayClass format: 1 contents: (self stringFromBytes: v) frozen: true]
      ifFalse: [n = 'selector' ifTrue: [v isNil ifTrue: [nilAddr] ifFalse: [self internSymbol: v asString]]
      ifFalse: [n = 'methodClass' ifTrue: [c]
      ifFalse: [(n = 'jitState' or: [n = 'source']) ifTrue: [nilAddr]
      ifFalse: [(n = 'lines' or: [n = 'tempNames']) ifTrue: [v isNil ifTrue: [nilAddr] ifFalse: [
          self newObject: arrayClass format: 0 contents: (v collect: [:e | self export: e in: c seen: seen]) frozen: true]]
      ifFalse: [self export: v in: c seen: seen]]]]]]].
    ^self newObject: methodClass format: 0 contents: vals frozen: true
  ]
  stringFromBytes: aByteArray [
    | s |
    s := String new: aByteArray size.
    s primReplaceFrom: 1 to: s size with: aByteArray startingAt: 1.
    ^s
  ]
  "méthode de l'image recompilée depuis sa source par le compilateur de l'hôte ; la nouvelle remplace
   l'ancienne dans la table de sa classe (même sélecteur) ; rend son adresse"
  recompile: aDesignator [ | d | d := self methodDesignated: aDesignator. ^self recompileMethod: (d at: 3) in: (d at: 1) ]
  recompileMethod: m in: c [
    | src cm new |
    src := self stringOf: (self methodField: 'source' of: m).
    src isNil ifTrue: [^self fail: 'the method ' , (self describeMethod: m) , ' has no source (translate it)'].
    cm := self crossCompile: src in: c.
    new := self exportMethod: cm in: c seen: IdentityDictionary new.
    "la source gardée est celle de l'image (même texte)"
    self at: (self methodField: 'source') of: new put: (self methodField: 'source' of: m).
    self replaceMethod: m by: new in: c.
    ^new
  ]
  "méthode compilée depuis aString dans la classe de ce nom (« X class » : côté classe), ajoutée ou à
   la place de celle de même sélecteur ; rend son adresse"
  compile: aString in: className [
    | c cm new old |
    c := self classNamed: className.
    cm := self crossCompile: aString in: c.
    new := self exportMethod: cm in: c seen: IdentityDictionary new.
    self at: (self methodField: 'source') of: new put: (self newObject: stringClass format: 1 contents: aString frozen: false).
    old := self methodOf: c named: cm selector.
    old isNil
      ifTrue: [self setMethods: ((self methodPairsOf: c) add: {self internSymbol: cm selector asString. new}; yourself) of: c]
      ifFalse: [self replaceMethod: old by: new in: c].
    self noteStep: 'compile ' , className asString , '>>' , cm selector.
    ^new
  ]
  replaceMethod: m by: new in: c [
    | d |
    d := self classField: 'methods' of: c.
    2 to: (self sizeOf: d) by: 2 do: [:i | (self field: i of: d) = m ifTrue: [
      self at: i of: d put: new.
      ^self moveActivationsFrom: m to: new]].
    ^self fail: 'the method ' , (self describeMethod: m) , ' is not in its class'
  ]

  "--- activations suspendues (étape 6) : contextes et fermetures d'une méthode remplacée. Si l'ancien
   code et le nouveau sont équivalents instruction par instruction (mêmes opérations, littéraux de même
   valeur, temporaires de même nom, sauts vers les mêmes instructions, blocs équivalents), chaque
   contexte passe au nouveau code : table ancien pc → nouveau pc (débuts d'instructions), table des
   emplacements (temporaires par leur nom ; la pile au-dessus suit) ; sinon les activations gardent
   l'ancienne version, qui vit jusqu'à leur fin (hors de la table de la classe). Rend le nombre
   d'activations passées au nouveau code."
  moveActivationsFrom: old to: new [
    | pairs n kept |
    (self codeOf: old) detect: [:x | (self activationsOf: x) notEmpty] ifNone: [^0].
    pairs := self codeIsCurrent ifTrue: [self align: old with: new into: OrderedCollection new] ifFalse: [nil].
    pairs isNil ifTrue: [
      kept := ((self codeOf: old) inject: 0 into: [:k :x | k + (self activationsOf: x) size]).
      self noteStep: 'kept ' , (self describeMethod: old) , ' for ' , kept printString , ' activations'.
      ^0].
    n := 0.
    pairs do: [:p | | acts |
      acts := self activationsOf: (p at: 1).
      acts do: [:a | self moveActivation: a pair: p. n := n + 1].
      activations removeKey: (p at: 1) ifAbsent: [nil].
      acts isEmpty ifFalse: [activations at: (p at: 2) put: acts]].
    n > 0 ifTrue: [self noteStep: 'moved ' , n printString , ' activations of ' , (self describeMethod: new)].
    ^n
  ]
  "contextes et fermetures, rangés par méthode (un parcours du tas, au premier besoin)"
  activationsOf: m [
    activations isNil ifTrue: [self collectActivations].
    ^activations at: m ifAbsent: [#()]
  ]
  collectActivations [
    | ctx mi bi |
    ctx := self rootNamed: 'cls-context'.
    mi := self slot: 'method' in: 'Context'. bi := self slot: 'method' in: 'BlockClosure'.
    activations := Dictionary new.
    (self instancesOf: (Set with: ctx with: (self rootNamed: 'cls-block'))) do: [:a | | m l |
      m := self field: ((self classOf: a) = ctx ifTrue: [mi] ifFalse: [bi]) of: a.
      l := activations at: m ifAbsent: [activations at: m put: OrderedCollection new].
      l add: a]
  ]
  slot: aName in: aClassName [ ^((contract layoutOf: aClassName) at: 3) indexOf: aName ]
  "le code de l'image est-il celui du contrat du runtime (celui que produit le compilateur) ?"
  codeIsCurrent [ ^(targetContract ifNil: [contract]) text = ImageContract current text ]
  "un contexte ou une fermeture de p (#(ancienne nouvelle pcs emplacements)) passe au nouveau code"
  moveActivation: a pair: p [
    | ctx nt0 nt1 words sp pc fixed |
    ctx := self rootNamed: 'cls-context'.
    (self classOf: a) = ctx ifFalse: [^self at: (self slot: 'method' in: 'BlockClosure') of: a put: (p at: 2)].
    fixed := ((contract layoutOf: 'Context') at: 3) size.
    pc := ImageWords smallIntegerValue: (self field: (self slot: 'pc' in: 'Context') of: a).
    pc := (p at: 3) at: pc ifAbsent: [^self fail: 'the context of ' , (self describeMethod: (p at: 1)) , ' is not at the start of an instruction'].
    nt0 := self temporariesOf: (p at: 1). nt1 := self temporariesOf: (p at: 2).
    sp := ImageWords smallIntegerValue: (self field: (self slot: 'sp' in: 'Context') of: a).
    (p at: 4) = (0 to: nt0 - 1) asArray
      ifTrue: [
        self at: (self slot: 'method' in: 'Context') of: a put: (p at: 2).
        self at: (self slot: 'pc' in: 'Context') of: a put: (self int: pc)]
      ifFalse: [
        "temporaires replacés par leur nom, pile décalée"
        words := (self fieldsOf: a) asArray copy.
        words at: (self slot: 'method' in: 'Context') put: (p at: 2).
        words at: (self slot: 'pc' in: 'Context') put: (self int: pc).
        words at: (self slot: 'sp' in: 'Context') put: (self int: sp - nt0 + nt1).
        words := (words copyFrom: 1 to: fixed) , ((1 to: nt1) collect: [:j | | i |
            i := (p at: 4) indexOf: j - 1.
            i = 0 ifTrue: [nilAddr] ifFalse: [words at: fixed + i]]) ,
          (words copyFrom: fixed + nt0 + 1 to: words size).
        words size < (fixed + nt1 + (self methodValue: 'stackSize' of: (p at: 2)))
          ifTrue: [words := words , ((1 to: fixed + nt1 + (self methodValue: 'stackSize' of: (p at: 2)) - words size) collect: [:j | nilAddr])].
        (self sizeOf: a) = words size
          ifTrue: [words doWithIndex: [:w :i | (self field: i of: a) = w ifFalse: [self at: i of: a put: w]]]
          ifFalse: [self move: a fields: words asArray]]
  ]
  methodValue: aName of: m [ ^ImageWords smallIntegerValue: (self methodField: aName of: m) ]
  temporariesOf: m [ ^(self methodValue: 'numArgs' of: m) + (self methodValue: 'numTemps' of: m) ]
  "instructions de m : #(pc nom opérandes)"
  instructionsOf: m [
    | bytes out k names |
    self opLengths.
    bytes := self bytesOf: (self methodField: 'bytecodes' of: m).
    out := OrderedCollection new.
    k := 1.
    [k <= bytes size] whileTrue: [| op len name |
      op := (bytes at: k) value.
      len := opLengths at: op ifAbsent: [^self fail: 'unknown opcode ' , op printString , ' in ' , (self describeMethod: m)].
      k + len - 1 > bytes size ifTrue: [^self fail: 'truncated code in ' , (self describeMethod: m)].
      name := ivarOps at: op.
      "adresse de saut sur deux octets (fetch16 : poids faible d'abord)"
      out add: {k - 1. name. (#('JUMP' 'JUMP_FALSE' 'JUMP_TRUE') includes: name)
        ifTrue: [{(bytes at: k + 1) value + ((bytes at: k + 2) value * 256)}]
        ifFalse: [(k + 1 to: k + len - 1) collect: [:j | (bytes at: j) value]]}.
      k := k + len].
    ^out
  ]
  "table des emplacements : indice (0…) du temporaire de a → indice dans b (par le nom ; sans noms,
   les mêmes places) ; nil si un nom manque"
  slotMapFrom: a to: b [
    | na nb ta tb |
    na := self temporariesOf: a. nb := self temporariesOf: b.
    (self methodValue: 'numArgs' of: a) = (self methodValue: 'numArgs' of: b) ifFalse: [^nil].
    ta := self tempNamesOf: a. tb := self tempNamesOf: b.
    (ta size = na and: [tb size = nb and: [ta asSet size = na and: [tb asSet size = nb]]])
      ifFalse: [^na = nb ifTrue: [(0 to: na - 1) asArray] ifFalse: [nil]].
    "les arguments ne bougent pas"
    1 to: (self methodValue: 'numArgs' of: a) do: [:i | (ta at: i) = (tb at: i) ifFalse: [^nil]].
    ^ta collect: [:n | (tb indexOf: n) - 1]
  ]
  tempNamesOf: m [
    | t |
    t := self methodField: 'tempNames' of: m.
    t = nilAddr ifTrue: [^#()].
    ^(self fieldsOf: t) collect: [:w | self stringOf: w]
  ]
  "pairs de méthodes (et blocs) équivalentes, avec leurs tables, ou nil"
  align: a with: b into: pairs [
    | ia ib slots pcs ixa ixb |
    ia := self instructionsOf: a. ib := self instructionsOf: b.
    ia size = ib size ifFalse: [^nil].
    slots := self slotMapFrom: a to: b.
    slots isNil ifTrue: [^nil].
    (slots includes: -1) ifTrue: [^nil].
    "temporaires replacés : seulement sans blocs (leurs PUSH_OUTER désignent les places d'avant)"
    (slots = (0 to: slots size - 1) asArray or: [(ia anySatisfy: [:x | (x at: 2) = 'PUSH_BLOCK']) not]) ifFalse: [^nil].
    ixa := Dictionary new. ixb := Dictionary new.
    ia doWithIndex: [:x :i | ixa at: (x at: 1) put: i].
    ib doWithIndex: [:x :i | ixb at: (x at: 1) put: i].
    ixa at: (self bytesOf: (self methodField: 'bytecodes' of: a)) size put: ia size + 1.
    ixb at: (self bytesOf: (self methodField: 'bytecodes' of: b)) size put: ib size + 1.
    pcs := Dictionary new.
    1 to: ia size do: [:i |
      (self instruction: (ia at: i) of: a matches: (ib at: i) of: b slots: slots jumps: ixa and: ixb into: pairs) ifFalse: [^nil].
      pcs at: ((ia at: i) at: 1) put: ((ib at: i) at: 1)].
    pcs at: (self bytesOf: (self methodField: 'bytecodes' of: a)) size put: (self bytesOf: (self methodField: 'bytecodes' of: b)) size.
    pairs add: {a. b. pcs. slots}.
    ^pairs
  ]
  instruction: x of: a matches: y of: b slots: slots jumps: ixa and: ixb into: pairs [
    | na oa ob sends |
    na := x at: 2. oa := x at: 3. ob := y at: 3.
    sends := #('SEND' 'SEND_SPECIAL').
    (na = (y at: 2) or: [(sends includes: na) and: [sends includes: (y at: 2)]]) ifFalse: [^false].
    (#('PUSH_LIT' 'PUSH_GLOBAL' 'STORE_GLOBAL') includes: na) ifTrue: [^self literal: oa first of: a equals: ob first of: b].
    (#('SEND' 'SEND_SPECIAL' 'SUPER_SEND' 'SEND_ARITH') includes: na) ifTrue: [
      ^(oa at: 2) = (ob at: 2) and: [self literal: oa first of: a equals: ob first of: b]].
    na = 'PUSH_BLOCK' ifTrue: [
      ^(self align: (self literalAt: oa first of: a) with: (self literalAt: ob first of: b) into: pairs) notNil].
    (#('PUSH_TEMP' 'STORE_TEMP') includes: na) ifTrue: [^oa first < slots size and: [(slots at: oa first + 1) = ob first]].
    (#('JUMP' 'JUMP_FALSE' 'JUMP_TRUE') includes: na) ifTrue: [
      ^(ixa at: oa first ifAbsent: [0]) = (ixb at: ob first ifAbsent: [-1])].
    ^oa = ob
  ]
  literalAt: i of: m [ ^self field: i + 1 of: (self methodField: 'literals' of: m) ]
  literal: i of: a equals: j of: b [ ^(self differenceOfValue: (self literalAt: i of: a) and: (self literalAt: j of: b) depth: 0) isNil ]

  "toutes les méthodes d'une classe et de sa métaclasse : recompilées (source) ou traduites (sans
   source, si un traducteur est donné) ; rend le nombre de méthodes recompilées"
  recompileClass: aName translator: aTranslatorOrNil [
    | c n |
    c := self classNamed: aName.
    n := 0.
    {c. self classOf: c} do: [:x |
      (self methodPairsOf: x) do: [:p |
        (self stringOf: (self methodField: 'source' of: (p at: 2))) isNil
          ifTrue: [aTranslatorOrNil isNil
            ifTrue: [self fail: 'the method ' , (self describeMethod: (p at: 2)) , ' has no source (translate it)']
            ifFalse: [aTranslatorOrNil translate: (p at: 2) in: self]]
          ifFalse: [self recompileMethod: (p at: 2) in: x. n := n + 1]]].
    self noteStep: 'recompile class ' , aName asString.
    ^n
  ]

  "--- traduction de tout le code (méthodes et blocs) du contrat de l'image au contrat aContract (par
   défaut celui du runtime) ; l'image écrite porte ce contrat ; rend le nombre de méthodes vues"
  translateCode [ ^self translateCodeTo: ImageContract current ]
  translateCodeTo: aContract [
    | tr ms |
    tr := ImageBytecodeTranslator from: contract to: aContract.
    targetContract := aContract.
    tr isIdentity ifTrue: [^0].
    ms := self instancesOf: (Set with: methodClass).
    ms do: [:m | tr translateOne: m in: self].
    self noteStep: 'translate code ' , contract version printString , ' ' , aContract version printString.
    ^ms size
  ]

  "--- comparaison de deux méthodes de l'image (nil : les mêmes ; sinon la première différence)"
  differenceBetween: a and: b [
    | names |
    names := (contract layoutOf: 'CompiledMethod') at: 3.
    ((self metaOf: a) \\ 256) = ((self metaOf: b) \\ 256) ifFalse: [^'header bits'].
    names doWithIndex: [:n :i | | d |
      (#('jitState' 'source') includes: n) ifFalse: [
        d := n = 'methodClass'
          ifTrue: [(self field: i of: a) = (self field: i of: b) ifTrue: [nil] ifFalse: ['different']]
          ifFalse: [self differenceOfValue: (self field: i of: a) and: (self field: i of: b) depth: 0].
        d isNil ifFalse: [^n , ': ' , d]]].
    ^nil
  ]
  differenceOfValue: x and: y depth: k [
    | cx |
    x = y ifTrue: [^nil].
    ((self isPointer: x) and: [self isPointer: y]) ifFalse: [^'values ' , x printString , ' and ' , y printString].
    k > 20 ifTrue: [^'too deep'].
    cx := self classOf: x.
    cx = (self classOf: y) ifFalse: [^'classes ' , (self nameOf: cx) , ' and ' , (self nameOf: (self classOf: y))].
    ((self metaOf: x) \\ 256) = ((self metaOf: y) \\ 256) ifFalse: [^'header bits of a ' , (self nameOf: cx)].
    cx = methodClass ifTrue: [^(self differenceBetween: x and: y) ifNotNil: [:d | 'block ' , d]].
    (cx = symbolClass or: [cx = assocClass]) ifTrue: [^'not the same ' , (self nameOf: cx)].
    (self formatOf: x) = 1 ifTrue: [^(self bytesOf: x) = (self bytesOf: y) ifTrue: [nil] ifFalse: ['bytes of a ' , (self nameOf: cx)]].
    (self sizeOf: x) = (self sizeOf: y) ifFalse: [^'sizes of a ' , (self nameOf: cx)].
    1 to: (self sizeOf: x) do: [:i |
      (self differenceOfValue: (self field: i of: x) and: (self field: i of: y) depth: k + 1) ifNotNil: [:d | ^'element ' , i printString , ' ' , d]].
    ^nil
  ]
]

"Traduction des bytecodes des méthodes d'une image, du contrat où elles ont été compilées (son texte)
 au contrat courant : opcodes et primitives par leur nom (un nom disparu : refus ; une primitive
 retirée, « retired N nom » : champ remis à 0, la méthode exécute son code de repli), puis le champ
 primitive des méthodes rapides quand l'une des versions n'en a pas (quick-kind du runtime). Un
 SEND_SPECIAL devient un SEND dans une version qui ne l'a pas (même effet) ; l'inverse n'est pas
 déduit des bytecodes (le compilateur garde SEND dans les cascades et les accolades) : la recompilation
 depuis les sources redonne le code du compilateur courant."
Object subclass: ImageBytecodeTranslator [
  | from to opMap lengths names primMap upgradeQuick downgradeQuick toOps quick |
  ImageBytecodeTranslator class >> from: oldContract [ ^self new setFrom: oldContract to: ImageContract current ]
  ImageBytecodeTranslator class >> from: oldContract to: newContract [ ^self new setFrom: oldContract to: newContract ]
  setFrom: a to: b [
    | newOps |
    from := a. to := b.
    newOps := Dictionary new.
    (to linesAt: 'opcode') do: [:l | newOps at: (l at: 3) put: {(l at: 2) asInteger. (l at: 4) asInteger}].
    "tableaux par opcode de départ (+ 1) : opcode d'arrivée, longueur de l'instruction, nom"
    opMap := Array new: 256. lengths := Array new: 256. names := Array new: 256.
    toOps := Dictionary new.
    newOps keysAndValuesDo: [:k :v | toOps at: k put: (v at: 1)].
    quick := (to linesAt: 'quick') isEmpty ifTrue: [nil] ifFalse: [(to linesAt: 'quick') first].
    (from linesAt: 'opcode') do: [:l | | n |
      n := newOps at: (l at: 3) ifAbsent: [nil].
      "contrat d'arrivée plus ancien, sans SEND_SPECIAL : un envoi ordinaire (même effet)"
      (n isNil and: [(l at: 3) = 'SEND_SPECIAL']) ifTrue: [n := newOps at: 'SEND' ifAbsent: [nil]].
      n notNil ifTrue: [
        (n at: 2) = (l at: 4) asInteger ifFalse: [^ImageMigrationError new signal: 'image: the opcode ' , (l at: 3) , ' changed its operands'].
        opMap at: (l at: 2) asInteger + 1 put: (n at: 1)].
      names at: (l at: 2) asInteger + 1 put: (l at: 3).
      lengths at: (l at: 2) asInteger + 1 put: 1 + ((l at: 4) asInteger = 3 ifTrue: [2] ifFalse: [(l at: 4) asInteger])].
    primMap := Dictionary new.
    (from linesAt: 'primitive') do: [:l | | p |
      p := (to linesAt: 'primitive') detect: [:x | (x at: 3) = (l at: 3)] ifNone: [nil].
      "retirée dans le contrat d'arrivée (retired N nom) : plus de primitive, le code de repli"
      (p isNil and: [(to linesAt: 'retired') anySatisfy: [:x | (x at: 3) = (l at: 3)]]) ifTrue: [p := #(nil '0')].
      primMap at: (l at: 2) asInteger put: (p isNil ifTrue: [nil] ifFalse: [(p at: 2) asInteger])].
    upgradeQuick := (from linesAt: 'quick') isEmpty and: [(to linesAt: 'quick') notEmpty].
    downgradeQuick := (from linesAt: 'quick') notEmpty and: [(to linesAt: 'quick') isEmpty]
  ]
  isIdentity [ ^from text = to text ]
  "traduit la méthode m de l'éditeur (et ses blocs) : bytecodes, primitive"
  translate: m in: anEditor [
    (anEditor codeOf: m) do: [:x | self translateOne: x in: anEditor]
  ]
  "une méthode ou un bloc (sélecteur nil) ; rien n'est retouché si rien ne change"
  translateOne: m in: e [
    | b bytes old k p q isMethod |
    b := e methodField: 'bytecodes' of: m.
    old := e bytesOf: b.
    bytes := old copy.
    isMethod := (e methodField: 'selector' of: m) ~= e nilAddress.
    k := 1.
    [k <= bytes size] whileTrue: [| op n len |
      op := (bytes at: k) value + 1.
      len := lengths at: op.
      len isNil ifTrue: [^e fail: 'unknown opcode ' , (op - 1) printString , ' in ' , (e describeMethod: m)].
      n := opMap at: op.
      n isNil ifTrue: [^e fail: 'the opcode ' , (names at: op) , ' does not exist any more (' , (e describeMethod: m) , ')'].
      n = (op - 1) ifFalse: [bytes at: k put: (Character value: n)].
      k := k + len].
    bytes = old ifFalse: [e bytesOf: b put: bytes].
    p := ImageWords smallIntegerValue: (e methodField: 'primitive' of: m).
    q := p.
    p > 0 ifTrue: [
      q := primMap at: p ifAbsent: [nil].
      q isNil ifTrue: [^e fail: 'the primitive ' , p printString , ' of ' , (e describeMethod: m) , ' does not exist any more']].
    (p = 0 and: [upgradeQuick and: [isMethod]]) ifTrue: [
      q := self quickKindOf: bytes nargs: (ImageWords smallIntegerValue: (e methodField: 'numArgs' of: m))].
    (p < 0 and: [downgradeQuick]) ifTrue: [q := 0].
    q = p ifFalse: [e at: (e methodField: 'primitive') of: m put: (e int: q)]
  ]
  opcode: aName [ ^toOps at: aName ]
  "champ primitive d'une méthode sans primitive : méthode rapide (quick-kind de 70-codegen), sinon 0"
  quickKindOf: bytes nargs: n [
    | q op0 op1 op2 size |
    q := quick.
    size := bytes size.
    op0 := (bytes at: 1) value.
    op1 := size > 1 ifTrue: [(bytes at: 2) value] ifFalse: [-1].
    op2 := size > 2 ifTrue: [(bytes at: 3) value] ifFalse: [-1].
    op0 = (self opcode: 'RETURN_SELF') ifTrue: [^(q at: 3) asInteger].
    (op0 = (self opcode: 'PUSH_SELF') and: [op1 = (self opcode: 'RETURN_TOP')]) ifTrue: [^(q at: 3) asInteger].
    (n = 0 and: [op0 = (self opcode: 'PUSH_IVAR') and: [op2 = (self opcode: 'RETURN_TOP')]]) ifTrue: [^(q at: 5) asInteger - op1].
    (op0 >= (self opcode: 'PUSH_NIL') and: [op0 <= (self opcode: 'PUSH_FALSE') and: [op1 = (self opcode: 'RETURN_TOP')]])
      ifTrue: [^(q at: 9) asInteger - (op0 - (self opcode: 'PUSH_NIL'))].
    (op0 = (self opcode: 'PUSH_LIT') and: [op2 = (self opcode: 'RETURN_TOP')]) ifTrue: [^(q at: 9) asInteger - (3 + op1)].
    (n = 1 and: [size >= 6 and: [op0 = (self opcode: 'PUSH_TEMP') and: [op1 = 0 and: [op2 = (self opcode: 'STORE_IVAR')
      and: [(bytes at: 5) value = (self opcode: 'POP') and: [(bytes at: 6) value = (self opcode: 'RETURN_SELF')]]]]]])
      ifTrue: [^(q at: 7) asInteger - (bytes at: 4) value].
    ^0
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Set OrderedCollection BoxedFloat64 ByteArray Character CompiledMethod Dictionary IdentityDictionary ImageContract ImageEditor ImageMigrationError ImageWords LargeNegativeInteger LargePositiveInteger Object SmallFloat64 SmallInteger StCompiler StParseError StParser String Symbol"
