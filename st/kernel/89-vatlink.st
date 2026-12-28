"Vats entre VM (plan des vats, étapes 2-3) : protocole façon CapTP sur le lien d'un conteneur
 (VmWorld), références lointaines (FarRef) et passage des valeurs.

   r := w root.                       référence lointaine vers l'objet d'amorce de l'enfant
   (r evaluate: '3 + 4') wait          → 7 (un envoi lointain rend une Promise)
   w offer: obj.                      l'objet que l'enfant obtient par Vat parent (rien par défaut :
                                      un enfant n'a aucune autorité sur l'hôte sans qu'on la donne)
   Vat parent foo: x                  (dans l'enfant) envoi à cet objet

 Messages (sur le lien, premier octet $V puis Wire) : {#d question cible sélecteur arguments}
 (question 0 : sans réponse ; cible = numéro exporté par le destinataire, 0 = objet d'amorce),
 {#r question tenue? valeur}. Valeurs : nil, booléens, nombres (entiers, flottants, fractions), Character, Symbol, String,
 ByteArray copiés ; Array copié élément par élément ({#a …}) ; objets d'une classe déclarée dans le
 registre de copie (Vat local copyRegistry, voir DataRegistry) copiés en graphe ({#g …}, le
 registre du destinataire fait autorité) ; tout autre objet est exporté ({#e n}) et devient chez
 l'autre une FarRef unique par numéro ; une FarRef qui revient chez celui qui a exporté redevient
 l'objet ({#i n}). Un numéro qui n'a pas été exporté ne désigne rien (un numéro forgé ne donne
 rien). Erreur lointaine : la promesse est rompue avec une RemoteError (classe, message, pile en
 texte). Lien mort : promesses en attente et références rompues (VatGone).

 Une FarRef n'a pas de superclasse (comme Promise) : tout message autre que son petit protocole
 part vers l'objet lointain et rend une promesse. FarRef isFarRef: x sans rien lui envoyer."

Error subclass: RemoteError [
  | remoteClass remoteFrames |
  remoteClass [ ^remoteClass ]
  remoteFrames [ ^remoteFrames ]
  setClass: c text: t frames: f [ remoteClass := c. messageText := t. remoteFrames := f ]
  description [ ^'remote ' , remoteClass printString ]
]


"objet d'amorce d'un enfant (Vat local root) : le parent, qui contrôle déjà l'enfant, peut y
 évaluer du code"
Object subclass: VatBootstrap [
  "compilé comme les demandes evaluate: du parent (StCompiler class>>compileRequest:, aussi dans un
   conteneur scellé)"
  evaluate: aString [
    | m |
    "vat léger : contre sa vue, avec sa table de symboles"
    Vat current isLight ifTrue: [^Vat current evaluateHere: aString].
    m := StCompiler compileRequest: aString.
    (m isKindOf: Array) ifTrue: [^CompileError new messageText: 'erreur de compilation : ' , (m at: 2); signal].
    ^m valueWithReceiver: nil
  ]
  "un bloc (source) appliqué à un argument : les FarRef arrivent ainsi dans le code de l'enfant"
  evaluate: aString with: x [ ^(self evaluate: aString) value: x ]
  evaluate: aString with: x with: y [ ^(self evaluate: aString) value: x value: y ]
  at: aName [
    Vat current isLight ifTrue: [^Vat current bindingAt: aName].
    ^Smalltalk at: aName asSymbol ifAbsent: [nil]
  ]
  ping [ ^#pong ]
  "présentation par le parent (VmWorld>>introduce:as:) : Vat named: aName la rend"
  introduce: aRef as: aName [ Vat local introductions at: aName asSymbol put: aRef. ^aName asSymbol ]
]

Vat extend [
  "objet d'amorce donné au parent (par défaut un VatBootstrap)"
  root [ ^(self propertyAt: #root) ifNil: [self propertyAt: #root put: VatBootstrap new] ]
  root: anObject [ self propertyAt: #root put: anObject ]
  "référence vers l'objet d'amorce d'un vat léger, vue depuis un autre vat (comme VmWorld>>root)"
  rootRef [ ^self refFor: self root ]
  "registre de copie : les objets de ses classes passent par copie (graphe), sinon par référence"
  copyRegistry [ ^self propertyAt: #copyRegistry ]
  copyRegistry: aDataRegistry [ self propertyAt: #copyRegistry put: aDataRegistry ]
]
Vat class extend [
  "dans un conteneur : l'objet que le parent lui a offert (w offer:)"
  parent [ ^(VmChannel id: 0) vatConnection importAt: 0 ]
  "une référence présentée par le parent (nil sinon)"
  named: aName [ ^self local introductions at: aName asSymbol ifAbsent: [nil] ]
]
Vat extend [
  introductions [ ^(self propertyAt: #introductions) ifNil: [self propertyAt: #introductions put: IdentityDictionary new] ]
]

Object subclass: VatConnection [
  "liens directs entre enfants (étape 9) : clé {a. b} (a < b) → {canal chez a. canal chez b}"
  PeerIds := nil.
  Handoffs := true.
  NextNonce := 0.
  "traceur des messages (outils réseau, #143 : 89-captrace.st) ; nil : trace coupée, un test par
   message et rien d'autre"
  Tracer := nil.
  VatConnection class >> sharedVariables [ ^#(#Tracer) ]
  VatConnection class >> tracer [ ^Tracer ]
  VatConnection class >> tracer: aCapTracer [ Tracer := aCapTracer ]
  "passage d'une référence à un frère par un lien direct (sinon : relais seulement)"
  VatConnection class >> handoffs: aBoolean [ Handoffs := aBoolean ]
  VatConnection class >> handoffs [ ^Handoffs ]
  VatConnection class >> resetAfterCopy [ PeerIds := nil ]
  VatConnection class >> nextNonce [ ^Smalltalk withoutInterrupts: [NextNonce := NextNonce + 1] ]
  "canaux directs entre les enfants a et b (créés au premier besoin) : {chez a. chez b}, ou nil"
  VatConnection class >> peerIds: a with: b [
    | key r ids |
    PeerIds isNil ifTrue: [PeerIds := Dictionary new].
    key := a < b ifTrue: [{a. b}] ifFalse: [{b. a}].
    ids := PeerIds at: key ifAbsent: [
      r := VmWorld primLink: (key at: 1) with: (key at: 2).
      r isNil ifTrue: [^nil].
      PeerIds at: key put: (r substrings collect: [:x | x asNumber]) asArray].
    ^a < b ifTrue: [ids] ifFalse: [{ids at: 2. ids at: 1}]
  ]
  | channel exports exportIds nextExport imports questions nextQuestion lock bootstrap gone pump pumpSem answers pipeLock promiseImports pipelined exportCounts importCounts breakBlocks gifts pickers relayed lastError |
  VatConnection class >> on: aChannel [ ^self new setChannel: aChannel ]
  setChannel: aChannel [
    channel := aChannel.
    exports := Dictionary new. exportIds := IdentityDictionary new. nextExport := 1.
    imports := Dictionary new.
    questions := Dictionary new. nextQuestion := 1.
    lock := Semaphore forMutualExclusion.
    pipeLock := Semaphore forMutualExclusion.
    answers := Dictionary new.
    promiseImports := Dictionary new.
    pipelined := 0.
    exportCounts := Dictionary new. importCounts := Dictionary new.
    breakBlocks := OrderedCollection new.
    gifts := Dictionary new. pickers := Dictionary new. relayed := 0.
    gone := false.
    "côté enfant : l'amorce du vat ; côté parent : rien tant qu'on ne l'a pas offert"
    bootstrap := channel id = 0 ifTrue: [Vat local root] ifFalse: [nil]
  ]
  channel [ ^channel ]
  isGone [ ^gone ]
  bootstrap: anObject [ bootstrap := anObject ]
  exportCount [ ^exports size ]
  importCount [ ^imports size ]
  pendingQuestions [ ^questions size ]
  "nom du pair (nœud : son nom ; enfant ou vat : une description) — pour les outils, sans rien
   envoyer par le lien"
  peerName [
    NetWatch nodes do: [:n | n peers do: [:p | (p channel notNil and: [p channel connectionOrNil == self]) ifTrue: [^p remoteName]]].
    ^'canal ' , channel id printString
  ]
  "réponses gardées pour les messages en vol (oubliées par {#f n}), messages envoyés à une réponse
   pas encore arrivée"
  answerCount [ ^answers size ]
  "messages reçus pour une FarRef d'un autre lien (relais)"
  relayedCount [ ^relayed ]
  pipelinedCount [ ^pipelined ]
  "la pompe lit le lien quand personne d'autre ne le lit (hors d'un tour)"
  startPump [
    pumpSem := Semaphore new.
    pump := [self pumpLoop] newProcess.
    pump name: 'vat link ' , channel id printString.
    pump priority: Processor userSchedulingPriority.
    pump resume
  ]
  pumpLoop [
    [gone] whileFalse: [
      Job addWaiter: self.
      channel drain.
      self checkAlive.
      gone ifFalse: [pumpSem wait]].
    Job removeWaiter: self
  ]
  wake [ pumpSem signal ]
  "le canal le dit : conteneur fini (VmChannel), transport fermé (VatTransportChannel, 89-vatnode.st)"
  checkAlive [ channel isGone ifTrue: [self breakAll] ]
  "lien mort : questions rompues, références rompues"
  breakAll [
    | qs |
    gone ifTrue: [^self].
    qs := lock critical: [gone := true. questions].
    lock critical: [questions := Dictionary new].
    qs do: [:r | r break: VatGone new].
    lock critical: [qs := promiseImports. promiseImports := Dictionary new].
    qs do: [:r | r break: VatGone new].
    lock critical: [qs := breakBlocks. breakBlocks := OrderedCollection new].
    qs do: [:a | Vat local enqueue: [a value value: a key]].
    pumpSem isNil ifFalse: [pumpSem signal]
  ]

  "--- envoi"
  send: anArray [
    gone ifTrue: [^VatGone signal].
    ^[channel send: (Wire encode: anArray tag: $V)] on: WorldError do: [:e | self breakAll. VatGone signal]
  ]
  "envoi d'un message à l'objet lointain n (FarRef), ou à la réponse {#q n} d'une question :
   promesse de la réponse (elle-même pipelinable)"
  deliver: selector arguments: args to: n [
    | r msg |
    r := PromiseResolver new.
    gone ifTrue: [r break: VatGone new. ^r promise].
    msg := [{#d. 0. n. selector. (args collect: [:a | self encode: a depth: 0]) asArray}]
      on: Error do: [:e | r break: e. ^r promise].
    self ask: msg resolver: r.
    ^r promise
  ]
  ask: msg resolver: r [
    | q |
    q := lock critical: [nextQuestion := nextQuestion + 1. questions at: nextQuestion put: r. nextQuestion].
    msg at: 2 put: q.
    r promise promiseState remote: {self. q}.
    "lien mort, ou message refusé par le transport (trop grand) : la question n'attend plus"
    [self send: msg] on: Error do: [:e | lock critical: [questions removeKey: q ifAbsent: [nil]]. ^r break: e].
    Tracer isNil ifFalse: [Tracer sent: msg on: self]
  ]
  "message à une réponse qui n'est pas encore arrivée (PromiseState>>pipe:…) : envoyé à la réponse
   lointaine ; si elle vient d'arriver (sous pipeLock : la résolution et l'oubli {#f} se font sous
   lui), il attend la résolution comme pour une promesse locale"
  pipelineFrom: aState selector: selector arguments: args resolver: r [
    | msg rr |
    msg := [{#d. 0. {#q. aState remote at: 2}. selector. (args collect: [:a | self encode: a depth: 0]) asArray}]
      on: Error do: [:e | ^r break: e].
    pipeLock critical: [
      (aState isPending and: [aState remote notNil and: [gone not]]) ifTrue: [
        msg at: 3 put: {#q. aState remote at: 2}.
        rr := PromiseResolver new.
        pipelined := pipelined + 1.
        self ask: msg resolver: rr]].
    rr isNil ifTrue: [^aState queue: selector arguments: args resolver: r].
    r resolve: rr promise
  ]

  "--- valeurs → descripteurs"
  "ne rien envoyer d'autre que class à une valeur inconnue : une FarRef ou une Promise
   transmettraient le message"
  encode: v depth: d [
    | cls reg w |
    cls := v class.
    cls == FarRef ifTrue: [
      v isReleased ifTrue: [^VatError signal: 'released reference'].
      v farConnection == self ifTrue: [^{#i. v farId}].
      (v farRoute notNil and: [v farRoute farConnection == self]) ifTrue: [^{#i. v farRoute farId}].
      ^self encodeRelayed: v].
    cls == Promise ifTrue: [^self encodePromise: v].
    (cls == UndefinedObject or: [cls == True or: [cls == False or: [cls == SmallInteger]]]) ifTrue: [^v].
    (cls == Symbol or: [cls == String or: [cls == ByteArray or: [cls == Character]]]) ifTrue: [^v].
    "nombres : des valeurs, copiées par Wire (flottants, grands entiers, fractions)"
    (cls == SmallFloat64 or: [cls == BoxedFloat64 or: [cls == LargePositiveInteger
      or: [cls == LargeNegativeInteger or: [cls == Fraction]]]]) ifTrue: [^v].
    (cls == Array and: [d < 50]) ifTrue: [
      "que des valeurs (multicœur, étape 2 : #227) : les octets Wire du tableau, faits par la
       primitive, sans descripteur par élément ni reconstruction chez l'autre"
      w := Wire encodeValues: v.
      w isNil ifFalse: [^{#w. w}].
      ^({#a} , (v collect: [:x | self encode: x depth: d + 1])) asArray].
    reg := Vat local copyRegistry.
    (reg notNil and: [reg includes: cls]) ifTrue: [^{#g. (reg entryFor: cls) key. reg encode: v as: (DataType object: cls)}].
    ^self exportRef: v
  ]
  "promesse en argument : une réponse de ce lien qui attend → {#q n} (chez l'autre, sa réponse) ;
   tenue → sa valeur ; sinon {#p n} : l'autre a une promesse, résolue par {#u n …} quand la nôtre
   l'est"
  encodePromise: p [
    | st n |
    st := p promiseState.
    (st isPending and: [st remote notNil and: [(st remote at: 1) == self]]) ifTrue: [^{#q. st remote at: 2}].
    st state == #fulfilled ifTrue: [^self encode: st value depth: 0].
    n := lock critical: [| k | k := nextExport. nextExport := nextExport + 1. k].
    p whenResolved: [:x |
      [self send: (x isFulfilled
          ifTrue: [[{#u. n. true. self encode: x value depth: 0}] on: Error do: [:e | {#u. n. false. self encodeReason: e}]]
          ifFalse: [{#u. n. false. self encodeReason: x reason}])]
        on: VatGone do: [:e | nil]].
    ^{#p. n}
  ]
  "chaque envoi d'un numéro est compté : l'objet n'est oublié que quand l'autre a rendu autant de
   réceptions (release), un envoi encore en vol le garde"
  "une FarRef d'un autre lien : exportée (relais) ; entre deux enfants de cette VM, aussi un
   cadeau déposé chez l'exportateur pour le destinataire, qui le prendra par un lien direct"
  encodeRelayed: v [
    | e ids nonce other |
    e := self exportRef: v.
    other := v farConnection.
    (Handoffs and: [self isChildLink and: [other isChildLink and: [other ~~ self and: [other isGone not]]]])
      ifFalse: [^e].
    ids := VatConnection peerIds: channel id with: other channel id.
    ids isNil ifTrue: [^e].
    nonce := VatConnection nextNonce.
    [other send: {#give. ids at: 2. nonce. v farId}] on: VatGone do: [:x | ^e].
    ^{#h. ids at: 1. nonce. e at: 2}
  ]
  "lien avec un enfant de cette VM (pas le parent, pas un frère)"
  isChildLink [ ^channel id > 0 and: [channel id < 1099511627776] ]
  "cadeau du parent pour le frère du canal peer : l'objet exporté n"
  handleGive: m [
    | obj peer |
    obj := [self exportAt: (m at: 4)] on: Error do: [:e | ^self].
    peer := (VmChannel id: (m at: 2)) vatConnection.
    peer addGift: obj nonce: (m at: 3)
  ]
  addGift: obj nonce: n [
    | waiting |
    waiting := lock critical: [
      (pickers includesKey: n)
        ifTrue: [pickers removeKey: n]
        ifFalse: [gifts at: n put: obj. nil]].
    waiting isNil ifFalse: [waiting do: [:q | self answer: q with: (Promise fulfilled: obj)]]
  ]
  "un frère prend son cadeau (s'il n'est pas encore arrivé, à son arrivée)"
  handlePick: m [
    | q n obj found |
    q := m at: 2. n := m at: 3.
    found := false.
    lock critical: [
      (gifts includesKey: n)
        ifTrue: [obj := gifts removeKey: n. found := true]
        ifFalse: [(pickers at: n ifAbsent: [pickers at: n put: OrderedCollection new]) add: q]].
    found ifTrue: [self answer: q with: (Promise fulfilled: obj)]
  ]
  pickup: nonce [
    | r |
    r := PromiseResolver new.
    gone ifTrue: [r break: VatGone new. ^r promise].
    self ask: {#pick. 0. nonce} resolver: r.
    ^r promise
  ]
  exportRef: v [
    ^{#e. lock critical: [| n |
      n := exportIds at: v ifAbsent: [
        n := nextExport. nextExport := nextExport + 1.
        exports at: n put: v. exportIds at: v put: n. n].
      exportCounts at: n put: (exportCounts at: n ifAbsent: [0]) + 1.
      n]}
  ]
  "descripteur → valeur (une FarRef par numéro importé)"
  decode: x [
    | t reg |
    (x isKindOf: Array) ifFalse: [^x].
    t := x first.
    t == #a ifTrue: [^(x copyFrom: 2 to: x size) collect: [:e | self decode: e]].
    "tableau de valeurs (encodeValues:) : Wire ne rend que des valeurs (octets d'un autre : décodage
     borné, WireError)"
    t == #w ifTrue: [| v |
      (x size = 2 and: [(x at: 2) class == String]) ifFalse: [^VatError signal: 'bad value from a vat: #w'].
      v := Wire decode: (x at: 2).
      v class == Array ifFalse: [^VatError signal: 'bad value from a vat: #w'].
      ^v].
    t == #e ifTrue: [^self importRef: (x at: 2)].
    t == #h ifTrue: [^self importHandoff: x].
    t == #i ifTrue: [^self exportAt: (x at: 2)].
    t == #q ifTrue: [^self exportAt: x].
    t == #p ifTrue: [| r |
      r := PromiseResolver new.
      lock critical: [promiseImports at: (x at: 2) put: r].
      ^r promise].
    t == #g ifTrue: [| e |
      reg := Vat local copyRegistry.
      e := reg isNil ifTrue: [nil] ifFalse: [reg entryNamed: (x at: 2)].
      e isNil ifTrue: [^VatError signal: 'copied object of a class not in the copy registry: ' , (x at: 2) printString].
      ^reg decode: (x at: 3) as: (DataType object: e dataClass)].
    t == #x ifTrue: [^RemoteError new setClass: (x at: 2) text: (x at: 3) frames: (x at: 4)].
    ^VatError signal: 'bad value from a vat: ' , t printString
  ]
  "imports faibles : la table ne retient pas la FarRef ; morte (plus personne ne la tient), sa
   finalisation rend le compte à l'exportateur ({#rel}) comme release"
  importAt: n [ ^self import: n counted: false ]
  "numéro reçu dans un message : compté (release ou la finalisation rendront le compte)"
  importRef: n [ ^self import: n counted: true ]
  import: n counted: aBoolean [
    | ref w |
    ^lock critical: [
      aBoolean ifTrue: [importCounts at: n put: (importCounts at: n ifAbsent: [0]) + 1].
      w := imports at: n ifAbsent: [nil].
      ref := w isNil ifTrue: [nil] ifFalse: [w value].
      ref isNil ifTrue: [
        ref := FarRef connection: self id: n.
        w := WeakRef on: ref.
        imports at: n put: w.
        WeakRegistry default add: ref action: (self finalizerFor: n weak: w)].
      ref]
  ]
  "référence passée par le parent avec un cadeau : la FarRef du relais (identité), qui prend sa
   route directe une fois le cadeau reçu"
  importHandoff: x [
    | ref peer |
    ref := self importRef: (x at: 4).
    "le cadeau est toujours pris (sinon il resterait chez l'exportateur) ; la route ne sert qu'une fois"
    ref farNeedsRoute ifTrue: [ref farRouting].
    peer := (VmChannel id: (x at: 2)) vatConnection.
    (peer pickup: (x at: 3)) then: [:direct | ref farRoute isNil ifTrue: [ref farSetRoute: direct]. nil] catch: [:e | nil].
    ^ref
  ]
  "action de finalisation (un bloc créé ici ne tient pas la FarRef : le contexte qui l'a sur sa
   pile n'est pas celui-ci)"
  finalizerFor: n weak: w [ ^[self importDied: n weak: w] ]
  importDied: n weak: w [
    | k |
    k := lock critical: [
      (imports at: n ifAbsent: [nil]) == w
        ifTrue: [imports removeKey: n. importCounts removeKey: n ifAbsent: [0]]
        ifFalse: [nil]].
    w release.
    (k isNil or: [n = 0 or: [gone]]) ifTrue: [^self].
    [self send: {#rel. n. k}] on: VatGone do: [:e | nil]
  ]
  "libération explicite d'une référence importée : l'autre oublie l'objet quand il a reçu autant
   de libérations que d'envois ; la FarRef ne sert plus (messages rompus)"
  release: aFarRef [
    | n k |
    n := aFarRef farId.
    aFarRef farConnection == self ifFalse: [^self].
    k := lock critical: [| w |
      w := imports at: n ifAbsent: [nil].
      (w notNil and: [w value == aFarRef])
        ifTrue: [imports removeKey: n. w release. importCounts removeKey: n ifAbsent: [0]]
        ifFalse: [nil]].
    aFarRef farSetReleased.
    (k isNil or: [n = 0 or: [gone]]) ifTrue: [^self].
    [self send: {#rel. n. k}] on: VatGone do: [:e | nil]
  ]
  handleRelease: m [
    | n k |
    n := m at: 2. k := m at: 3.
    lock critical: [| left |
      left := (exportCounts at: n ifAbsent: [0]) - k.
      left > 0
        ifTrue: [exportCounts at: n put: left]
        ifFalse: [| o |
          exportCounts removeKey: n ifAbsent: [nil].
          o := exports removeKey: n ifAbsent: [nil].
          o isNil ifFalse: [exportIds removeKey: o ifAbsent: [nil]]]]
  ]
  "aBlock value: aFarRef quand le lien meurt (dans un tour) ; tout de suite s'il est déjà mort"
  whenBroken: aFarRef do: aBlock [
    gone ifTrue: [^Vat local enqueue: [aBlock value: aFarRef]].
    lock critical: [breakBlocks add: (Association key: aFarRef value: aBlock)]
  ]
  exportAt: n [
    (n isKindOf: Array) ifTrue: [
      ^lock critical: [answers at: (n at: 2) ifAbsent: [VatError new messageText: 'no such answer: ' , (n at: 2) printString; signal]]].
    n = 0 ifTrue: [^bootstrap].
    ^lock critical: [exports at: n ifAbsent: [VatError new messageText: 'no such export: ' , n printString; signal]]
  ]
  framesTextOf: e [
    | w |
    w := WriteStream on: (String new: 256).
    [e debugFrames do: [:f | w nextPutAll: f label; nextPutAll: ' line '; print: f currentLine; nextPut: (Character value: 10)]]
      on: Error do: [:x | w nextPutAll: '(pile illisible : '; nextPutAll: x messageText asString; nextPut: $)].
    ^w contents
  ]
  "raison d'une promesse rompue → descripteur"
  encodeReason: e [
    | cls |
    cls := e class.
    cls == RemoteError ifTrue: [^{#x. e remoteClass. e messageText asString. e remoteFrames}].
    ((cls == FarRef or: [cls == Promise]) not and: [e isKindOf: Exception]) ifTrue: [
      ^{#x. e class name asString. e messageText asString. ''}].
    ^self encode: e depth: 0
  ]

  "--- réception (n'importe quel lecteur du lien)"
  "erreur rencontrée en traitant un message reçu (le message est ignoré, le lien continue)"
  lastError [ ^lastError ]
  handleRaw: aString [
    ^[self handleRawInner: aString] on: Error do: [:e | lastError := e class name , ': ' , e messageText asString. nil]
  ]
  handleRawInner: aString [
    | m |
    m := [Wire decode: aString from: 2] on: Error do: [:e | ^self].
    ((m isKindOf: Array) and: [m notEmpty]) ifFalse: [^self].
    m first == #d ifTrue: [^self handleDeliver: m].
    m first == #r ifTrue: [^self handleResolve: m].
    m first == #f ifTrue: [^lock critical: [answers removeKey: (m at: 2) ifAbsent: [nil]]].
    m first == #u ifTrue: [^self handleUpdate: m].
    m first == #rel ifTrue: [^self handleRelease: m].
    m first == #give ifTrue: [^self handleGive: m].
    m first == #pick ifTrue: [^self handlePick: m]
  ]
  handleDeliver: m [
    | q target sel args r cause |
    q := m at: 2. sel := m at: 4.
    Tracer isNil ifFalse: [cause := Tracer received: m on: self].
    r := PromiseResolver new.
    [target := self exportAt: (m at: 3).
     ((m at: 3) = 0 and: [target isNil]) ifTrue: [VatError new messageText: 'no object offered to this vat'; signal].
     args := (m at: 5) collect: [:a | self decode: a]]
      on: Error do: [:e | r break: e].
    q = 0 ifFalse: [lock critical: [answers at: q put: r promise]].
    "une promesse ou une référence d'un autre lien : le message la suit (pas de perform:)"
    (r isDone not and: [(Promise isPromise: target) or: [FarRef isFarRef: target]])
      ifTrue: [(FarRef isFarRef: target) ifTrue: [relayed := relayed + 1]. r resolve: (Vat local send: sel arguments: args to: target)]
      ifFalse: [r isDone ifFalse: [
      Vat local enqueue: [| v |
        "la pile se relève dans le gestionnaire : ses contextes seront recyclés ensuite"
        v := [cause isNil
                ifTrue: [Vat local typedPerform: sel arguments: args to: target]
                ifFalse: [Tracer isNil
                  ifTrue: [Vat local typedPerform: sel arguments: args to: target]
                  ifFalse: [Tracer cause: cause during: [Vat local typedPerform: sel arguments: args to: target]]]] on: Error do: [:e |
          r break: (RemoteError new setClass: ((e isKindOf: RemoteError) ifTrue: [e remoteClass] ifFalse: [e class name asString])
            text: e messageText asString frames: (self framesTextOf: e)).
          nil].
        r isDone ifFalse: [r resolve: v]]]].
    q = 0 ifTrue: [^self].
    "une réponse promesse : on répond à sa résolution"
    r promise whenResolved: [:p | self answer: q with: p]
  ]
  answer: q with: aPromise [
    | msg |
    msg := aPromise isFulfilled
      ifTrue: [[{#r. q. true. self encode: aPromise value depth: 0}] on: Error do: [:e | {#r. q. false. self encodeReason: e}]]
      ifFalse: [{#r. q. false. self encodeReason: aPromise reason}].
    [self send: msg] on: VatGone do: [:e | ^nil].
    Tracer isNil ifFalse: [Tracer answered: msg on: self]
  ]
  "réponse : la promesse est résolue, puis l'autre côté peut oublier la réponse (les messages qui
   lui ont été envoyés avant sont passés : le lien garde l'ordre)"
  handleResolve: m [
    | r v ok |
    r := lock critical: [questions removeKey: (m at: 2) ifAbsent: [nil]].
    r isNil ifTrue: [^self].
    Tracer isNil ifFalse: [Tracer resolved: m on: self].
    ok := true.
    v := [self decode: (m at: 4)] on: Error do: [:e | ok := false. e].
    pipeLock critical: [
      (ok and: [m at: 3]) ifTrue: [r resolve: v] ifFalse: [r break: v].
      [self send: {#f. m at: 2}] on: VatGone do: [:e | nil]]
  ]
  handleUpdate: m [
    | r v |
    r := lock critical: [promiseImports removeKey: (m at: 2) ifAbsent: [nil]].
    r isNil ifTrue: [^self].
    v := [self decode: (m at: 4)] on: Error do: [:e | ^r break: e].
    (m at: 3) ifTrue: [r resolve: v] ifFalse: [r break: v]
  ]
]

VmChannel class extend [
  "mise au point : dernière erreur de chaque connexion"
  allLastErrors [ ^Channels isNil ifTrue: [#()] ifFalse: [(Channels values collect: [:c | c connectionOrNil isNil ifTrue: [nil] ifFalse: [c connectionOrNil lastError]]) asArray] ]
]
VmChannel extend [
  "la connexion des vats de ce lien (créée au premier besoin, avec sa pompe)"
  vatConnection [
    | c new |
    new := false.
    c := Smalltalk withoutInterrupts: [
      connection isNil ifTrue: [connection := VatConnection on: self. new := true].
      connection].
    new ifTrue: [c startPump].
    ^c
  ]
  vatMessage: aString [ self vatConnection handleRaw: aString ]
  "la pompe (créée au premier besoin) remet les messages des vats dans l'ordre d'arrivée"
  vatArrived [ self vatConnection wake ]
]

VmWorld extend [
  "référence lointaine vers l'objet d'amorce de l'enfant (Vat local root)"
  root [ ^self channel vatConnection importAt: 0 ]
  "l'objet que l'enfant obtient par Vat parent"
  offer: anObject [ self channel vatConnection bootstrap: anObject ]
  "interface décrite par un type : l'objet offert est une facette (84-typesvaluesfacet.st), chaque
   message reçu vérifié à l'arrivée"
  offer: anObject as: aType [ ^self offer: (anObject restrictedTo: aType) ]
  vatConnection [ ^self channel vatConnection ]
  "donne à l'enfant une référence (vers un frère, par exemple : w2 root, ou un objet de w2) sous un
   nom (Vat named: dans l'enfant) ; ses messages passent par ce vat (relais), réponses comprises ;
   promesse de la présentation faite"
  introduce: aRef as: aName [ ^self root introduce: aRef as: aName ]
]

"référence lointaine (sans superclasse : voir le commentaire du fichier)"
ProxyCore subclass: FarRef [
  | farConnection farId farReleased farRoute farInflight farRouting |
  FarRef class >> connection: c id: n [ | core | core := self basicNew. core setConnection: c id: n. ^self proxyFor: core ]
  FarRef class >> isFarRef: x [ ^x class == FarRef ]
  setConnection: c id: n [ farConnection := c. farId := n. ^proxy ]
  farConnection [ ^farConnection ]
  farId [ ^farId ]
  edgeKind [ ^#eventual ]
  mustBeBoolean [ ^NonBooleanReceiver signalOn: proxy named: 'a FarRef (a remote object: use then:)' ]
  = x [ ^proxy == x ]
  hash [ ^proxy identityHash ]
  isNil [ ^false ]
  notNil [ ^true ]
  yourself [ ^proxy ]
  eventual [ ^proxy ]
  "prédicats de type : une promesse (une référence) n'est ni un nombre ni une chaîne (réponse
   locale : sinon le repli de 3 + p recevrait une promesse au lieu d'un booléen)"
  isNumber [ ^false ]
  isInteger [ ^false ]
  isString [ ^false ]
  isSymbol [ ^false ]
  isCharacter [ ^false ]
  isArray [ ^false ]
  isFloat [ ^false ]
  isClass [ ^false ]
  isBlock [ ^false ]
  isKindOf: aClass [ ^self class == aClass ]
  isMemberOf: aClass [ ^self class == aClass ]
  respondsTo: aSymbol [ ^self class canUnderstand: aSymbol ]
  isBroken [ ^farConnection isGone ]
  "champs pour l'inspecteur (sans rien envoyer à l'objet lointain)"
  inspectorFields [
    ^{Association key: 'pair' value: farConnection peerName.
      Association key: 'état' value: (farConnection isGone ifTrue: ['perdu'] ifFalse: ['vivant']).
      Association key: 'questions en attente sur le lien' value: farConnection pendingQuestions.
      Association key: 'canal' value: farConnection channel id.
      Association key: 'numéro' value: farId.
      Association key: 'route directe' value: farRoute.
      Association key: 'messages relayés en attente' value: (farInflight ifNil: [0]).
      Association key: 'libérée' value: farReleased == true.
      Association key: 'rompue' value: farConnection isGone}
  ]
  isReleased [ ^farReleased == true ]
  farSetReleased [ farReleased := true. ^proxy ]
  "route directe (étape 9) : une FarRef par un lien direct vers le même objet ; prise seulement
   quand aucun message relayé n'attend sa réponse (l'ordre des messages est gardé)"
  farRoute [ ^farRoute ]
  farSetRoute: aFarRef [ farRoute := aFarRef. ^proxy ]
  farNeedsRoute [ ^farRoute isNil and: [farRouting ~~ true] ]
  "messages relayés qui attendent encore leur réponse (la route directe ne sert qu'à 0)"
  farInflightCount [ ^farInflight ifNil: [0] ]
  farRouting [ farRouting := true. ^proxy ]
  "envoi : par la route directe si elle est prête, sinon par ce lien (compté jusqu'à la réponse)"
  farDeliver: selector arguments: args [
    | p |
    farReleased == true ifTrue: [^Promise broken: (VatError new messageText: 'released reference')].
    (farRoute notNil and: [(farInflight ifNil: [0]) = 0 and: [farRoute isBroken not]])
      ifTrue: [^farRoute farDeliver: selector arguments: args].
    farRouting == true ifFalse: [^farConnection deliver: selector arguments: args to: farId].
    Smalltalk withoutInterrupts: [farInflight := (farInflight ifNil: [0]) + 1].
    p := farConnection deliver: selector arguments: args to: farId.
    p promiseState whenDone: [:st | Smalltalk withoutInterrupts: [farInflight := farInflight - 1]].
    ^p
  ]
  "plus besoin de l'objet lointain : l'autre vat pourra l'oublier"
  release [ farConnection release: proxy. ^proxy ]
  whenBroken: aBlock [ farConnection whenBroken: proxy do: aBlock. ^proxy ]
  printOn: aStream [
    aStream nextPutAll: 'a FarRef '; print: farId; nextPutAll: ' (vat '; print: farConnection channel id; nextPut: $).
    farConnection isGone ifTrue: [aStream nextPutAll: ' broken'].
    farReleased == true ifTrue: [aStream nextPutAll: ' released'].
    ^proxy
  ]
  printString [ | s | s := WriteStream on: (String new: 32). self printOn: s. ^s contents ]
  displayString [ ^self printString ]
  printNl [ Transcript showCr: self printString. ^proxy ]
  displayNl [ Transcript showCr: self printString. ^proxy ]
  forward: aSelector arguments: args [ ^self farDeliver: aSelector arguments: args ]
]
Eval [ Vat remoteRefClass: FarRef ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association BoxedFloat64 ByteArray Character CompileError DataType Dictionary Error Exception
  False Fraction IdentityDictionary Job LargeNegativeInteger LargePositiveInteger NetWatch NonBooleanReceiver Object
  OrderedCollection Processor Promise PromiseResolver ProxyCore Semaphore SmallFloat64 SmallInteger Smalltalk StCompiler String
  Symbol Transcript True UndefinedObject Vat VatError VatGone VmChannel VmWorld WeakRef WeakRegistry Wire
  WorldError WriteStream"
