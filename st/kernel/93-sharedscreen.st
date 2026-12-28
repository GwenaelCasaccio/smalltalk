"Écran partagé (plan Croquet, étape 6 ; docs/journal/croquet.md) : une application du bureau qui
 tourne dans la réplique d'une session répliquée ; chaque participant en voit la fenêtre sur son
 bureau, et ce qu'il y tape arrive chez tous.

   app := SharedApplication join: 'salle' at: 'reflector:' app: #TextEditor in: aDesktop.

 C'est le protocole des applications dans leur VM (93-remoteapp.st), passé par le flot au lieu
 d'un canal RPC :
 - dans la réplique, SharedScreenModel (le modèle de la session) tient un RemoteAppServer branché
   sur un SharedScreenChannel : ce que le serveur enverrait à l'hôte est publié (Replica publish:),
   par toutes les répliques à la fois, chacune à son hôte ;
 - sur chaque hôte, SharedApplication (une RemoteApplication sans VM à elle) envoie touches, souris,
   collages, actions et réponses dans le flot (ReplicatedSession submit:), et applique ce que sa
   réplique publie à ses fenêtres (SharedWindow).
 Le premier participant crée la salle, y lance l'application (taille de l'écran partagé : 80 × 24
 par défaut) ; un arrivant reprend l'instantané, puis demande que tout soit renvoyé (refresh : la
 demande passe par le flot, toutes les répliques renvoient tout, ce qui ne change rien chez les
 autres).
 Ce qui reste propre à chaque hôte : la place des fenêtres, le focus (rien n'est envoyé), et la
 fermeture (fermer la fenêtre quitte la session ; l'application continue chez les autres). Les
 invites, menus et dialogues que l'application demande au bureau ne s'ouvrent que chez le
 participant dont l'entrée les a demandés (son numéro voyage avec l'entrée) ; de même pour le
 presse-papiers (copier). Coller depuis l'application elle-même ne lit pas le presse-papiers d'un
 hôte (une réplique ne lit rien d'un hôte) : coller par le bureau (le texte voyage dans l'entrée).
 Entrées (Wire, dans {#in. …}) : {#ui. méthode. arguments. participant} ; publications : les mêmes."

"--- dans la réplique"
Object subclass: SharedScreenModel [
  | server channel |
  server [ ^server ]
  replicaInput: m [
    | method |
    ((m isKindOf: Array) and: [m size = 4 and: [m first = #ui and: [(m at: 3) isKindOf: Array]]]) ifFalse: [^self].
    method := m at: 2.
    channel isNil ifTrue: [channel := SharedScreenChannel new. server := RemoteAppServer on: channel].
    channel target: (m at: 4).
    method = 'refresh' ifTrue: [^server resend].
    "une seule application par salle : un second départ renvoie tout"
    (method = 'start' and: [server desktop notNil]) ifTrue: [^server resend].
    server rpcNotification: method arguments: (m at: 3)
  ]
]

"ce que le serveur enverrait à l'hôte, publié, avec le participant dont l'entrée est en cours"
Object subclass: SharedScreenChannel [
  | target |
  target: p [ target := p ]
  notify: aMethod arguments: args [ Replica publish: {#ui. aMethod. args. target} ]
  "le presse-papiers d'un hôte ne se lit pas depuis une réplique"
  call: aMethod arguments: args timeoutMs: ms [ ^nil ]
  isClosed [ ^false ]
]

"--- sur chaque hôte"
RemoteWindow subclass: SharedWindow [
  | size |
  "fermer : quitter la session (l'application continue chez les autres)"
  setId: n remote: anApp [
    remoteId := n.
    remote := anApp.
    self closeGuard: [:close | close value. remote quit]
  ]
  "la taille est celle de l'écran partagé ; la place est à l'hôte"
  bounds: aRect [
    bounds := size isNil
      ifTrue: [aRect]
      ifFalse: [Rect x: aRect x y: aRect y width: (size at: 1) height: (size at: 2)].
    self layout.
    dead isNil ifFalse: [needsFull := true]
  ]
  "le focus est à l'hôte"
  active: aBoolean [ active := aBoolean ]
  applyRows: rows width: w height: h cursor: c [
    (size = {w. h}) ifFalse: [
      size := {w. h}.
      bounds isNil ifFalse: [self bounds: bounds].
      desktop isNil ifFalse: [desktop deferUI: [desktop invalidate]]].
    ^super applyRows: rows width: w height: h cursor: c
  ]
]

RemoteApplication subclass: SharedApplication [
  | session room address reader width height |
  SharedApplication class >> appName [ ^'Écran partagé' ]
  "rejoint (ou crée) la salle aRoom du réflecteur anAddress ; le premier participant y lance
   l'application de classe aName"
  SharedApplication class >> join: aRoom at: anAddress app: aName in: aDesktop [
    ^self join: aRoom at: anAddress app: aName in: aDesktop width: 80 height: 24
  ]
  SharedApplication class >> join: aRoom at: anAddress app: aName in: aDesktop width: w height: h [
    | app |
    app := self new.
    app setRoom: aRoom address: anAddress width: w height: h.
    app attachTo: aDesktop.
    app prepareRemote: aName asString document: nil.
    (aDesktop notNil and: [aDesktop isRunning and: [aDesktop isCompositor and: [app isAsync]]])
      ifTrue: [app post: [app startRemote]]
      ifFalse: [app sync: [app startRemote]].
    ^app
  ]
  setRoom: aRoom address: anAddress width: w height: h [ room := aRoom. address := anAddress. width := w. height := h ]
  session [ ^session ]
  "la session répliquée (moniteur de session)"
  sharedSession [ ^session ]
  isRemoteAlive [ ^session notNil and: [session state ~= #closed] ]
  "la session : le premier lance l'application, un arrivant demande que tout soit renvoyé ; les
   publications de la réplique sont lues par un processus à part, appliquées dans celui de
   l'application"
  startRemote [
    session := ReplicatedSession join: room at: address.
    reader := [self readOutputs] newProcess.
    reader name: 'écran partagé : ' , (SharedModelView labelOf: room).
    reader resume.
    session client members size = 1 ifTrue: [
      session model: 'SharedScreenModel'.
      ^self submit: 'start' with: {remoteName. width. height. nil. false. Theme current scrollSide}].
    (session waitReadyMs: 600000) ifFalse: [^self post: [self remoteDied]].
    self submit: 'refresh' with: #()
  ]
  submit: aMethod with: args [ session submit: {#ui. aMethod. args. session client id} ]
  readOutputs [
    | o |
    [session state ~= #closed] whileTrue: [
      o := session nextOutputTimeoutMs: 200.
      ((o isKindOf: Array) and: [o size = 4 and: [o first = #ui]]) ifTrue: [
        self post: [self shared: (o at: 2) arguments: (o at: 3) target: (o at: 4)]]].
    stopping == true ifFalse: [self post: [self remoteDied]]
  ]
  "ce que la réplique publie : les demandes au bureau et le presse-papiers seulement chez le
   participant dont l'entrée les a faites"
  shared: aMethod arguments: args target: p [
    ((aMethod = 'ask' or: [aMethod = 'clip']) and: [p ~= session client id]) ifTrue: [^nil].
    ^self remote: aMethod arguments: args
  ]
  "--- vers la réplique : ce qui est propre à l'hôte (place, focus, fermeture) ne part pas"
  send: anEvent window: aWindow with: args [
    (#('bounds' 'active' 'close') includes: anEvent) ifTrue: [^nil].
    ^super send: anEvent window: aWindow with: args
  ]
  send: anEvent id: n with: args [
    (session isNil or: [session state ~= #ready]) ifTrue: [^nil].
    (#('bounds' 'active' 'close' 'settings') includes: anEvent) ifTrue: [^nil].
    self submit: anEvent with: {n} , args.
    ^nil
  ]
  "pas d'accusés à attendre : chacun voit l'écran de sa réplique"
  isBusy [ ^false ]
  "--- fenêtres : partagées (la première est celle ouverte en attendant)"
  openPlaceholder [
    desktop isNil ifTrue: [^self].
    placeholder := SharedWindow id: nil remote: self title: (remoteClass isNil ifTrue: [remoteName] ifFalse: [remoteClass appName]).
    desktop syncUI: [desktop addWindow: placeholder].
    self adopt: placeholder
  ]
  remoteOpened: n title: aString [
    | w |
    "déjà ouverte (tout renvoyé pour un arrivant) : seulement le titre"
    w := self windowAt: n.
    w isNil ifFalse: [w title: aString. ^w].
    placeholder isNil ifFalse: [
      w := placeholder.
      placeholder := nil.
      w setRemoteId: n.
      w title: aString.
      byId at: n put: w.
      desktop isNil ifFalse: [desktop deferUI: [desktop invalidate]].
      ^w].
    w := SharedWindow id: n remote: self title: aString.
    byId at: n put: w.
    desktop isNil ifTrue: [^w].
    desktop syncUI: [desktop addWindow: w].
    self adopt: w.
    ^w
  ]
  "r sur la fenêtre arrêtée : rejoindre la salle de nouveau"
  relaunch [
    | new |
    new := self class join: room at: address app: remoteName in: desktop width: width height: height.
    self quit.
    ^new
  ]
  stopProcess [
    stopping := true.
    reader isNil ifFalse: [reader == Processor activeProcess ifFalse: [reader terminate]. reader := nil].
    session isNil ifFalse: [session close].
    super stopProcess
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Object Processor Rect RemoteAppServer RemoteApplication RemoteWindow Replica
  ReplicatedSession SharedModelView Theme"
