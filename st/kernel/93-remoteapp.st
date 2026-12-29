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
 Bureau offert (étape 2) : ce que l'application demande au bureau lui-même (invite de la barre du
 bas, confirmation, choix d'une touche, menu contextuel ou ouvert par l'application, dialogue des
 fichiers, zoom) est ouvert par l'hôte, et la réponse revient à l'enfant, qui exécute le bloc
 attendu (une promesse : l'enfant n'attend pas). Les dialogues d'une fenêtre (Window>>alert:,
 confirm:then:, ask:…) sont dessinés dans la fenêtre : ils passent déjà par les rangées. Les
 actions de l'application (libellés, menus, active, cochée, raccourcis) sont annoncées par l'enfant
 après chaque événement, si elles ont changé : l'hôte en fait les menus de la barre, la palette, le
 pied de page, l'aide et la keymap de l'application ; une action choisie part à l'enfant. Le
 presse-papiers de l'enfant est celui de l'hôte (copier : notification, coller : appel).
 Fichiers et autorité (étape 3) : la VM est un conteneur confiné (VmWorld>>confineFiles:) ; ses
 appels système de fichiers sont exécutés par l'hôte sous l'accès de l'application (FileAccess :
 Application class>>vatFiles, chemins accordés par la powerbox — les mêmes déclarations que pour un
 vat léger), les autres (réseau, programmes, conteneurs) sont refusés dans l'enfant. Un fichier
 choisi dans le dialogue des fichiers est accordé à l'application (grantPath:by:) et mémorisé pour sa
 classe. La sortie de l'enfant (Transcript, printNl) est gardée par l'application (output), pas
 écrite au terminal du bureau. Le protocole de l'application passe par le même canal que les
 fichiers (un canal par lien : le serveur des fichiers et le port de l'enfant le lui passent).
 Placement (étape 4) : Application placement: #vm (ou un DomainSpec container) ; launchIn: (lanceur,
 menus, Desktop>>launch:) et l'ouverture sur un document (openDocument:, TextEditor openIn:file:)
 lancent alors l'application dans sa VM, le document accordé à son accès. Les fenêtres modifiées
 le disent à l'hôte (quitter le bureau demande confirmation). Si la VM meurt, la fenêtre principale
 reste, « application arrêtée » avec la raison : r la relance (même document), une autre touche la
 ferme.
 Démarrage : la fenêtre de l'application est ouverte dans l'hôte dès le lancement (une VM prend un
 peu de temps à démarrer) ; ce qui lui est envoyé avant que l'enfant ait ouvert la sienne (touches
 tapées d'avance, bornes) est gardé et rejoué ensuite. L'enfant qui ne peut pas lancer
 l'application (inconnue, erreur, aucune fenêtre) répond failed : la fenêtre se ferme.

   app := RemoteApplication launch: #TextEditor in: aDesktop.
   app domain                         la VM de l'application (Domain)
   app isRemoteAlive

 Protocole (notifications sur le canal RPC, valeurs du Wire de base ; w = numéro de fenêtre donné
 par l'enfant) :
   hôte → enfant   start {classe. largeur. hauteur. document ou nil. décorer?. côté du défilement}
                   key {w. événement}   mouse {w. bouton. action. x. y. mods}   paste {w. texte}
                   bounds {w. x. y. largeur. hauteur}   active {w. booléen}   close {w}
                   action {0. nom}   answer {0. demande. valeur}  (valeur nil : annulée)
                   (chacun compté : l'accusé de l'enfant dit le dernier traité)
   enfant → hôte   hello {nom de l'application}
                   opened {w. titre}   closed {w}   title {w. titre}   message {texte}
                   dirty {w. booléen}  (modifications non enregistrées)
                   failed {texte}  (l'application n'a pas démarré)
                   rows {w. largeur. hauteur. rangées. curseur. accusé. décorations}
                     rangées = {{y. cellules}…} (cellules de Screen : point de code + attribut << 24),
                     curseur = {x. y. affiché}, décorations (IHM native, étape 9) : nil si elles
                     n'ont pas changé, sinon {{genre. {x. y. l. h}. {x. y. l. h}. données}…}
                     (Screen>>decorate:… ; vérifiées par l'hôte : PixelLook class>>isValid:in:)
                   ack {accusé}  (rien n'a changé)
                   ui {nom. menus. actions}  actions = {{nom. libellé. menu. raccourci affiché.
                     visible. active. cochable. cochée. séquences}…} (menu nil : cachée)
                   ask {demande. genre. description}  genre : prompt, menu, file
                   clip {texte}   zoom {}
                   appel paste → texte du presse-papiers de l'hôte
 Les rangées d'une taille qui n'est plus celle de la fenêtre (un redimensionnement en route) sont
 ignorées : l'enfant renvoie tout après les nouvelles bornes."

"--- hôte"
Window subclass: RemoteWindow [
  | remoteId remote rowsApplied dirty dead |
  RemoteWindow class >> id: n remote: anApp title: aString [ ^(self on: View new title: aString) setId: n remote: anApp ]
  setId: n remote: anApp [
    remoteId := n.
    remote := anApp.
    "fermer : l'enfant décide (sa garde, une confirmation…) et répond closed"
    self closeGuard: [:close | dead isNil ifTrue: [remote send: 'close' window: self with: #()] ifFalse: [close value]]
  ]
  isDirty [ ^dirty == true and: [dead isNil] ]
  dirty: aBoolean [ dirty := aBoolean ]
  "la VM est morte : la fenêtre le dit (raison), r relance l'application, une autre touche ferme"
  isDead [ ^dead notNil ]
  showDead: aReason [
    dead := aReason ifNil: ['arrêtée'].
    content := RemoteDeadView new reason: dead.
    content parent: self.
    self title: title , ' (arrêtée)'.
    bounds isNil ifFalse: [self layout].
    needsFull := true
  ]
  remoteId [ ^remoteId ]
  setRemoteId: n [ remoteId := n ]
  "rangées reçues au dernier envoi (tests, mise au point)"
  rowsApplied [ ^rowsApplied ]
  remote [ ^remote ]
  "géométrie et focus : décidés par l'hôte, transmis à l'enfant"
  bounds: aRect [
    bounds := aRect.
    self layout.
    dead isNil ifFalse: [^needsFull := true].
    remote send: 'bounds' window: self with: {aRect x. aRect y. aRect width. aRect height}
  ]
  active: aBoolean [
    active := aBoolean.
    dead isNil ifFalse: [^self].
    remote send: 'active' window: self with: {aBoolean}
  ]
  handleKey: ev [
    dead isNil ifFalse: [
      (Key code: ev) = $r value ifTrue: [remote relaunch] ifFalse: [desktop close: self].
      ^true].
    remote send: 'key' window: self with: {ev}.
    ^true
  ]
  handleMouse: m [
    dead isNil ifFalse: [^true].
    remote send: 'mouse' window: self with: {m button. m action. m x. m y. m mods}.
    ^true
  ]
  releaseCapture [ ]
  "le menu contextuel est celui de l'enfant (il l'ouvre au clic droit) : rien ici"
  menuEntries [ ^#() ]
  pasteText: aString [ remote send: 'paste' window: self with: {aString}. ^true ]
  "rien à dessiner ici : le tampon est celui que l'enfant envoie (à la taille de la fenêtre, blanc
   en attendant)"
  renderBuffer [ dead isNil ifTrue: [self ensureBuffer] ifFalse: [super renderBuffer] ]
  renderDirty [ dead isNil ifTrue: [self ensureBuffer] ifFalse: [super renderDirty] ]
  hasDamage [ ^dead notNil and: [super hasDamage] ]
  ensureBuffer [
    (bounds isNil or: [self hasBufferOfSize]) ifTrue: [^self].
    buffer := Screen width: (bounds width max: 1) height: (bounds height max: 1).
    (desktop notNil and: [desktop screen isDecorating]) ifTrue: [buffer collectDecorations].
    buffer hideCursor
  ]
  "décorations de l'enfant (nil : inchangées) ; une liste mal formée est ignorée en entier : elle
   vient d'une autre VM"
  applyDecorations: list [
    | decoded |
    (list isNil or: [dead notNil or: [buffer isNil or: [buffer isDecorating not]]]) ifTrue: [^false].
    decoded := PixelLook decode: list in: buffer bounds.
    decoded isNil ifTrue: [^false].
    buffer decorations: decoded.
    ^true
  ]
  "rangées de l'enfant : seulement si elles sont à la taille de la fenêtre"
  applyRows: rows width: w height: h cursor: c [
    | cells |
    (dead isNil and: [bounds notNil and: [bounds width = w and: [bounds height = h]]]) ifFalse: [^false].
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
  | domain channel remoteName byId sent acked waitingSince ackSem lock stopping uiSpec remoteActions remoteKeymap remoteMenuBar uiVersion remoteClass output document placeholder early interrupted |
  RemoteApplication class >> appName [ ^'Application dans une VM' ]
  "lance l'application de classe aClassOrName (la classe, ou son nom) dans une VM à elle,
   rattachée à aDesktop ; une application à instance unique déjà lancée revient au premier plan"
  RemoteApplication class >> launch: aClassOrName in: aDesktop [ ^self launch: aClassOrName in: aDesktop document: nil ]
  "et l'ouvre sur un document (chemin absolu, accordé à son accès)"
  RemoteApplication class >> launch: aClassOrName in: aDesktop document: aPath [
    | name c old |
    name := aClassOrName isString ifTrue: [aClassOrName asString] ifFalse: [aClassOrName name asString].
    c := Application allSubclasses detect: [:k | k name asString = name] ifNone: [nil].
    (c notNil and: [c isSingleInstance and: [aDesktop notNil]]) ifTrue: [
      old := aDesktop applicationOfClass: c.
      old isNil ifFalse: [old bringToFront. ^old]].
    ^self start: name in: aDesktop document: aPath
  ]
  "une nouvelle, sans regarder les autres : sa fenêtre est ouverte tout de suite, dans l'appelant
   (le compositeur, depuis un menu : comme une application de l'hôte qui ouvre la sienne dans
   launchIn: ; une touche tapée juste après la trouve), puis la VM démarre dans son processus"
  RemoteApplication class >> start: aName in: aDesktop document: aPath [
    | app |
    app := self new.
    app attachTo: aDesktop.
    app prepareRemote: aName document: aPath.
    (aDesktop notNil and: [aDesktop isRunning and: [aDesktop isCompositor and: [app isAsync]]])
      ifTrue: [app post: [app startRemote]]
      ifFalse: [app sync: [app startRemote]].
    ^app
  ]
  appName [ ^remoteName ifNil: [self class appName] ]
  domain [ ^domain ]
  channel [ ^channel ]
  windowAt: n [ ^byId at: n ifAbsent: [nil] ]
  isRemoteAlive [ ^channel notNil and: [channel isClosed not] ]
  "classe de l'application dans l'enfant (la même ici : l'enfant est une copie de l'hôte)"
  remoteClass [ ^remoteClass ]
  "ce que l'enfant a écrit sur sa sortie (les derniers caractères)"
  output [ ^output ifNil: [''] ]
  noteOutput: aString [
    | o |
    o := self output , aString.
    o size > 10000 ifTrue: [o := o copyFrom: o size - 9999 to: o size].
    output := o
  ]
  startRemote: aName [ ^self startRemote: aName document: nil ]
  startRemote: aName document: aPath [ self prepareRemote: aName document: aPath. ^self startRemote ]
  document [ ^document ]
  appClass [ ^remoteClass ifNil: [self class] ]
  prepareRemote: aName document: aPath [
    byId := Dictionary new.
    sent := 0. acked := 0.
    ackSem := Semaphore new.
    lock := Semaphore forMutualExclusion.
    remoteName := aName asString.
    remoteClass := Application allSubclasses detect: [:k | k name asString = remoteName] ifNone: [nil].
    early := OrderedCollection new.
    document := aPath.
    "le document donné par celui qui l'ouvre : mémorisé pour la classe, comme dans un vat léger"
    (aPath notNil and: [remoteClass notNil]) ifTrue: [remoteClass rememberPath: aPath].
    self openPlaceholder
  ]
  "la VM : créée, confinée, le serveur de l'application lancé dedans"
  startRemote [
    | a w port aPath |
    aPath := document.
    appAccess := remoteClass isNil ifTrue: [FileAccess new] ifFalse: [remoteClass newAppAccess].
    aPath isNil ifFalse: [appAccess addRoot: aPath writable: true].
    domain := Domain spawn: (DomainSpec container name: remoteName; yourself).
    w := domain world.
    "fichiers servis ici sous l'accès de l'application ; le canal des fichiers porte aussi le
     protocole de l'application (pair du serveur)"
    port := FileAccessPort on: appAccess.
    port outputTo: [:t | self noteOutput: t].
    w confineFiles: port.
    w fileServer peer: self.
    channel := w fileServer channel.
    w evaluate: 'RemoteAppServer serveParent. nil'.
    a := desktop isNil ifTrue: [Rect x: 0 y: 0 width: 80 height: 24] ifFalse: [desktop area].
    channel notify: 'start' arguments: {remoteName. a width. a height. aPath.
      desktop notNil and: [desktop screen isDecorating]. Theme current scrollSide}
  ]
  "la fenêtre, ouverte avant que la VM ait démarré : elle devient la première de l'enfant"
  openPlaceholder [
    desktop isNil ifTrue: [^self].
    placeholder := RemoteWindow id: nil remote: self title: (remoteClass isNil ifTrue: [remoteName] ifFalse: [remoteClass appName]).
    desktop syncUI: [desktop addWindow: placeholder].
    self adopt: placeholder
  ]
  isStarting [ ^placeholder notNil ]
  "--- vers l'enfant : notifications comptées (l'accusé de l'enfant dit le dernier traité) ; à la
   fenêtre qui attend l'enfant : gardées, rejouées quand il l'a ouverte"
  send: anEvent window: aWindow with: args [
    aWindow remoteId isNil ifTrue: [lock critical: [early add: {anEvent. args}]. ^nil].
    ^self send: anEvent id: aWindow remoteId with: args
  ]
  "événement qui ne vise pas une fenêtre (action, réponse) : numéro 0"
  sendEvent: anEvent with: args [ ^self send: anEvent id: 0 with: args ]
  "réglages changés sur l'hôte : le côté des barres de défilement passe à l'enfant (son thème est à
   lui), qui redessine ses fenêtres"
  uiSettingsChanged: aUiSettings [ ^self sendEvent: 'settings' with: {aUiSettings scrollSide} ]
  "fichiers déposés (accordés à la VM par le bureau) : à l'application de l'enfant"
  acceptFiles: paths [ ^self sendEvent: 'files' with: {paths asArray} ]
  send: anEvent id: n with: args [
    (channel isNil or: [channel isClosed]) ifTrue: [^nil].
    lock critical: [
      sent := sent + 1.
      waitingSince isNil ifTrue: [waitingSince := Delay clock]].
    [channel notify: anEvent arguments: {n} , args] on: Error do: [:e | nil].
    ^nil
  ]
  "tous les événements envoyés ont été traités par l'enfant et chaque fenêtre a reçu ses rangées
   (tests, mise au point) ; faux après ms"
  isIdle [ ^placeholder isNil and: [acked >= sent and: [byId allSatisfy: [:w | w rowsApplied notNil]]] ]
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
  "interrompre (Ctrl-C sur l'application qui ne répond pas) : un événement de l'enfant ne
   s'interrompt pas (un conteneur tourne sans tranches de temps, son lecteur attend la fin de
   l'événement) ; sa VM est arrêtée : fenêtre « Application arrêtée : interrompue », r la relance"
  interrupt [
    (domain isNil or: [stopping == true or: [domain isDead]]) ifTrue: [^self].
    interrupted := true.
    [domain stop] on: Error do: [:e | nil]
  ]
  "--- de l'enfant : traité par le processus de l'application"
  rpcNotification: aMethod arguments: args [ self post: [self remote: aMethod arguments: args] ]
  "coller dans l'enfant : le presse-papiers de l'hôte (dans le processus de la requête : le
   programme du presse-papiers peut prendre un peu de temps)"
  rpcRequest: aMethod arguments: args [
    aMethod = 'paste' ifTrue: [^TextView clipboard].
    ^nil
  ]
  rpcChannelClosed: aChannel [ stopping == true ifFalse: [self post: [self remoteDied]] ]
  remote: aMethod arguments: a [
    | w |
    aMethod = 'hello' ifTrue: [^remoteName := a first].
    aMethod = 'opened' ifTrue: [^self remoteOpened: (a at: 1) title: (a at: 2)].
    aMethod = 'rows' ifTrue: [
      "les rangées d'abord : l'accusé réveille qui attend (waitIdle:)"
      w := self windowAt: (a at: 1).
      w isNil ifFalse: [
        w applyRows: (a at: 4) width: (a at: 2) height: (a at: 3) cursor: (a at: 5).
        a size >= 7 ifTrue: [w applyDecorations: (a at: 7)]].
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
    aMethod = 'failed' ifTrue: [desktop isNil ifFalse: [desktop message: a first]. ^self quit].
    aMethod = 'dirty' ifTrue: [w := self windowAt: (a at: 1). ^w isNil ifFalse: [w dirty: (a at: 2) == true]].
    aMethod = 'ui' ifTrue: [^self remoteUi: a].
    aMethod = 'ask' ifTrue: [^self remoteAsk: (a at: 1) kind: (a at: 2) spec: (a at: 3)].
    aMethod = 'clip' ifTrue: [^TextView clipboard: a first].
    aMethod = 'zoom' ifTrue: [^desktop isNil ifFalse: [desktop toggleZoom]].
    ^nil
  ]
  "--- bureau offert : actions de l'application (annoncées par l'enfant)"
  actions [ ^remoteActions ifNil: [super actions] ]
  keymap [ ^remoteKeymap ifNil: [super keymap] ]
  menuBar [ ^remoteMenuBar ifNil: [#()] ]
  uiVersion [ ^uiVersion ifNil: [0] ]
  uiSpec [ ^uiSpec ]
  remoteUi: spec [
    | as k |
    uiSpec := spec.
    as := ActionSet new.
    k := Keymap new.
    (spec at: 3) do: [:a |
      as add: (self actionFrom: a).
      (a at: 9) do: [:q | [k bind: q to: (a at: 1) asSymbol] on: Error do: [:e | nil]]].
    remoteName := spec at: 1.
    remoteActions := as.
    remoteKeymap := k.
    remoteMenuBar := (spec at: 2) asArray.
    uiVersion := self uiVersion + 1.
    desktop isNil ifFalse: [desktop deferUI: [desktop invalidate]]
  ]
  "une action de l'hôte qui envoie son nom à l'enfant ; état tel que l'enfant l'a annoncé"
  actionFrom: a [
    | n act visible enabled checked |
    n := a at: 1.
    visible := a at: 5. enabled := a at: 6. checked := a at: 8.
    act := Action name: n asSymbol label: (a at: 2) do: [:app | app sendEvent: 'action' with: {n}].
    act category: ((a at: 3) isNil ifTrue: [#hidden] ifFalse: [a at: 3]).
    act shortcutText: (a at: 4).
    act visible: [:app | visible].
    act enabled: [:app | enabled].
    (a at: 7) == true ifTrue: [act checked: [:app | checked]].
    "10e champ (s'il y est) : l'action commence un groupe de son menu"
    act startsGroup: (a size >= 10 and: [(a at: 10) == true]).
    ^act
  ]
  "powerbox : un fichier choisi dans le dialogue des fichiers (ou donné par qui l'ouvre) est accordé
   à la VM, et mémorisé pour la classe de l'application ; il faut le prouver par une capacité #system"
  grantPath: aPath by: aCapability [
    self checkGrant: aCapability.
    appAccess isNil ifTrue: [^self].
    appAccess addRoot: aPath writable: true.
    remoteClass isNil ifFalse: [remoteClass rememberPath: aPath]
  ]
  "--- bureau offert : invite, menu, dialogue des fichiers ouverts par l'hôte ; la réponse revient
   à l'enfant (nil : annulée)"
  answer: id value: v [ self sendEvent: 'answer' with: {id. v} ]
  remoteAsk: id kind: k spec: s [
    desktop isNil ifTrue: [^self answer: id value: nil].
    k = 'prompt' ifTrue: [
      ^desktop openPrompt: (PromptBox fromRemoteSpec: s)
        then: [:v | self answer: id value: ((v isKindOf: Character) ifTrue: [String with: v] ifFalse: [v])]
        else: [self answer: id value: nil]].
    k = 'menu' ifTrue: [^desktop openMenu: (self menuEntries: (s at: 3) ask: id path: #()) atX: (s at: 1) y: (s at: 2)].
    k = 'file' ifTrue: [^desktop openFileDialog: ((FileDialog fromRemoteSpec: s) requester: self; yourself) then: [:p | self answer: id value: p]].
    ^self answer: id value: nil
  ]
  "entrées d'un menu de l'enfant : chacune renvoie son chemin (indices) dans le menu"
  menuEntries: spec ask: id path: path [
    | r |
    r := OrderedCollection new.
    spec doWithIndex: [:e :i | r add: (self menuEntry: e ask: id path: path , {i})].
    ^r asArray
  ]
  menuEntry: e ask: id path: p [
    (e at: 2) isArray ifTrue: [^(e at: 1) -> (self menuEntries: (e at: 2) ask: id path: p)].
    (e at: 2) = 'disabled' ifTrue: [^(e at: 1) -> #disabled].
    (e at: 2) = 'separator' ifTrue: [^'' -> #separator].
    ^(e at: 1) -> [self answer: id value: p]
  ]
  noteAck: n [
    lock critical: [
      acked := acked max: n.
      acked >= sent ifTrue: [waitingSince := nil]].
    ackSem signal
  ]
  remoteOpened: n title: aString [
    | w evs |
    placeholder isNil ifFalse: [
      "la première : la fenêtre déjà ouverte ; ses bornes, son focus, puis ce qu'elle a reçu"
      w := placeholder.
      placeholder := nil.
      w setRemoteId: n.
      w title: aString.
      byId at: n put: w.
      w bounds isNil ifFalse: [w bounds: w bounds].
      w isActive ifTrue: [w active: true].
      evs := lock critical: [| e | e := early. early := OrderedCollection new. e].
      evs do: [:e | (#('bounds' 'active') includes: e first) ifFalse: [self send: e first window: w with: e last]].
      desktop isNil ifFalse: [desktop deferUI: [desktop invalidate]].
      ^w].
    w := RemoteWindow id: n remote: self title: aString.
    byId at: n put: w.
    desktop isNil ifTrue: [^w].
    desktop syncUI: [desktop addWindow: w].
    self adopt: w.
    ^w
  ]
  "l'enfant est mort (ou le canal fermé) : ses fenêtres se ferment"
  "l'enfant est mort (ou le canal fermé) : la fenêtre principale le dit, les autres se ferment"
  remoteDied [
    | ws main reason |
    waitingSince := nil.
    ackSem signal.
    ws := (byId values asSortedCollection: [:x :y | x remoteId <= y remoteId]) asArray.
    placeholder isNil ifFalse: [ws := {placeholder} , ws. placeholder := nil].
    byId := Dictionary new.
    (desktop isNil or: [stopping == true]) ifTrue: [^self].
    reason := interrupted == true
      ifTrue: ['interrompue']
      ifFalse: [[domain stopReason] on: Error do: [:e | nil]].
    desktop message: self appName , ' arrêtée' , (reason isNil ifTrue: [''] ifFalse: [' : ' , reason displayString]).
    ws isEmpty ifTrue: [^self quit].
    main := ws first.
    (ws copyFrom: 2 to: ws size) do: [:w | desktop forceClose: w].
    main showDead: (reason isNil ifTrue: [nil] ifFalse: [reason displayString]).
    desktop deferUI: [desktop invalidate]
  ]
  isRemoteDead [ ^byId isEmpty and: [windows anySatisfy: [:w | w isDead]] ]
  "relance l'application arrêtée (même classe, même document) dans une VM neuve"
  relaunch [
    | new |
    "la nouvelle d'abord : quitter arrête le processus de celle-ci, qui exécute peut-être ceci"
    "la classe (remoteName devient le nom affiché de l'application)"
    new := self class start: (remoteClass isNil ifTrue: [remoteName] ifFalse: [remoteClass name asString]) in: desktop document: document.
    self quit.
    ^new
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
  "bureau offert : invites, menus, dialogues des fichiers et zoom sont ceux de l'hôte"
  openPrompt: aPromptBox then: aBlock else: aCancelBlock [
    ^server ask: (aPromptBox choices isNil ifTrue: [#prompt] ifFalse: [#choose]) kind: 'prompt' spec: aPromptBox remoteSpec then: aBlock else: aCancelBlock
  ]
  openMenu: entries atX: x y: y [ ^server ask: #menu kind: 'menu' spec: {x. y. server menuSpec: entries} then: entries asArray else: nil ]
  openFileDialog: aDialog then: aBlock [ ^server ask: #file kind: 'file' spec: aDialog remoteSpec then: aBlock else: nil ]
  toggleZoom [ ^server notifyHost: 'zoom' with: #() ]
  "une application placée dans sa VM tourne ici (pas de VM dans la VM)"
  hostsVms [ ^false ]
]

Object subclass: RemoteAppServer [
  | channel desktop app ids nextId sentCells titles seq lastMessage asks nextAsk lastUi dirties sentDecorations options |
  "dans l'enfant (appelé par l'hôte dans une évaluation) : le canal vers le parent"
  RemoteAppServer class >> serveParent [ ^self new connect ]
  "sur un canal donné (écran partagé : le canal publie depuis une réplique)"
  RemoteAppServer class >> on: aChannel [ ^self new setChannel: aChannel ]
  setChannel: aChannel [ self initState. channel := aChannel ]
  connect [
    | port |
    self initState.
    port := Primitive currentPort.
    "conteneur confiné : le canal de son port (un canal par lien) ; sinon un canal à soi"
    ((port isKindOf: RemotePort) and: [port channel notNil])
      ifTrue: [port peer: self. channel := port channel]
      ifFalse: [channel := RpcChannel on: RpcVmTransport toParent handler: self]
  ]
  initState [
    ids := IdentityDictionary new.
    nextId := 0.
    sentCells := Dictionary new.
    titles := Dictionary new.
    dirties := Dictionary new.
    seq := 0.
    asks := Dictionary new.
    nextAsk := 0
  ]
  desktop [ ^desktop ]
  application [ ^app ]
  rpcRequest: aMethod arguments: args [ ^nil ]
  rpcNotification: aMethod arguments: args [
    aMethod = 'start' ifTrue: [
      options := args size >= 6 ifTrue: [args copyFrom: 5 to: 6] ifFalse: [{false. #right}].
      ^self start: (args at: 1) width: (args at: 2) height: (args at: 3) document: (args size >= 4 ifTrue: [args at: 4] ifFalse: [nil])].
    desktop isNil ifTrue: [^nil].
    seq := seq + 1.
    [self event: aMethod window: (self windowAt: args first) arguments: (args copyFrom: 2 to: args size)]
      on: Error do: [:e | desktop message: 'Erreur : ' , e messageText. e return: nil].
    self flush
  ]
  start: aName width: w height: h document: aPath [
    | c |
    desktop := ChildDesktop on: (Screen width: w height: h).
    desktop server: self.
    "l'hôte a un écran natif : les fenêtres notent leurs décorations, envoyées avec les rangées"
    (options notNil and: [options first == true]) ifTrue: [
      desktop screen collectDecorations.
      sentDecorations := Dictionary new.
      (#(#left #right) includes: options last) ifTrue: [Theme current scrollSide: options last]].
    Desktop current: desktop.
    "la sortie de l'application va à sa VM (et de là à l'hôte), pas à une copie d'un flux de
     l'hôte restée dans l'environnement du processus copié"
    Process active environment removeKey: #transcript ifAbsent: [nil].
    SystemClipboard backend: (RemoteClipboard on: channel).
    c := Application allSubclasses detect: [:k | k name asString = aName asString] ifNone: [nil].
    c isNil ifTrue: [^channel notify: 'failed' arguments: {'application inconnue : ' , aName asString}].
    channel notify: 'hello' arguments: {c appName}.
    [app := c launchIn: desktop.
     (aPath notNil and: [app notNil]) ifTrue: [app openDocument: aPath]]
      on: Error do: [:e | ^channel notify: 'failed' arguments: {c appName , ' : ' , e messageText}].
    desktop windows isEmpty ifTrue: [^channel notify: 'failed' arguments: {c appName , ' : aucune fenêtre'}].
    self flush
  ]
  windowAt: n [ ids keysAndValuesDo: [:w :k | k = n ifTrue: [^w]]. ^nil ]
  event: aMethod window: w arguments: a [
    aMethod = 'action' ifTrue: [^self runAction: a first].
    aMethod = 'answer' ifTrue: [^self answer: (a at: 1) value: (a at: 2)].
    aMethod = 'settings' ifTrue: [^self applySettings: a].
    aMethod = 'files' ifTrue: [^((a notEmpty and: [a first isArray]) and: [app notNil]) ifTrue: [app acceptFiles: (a first select: [:p | p isString])]].
    w isNil ifTrue: [^nil].
    aMethod = 'bounds' ifTrue: [^w bounds: (Rect x: (a at: 1) y: (a at: 2) width: (a at: 3) height: (a at: 4))].
    aMethod = 'active' ifTrue: [^a first == true ifTrue: [desktop activate: w] ifFalse: [w active: false]].
    aMethod = 'close' ifTrue: [^desktop close: w].
    w == desktop active ifFalse: [desktop activate: w].
    aMethod = 'key' ifTrue: [^desktop handleKey: a first].
    aMethod = 'mouse' ifTrue: [^self mouse: (MouseEvent basicNew setButton: (a at: 1) action: (a at: 2) x: (a at: 3) y: (a at: 4) mods: (a at: 5)) window: w].
    aMethod = 'paste' ifTrue: [^w pasteText: a first].
    ^nil
  ]
  "réglages de l'hôte : {côté des barres de défilement} ; une valeur inconnue est ignorée"
  applySettings: a [
    (a notEmpty and: [#(#left #right) includes: a first]) ifFalse: [^nil].
    Theme current scrollSide: a first.
    desktop windows do: [:w | w invalidate].
    desktop relayout
  ]
  "clic droit : la vue le reçoit d'abord, puis le menu contextuel de la fenêtre (ouvert par l'hôte)"
  mouse: m window: w [
    w handleMouse: m.
    (m isPress and: [m isRight]) ifTrue: [
      w releaseCapture.
      desktop openMenu: w menuEntries atX: w bounds x + m x y: w bounds y + m y]
  ]
  runAction: aName [
    | a |
    app isNil ifTrue: [^nil].
    a := app actionNamed: aName asSymbol.
    ^a isNil ifFalse: [a runFor: app]
  ]
  "--- bureau offert : une demande à l'hôte ; sa réponse (answer) exécute le bloc"
  ask: aKind kind: k spec: spec then: aBlock else: aCancelBlock [
    | id |
    id := nextAsk := nextAsk + 1.
    "un seul menu ouvert à la fois : un menu refermé sans choix ne répond pas"
    aKind == #menu ifTrue: [asks keys asArray do: [:i | ((asks at: i) at: 1) == #menu ifTrue: [asks removeKey: i]]].
    asks at: id put: {aKind. aBlock. aCancelBlock}.
    channel notify: 'ask' arguments: {id. k. spec}.
    ^nil
  ]
  answer: id value: v [
    | a cancel |
    a := asks removeKey: id ifAbsent: [^nil].
    (a at: 1) == #menu ifTrue: [^v isNil ifFalse: [self runMenu: (a at: 2) path: v]].
    v isNil ifTrue: [
      cancel := a at: 3.
      ^cancel isNil ifFalse: [cancel numArgs = 0 ifTrue: [cancel value] ifFalse: [cancel value: nil]]].
    ^(a at: 2) value: (((a at: 1) == #choose and: [v isString and: [v notEmpty]]) ifTrue: [v first] ifFalse: [v])
  ]
  runMenu: entries path: path [
    | es e |
    es := entries.
    path do: [:i |
      (es isArray and: [i between: 1 and: es size]) ifFalse: [^nil].
      e := es at: i.
      es := e value].
    ^(e notNil and: [e value isKindOf: BlockClosure]) ifTrue: [e value value] ifFalse: [nil]
  ]
  menuSpec: entries [
    ^entries asArray collect: [:e |
      {e key displayString.
       e value isArray ifTrue: [self menuSpec: e value] ifFalse: [e value == #disabled ifTrue: ['disabled'] ifFalse: [e value == #separator ifTrue: ['separator'] ifFalse: ['run']]]}]
  ]
  notifyHost: aMethod with: args [ channel notify: aMethod arguments: args ]
  "actions de l'application, telles que l'hôte les montre"
  uiSpec [
    app isNil ifTrue: [^nil].
    ^{app appName.
      app menuBar asArray collect: [:m | m asString].
      app actions asArray collect: [:a | self specOf: a]}
  ]
  specOf: a [
    | test |
    test := [:b | [b value == true] on: Error do: [:e | false]].
    ^{a name asString.
      a label.
      a hidden ifTrue: [nil] ifFalse: [a menuName asString].
      a shortcutText.
      test value: [a isVisibleFor: app].
      test value: [a isEnabledFor: app].
      a isCheckable.
      test value: [a isCheckedFor: app].
      (app keymap sequencesFor: a name) asArray collect: [:q | q printString].
      a startsGroup}
  ]
  "un message posé hors d'un événement (minuterie…) part au prochain envoi"
  noteMessage: aString [ ]
  "tout renvoyer, comme au premier envoi (un hôte qui arrive dans un écran partagé) : fenêtres dans
   l'ordre de leur numéro, titres, actions, rangées entières"
  resend [
    desktop isNil ifTrue: [^nil].
    (ids keys asSortedCollection: [:a :b | (ids at: a) <= (ids at: b)]) do: [:w |
      channel notify: 'opened' arguments: {ids at: w. w title}].
    sentCells := Dictionary new.
    dirties := Dictionary new.
    lastUi := nil.
    lastMessage := nil.
    sentDecorations isNil ifFalse: [sentDecorations := Dictionary new].
    titles := Dictionary new.
    ids keysAndValuesDo: [:w :n | titles at: n put: w title].
    self flush
  ]
  "fenêtres ouvertes et fermées, titres, rangées modifiées ; un accusé au moins"
  flush [
    | any ui |
    any := false.
    ui := self uiSpec.
    (ui notNil and: [ui ~= lastUi]) ifTrue: [lastUi := ui. channel notify: 'ui' arguments: ui].
    desktop windows do: [:w |
      (ids includesKey: w) ifFalse: [
        ids at: w put: (nextId := nextId + 1).
        channel notify: 'opened' arguments: {ids at: w. w title}]].
    ids keys do: [:w |
      (desktop windows includes: w) ifFalse: [| n |
        n := ids removeKey: w.
        sentCells removeKey: n ifAbsent: [nil].
        titles removeKey: n ifAbsent: [nil].
        dirties removeKey: n ifAbsent: [nil].
        channel notify: 'closed' arguments: {n}]].
    desktop windows do: [:w | | n |
      n := ids at: w.
      (titles at: n ifAbsent: [nil]) = w title ifFalse: [
        titles at: n put: w title.
        channel notify: 'title' arguments: {n. w title}].
      (dirties at: n ifAbsent: [false]) = w isDirty ifFalse: [
        dirties at: n put: w isDirty.
        channel notify: 'dirty' arguments: {n. w isDirty}].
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
    channel notify: 'rows' arguments: {n. width. b height. rows asArray. {b cursorX. b cursorY. b isCursorShown}. seq. self decorationsOf: b id: n}.
    ^true
  ]
  "décorations du tampon pour l'hôte, nil si elles n'ont pas changé depuis le dernier envoi"
  decorationsOf: aScreen id: n [
    | list |
    (sentDecorations isNil or: [aScreen isDecorating not]) ifTrue: [^nil].
    list := PixelLook encode: aScreen decorations.
    (sentDecorations at: n ifAbsent: [nil]) = list ifTrue: [^nil].
    sentDecorations at: n put: list.
    ^list
  ]
]

"contenu d'une fenêtre dont la VM est morte"
View subclass: RemoteDeadView [
  | reason |
  reason: aString [ reason := aString ]
  drawOn: c [
    c fill: c bounds attr: 0.
    c text: 'Application arrêtée' x: 1 y: 1 attr: 0.
    c text: reason x: 1 y: 2 attr: 0.
    c text: 'r : relancer   autre touche : fermer' x: 1 y: 4 attr: 0
  ]
]

"presse-papiers de l'enfant : celui de l'hôte, par le canal (SystemClipboard backend:)"
Object subclass: RemoteClipboard [
  | channel |
  RemoteClipboard class >> on: aChannel [ ^self new setChannel: aChannel ]
  setChannel: aChannel [ channel := aChannel ]
  name [ ^'bureau de l''hôte' ]
  copyArgv [ ^#('hôte') ]
  copy: aString [ channel notify: 'clip' arguments: {aString}. ^self ]
  "(SystemClipboard attend la copie précédente avant de coller : déjà partie)"
  wait: ms [ ^true ]
  paste: ms [ ^[channel call: 'paste' arguments: #() timeoutMs: ms] on: Error do: [:e | nil] ]
]

"descriptions des invites et des dialogues des fichiers, pour les ouvrir dans l'hôte"
PromptBox extend [
  choices [ ^choices ]
  remoteSpec [ ^{label. input text. confirm. choices. input isMasked} ]
  setRemoteLabel: aString confirm: aBoolean choices: keys [ label := aString. confirm := aBoolean. choices := keys ]
]
PromptBox class extend [
  fromRemoteSpec: s [
    | p |
    p := self label: '' initial: ((s at: 2) ifNil: ['']).
    p setRemoteLabel: (s at: 1) asString confirm: (s at: 3) == true choices: (s at: 4).
    p input masked: (s at: 5) == true.
    ^p
  ]
]
FileDialog extend [
  remoteSpec [ ^{mode asString. title. dir. name text. filter. mustExist} ]
  "l'application à qui le chemin choisi est accordé"
  requester: anApplication [ requester := anApplication ]
]
FileDialog class extend [
  fromRemoteSpec: s [
    | d |
    d := self mode: (s at: 1) asSymbol title: (s at: 2) dir: (s at: 3) name: (s at: 4) filter: (s at: 5).
    d mustExist: (s at: 6) == true.
    ^d
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Action ActionSet Application Array BlockClosure Character Delay Desktop Dictionary Domain
  DomainSpec Error FileAccess FileAccessPort FileDialog IdentityDictionary Key Keymap MouseEvent Object
  OrderedCollection PixelLook Primitive Process PromptBox Rect RemotePort RpcChannel RpcVmTransport Screen
  Semaphore String SystemClipboard TextView Theme View Window"
