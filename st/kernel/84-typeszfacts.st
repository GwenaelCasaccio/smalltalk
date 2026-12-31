"Faits de type (épique #214, étape 2) : analyse du flot entre les méthodes, par interprétation
 abstraite des bytecodes, sur un ensemble de classes (un paquet, tout le système). Une base de faits
 interrogeable (TypeFacts) : arguments de chaque méthode (union des types aux sites d'appel), résultat
 (avec ces arguments), variables d'instance (union des écritures, contenu des collections d'après les
 ajouts, blocs gardés), classes possibles du receveur à chaque site d'envoi, graphe d'appels ; avec
 l'origine de chaque fait.

 Le monde est clos : les appelants d'une méthode sont les envois du code installé. Un sélecteur est
 ouvert (arguments any) quand il peut venir d'ailleurs : envoyé par une méthode hors de l'ensemble,
 nommé comme donnée (symbole littéral : perform:, actions, menus), envoyé par le runtime. Un envoi à
 un receveur inconnu (any) atteint toutes les implémentations du sélecteur. Ne sont pas vus : les
 sélecteurs construits (asSymbol), les do-its, les écritures réflexives (instVarAt:put:, base objet,
 Wire), les champs que le runtime écrit (classes à forme fixée : any).

 Point fixe sur une liste de travail : chaque méthode analysée remplace ses contributions (arguments
 de ses appelées, écritures, ajouts) ; un fait changé remet en file ceux qui le lisent. Budgets :
 membres d'une union (au-delà : any), profondeur des types, analyses par méthode (au-delà, la méthode
 est analysée une dernière fois en lisant any partout, et n'est plus refaite), temps (au-delà, la base
 est incomplète et ne sert pas). Jamais un faux type : dans le doute, any."

"fait d'une méthode ou d'un bloc (home : la méthode qui le contient, analysée avec lui)"
Object subclass: TyMethodFact [
  | method methodClass home argsBy open result resultReaders sites callees visits frozen tracked touched ivarSites changedAt |
  TyMethodFact class >> method: m class: k [ ^self new setMethod: m class: k ]
  setMethod: m class: k [
    method := m. methodClass := k.
    argsBy := IdentityDictionary new. result := TyType never. resultReaders := IdentitySet new.
    sites := Dictionary new. callees := IdentitySet new. visits := 0. open := false. frozen := false. tracked := false
  ]
  method [ ^method ]
  methodClass [ ^methodClass ]
  selector [ ^method selector ]
  isBlock [ ^home notNil ]
  home [ ^home ]
  home: aFact [ home := aFact ]
  "fait à analyser pour celui-ci (le bloc l'est avec sa méthode)"
  unit [ ^home isNil ifTrue: [self] ifFalse: [home unit] ]
  argsBy [ ^argsBy ]
  open [ ^open ]
  open: aBoolean [ open := aBoolean ]
  frozen [ ^frozen ]
  frozen: aBoolean [ frozen := aBoolean ]
  "bloc dont tous les appels sont vus (gardé dans une variable d'instance qui ne s'échappe pas)"
  tracked [ ^tracked ]
  tracked: aBoolean [ tracked := aBoolean ]
  "variables d'instance touchées à la dernière analyse (écrites, ajouts, échappée)"
  touched [ ^touched ifNil: [#()] ]
  touched: aCollection [ touched := aCollection ]
  result [ ^result ]
  result: aType [ result := aType ]
  changedAt [ ^changedAt ifNil: [0] ]
  changedAt: n [ changedAt := n ]
  resultReaders [ ^resultReaders ]
  sites [ ^sites ]
  sites: aDictionary [ sites := aDictionary. ivarSites := Set new ]
  "sites dont le receveur est lu dans une variable d'instance (son nil initial n'est pas signalé)"
  ivarSites [ ^ivarSites ifNil: [ivarSites := Set new] ]
  callees [ ^callees ]
  callees: aSet [ callees := aSet ]
  visits [ ^visits ]
  visits: n [ visits := n ]
  printOn: aStream [ aStream nextPutAll: 'TyMethodFact('; print: method; nextPutAll: ')' ]
]

"fait d'une variable d'instance (classe qui la définit, indice à partir de 0) : contributions par
 méthode qui l'écrit (type, classe de collection neuve ou nil, blocs ou nil), ajouts (types des
 clés et des éléments), méthodes qui la laissent s'échapper, lecteurs"
Object subclass: TyIvarFact [
  | definer index name writesBy addsBy escapedBy readers stored changedAt |
  changedAt [ ^changedAt ifNil: [0] ]
  changedAt: n [ changedAt := n ]
  TyIvarFact class >> definer: aClass index: i [ ^self new setDefiner: aClass index: i ]
  setDefiner: aClass index: i [
    definer := aClass. index := i.
    name := (aClass allInstVarNames at: i + 1 ifAbsent: ['?']) asString.
    writesBy := IdentityDictionary new. addsBy := IdentityDictionary new. escapedBy := IdentitySet new. readers := IdentitySet new
  ]
  definer [ ^definer ]
  index [ ^index ]
  name [ ^name ]
  writesBy [ ^writesBy ]
  addsBy [ ^addsBy ]
  escapedBy [ ^escapedBy ]
  readers [ ^readers ]
  escapes [ ^escapedBy notEmpty ]
  "écrite par une méthode de l'ensemble (STORE_IVAR vu au départ) : sinon le runtime, la réflexion
   ou du code d'ailleurs l'écrivent (any)"
  stored [ ^stored == true ]
  stored: aBoolean [ stored := aBoolean ]
  "union des écritures (sans le nil initial)"
  written [ ^TyType union: (writesBy values collect: [:w | w at: 1]) asArray ]
  "classe de collection commune à toutes les écritures (neuves), sinon nil"
  freshClass [
    | c |
    writesBy isEmpty ifTrue: [^nil].
    writesBy do: [:w | | k |
      k := w at: 2.
      k isNil ifTrue: [^nil].
      k = #nil ifFalse: [c isNil ifTrue: [c := k]. k = c ifFalse: [^nil]]].
    ^c ifNil: [#nil]
  ]
  "blocs écrits (tous connus), sinon nil"
  blocks [
    | r |
    r := IdentitySet new.
    writesBy do: [:w | (w at: 3) isNil ifTrue: [^nil]. r addAll: (w at: 3)].
    ^r
  ]
  "contenu : {clés. éléments}, ou nil (ajout inconnu, échappée)"
  contents [
    | k v |
    self escapes ifTrue: [^nil].
    k := OrderedCollection new. v := OrderedCollection new.
    addsBy do: [:a | a isNil ifTrue: [^nil]. k add: (a at: 1). v add: (a at: 2)].
    ^{TyType union: k asArray. TyType union: v asArray}
  ]
  printOn: aStream [ aStream nextPutAll: 'TyIvarFact('; print: definer; nextPutAll: '.'; nextPutAll: name; nextPutAll: ')' ]
]

"Interprétation d'une méthode et de ses blocs pour la base de faits : types des arguments et des
 variables d'instance lus dans la base, envois résolus vers leurs implémentations (contributions
 aux arguments, résultats lus dans la base), sites relevés, temporaires suivies jusqu'à stabilité
 (boucles) et nil tant qu'une temporaire n'est pas sûrement affectée, étiquettes sur la pile pour
 suivre une variable d'instance (échappée ou non, ajouts), une collection neuve, un bloc."
TyBytecodeInferrer subclass: TyFlowInferrer [
  | facts fact unit topMode tags tagStates assigned assignedStates outerStored calls writes adds escapes resultReads
    blockFacts storedBlocks escapedBlocks curPc numArgs changedTemps isChild specArgs specializing readTemps ivarReads |
  TyFlowInferrer class >> facts: aFacts unit: aFact top: aBoolean [ ^self new setFacts: aFacts unit: aFact top: aBoolean ]
  setFacts: aFacts unit: aFact top: aBoolean [
    facts := aFacts. unit := aFact. topMode := aBoolean.
    calls := IdentityDictionary new. writes := IdentityDictionary new. adds := IdentityDictionary new.
    escapes := IdentitySet new. resultReads := IdentitySet new. blockFacts := IdentitySet new.
    storedBlocks := IdentityDictionary new. escapedBlocks := IdentitySet new.
    self setEnv: facts env class: aFact methodClass
  ]
  calls [ ^calls ]
  writes [ ^writes ]
  adds [ ^adds ]
  escapes [ ^escapes ]
  resultReads [ ^resultReads ]
  ivarReads [ ^ivarReads ]
  blockFacts [ ^blockFacts ]
  storedBlocks [ ^storedBlocks ]
  escapedBlocks [ ^escapedBlocks ]
  "fils pour un bloc (mêmes relevés)"
  child [
    | c |
    c := TyFlowInferrer new.
    c setChildOf: self.
    ^c
  ]
  setChildOf: parent [
    facts := parent facts. unit := parent unit. topMode := parent topMode.
    calls := parent calls. writes := parent writes. adds := parent adds. escapes := parent escapes.
    resultReads := parent resultReads. blockFacts := parent blockFacts. storedBlocks := parent storedBlocks.
    escapedBlocks := parent escapedBlocks. isChild := true. specializing := parent specializing.
    ivarReads := parent ivarReads.
    env := parent env. ctx := parent ctx. selfType := parent selfTypeRef. ivarClass := parent ivarClass
  ]
  facts [ ^facts ]
  unit [ ^unit ]
  topMode [ ^topMode ]
  env [ ^env ]
  ctx [ ^ctx ]
  selfTypeRef [ ^selfType ]

  "--- pile étiquetée"
  push: t [ stack addLast: t. tags addLast: nil ]
  push: t tag: aTag [ stack addLast: t. tags addLast: aTag ]
  pop [ stack isEmpty ifTrue: [^TyType any]. tags removeLast. ^stack removeLast ]
  topTag [ ^tags isEmpty ifTrue: [nil] ifFalse: [tags last] ]
  "une valeur étiquetée consommée autrement que comme receveur d'un message suivi : la variable
   d'instance s'échappe, le bloc aussi"
  escapeTag: aTag [
    aTag isNil ifTrue: [^self].
    (aTag at: 1) == #ivar ifTrue: [escapes add: (aTag at: 2)].
    (aTag at: 1) == #block ifTrue: [escapedBlocks add: (aTag at: 2)]
  ]
  mergeAt: target [
    | old oldA |
    tags do: [:t | self escapeTag: t].
    old := states at: target ifAbsent: [nil].
    old isNil ifTrue: [states at: target put: stack copy. assignedStates at: target put: (Set withAll: assigned). ^self].
    oldA := assignedStates at: target.
    assignedStates at: target put: (oldA select: [:x | assigned includes: x]).
    old size = stack size ifFalse: [^states at: target put: ((1 to: stack size) collect: [:i | TyType any]) asOrderedCollection].
    1 to: old size do: [:i | old at: i put: (facts join: (old at: i) with: (stack at: i))]
  ]

  "--- types lus"
  litType: v [
    v isFloat ifTrue: [^TyType named: 'Float'].
    ^super litType: v
  ]
  tempType: x [
    | t |
    readTemps add: x.
    (outerStored includes: x) ifTrue: [^TyType any].
    t := temps at: x ifAbsent: [TyType never].
    (assigned includes: x) ifFalse: [t := TyType union: {t. TyType nilType}].
    ^t
  ]
  storeTemp: x [
    | old new |
    old := temps at: x ifAbsent: [TyType never].
    new := facts join: old with: self top.
    "une autre passe seulement si la temporaire a été lue avant (boucle : la valeur revient)"
    new printString = old printString ifFalse: [(readTemps includes: x) ifTrue: [changedTemps := true]. temps at: x put: new].
    assigned add: x
  ]
  ivarFact: x [ ^facts ivarFactOf: self methodClassForIvars index: x ]
  methodClassForIvars [ ^TypeEnvironment classNamed: selfType ]
  pushIvar: x [
    | f |
    f := self ivarFact: x.
    f isNil ifTrue: [^self push: TyType any].
    f readers add: unit.
    ivarReads isNil ifFalse: [ivarReads add: f].
    "type écrit (classTypes) : il vaut, quoi qu'on y écrive"
    (self declaredIvar: x) ifNotNil: [:t | ^self push: t tag: {#ivar. f}].
    self push: (topMode ifTrue: [TyType any] ifFalse: [facts typeOfIvar: f]) tag: {#ivar. f}
  ]
  storeIvar: x [
    | f tag w fresh blocks |
    tag := self topTag.
    f := self ivarFact: x.
    f isNil ifTrue: [^self escapeTag: tag].
    fresh := nil. blocks := #().
    tag isNil
      ifTrue: [self top isNilType ifFalse: [blocks := nil]]
      ifFalse: [
        (tag at: 1) == #fresh ifTrue: [fresh := tag at: 2. blocks := nil].
        (tag at: 1) == #block ifTrue: [blocks := {tag at: 2}. (storedBlocks at: (tag at: 2) ifAbsentPut: [IdentitySet new]) add: f].
        (tag at: 1) == #ivar ifTrue: [escapes add: (tag at: 2). blocks := nil]].
    self top isNilType ifTrue: [fresh := #nil].
    w := writes at: f ifAbsent: [nil].
    w isNil
      ifTrue: [writes at: f put: {self concrete: self top. fresh. blocks}]
      ifFalse: [
        writes at: f put: {facts join: (w at: 1) with: (self concrete: self top).
          ((w at: 2) = #nil ifTrue: [fresh] ifFalse: [(fresh = #nil or: [fresh = (w at: 2)]) ifTrue: [w at: 2] ifFalse: [nil]]).
          (((w at: 3) isNil or: [blocks isNil]) ifTrue: [nil] ifFalse: [(w at: 3) , blocks])}]
  ]

  "--- envois"
  "classes des implémentations atteintes (nil : toutes celles du sélecteur)"
  targetClassesOf: sel receiver: r [
    | out |
    out := IdentitySet new.
    r members do: [:t | (self addTargetsOf: sel for: t into: out) ifFalse: [^nil]].
    ^out
  ]
  addTargetsOf: sel for: t into: out [
    | c |
    (t isAny or: [t isUnknown or: [t isProtocol]]) ifTrue: [^false].
    t isNever ifTrue: [^true].
    c := facts liveClassOf: t self: selfType.
    c isNil ifTrue: [^false].
    out addAll: (facts implementorsOf: sel class: c).
    ^true
  ]
  "valeurs étiquetées des arguments consommées ; receveur suivi"
  send: sel argc: n super: isSuper [
    | args argTags r rtag classes res |
    args := Array new: n. argTags := Array new: n.
    n to: 1 by: -1 do: [:i | argTags at: i put: self topTag. args at: i put: self pop].
    rtag := self topTag. r := self pop.
    argTags do: [:t | self escapeTag: t].
    isSuper ifTrue: [r := TyType selfType].
    self noteSite: r.
    (rtag notNil and: [(rtag at: 1) == #ivar and: [specializing ~~ true]]) ifTrue: [fact ivarSites add: curPc].
    "bloc ou variable d'instance qui garde des blocs : value…"
    res := self trackedSend: sel args: args receiver: r tag: rtag.
    res isNil ifFalse: [^self push: res].
    classes := isSuper
      ifTrue: [| k d | k := (TypeEnvironment classNamed: selfType) superclass.
        d := k isNil ifTrue: [nil] ifFalse: [k whichClassIncludesSelector: sel].
        d isNil ifTrue: [#()] ifFalse: [{d}]]
      ifFalse: [self targetClassesOf: sel receiver: r].
    self contribute: args to: sel classes: classes.
    res := self resultOf: sel args: args receiver: r classes: classes super: isSuper.
    (rtag notNil and: [(rtag at: 1) == #ivar]) ifTrue: [
      self ivar: (rtag at: 2) receives: sel args: args.
      "résultat qui peut être la collection elle-même : même étiquette"
      (facts aliasSels includes: sel) ifTrue: [^self push: res tag: rtag]].
    (rtag notNil and: [(rtag at: 1) == #block]) ifTrue: [self escapeTag: rtag].
    ^self push: res tag: (self freshTagOf: sel receiver: r)
  ]
  noteSite: r [ specializing == true ifFalse: [facts noteSite: r at: curPc in: self siteOwner] ]
  siteOwner [ ^fact ]
  fact [ ^fact ]
  fact: aFact [ fact := aFact ]
  "receveur inconnu ou trop de classes : toutes les implémentations du sélecteur ont des arguments
   any (TypeFacts>>sentToAny:) ; sinon les arguments vont à chacune"
  contribute: args to: sel classes: classes [
    (classes isNil or: [classes size > facts maxTargets]) ifTrue: [^facts sentToAny: sel].
    classes do: [:k | | f |
      f := facts factOf: sel in: k.
      f isNil ifFalse: [self addCall: f args: args]]
  ]
  addCall: f args: someArgs [
    | old args |
    args := someArgs collect: [:a | self concrete: a].
    old := calls at: f ifAbsent: [nil].
    calls at: f put: (old isNil
      ifTrue: [args]
      ifFalse: [(1 to: args size) collect: [:i | facts join: (old at: i) with: (args at: i)]])
  ]
  "résultat : signature déclarée (receveur par receveur), sinon les résultats de la base, sinon
   l'inférence par méthode de l'environnement"
  resultOf: sel args: args receiver: r classes: classes super: isSuper [
    | t |
    topMode ifTrue: [^TyType any].
    isSuper ifTrue: [^self resultOf: sel args: args classes: classes].
    t := TyType never.
    r members do: [:m | | s rm |
      s := facts declaredSigFor: sel on: m in: ctx self: selfType.
      rm := s == env undeclaredSig
        ifTrue: [self subst: (self resultOf: sel args: args classes: (self targetClassesOf: sel receiver: m)) receiver: m]
        ifFalse: [s isNil ifTrue: [self notUnderstood: sel by: m] ifFalse: [self instantiate: s args: args]].
      rm isAny ifTrue: [^rm].
      t := TyType union: {t. rm}].
    ^facts widen: t
  ]
  "résultat self d'une méthode de la base : le receveur"
  subst: t receiver: m [
    t isSelfType ifTrue: [^m].
    (t isUnion and: [t members anySatisfy: [:x | x isSelfType]]) ifTrue: [
      ^TyType union: (t members collect: [:x | x isSelfType ifTrue: [m] ifFalse: [x]])].
    ^t
  ]
  "message non compris : l'envoi lève (never), sauf si la classe redéfinit doesNotUnderstand: (any)"
  notUnderstood: sel by: m [
    | c |
    c := facts liveClassOf: m self: selfType.
    c isNil ifTrue: [^TyType any].
    ^(c whichClassIncludesSelector: #doesNotUnderstand:) == Object ifTrue: [TyType never] ifFalse: [TyType any]
  ]
  "type à la frontière (écrit, passé en argument) : self devient la classe de la méthode"
  concrete: t [
    t isSelfType ifTrue: [^selfType].
    (t isUnion and: [t members anySatisfy: [:x | x isSelfType]]) ifTrue: [
      ^TyType union: (t members collect: [:x | x isSelfType ifTrue: [selfType] ifFalse: [x]])].
    ^t
  ]
  instantiate: s args: args [
    | sig b |
    sig := s.
    sig isGeneric ifTrue: [
      b := Dictionary new.
      1 to: (args size min: sig args size) do: [:i | env infer: (args at: i) against: (sig args at: i) params: sig paramNames into: b].
      "paramètre qui est aussi le résultat d'un bloc attendu : le bloc passé n'a pas de type ici
       (BlockClosure), son résultat n'est pas vu (inject: 0 into: [:a :b | a + b] avec des Float) :
       any"
      1 to: (args size min: sig args size) do: [:i | | e |
        e := sig args at: i.
        (e isBlockType and: [(args at: i) isBlockType not]) ifTrue: [
          e result members do: [:m | (m isRef and: [sig paramNames includes: m name]) ifTrue: [b at: m name put: TyType any]]]].
      sig := env instantiate: sig with: b].
    ^sig result
  ]
  resultOf: sel args: args classes: classes [
    | t |
    (classes isNil or: [classes size > facts maxTargets]) ifTrue: [^TyType any].
    t := TyType never.
    classes do: [:k | | f r |
      f := facts factOf: sel in: k.
      r := f isNil
        ifTrue: [env inferredResultOf: sel in: k]
        ifFalse: [
          resultReads add: f.
          f frozen
            ifTrue: [TyType any]
            ifFalse: [(classes size <= 4 ifTrue: [self specializedResultOf: f args: args] ifFalse: [nil]) ifNil: [f result]]].
      r isAny ifTrue: [^r].
      t := TyType union: {t. r}].
    ^t
  ]
  "spécialisation (à la CPA d'Agesen, bornée) : le résultat de f pour les types d'arguments de ce
   site, quand ils sont plus étroits que l'union des appels (ou que f est ouverte) ; un niveau, au
   plus 4 implémentations atteintes, au plus 200 octets de bytecodes chacune ; ses lectures comptent pour l'appelant ; nil
   sinon (résultat de la base)"
  specializedResultOf: f args: args [
    | key r inf cargs |
    (specializing == true or: [topMode or: [f frozen or: [args isEmpty]]]) ifTrue: [^nil].
    ((f method instVarAt: 5) size > 200 or: [f method primitive > 0]) ifTrue: [^nil].
    (args allSatisfy: [:a | a isAny]) ifTrue: [^nil].
    ((1 to: args size) allSatisfy: [:i | (args at: i) printString = (facts argType: i of: f) printString]) ifTrue: [^nil].
    cargs := args collect: [:a | self concrete: a].
    key := cargs inject: '' into: [:acc :x | acc , ' ' , x printString].
    "gardée par la base pour toutes les analyses tant que rien de ce qu'elle a lu n'a changé"
    (facts specializationOf: f key: key) ifNotNil: [:e |
      resultReads addAll: (e at: 2).
      (e at: 3) do: [:v | v readers add: unit].
      ^e at: 1].
    inf := TyFlowInferrer new setSpecializingFor: self args: cargs.
    r := facts widen: (inf inferFact: f).
    resultReads addAll: inf resultReads.
    facts specialization: f key: key result: r reads: inf resultReads asArray ivars: inf ivarReads asArray.
    ^r
  ]
  setSpecializingFor: parent args: someArgs [
    facts := parent facts. unit := parent unit. topMode := false. specializing := true. specArgs := someArgs.
    calls := IdentityDictionary new. writes := IdentityDictionary new. adds := IdentityDictionary new.
    escapes := IdentitySet new. resultReads := IdentitySet new. ivarReads := IdentitySet new. blockFacts := IdentitySet new.
    storedBlocks := IdentityDictionary new. escapedBlocks := IdentitySet new.
    env := facts env
  ]
  specializing [ ^specializing == true ]
  freshTagOf: sel receiver: r [
    | name |
    (sel == #new or: [sel == #new:]) ifFalse: [^nil].
    r isMeta ifFalse: [^nil].
    name := r instanceType name.
    ^(facts isTrackedCollection: name) ifTrue: [{#fresh. name}] ifFalse: [nil]
  ]
  "bloc gardé : value… vers les blocs connus (arguments contribués, résultats lus) ; nil sinon"
  trackedSend: sel args: args receiver: r tag: rtag [
    | blocks t |
    rtag isNil ifTrue: [^nil].
    (facts valueSels includes: sel) ifFalse: [^nil].
    (rtag at: 1) == #ivar ifFalse: [^nil].
    blocks := (rtag at: 2) blocks.
    (blocks isNil or: [blocks isEmpty]) ifTrue: [^nil].
    t := TyType never.
    blocks do: [:b | | f |
      f := facts blockFactOf: b.
      f isNil ifTrue: [^TyType any].
      sel == #valueWithArguments: ifFalse: [self addCall: f args: args].
      resultReads add: f.
      t := TyType union: {t. topMode ifTrue: [TyType any] ifFalse: [f result]}].
    ^t
  ]
  TyFlowInferrer class >> valueSelectors [ ^#(#value #value: #value:value: #value:value:value: #value:value:value:value: #valueWithArguments: #numArgs) ]
  "message à une variable d'instance suivie : ajouts notés, autre message (sauf lecture) : échappée"
  ivar: f receives: sel args: args [
    | a k v |
    (facts valueSels includes: sel) ifTrue: [^self].
    (facts readSels includes: sel) ifTrue: [^self].
    k := TyType never. v := TyType never.
    (sel == #add: or: [sel == #addLast: or: [sel == #addFirst:]]) ifTrue: [v := args at: 1]
      ifFalse: [
        sel == #at:put: ifTrue: [k := args at: 1. v := args at: 2]
          ifFalse: [
            sel == #addAll: ifTrue: [v := facts elementTypeOf: (args at: 1). v isNil ifTrue: [^self poison: f]]
              ifFalse: [^escapes add: f]]].
    a := adds at: f ifAbsent: [{TyType never. TyType never}].
    a isNil ifTrue: [^self].
    adds at: f put: {facts join: (a at: 1) with: (self concrete: k). facts join: (a at: 2) with: (self concrete: v)}
  ]
  poison: f [ adds at: f put: nil ]
  TyFlowInferrer class >> readSelectors [
    ^#(#size #isEmpty #notEmpty #isEmptyOrNil #includes: #includesKey: #detect: #detect:ifNone: #inject:into: #anySatisfy:
      #allSatisfy: #count: #at: #at:ifAbsent: #first #last #indexOf: #isNil #notNil #== #~~ #isString #isSymbol
      #remove: #remove:ifAbsent: #removeKey: #removeKey:ifAbsent: #removeFirst #removeLast #keyAtValue:
      #printString #displayString #hash #occurrencesOf: #max #min #sum #isCollection #class #anyOne #includesAll:
      #at:ifPresent: #keyAtValue:ifAbsent: #isArray) , self aliasingSelectors
  ]
  "lectures dont le résultat peut être la collection elle-même (ou la garder : flot)"
  TyFlowInferrer class >> aliasingSelectors [
    ^#(#do: #reverseDo: #doWithIndex: #keysAndValuesDo: #keysDo: #valuesDo: #associationsDo: #collect: #select: #reject:
      #keys #values #removeAll #asArray #asOrderedCollection #asSortedCollection #asSortedCollection: #copy #with:do:
      #printOn: #displayNl #printNl #from:to:do: #copyFrom:to: #reversed #reverse #readStream #associations #sorted:
      #asSet #asBag)
  ]

  "--- passes"
  "analyse d'une méthode ou d'un bloc (fait f) ; résultat"
  inferFact: f [
    | m r stable passes before |
    fact := f.
    m := f method.
    numArgs := m numArgs.
    (specializing == true and: [isChild ~~ true]) ifTrue: [self setEnv: env class: f methodClass].
    outerStored := TyFlowInferrer outerStoredIn: m.
    temps := Dictionary new.
    1 to: numArgs do: [:i | temps at: i - 1 put: (topMode
      ifTrue: [TyType any]
      ifFalse: [(specArgs notNil and: [isChild ~~ true]) ifTrue: [specArgs at: i] ifFalse: [facts argType: i of: f]])].
    passes := 0.
    [passes := passes + 1.
     changedTemps := false.
     specializing == true ifFalse: [facts sitesReset: f].
     r := self pass: m.
     changedTemps not or: [passes >= 4]] whileFalse.
    changedTemps ifTrue: [
      "temporaires qui ne se stabilisent pas : any"
      temps keysDo: [:k | k >= numArgs ifTrue: [temps at: k put: TyType any]].
      specializing == true ifFalse: [facts sitesReset: f].
      r := self pass: m].
    ^r
  ]
  pass: m [
    | pc op x y n live t home p1 p2 p3 |
    home := isChild ~~ true.
    home ifTrue: [homeReturns := OrderedCollection new].
    code := m instVarAt: 5. lits := m literals.
    stack := OrderedCollection new. tags := OrderedCollection new.
    states := Dictionary new. assignedStates := Dictionary new. returns := OrderedCollection new.
    readTemps := Set new.
    assigned := Set new.
    0 to: numArgs - 1 do: [:i | assigned add: i].
    pc := 1. live := true. n := code size.
    [pc <= n] whileTrue: [
      (states includesKey: pc - 1) ifTrue: [
        live ifTrue: [self mergeAt: pc - 1].
        stack := (states at: pc - 1) copy. tags := (stack collect: [:e | nil]) asOrderedCollection.
        assigned := Set withAll: (assignedStates at: pc - 1).
        live := true].
      op := code at: pc.
      x := pc < n ifTrue: [code at: pc + 1] ifFalse: [0].
      y := pc + 1 < n ifTrue: [code at: pc + 2] ifFalse: [0].
      curPc := pc - 1.
      live ifTrue: [
        (self isNilDupJump: op after: p1 and: p2 and: p3)
          ifTrue: [self pop. self nilJump: op to: x + (y * 256)]
          ifFalse: [self step: op x: x y: y]].
      (live and: [op = 17 or: [op = 18 or: [op = 19 or: [op = 20 or: [op = 24 or: [op = 25]]]]]]) ifTrue: [live := false].
      p3 := p2. p2 := p1. p1 := pc.
      pc := pc + (self lengthOf: op)].
    live ifTrue: [returns add: TyType selfType].
    home ifTrue: [returns addAll: homeReturns].
    returns isEmpty ifTrue: [^TyType never].
    t := TyType union: returns asArray.
    ^facts widen: t
  ]
  step: op x: x y: y [
    op = 0 ifTrue: [^self push: TyType selfType].
    op = 1 ifTrue: [^self push: TyType nilType].
    (op = 2 or: [op = 3]) ifTrue: [^self push: (TyType named: 'Boolean')].
    op = 4 ifTrue: [^self push: (self litType: (lits at: x + 1))].
    op = 5 ifTrue: [^self push: (self tempType: x)].
    op = 6 ifTrue: [^self pushIvar: x].
    op = 7 ifTrue: [^self push: (self globalType: (lits at: x + 1))].
    op = 8 ifTrue: [^self push: TyType any].
    op = 9 ifTrue: [self escapeTag: self topTag. tags removeLast; addLast: nil. ^self storeTemp: x].
    op = 10 ifTrue: [self storeIvar: x. tags removeLast; addLast: nil. ^self].
    (op = 11 or: [op = 12]) ifTrue: [self escapeTag: self topTag. tags removeLast; addLast: nil. ^self].
    op = 13 ifTrue: [^self pop].
    op = 14 ifTrue: [| tg | tg := self topTag. ^self push: self top tag: tg].
    (op = 15 or: [op = 28]) ifTrue: [^self send: (lits at: x + 1) argc: y super: false].
    op = 26 ifTrue: [^self send: (lits at: x + 1) argc: 1 super: false].
    op = 16 ifTrue: [^self send: (lits at: x + 1) argc: y super: true].
    (op = 17 or: [op = 19]) ifTrue: [self escapeTag: self topTag. ^returns add: self pop].
    op = 18 ifTrue: [^returns add: TyType selfType].
    op = 20 ifTrue: [^self mergeAt: x + (y * 256)].
    (op = 21 or: [op = 22]) ifTrue: [self pop. ^self mergeAt: x + (y * 256)].
    op = 23 ifTrue: [^self pushBlock: (lits at: x + 1)].
    op = 27 ifTrue: [self escapeTag: self topTag. ^homeReturns add: self top].
    "codes de l'optimiseur, retours d'interruption : jamais dans une méthode installée"
    op >= 24 ifTrue: [^self push: TyType any]
  ]
  "jump after an inlined nil test of a duplicate (isNilDupJump:after:and:and:): JUMP_FALSE taken when
   the value is not nil, JUMP_TRUE when it is nil"
  nilJump: op to: target [
    | v |
    v := stack removeLast.
    stack addLast: (op = 21 ifTrue: [v withoutNil] ifFalse: [TyType nilType]).
    self mergeAt: target.
    stack removeLast; addLast: (op = 21 ifTrue: [TyType nilType] ifFalse: [v withoutNil])
  ]
  pushBlock: b [
    | f c r |
    (b class == CompiledMethod) ifFalse: [^self push: (TyType named: 'BlockClosure')].
    f := facts blockFactOf: b home: fact.
    blockFacts add: f.
    c := self child.
    c homeReturns: homeReturns.
    r := c inferFact: f.
    specializing == true ifFalse: [facts setResult: r of: f].
    self push: (TyType named: 'BlockClosure') tag: {#block. b}
  ]
  homeReturns: aCollection [ homeReturns := aCollection ]

  "indices des temporaires écrits par un bloc imbriqué (STORE_OUTER) : any dans tous les cadres
   (sans suivre la profondeur : prudent)"
  TyFlowInferrer class >> outerStoredIn: m [
    | r |
    r := Set new.
    self addOuterStoredIn: m into: r.
    ^r
  ]
  TyFlowInferrer class >> addOuterStoredIn: m into: r [
    | code pc n op |
    code := m instVarAt: 5. n := code size. pc := 1.
    [pc <= n] whileTrue: [
      op := code at: pc.
      (op = 12 and: [pc + 2 <= n]) ifTrue: [r add: (code at: pc + 2)].
      (op = 23 and: [pc + 1 <= n]) ifTrue: [| b | b := m literals at: (code at: pc + 1) + 1.
        (b class == CompiledMethod) ifTrue: [self addOuterStoredIn: b into: r]].
      pc := pc + (TypeFacts lengthOf: op)]
  ]
]

TypeEnvironment extend [
  "signature déclarée de sel pour une valeur de type t : la signature, nil (pas compris, ou pas de
   classe connue), ou undeclaredSig (compris mais sans déclaration : à chercher dans le code)"
  undeclaredSig [ ^undeclaredSig ifNil: [undeclaredSig := TySig selector: #undeclared args: #() result: TyType any] ]
  declaredSigFor: sel on: t in: ctx [
    | s |
    declaredOnly := true.
    s := [self sigFor: sel on: t in: ctx] ensure: [declaredOnly := false].
    ^s
  ]
]

"La base de faits"
Object subclass: TypeFacts [
  | env classes methods ivars openSels work queued maxVisits maxMembers maxDepth maxTargets timeLimitMs
    complete analyses elapsed openMs fields implMemo defMemo factMemo selfSigMemo sigMemo classMemo anySent progress knownMemo valueSels readSels aliasSels runtimeNames closedMemo argsOpen conformance stamps wholeSystem specs dataSels optimistic reported observed observedOnly usage usageMarks noUsage |
  TypeFacts class >> on: aCollection [ ^self on: aCollection env: TypeEnvironment standard ]
  TypeFacts class >> on: aCollection env: anEnv [ ^self new setEnv: anEnv classes: aCollection ]
  "tout le système"
  TypeFacts class >> system [ ^(self on: TypeStats allClasses) setWholeSystem ]
  setWholeSystem [ wholeSystem := true ]
  "--- mode proposition (épique #279, étape 1) : ce qui n'est pas vu ne compte pas. Un sélecteur
   envoyé hors de l'ensemble ou nommé comme donnée n'est plus ouvert (seul le runtime l'ouvre
   encore), un envoi à un receveur inconnu n'élargit plus les arguments, une contribution any (appel,
   écriture) est laissée de côté s'il y en a d'autres, une sous-classe hors de l'ensemble n'empêche
   plus de typer une variable. Les types obtenus sont des propositions, à valider (étape 4) : une
   telle base n'est jamais donnée au vérificateur (TypeEnvironment>>typeFacts: la refuse)."
  "propositions pour un ensemble de classes : base en mode proposition sur ces classes et sur celles
   qui les appellent (méthodes hors de l'ensemble qui envoient un de leurs sélecteurs défini par au
   plus trois classes du système : un sélecteur commun ramènerait tout le système) ; le rapport et
   les origines ne portent que sur les classes données"
  TypeFacts class >> proposalsFor: aCollection [
    | own sels callers f |
    own := IdentitySet new.
    aCollection do: [:c | own add: c instanceClass; add: c instanceClass class].
    sels := IdentitySet new.
    own do: [:k | k selectors do: [:s | ((self runtimeSelectors includes: s) not and: [(TypeEnvironment standard definersOf: s) size <= 3]) ifTrue: [sels add: s]]].
    callers := IdentitySet new.
    TypeStats allClasses do: [:c | (own includes: c) ifFalse: [
      ({c. c class} anySatisfy: [:k | | found |
        found := false.
        k selectorsAndMethodsDo: [:s :m | found ifFalse: [found := m literals anySatisfy: [:l | l isSymbol and: [sels includes: l]]]].
        found]) ifTrue: [callers add: c]]].
    f := self on: (aCollection asArray , callers asArray).
    f beOptimistic; reportOn: aCollection.
    ^f
  ]
  "classes du rapport (anyOrigins) : toutes celles de l'ensemble par défaut"
  reportOn: aCollection [
    reported := IdentitySet new.
    aCollection do: [:c | reported add: c instanceClass; add: c instanceClass class]
  ]
  callerCount [ ^reported isNil ifTrue: [0] ifFalse: [(classes reject: [:k | reported includes: k]) size // 2] ]
  "types observés à l'exécution (TypeObserver, étape 2) : en mode proposition seulement, réunis aux
   types vus ; ce qui n'a été vu qu'à l'exécution est noté (observedOnly)"
  observed: aTypeObserver [ observed := aTypeObserver. observedOnly := Set new ]
  observedOnly [ ^observedOnly ifNil: [#()] ]
  "type vu (statique) réuni au type observé"
  withObserved: t type: o key: k [
    o isNil ifTrue: [^t].
    "rien de vu, ou seulement any : le type vient de l'exécution seule"
    (t isNever or: [t isAny]) ifTrue: [observedOnly add: k. ^o].
    ^self unionSeen: {t. o}
  ]
  "--- usages (épique #279, étape 3) : en mode proposition, les messages envoyés à un argument ou à
   une variable d'instance (directement, dans le source) sont le protocole requis. Une classe
   proposée qui n'en comprend pas un est retirée (réduite) ; s'il n'en reste aucune, la
   proposition est abandonnée (any) ; plusieurs classes qui restent sont remplacées par leur
   superclasse commune si elle comprend tout (sauf Object) : Integer plutôt que SmallInteger |
   LargePositiveInteger. Les marques (usageMarks : clé -> #reduite, #abandonnee, #generalisee) sont
   celles des types finaux, recalculées par anyOrigins"
  "sans les usages (mesure : ce qu'ils retirent et généralisent)"
  withoutUsage [ noUsage := true ]
  usageMarks [ ^usageMarks ifNil: [usageMarks := Dictionary new] ]
  "sélecteurs envoyés à chaque nom de variable dans une méthode : nom -> Set (mémo par méthode).
   Une variable dont la classe est testée dans la méthode (isString, isKindOf:, class…) n'a pas
   de protocole requis : ce qu'on lui envoie dépend du test (aNode isCascade ifTrue: [aNode messages])"
  sentByName: aMethod [
    usage isNil ifTrue: [usage := IdentityDictionary new].
    ^usage at: aMethod ifAbsentPut: [| d src node tested |
      d := Dictionary new.
      tested := Set new.
      src := aMethod source.
      node := src isNil ifTrue: [nil] ifFalse: [[StParser parseMethod: src] on: Error do: [:e | nil]].
      node isNil ifFalse: [
        node nodesDo: [:n | (n isMessage and: [n receiver notNil and: [n receiver isVariable and: [n receiver isPseudo not]]]) ifTrue: [
          (self class isTypeTest: n selector) ifTrue: [tested add: n receiver name asString].
          (d at: n receiver name asString ifAbsentPut: [Set new]) add: n selector]]].
      tested do: [:v | d removeKey: v ifAbsent: [nil]].
      d]
  ]
  "la classe comprend sel, elle-même ou par toutes ses sous-classes (classe abstraite : Boolean
   n'a pas ifTrue:, True et False l'ont)"
  TypeFacts class >> does: aClass understand: sel [
    | subs |
    (aClass canUnderstand: sel) ifTrue: [^true].
    subs := aClass subclasses.
    ^subs notEmpty and: [subs allSatisfy: [:k | self does: k understand: sel]]
  ]
  TypeFacts class >> isTypeTest: sel [
    (#(#isKindOf: #isMemberOf: #respondsTo: #class #isNil #notNil) includes: sel) ifTrue: [^sel ~~ #isNil & (sel ~~ #notNil)].
    ^sel size > 2 and: [(sel startsWith: 'is') and: [(sel at: 3) isUppercase and: [sel last ~= $: and: [(#(#isEmpty #isEmptyOrNil) includes: sel) not]]]]
  ]
  requiredOfArg: i of: aMethod [
    | names r k |
    names := aMethod numArgs >= i ifTrue: [self argNamesOf: aMethod] ifFalse: [#()].
    names size < i ifTrue: [^#()].
    r := ((self sentByName: aMethod) at: (names at: i) ifAbsent: [#()]) asSet.
    "rangé tel quel dans une variable d'instance (setter, initialisation) : ce qu'on lui envoie"
    k := aMethod methodClass.
    (k notNil and: [classes includes: k]) ifTrue: [
      1 to: k instSize do: [:x | | f |
        (self argStoredBy: aMethod index: x - 1) = i ifTrue: [
          f := self ivarFactNamed: (k allInstVarNames at: x) in: k.
          f isNil ifFalse: [r addAll: (self requiredOfIvar: f)]]]].
    ^r
  ]
  argNamesOf: aMethod [
    | src node |
    src := aMethod source.
    src isNil ifTrue: [^#()].
    node := [StParser parseMethod: src] on: Error do: [:e | nil].
    ^node isNil ifTrue: [#()] ifFalse: [node argumentNames collect: [:a | a asString]]
  ]
  "les méthodes de la classe qui définit la variable et de ses sous-classes de l'ensemble"
  requiredOfIvar: f [
    | r |
    r := Set new.
    ({f definer} , (f definer allSubclasses select: [:k | classes includes: k])) do: [:k |
      k selectors do: [:s | | m |
        m := k compiledMethodAt: s.
        (m primitive <= 0 and: [(m instVarAt: 9) notNil]) ifTrue: [
          ((self sentByName: m) at: f name asString ifAbsent: [nil]) ifNotNil: [:set | r addAll: set]]]].
    ^r
  ]
  "t réduit à ce qui comprend les sélecteurs requis, puis généralisé ; key : la marque"
  byUsage: t required: sels key: key [
    | ms kept named dropped hasNil sup |
    (noUsage == true or: [sels isEmpty or: [t isAny or: [t isNever]]]) ifTrue: [^t].
    ms := t members.
    kept := OrderedCollection new. named := OrderedCollection new.
    dropped := false. hasNil := false.
    ms do: [:m | | c |
      m isNilType ifTrue: [hasNil := true] ifFalse: [
        c := m isRef ifTrue: [self classNamed: m name] ifFalse: [nil].
        c isNil
          ifTrue: [kept add: m]
          ifFalse: [(sels allSatisfy: [:s | self class does: c understand: s])
            ifTrue: [kept add: m. m args isEmpty ifTrue: [named add: c]]
            ifFalse: [dropped := true]]]].
    kept isEmpty ifTrue: [
      dropped ifFalse: [^t].
      self usageMarks at: key put: #abandonnee.
      ^TyType any].
    named size >= 2 & (named size = kept size) ifTrue: [
      sup := self commonSuperclassOf: named.
      (sup notNil and: [sup ~~ Object and: [sels allSatisfy: [:s | self class does: sup understand: s]]]) ifTrue: [| g |
        g := TyType named: sup name asString.
        (self widen: g) printString = (self widen: (TyType union: kept asArray)) printString
          ifFalse: [self usageMarks at: key put: #generalisee].
        kept := OrderedCollection with: g]].
    dropped ifTrue: [self usageMarks at: key put: #reduite].
    hasNil ifTrue: [kept add: TyType nilType].
    ^TyType union: kept asArray
  ]
  commonSuperclassOf: someClasses [
    | s |
    s := someClasses first.
    [s notNil and: [(someClasses allSatisfy: [:c | c == s or: [c inheritsFrom: s]]) not]] whileTrue: [s := s superclass].
    ^s
  ]
  beOptimistic [
    optimistic := true.
    "les sélecteurs ouverts sont relevés à la création : drapeaux reposés"
    methods isNil ifFalse: [methods do: [:f | f isBlock ifFalse: [f open: (self opensSelector: f selector)]]]
  ]
  isOptimistic [ ^optimistic == true ]
  "le sélecteur est-il ouvert (arguments any) ?"
  opensSelector: sel [
    optimistic == true ifTrue: [^self class runtimeSelectors includes: sel].
    ^openSels includes: sel
  ]
  "union des types sans les any s'il en reste d'autres (mode proposition)"
  unionSeen: types [
    | seen |
    optimistic == true ifFalse: [^TyType union: types].
    seen := types reject: [:t | t isAny].
    ^seen isEmpty ifTrue: [TyType union: types] ifFalse: [TyType union: seen]
  ]
  "classes d'une catégorie (paquet P : P et P-…)"
  TypeFacts class >> package: aString [ ^self on: (TypecheckCommand classesOfPackage: aString) ]
  "sélecteurs envoyés par le runtime (st/*.lisp) ou par ses primitives"
  TypeFacts class >> runtimeSelectors [
    ^#(#doesNotUnderstand: #mustBeBoolean #cannotReturn: #value #value: #value:value: #value:value:value:
      #value:value:value:value: #handleInterrupt: #dispatch: #evaluate: #load: #installed: #absorbLoaded
      #defineFromSource: #logDefinition: #logSource:in: #startFromRuntime: #deoptimize #interrupt #primIdle #idle
      #terminateActive #recompileKernel #warmUpBinaryImage #error #basicAt:put: #basicNew: #class #process #error:
      #signal #signal: #run #main #initialize #new #new: #printOn: #printString #displayString #= #hash #finalize
      #lowSpace #startUp #shutDown)
  ]
  "classes dont le runtime écrit les champs (forme fixée, st/22-verify.lisp) : variables any"
  TypeFacts class >> runtimeClassNames [
    ^#(#Behavior #ClassDescription #Class #Metaclass #CompiledMethod #Context #BlockClosure #Process #Semaphore
      #Message #Association #Character #Screen #Rect #StructureMirror #VatSymbols #Vat #Capability #Symbol #String
      #Array #ByteArray #Float #LargePositiveInteger #LargeNegativeInteger #SmallInteger #UndefinedObject #True #False)
  ]
  setEnv: anEnv classes: aCollection [
    env := anEnv.
    classes := IdentitySet new.
    aCollection do: [:c | classes add: c instanceClass; add: c instanceClass class].
    methods := IdentityDictionary new. ivars := IdentityDictionary new.
    implMemo := IdentityDictionary new. defMemo := IdentityDictionary new. factMemo := IdentityDictionary new.
    selfSigMemo := IdentityDictionary new. sigMemo := IdentityDictionary new. classMemo := Dictionary new.
    anySent := IdentitySet new. knownMemo := Dictionary new.
    valueSels := IdentitySet withAll: TyFlowInferrer valueSelectors.
    readSels := IdentitySet withAll: TyFlowInferrer readSelectors.
    aliasSels := IdentitySet withAll: TyFlowInferrer aliasingSelectors.
    runtimeNames := IdentitySet withAll: self class runtimeClassNames.
    maxVisits := 12. maxMembers := 6. maxDepth := 3. maxTargets := 8. timeLimitMs := nil.
    analyses := 0. complete := false.
    classes do: [:k | k selectors do: [:s | | m f |
      m := k compiledMethodAt: s.
      f := TyMethodFact method: m class: k.
      methods at: m put: f.
      self addBlocksOf: m home: f]].
    self takeStamps.
    self computeOpen
  ]
  "--- tenue à jour (épique #258, étape 3). Une copie de la table des méthodes de chaque classe
   (sélecteurs et méthodes compilées) prise au dernier calcul dit, par une comparaison d'identité
   case à case, si la classe a changé (une compilation écrit dans la table tant qu'il y a de la
   place) ; refresh ne relit que celles-là (et, pour tout le système, les classes nouvelles)"
  takeStamps [
    stamps := IdentityDictionary new.
    classes do: [:k | self stamp: k]
  ]
  stamp: k [ stamps at: k put: ((k instVarAt: 2) ifNil: [#()] ifNotNil: [:t | t copy]) ]
  isUnchanged: k [
    | old cur |
    old := stamps at: k ifAbsent: [^false].
    cur := (k instVarAt: 2) ifNil: [#()].
    old size = cur size ifFalse: [^false].
    1 to: old size do: [:i | (old at: i) == (cur at: i) ifFalse: [^false]].
    ^true
  ]
  changedClasses [
    | r |
    r := OrderedCollection new.
    classes do: [:k | (self isUnchanged: k) ifFalse: [r add: k]].
    ^r
  ]
  newClasses [
    | r |
    wholeSystem == true ifFalse: [^#()].
    r := OrderedCollection new.
    TypeStats allClasses do: [:c | (classes includes: c instanceClass) ifFalse: [r add: c instanceClass; add: c instanceClass class]].
    ^r
  ]
  isStale [ ^self changedClasses notEmpty or: [self newClasses notEmpty] ]
  "faits lisibles, une ligne par méthode (arguments, résultat) et par variable d'instance, triées :
   pour comparer deux calculs"
  summary [
    | lines sorted |
    lines := OrderedCollection new.
    self methodFacts do: [:f |
      lines add: f methodClass name , '>>' , f selector , ' ' , (((1 to: f method numArgs) collect: [:i | self argType: i of: f]) inject: '' into: [:a :t | a , t printString , ' ']) , '-> ' , f result printString].
    self ivarFacts do: [:v | lines add: v definer name , '.' , v name , ' : ' , (self typeOfIvar: v) printString].
    sorted := (lines asArray sort; yourself).
    ^sorted inject: '' into: [:a :l | a , l , (String with: Character lf)]
  ]
  addBlocksOf: m home: f [
    m literals do: [:b | (b class == CompiledMethod) ifTrue: [| bf |
      bf := self blockFactOf: b home: f.
      self addBlocksOf: b home: bf]]
  ]
  env [ ^env ]
  valueSels [ ^valueSels ]
  readSels [ ^readSels ]
  aliasSels [ ^aliasSels ]
  classes [ ^classes ]
  "classes dont on rend compte (proposalsFor: : sans les appelantes ajoutées)"
  reportedClasses [ ^reported ifNil: [classes] ]
  maxTargets [ ^maxTargets ]
  maxVisits: n [ maxVisits := n ]
  maxMembers: n [ maxMembers := n ]
  timeLimitMs: n [ timeLimitMs := n ]
  "bloc [:analyses :enFile | …] appelé toutes les 1000 analyses"
  progress: aBlock [ progress := aBlock ]
  isComplete [ ^complete ]
  analyses [ ^analyses ]
  elapsedMs [ ^elapsed ]
  methodFacts [ ^methods values select: [:f | f isBlock not] ]
  factOf: aMethod [ ^methods at: aMethod ifAbsent: [nil] ]
  "fait d'un bloc (créé à sa première rencontre)"
  blockFactOf: b [ ^methods at: b ifAbsent: [nil] ]
  blockFactOf: b home: aFact [
    ^methods at: b ifAbsentPut: [(TyMethodFact method: b class: aFact methodClass) home: aFact; yourself]
  ]
  includesClass: aClass [ ^classes includes: aClass ]

  "--- mémos de la passe (la structure ne change pas pendant run)"
  "implémentations atteintes pour un receveur de la classe c ou d'une sous-classe"
  implementorsOf: sel class: c [
    | per |
    per := implMemo at: c ifAbsentPut: [IdentityDictionary new].
    ^per at: sel ifAbsentPut: [(env implementationsOf: sel class: c subclasses: true) ifNil: [#()]]
  ]
  definersOf: sel [ ^defMemo at: sel ifAbsentPut: [(env definersOf: sel) asArray] ]
  "sélecteur envoyé à un receveur inconnu : arguments any pour toutes ses implémentations (remises
   en file la première fois)"
  sentToAny: sel [
    (anySent includes: sel) ifTrue: [^self].
    anySent add: sel.
    (self definersOf: sel) do: [:k | (self factOf: sel in: k) ifNotNil: [:f | f open ifFalse: [self enqueue: f]]]
  ]
  "fait de la méthode sel définie par k (nil : hors de la base)"
  factOf: sel in: k [
    | per r |
    per := factMemo at: k ifAbsentPut: [IdentityDictionary new].
    r := per at: sel ifAbsentPut: [| m | m := k compiledMethodAt: sel ifAbsent: [nil]. m isNil ifTrue: [#none] ifFalse: [(self factOf: m) ifNil: [#none]]].
    ^r == #none ifTrue: [nil] ifFalse: [r]
  ]
  "signature déclarée (TypeEnvironment>>declaredSigFor:on:in:), gardée par classe et sélecteur pour
   self, une classe sans arguments, sa métaclasse et nil"
  declaredSigFor: sel on: t in: ctx self: selfRef [
    | key memo per r |
    key := nil.
    t isSelfType ifTrue: [key := self liveClassOf: t self: selfRef. memo := selfSigMemo].
    (t isNilType or: [(t isRef and: [t args isEmpty]) or: [t isMeta and: [t instanceType args isEmpty]]]) ifTrue: [
      key := self liveClassOf: t self: selfRef. memo := sigMemo].
    key isNil ifTrue: [^env declaredSigFor: sel on: t in: ctx].
    per := memo at: key ifAbsentPut: [IdentityDictionary new].
    r := per at: sel ifAbsentPut: [(env declaredSigFor: sel on: t in: ctx) ifNil: [#none]].
    ^r == #none ifTrue: [nil] ifFalse: [r]
  ]

  "--- sélecteurs ouverts : envoyés hors de l'ensemble, nommés comme donnée, ou par le runtime"
  openMs [ ^openMs ]
  computeOpen [
    | all t0 |
    t0 := Delay clock.
    openSels := IdentitySet new.
    openSels addAll: self class runtimeSelectors.
    all := IdentitySet new.
    TypeStats allClasses do: [:c | all add: c; add: c class].
    all do: [:k | | inside |
      inside := classes includes: k.
      k selectors do: [:s | self scan: (k compiledMethodAt: s) class: k inside: inside]].
    methods do: [:f | f open: (self opensSelector: f selector)].
    openMs := (Delay clock - t0) // 1000
  ]
  "un sélecteur est ouvert s'il est poussé comme donnée (PUSH_LIT d'un symbole, ou dans un tableau
   littéral) ou envoyé par une méthode hors de l'ensemble ; une variable d'instance est écrite dans
   l'ensemble si une de ses méthodes a un STORE_IVAR"
  scan: m class: k inside: inside [
    | code n pc op lits lens |
    lits := m literals.
    inside ifFalse: [^lits do: [:l | (l class == CompiledMethod) ifTrue: [self scan: l class: k inside: false] ifFalse: [self addDataSymbols: l]]].
    code := m instVarAt: 5. n := code size.
    lens := #(1 1 1 1 2 2 2 2 3 2 2 2 3 1 1 3 3 1 1 1 3 3 3 2 1 1 3 1 3 3 3 3 3 3 3 3).
    pc := 1.
    [pc <= n] whileTrue: [
      op := code at: pc.
      pc < n ifTrue: [
        op = 4 ifTrue: [self addDataSymbols: (lits at: (code at: pc + 1) + 1)].
        (inside not and: [op = 15 or: [op = 16 or: [op = 26 or: [op = 28]]]]) ifTrue: [openSels add: (lits at: (code at: pc + 1) + 1)].
        (inside and: [op = 10]) ifTrue: [(self ivarFactOf: k index: (code at: pc + 1)) ifNotNil: [:v | v stored: true]].
        op = 23 ifTrue: [| b | b := lits at: (code at: pc + 1) + 1.
          (b class == CompiledMethod) ifTrue: [self scan: b class: k inside: inside]]].
      pc := pc + (lens at: op + 1)]
  ]
  addDataSymbols: l [
    l isSymbol ifTrue: [^openSels add: l].
    (l class == Array) ifTrue: [l do: [:e | self addDataSymbols: e]]
  ]
  isOpen: aSymbol [ ^openSels includes: aSymbol ]
  "longueur d'un bytecode (comme TyBytecodeInferrer>>lengthOf:)"
  TypeFacts class >> lengthOf: op [
    "table littérale (un accès au lieu d'une suite de comparaisons) ; au-delà : 3 octets"
    op < 36 ifTrue: [^#(1 1 1 1 2 2 2 2 3 2 2 2 3 1 1 3 3 1 1 1 3 3 3 2 1 1 3 1 3 3 3 3 3 3 3 3) at: op + 1].
    ^3
  ]

  "--- types"
  "union de deux types, élargie (cas courants sans normaliser : même type, never)"
  join: a with: b [
    a == b ifTrue: [^a].
    a isNever ifTrue: [^self widen: b].
    b isNever ifTrue: [^self widen: a].
    (a isAny or: [b isAny]) ifTrue: [^TyType any].
    a printString = b printString ifTrue: [^self widen: a].
    ^self widen: (TyType union: {a. b})
  ]
  "union bornée, profondeur bornée, SmallInteger -> Integer"
  widen: t [
    | w |
    w := self cut: t depth: 0.
    (w isUnion and: [w members size > maxMembers]) ifTrue: [^TyType any].
    ^w
  ]
  "SmallInteger -> Integer, True/False -> Boolean, UndefinedObject -> nil ; un nom qui n'est ni une classe ni un protocole
   connus (paramètre non lié) : any"
  cut: t depth: d [
    t isRef ifTrue: [
      t name = 'SmallInteger' ifTrue: [^TyType named: 'Integer'].
      (t name = 'True' or: [t name = 'False']) ifTrue: [^TyType named: 'Boolean'].
      "nil sous son nom de classe (résultat self d'un envoi à nil) : nil, que le vérificateur sait retirer"
      t name = 'UndefinedObject' ifTrue: [^TyType nilType].
      (self isKnownName: t name) ifFalse: [^TyType any].
      t args isEmpty ifTrue: [^t].
      d >= maxDepth ifTrue: [^TyRef name: t name args: #()].
      ^TyRef name: t name args: (t args collect: [:a | self cut: a depth: d + 1])].
    t isUnion ifTrue: [^TyType union: (t members collect: [:m | self cut: m depth: d])].
    t isBlockType ifTrue: [^TyType named: 'BlockClosure'].
    ^t
  ]
  isKnownName: aString [
    ^knownMemo at: aString ifAbsentPut: [
      (env classInfo: aString) notNil or: [(env isProtocolName: aString) or: [(self classNamed: aString) notNil]]]
  ]
  "classe vivante d'un type (nil : inconnue)"
  liveClassOf: t self: selfRef [
    | c |
    t isNilType ifTrue: [^UndefinedObject].
    t isBlockType ifTrue: [^BlockClosure].
    t isSelfType ifTrue: [^TypeEnvironment classNamed: selfRef].
    t isMeta ifTrue: [c := self classNamed: t instanceType name. ^c isNil ifTrue: [nil] ifFalse: [c class]].
    t isRef ifTrue: [^self classNamed: t name].
    ^nil
  ]
  classNamed: aString [
    ^classMemo at: aString ifAbsentPut: [env liveClassNamed: aString]
  ]
  "collections dont le contenu est suivi d'après les ajouts (classe générique déclarée)"
  isTrackedCollection: aName [
    | info |
    (#('OrderedCollection' 'Set' 'IdentitySet' 'Dictionary' 'IdentityDictionary' 'Array') includes: aName) ifFalse: [^false].
    info := env classInfo: aName.
    ^info notNil and: [info params notEmpty]
  ]
  "type des éléments d'une collection (argument de addAll:), nil si inconnu"
  elementTypeOf: t [
    (t isRef and: [t args size = 1]) ifTrue: [^t args first].
    (t isRef and: [t args size = 2]) ifTrue: [^t args last].
    ^nil
  ]

  "--- faits des variables d'instance"
  "fait de la variable d'indice x pour une méthode de la classe k (nil : non suivie)"
  ivarFactOf: k index: x [
    | d per |
    d := k.
    [d notNil and: [d superclass notNil and: [(self fieldsOf: d superclass) > x]]] whileTrue: [d := d superclass].
    (d isNil or: [(self fieldsOf: d) <= x]) ifTrue: [^nil].
    (self isRuntimeShaped: d) ifTrue: [^nil].
    per := ivars at: d ifAbsentPut: [Dictionary new].
    ^per at: x ifAbsentPut: [TyIvarFact definer: d index: x]
  ]
  "nombre de variables d'instance des instances de c"
  fieldsOf: c [ ^(fields ifNil: [fields := IdentityDictionary new]) at: c ifAbsentPut: [c allInstVarNames size] ]
  isRuntimeShaped: d [
    | c |
    "une métaclasse définit les variables d'instance de sa classe (au-delà des champs de Class)"
    d isMeta ifTrue: [^false].
    c := d.
    [c notNil] whileTrue: [(runtimeNames includes: c name asSymbol) ifTrue: [^true]. c := c superclass].
    ^false
  ]
  "type lu : union des écritures et nil ; collection neuve suivie : avec son contenu ; any si
   personne ne l'écrit dans l'ensemble (runtime, réflexion, autre code)"
  typeOfIvar: f [
    | t |
    t := self writtenTypeOfIvar: f.
    t isAny ifTrue: [^t].
    ^self join: t with: TyType nilType
  ]
  "type des écritures (et du contenu), sans le nil initial"
  writtenTypeOfIvar: f [
    | t c contents |
    "une sous-classe hors de l'ensemble peut écrire la variable : toute la hiérarchie doit y être"
    (f stored and: [(classes includes: f definer) and: [optimistic == true or: [self isClosedHierarchy: f definer]]]) ifFalse: [^TyType any].
    t := self unionSeen: (f writesBy values asArray collect: [:w | w at: 1]).
    (optimistic == true and: [observed notNil]) ifTrue: [
      t := self withObserved: t type: (observed typeOfIvar: f name in: f definer) key: {f definer. f name}].
    optimistic == true ifTrue: [t := self byUsage: t required: (self requiredOfIvar: f) key: {f definer. f name}].
    c := f freshClass.
    (c notNil and: [c ~= #nil]) ifTrue: [
      contents := f contents.
      contents isNil ifFalse: [| info |
        info := env classInfo: c.
        t := info params size = 2
          ifTrue: [TyType named: c args: {self orAny: (contents at: 1). self orAny: (contents at: 2)}]
          ifFalse: [TyType named: c args: {self orAny: (contents at: 2)}]]].
    ^t
  ]
  orAny: t [ ^t isNever ifTrue: [TyType any] ifFalse: [t] ]
  isClosedHierarchy: d [
    ^(closedMemo ifNil: [closedMemo := IdentityDictionary new]) at: d ifAbsentPut: [d allSubclasses allSatisfy: [:k | classes includes: k]]
  ]
  ivarFacts [
    | r |
    r := OrderedCollection new.
    ivars do: [:per | r addAll: per values].
    ^r
  ]
  ivarFactNamed: aString in: aClass [
    | i |
    i := aClass allInstVarNames indexOf: aString.
    i = 0 ifTrue: [^nil].
    ^self ivarFactOf: aClass index: i - 1
  ]

  "--- arguments, résultats, sites"
  "type de l'argument i : union des appels vus ; any pour un sélecteur ouvert ou une méthode figée ;
   un bloc : seulement s'il est suivi"
  argType: i of: f [
    | t |
    (f open or: [f frozen]) ifTrue: [^TyType any].
    (argsOpen == true and: [f isBlock not]) ifTrue: [^TyType any].
    (optimistic ~~ true and: [f isBlock not and: [anySent includes: f selector]]) ifTrue: [^TyType any].
    (f isBlock and: [(self isTrackedBlock: f) not]) ifTrue: [^TyType any].
    t := self unionSeen: (f argsBy values asArray collect: [:a | a at: i ifAbsent: [TyType any]]).
    (optimistic == true and: [observed notNil and: [f isBlock not]]) ifTrue: [
      t := self withObserved: t type: (observed typeOfArg: i of: f method) key: {f method. i}].
    (optimistic == true and: [f isBlock not]) ifTrue: [
      t := self byUsage: t required: (self requiredOfArg: i of: f method) key: {f method. i}].
    ^self widen: t
  ]
  "bloc dont tous les appels sont vus : écrit seulement dans des variables d'instance qui ne
   s'échappent pas, jamais consommé autrement"
  isTrackedBlock: f [ ^f tracked ]
  setResult: r of: f [
    r printString = f result printString ifTrue: [^self].
    f result: r.
    f changedAt: analyses.
    f resultReaders do: [:u | self enqueue: u]
  ]
  sitesReset: f [ f sites: Dictionary new ]
  "--- spécialisations gardées d'une analyse à l'autre (épique #258, étape 3) : méthode -> clé (types
   des arguments) -> {résultat. faits de méthodes lus. variables d'instance lues. date} ; bonne tant
   qu'aucun fait lu n'a changé depuis (date en analyses ; un changement pendant l'analyse qui l'a
   faite la rend caduque)"
  specializationOf: f key: key [
    | e |
    specs isNil ifTrue: [^nil].
    e := (specs at: f ifAbsent: [^nil]) at: key ifAbsent: [^nil].
    ((e at: 2) anySatisfy: [:g | g changedAt >= (e at: 4)]) ifTrue: [^nil].
    ((e at: 3) anySatisfy: [:v | v changedAt >= (e at: 4)]) ifTrue: [^nil].
    ^e
  ]
  specialization: f key: key result: r reads: facts1 ivars: ivars1 [
    specs isNil ifTrue: [specs := IdentityDictionary new].
    (specs at: f ifAbsentPut: [Dictionary new]) at: key put: {r. facts1. ivars1. analyses}
  ]
  noteSite: r at: pc in: f [
    | old |
    old := f sites at: pc ifAbsent: [nil].
    f sites at: pc put: (old isNil ifTrue: [r] ifFalse: [self join: old with: r])
  ]

  "--- point fixe"
  enqueue: aFact [
    | u |
    u := aFact unit.
    (queued includes: u) ifTrue: [^self].
    queued add: u. work addLast: u
  ]
  run [
    work := OrderedCollection new. queued := IdentitySet new.
    self bottomUpOrder do: [:f | self enqueue: f].
    self runWork
  ]
  "méthodes dans l'ordre où les appelées viennent avant leurs appelants (parcours en profondeur,
   ordre de sortie, sur les appels vus dans le code : sélecteurs envoyés et leurs implémentations de
   l'ensemble, au plus maxTargets) : une appelante est analysée quand les résultats de ses appelées
   sont déjà là, ce qui évite de la refaire. L'ordre ne change que le nombre d'analyses."
  bottomUpOrder [
    | roots order seen |
    roots := (methods values select: [:f | f isBlock not]) asArray.
    roots sort: [:a :b | a methodClass name < b methodClass name or: [a methodClass name = b methodClass name and: [a selector <= b selector]]].
    order := OrderedCollection new. seen := IdentitySet new.
    roots do: [:r | (seen includes: r) ifFalse: [| stack |
      seen add: r.
      stack := OrderedCollection with: r -> (ReadStream on: (self staticCalleesOf: r) asArray).
      [stack isEmpty] whileFalse: [| top |
        top := stack last.
        top value atEnd
          ifTrue: [order add: top key. stack removeLast]
          ifFalse: [| g |
            g := top value next.
            (seen includes: g) ifFalse: [seen add: g. stack addLast: g -> (ReadStream on: (self staticCalleesOf: g) asArray)]]]]].
    ^order
  ]
  staticCalleesOf: f [
    | r |
    r := OrderedCollection new.
    self sentSelectorsOf: f method into: (IdentitySet new) do: [:sel | | ks |
      ks := self definersOf: sel.
      ks size <= maxTargets ifTrue: [ks do: [:k | (self factOf: sel in: k) ifNotNil: [:g | g isBlock ifFalse: [r add: g]]]]].
    ^r
  ]
  sentSelectorsOf: m into: seen do: aBlock [
    | code n pc op lits |
    lits := m literals. code := m instVarAt: 5. n := code size.
    pc := 1.
    [pc <= n] whileTrue: [
      op := code at: pc.
      pc < n ifTrue: [
        ((op = 15 or: [op = 16 or: [op = 26 or: [op = 28]]]) and: [(seen includes: (lits at: (code at: pc + 1) + 1)) not]) ifTrue: [
          seen add: (lits at: (code at: pc + 1) + 1). aBlock value: (lits at: (code at: pc + 1) + 1)].
        op = 23 ifTrue: [| b | b := lits at: (code at: pc + 1) + 1.
          (b class == CompiledMethod) ifTrue: [self sentSelectorsOf: b into: seen do: aBlock]]].
      pc := pc + (self class lengthOf: op)]
  ]
  "--- incrémental : méthodes remplacées, ajoutées ou retirées depuis le calcul (classes de
   l'ensemble). Les faits d'une méthode qui n'est plus là sont retirés avec ses contributions ;
   les méthodes nouvelles sont lues (symboles, écritures) et analysées ; ceux qui lisaient les faits
   retirés ou changés sont refaits. Rend le nombre d'analyses faites."
  refresh [
    | before gone fresh changed added |
    before := analyses.
    work := OrderedCollection new. queued := IdentitySet new.
    gone := OrderedCollection new. fresh := OrderedCollection new.
    changed := IdentitySet withAll: self changedClasses.
    added := self newClasses.
    added do: [:k | classes add: k. changed add: k].
    changed isEmpty ifTrue: [^0].
    "implémentations et résultats gardés par l'environnement : d'avant le changement"
    env forgetDerived.
    specs := nil.
    self methodFacts do: [:f | | m |
      (changed includes: f methodClass) ifTrue: [
        m := f methodClass compiledMethodAt: f selector ifAbsent: [nil].
        m == f method ifFalse: [gone add: f]]].
    changed do: [:k | k selectors do: [:s | | m |
      m := k compiledMethodAt: s.
      (methods includesKey: m) ifFalse: [fresh add: {k. m}]]].
    changed do: [:k | self stamp: k].
    (gone isEmpty and: [fresh isEmpty]) ifTrue: [^0].
    "mémos de structure : refaits"
    implMemo := IdentityDictionary new. defMemo := IdentityDictionary new. factMemo := IdentityDictionary new.
    selfSigMemo := IdentityDictionary new. sigMemo := IdentityDictionary new.
    gone do: [:f | self forget: f].
    fresh do: [:km | | f |
      f := TyMethodFact method: (km at: 2) class: (km at: 1).
      methods at: (km at: 2) put: f.
      self addBlocksOf: (km at: 2) home: f.
      self scan: (km at: 2) class: (km at: 1) inside: true.
      f open: (self opensSelector: f selector).
      self enqueue: f.
      "appelants d'une méthode de même sélecteur (redéfinie ou remplacée) : leurs sites changent"
      self methodFacts do: [:g | (g callees anySatisfy: [:c | c selector == f selector]) ifTrue: [self enqueue: g]].
      (self callersBySelector: f selector) do: [:g | self enqueue: g]].
    self runWork.
    ^analyses - before
  ]
  "méthodes dont un site envoie aSymbol (relevé par les sites : sélecteur au pc)"
  callersBySelector: aSymbol [
    ^self methodFacts select: [:g | g sites keys anySatisfy: [:pc | (self selectorAt: pc in: g method) == aSymbol]]
  ]
  "retire le fait f (et ses blocs) et ses contributions"
  forget: f [
    | own |
    own := (methods values select: [:g | g unit == f]) asArray.
    own do: [:g |
      methods removeKey: g method ifAbsent: [nil].
      g callees do: [:c | (c argsBy removeKey: g ifAbsent: [nil]) isNil ifFalse: [self enqueue: c]].
      g resultReaders do: [:r | (methods includesKey: r method) ifTrue: [self enqueue: r]].
      g argsBy keysDo: [:c | (methods includesKey: c method) ifTrue: [self enqueue: c]]].
    f touched do: [:v |
      v writesBy removeKey: f ifAbsent: [nil]. v addsBy removeKey: f ifAbsent: [nil].
      (v escapedBy includes: f) ifTrue: [v escapedBy remove: f].
      v readers do: [:r | (methods includesKey: r method) ifTrue: [self enqueue: r]]].
    self ivarFacts do: [:v | v readers remove: f ifAbsent: [nil]]
  ]
  runWork [
    | start |
    start := Delay clock.
    complete := false.
    [work isEmpty] whileFalse: [| f |
      (timeLimitMs notNil and: [(Delay clock - start) // 1000 > timeLimitMs]) ifTrue: [
        elapsed := (Delay clock - start) // 1000. ^self].
      f := work removeFirst. queued remove: f.
      (methods includesKey: f method) ifTrue: [self analyze: f].
      (progress notNil and: [analyses \\ 1000 = 0]) ifTrue: [progress value: analyses value: work size]].
    complete := true.
    elapsed := (Delay clock - start) // 1000
  ]
  analyze: f [
    | inf top r oldCallees |
    f visits: f visits + 1.
    analyses := analyses + 1.
    f frozen ifTrue: [^self].
    top := f visits > maxVisits.
    top ifTrue: [f frozen: true].
    inf := TyFlowInferrer facts: self unit: f top: top.
    r := inf inferFact: f.
    "primitive : son résultat quand elle réussit (déclaré, sinon any), en plus du code de repli"
    f method primitive > 0 ifTrue: [r := self join: r with: (env declaredResultOf: f selector in: f methodClass)].
    oldCallees := f callees.
    "arguments des appelées : contributions remplacées"
    oldCallees do: [:g | (inf calls includesKey: g) ifFalse: [
      (g argsBy removeKey: f ifAbsent: [nil]) isNil ifFalse: [self enqueue: g]]].
    inf calls keysAndValuesDo: [:g :args | | old |
      old := g argsBy at: f ifAbsent: [nil].
      (old isNil or: [(self sameTypes: old as: args) not]) ifTrue: [g argsBy at: f put: args. self enqueue: g]].
    f callees: (IdentitySet withAll: inf calls keys).
    inf resultReads do: [:g | g resultReaders add: f].
    self applyIvars: inf for: f.
    self applyBlocks: inf for: f.
    self setResult: (top ifTrue: [TyType any] ifFalse: [r]) of: f
  ]
  sameTypes: a as: b [
    a size = b size ifFalse: [^false].
    1 to: a size do: [:i | (a at: i) printString = (b at: i) printString ifFalse: [^false]].
    ^true
  ]
  applyIvars: inf for: f [
    | touched cands |
    touched := IdentitySet new.
    cands := IdentitySet new.
    cands addAll: f touched; addAll: inf writes keys; addAll: inf adds keys; addAll: inf escapes.
    f touched: (IdentitySet new addAll: inf writes keys; addAll: inf adds keys; addAll: inf escapes; yourself) asArray.
    cands do: [:v |
      (inf writes includesKey: v)
        ifTrue: [| old new | old := v writesBy at: f ifAbsent: [nil]. new := inf writes at: v.
          (old isNil or: [(self sameWrite: old as: new) not]) ifTrue: [v writesBy at: f put: new. touched add: v]]
        ifFalse: [(v writesBy removeKey: f ifAbsent: [nil]) isNil ifFalse: [touched add: v]].
      (inf adds includesKey: v)
        ifTrue: [| old new | old := v addsBy at: f ifAbsent: [#none]. new := inf adds at: v.
          (old == #none or: [(old isNil) ~= (new isNil) or: [new notNil and: [(self sameTypes: old as: new) not]]]) ifTrue: [
            v addsBy at: f put: new. touched add: v]]
        ifFalse: [(v addsBy includesKey: f) ifTrue: [v addsBy removeKey: f. touched add: v]].
      (inf escapes includes: v)
        ifTrue: [(v escapedBy includes: f) ifFalse: [v escapedBy add: f. touched add: v]]
        ifFalse: [(v escapedBy includes: f) ifTrue: [v escapedBy remove: f. touched add: v]]].
    touched do: [:v | v changedAt: analyses. v readers do: [:u | self enqueue: u].
      "blocs gardés : suivis ou non"
      v writesBy do: [:w | (w at: 3) isNil ifFalse: [(w at: 3) do: [:b | | bf | bf := self blockFactOf: b. bf isNil ifFalse: [self enqueue: bf]]]]]
  ]
  sameWrite: a as: b [
    ^(a at: 1) printString = (b at: 1) printString and: [(a at: 2) = (b at: 2) and: [
      ((a at: 3) isNil and: [(b at: 3) isNil]) or: [(a at: 3) notNil and: [(b at: 3) notNil and: [(a at: 3) size = (b at: 3) size]]]]]
  ]
  "un bloc est suivi s'il n'est consommé que par des écritures dans des variables qui ne s'échappent pas"
  applyBlocks: inf for: f [
    inf blockFacts do: [:bf | | stores tracked |
      stores := inf storedBlocks at: bf method ifAbsent: [nil].
      tracked := stores notNil and: [(inf escapedBlocks includes: bf method) not and: [stores allSatisfy: [:v | v escapes not]]].
      tracked = bf tracked ifFalse: [bf tracked: tracked. self enqueue: f]]
  ]

  "--- requêtes"
  "arguments inférés de la méthode (tableau de types ; never : jamais appelée dans l'ensemble)"
  argTypesOf: aMethod [
    | f |
    f := self factOf: aMethod.
    f isNil ifTrue: [^nil].
    ^(1 to: aMethod numArgs) collect: [:i | self argType: i of: f]
  ]
  resultOf: aMethod [
    | f |
    f := self factOf: aMethod.
    (f isNil or: [complete not]) ifTrue: [^nil].
    ^f frozen ifTrue: [TyType any] ifFalse: [f result]
  ]
  "receveur possible à chaque site : pc -> type"
  sitesOf: aMethod [ ^(self factOf: aMethod) ifNil: [Dictionary new] ifNotNil: [:f | f sites] ]
  "type d'une variable d'instance (nom) d'une classe ; nil si non suivie"
  ivarTypeNamed: aString in: aClass [
    | f |
    f := self ivarFactNamed: aString in: aClass.
    ^f isNil ifTrue: [nil] ifFalse: [self typeOfIvar: f]
  ]
  "origine d'un fait"
  originOfArg: i of: aMethod [
    | f |
    f := self factOf: aMethod.
    f isNil ifTrue: [^'hors de la base'].
    f open ifTrue: [^'sélecteur ouvert (envoyé hors de l''ensemble, nommé comme donnée ou par le runtime)'].
    f frozen ifTrue: [^'analyse figée (budget)'].
    (anySent includes: f selector) ifTrue: [^'envoyé à un receveur inconnu (any) ou de trop de classes'].
    f argsBy isEmpty ifTrue: [^'aucun appel vu'].
    ^'appels de ' , (f argsBy keys asArray collect: [:g | g method printString]) asSortedCollection asArray printString
  ]
  originOfIvar: aString in: aClass [
    | f |
    f := self ivarFactNamed: aString in: aClass.
    f isNil ifTrue: [^'champ écrit par le runtime'].
    f writesBy isEmpty ifTrue: [^'jamais écrite dans l''ensemble'].
    ^'écrite par ' , (f writesBy keys asArray collect: [:g | g method printString]) asSortedCollection asArray printString
  ]
  "--- origines des any (épique #279, étape 0) : pourquoi un argument ou une variable d'instance sans
   déclaration vaut any. Argument : #analyseFigee, #envoyeParLeRuntime, #nommeCommeDonnee (symbole
   poussé ou dans un tableau littéral : perform:, menus, actions), #envoyeHorsEnsemble,
   #argumentsOuverts, #receveurInconnu (le sélecteur est envoyé à un receveur any ou de trop de
   classes), #appelantPasseAny (un appel vu passe any), #elargi (union trop grande). Variable :
   #nonEcriteDansEnsemble (runtime, réflexion), #sousClasseHorsEnsemble, #valeurCalculee (résultat
   d'un envoi ou d'une primitive), #elargi, ou 'setter', 'initialisation', 'autre méthode' suivi de
   l'origine de l'argument écrit."
  anyOriginOfArg: i of: aMethod [
    | f |
    f := self factOf: aMethod.
    f isNil ifTrue: [^#horsBase].
    (self argType: i of: f) isAny ifFalse: [^nil].
    f frozen ifTrue: [^#analyseFigee].
    (self usageMarks at: {aMethod. i} ifAbsent: [nil]) == #abandonnee ifTrue: [^#incompatibleAvecUsage].
    f open ifTrue: [
      (self class runtimeSelectors includes: f selector) ifTrue: [^#envoyeParLeRuntime].
      (self dataSymbols includes: f selector) ifTrue: [^#nommeCommeDonnee].
      ^#envoyeHorsEnsemble].
    (argsOpen == true and: [f isBlock not]) ifTrue: [^#argumentsOuverts].
    (f isBlock not and: [anySent includes: f selector]) ifTrue: [^#receveurInconnu].
    (f argsBy anySatisfy: [:a | (a at: i ifAbsent: [TyType any]) isAny]) ifTrue: [^#appelantPasseAny].
    ^#elargi
  ]
  "origine racine : pour #appelantPasseAny, celle d'un argument any d'un appelant qui passe any
   (approximation : les sites ne disent pas quelle expression est passée), sur quatre niveaux au
   plus ; 'appelantPasseAny ← …' si elle est trouvée"
  anyRootOfArg: i of: aMethod [
    | o r |
    o := self anyOriginOfArg: i of: aMethod.
    o == #appelantPasseAny ifFalse: [^o].
    r := self rootThroughCallersOf: (self factOf: aMethod) arg: i depth: 4 seen: IdentitySet new.
    ^r isNil ifTrue: [o] ifFalse: ['appelantPasseAny ← ' , r]
  ]
  rootThroughCallersOf: f arg: i depth: d seen: seen [
    d = 0 ifTrue: [^nil].
    (seen includes: f) ifTrue: [^nil].
    seen add: f.
    f argsBy keysAndValuesDo: [:g :a | ((a at: i ifAbsent: [TyType any]) isAny and: [g isBlock not]) ifTrue: [
      1 to: g method numArgs do: [:k | | o |
        o := self anyOriginOfArg: k of: g method.
        o isNil ifFalse: [
          o == #appelantPasseAny
            ifTrue: [(self rootThroughCallersOf: g arg: k depth: d - 1 seen: seen) ifNotNil: [:r | ^r]]
            ifFalse: [^o]]]]].
    ^nil
  ]
  anyOriginOfIvar: f [
    (self typeOfIvar: f) isAny ifFalse: [^nil].
    f stored ifFalse: [^#nonEcriteDansEnsemble].
    (self usageMarks at: {f definer. f name} ifAbsent: [nil]) == #abandonnee ifTrue: [^#incompatibleAvecUsage].
    ((classes includes: f definer) and: [self isClosedHierarchy: f definer]) ifFalse: [^#sousClasseHorsEnsemble].
    f writesBy keysAndValuesDo: [:g :w | (w at: 1) isAny ifTrue: [| k o kind |
      k := self argStoredBy: g method index: f index.
      k isNil ifTrue: [^#valeurCalculee].
      o := self anyRootOfArg: k of: g method.
      kind := g method selector = (f name , ':') asSymbol
        ifTrue: ['setter']
        ifFalse: [(g argsBy keys anySatisfy: [:c | c method methodClass notNil and: [c method methodClass isMeta]])
          ifTrue: ['initialisation'] ifFalse: ['autre méthode']].
      ^kind , ' ← ' , (o ifNil: ['?'])]].
    ^#elargi
  ]
  "symboles nommés comme donnée dans tout le système (poussés par PUSH_LIT ou dans un tableau
   littéral ; pas les sélecteurs envoyés), calculés à la première demande"
  dataSymbols [
    dataSels isNil ifFalse: [^dataSels].
    dataSels := IdentitySet new.
    TypeStats allClasses do: [:c | {c. c class} do: [:k | k selectorsAndMethodsDo: [:s :m | self addPushedSymbolsOf: m]]].
    ^dataSels
  ]
  addPushedSymbolsOf: m [
    | code n pc op lits |
    lits := m literals. code := m instVarAt: 5. n := code size. pc := 1.
    lits do: [:l | l class == Array ifTrue: [self addArraySymbols: l]].
    [pc < n] whileTrue: [
      op := code at: pc.
      op = 4 ifTrue: [| l | l := lits at: (code at: pc + 1) + 1. l isSymbol ifTrue: [dataSels add: l]].
      op = 23 ifTrue: [| b | b := lits at: (code at: pc + 1) + 1. b class == CompiledMethod ifTrue: [self addPushedSymbolsOf: b]].
      pc := pc + (self class lengthOf: op)]
  ]
  addArraySymbols: a [ a do: [:e | e isSymbol ifTrue: [dataSels add: e]. e class == Array ifTrue: [self addArraySymbols: e]] ]
  "numéro (à partir de 1) de l'argument de aMethod rangé tel quel dans la variable d'indice x
   (PUSH_TEMP k suivi de STORE_IVAR x), nil sinon"
  argStoredBy: aMethod index: x [
    | code n pc op |
    code := aMethod instVarAt: 5. n := code size. pc := 1.
    [pc + 3 <= n] whileTrue: [
      op := code at: pc.
      (op = 5 and: [(code at: pc + 1) < aMethod numArgs and: [(code at: pc + 2) = 10 and: [(code at: pc + 3) = x]]]) ifTrue: [^(code at: pc + 1) + 1].
      pc := pc + (self class lengthOf: op)].
    ^nil
  ]
  "{totaux. origine -> descriptions. types proposés} des arguments et variables sans déclaration de l'ensemble
   (méthodes sans primitive ni signature déclarée, variables sans type écrit)"
  anyOrigins [
    | totals r add typed |
    totals := Dictionary new.
    typed := OrderedCollection new.
    #(#arguments #argumentsAny #argumentsNonVus #variables #variablesAny #variablesNonVues) do: [:k | totals at: k put: 0].
    "marques des types vus seulement à l'exécution : celles des types finaux, relus ici (le point
     fixe en a posé pour des types encore incomplets)"
    observed isNil ifFalse: [observedOnly := Set new].
    usageMarks := Dictionary new.
    r := Dictionary new.
    add := [:k :d | (r at: k asString ifAbsentPut: [OrderedCollection new]) add: d].
    ((reported ifNil: [classes]) asArray sort: [:a :b | a printString <= b printString]) do: [:side |
      (side selectors asArray sort; yourself) do: [:sel | | m |
        m := side compiledMethodAt: sel.
        "primitive négative : retour rapide ou setter, sans primitive réelle"
        ((side compositeProvenanceOf: sel) isNil and: [m primitive <= 0 and: [(self isDeclared: sel in: side) not]]) ifTrue: [
          1 to: m numArgs do: [:i | | o ts |
            totals at: #arguments put: (totals at: #arguments) + 1.
            o := self anyRootOfArg: i of: m.
            ts := self argTypesOf: m.
            (o isNil and: [ts notNil and: [(ts at: i) isNever]]) ifTrue: [
              totals at: #argumentsNonVus put: (totals at: #argumentsNonVus) + 1].
            (o isNil and: [ts notNil and: [(ts at: i) isNever not]]) ifTrue: [typed add: (ts at: i)].
            o isNil ifFalse: [
              totals at: #argumentsAny put: (totals at: #argumentsAny) + 1.
              add value: 'argument : ' , o value: side printString , '>>' , sel , ' ' , i printString]]]].
      side instVarNames do: [:n | | f o |
        (env declaredIvarType: n asString in: side) isNil ifTrue: [
          f := self ivarFactNamed: n asString in: side.
          f isNil ifFalse: [
            totals at: #variables put: (totals at: #variables) + 1.
            o := self anyOriginOfIvar: f.
            (o isNil and: [(self writtenTypeOfIvar: f) isNever]) ifTrue: [
              totals at: #variablesNonVues put: (totals at: #variablesNonVues) + 1].
            (o isNil and: [(self writtenTypeOfIvar: f) isNever not]) ifTrue: [typed add: (self widen: (self writtenTypeOfIvar: f))].
            o isNil ifFalse: [
              totals at: #variablesAny put: (totals at: #variablesAny) + 1.
              add value: 'variable : ' , o value: side printString , '.' , n]]]]].
    ^{totals. r. typed}
  ]
  "rapport : parts de any, puis origines par nombre décroissant"
  anyOriginReport [
    | o totals r s pct roots |
    o := self anyOrigins. totals := o at: 1. r := o at: 2.
    pct := [:a :b | b = 0 ifTrue: ['-'] ifFalse: [(a * 100 // b) printString , ' %']].
    s := WriteStream on: String new.
    s nextPutAll: 'arguments any : '; print: (totals at: #argumentsAny); nextPut: $/; print: (totals at: #arguments);
      nextPutAll: ' ('; nextPutAll: (pct value: (totals at: #argumentsAny) value: (totals at: #arguments)); nextPutAll: ')'; nl.
    s nextPutAll: 'variables any : '; print: (totals at: #variablesAny); nextPut: $/; print: (totals at: #variables);
      nextPutAll: ' ('; nextPutAll: (pct value: (totals at: #variablesAny) value: (totals at: #variables)); nextPutAll: ')'; nl.
    s nextPutAll: 'non vus (aucun appel ni écriture vus) : arguments '; print: (totals at: #argumentsNonVus);
      nextPutAll: ', variables '; print: (totals at: #variablesNonVues); nl.
    optimistic == true ifTrue: [| unions mem |
      s nextPutAll: 'par l''usage : réduites '; print: (self usageMarks count: [:v | v == #reduite]);
        nextPutAll: ', abandonnées '; print: (self usageMarks count: [:v | v == #abandonnee]);
        nextPutAll: ', généralisées '; print: (self usageMarks count: [:v | v == #generalisee]); nl.
      unions := 0. mem := 0.
      (o at: 3) do: [:t | | k | k := (t members reject: [:m | m isNilType]) size. k >= 2 ifTrue: [unions := unions + 1. mem := mem + k]].
      s nextPutAll: 'unions (deux membres ou plus, sans nil) : '; print: unions; nextPutAll: ', membres '; print: mem; nl].
    observed isNil ifFalse: [
      s nextPutAll: 'vus seulement à l''exécution : arguments '; print: (self observedOnly count: [:k | (k at: 1) isKindOf: CompiledMethod]);
        nextPutAll: ', variables '; print: (self observedOnly count: [:k | ((k at: 1) isKindOf: CompiledMethod) not]); nl].
    s nextPutAll: 'typés : arguments '; print: (totals at: #arguments) - (totals at: #argumentsAny) - (totals at: #argumentsNonVus);
      nextPutAll: ', variables '; print: (totals at: #variables) - (totals at: #variablesAny) - (totals at: #variablesNonVues); nl.
    s nextPutAll: 'par cause racine :'; nl.
    roots := Dictionary new.
    r keys do: [:k | | i root |
      i := k size. [i > 0 and: [(k at: i) ~= $ ]] whileTrue: [i := i - 1].
      root := k copyFrom: i + 1 to: k size.
      roots at: root put: (roots at: root ifAbsent: [0]) + (r at: k) size].
    (self sortedCounts: roots) do: [:a | s nextPutAll: '  '; print: a value; nextPutAll: '  '; nextPutAll: a key; nl].
    s nextPutAll: 'détail :'; nl.
    (self sortedCounts: (r keys asArray inject: Dictionary new into: [:d :k | d at: k put: (r at: k) size. d]))
      do: [:a | s nextPutAll: '  '; print: a value; nextPutAll: '  '; nextPutAll: a key; nl].
    ^s contents
  ]
  sortedCounts: aDictionary [
    ^((aDictionary keys asArray collect: [:k | k -> (aDictionary at: k)])
      asSortedCollection: [:a :b | a value > b value or: [a value = b value and: [a key <= b key]]]) asArray
  ]
  "graphe d'appels : appelées vues d'une méthode, appelants"
  calleesOf: aMethod [ ^(self factOf: aMethod) ifNil: [#()] ifNotNil: [:f | (f callees collect: [:g | g method]) asArray] ]
  callersOf: aMethod [ ^(self factOf: aMethod) ifNil: [#()] ifNotNil: [:f | (f argsBy keys collect: [:g | g method]) asArray] ]
  "méthodes que rien n'appelle (sélecteur fermé, aucun site de l'ensemble ne les atteint)"
  deadMethods [
    ^((self methodFacts select: [:f | f open not and: [f argsBy isEmpty and: [f selector notNil and: [(anySent includes: f selector) not]]]])
      collect: [:f | f method]) asArray
  ]
  "sites où le receveur peut ne pas comprendre le message : {méthode. pc. sélecteur. classe}"
  possibleDnus [
    | r |
    r := OrderedCollection new.
    self methodFacts do: [:f | f sites keysAndValuesDo: [:pc :t | | sel |
      sel := self selectorAt: pc in: f method.
      sel isNil ifFalse: [t members do: [:m | | c |
        (m isRef or: [m isMeta]) ifTrue: [
          c := self liveClassOf: m self: nil.
          (c notNil and: [(env class: c understands: sel) not]) ifTrue: [r add: {f method. pc. sel. c}]]]]]].
    ^r asArray
  ]
  "sites où le receveur peut être nil (hors variables d'instance : leur nil initial est partout)"
  possibleNils [
    | r |
    r := OrderedCollection new.
    self methodFacts do: [:f | f sites keysAndValuesDo: [:pc :t | | sel |
      (t isUnion and: [t includesNil and: [(f ivarSites includes: pc) not]]) ifTrue: [
        sel := self selectorAt: pc in: f method.
        (sel notNil and: [(UndefinedObject canUnderstand: sel) not]) ifTrue: [r add: {f method. pc. sel}]]]].
    ^r asArray
  ]
  "le nil, étape 4 (#499) : envois à une variable d'instance qui peut être nil après la construction
   (InitCensus>>possibleNilReceivers : {méthode. pc. sélecteur. variable})"
  possibleIvarNils [ ^(InitCensus classes: classes) possibleNilReceivers ]
  selectorAt: pc in: m [
    | code op |
    code := m instVarAt: 5.
    pc + 2 > code size ifTrue: [^nil].
    op := code at: pc + 1.
    (op = 15 or: [op = 16 or: [op = 26 or: [op = 28]]]) ifFalse: [^nil].
    ^m literals at: (code at: pc + 2) + 1
  ]
  "annotations proposées pour une classe (pragmas à écrire)"
  suggestionsFor: aClass [
    | r |
    r := OrderedCollection new.
    aClass instVarNames do: [:n | | t |
      t := self ivarTypeNamed: n in: aClass.
      (t notNil and: [t isAny not]) ifTrue: [r add: '<ivar: #' , n , ' type: ''' , t printString , '''>']].
    aClass selectors asSortedCollection do: [:s | | m args res |
      m := aClass compiledMethodAt: s.
      args := self argTypesOf: m.
      res := self resultOf: m.
      (args notNil and: [res notNil and: [(args anySatisfy: [:a | a isAny not and: [a isNever not]]) or: [res isAny not and: [res isNever not]]]]) ifTrue: [
        r add: s , ' <args: ' , (args collect: [:a | (a isNever ifTrue: [TyType any] ifFalse: [a]) printString]) asArray printString ,
          ' returns: ''' , (res isSelfType ifTrue: ['self'] ifFalse: [res printString]) , '''>']].
    ^r asArray
  ]
  "arguments de toutes les méthodes any (pas ceux des blocs suivis) : les résultats valent pour
   tout appelant, même hors du monde clos (déclarations tirées de la base)"
  argsOpen [ argsOpen := true ]
  "--- déclarations tirées des faits (épique #214, étape 3) : pour chaque méthode de l'ensemble
   sans signature déclarée (en remontant), sans primitive, dont le résultat est connu : arguments
   de la base (monde clos : à relire), résultat d'une base aux arguments ouverts (vaut pour tout
   appelant). Rend {classe. côté (true : classe). signatures} ; chaque signature est relue."
  TypeFacts class >> declarationsFor: aCollection [
    | closed open r |
    closed := self on: aCollection. closed run.
    open := self on: aCollection. open argsOpen. open run.
    (closed isComplete and: [open isComplete]) ifFalse: [^self error: 'base de faits incomplète'].
    r := OrderedCollection new.
    (aCollection asArray collect: [:c | c instanceClass]) asSet asArray
      sort: [:a :b | a name <= b name];
      do: [:c | | iv |
        iv := closed ivarDeclarationsOf: c.
        iv isEmpty ifFalse: [r add: {c name asString. #ivars. iv}].
        {c. c class} do: [:side | | sigs |
          sigs := closed declarationsOf: side results: open.
          sigs isEmpty ifFalse: [r add: {c name asString. side isMeta. sigs}]]].
    ^r asArray
  ]
  "variables d'instance définies par c, sans type écrit, dont la base connaît le type : nom, type des
   écritures (sans le nil initial, comme les déclarations écrites à la main : le vérificateur ne le
   compte pas ; nil y est s'il est écrit tel quel)"
  ivarDeclarationsOf: c [
    | out |
    out := OrderedCollection new.
    c instVarNames doWithIndex: [:n :i | | f t |
      f := self ivarFactOf: c index: (self fieldsOf: c) - c instVarNames size + i - 1.
      (f notNil and: [(env declaredIvarType: n asString in: c) isNil]) ifTrue: [
        t := self writtenTypeOfIvar: f.
        "nil seulement s'il est écrit tel quel : celui qui revient d'une lecture est le nil initial"
        (f writesBy anySatisfy: [:w | (w at: 2) = #nil]) ifFalse: [t := t withoutNil].
        (t isAny not and: [t withoutNil isNever not and: [self isValidSig: 'x -> ' , t printString]]) ifTrue: [
          out add: n asString; add: t printString]]].
    ^out asArray
  ]
  declarationsOf: side results: open [
    | out |
    out := OrderedCollection new.
    (side selectors asArray sort; yourself) do: [:sel | | m res args sig |
      m := side compiledMethodAt: sel.
      ((side compositeProvenanceOf: sel) isNil and: [m primitive = 0 and: [(self isDeclared: sel in: side) not]]) ifTrue: [
        res := open resultOf: m.
        args := self argTypesOf: m.
        (res notNil and: [args notNil and: [res isAny not and: [res isNever not and: [self overridesOf: sel in: side fit: res open: open]]]]) ifTrue: [
          "argument qui peut être nil : any (le nil vu peut être le nil initial d'une variable lue)"
          sig := self sigString: sel args: (args collect: [:a | (a isNever or: [a includesNil]) ifTrue: [TyType any] ifFalse: [a]]) result: res.
          (self isValidSig: sig) ifTrue: [out add: sig]]]].
    ^out asArray
  ]
  "une signature déclarée sur side vaut aussi pour ses sous-classes (la recherche remonte) : chaque
   redéfinition non déclarée doit avoir un résultat qui s'y range"
  overridesOf: sel in: side fit: res open: open [
    side allSubclasses do: [:k | (k includesSelector: sel) ifTrue: [| m r |
      m := k compiledMethodAt: sel.
      r := (open factOf: sel in: k) isNil ifTrue: [env inferredResultOf: sel in: k] ifFalse: [open resultOf: m].
      r isNil ifTrue: [^false].
      res isSelfType
        ifTrue: [r isSelfType ifFalse: [^false]]
        ifFalse: [
          r isSelfType ifTrue: [r := TyRef name: k instanceClass name asString args: #()].
          (r isAny or: [(env isAssignable: r to: res) not]) ifTrue: [^false]]]].
    ^true
  ]
  isDeclared: sel in: side [
    | k |
    k := side.
    [k notNil] whileTrue: [| info |
      env loadAnnotationsOf: k instanceClass.
      info := env classInfo: k instanceClass name asString.
      (info notNil and: [(info declaredSigFor: sel meta: k isMeta) notNil]) ifTrue: [^true].
      k := k superclass].
    ^false
  ]
  sigString: sel args: args result: res [
    | s kws |
    s := WriteStream on: String new.
    args isEmpty
      ifTrue: [s nextPutAll: sel]
      ifFalse: [
        kws := (sel numArgs = 1 and: [sel first isLetter not])
          ifTrue: [{sel asString}]
          ifFalse: [((sel asString splitOn: $:) reject: [:k | k isEmpty]) collect: [:k | k , ':']].
        kws doWithIndex: [:k :i | i > 1 ifTrue: [s space]. s nextPutAll: k; space; nextPutAll: (args at: i) printString]].
    s nextPutAll: ' -> '; nextPutAll: (res isSelfType ifTrue: ['self'] ifFalse: [res printString]).
    ^s contents
  ]
  "la signature se relit (types écrits valides et connus)"
  isValidSig: aString [
    ^[| s |
      s := TypeParser parseSignature: aString.
      (s args , {s result}) allSatisfy: [:t | (env unknownNamesIn: t in: TyContext new) isEmpty]] on: Error do: [:e | false]
  ]
  "parts de any dans la base : {arguments any. arguments. variables any. variables}"
  anyShares [
    | aa an ia in |
    aa := 0. an := 0. ia := 0. in := 0.
    self methodFacts do: [:f | 1 to: f method numArgs do: [:i | | t |
      t := self argType: i of: f.
      an := an + 1. (t isAny or: [t isNever]) ifTrue: [aa := aa + 1]]].
    classes do: [:k | k isMeta ifFalse: [k instVarNames doWithIndex: [:n :i | | t |
      t := self ivarTypeNamed: n in: k.
      in := in + 1.
      (t isNil or: [t isAny or: [t withoutNil isNever]]) ifTrue: [ia := ia + 1]]]].
    ^{aa. an. ia. in}
  ]
  "--- vérification contre l'exécution : valeurs des variables d'instance des objets vivants (un
   parcours du tas) et classes vues à chaque site d'envoi (profil des méthodes traduites par le JIT,
   CompiledMethod>>sendProfile) ; les mandataires (DbStub, MembraneRef, FarRef, Promise, LightRef)
   passent partout. Rend {valeurs vues. écarts} ; un écart : {classe. variable ou méthode. classe
   vue. type}"
  verifyLive [
    | seen bad |
    seen := 0. bad := OrderedCollection new.
    "un parcours par classe (filtre de la primitive : aucun message aux objets parcourus)"
    Smalltalk gc.
    classes do: [:k | | checked |
      checked := (0 to: (self fieldsOf: k) - 1) select: [:i | (self ivarFactOf: k index: i) ifNil: [false] ifNotNil: [:f | f stored]].
      (checked isEmpty or: [(k inheritsFrom: Object) not]) ifFalse: [
        [(HeapWalker on: k) do: [:o | checked do: [:i | | f t v |
          f := self ivarFactOf: k index: i.
          t := self typeOfIvar: f.
          v := o instVarAt: i + 1.
          seen := seen + 1.
          (self value: v conforms: t) ifFalse: [bad add: {k. f name. self classOfValue: v. t}]]]]
          on: HeapWalkError do: [:e | e return: nil]]].
    self methodFacts , (methods values select: [:f | f isBlock]) do: [:f | | prof |
      prof := f method sendProfile.
      prof isNil ifFalse: [prof do: [:site | | t |
        t := f sites at: (site at: 1) - 3 ifAbsent: [nil].
        t isNil ifFalse: [(site at: 2) do: [:c |
          seen := seen + 1.
          (self class: c conforms: t self: f methodClass) ifFalse: [bad add: {f methodClass. f method. c. t}]]]]]].
    ^{seen. bad asArray}
  ]
  "valeurs vivantes comparées aux types : TypeConformance (84-typesboundary.st), classes de l'environnement"
  conformance [ ^conformance ifNil: [conformance := TypeConformance resolver: [:n | self classNamed: n]] ]
  isProxyClassName: aName [ ^self conformance isProxyClassName: aName ]
  classOfValue: v [ ^self conformance classOfValue: v ]
  value: v conforms: t [ ^self conformance value: v conforms: t ]
  class: c conforms: t self: k [ ^self conformance class: c conforms: t self: k ]
  printOn: aStream [
    aStream nextPutAll: 'TypeFacts('; print: (classes size // 2); nextPutAll: ' classes, '; print: self methodFacts size;
      nextPutAll: ' méthodes, '; print: analyses; nextPutAll: ' analyses'.
    complete ifFalse: [aStream nextPutAll: ', incomplète'].
    aStream nextPutAll: ')'
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array BlockClosure Character CompiledMethod Delay Dictionary Error HeapWalkError HeapWalker
  IdentityDictionary IdentitySet InitCensus Object OrderedCollection ReadStream Set Smalltalk StParser String
  TyBytecodeInferrer TyContext TyRef TySig TyType TypeConformance TypeEnvironment TypeParser TypeStats
  TypecheckCommand UndefinedObject WriteStream"
