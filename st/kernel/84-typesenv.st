"Typage structurel graduel, étape 3 : environnement de types et relation « assignable à ».
 TypeEnvironment connaît des classes (TyClassInfo : superclasse avec ses arguments, paramètres de
 type, types des variables d'instance, signatures des deux côtés) et des protocoles nommés
 (TyProtocolInfo : paramètres, signatures). Un environnement « vivant » (TypeEnvironment live)
 prend en plus la hiérarchie et les messages compris des classes du système qui tourne : un message
 compris mais non déclaré a la signature any. Les noms d'un type se résolvent dans l'ordre :
 paramètre de type de la portée (TyContext), protocole, classe.
 Assignable (isAssignable:to:in:), comme TypeScript : any des deux côtés et never à gauche
 passent ; unknown n'accepte que unknown/any ; nil strict (seulement vers nil, une union qui le
 contient, UndefinedObject) ; union à gauche : chaque membre, à droite : un membre ; self seulement
 vers self (ou sa classe) ; paramètre de type opaque (seulement vers lui-même) ; blocs : même arité,
 arguments contravariants, résultat covariant ; classe vers classe : héritage (arguments des
 génériques covariants), sinon structurel si la classe cible déclare des signatures (toutes
 fournies, compatibles) ; protocole : structurel (signatures : même arité, arguments bivariants
 comme les méthodes de TypeScript, résultat covariant) ; protocoles récursifs : une comparaison en
 cours est supposée vraie."

"une classe connue de l'environnement"
Object subclass: TyClassInfo [
  | name superRef params ivars instSigs classSigs liveClass bounds strict initStrict lateInits |
  TyClassInfo class >> named: aString [ ^self new setName: aString ]
  setName: aString [
    name := aString asString. params := #(). ivars := Dictionary new.
    instSigs := Dictionary new. classSigs := Dictionary new
  ]
  name [ ^name ]
  "superclasse : TyRef (arguments exprimés par les paramètres de la classe), nil pour une racine"
  superRef [ ^superRef ]
  superRef: aRef [ superRef := aRef ]
  params [ ^params ]
  "noms, ou TyParam (bornes gardées : paramParams)"
  params: someParams [
    bounds := Dictionary new.
    params := someParams asArray collect: [:p |
      (p isKindOf: TyParam) ifTrue: [p bound isNil ifFalse: [bounds at: p name put: p bound]. p name] ifFalse: [p asString]]
  ]
  "paramètres avec leurs bornes (TyParam)"
  paramParams [ ^params collect: [:n | TyParam name: n bound: (bounds isNil ifTrue: [nil] ifFalse: [bounds at: n ifAbsent: [nil]])] ]
  ivars [ ^ivars ]
  sigs: meta [ ^meta ifTrue: [classSigs] ifFalse: [instSigs] ]
  liveClass [ ^liveClass ]
  liveClass: aClass [ liveClass := aClass ]
  "mode strict (<typeStrict> dans classTypes, ou env strict:) : pas de any implicite"
  strict [ ^strict == true ]
  strict: aBoolean [ strict := aBoolean ]
  "le nil (épique #280) : <initStrict> dans classTypes (ou le mode strict) : les variables déclarées
   sans | nil sont affectées par tous les constructeurs, et une variable qui ne l'est pas peut être
   nil quand on la lit ; <lateInit: #x> : x est affectée ailleurs que par les constructeurs (comme
   x!: T en TypeScript, lateinit en Kotlin) et lue comme son type"
  initStrict [ ^initStrict == true ]
  initStrict: aBoolean [ initStrict := aBoolean ]
  lateInits [ ^lateInits ifNil: [lateInits := Set new] ]
  declaredSigFor: aSymbol meta: meta [ ^(self sigs: meta) at: aSymbol asSymbol ifAbsent: [nil] ]
  printOn: aStream [ aStream nextPutAll: 'TyClassInfo('; nextPutAll: name; nextPutAll: ')' ]
]

Object subclass: TyProtocolInfo [
  | name params protocol |
  TyProtocolInfo class >> named: aString params: names protocol: aProtocol [ ^self new setName: aString params: names protocol: aProtocol ]
  setName: aString params: names protocol: aProtocol [ name := aString asString. params := names asArray collect: [:n | n asString]. protocol := aProtocol ]
  name [ ^name ]
  params [ ^params ]
  protocol [ ^protocol ]
]

"portée d'une vérification : type de self (TyRef de la classe en cours) et paramètres de type
 visibles (noms), opaques"
Object subclass: TyContext [
  | selfType params bounds |
  TyContext class >> new [ ^super new setSelfType: nil params: #() ]
  "params : noms ou TyParam (avec borne)"
  TyContext class >> selfType: aType params: someParams [ ^super new setSelfType: aType params: someParams ]
  setSelfType: aType params: someParams [
    selfType := aType.
    bounds := Dictionary new.
    params := someParams asArray collect: [:p |
      (p isKindOf: TyParam)
        ifTrue: [p bound isNil ifFalse: [bounds at: p name put: p bound]. p name]
        ifFalse: [p asString]]
  ]
  selfType [ ^selfType ]
  params [ ^params ]
  isParam: aString [ ^params includes: aString ]
  "borne d'un paramètre (nil : aucune)"
  boundOf: aString [ ^bounds at: aString ifAbsent: [nil] ]
  withParams: someParams [
    | c |
    c := TyContext selfType: selfType params: someParams.
    ^TyContext selfType: selfType params: (params collect: [:n | TyParam name: n bound: (self boundOf: n)]) , (c params collect: [:n | TyParam name: n bound: (c boundOf: n)])
  ]
]

Object subclass: TypeEnvironment [
  | classes protocols live assuming annotated annotationSigs inferred inferring inferOff implementors selectorIndex subclassIndex indexStamps indexGeneration subtreeSizes stats checks depFrames changeLog changeSerial loadingAnnotations cacheOff keyMemo declaredOnly typeFacts strictPackages undeclaredSig refreshingFacts initCensus initStrictPackages |
  Standard := nil.
  TypeEnvironment class >> new [ ^super new init ]
  "environnement sur le système qui tourne (hiérarchie, messages compris) ; sans déclarations"
  TypeEnvironment class >> live [ ^self new useLiveClasses: true; yourself ]
  init [ classes := Dictionary new. protocols := Dictionary new. live := false. assuming := Set new ]
  useLiveClasses: aBoolean [ live := aBoolean ]
  "mesures (TypeStats, 94-typestats.st) : nil hors d'une mesure, les relevés du vérificateur ne
   coûtent alors qu'un test"
  stats [ ^stats ]
  stats: aTypeStats [ stats := aTypeStats ]
  usesLiveClasses [ ^live ]

  "--- déclarations"
  "classe (crée ou complète) : superclasse écrite comme un type ('Object', 'Collection<T>'), paramètres"
  declareClass: aName superclass: superString params: names [
    | info |
    info := self ensureClass: aName.
    info superRef: (superString isNil ifTrue: [nil] ifFalse: [TypeParser parse: superString]).
    info params: names.
    self declarationsChanged.
    ^info
  ]
  declareClass: aName params: names [ (self ensureClass: aName) params: names. self declarationsChanged. ^self classInfo: aName ]
  "signature écrite d'un message du côté instance (meta : côté classe)"
  declare: sigString in: aName [ ^self declare: sigString in: aName meta: false ]
  "déclaration à part : un pragma du code (annotation) l'emporte"
  declare: sigString in: aName meta: meta [
    | s |
    s := TypeParser parseSignature: sigString.
    (self isAnnotated: s selector in: aName meta: meta) ifTrue: [^s].
    ^self declareSig: s in: aName meta: meta
  ]
  isAnnotated: aSymbol in: aName meta: meta [
    annotationSigs isNil ifTrue: [^false].
    ^(annotationSigs at: aName asString ifAbsent: [#()]) anySatisfy: [:p | (p at: 1) = meta and: [(p at: 2) == aSymbol]]
  ]
  "mode strict (épique #214, étape 3) : une classe, ou toutes celles d'un paquet (catégorie)"
  strict: aName [ (self ensureClass: aName asString) strict: true. self declarationsChanged ]
  strictPackage: aString [ self strictPackages add: aString asString. self declarationsChanged ]
  strictPackages [ ^strictPackages ifNil: [strictPackages := Set new] ]
  "le nil : vérifications de l'initialisation (épique #280) pour la classe ; le mode strict les comprend"
  isInitStrict: aName [
    | info c |
    info := self classInfo: aName asString.
    (info notNil and: [info initStrict]) ifTrue: [^true].
    (initStrictPackages notNil and: [initStrictPackages notEmpty]) ifTrue: [
      c := self liveClassNamed: aName asString.
      (c notNil and: [initStrictPackages includes: (c category ifNil: [''])]) ifTrue: [^true]].
    ^self isStrict: aName
  ]
  initStrict: aName [ (self ensureClass: aName asString) initStrict: true. self declarationsChanged ]
  "toutes les classes d'un paquet (catégorie), comme strictPackage: pour le mode strict"
  initStrictPackage: aString [ self initStrictPackages add: aString asString. self declarationsChanged ]
  initStrictPackages [ ^initStrictPackages ifNil: [initStrictPackages := Set new] ]
  "x est-elle déclarée affectée plus tard (<lateInit:>) dans aName ou une superclasse ?"
  isLateInit: x in: aName [
    | cur seen |
    cur := aName asString.
    seen := Set new.
    [cur notNil and: [(seen includes: cur) not]] whileTrue: [| info |
      seen add: cur.
      info := self classInfo: cur.
      info isNil ifTrue: [^false].
      (info lateInits includes: x asString) ifTrue: [^true].
      cur := info superRef isNil ifTrue: [nil] ifFalse: [info superRef name]].
    ^false
  ]
  isStrict: aName [
    | info c |
    info := self classInfo: aName asString.
    (info notNil and: [info strict]) ifTrue: [^true].
    (strictPackages isNil or: [strictPackages isEmpty]) ifTrue: [^false].
    c := self liveClassNamed: aName asString.
    ^c notNil and: [strictPackages includes: (c category ifNil: [''])]
  ]
  declareSig: aSig in: aName meta: meta [ ((self ensureClass: aName) sigs: meta) at: aSig selector put: aSig. self declarationsChanged. ^aSig ]
  declareIvar: ivarName type: typeString in: aName [
    | t |
    t := (self ensureClass: aName) ivars at: ivarName asString put: (TypeParser parse: typeString).
    self declarationsChanged.
    ^t
  ]
  "protocole nommé : `{ … }` écrit, paramètres"
  declareProtocol: aName params: names type: aString [
    | t |
    t := TypeParser parse: aString.
    t isProtocol ifFalse: [^TypeSyntaxError new signal: 'protocol expected: ' , aString].
    protocols at: aName asString put: (TyProtocolInfo named: aName params: names protocol: t).
    self declarationsChanged.
    ^protocols at: aName asString
  ]
  ensureClass: aName [
    | n |
    n := aName asString.
    ^classes at: n ifAbsent: [| info |
      info := self newInfoFor: n.
      classes at: n put: info.
      "les pragmas de typage d'une classe vivante servent à tous ses appelants"
      (info liveClass notNil and: [self respondsTo: #loadAnnotationsOf:]) ifTrue: [self loadAnnotationsOf: info liveClass].
      info]
  ]
  newInfoFor: aName [
    | info c |
    info := TyClassInfo named: aName.
    c := self liveClassNamed: aName.
    c isNil ifFalse: [
      info liveClass: c.
      c superclass isNil ifFalse: [info superRef: (TyRef name: c superclass name asString args: #())]].
    ^info
  ]
  liveClassNamed: aName [
    | c k |
    live ifFalse: [^nil].
    "le symbole global d'abord : dans un vat léger qui a sa table, asSymbol rendrait le sien"
    k := Symbol globalNamed: aName asString.
    c := Smalltalk at: k ifAbsent: [| v | v := aName asString asSymbol. v == k ifTrue: [nil] ifFalse: [Smalltalk at: v ifAbsent: [nil]]].
    ^(c notNil and: [c isKindOf: Behavior]) ifTrue: [c] ifFalse: [nil]
  ]

  "--- noms"
  classInfo: aName [
    | n i |
    n := aName asString.
    i := classes at: n ifAbsent: [nil].
    i isNil ifFalse: [^i].
    (self liveClassNamed: n) isNil ifTrue: [^nil].
    ^self ensureClass: n
  ]
  protocolInfo: aName [ ^protocols at: aName asString ifAbsent: [nil] ]
  isClassName: aName [ ^(self classInfo: aName) notNil ]
  isProtocolName: aName [ ^(self protocolInfo: aName) notNil ]
  "noms inconnus d'un type (ni paramètre de la portée, ni protocole, ni classe)"
  unknownNamesIn: aType in: aContext [ | r | r := OrderedCollection new. self collectUnknown: aType in: aContext into: r. ^r asArray ]
  collectUnknown: t in: ctx into: r [
    t isRef ifTrue: [
      ((ctx isParam: t name) or: [(self isProtocolName: t name) or: [self isClassName: t name]])
        ifFalse: [(r includes: t name) ifFalse: [r add: t name]].
      t args do: [:a | self collectUnknown: a in: ctx into: r]].
    t isMeta ifTrue: [self collectUnknown: t instanceType in: ctx into: r].
    t isUnion ifTrue: [t members do: [:m | self collectUnknown: m in: ctx into: r]].
    t isBlockType ifTrue: [t args do: [:a | self collectUnknown: a in: ctx into: r]. self collectUnknown: t result in: ctx into: r].
    t isProtocol ifTrue: [t sigs do: [:s | s args do: [:a | self collectUnknown: a in: ctx into: r]. self collectUnknown: s result in: ctx into: r]]
  ]

  "--- substitution des paramètres de type (Dictionary nom -> type) ; self remplacé si selfType"
  subst: t with: bindings [ ^self subst: t with: bindings selfType: nil ]
  subst: t with: bindings selfType: selfType [
    t isSelfType ifTrue: [^selfType ifNil: [t]].
    t isInstanceType ifTrue: [^selfType isNil ifTrue: [t] ifFalse: [selfType isMeta ifTrue: [selfType instanceType] ifFalse: [selfType]]].
    t isTuple ifTrue: [^TyTuple elements: (t elements collect: [:e | self subst: e with: bindings selfType: selfType])].
    t isRef ifTrue: [
      (t args isEmpty and: [bindings includesKey: t name]) ifTrue: [^bindings at: t name].
      ^TyRef name: t name args: (t args collect: [:a | self subst: a with: bindings selfType: selfType])].
    t isMeta ifTrue: [^TyMeta of: (self subst: t instanceType with: bindings selfType: selfType)].
    t isUnion ifTrue: [^TyType union: (t members collect: [:m | self subst: m with: bindings selfType: selfType])].
    t isBlockType ifTrue: [^TyBlock args: (t args collect: [:a | self subst: a with: bindings selfType: selfType]) result: (self subst: t result with: bindings selfType: selfType)].
    t isProtocol ifTrue: [^TyProtocol sigs: (t sigs collect: [:s | self substSig: s with: bindings selfType: selfType])].
    ^t
  ]
  substSig: s with: someBindings selfType: selfType [
    | bindings |
    bindings := someBindings.
    s isGeneric ifTrue: [
      "les paramètres de la méthode masquent ceux de la classe"
      bindings := Dictionary new.
      someBindings keysAndValuesDo: [:k :v | (s paramNames includes: k) ifFalse: [bindings at: k put: v]]].
    ^TySig params: (s params collect: [:p | p bound isNil ifTrue: [p] ifFalse: [TyParam name: p name bound: (self subst: p bound with: bindings selfType: selfType)]])
      selector: s selector
      args: (s args collect: [:a | self subst: a with: bindings selfType: selfType])
      result: (self subst: s result with: bindings selfType: selfType)
  ]
  "--- génériques de méthode : inférence des paramètres d'après les types réels"
  "ajoute à bindings ce que l'on apprend en confrontant le type réel a au type écrit f"
  infer: a against: f params: names into: bindings [
    | ps |
    a isAny ifTrue: [^self].
    (f isRef and: [f args isEmpty and: [names includes: f name]]) ifTrue: [
      bindings at: f name put: (TyType union: {bindings at: f name ifAbsent: [TyType never]. a}).
      ^self].
    f isUnion ifTrue: [
      ps := f members select: [:m | (self isParam: m in: names) or: [m isMeta and: [self isParam: m instanceType in: names]]].
      ps size = 1 ifTrue: [| others rest |
        others := f members reject: [:m | m == ps first].
        rest := a members reject: [:m | others anySatisfy: [:o | self isAssignable: m to: o]].
        rest isEmpty ifFalse: [self infer: (TyType union: rest) against: ps first params: names into: bindings]].
      ^self].
    "E class (étape 5 de #214) : le paramètre pris de la classe passée (on: ZeroDivide do: [:e | …])"
    (f isMeta and: [a isMeta]) ifTrue: [^self infer: a instanceType against: f instanceType params: names into: bindings].
    (f isBlockType and: [a isBlockType and: [f numArgs = a numArgs]]) ifTrue: [
      1 to: f numArgs do: [:i | self infer: (a args at: i) against: (f args at: i) params: names into: bindings].
      self infer: a result against: f result params: names into: bindings.
      ^self].
    (f isRef and: [a isRef and: [f args notEmpty]]) ifTrue: [| cur seen |
      cur := a.
      seen := Set new.
      [cur notNil and: [cur name ~= f name and: [(seen includes: cur name) not]]] whileTrue: [| info |
        seen add: cur name.
        info := self classInfo: cur name.
        cur := (info isNil or: [info superRef isNil]) ifTrue: [nil] ifFalse: [self subst: info superRef with: (self bindings: info params to: cur args)]].
      (cur notNil and: [cur name = f name]) ifTrue: [
        1 to: (f args size min: cur args size) do: [:i | self infer: (cur args at: i) against: (f args at: i) params: names into: bindings]]]
  ]
  isParam: t in: names [ ^t isRef and: [t args isEmpty and: [names includes: t name]] ]
  "signature d'une méthode générique pour ces liaisons (paramètres non liés : any)"
  instantiate: aSig with: bindings [
    | b |
    b := Dictionary new.
    "un paramètre lié à un type qui ne respecte pas sa borne prend la borne : l'argument sera signalé"
    aSig params do: [:p | | t |
      t := bindings at: p name ifAbsent: [TyType any].
      (p bound notNil and: [(self isAssignable: t to: p bound) not]) ifTrue: [t := p bound].
      b at: p name put: t].
    ^TySig selector: aSig selector
      args: (aSig args collect: [:t | self subst: t with: b])
      result: (self subst: aSig result with: b)
  ]
  "remplace les paramètres de la méthode encore libres par any (types attendus d'un bloc)"
  partial: aType params: names with: bindings [
    | b |
    b := Dictionary new.
    names do: [:n | b at: n put: (bindings at: n ifAbsent: [TyType any])].
    ^self subst: aType with: b
  ]
  "paramètres -> arguments (manquants : any)"
  bindings: names to: args [
    | d |
    d := Dictionary new.
    names doWithIndex: [:n :i | d at: n put: (i <= args size ifTrue: [args at: i] ifFalse: [TyType any])].
    ^d
  ]

  "--- signatures des messages"
  "signature générique d'un message compris mais non déclaré"
  anySigFor: aSymbol [ ^TySig selector: aSymbol args: ((1 to: aSymbol numArgs) collect: [:i | TyType any]) result: TyType any ]
  "signature d'aSymbol envoyé à une valeur du type ref (TyRef d'une classe, ou TyMeta) : déclarée
   (paramètres de la classe et self substitués), sinon any si le message est compris, sinon nil"
  sigFor: aSymbol onClass: ref [ ^self sigFor: aSymbol onClass: ref subclasses: false ]
  "subclasses : vrai pour self (dans une classe abstraite, un message compris par chacune des
   sous-classes est compris)"
  sigFor: aSymbol onClass: ref subclasses: allowSubclasses [ ^self sigFor: aSymbol onClass: ref subclasses: allowSubclasses selfAs: ref ]
  "selfAs : type mis à la place de self dans la signature (le receveur : sa classe, self, un paramètre)"
  sigFor: aSymbol onClass: ref subclasses: allowSubclasses selfAs: selfRef [
    | meta cur seen |
    meta := ref isMeta.
    cur := meta ifTrue: [ref instanceType] ifFalse: [ref].
    seen := Set new.
    [cur notNil] whileTrue: [| info s b |
      (seen includes: cur name) ifTrue: [^nil].
      seen add: cur name.
      info := self classInfo: cur name.
      info isNil ifTrue: [^self anySigFor: aSymbol].
      b := self bindings: info params to: cur args.
      s := info declaredSigFor: aSymbol meta: meta.
      s isNil ifFalse: [^self substSig: (self constructorSig: s onClass: ref) with: b selfType: selfRef].
      cur := info superRef isNil ifTrue: [nil] ifFalse: [self subst: info superRef with: b]].
    (self understands: aSymbol class: ref subclasses: allowSubclasses) ifFalse: [^nil].
    ^self inferredSigFor: aSymbol onClass: ref subclasses: allowSubclasses selfAs: selfRef
  ]
  "le nil, étape 1 (#496) : un constructeur reconnu (InitCensus, 84-typeszinit.st) dont le résultat
   n'est pas écrit (any) rend une instance du receveur, comme InstanceType en TypeScript : son
   résultat devient instance (substitué : la classe receveuse, une sous-classe pour self). Classes
   vivantes seulement ; la méthode est une dépendance de la vérification (cache)"
  constructorSig: s onClass: ref [
    | info c m |
    (ref isMeta and: [s result isAny]) ifFalse: [^s].
    info := self classInfo: ref instanceType name.
    (info isNil or: [info liveClass isNil]) ifTrue: [^s].
    c := info liveClass.
    m := self initCensus classSide: s selector of: c.
    m isNil ifTrue: [^s].
    self noteDep: m.
    (self initCensus returnsInstance: m for: c) ifFalse: [^s].
    ^TySig params: s params selector: s selector args: s args result: TyType instanceType
  ]
  "recensement gardé tant qu'aucune méthode ne change (changeSerial) : ses conclusions dépendent des
   méthodes d'initialisation"
  initCensus [
    (initCensus isNil or: [(initCensus at: 1) ~= self changeSerial]) ifTrue: [
      initCensus := Array with: self changeSerial with: (InitCensus classes: #())].
    ^initCensus at: 2
  ]
  "message compris mais non déclaré : arguments any, résultat inféré du code (84-typesverify :
   union des implémentations possibles), sinon any"
  inferredSigFor: aSymbol onClass: ref subclasses: allowSubclasses selfAs: selfRef [
    | info c r |
    "base de faits (84-typeszfacts.st) : seulement les déclarations"
    declaredOnly == true ifTrue: [^self undeclaredSig].
    (live and: [self inferEnabled]) ifFalse: [^self anySigFor: aSymbol].
    info := self classInfo: (ref isMeta ifTrue: [ref instanceType name] ifFalse: [ref name]).
    (info isNil or: [info liveClass isNil]) ifTrue: [^self anySigFor: aSymbol].
    c := info liveClass.
    ref isMeta ifTrue: [| cs |
      "constructeur reconnu : instance du receveur, même si l'inférence voit la classe qui le
       définit (Window class>>on:title: envoyé à RemoteWindow)"
      cs := self constructorSig: (self anySigFor: aSymbol) onClass: ref.
      cs result isInstanceType ifTrue: [^self substSig: cs with: Dictionary new selfType: selfRef].
      c := c class].
    r := self inferredResultOf: aSymbol class: c subclasses: allowSubclasses.
    (r isNil or: [r isAny]) ifTrue: [^self anySigFor: aSymbol].
    ^self substSig: (TySig selector: aSymbol args: ((1 to: aSymbol numArgs) collect: [:i | TyType any]) result: r)
      with: Dictionary new selfType: selfRef
  ]
  "le message est-il compris ? (classes vivantes ; sans elles, on ne sait pas : vrai)"
  understands: aSymbol class: ref [ ^self understands: aSymbol class: ref subclasses: false ]
  understands: aSymbol class: ref subclasses: allowSubclasses [
    | info c |
    info := self classInfo: (ref isMeta ifTrue: [ref instanceType name] ifFalse: [ref name]).
    (info isNil or: [info liveClass isNil]) ifTrue: [^live not or: [info isNil]].
    c := info liveClass.
    ref isMeta ifTrue: [c := c class].
    allowSubclasses ifTrue: [^self class: c understands: aSymbol].
    (c canUnderstand: aSymbol) ifTrue: [^true].
    "classe abstraite (Number, Collection…) : ses valeurs sont des instances de ses sous-classes"
    ^(self isAbstract: c) and: [self class: c understands: aSymbol]
  ]
  "classe abstraite : une de ses méthodes envoie subclassResponsibility (gardé avec l'index)"
  isAbstract: c [
    c isMeta ifTrue: [^false].
    ^self implementors at: 'abstract ' , c printString ifAbsentPut: [
      c selectors anySatisfy: [:s | (c compiledMethodAt: s) sendsSelector: #subclassResponsibility]]
  ]
  "compris par la classe, ou (classe abstraite) par chacune de ses sous-classes"
  class: c understands: aSymbol [
    | subs |
    (c canUnderstand: aSymbol) ifTrue: [^true].
    subs := c subclasses.
    subs isEmpty ifTrue: [^false].
    "arrêt au premier qui ne comprend pas (une feuille sans le message, le plus souvent tout de suite)"
    1 to: subs size do: [:i | (self class: (subs at: i) understands: aSymbol) ifFalse: [^false]].
    ^true
  ]
  "toutes les signatures déclarées d'une classe et de ses superclasses (sauf Object), arguments substitués"
  declaredProtocolOf: ref [ ^self declaredProtocolOf: ref excluding: #() ]
  "sans les classes nommées dans stops (ancêtres communs : leurs signatures sont déjà héritées)"
  declaredProtocolOf: ref excluding: stops [
    | d cur seen |
    d := Dictionary new.
    cur := ref isMeta ifTrue: [ref instanceType] ifFalse: [ref].
    seen := Set new.
    [cur notNil and: [cur name ~= 'Object' and: [(seen includes: cur name) not and: [(stops includes: cur name) not]]]] whileTrue: [| info b |
      seen add: cur name.
      info := self classInfo: cur name.
      info isNil
        ifTrue: [cur := nil]
        ifFalse: [
          b := self bindings: info params to: cur args.
          (info sigs: ref isMeta) keysAndValuesDo: [:k :s | (d includesKey: k) ifFalse: [d at: k put: (self substSig: s with: b selfType: ref)]].
          cur := info superRef isNil ifTrue: [nil] ifFalse: [self subst: info superRef with: b]]].
    ^d
  ]
  "protocole d'un nom (TyRef d'un protocole nommé), paramètres substitués"
  expandProtocol: ref [
    | info |
    info := self protocolInfo: ref name.
    ^self subst: info protocol with: (self bindings: info params to: ref args)
  ]
  "signature d'un message pour une valeur de type t (nil : pas comprise ; any pour any)"
  sigFor: aSymbol on: t in: ctx [
    | s |
    (t isAny or: [t isUnknown not and: [t isNever]]) ifTrue: [^self anySigFor: aSymbol].
    t isSelfType ifTrue: [
      ctx selfType isNil ifTrue: [^self anySigFor: aSymbol].
      ((ctx selfType isRef and: [(self isProtocolName: ctx selfType name) not]) or: [ctx selfType isMeta]) ifTrue: [
        s := self sigFor: aSymbol onClass: ctx selfType subclasses: true selfAs: (ctx selfType isMeta ifTrue: [ctx selfType] ifFalse: [t]).
        ^s].
      ^self sigFor: aSymbol on: ctx selfType in: ctx].
    t isNilType ifTrue: [^self sigFor: aSymbol onClass: (TyRef name: 'UndefinedObject' args: #())].
    t isBlockType ifTrue: [^self sigFor: aSymbol onClass: (TyRef name: 'BlockClosure' args: #())].
    t isProtocol ifTrue: [^t sigFor: aSymbol].
    t isMeta ifTrue: [^self sigFor: aSymbol onClass: t].
    t isRef ifTrue: [
      (ctx isParam: t name) ifTrue: [| bound |
        bound := ctx boundOf: t name.
        bound isNil ifFalse: [^self sigFor: aSymbol on: bound in: ctx].
        ^self sigFor: aSymbol onClass: (TyRef name: 'Object' args: #()) subclasses: false selfAs: t].
      (self isProtocolName: t name) ifTrue: [^(self expandProtocol: t) sigFor: aSymbol].
      ^self sigFor: aSymbol onClass: t].
    ^nil
  ]

  "--- assignable"
  isAssignable: a to: b [ ^self isAssignable: a to: b in: TyContext new ]
  isAssignable: a to: b in: ctx [
    | key r |
    (b isAny or: [a isAny or: [a isNever or: [b isUnknown]]]) ifTrue: [^true].
    "instance non substitué (hors d'un envoi) : pas vérifié"
    (a isInstanceType or: [b isInstanceType]) ifTrue: [^true].
    a isUnknown ifTrue: [^false].
    a isUnion ifTrue: [^a members allSatisfy: [:m | self isAssignable: m to: b in: ctx]].
    b isUnion ifTrue: [^b members anySatisfy: [:m | self isAssignable: a to: m in: ctx]].
    b isNever ifTrue: [^false].
    a isNilType ifTrue: [^b isNilType or: [b isRef and: [b name = 'UndefinedObject']]].
    b isNilType ifTrue: [^a isRef and: [a name = 'UndefinedObject']].
    b isSelfType ifTrue: [^a isSelfType].
    a isSelfType ifTrue: [^ctx selfType isNil or: [self isAssignable: ctx selfType to: b in: ctx]].
    (a isRef and: [ctx isParam: a name]) ifTrue: [
      (b isRef and: [b name = a name or: [b name = 'Object']]) ifTrue: [^true].
      ^(ctx boundOf: a name) notNil and: [self isAssignable: (ctx boundOf: a name) to: b in: ctx]].
    (b isRef and: [ctx isParam: b name]) ifTrue: [^false].
    key := a printString , ' <: ' , b printString.
    (assuming includes: key) ifTrue: [^true].
    assuming add: key.
    r := [self assign: a to: b in: ctx] ensure: [assuming remove: key ifAbsent: [nil]].
    ^r
  ]
  assign: a to: b in: ctx [
    | ap |
    a isBlockType ifTrue: [
      b isBlockType ifTrue: [^self block: a fits: b in: ctx].
      ^self isAssignable: (TyRef name: 'BlockClosure' args: #()) to: b in: ctx].
    b isBlockType ifTrue: [^a isRef and: [a name = 'BlockClosure']].
    (b isRef and: [self isProtocolName: b name]) ifTrue: [^self provides: a protocol: (self expandProtocol: b) in: ctx].
    b isProtocol ifTrue: [^self provides: a protocol: b in: ctx].
    (a isRef and: [self isProtocolName: a name]) ifTrue: [^self assign: (self expandProtocol: a) to: b in: ctx].
    a isMeta ifTrue: [
      b isMeta ifTrue: [
        (a instanceType isRef and: [b instanceType isRef]) ifFalse: [^self isAssignable: a instanceType to: b instanceType in: ctx].
        ^self isSubclass: a instanceType of: b instanceType in: ctx].
      (#('Object' 'Behavior' 'ClassDescription' 'Class') includes: b name) ifTrue: [^true].
      ^self structural: a to: b in: ctx].
    b isMeta ifTrue: [^false].
    a isProtocol ifTrue: [^self structural: a to: b in: ctx].
    (a isRef and: [b isRef]) ifTrue: [
      (self isSubclass: a of: b in: ctx) ifTrue: [^true].
      ^self structural: a to: b in: ctx].
    ^false
  ]
  "héritage : a (ou une de ses superclasses) est la classe de b, arguments covariants"
  isSubclass: a of: b in: ctx [
    | cur seen |
    cur := a.
    seen := Set new.
    [cur notNil] whileTrue: [| info |
      cur name = b name ifTrue: [^self args: cur args fit: b args in: ctx].
      (seen includes: cur name) ifTrue: [^false].
      seen add: cur name.
      info := self classInfo: cur name.
      cur := (info isNil or: [info superRef isNil]) ifTrue: [nil] ifFalse: [self subst: info superRef with: (self bindings: info params to: cur args)]].
    ^false
  ]
  args: as fit: bs in: ctx [
    bs isEmpty ifTrue: [^true].
    1 to: bs size do: [:i |
      (self isAssignable: (i <= as size ifTrue: [as at: i] ifFalse: [TyType any]) to: (bs at: i) in: ctx) ifFalse: [^false]].
    ^true
  ]
  "repli structurel vers une classe : seulement si elle déclare des signatures, toutes fournies"
  structural: a to: b in: ctx [
    | req |
    (b isRef and: [(self classInfo: b name) notNil]) ifFalse: [^false].
    req := self declaredProtocolOf: b excluding: (self ancestorNamesOf: a).
    req isEmpty ifTrue: [^false].
    ^self provides: a protocol: (TyProtocol sigs: req values) in: ctx
  ]
  "noms de la classe d'un type et de ses superclasses"
  ancestorNamesOf: t [
    | r cur |
    r := Set new.
    t isRef ifFalse: [^r].
    cur := t name.
    [cur notNil and: [(r includes: cur) not]] whileTrue: [| info |
      r add: cur.
      info := self classInfo: cur.
      cur := (info isNil or: [info superRef isNil]) ifTrue: [nil] ifFalse: [info superRef name]].
    ^r
  ]
  "a fournit chaque signature du protocole"
  provides: a protocol: p in: ctx [
    1 to: p sigs size do: [:i | | req got |
      req := p sigs at: i.
      got := self sigFor: req selector on: a in: ctx.
      got isNil ifTrue: [^false].
      (self sig: got fits: req in: ctx) ifFalse: [^false]].
    ^true
  ]
  "signature fournie compatible avec la requise : arité, arguments bivariants, résultat covariant"
  sig: got fits: req in: ctx [
    got numArgs = req numArgs ifFalse: [^false].
    1 to: req numArgs do: [:i | | x y |
      x := got args at: i. y := req args at: i.
      ((self isAssignable: y to: x in: ctx) or: [self isAssignable: x to: y in: ctx]) ifFalse: [^false]].
    ^self isAssignable: got result to: req result in: ctx
  ]
  block: a fits: b in: ctx [
    a numArgs = b numArgs ifFalse: [^false].
    1 to: b numArgs do: [:i | (self isAssignable: (b args at: i) to: (a args at: i) in: ctx) ifFalse: [^false]].
    ^self isAssignable: a result to: b result in: ctx
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior Dictionary InitCensus Object OrderedCollection Set Smalltalk Symbol TyBlock TyMeta
  TyParam TyProtocol TyRef TySig TyTuple TyType TypeParser TypeSyntaxError"
