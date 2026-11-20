"Vats entre VM (plan des vats, étapes 2-3) : protocole façon CapTP sur le lien d'un conteneur
 (VmWorld), références lointaines (FarRef) et passage des valeurs.

   r := w root.                       référence lointaine vers l'objet d'amorce de l'enfant
   (r evaluate: '3 + 4') wait          → 7 (un envoi lointain rend une Promise)
   w offer: obj.                      l'objet que l'enfant obtient par Vat parent (rien par défaut :
                                      un enfant n'a aucune autorité sur l'hôte sans qu'on la donne)
   Vat parent foo: x                  (dans l'enfant) envoi à cet objet

 Messages (sur le lien, premier octet $V puis Wire) : {#d question cible sélecteur arguments}
 (question 0 : sans réponse ; cible = numéro exporté par le destinataire, 0 = objet d'amorce),
 {#r question tenue? valeur}. Valeurs : nil, booléens, SmallInteger, Character, Symbol, String,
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

Error subclass: VatGone [ description [ ^'vat gone (link closed)' ] ]

"objet d'amorce d'un enfant (Vat local root) : le parent, qui contrôle déjà l'enfant, peut y
 évaluer du code"
Object subclass: VatBootstrap [
  evaluate: aString [ ^Compiler evaluate: aString ]
  "un bloc (source) appliqué à un argument : les FarRef arrivent ainsi dans le code de l'enfant"
  evaluate: aString with: x [ ^(Compiler evaluate: aString) value: x ]
  evaluate: aString with: x with: y [ ^(Compiler evaluate: aString) value: x value: y ]
  at: aName [ ^Smalltalk at: aName asSymbol ifAbsent: [nil] ]
  ping [ ^#pong ]
]

Vat extend [
  "objet d'amorce donné au parent (par défaut un VatBootstrap)"
  root [ ^(self propertyAt: #root) ifNil: [self propertyAt: #root put: VatBootstrap new] ]
  root: anObject [ self propertyAt: #root put: anObject ]
  "registre de copie : les objets de ses classes passent par copie (graphe), sinon par référence"
  copyRegistry [ ^self propertyAt: #copyRegistry ]
  copyRegistry: aDataRegistry [ self propertyAt: #copyRegistry put: aDataRegistry ]
]
Vat class extend [
  "dans un conteneur : l'objet que le parent lui a offert (w offer:)"
  parent [ ^(VmChannel id: 0) vatConnection importAt: 0 ]
]

Object subclass: VatConnection [
  | channel exports exportIds nextExport imports questions nextQuestion lock bootstrap gone pump pumpSem answers pipeLock promiseImports pipelined |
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
  "réponses gardées pour les messages en vol (oubliées par {#f n}), messages envoyés à une réponse
   pas encore arrivée"
  answerCount [ ^answers size ]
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
  checkAlive [
    | b |
    channel id = 0 ifTrue: [^self].
    b := VmWorld primState: channel id.
    (b < 0 or: [(b bitAnd: 1) = 0]) ifTrue: [self breakAll]
  ]
  "lien mort : questions rompues, références rompues"
  breakAll [
    | qs |
    gone ifTrue: [^self].
    qs := lock critical: [gone := true. questions].
    lock critical: [questions := Dictionary new].
    qs do: [:r | r break: VatGone new].
    lock critical: [qs := promiseImports. promiseImports := Dictionary new].
    qs do: [:r | r break: VatGone new].
    pumpSem isNil ifFalse: [pumpSem signal]
  ]

  "--- envoi"
  send: anArray [
    gone ifTrue: [^VatGone signal].
    ^[channel send: 'V' , (Wire encode: anArray)] on: WorldError do: [:e | self breakAll. VatGone signal]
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
    [self send: msg] on: VatGone do: [:e | r break: e]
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
    | cls reg |
    cls := v class.
    cls == FarRef ifTrue: [
      v farConnection == self ifTrue: [^{#i. v farId}].
      ^self exportRef: v].
    cls == Promise ifTrue: [^self encodePromise: v].
    (cls == UndefinedObject or: [cls == True or: [cls == False or: [cls == SmallInteger]]]) ifTrue: [^v].
    (cls == Symbol or: [cls == String or: [cls == ByteArray or: [cls == Character]]]) ifTrue: [^v].
    (cls == Array and: [d < 50]) ifTrue: [^({#a} , (v collect: [:x | self encode: x depth: d + 1])) asArray].
    reg := Vat local copyRegistry.
    (reg notNil and: [reg includes: cls]) ifTrue: [^{#g. cls name asString. reg encode: v as: (DataType object: cls)}].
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
  exportRef: v [
    ^{#e. lock critical: [exportIds at: v ifAbsent: [
        | n | n := nextExport. nextExport := nextExport + 1.
        exports at: n put: v. exportIds at: v put: n. n]]}
  ]
  "descripteur → valeur (une FarRef par numéro importé)"
  decode: x [
    | t reg |
    (x isKindOf: Array) ifFalse: [^x].
    t := x first.
    t == #a ifTrue: [^(x copyFrom: 2 to: x size) collect: [:e | self decode: e]].
    t == #e ifTrue: [^self importAt: (x at: 2)].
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
  importAt: n [
    ^lock critical: [imports at: n ifAbsent: [imports at: n put: (FarRef connection: self id: n)]]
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
  handleRaw: aString [
    | m |
    m := [Wire decode: (aString copyFrom: 2 to: aString size)] on: Error do: [:e | ^self].
    ((m isKindOf: Array) and: [m notEmpty]) ifFalse: [^self].
    m first == #d ifTrue: [^self handleDeliver: m].
    m first == #r ifTrue: [^self handleResolve: m].
    m first == #f ifTrue: [^lock critical: [answers removeKey: (m at: 2) ifAbsent: [nil]]].
    m first == #u ifTrue: [^self handleUpdate: m]
  ]
  handleDeliver: m [
    | q target sel args r |
    q := m at: 2. sel := m at: 4.
    r := PromiseResolver new.
    [target := self exportAt: (m at: 3).
     ((m at: 3) = 0 and: [target isNil]) ifTrue: [VatError new messageText: 'no object offered to this vat'; signal].
     args := (m at: 5) collect: [:a | self decode: a]]
      on: Error do: [:e | r break: e].
    q = 0 ifFalse: [lock critical: [answers at: q put: r promise]].
    "une promesse ou une référence d'un autre lien : le message la suit (pas de perform:)"
    (r isDone not and: [(Promise isPromise: target) or: [FarRef isFarRef: target]])
      ifTrue: [r resolve: (Vat local send: sel arguments: args to: target)]
      ifFalse: [r isDone ifFalse: [
      Vat local enqueue: [| v |
        "la pile se relève dans le gestionnaire : ses contextes seront recyclés ensuite"
        v := [target perform: sel withArguments: args] on: Error do: [:e |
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
    [self send: msg] on: VatGone do: [:e | nil]
  ]
  "réponse : la promesse est résolue, puis l'autre côté peut oublier la réponse (les messages qui
   lui ont été envoyés avant sont passés : le lien garde l'ordre)"
  handleResolve: m [
    | r v ok |
    r := lock critical: [questions removeKey: (m at: 2) ifAbsent: [nil]].
    r isNil ifTrue: [^self].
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
]

VmWorld extend [
  "référence lointaine vers l'objet d'amorce de l'enfant (Vat local root)"
  root [ ^self channel vatConnection importAt: 0 ]
  "l'objet que l'enfant obtient par Vat parent"
  offer: anObject [ self channel vatConnection bootstrap: anObject ]
  vatConnection [ ^self channel vatConnection ]
]

"référence lointaine (sans superclasse : voir le commentaire du fichier)"
Object subclass: FarRef [
  | farConnection farId |
  FarRef class >> connection: c id: n [ ^self basicNew setConnection: c id: n ]
  FarRef class >> isFarRef: x [ ^x class == FarRef ]
  setConnection: c id: n [ farConnection := c. farId := n ]
  farConnection [ ^farConnection ]
  farId [ ^farId ]
  class [ <primitive: 21> ]
  identityHash [ <primitive: 97> ]
  ~~ x [ ^(self == x) == false ]
  = x [ ^self == x ]
  hash [ ^self identityHash ]
  isNil [ ^false ]
  notNil [ ^true ]
  yourself [ ^self ]
  eventual [ ^self ]
  isBroken [ ^farConnection isGone ]
  printOn: aStream [
    aStream nextPutAll: 'a FarRef '; print: farId; nextPutAll: ' (vat '; print: farConnection channel id; nextPut: $).
    farConnection isGone ifTrue: [aStream nextPutAll: ' broken']
  ]
  printString [ | s | s := WriteStream on: (String new: 32). self printOn: s. ^s contents ]
  displayString [ ^self printString ]
  printNl [ Transcript showCr: self printString ]
  displayNl [ Transcript showCr: self printString ]
  doesNotUnderstand: aMessage [ ^farConnection deliver: aMessage selector arguments: aMessage arguments to: farId ]
]
Eval [ FarRef instVarAt: 1 put: nil. Vat remoteRefClass: FarRef ]
