"État par domaine (plan « sans globales, primitives explicites », étape 6). Une variable de classe
 d'une classe partagée est vue par tous les domaines : l'hôte et chaque vat léger (ses processus ont
 leur vat, Process>>vat). Un cache, un registre de session... qui ne doit pas passer d'un domaine à
 l'autre se range dans un DomainLocal : une case par domaine, créée au premier usage dans ce domaine
 (payée seulement là où on s'en sert), jamais vue des autres ; la case d'un vat disparaît avec lui
 (référence faible).
     Cache := DomainLocal new.
     Cache value ifNil: [Cache value: self compute]      ou      Cache ifAbsentPut: [self compute]
 Une variable de classe modifiable qui doit vraiment être commune à tous les domaines (registre du
 système, file des Delay...) se déclare : Foo class >> sharedVariables [ ^#(#Var) ] ; le canal
 entre domaines se voit alors dans le code et dans les outils (BindingInventory sharedClassVariables).
 tests/sunit/inventory.st borne le nombre de variables de classe modifiables qui ne sont ni l'un
 ni l'autre (cliquet : il ne peut que baisser)."
"erreur d'un domaine (plan des domaines, étape 5) : VatError, VatGone et WorldError en sont"
Error subclass: DomainError [ ]

Object subclass: DomainLocal [
  | host vats lock |
  DomainLocal class >> new [ ^self basicNew init ]
  init [ vats := OrderedCollection new. lock := Semaphore forMutualExclusion ]
  "le domaine du processus actif : son vat léger, nil pour l'hôte"
  DomainLocal class >> currentDomain [ ^Processor activeProcess vat ]
  value [
    | d |
    d := self class currentDomain.
    d isNil ifTrue: [^host].
    ^lock critical: [(self entryFor: d) ifNil: [nil] ifNotNil: [:e | e value]]
  ]
  value: anObject [
    | d |
    d := self class currentDomain.
    d isNil ifTrue: [^host := anObject].
    ^lock critical: [
      (self entryFor: d)
        ifNil: [vats add: (WeakRef on: d) -> anObject]
        ifNotNil: [:e | e value: anObject].
      anObject]
  ]
  ifAbsentPut: aBlock [ ^self value ifNil: [self value: aBlock value] ]
  "la case du domaine d (les cases des vats morts sont retirées en passant)"
  entryFor: d [
    | found |
    found := nil.
    vats copy do: [:e | | v |
      v := e key value.
      v isNil ifTrue: [vats remove: e ifAbsent: [nil]].
      v == d ifTrue: [found := e]].
    ^found
  ]
  "domaines qui ont une case (l'hôte compté s'il en a une valeur) : outils, tests"
  size [ ^(lock critical: [(vats select: [:e | e key value notNil]) size]) + (host isNil ifTrue: [0] ifFalse: [1]) ]
  printOn: aStream [ aStream nextPutAll: 'a DomainLocal('; print: self value; nextPut: $) ]
]

"Liaisons (plan des domaines, étape 2b). Une liaison (Binding) dit ce qu'un nom désigne dans un
 domaine : son mode (comment elle est faite) et son genre (ce qu'elle donne).

 Modes : #share (la globale de l'hôte, même Association), #private (une case propre, nil au
 départ), #value (un objet donné, passé par la frontière du domaine), #far (une référence vers un
 objet de celui qui la donne), #wrapped (le mandataire d'un bord, Edge : atténué, révocable).
 Genres (BindingInventory) : #constant (classe, valeur immuable), #service (objet qui donne de
 l'autorité : Smalltalk, Fs…, et tout objet donné par référence ou derrière un bord), #state (case
 modifiable).

 Une table de liaisons (BindingTable) est le manifeste d'un domaine : on la remplit (share:,
 define:, at:put:, far:as:, wrap:as:allowing:, wrap:as:views:, hide:), puis elle est liée une fois (linkWith: :
 une Association par nom, dans l'ordre) ; ensuite elle ne change plus. La vue d'un vat léger
 (VatView, 88-vat.st) en est une sorte : elle y ajoute les sélecteurs importés et la frontière du vat.

   t := BindingTable new.
   t share: #OrderedCollection; define: #Compteur; wrap: dir as: #Docs allowing: #(#read: #names).
   t modeOf: #Docs.   t kindOf: #Docs.   t services.   t revokeEdges"
Object subclass: Binding [
  | name mode value |
  Binding class >> name: aSymbol mode: aMode value: v [ ^self new setName: aSymbol mode: aMode value: v ]
  setName: aSymbol mode: aMode value: v [ name := aSymbol. mode := aMode. value := v ]
  name [ ^name ]
  mode [ ^mode ]
  value [ ^value ]
  "genre : une globale partagée selon l'inventaire ; une case propre est un état ; un objet donné
   est une constante s'il est immuable, un service sinon (il donne ce qu'il sait faire)"
  kind [
    | v |
    mode == #share ifTrue: [^(BindingInventory on: #()) kindOfGlobal: name asString].
    mode == #private ifTrue: [^#state].
    mode == #value ifTrue: [
      v := value key.
      ^((BindingInventory on: #()) isImmutableValue: v) ifTrue: [#constant] ifFalse: [#service]].
    ^#service
  ]
  printOn: aStream [ aStream nextPutAll: 'a Binding ('; nextPutAll: name; space; print: mode; nextPut: $) ]
]

Object subclass: BindingTable [
  | entries bindings |
  BindingTable class >> new [ ^self basicNew initTable ]
  initTable [ entries := OrderedCollection new ]
  "--- manifeste (avant le lien)"
  share: aSymbol [ ^self note: #share name: aSymbol value: nil ]
  shareAll: names [ names do: [:n | self share: n] ]
  define: aSymbol [ ^self note: #private name: aSymbol value: nil ]
  at: aSymbol put: aValue [ self note: #value name: aSymbol value: (Association key: aValue value: self owner). ^aValue ]
  far: anObject as: aSymbol [ ^self note: #far name: aSymbol value: (Association key: anObject value: self owner) ]
  "le mandataire d'un bord sur anObject : seuls ces sélecteurs pour lui (nil : tout permis), ou
   ces vues (89-views.st) ; rend le bord (à révoquer)"
  wrap: anObject as: aSymbol allowing: selectors [ ^self wrap: anObject as: aSymbol edge: (Edge on: anObject allowing: selectors) ]
  wrap: anObject as: aSymbol views: names [ ^self wrap: anObject as: aSymbol edge: (Edge on: anObject views: names) ]
  wrap: anObject as: aSymbol edge: e [
    self note: #wrapped name: aSymbol value: (Association key: e value: self owner).
    ^e
  ]
  hide: aSymbol [
    | n |
    self checkOpen.
    n := self nameOf: aSymbol.
    entries := entries reject: [:b | b name == n]
  ]
  note: mode name: aSymbol value: v [
    | n |
    self checkOpen.
    aSymbol isSymbol ifFalse: [^self refuse: 'a view name must be a Symbol'].
    n := self nameOf: aSymbol.
    (entries anySatisfy: [:b | b name == n]) ifTrue: [self hide: n].
    entries add: (Binding name: n mode: mode value: v)
  ]
  "celui qui donne les valeurs (une valeur passe de son domaine à celui de la table) : l'hôte"
  owner [ ^nil ]
  "un nom est un nom, pas un sélecteur : le symbole global de ce texte"
  nameOf: aSymbol [ ^Symbol globalNamed: aSymbol ]
  checkOpen [ bindings isNil ifFalse: [^self refuse: 'the view is already linked'] ]
  refuse: aString [ ^LinkError new line: 0; signal: aString ]
  "--- lecture"
  entries [ ^entries asArray ]
  names [ ^entries collect: [:b | b name] ]
  includes: aSymbol [ | n | n := self nameOf: aSymbol. ^entries anySatisfy: [:b | b name == n] ]
  bindingNamed: aSymbol [ | n | n := self nameOf: aSymbol. ^entries detect: [:b | b name == n] ifNone: [nil] ]
  modeOf: aSymbol [
    | b |
    b := self bindingNamed: aSymbol.
    b isNil ifFalse: [^b mode == #value ifTrue: [#private] ifFalse: [b mode]].
    ^#absent
  ]
  kindOf: aSymbol [ ^(self bindingNamed: aSymbol) ifNil: [#absent] ifNotNil: [:b | b kind] ]
  "noms qui donnent de l'autorité (genre #service) : ce qu'il faut lire pour savoir ce qu'un code lié
   ici peut atteindre"
  services [ ^(entries select: [:b | b kind == #service]) collect: [:b | b name] ]
  "révoque les bords des liaisons #wrapped (leurs mandataires ne passent plus rien)"
  revokeEdges [ entries do: [:b | b mode == #wrapped ifTrue: [b value key revoke]] ]
  isLinked [ ^bindings notNil ]
  "--- lien : une Association par entrée, faite par aBlock ([:binding | …]), une seule fois"
  linkWith: aBlock [
    | out |
    self checkOpen.
    out := entries collect: [:b | aBlock value: b].
    bindings := out asArray
  ]
  "lien dans l'hôte : globales partagées (LinkError si ce n'en est pas une), cases propres, valeurs"
  link [ ^self linkWith: [:b | self hostBindingOf: b] ]
  hostBindingOf: b [
    | a |
    b mode == #share ifTrue: [
      a := StCompiler primGlobalAt: b name create: false.
      a isNil ifTrue: [^LinkError new line: 0; signal: 'link error: ' , b name , ' is not a global'].
      ^a].
    b mode == #private ifTrue: [^Association key: b name value: nil].
    b mode == #wrapped ifTrue: [^Association key: b name value: b value key proxy].
    ^Association key: b name value: b value key
  ]
  bindings [ bindings isNil ifTrue: [^self refuse: 'the view is not linked']. ^bindings ]
  printOn: aStream [
    aStream nextPutAll: 'a '; nextPutAll: self class name; nextPutAll: ' ('; print: entries size; nextPutAll: ' noms'.
    bindings isNil ifFalse: [aStream nextPutAll: ', liée'].
    aStream nextPut: $)
  ]
]

Behavior extend [
  "variables de classe modifiables partagées par tous les domaines, déclarées (étape 6) : registres
   du système, files communes ; toute autre variable modifiable est une constante ou un DomainLocal"
  sharedVariables [ ^#() ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Association Behavior BindingInventory Edge Error LinkError Object OrderedCollection Processor
  Semaphore StCompiler Symbol WeakRef"
