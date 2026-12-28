"Croquet, étape 7 : modèle et vue. Le modèle est un objet de la réplique d'une session (le même
 chez tous, nourri par le flot) ; chaque hôte en a sa propre vue, une application ordinaire de son
 bureau, qui lui envoie des entrées et suit ce qu'il publie. Contrairement à l'écran partagé
 (93-sharedscreen.st, où l'interface entière tourne dans la réplique), chacun garde sa fenêtre, son
 curseur, sa sélection, son défilement, et la réplique ne fait que le travail partagé.

 SharedModel (dans la réplique) : une entrée {#do. sélecteur. arguments. participant} appelle la
 méthode, seulement si le sélecteur est déclaré par inputs ; publish: envoie un événement aux vues
 de chaque hôte. SharedModelView (sur chaque hôte) : la session, et un processus qui remet les
 événements du modèle à la vue.

 Workspace collaboratif : SharedWorkspaceModel tient le texte, sa version, les dernières
 modifications et les résultats ; les évaluations se font dans la réplique (mêmes variables pour
 tous). SharedWorkspace est la vue : une frappe est appliquée tout de suite et part en
 modification sur la version connue (début, fin, texte) ; le modèle la transforme contre les
 modifications des autres faites depuis cette version, la vue fait de même pour les siennes encore
 en attente. Quand rien n'est en attente, la vue montre exactement le texte du modèle."

"--- dans la réplique"
Object subclass: SharedModel [
  | participant |
  "sélecteurs que les entrées peuvent appeler"
  SharedModel class >> inputs [ ^#() ]
  "le participant dont l'entrée est en cours (nil hors d'une entrée)"
  participant [ ^participant ]
  replicaInput: m [
    | sel args |
    ((m isKindOf: Array) and: [m size = 4 and: [m first = #do and: [(m at: 3) isKindOf: Array]]]) ifFalse: [^self].
    sel := self class inputs detect: [:s | s = (m at: 2)] ifNone: [nil].
    args := m at: 3.
    (sel isNil or: [sel numArgs ~= args size]) ifTrue: [^self].
    participant := m at: 4.
    [self perform: sel withArguments: args] ensure: [participant := nil]
  ]
  "un événement pour les vues (toutes les répliques le publient, chacune à son hôte)"
  publish: anEvent [ Replica publish: {#model. anEvent} ]
]

SharedModel subclass: SharedWorkspaceModel [
  | text version log outputs |
  SharedWorkspaceModel class >> inputs [ ^#(#edit:from:to:text: #evaluate:print:at:base: #refresh) ]
  "modifications gardées pour transformer celles qui arrivent en retard"
  SharedWorkspaceModel class >> logSize [ ^500 ]
  text [ ^text ifNil: [text := ''] ]
  version [ ^version ifNil: [version := 0] ]
  log [ ^log ifNil: [log := OrderedCollection new] ]
  outputs [ ^outputs ifNil: [outputs := OrderedCollection new] ]
  "l'état entier, pour la vue qui le demande (à son arrivée)"
  refresh [ self publish: {#state. self version. self text. self outputs asArray. participant} ]
  "remplace de from à to (positions 0…taille, sur la version base) par aString"
  edit: base from: from to: to text: aString [
    | r |
    r := self rebase: from to: to from: base.
    (r isNil or: [(aString isKindOf: String) not]) ifTrue: [^self].
    self apply: (r at: 1) to: (r at: 2) text: aString by: participant
  ]
  "évalue aString pour tous ; Print it : le résultat inséré à la position pos (version base)"
  evaluate: aString print: aBoolean at: pos base: base [
    | res out r |
    (aString isKindOf: String) ifFalse: [^self].
    res := ToolEval evaluate: aString for: nil tee: false.
    out := (res at: 1) ifTrue: [ToolEval print: (res at: 2) max: 2000] ifFalse: ['Erreur : ' , (res at: 2) printString].
    self outputs addLast: {participant. aString. out}.
    self outputs size > 100 ifTrue: [self outputs removeFirst].
    self publish: {#output. participant. aString. out}.
    (aBoolean == true and: [res at: 1]) ifFalse: [^self].
    r := self rebase: pos to: pos from: base.
    r isNil ifTrue: [^self].
    self apply: (r at: 1) to: (r at: 1) text: ' ' , out by: 0
  ]
  "positions d'une modification faite sur la version base, ramenées sur le texte actuel : décalées
   par les modifications des autres faites depuis (celles du même participant étaient déjà dans
   son texte) ; nil si l'entrée n'a pas de sens"
  rebase: from to: to from: base [
    | f t |
    ((base isKindOf: Integer) and: [(from isKindOf: Integer) and: [(to isKindOf: Integer)]]) ifFalse: [^nil].
    (base between: 0 and: self version) ifFalse: [^nil].
    (base < (self version - self log size)) ifTrue: [^nil].
    f := from. t := to.
    self log do: [:e |
      ((e at: 1) > base and: [(e at: 5) ~= participant]) ifTrue: [
        f := SharedWorkspaceModel map: f through: e start: true.
        t := SharedWorkspaceModel map: t through: e start: false]].
    f := (f max: 0) min: self text size.
    t := (t max: f) min: self text size.
    ^{f. t}
  ]
  apply: from to: to text: aString by: p [
    text := (self text copyFrom: 1 to: from) , aString , (self text copyFrom: to + 1 to: self text size).
    version := self version + 1.
    self log addLast: {version. from. to. aString. p}.
    self log size > self class logSize ifTrue: [self log removeFirst].
    self publish: {#edit. version. from. to. aString. p}
  ]
  "une position à travers une modification e = {version. début. fin. texte. auteur} faite avant :
   avant elle, inchangée ; après, décalée ; dedans, ramenée à son début. Au même point qu'une
   insertion déjà faite, une insertion nouvelle va après (début et fin)"
  SharedWorkspaceModel class >> map: p through: e start: isStart [
    | f t n |
    f := e at: 2. t := e at: 3. n := (e at: 4) size.
    p < f ifTrue: [^p].
    (p = f and: [t > f]) ifTrue: [^p].
    p >= t ifTrue: [^p - (t - f) + n].
    ^isStart ifTrue: [f] ifFalse: [f + n]
  ]
]

"--- sur chaque hôte"
Object subclass: SharedModelView [
  | session room address modelName onEvent reader |
  "rejoint (ou crée) la salle aRoom du réflecteur anAddress ; le premier y crée le modèle de classe
   aName ; aBlock reçoit chaque événement du modèle (dans le processus du lecteur) et #(#failed)
   si l'arrivée échoue. L'état n'est pas demandé : à la vue de le faire (do: #refresh with: #())"
  "nom d'une salle à montrer : sans son secret ('salle#secret')"
  SharedModelView class >> labelOf: aRoom [
    | i |
    i := aRoom indexOf: $#.
    ^i = 0 ifTrue: [aRoom] ifFalse: [(aRoom copyFrom: 1 to: i - 1) , ' (chiffrée)']
  ]
  SharedModelView class >> join: aRoom at: anAddress model: aName onEvent: aBlock [
    ^self new setRoom: aRoom address: anAddress model: aName onEvent: aBlock
  ]
  setRoom: aRoom address: anAddress model: aName onEvent: aBlock [
    room := aRoom. address := anAddress. modelName := aName asString. onEvent := aBlock.
    reader := [self run] newProcess.
    reader name: 'modèle partagé : ' , (SharedModelView labelOf: room).
    reader resume
  ]
  session [ ^session ]
  "numéro de ce participant (0 avant l'arrivée)"
  me [ ^(session isNil or: [session client isNil]) ifTrue: [0] ifFalse: [session client id] ]
  isReady [ ^session notNil and: [session state = #ready] ]
  run [
    | o |
    "réflecteur injoignable, session gardée illisible… : la vue l'apprend (#failed)"
    session := [ReplicatedSession join: room at: address] on: Error do: [:e | ^onEvent value: #(#failed)].
    session client members size = 1
      ifTrue: [session model: modelName]
      ifFalse: [(session waitReadyMs: 600000) ifFalse: [^onEvent value: #(#failed)]].
    onEvent value: #(#joined).
    [session state ~= #closed] whileTrue: [
      o := session nextOutputTimeoutMs: 200.
      ((o isKindOf: Array) and: [o size = 2 and: [o first = #model]]) ifTrue: [onEvent value: (o at: 2)]]
  ]
  "une entrée pour le modèle"
  do: aSelector with: args [
    session isNil ifTrue: [^nil].
    session submit: {#do. aSelector. args. self me}
  ]
  close [
    | r |
    r := reader.
    reader := nil.
    (r notNil and: [r ~~ Processor activeProcess]) ifTrue: [r terminate].
    session isNil ifFalse: [session close]
  ]
]

"texte d'une vue partagée : en plus, les curseurs et sélections des autres participants (présence,
 #148) : {ligne. colonne. sélection ou nil. couleur 1-6} ; au terminal, des cellules colorées ; à
 l'écran natif, en plus un filet de la couleur (calque #peercaret)"
TextView subclass: SharedTextView [
  peerMarks [ ^(self propertyAt: #peerMarks) ifNil: [#()] ]
  peerMarks: anArray [ self propertyAt: #peerMarks put: anArray. self invalidate ]
  drawTextOn: c [
    super drawTextOn: c.
    (self propertyAt: #peerMarks) isNil ifFalse: [self drawPeerMarksOn: c]
  ]
  drawPeerMarksOn: c [
    self peerMarks do: [:m | | r k line x ch |
      (m at: 3) isNil ifFalse: [self drawPeerSelection: (m at: 3) on: c attr: (Attr fg: 0 bg: (m at: 4))].
      r := m at: 1.
      (r between: top and: (top + c height - 1 min: self lineCount - 1)) ifTrue: [
        line := self lineAt: r.
        k := (m at: 2) min: line size.
        x := (Utf8 widthOf: line upTo: k) - left.
        ch := k < line size ifTrue: [line copyFrom: k + 1 to: (self rightOf: k in: line)] ifFalse: [' '].
        (x between: 0 and: c width - 1) ifTrue: [
          c text: ch x: x y: r - top attr: (Attr fg: 0 bg: (m at: 4)).
          c isDecorating ifTrue: [
            c decorate: #peercaret rect: (Rect x: x y: r - top width: 1 height: 1) data: {SessionPresence colors at: (m at: 4)}]]]]
  ]
  "sélection {ligne. colonne. ligne. colonne} (octets) dans la couleur donnée"
  drawPeerSelection: sel on: c attr: anAttr [
    | r line s1 s2 a b |
    0 to: c height - 1 do: [:y |
      r := top + y.
      (r < self lineCount and: [r >= (sel at: 1) and: [r <= (sel at: 3)]]) ifTrue: [
        line := self lineAt: r.
        s1 := r = (sel at: 1) ifTrue: [Utf8 widthOf: line upTo: ((sel at: 2) min: line size)] ifFalse: [0].
        s2 := r = (sel at: 3) ifTrue: [Utf8 widthOf: line upTo: ((sel at: 4) min: line size)] ifFalse: [(Utf8 columnsOf: line) + 1].
        a := s1 - left max: 0. b := (s2 - left) min: c width.
        b > a ifTrue: [
          c text: (line copyFrom: ((Utf8 byteIndexOf: line column: left + a) min: line size) + 1 to: ((Utf8 byteIndexOf: line column: left + b) min: line size))
            x: a y: y width: b - a attr: anAttr]]]
  ]
]

Application subclass: SharedWorkspace [
  | link room window editor output confirmed known pending synced presenceTimer |
  SharedWorkspace class >> appName [ ^'Workspace partagé' ]
  SharedWorkspace class >> appDescription [ ^'un Workspace à plusieurs : même texte, mêmes évaluations, mêmes variables' ]
  SharedWorkspace class >> appCategory [ ^'Développement' ]
  SharedWorkspace class >> defineActions: a [
    super defineActions: a.
    (a name: #doIt label: 'Faire' do: [:w | w evaluate: false]) category: 'Évaluer'.
    (a name: #printIt label: 'Afficher' do: [:w | w evaluate: true]) category: 'Évaluer'
  ]
  SharedWorkspace class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'Ctrl-D' to: #doIt.
    k bind: 'Ctrl-P' to: #printIt
  ]
  "rejoint (ou crée) la salle aRoom du réflecteur anAddress"
  SharedWorkspace class >> join: aRoom at: anAddress in: aDesktop [
    ^self runNew: [:app | app openIn: aDesktop room: aRoom address: anAddress] in: aDesktop
  ]
  openIn: aDesktop room: aRoom address: anAddress [
    | split |
    self attachTo: aDesktop.
    room := SharedModelView labelOf: aRoom.
    pending := OrderedCollection new.
    synced := ''.
    editor := SharedTextView new.
    editor highlight: true.
    editor readOnly: true.
    editor onChange: [:v | self localChange].
    output := TextView new.
    output readOnly: true.
    split := SplitView vertical: (Array with: editor with: output).
    split weights: #(3 1).
    window := self open: split title: 'Workspace partagé : ' , room , ' (arrivée…)'.
    window onClose: [:w | self leave].
    window focusView: editor.
    link := SharedModelView join: aRoom at: anAddress model: #SharedWorkspaceModel onEvent: [:e | self post: [self modelEvent: e]].
    ^self
  ]
  link [ ^link ]
  "la session répliquée (moniteur de session), nil avant l'arrivée"
  sharedSession [ ^link isNil ifTrue: [nil] ifFalse: [link session] ]
  window [ ^window ]
  editor [ ^editor ]
  output [ ^output ]
  "le texte du modèle est arrivé"
  isReady [ ^known notNil ]
  "version du modèle connue, modifications de cet hôte pas encore revenues"
  knownVersion [ ^known ]
  pending [ ^pending ]
  "--- vers le modèle"
  localChange [
    | new p s from to ins |
    known isNil ifTrue: [^self].
    new := editor text.
    new = synced ifTrue: [^self].
    p := 0.
    [p < new size and: [p < synced size and: [(new at: p + 1) = (synced at: p + 1)]]] whileTrue: [p := p + 1].
    s := 0.
    [s < (new size - p) and: [s < (synced size - p) and: [(new at: new size - s) = (synced at: synced size - s)]]] whileTrue: [s := s + 1].
    from := p.
    to := synced size - s.
    ins := new copyFrom: p + 1 to: new size - s.
    synced := new.
    pending addLast: {0. from. to. ins. link me}.
    link do: #edit:from:to:text: with: {known. from. to. ins}
  ]
  "Do it, Print it : la sélection, ou la ligne ; le résultat va après"
  evaluate: print [
    | src pos |
    known isNil ifTrue: [^self].
    editor hasSelection
      ifTrue: [| r | r := editor selectionRange. src := editor selectedText. pos := self offsetOf: (r at: 3) col: (r at: 4)]
      ifFalse: [src := editor currentLine. pos := self offsetOf: editor row col: editor currentLine size].
    src isEmpty ifTrue: [^self].
    link do: #evaluate:print:at:base: with: {src. print. pos. known}
  ]
  "--- depuis le modèle (processus de l'application)"
  modelEvent: e [
    (e isKindOf: Array) ifFalse: [^self].
    e = #(#failed) ifTrue: [^window title: 'Workspace partagé : ' , room , ' (échec)'].
    "arrivé : l'état est demandé par le flot (il arrive au même point que les modifications)"
    e = #(#joined) ifTrue: [self startPresence. ^link do: #refresh with: #()].
    (e first = #state and: [e size = 5]) ifTrue: [^self state: e].
    known isNil ifTrue: [^self].
    (e first = #edit and: [e size = 6]) ifTrue: [^self edited: e].
    (e first = #output and: [e size = 4]) ifTrue: [^self show: e]
  ]
  state: e [
    (e at: 5) = link me ifFalse: [^self].
    known := e at: 2.
    confirmed := e at: 3.
    pending := OrderedCollection new.
    output text: ''.
    (e at: 4) do: [:o | self show: {#output} , o].
    self display: confirmed caret: 0.
    editor readOnly: false.
    self showPresence
  ]
  "--- présence (#148) : curseur et sélection publiés à part (jamais dans le modèle), ceux des autres
   montrés en couleur ; les présents dans le titre"
  startPresence [
    | s |
    s := self sharedSession.
    s isNil ifTrue: [^self].
    s onPresence: [:p | self postQuiet: [self showPresence]].
    presenceTimer isNil ifTrue: [presenceTimer := desktop every: 300 do: [self postQuiet: [self publishPresence. self refreshTitle]]].
    window onClose: [:w | presenceTimer isNil ifFalse: [presenceTimer cancel]. self leave]
  ]
  "la présence de ce participant (envoyée seulement si elle a changé)"
  publishPresence [
    | s r |
    s := self sharedSession.
    (s isNil or: [known isNil]) ifTrue: [^self].
    r := editor hasSelection ifTrue: [editor selectionRange] ifFalse: [nil].
    s publishPresence: (SessionPresence app: 'workspace' row: editor row col: editor col selection: r path: nil)
  ]
  "les présents : ce participant d'abord"
  presentText [
    | s w |
    s := self sharedSession.
    s isNil ifTrue: [^''].
    w := WriteStream on: String new.
    w nextPutAll: 'présents : '; print: link me; nextPutAll: ' (moi)'.
    (s participants reject: [:p | p = link me]) do: [:p |
      w nextPutAll: ', '; print: p; nextPutAll: ' '; nextPutAll: (SessionPresence colorOf: p)].
    ^w contents
  ]
  showPresence [
    | s marks |
    s := self sharedSession.
    s isNil ifTrue: [^self].
    marks := OrderedCollection new.
    s presence keysAndValuesDo: [:p :v |
      v app = 'workspace' ifTrue: [marks add: {v row. v col. v selection. SessionPresence colorIndexOf: p}]].
    editor peerMarks: marks asArray.
    self refreshTitle.
    desktop invalidate
  ]
  "titre avec les présents (arrivées et départs : relu avec la présence)"
  refreshTitle [
    | t |
    known isNil ifTrue: [^self].
    t := 'Workspace partagé : ' , room , ' — ' , self presentText.
    window title = t ifFalse: [window title: t. desktop invalidate]
  ]
  presenceTimer [ ^presenceTimer ]
  edited: e [
    | caret mine |
    (e at: 2) <= known ifTrue: [^self].
    known := e at: 2.
    confirmed := (confirmed copyFrom: 1 to: (e at: 3)) , (e at: 5) , (confirmed copyFrom: (e at: 4) + 1 to: confirmed size).
    mine := (e at: 6) = link me and: [pending notEmpty].
    caret := self offsetOf: editor row col: editor col.
    mine
      ifTrue: [pending removeFirst]
      ifFalse: [
        caret := SharedWorkspaceModel map: caret through: e start: false.
        pending := pending collect: [:op | {0.
          SharedWorkspaceModel map: (op at: 2) through: e start: true.
          SharedWorkspaceModel map: (op at: 3) through: e start: false.
          op at: 4. op at: 5}]].
    self display: (pending inject: confirmed into: [:t :op |
        (t copyFrom: 1 to: ((op at: 2) min: t size)) , (op at: 4) , (t copyFrom: ((op at: 3) min: t size) + 1 to: t size)])
      caret: caret
  ]
  show: e [
    output appendLine: '[' , (e at: 2) printString , '] ' , (e at: 3) , ' → ' , (e at: 4).
    output keepLast: 500
  ]
  "le texte affiché (curseur gardé à la position donnée) ; rien n'en repart"
  display: aString caret: offset [
    | rc |
    synced := aString.
    editor text = aString ifTrue: [^self].
    editor text: aString.
    rc := self rowColOf: offset.
    editor row: (rc at: 1) col: (rc at: 2)
  ]
  offsetOf: r col: c [
    | n |
    n := 0.
    0 to: r - 1 do: [:i | n := n + (editor lineAt: i) size + 1].
    ^n + c
  ]
  rowColOf: offset [
    | n |
    n := offset.
    0 to: editor lineCount - 1 do: [:i | | len |
      len := (editor lineAt: i) size.
      n <= len ifTrue: [^{i. n}].
      n := n - len - 1].
    ^{editor lineCount - 1. (editor lineAt: editor lineCount - 1) size}
  ]
  leave [ link isNil ifFalse: [link close. link := nil] ]
  stopProcess [
    self leave.
    super stopProcess
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Attr Error Integer Object OrderedCollection Processor Rect Replica ReplicatedSession SplitView
  SessionPresence String TextView ToolEval Utf8 WriteStream"
