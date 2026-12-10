"Applications du bureau dans leur propre VM (plan des applications en VM séparée, étape 1 : fenêtre
 distante). L'application tourne dans une VM enfant (Domain, préréglage container), avec son tas,
 ses pannes et ses quotas ; le bureau de l'hôte n'en voit que des fenêtres distantes.

 Hôte :
 - RemoteApplication : une application de l'hôte (son processus, sa place dans le bureau) qui tient
   la VM enfant et le canal RPC sur son lien. Elle traduit ce que l'enfant envoie (fenêtres ouvertes,
   fermées, rangées redessinées, titres, messages) en fenêtres du bureau.
 - RemoteWindow : une fenêtre dont le tampon est rempli par les rangées de l'enfant ; les événements
   (touches, souris, bornes, focus, collage, fermeture) partent en notifications, sans attendre :
   le compositeur n'attend jamais l'enfant. L'enfant dessine tout (cadre, titre, contenu).
 Enfant :
 - RemoteAppServer : lance l'application dans un ChildDesktop (un bureau sans terminal, qui ne tourne
   pas : tout y est synchrone), applique chaque événement, redessine les fenêtres et n'envoie que
   les rangées modifiées, avec le numéro du dernier événement traité (accusé).

   app := RemoteApplication launch: #TextEditor in: aDesktop.
   app domain                         la VM de l'application (Domain)
   app isRemoteAlive

 Protocole (notifications sur le canal RPC, valeurs du Wire de base ; w = numéro de fenêtre donné
 par l'enfant) :
   hôte → enfant   start {classe. largeur. hauteur}
                   key {w. événement}   mouse {w. bouton. action. x. y. mods}   paste {w. texte}
                   bounds {w. x. y. largeur. hauteur}   active {w. booléen}   close {w}
                   (chacun compté : l'accusé de l'enfant dit le dernier traité)
   enfant → hôte   hello {nom de l'application}
                   opened {w. titre}   closed {w}   title {w. titre}   message {texte}
                   rows {w. largeur. hauteur. rangées. curseur. accusé}
                     rangées = {{y. cellules}…} (cellules de Screen : point de code + attribut << 24),
                     curseur = {x. y. affiché}
                   ack {accusé}  (rien n'a changé)
 Les rangées d'une taille qui n'est plus celle de la fenêtre (un redimensionnement en route) sont
 ignorées : l'enfant renvoie tout après les nouvelles bornes."

"--- hôte"
Window subclass: RemoteWindow [
  | remoteId remote rowsApplied |
  RemoteWindow class >> id: n remote: anApp title: aString [ ^(self on: View new title: aString) setId: n remote: anApp ]
  setId: n remote: anApp [
    remoteId := n.
    remote := anApp.
    "fermer : l'enfant décide (sa garde, une confirmation…) et répond closed"
    self closeGuard: [:close | remote send: 'close' window: self with: #()]
  ]
  remoteId [ ^remoteId ]
  "rangées reçues au dernier envoi (tests, mise au point)"
  rowsApplied [ ^rowsApplied ]
  remote [ ^remote ]
  "géométrie et focus : décidés par l'hôte, transmis à l'enfant"
  bounds: aRect [
    bounds := aRect.
    self layout.
    remote send: 'bounds' window: self with: {aRect x. aRect y. aRect width. aRect height}
  ]
  active: aBoolean [
    active := aBoolean.
    remote send: 'active' window: self with: {aBoolean}
  ]
  handleKey: ev [ remote send: 'key' window: self with: {ev}. ^true ]
  handleMouse: m [ remote send: 'mouse' window: self with: {m button. m action. m x. m y. m mods}. ^true ]
  releaseCapture [ ]
  pasteText: aString [ remote send: 'paste' window: self with: {aString}. ^true ]
  "rien à dessiner ici : le tampon est celui que l'enfant envoie (à la taille de la fenêtre, blanc
   en attendant)"
  renderBuffer [ self ensureBuffer ]
  renderDirty [ self ensureBuffer ]
  hasDamage [ ^false ]
  ensureBuffer [
    (bounds isNil or: [self hasBufferOfSize]) ifTrue: [^self].
    buffer := Screen width: (bounds width max: 1) height: (bounds height max: 1).
    buffer hideCursor
  ]
  "rangées de l'enfant : seulement si elles sont à la taille de la fenêtre"
  applyRows: rows width: w height: h cursor: c [
    | cells |
    (bounds notNil and: [bounds width = w and: [bounds height = h]]) ifFalse: [^false].
    self ensureBuffer.
    cells := buffer cells.
    rows do: [:r | | y line d |
      y := r first. line := r last.
      ((y between: 0 and: h - 1) and: [line size = w]) ifTrue: [
        d := y * w + 1.
        cells primReplaceFrom: d to: d + w - 1 with: line startingAt: 1]].
    rowsApplied := rows size.
    buffer cursorX: (c at: 1) y: (c at: 2).
    (c at: 3) == true ifTrue: [buffer showCursor] ifFalse: [buffer hideCursor].
    ^true
  ]
]

Application subclass: RemoteApplication [
  | domain channel remoteName byId sent acked waitingSince ackSem lock stopping |
  RemoteApplication class >> appName [ ^'Application dans une VM' ]
  "lance l'application de classe aName (son nom) dans une VM à elle, rattachée à aDesktop"
  RemoteApplication class >> launch: aName in: aDesktop [
    ^self runNew: [:app | app startRemote: aName. app] in: aDesktop
  ]
  appName [ ^remoteName ifNil: [self class appName] ]
  domain [ ^domain ]
  channel [ ^channel ]
  windowAt: n [ ^byId at: n ifAbsent: [nil] ]
  isRemoteAlive [ ^channel notNil and: [channel isClosed not] ]
  startRemote: aName [
    | a |
    byId := Dictionary new.
    sent := 0. acked := 0.
    ackSem := Semaphore new.
    lock := Semaphore forMutualExclusion.
    remoteName := aName asString.
    domain := Domain spawn: (DomainSpec container name: remoteName; yourself).
    domain world evaluate: 'RemoteAppServer serveParent. nil'.
    channel := RpcChannel on: (RpcVmTransport toWorld: domain world) handler: self.
    a := desktop isNil ifTrue: [Rect x: 0 y: 0 width: 80 height: 24] ifFalse: [desktop area].
    channel notify: 'start' arguments: {remoteName. a width. a height}
  ]
  "--- vers l'enfant : notifications comptées (l'accusé de l'enfant dit le dernier traité)"
  send: anEvent window: aWindow with: args [
    (channel isNil or: [channel isClosed]) ifTrue: [^nil].
    lock critical: [
      sent := sent + 1.
      waitingSince isNil ifTrue: [waitingSince := Delay clock]].
    [channel notify: anEvent arguments: {aWindow remoteId} , args] on: Error do: [:e | nil].
    ^nil
  ]
  "tous les événements envoyés ont été traités par l'enfant et chaque fenêtre a reçu ses rangées
   (tests, mise au point) ; faux après ms"
  isIdle [ ^acked >= sent and: [byId allSatisfy: [:w | w rowsApplied notNil]] ]
  waitIdle: ms [
    | t |
    t := Delay clock + (ms * 1000).
    [self isIdle] whileFalse: [
      (channel isNil or: [channel isClosed]) ifTrue: [^false].
      Delay clock > t ifTrue: [^false].
      ackSem waitTimeoutMs: 20].
    ^true
  ]
  "occupée tant que l'enfant n'a pas traité ce qu'elle lui a envoyé : « ne répond pas » au-delà
   du délai du bureau, comme une application de l'hôte"
  isBusy [ ^super isBusy or: [waitingSince notNil] ]
  busyMicros [ ^waitingSince isNil ifTrue: [super busyMicros] ifFalse: [(Delay clock - waitingSince) max: super busyMicros] ]
  "(pas d'interruption d'un événement de l'enfant : un conteneur tourne sans tranches de temps,
   son lecteur attend la fin de l'événement ; « fermer de force » arrête la VM)"
  "--- de l'enfant : traité par le processus de l'application"
  rpcNotification: aMethod arguments: args [ self post: [self remote: aMethod arguments: args] ]
  rpcRequest: aMethod arguments: args [ ^nil ]
  rpcChannelClosed: aChannel [ stopping == true ifFalse: [self post: [self remoteDied]] ]
  remote: aMethod arguments: a [
    | w |
    aMethod = 'hello' ifTrue: [^remoteName := a first].
    aMethod = 'opened' ifTrue: [^self remoteOpened: (a at: 1) title: (a at: 2)].
    aMethod = 'rows' ifTrue: [
      "les rangées d'abord : l'accusé réveille qui attend (waitIdle:)"
      w := self windowAt: (a at: 1).
      w isNil ifFalse: [w applyRows: (a at: 4) width: (a at: 2) height: (a at: 3) cursor: (a at: 5)].
      ^self noteAck: (a at: 6)].
    aMethod = 'ack' ifTrue: [^self noteAck: a first].
    aMethod = 'title' ifTrue: [
      w := self windowAt: (a at: 1).
      w isNil ifFalse: [w title: (a at: 2). desktop isNil ifFalse: [desktop deferUI: [desktop invalidate]]].
      ^nil].
    aMethod = 'closed' ifTrue: [
      w := byId removeKey: a first ifAbsent: [nil].
      ^(w isNil or: [desktop isNil]) ifFalse: [desktop forceClose: w]].
    aMethod = 'message' ifTrue: [^desktop isNil ifFalse: [desktop message: a first]].
    ^nil
  ]
  noteAck: n [
    lock critical: [
      acked := acked max: n.
      acked >= sent ifTrue: [waitingSince := nil]].
    ackSem signal
  ]
  remoteOpened: n title: aString [
    | w |
    w := RemoteWindow id: n remote: self title: aString.
    byId at: n put: w.
    desktop isNil ifTrue: [^w].
    desktop syncUI: [desktop addWindow: w].
    self adopt: w.
    ^w
  ]
  "l'enfant est mort (ou le canal fermé) : ses fenêtres se ferment"
  remoteDied [
    | ws |
    waitingSince := nil.
    ackSem signal.
    ws := byId values.
    byId := Dictionary new.
    (desktop isNil or: [stopping == true]) ifTrue: [^self].
    ws do: [:w | desktop forceClose: w]
  ]
  "la VM s'arrête avec l'application"
  stopProcess [
    stopping := true.
    super stopProcess.
    channel isNil ifFalse: [channel close].
    (domain notNil and: [domain isDead not]) ifTrue: [domain stop]
  ]
]

"--- enfant"
Desktop subclass: ChildDesktop [
  | server |
  server: aServer [ server := aServer ]
  statusMessage [ ^message ]
  "la géométrie vient de l'hôte : une fenêtre ouverte garde ses bornes de départ jusque-là"
  relayout [ windows do: [:w | (w bounds isNil or: [w bounds isEmpty]) ifTrue: [w bounds: w floatBounds]] ]
  message: aString [ message := aString. server isNil ifFalse: [server noteMessage: aString] ]
]

Object subclass: RemoteAppServer [
  | channel desktop app ids nextId sentCells titles seq lastMessage |
  "dans l'enfant (appelé par l'hôte dans une évaluation) : le canal vers le parent"
  RemoteAppServer class >> serveParent [ ^self new connect ]
  connect [
    ids := IdentityDictionary new.
    nextId := 0.
    sentCells := Dictionary new.
    titles := Dictionary new.
    seq := 0.
    channel := RpcChannel on: RpcVmTransport toParent handler: self
  ]
  desktop [ ^desktop ]
  application [ ^app ]
  rpcRequest: aMethod arguments: args [ ^nil ]
  rpcNotification: aMethod arguments: args [
    aMethod = 'start' ifTrue: [^self start: (args at: 1) width: (args at: 2) height: (args at: 3)].
    desktop isNil ifTrue: [^nil].
    seq := seq + 1.
    [self event: aMethod window: (self windowAt: args first) arguments: (args copyFrom: 2 to: args size)]
      on: Error do: [:e | desktop message: 'Erreur : ' , e messageText. e return: nil].
    self flush
  ]
  start: aName width: w height: h [
    | c |
    desktop := ChildDesktop on: (Screen width: w height: h).
    desktop server: self.
    Desktop current: desktop.
    c := Application allSubclasses detect: [:k | k name asString = aName asString] ifNone: [nil].
    c isNil ifTrue: [^channel notify: 'message' arguments: {'application inconnue : ' , aName asString}].
    channel notify: 'hello' arguments: {c appName}.
    [app := c launchIn: desktop] on: Error do: [:e | desktop message: 'Erreur : ' , e messageText].
    self flush
  ]
  windowAt: n [ ids keysAndValuesDo: [:w :k | k = n ifTrue: [^w]]. ^nil ]
  event: aMethod window: w arguments: a [
    w isNil ifTrue: [^nil].
    aMethod = 'bounds' ifTrue: [^w bounds: (Rect x: (a at: 1) y: (a at: 2) width: (a at: 3) height: (a at: 4))].
    aMethod = 'active' ifTrue: [^a first == true ifTrue: [desktop activate: w] ifFalse: [w active: false]].
    aMethod = 'close' ifTrue: [^desktop close: w].
    w == desktop active ifFalse: [desktop activate: w].
    aMethod = 'key' ifTrue: [^desktop handleKey: a first].
    aMethod = 'mouse' ifTrue: [^w handleMouse: (MouseEvent basicNew setButton: (a at: 1) action: (a at: 2) x: (a at: 3) y: (a at: 4) mods: (a at: 5))].
    aMethod = 'paste' ifTrue: [^w pasteText: a first].
    ^nil
  ]
  "un message posé hors d'un événement (minuterie…) part au prochain envoi"
  noteMessage: aString [ ]
  "fenêtres ouvertes et fermées, titres, rangées modifiées ; un accusé au moins"
  flush [
    | any |
    any := false.
    desktop windows do: [:w |
      (ids includesKey: w) ifFalse: [
        ids at: w put: (nextId := nextId + 1).
        channel notify: 'opened' arguments: {ids at: w. w title}]].
    ids keys do: [:w |
      (desktop windows includes: w) ifFalse: [| n |
        n := ids removeKey: w.
        sentCells removeKey: n ifAbsent: [nil].
        titles removeKey: n ifAbsent: [nil].
        channel notify: 'closed' arguments: {n}]].
    desktop windows do: [:w | | n |
      n := ids at: w.
      (titles at: n ifAbsent: [nil]) = w title ifFalse: [
        titles at: n put: w title.
        channel notify: 'title' arguments: {n. w title}].
      w renderDirty.
      (self sendRowsOf: w id: n) ifTrue: [any := true]].
    (desktop statusMessage notNil and: [desktop statusMessage notEmpty and: [desktop statusMessage ~= lastMessage]]) ifTrue: [
      lastMessage := desktop statusMessage.
      channel notify: 'message' arguments: {lastMessage}].
    any ifFalse: [channel notify: 'ack' arguments: {seq}]
  ]
  sendRowsOf: w id: n [
    | b cells old width rows |
    b := w buffer.
    b isNil ifTrue: [^false].
    cells := b cells.
    width := b width.
    old := sentCells at: n ifAbsent: [nil].
    (old notNil and: [old size ~= cells size]) ifTrue: [old := nil].
    rows := OrderedCollection new.
    0 to: b height - 1 do: [:y | | d same |
      d := y * width.
      same := old notNil.
      same ifTrue: [| i | i := 1. [same and: [i <= width]] whileTrue: [(cells at: d + i) = (old at: d + i) ifFalse: [same := false]. i := i + 1]].
      same ifFalse: [rows add: {y. cells copyFrom: d + 1 to: d + width}]].
    sentCells at: n put: cells copy.
    channel notify: 'rows' arguments: {n. width. b height. rows asArray. {b cursorX. b cursorY. b isCursorShown}. seq}.
    ^true
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Delay Desktop Dictionary Domain DomainSpec Error IdentityDictionary MouseEvent
  Object OrderedCollection Rect RpcChannel RpcVmTransport Screen Semaphore View Window"
