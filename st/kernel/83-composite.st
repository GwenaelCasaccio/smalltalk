"Classes par composition (docs/composites.md, journal/composites.md). Un composant est une
 sous-classe directe de Component : ses variables d'instance sont son état privé, ses méthodes son
 code ; il ne s'instancie pas. Un composite est une sous-classe directe de Composite décrite par un
 CompositeLayout (emplacements nommés → composants) et **aplatie** en classe ordinaire : champs
 `emplacement.champ` mis bout à bout, méthodes des composants recompilées dans le composite avec la
 portée de leur composant (prim 143 à trois arguments : seuls leurs champs sont visibles ; `local`
 envoie à leur emplacement ; pas de super), sous le sélecteur privé `sélecteur@emplacement` et sous
 le sélecteur public quand le composite l'exporte. Les méthodes écrites dans le composite ne voient
 que ses champs et envoient aux emplacements par leur nom (`store add: x` = `add:@store`). Le runtime
 ne voit qu'une classe ordinaire."

Error subclass: CompositeError [
  | problems |
  problems [ ^problems ifNil: [#()] ]
  problems: aCollection [ problems := aCollection asArray ]
  description [ ^'composite error' ]
]

Object subclass: Component [
  Component class >> new [ ^CompositeError new signal: 'a component is not instantiated (' , self name , ') : put it in a composite' ]
  "composant utilisable : sous-classe directe de Component, de forme pointeurs"
  Component class >> isComponentClass [ ^self ~~ Component and: [self superclass == Component and: [self instanceFormat = 0]] ]
  "champs privés (noms, dans l'ordre)"
  Component class >> fieldNames [ ^self instVarNames collect: [:n | n asSymbol] ]
  "sélecteurs offerts au composite (exportés par défaut) : toutes ses méthodes sauf initialize et
   migrateFrom: (appelé quand ce composant en remplace un autre dans un composite existant)"
  Component class >> provides [ ^(self selectors reject: [:s | s == #initialize or: [s == #migrateFrom:]]) asArray ]
  "sélecteurs que self (le composite) doit comprendre"
  Component class >> requires [ ^#() ]
  "--- un changement du composant remonte les composites qui l'utilisent (méthodes aplaties,
   champs, empreintes) ; un composite que le changement rend incorrect le signale"
  "tout ou rien : si un composite refuse le changement, l'ancienne méthode revient"
  Component class >> primCompile: aString [
    | r sel old |
    sel := [(StParser parseMethod: aString) selector] on: Error do: [:e | nil].
    old := sel isNil ifTrue: [nil] ifFalse: [self compiledMethodAt: sel ifAbsent: [nil]].
    r := super primCompile: aString.
    (r isKindOf: CompiledMethod) ifFalse: [^r].
    [self remountComposites] on: CompositeError do: [:e |
      old isNil ifTrue: [super primRemoveSelector: r selector] ifFalse: [self primInstall: old selector: r selector].
      self remountComposites.
      ^CompositeError new problems: e problems; signal: e messageText , ' (' , self name , '>>' , r selector , ' not changed)'].
    ^r
  ]
  Component class >> primRemoveSelector: aSymbol [
    | r |
    r := super primRemoveSelector: aSymbol.
    r == true ifTrue: [self remountComposites].
    ^r
  ]
  Component class >> instanceVariableNames: aString [
    super instanceVariableNames: aString.
    self remountComposites
  ]
  Component class >> remountComposites [
    | visibles variants |
    self isComponentClass ifFalse: [^self].
    visibles := OrderedCollection new. variants := OrderedCollection new.
    Composite layouts keysAndValuesDo: [:cls :l |
      (l uses: self) ifTrue: [l visible isNil ifTrue: [visibles add: cls] ifFalse: [variants add: cls]]].
    visibles do: [:cls | cls remount: [:l | ] migrating: nil].
    variants do: [:cls | cls layout remountVariant: cls]
  ]
]

"description d'un composite, et son montage (tout est vérifié avant que rien ne change)"
Object subclass: CompositeLayout [
  | name ownFields slots exports origins resolutions exclusions aliases hidden methods initOrder visible variants exactMethods |
  CompositeLayout class >> name: aSymbol fields: names slots: anArray [
    ^self new setName: aSymbol fields: names slots: anArray
  ]
  setName: aSymbol fields: names slots: anArray [
    name := aSymbol asSymbol.
    ownFields := (names isString ifTrue: [names substrings] ifFalse: [names]) asArray collect: [:n | n asSymbol].
    slots := anArray asArray collect: [:a | a key asSymbol -> a value].
    origins := Dictionary new.
    resolutions := Dictionary new.
    exclusions := OrderedCollection new.
    aliases := OrderedCollection new.
    hidden := Set new.
    methods := OrderedCollection new
  ]
  name [ ^name ]
  ownFields [ ^ownFields ]
  "Array d'Associations emplacement -> composant, dans l'ordre"
  slots [ ^slots ]
  slotNames [ ^slots collect: [:a | a key] ]
  componentAt: aSlot [ ^(slots detect: [:a | a key == aSlot] ifNone: [^nil]) value ]
  "Dictionary sélecteur public -> #(emplacement sélecteur du composant)"
  exports [ ^exports ]
  resolutions [ ^resolutions ]
  exclusions [ ^exclusions ]
  aliases [ ^aliases ]
  hidden [ ^hidden ]
  "provenance de chaque méthode aplatie : sélecteur installé -> #(emplacement composant sélecteur)"
  origins [ ^origins ]
  originOf: aSymbol [ ^origins at: aSymbol ifAbsent: [nil] ]
  isFlattened: aSymbol [ ^origins includesKey: aSymbol ]
  "une méthode écrite dans le composite remplace la méthode aplatie de même sélecteur : elle est
   à lui (gardée et recompilée au remontage)"
  noteOwn: aSymbol [ origins removeKey: aSymbol ifAbsent: [nil]. exports isNil ifFalse: [exports removeKey: aSymbol ifAbsent: [nil]] ]

  "--- construction (Composite build: #Nom)"
  field: aSymbol [ ownFields := ownFields , {aSymbol asSymbol} ]
  slot: aSlot is: aComponent [ slots := slots , {aSlot asSymbol -> aComponent} ]
  "conflit : le sélecteur public vient de cet emplacement"
  resolve: aSelector with: aSlot [ resolutions at: aSelector asSymbol put: aSlot asSymbol ]
  "cet emplacement n'exporte pas ce sélecteur (il garde sa méthode privée)"
  exclude: aSelector from: aSlot [ exclusions add: {aSelector asSymbol. aSlot asSymbol} ]
  "exporte la méthode d'un emplacement sous un autre nom"
  alias: newSelector for: aSelector from: aSlot [ aliases add: {newSelector asSymbol. aSelector asSymbol. aSlot asSymbol} ]
  "retire un export"
  hide: aSelector [ hidden add: aSelector asSymbol ]
  "méthode écrite dans le composite, compilée au montage (compte pour les requires)"
  method: aString [ methods add: aString ]
  "définition complète (syntaxe) : les méthodes de method: remplacent celles que le composite avait"
  exactMethods [ exactMethods := true ]
  keepsOldMethods [ ^exactMethods ~~ true ]

  "--- variantes par instance : une classe cachée par combinaison d'emplacements, sous-classe
   privée de Composite (prim 314, sans globale), mise en cache dans la description du composite
   visible ; `class` y rend le composite visible"
  "composite visible (nil : c'est lui)"
  visible [ ^visible ]
  visible: aClass [ visible := aClass ]
  variants [ ^variants ifNil: [variants := Dictionary new] ]
  "clé d'une combinaison : `emplacement=Composant` dans l'ordre des emplacements"
  variantKey [
    | w |
    w := WriteStream on: String new.
    slots do: [:a | w nextPutAll: a key; nextPut: $=; nextPutAll: a value name] separatedBy: [w nextPut: $,].
    ^w contents
  ]
  "classe cachée de la combinaison où aSlot tient aComponent (créée au premier besoin)"
  variantWith: aComponent at: aSlot for: visibleClass [ ^self variantWithSlots: {aSlot -> aComponent} for: visibleClass ]
  variantWithSlots: assocs for: visibleClass [
    | l key cls p |
    l := self copyForRemount.
    assocs do: [:a | l setSlot: a key to: a value].
    key := l variantKey.
    key = (visibleClass layout variantKey) ifTrue: [^visibleClass].
    ^visibleClass layout variants at: key ifAbsent: [
      l visible: visibleClass.
      (visibleClass ownMethodSourcesFor: visibleClass layout) do: [:src | l method: src].
      p := l problemsFor: nil.
      p isEmpty ifFalse: [^CompositeError new problems: p; signal: name , ' : ' , p first].
      cls := Composite primPrivateSubclass: (name , '[' , key , ']') mirror: StructureMirror system.
      l installIn: cls replacing: nil.
      l compile: 'class [ ^' , name , ' ]' in: cls scope: l ownScope.
      l noteVariantClass.
      visibleClass layout variants at: key put: cls]
  ]
  "la méthode class d'une variante est engendrée : elle compte comme aplatie"
  noteVariantClass [ origins at: #class put: {nil. nil. #class} ]
  "variante remontée sur place (un de ses composants a changé, ou le composite visible a été
   remonté : aBlock y applique le même changement ; champs gardés par nom)"
  remountVariant: cls [ ^self remountVariant: cls applying: [:l | ] ]
  remountVariant: cls applying: aBlock [
    | l p vis |
    vis := visible.
    l := self copyForRemount.
    aBlock value: l.
    l visible: vis.
    p := l problemsFor: cls.
    p isEmpty ifFalse: [^CompositeError new problems: p; signal: cls name , ' : ' , p first].
    l installIn: cls replacing: self.
    l compile: 'class [ ^' , vis name , ' ]' in: cls scope: l ownScope.
    l noteVariantClass.
    l variantKey = vis layout variantKey ifFalse: [vis layout variants at: l variantKey put: cls]
  ]
  "ce composant est-il dans un emplacement ?"
  uses: aComponent [ ^slots anySatisfy: [:a | a value == aComponent] ]

  "--- remontage (remplacement, retrait) : copie de la description, règles comprises"
  copyForRemount [ ^self shallowCopy postCopyLayout ]
  postCopyLayout [
    slots := slots copy. resolutions := resolutions copy. exclusions := exclusions copy.
    aliases := aliases copy. hidden := hidden copy. methods := OrderedCollection new.
    origins := Dictionary new. exports := nil. initOrder := nil. visible := nil. variants := nil
  ]
  setSlot: aSlot to: aComponent [ slots := slots collect: [:a | a key == aSlot ifTrue: [aSlot -> aComponent] ifFalse: [a]] ]
  "retire l'emplacement et les règles qui le nomment"
  removeSlotNamed: aSlot [
    slots := (slots reject: [:a | a key == aSlot]) asArray.
    resolutions := resolutions reject: [:v | v == aSlot].
    exclusions := exclusions reject: [:e | (e at: 2) == aSlot].
    aliases := aliases reject: [:e | (e at: 3) == aSlot]
  ]

  "--- champs"
  "nom aplati d'un champ de composant"
  fieldName: aField slot: aSlot [ ^(aSlot , '.' , aField) asSymbol ]
  "tous les champs du composite : les siens, puis ceux de chaque emplacement"
  fieldNames [
    | r |
    r := OrderedCollection withAll: ownFields.
    slots do: [:a | a value fieldNames do: [:f | r add: (self fieldName: f slot: a key)]].
    ^r asArray
  ]
  "champs vus par les méthodes de l'emplacement aSlot (nil : le composite lui-même) : leur nom à
   leur rang, nil ailleurs"
  visibleFieldsFor: aSlot [
    | r |
    r := OrderedCollection new.
    ownFields do: [:f | r add: (aSlot isNil ifTrue: [f] ifFalse: [nil])].
    slots do: [:a | a value fieldNames do: [:f | r add: (a key == aSlot ifTrue: [f] ifFalse: [nil])]].
    ^r asArray
  ]

  "--- sélecteurs et portées"
  "sélecteur privé d'une méthode de composant : `sélecteur@emplacement` (même nombre d'arguments :
   numArgs compte les deux-points et regarde le premier caractère)"
  privateSelector: aSymbol slot: aSlot [ ^(aSymbol , '@' , aSlot) asSymbol ]
  suffixFor: aSlot [ ^'@' , aSlot ]
  "portée de compilation (#(champs refs sélecteur sansSuper), voir primCompile:scope:mirror:) :
   méthode d'un emplacement (local = lui) ou du composite (nil : les emplacements par leur nom)"
  scopeFor: aSlot selector: aSymbol [
    aSlot isNil ifTrue: [^{self visibleFieldsFor: nil. self slotRefs. aSymbol. false}].
    ^{self visibleFieldsFor: aSlot. {'local'. self suffixFor: aSlot}. aSymbol. true}
  ]
  slotRefs [
    | r |
    r := OrderedCollection new.
    slots do: [:a | r add: a key asString; add: (self suffixFor: a key)].
    ^r asArray
  ]
  ownScope [ ^self scopeFor: nil selector: nil ]

  "--- vérification (rien n'est changé) : liste des problèmes"
  problemsFor: cls [
    | r seen |
    r := OrderedCollection new.
    (name isEmpty or: [name first isUppercase not]) ifTrue: [r add: 'composite name must start with an uppercase letter'].
    seen := Set new.
    ownFields do: [:f |
      (self isIdentifier: f) ifFalse: [r add: 'bad field name ' , f printString].
      (seen includes: f) ifTrue: [r add: 'duplicate field ' , f printString].
      seen add: f].
    slots isEmpty ifTrue: [r add: 'a composite needs at least one component'].
    slots do: [:a |
      (self isIdentifier: a key) ifFalse: [r add: 'bad slot name ' , a key printString].
      (a key == #local or: [#(#self #super #nil #true #false #thisContext) includes: a key])
        ifTrue: [r add: 'reserved slot name ' , a key printString].
      (seen includes: a key) ifTrue: [r add: 'duplicate slot or field ' , a key printString].
      seen add: a key.
      ((a value isKindOf: Behavior) and: [a value isMeta not and: [(a value respondsTo: #isComponentClass) and: [a value isComponentClass]]])
        ifFalse: [r add: a key , ' : ' , a value printString , ' is not a component (a direct subclass of Component)']
        ifTrue: [a value classVarNames isEmpty ifFalse: [r add: a key , ' : ' , a value name , ' has class variables (not supported in a component)']]].
    r isEmpty ifFalse: [^r asArray].
    self checkRules: r.
    r isEmpty ifFalse: [^r asArray].
    self computeExports: r for: cls.
    r isEmpty ifFalse: [^r asArray].
    self checkRequires: r for: cls.
    self checkLocalSends: r for: cls.
    r isEmpty ifTrue: [self computeInitOrder: r].
    self checkOwnInitialize: r for: cls.
    self checkOwnCompile: r for: cls.
    ^r asArray
  ]
  "--- initialisation synchronisée : l'initialize de chaque composant (initialize@emplacement),
   dans l'ordre des dépendances (A requiert un sélecteur exporté par B : B d'abord ; sinon l'ordre
   des emplacements), appelé par la méthode engendrée initializeComponents"
  initOrder [ ^initOrder ]
  computeInitOrder: r [
    | deps done order visit cycle |
    deps := Dictionary new.
    slots do: [:a | | d |
      d := OrderedCollection new.
      a value requires do: [:s | | from |
        from := exports at: s ifAbsent: [nil].
        (from notNil and: [(from at: 1) ~~ a key and: [(d includes: (from at: 1)) not]]) ifTrue: [d add: (from at: 1)]].
      deps at: a key put: d].
    done := Dictionary new.
    order := OrderedCollection new.
    cycle := nil.
    visit := nil.
    visit := [:slot :path |
      (done at: slot ifAbsent: [nil]) == #doing ifTrue: [cycle isNil ifTrue: [cycle := path , {slot}]].
      (done includesKey: slot) ifFalse: [
        done at: slot put: #doing.
        (deps at: slot) do: [:d | visit value: d value: (path , {slot})].
        done at: slot put: #done.
        order add: slot]].
    slots do: [:a | visit value: a key value: #()].
    cycle isNil ifFalse: [^r add: 'initialization cycle: ' , (self joined: cycle)].
    initOrder := order asArray
  ]
  "chaque méthode du composite se compile avec ses champs et ses emplacements (vérifiée par le
   compilateur Smalltalk en mode modèle : rien n'est installé)"
  checkOwnCompile: r for: cls [
    (self ownSourcesFor: cls) do: [:src | | node c |
      node := [StParser parseMethod: src] on: StParseError do: [:e | nil].
      node isNil
        ifTrue: [r add: 'composite method: syntax error in ' , src printString]
        ifFalse: [
          c := StCompiler new.
          c scope: {nil. self slotRefs. nil. false}.
          (c checkMethod: node ivars: (ownFields collect: [:f | f asString]) classVars: #() globals: #())
            ifFalse: [r add: 'composite method ' , node selector , ' : ' , c errorMessage]]]
  ]
  "une méthode initialize écrite dans le composite doit appeler initializeComponents"
  checkOwnInitialize: r for: cls [
    (self ownSourcesFor: cls) do: [:src | | node |
      node := [StParser parseMethod: src] on: Error do: [:e | nil].
      (node notNil and: [node selector == #initialize]) ifTrue: [| found |
        found := false.
        node nodesDo: [:n | (n isMessage and: [n selector == #initializeComponents]) ifTrue: [found := true]].
        found ifFalse: [r add: 'the composite initialize must send initializeComponents']]]
  ]
  "texte de initializeComponents : `store initialize. walk initialize` (envois aux emplacements),
   seulement pour les composants qui ont un initialize"
  initializeComponentsSource [
    | w |
    w := WriteStream on: String new.
    w nextPutAll: 'initializeComponents ['.
    initOrder do: [:slot |
      ((self componentAt: slot) includesSelector: #initialize) ifTrue: [w nextPutAll: ' '; nextPutAll: slot; nextPutAll: ' initialize.']].
    w nextPutAll: ' ]'.
    ^w contents
  ]
  isIdentifier: aSymbol [
    aSymbol isEmpty ifTrue: [^false].
    aSymbol first isLetter ifFalse: [^false].
    ^aSymbol allSatisfy: [:c | c isLetter or: [c isDigit or: [c = $_]]]
  ]
  "règles qui nomment un emplacement ou un sélecteur absent"
  checkRules: r [
    resolutions keysAndValuesDo: [:s :slot |
      (self componentAt: slot) isNil
        ifTrue: [r add: 'resolve: ' , s printString , ' names no slot ' , slot printString]
        ifFalse: [((self componentAt: slot) provides includes: s) ifFalse: [r add: 'resolve: ' , slot , ' does not provide ' , s printString]]].
    exclusions do: [:e |
      (self componentAt: (e at: 2)) isNil ifTrue: [r add: 'exclude: ' , (e at: 1) printString , ' names no slot ' , (e at: 2) printString]].
    aliases do: [:e | | c |
      c := self componentAt: (e at: 3).
      c isNil
        ifTrue: [r add: 'alias: ' , (e at: 1) printString , ' names no slot ' , (e at: 3) printString]
        ifFalse: [
          (c includesSelector: (e at: 2)) ifFalse: [r add: 'alias: ' , (e at: 3) , ' has no method ' , (e at: 2) printString].
          (e at: 1) numArgs = (e at: 2) numArgs ifFalse: [r add: 'alias: ' , (e at: 1) printString , ' and ' , (e at: 2) printString , ' differ in arguments']]]
  ]
  isExcluded: aSelector from: aSlot [ ^exclusions anySatisfy: [:e | (e at: 1) == aSelector and: [(e at: 2) == aSlot]] ]
  "sélecteurs des méthodes écrites dans le composite : celles de la construction, et celles déjà
   dans la classe (remontage) — elles l'emportent sur les composants"
  ownSelectorsFor: cls [
    | r old |
    r := Set new.
    methods do: [:src | r add: (self selectorOfSource: src)].
    (cls notNil and: [self keepsOldMethods]) ifTrue: [
      old := cls layout.
      cls selectorsAndMethodsDo: [:s :m | (old notNil and: [old isFlattened: s]) ifFalse: [r add: s]]].
    ^r
  ]
  selectorOfSource: aString [ ^[(StParser parseMethod: aString) selector] on: Error do: [:e | nil] ]
  "exports : chaque sélecteur offert par un seul emplacement (moins les exclusions) ; offert par
   plusieurs : celui de resolve:, sinon conflit ; puis les alias ; moins hide: et les méthodes du
   composite"
  computeExports: r for: cls [
    | by own |
    own := self ownSelectorsFor: cls.
    by := Dictionary new.
    slots do: [:a |
      a value provides do: [:s |
        ((self isExcluded: s from: a key) or: [own includes: s])
          ifFalse: [(by at: s ifAbsentPut: [OrderedCollection new]) add: a key]]].
    exports := Dictionary new.
    (by keys asArray sort: [:x :y | x <= y]) do: [:s | | who pick |
      who := by at: s.
      pick := who size = 1 ifTrue: [who first] ifFalse: [resolutions at: s ifAbsent: [nil]].
      (pick notNil and: [who includes: pick])
        ifTrue: [exports at: s put: {pick. s}]
        ifFalse: [r add: 'conflict: ' , s printString , ' is provided by ' , (self joined: who)]].
    aliases do: [:e |
      (exports includesKey: (e at: 1))
        ifTrue: [r add: 'alias: ' , (e at: 1) printString , ' is already exported by ' , ((exports at: (e at: 1)) at: 1)]
        ifFalse: [exports at: (e at: 1) put: {e at: 3. e at: 2}]].
    hidden do: [:s | exports removeKey: s ifAbsent: [nil]].
    methods do: [:src | (self selectorOfSource: src) isNil ifTrue: [r add: 'method: syntax error in ' , src printString]].
    own do: [:s | exports removeKey: s ifAbsent: [nil]]
  ]
  joined: aCollection [ ^aCollection inject: '' into: [:acc :w | acc isEmpty ifTrue: [w asString] ifFalse: [acc , ', ' , w]] ]
  "chaque sélecteur requis est compris par le composite : exporté, écrit dans le composite, ou
   hérité de Composite"
  checkRequires: r for: cls [
    | own |
    own := self ownSelectorsFor: cls.
    slots do: [:a |
      a value requires do: [:s |
        ((exports includesKey: s) or: [(own includes: s) or: [Composite canUnderstand: s]])
          ifFalse: [r add: a key , ' requires ' , s printString]]]
  ]
  "chaque envoi à local (méthodes des composants) ou à un emplacement (méthodes du composite)
   vise une méthode du composant"
  checkLocalSends: r for: cls [
    slots do: [:a |
      a value selectorsAndMethodsDo: [:s :m |
        self sendsIn: m sourceString to: #local do: [:sel |
          (a value includesSelector: sel) ifFalse: [r add: a key , ' : local ' , sel printString , ' is not defined by ' , a value name]]]].
    (self ownSourcesFor: cls) do: [:src |
      slots do: [:a |
        self sendsIn: src to: a key do: [:sel |
          (a value includesSelector: sel) ifFalse: [r add: 'composite method: ' , a key , ' ' , sel printString , ' is not defined by ' , a value name]]]]
  ]
  ownSourcesFor: cls [
    | r old |
    r := OrderedCollection withAll: methods.
    (cls notNil and: [self keepsOldMethods]) ifTrue: [
      old := cls layout.
      cls selectorsAndMethodsDo: [:s :m | (old notNil and: [old isFlattened: s]) ifFalse: [r add: m sourceString]]].
    ^r
  ]
  "sélecteurs envoyés à la variable aName dans le texte d'une méthode (sauf si elle déclare ce nom)"
  sendsIn: aString to: aName do: aBlock [
    | node |
    node := [StParser parseMethod: aString] on: Error do: [:e | ^self].
    node nodesDo: [:n |
      ((n isMethod or: [n isBlock]) and: [n argumentNames includes: aName]) ifTrue: [^self].
      (n isSequence and: [n temporaryNames includes: aName]) ifTrue: [^self]].
    node nodesDo: [:n |
      (n isMessage and: [n receiver notNil and: [n receiver isVariable and: [n receiver name == aName]]])
        ifTrue: [aBlock value: n selector]]
  ]

  "--- montage : vérifie tout, puis crée ou met à jour la classe ; rend la classe"
  mount [
    | p cls |
    cls := Smalltalk at: name ifAbsent: [nil].
    (cls notNil and: [((cls isKindOf: Behavior) and: [cls superclass == Composite and: [cls layout notNil]]) not])
      ifTrue: [^CompositeError new signal: name , ' already exists and is not a composite'].
    p := self problemsFor: cls.
    p isEmpty ifFalse: [^CompositeError new problems: p; signal: name , ' : ' , p first].
    cls isNil
      ifTrue: [^self installIn: (Composite primSubclass: name mirror: StructureMirror system) replacing: nil].
    ^self installIn: cls replacing: cls layout
  ]
  installIn: cls replacing: old [
    | own |
    "méthodes écrites dans le composite lui-même (recompilées : champs et emplacements ont pu changer)"
    own := OrderedCollection new.
    cls selectorsAndMethodsDo: [:s :m | (old notNil and: [old isFlattened: s]) ifFalse: [own add: m]].
    self keepsOldMethods ifFalse: [own do: [:m | cls primRemoveSelector: m selector]. own := OrderedCollection new].
    own := own collect: [:m | m sourceString].
    self reshape: cls from: old.
    Composite layouts at: cls put: self.
    "méthodes aplaties de l'ancienne description qui ne le sont plus"
    old isNil ifFalse: [
      old origins keysDo: [:s | (self wouldFlatten: s) ifFalse: [cls primRemoveSelector: s]]].
    slots do: [:a | self flatten: a value slot: a key into: cls].
    exports keysAndValuesDo: [:pub :from | | c |
      c := self componentAt: (from at: 1).
      self compile: (c compiledMethodAt: (from at: 2)) sourceString in: cls
        scope: (self scopeFor: (from at: 1) selector: (pub == (from at: 2) ifTrue: [nil] ifFalse: [pub])).
      origins at: pub put: {from at: 1. c. from at: 2}].
    self compile: self initializeComponentsSource in: cls scope: self ownScope.
    origins at: #initializeComponents put: {nil. nil. #initializeComponents}.
    own do: [:src | self compile: src in: cls scope: self ownScope].
    methods do: [:src | self compile: src in: cls scope: self ownScope].
    methods := OrderedCollection new.
    ^cls
  ]
  wouldFlatten: aSymbol [
    aSymbol == #initializeComponents ifTrue: [^true].
    (exports includesKey: aSymbol) ifTrue: [^true].
    slots do: [:a | a value selectors do: [:s | (self privateSelector: s slot: a key) == aSymbol ifTrue: [^true]]].
    ^false
  ]
  "champs de la classe : première fois par la prim 77, ensuite changement de forme par nom (prim
   186 : les instances gardent les valeurs des champs de même nom)"
  reshape: cls from: old [
    | names oldNames map |
    names := self fieldNames.
    oldNames := cls allInstVarNames collect: [:n | n asSymbol].
    oldNames = names ifTrue: [^self].
    (oldNames isEmpty and: [old isNil]) ifTrue: [
      ^cls primAddInstVarNames: (names inject: '' into: [:acc :n | acc , ' ' , n]) mirror: StructureMirror system].
    map := names collect: [:n | (oldNames indexOf: n) - 1].
    Behavior primReshape: {{cls. names. map. nil}}
  ]
  "chaque méthode du composant sous son sélecteur privé"
  flatten: aComponent slot: aSlot into: cls [
    aComponent selectorsAndMethodsDo: [:s :m | | priv |
      priv := self privateSelector: s slot: aSlot.
      self compile: m sourceString in: cls scope: (self scopeFor: aSlot selector: priv).
      origins at: priv put: {aSlot. aComponent. s}]
  ]
  compile: aString in: cls scope: aScope [
    | r |
    r := cls primCompile: aString scope: aScope mirror: StructureMirror system.
    (r isKindOf: CompiledMethod) ifTrue: [^r].
    ^CompositeError new signal: name , ' : ' , (r at: 2) , ' (line ' , (r at: 1) printString , ')'
  ]
  printOn: aStream [
    aStream nextPutAll: 'a CompositeLayout('; nextPutAll: name.
    slots do: [:a | aStream space; nextPutAll: a key; nextPutAll: ': '; nextPutAll: a value name].
    aStream nextPut: $)
  ]
]

Object subclass: Composite [
  Layouts := nil.
  "descriptions des composites (classe -> CompositeLayout)"
  Composite class >> layouts [ ^Layouts ifNil: [Layouts := IdentityDictionary new] ]
  "crée (ou remonte) le composite aSymbol ; anArray : Associations emplacement -> composant"
  Composite class >> named: aSymbol components: anArray [ ^self named: aSymbol fields: #() components: anArray ]
  Composite class >> named: aSymbol fields: names components: anArray [
    ^(self build: aSymbol) setName: aSymbol fields: names slots: anArray; mount
  ]
  "description à compléter (field:, slot:is:, resolve:with:, exclude:from:, alias:for:from:,
   hide:, method:) puis à monter (mount)"
  Composite class >> build: aSymbol [
    self == Composite ifFalse: [^CompositeError new signal: 'a composite is not subclassed: compose its components'].
    ^CompositeLayout name: aSymbol fields: #() slots: #()
  ]
  "instance initialisée : initialize appelle initializeComponents (engendrée au montage)"
  Composite class >> new [ ^self basicNew initialize ]
  Composite class >> layout [ ^self == Composite ifTrue: [nil] ifFalse: [Composite layouts at: self ifAbsent: [nil]] ]
  Composite class >> isComposite [ ^self layout notNil ]
  "--- syntaxe (étape 6) : Composite subclass: Nom [ | champs | <slot: #store is: #Store>
   <resolve: #sel with: #store> <exclude: #sel from: #store> <alias: #nouveau for: #sel from: #store>
   <hide: #sel> <category: 'Cat'> méthodes… Nom class >> sel [ … ] ] ; les deux chargeurs passent la
   définition ici (StLoader : le nœud ; chargeur du runtime : le texte de la définition). Rend nil,
   ou le message d'erreur"
  Composite class >> defineFromSource: aString [
    | tree |
    tree := [StParser parseProgram: aString] on: StParseError do: [:e | ^e messageText].
    (tree items size = 1 and: [tree items first isKindOf: StClassNode]) ifFalse: [^'not a composite definition'].
    ^self defineFrom: tree items first
  ]
  Composite class >> defineFrom: aClassNode [
    | l cls classSide cat |
    (aClassNode isDefinition and: [aClassNode superclassName == #Composite]) ifFalse: [^'not a composite definition'].
    ^[l := self build: aClassNode name.
      l exactMethods.
      classSide := OrderedCollection new.
      aClassNode items do: [:it |
        (it isKindOf: StInstanceVariablesNode) ifTrue: [it names do: [:n | l field: n]].
        (it isKindOf: StClassVariableNode) ifTrue: [^'class variables are not supported in a composite'].
        it isMethod ifTrue: [it classSide ifTrue: [classSide add: it source] ifFalse: [l method: it source]]].
      cat := nil.
      aClassNode pragmas do: [:p | | a r |
        a := p arguments.
        r := self applyPragma: p selector arguments: a to: l.
        r == #category ifTrue: [cat := a first].
        (r ~~ #ok and: [r ~~ #category]) ifTrue: [^r]].
      cls := l mount.
      classSide do: [:src | cls class compile: src].
      cat isNil ifFalse: [cls category: cat].
      nil]
      on: Error do: [:e | e return: e messageText]
  ]
  Composite class >> applyPragma: aSelector arguments: a to: aLayout [
    | sym |
    sym := [:x | x isSymbol ifTrue: [x] ifFalse: [^'composite pragma ' , aSelector , ' expects symbols']].
    aSelector == #slot:is: ifTrue: [| c |
      c := Smalltalk at: (sym value: (a at: 2)) ifAbsent: [^'unknown component ' , (a at: 2)].
      aLayout slot: (sym value: (a at: 1)) is: c. ^#ok].
    aSelector == #resolve:with: ifTrue: [aLayout resolve: (sym value: (a at: 1)) with: (sym value: (a at: 2)). ^#ok].
    aSelector == #exclude:from: ifTrue: [aLayout exclude: (sym value: (a at: 1)) from: (sym value: (a at: 2)). ^#ok].
    aSelector == #alias:for:from: ifTrue: [aLayout alias: (sym value: (a at: 1)) for: (sym value: (a at: 2)) from: (sym value: (a at: 3)). ^#ok].
    aSelector == #hide: ifTrue: [aLayout hide: (sym value: (a at: 1)). ^#ok].
    aSelector == #category: ifTrue: [^#category].
    ^'unknown composite pragma ' , aSelector
  ]
  "Composite subclass: #Nom n'est pas une définition de composite"
  Composite class >> subclass: aSymbol [ ^CompositeError new signal: 'a composite is made with Composite build: or the composite syntax' ]
  "--- outils (étape 6) : définition en syntaxe de composite, provenance des méthodes aplaties"
  Composite class >> compositeDefinitionString [ ^self compositeTextWithMethods: false ]
  Composite class >> compositeFileOutString [ ^self compositeTextWithMethods: true ]
  Composite class >> compositeTextWithMethods: withMethods [
    | l s sym |
    l := self layout.
    l isNil ifTrue: [^nil].
    sym := [:x | x asSymbol printString].
    s := WriteStream on: (String new: 256).
    s nextPutAll: 'Composite subclass: '; nextPutAll: self name asString; nextPutAll: ' ['; nl.
    self category isNil ifFalse: [s nextPutAll: '  <category: '; nextPutAll: self category quotedLiteral; nextPutAll: '>'; nl].
    l ownFields isEmpty ifFalse: [
      s nextPutAll: '  |'.
      l ownFields do: [:n | s space; nextPutAll: n].
      s nextPutAll: ' |'; nl].
    l slots do: [:a | s nextPutAll: '  <slot: '; nextPutAll: (sym value: a key); nextPutAll: ' is: '; nextPutAll: (sym value: a value name); nextPutAll: '>'; nl].
    (l resolutions keys asSortedCollection: [:x :y | x <= y]) do: [:k |
      s nextPutAll: '  <resolve: '; nextPutAll: (sym value: k); nextPutAll: ' with: '; nextPutAll: (sym value: (l resolutions at: k)); nextPutAll: '>'; nl].
    l exclusions do: [:e | s nextPutAll: '  <exclude: '; nextPutAll: (sym value: (e at: 1)); nextPutAll: ' from: '; nextPutAll: (sym value: (e at: 2)); nextPutAll: '>'; nl].
    l aliases do: [:e |
      s nextPutAll: '  <alias: '; nextPutAll: (sym value: (e at: 1)); nextPutAll: ' for: '; nextPutAll: (sym value: (e at: 2));
        nextPutAll: ' from: '; nextPutAll: (sym value: (e at: 3)); nextPutAll: '>'; nl].
    l hidden do: [:h | s nextPutAll: '  <hide: '; nextPutAll: (sym value: h); nextPutAll: '>'; nl].
    withMethods ifTrue: [
      (self class selectors asSortedCollection: [:x :y | x <= y]) do: [:sel |
        s nl; nextPutAll: '  '; nextPutAll: self name asString; nextPutAll: ' class >> ';
          nextPutAll: ((self class sourceCodeAt: sel) indentedBy: '  ') allButFirstIndent; nl].
      ((self selectors reject: [:sel | l isFlattened: sel]) asSortedCollection: [:x :y | x <= y]) do: [:sel |
        s nl; nextPutAll: ((self sourceCodeAt: sel) indentedBy: '  '); nl]].
    s nextPut: $]; nl.
    ^s contents
  ]
  "d'où vient une méthode du composite : nom de l'emplacement (et sélecteur d'origine s'il diffère),
   'generated' pour les méthodes engendrées, nil pour une méthode écrite dans le composite"
  Composite class >> compositeProvenanceOf: aSymbol [
    | l o |
    l := self layout.
    l isNil ifTrue: [^nil].
    o := l originOf: aSymbol.
    o isNil ifTrue: [^nil].
    (o at: 1) isNil ifTrue: [^'generated'].
    ^(o at: 3) == aSymbol
      ifTrue: [(o at: 1) asString]
      ifFalse: [(o at: 1) asString , ' (' , (o at: 3) asString , ')']
  ]
  "textes des méthodes écrites dans le composite (pas les méthodes aplaties)"
  Composite class >> ownMethodSourcesFor: aLayout [
    | r |
    r := OrderedCollection new.
    self selectorsAndMethodsDo: [:s :m | (aLayout isFlattened: s) ifFalse: [r add: m sourceString]].
    ^r
  ]
  "classe d'un nom Nom[emplacement=Composant,…] (base objet) : la variante cachée, créée au
   besoin ; nil si le nom n'a pas cette forme ou ne correspond à aucun composite"
  Composite class >> variantNamed: aString [
    | i vis key l assocs pairs |
    (aString isString and: [aString notEmpty and: [aString last = $]]]) ifFalse: [^nil].
    i := aString indexOf: $[.
    i < 2 ifTrue: [^nil].
    vis := Smalltalk at: (aString copyFrom: 1 to: i - 1) asSymbol ifAbsent: [nil].
    ((vis isKindOf: Behavior) and: [vis isClass and: [(vis inheritsFrom: Composite) and: [vis isComposite and: [vis isVariant not]]]]) ifFalse: [^nil].
    key := aString copyFrom: i + 1 to: aString size - 1.
    l := vis layout.
    key = l variantKey ifTrue: [^vis].
    (l variants includesKey: key) ifTrue: [^l variants at: key].
    pairs := (key splitOn: $,) asArray.
    pairs size = l slots size ifFalse: [^nil].
    assocs := OrderedCollection new.
    pairs with: l slots do: [:p :a | | kv c |
      kv := (p splitOn: $=) asArray.
      (kv size = 2 and: [kv first = a key asString]) ifFalse: [^nil].
      c := Smalltalk at: kv last asSymbol ifAbsent: [nil].
      ((c isKindOf: Behavior) and: [(c respondsTo: #isComponentClass) and: [c isComponentClass]]) ifFalse: [^nil].
      assocs add: a key -> c].
    ^[l variantWithSlots: assocs for: vis] on: CompositeError do: [:e | e return: nil]
  ]
  "composite visible d'une classe de composite (elle-même, ou celui d'une variante)"
  Composite class >> visibleComposite [ ^self layout visible ifNil: [self] ]
  Composite class >> isVariant [ ^self layout notNil and: [self layout visible notNil] ]
  "remplace le composant d'un emplacement : nouvelle forme par nom (champs de même nom gardés),
   puis, si le nouveau composant a migrateFrom:, chaque instance le reçoit avec les anciens champs
   de l'emplacement (Dictionary nom -> valeur) ; tout ou rien : si une migration échoue, l'ancienne
   description et les anciennes valeurs reviennent et une CompositeError est signalée"
  Composite class >> replace: aSlot with: aComponent [
    (self layout notNil and: [(self layout componentAt: aSlot asSymbol) notNil])
      ifFalse: [^CompositeError new signal: self name , ' has no slot ' , aSlot printString].
    ^self remount: [:l | l setSlot: aSlot asSymbol to: aComponent] migrating: aSlot asSymbol
  ]
  "retire un emplacement (et les règles qui le nomment) ; ses champs disparaissent des instances"
  Composite class >> removeSlot: aSlot [
    (self layout notNil and: [(self layout componentAt: aSlot asSymbol) notNil])
      ifFalse: [^CompositeError new signal: self name , ' has no slot ' , aSlot printString].
    ^self remount: [:l | l removeSlotNamed: aSlot asSymbol] migrating: nil
  ]
  Composite class >> remount: aBlock migrating: aSlot [
    | old new p instances saved sel oldVariants |
    old := self layout.
    new := old copyForRemount.
    aBlock value: new.
    p := new problemsFor: self.
    p isEmpty ifFalse: [^CompositeError new problems: p; signal: self name , ' : ' , p first].
    instances := self allInstances.
    saved := instances collect: [:o | | d | d := Dictionary new. o basicClass allInstVarNames doWithIndex: [:n :i | d at: n put: (o instVarAt: i)]. d].
    oldVariants := old variants values asArray.
    new mount.
    "les variantes existantes reçoivent le même changement (sans migrateFrom:)"
    oldVariants do: [:vc | [vc layout remountVariant: vc applying: aBlock] on: CompositeError do: [:e | nil]].
    (aSlot isNil or: [((new componentAt: aSlot) includesSelector: #migrateFrom:) not]) ifTrue: [^self].
    sel := new privateSelector: #migrateFrom: slot: aSlot.
    [1 to: instances size do: [:i |
      (instances at: i) perform: sel with: (self oldFields: (saved at: i) slot: aSlot)]]
      on: Error do: [:e |
        old copyForRemount mount.
        1 to: instances size do: [:i | (saved at: i) keysAndValuesDo: [:k :v | (instances at: i) instVarNamed: k put: v]].
        ^CompositeError new signal: self name , ' : migration failed (' , e messageText , '), nothing changed'].
    ^self
  ]
  Composite class >> oldFieldsOf: anObject slot: aSlot [
    | d |
    d := Dictionary new.
    anObject realClass allInstVarNames doWithIndex: [:n :i | d at: n put: (anObject instVarAt: i)].
    ^self oldFields: d slot: aSlot
  ]
  "champs de l'emplacement dans des valeurs sauvées (nom aplati -> valeur)"
  Composite class >> oldFields: aDictionary slot: aSlot [
    | d prefix |
    d := Dictionary new.
    prefix := aSlot , '.'.
    aDictionary keysAndValuesDo: [:k :v | (k startsWith: prefix) ifTrue: [d at: (k copyFrom: prefix size + 1 to: k size) asSymbol put: v]].
    ^d
  ]
  "les méthodes écrites dans le composite ne voient que ses champs, et ses emplacements par leur nom"
  Composite class >> primCompile: aString [
    | l r |
    l := self layout.
    l isNil ifTrue: [^super primCompile: aString].
    r := self primCompile: aString scope: l ownScope mirror: StructureMirror system.
    (r isKindOf: CompiledMethod) ifTrue: [
      l noteOwn: r selector.
      "les variantes cachées reçoivent aussi la méthode"
      l variants do: [:v | v primCompile: aString]].
    ^r
  ]
  "par défaut : les composants, dans l'ordre des dépendances ; un composite qui écrit son
   initialize appelle self initializeComponents (vérifié au montage)"
  initialize [ self initializeComponents ]
  initializeComponents [ ]
  "classe réelle (une variante cachée redéfinit class pour rendre le composite visible)"
  realClass [ ^self basicClass ]
  "composant de l'emplacement pour cette instance"
  componentAt: aSlot [ ^self realClass layout componentAt: aSlot asSymbol ]
  "cette instance seule passe à aComponent dans aSlot : elle devient instance d'une classe cachée
   (une par combinaison, mise en cache), champs recopiés par nom, migrateFrom: du nouveau
   composant s'il en a un, puis becomeForward: (même identité, même hachage) ; tout ou rien"
  replaceComponent: aSlot with: aComponent [
    | cur vis target new l sel |
    cur := self realClass.
    l := cur layout.
    (l notNil and: [(l componentAt: aSlot asSymbol) notNil])
      ifFalse: [^CompositeError new signal: cur visibleComposite name , ' has no slot ' , aSlot printString].
    vis := cur visibleComposite.
    target := l variantWith: aComponent at: aSlot asSymbol for: vis.
    target == cur ifTrue: [^self].
    new := target basicNew.
    target allInstVarNames doWithIndex: [:n :i | | j |
      j := cur allInstVarNames indexOf: n.
      j > 0 ifTrue: [new instVarAt: i put: (self instVarAt: j)]].
    ((target layout componentAt: aSlot asSymbol) includesSelector: #migrateFrom:) ifTrue: [
      sel := target layout privateSelector: #migrateFrom: slot: aSlot asSymbol.
      [new perform: sel with: (Composite oldFieldsOf: self slot: aSlot asSymbol)]
        on: Error do: [:e | ^CompositeError new signal: vis name , ' : migration failed (' , e messageText , '), nothing changed']].
    self becomeForward: new.
    ^new
  ]
]

Behavior extend [
  "provenance d'une méthode aplatie d'un composite (Browser) ; nil ailleurs"
  compositeProvenanceOf: aSymbol [ ^nil ]
  "définition en syntaxe de composite ; nil pour une classe ordinaire"
  compositeDefinitionString [ ^nil ]
  compositeFileOutString [ ^nil ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior CompiledMethod Dictionary Error IdentityDictionary Object OrderedCollection Set
  Smalltalk StClassNode StClassVariableNode StCompiler StInstanceVariablesNode StParseError StParser String
  StructureMirror WriteStream"
