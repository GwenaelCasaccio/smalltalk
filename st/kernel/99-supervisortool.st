"Outils réseau 1 (épique #149, #141) : l'application « Superviseurs », le cœur de l'observer
 d'Erlang. Arbre des superviseurs de la VM (d'après le tas, NetWatch supervisors) et de leurs
 enfants ; un enfant qui est lui-même un superviseur porte ses enfants. Pour le nœud choisi :
 stratégie, intensité, état, cause de la mort et derniers événements datés (superviseur) ; VM,
 mode de relance, vivant ou non, relances (enfant).
 Actions : r relancer l'enfant, t le terminer, n nouvel enfant, s stopper le superviseur, i
 inspecter la VM de l'enfant, l relire, ? aide. L'arbre suit les notifications de NetWatch
 (relances, morts) : relu dans le processus de l'application.
 Les superviseurs d'un pair (service offert) restent à l'outil des pairs (#144) : ils ne se lisent
 que par des envois lointains."

"un nœud de l'arbre : un superviseur, ou un enfant (son superviseur, sa description)"
Object subclass: SupervisorItem [
  | supervisor child |
  SupervisorItem class >> supervisor: aSupervisor [ ^self new setSupervisor: aSupervisor child: nil ]
  SupervisorItem class >> supervisor: aSupervisor child: aChild [ ^self new setSupervisor: aSupervisor child: aChild ]
  setSupervisor: s child: c [ supervisor := s. child := c ]
  supervisor [ ^supervisor ]
  child [ ^child ]
  isChild [ ^child notNil ]
  "superviseur porté par un enfant (arbre imbriqué), sinon nil"
  nested [ ^(child notNil and: [child vm isKindOf: Supervisor]) ifTrue: [child vm] ifFalse: [nil] ]
  "clé d'état de l'arbre : les éléments sont recréés à chaque relecture"
  key [ ^child isNil ifTrue: [IdentityKey on: supervisor] ifFalse: [{IdentityKey on: supervisor. child id}] ]
  children [
    | s |
    s := child isNil ifTrue: [supervisor] ifFalse: [self nested].
    s isNil ifTrue: [^#()].
    ^s childSpecs collect: [:c | SupervisorItem supervisor: s child: c]
  ]
  isAlive [ ^child isNil ifTrue: [supervisor state == #running] ifFalse: [child vm notNil] ]
  label [
    | w |
    w := WriteStream on: String new.
    child isNil
      ifTrue: [self printSupervisor: supervisor on: w]
      ifFalse: [
        w print: child id; nextPutAll: '  '; nextPutAll: child restart; nextPutAll: '  '.
        w nextPutAll: (child vm notNil ifTrue: ['vivant'] ifFalse: ['mort']).
        child starts > 1 ifTrue: [w nextPutAll: '  relancé '; print: child starts - 1; nextPutAll: ' fois'].
        self nested isNil ifFalse: [w nextPutAll: '  · '. self printSupervisor: self nested on: w]].
    ^w contents
  ]
  printSupervisor: s on: w [
    w nextPutAll: 'superviseur '; nextPutAll: s strategy; nextPutAll: '  '; nextPutAll: (SupervisorItem stateName: s state).
    w nextPutAll: '  '; print: s childSpecs size; nextPutAll: ' enfant(s)'
  ]
  SupervisorItem class >> stateName: aSymbol [
    aSymbol == #running ifTrue: [^'en marche'].
    aSymbol == #stopped ifTrue: [^'arrêté'].
    ^'pas lancé'
  ]
  "texte du volet de détail"
  report [
    | w s |
    w := WriteStream on: String new.
    child isNil ifFalse: [
      w nextPutAll: 'Enfant '; print: child id; nl.
      w nextPutAll: 'Relance : '; nextPutAll: child restart; nextPutAll: (SupervisorItem restartHelp: child restart); nl.
      w nextPutAll: 'État : '; nextPutAll: (child vm notNil ifTrue: ['vivant'] ifFalse: ['mort']); nl.
      w nextPutAll: 'Lancé '; print: child starts; nextPutAll: ' fois'.
      child lastReason isNil ifFalse: [w nextPutAll: ' · dernière fin : '; nextPutAll: child lastReason displayString].
      w nl.
      child vm isNil ifFalse: [w nextPutAll: 'VM : '; nextPutAll: (SupervisorItem describe: child vm); nl].
      w nl.
      self nested isNil ifTrue: [^w contents]].
    s := child isNil ifTrue: [supervisor] ifFalse: [self nested].
    w nextPutAll: 'Superviseur ('; nextPutAll: s strategy; nextPutAll: ')'; nl.
    w nextPutAll: 'Intensité : au plus '; print: s maxRestarts; nextPutAll: ' relance(s) en '; print: s periodMs; nextPutAll: ' ms'; nl.
    w nextPutAll: 'État : '; nextPutAll: (SupervisorItem stateName: s state).
    s deathReason isNil ifFalse: [w nextPutAll: ' · cause : '; nextPutAll: s deathReason displayString].
    w nl.
    w nextPutAll: 'Relances comptées : '; print: s restartCount; nl.
    w nextPutAll: 'Enfants : '; print: s childSpecs size; nl.
    w nl; nextPutAll: 'Derniers événements'; nl.
    s history isEmpty ifTrue: [w nextPutAll: '  (aucun)'; nl].
    s history reverseDo: [:h |
      w nextPutAll: '  il y a '; nextPutAll: (SupervisorItem ago: Delay millisecondClock - (h at: 1)); nextPutAll: '  '.
      w print: (h at: 2); nextPutAll: '  '; nextPutAll: (SupervisorItem actionName: (h at: 4)).
      w nextPutAll: '  ('; nextPutAll: (h at: 3) displayString; nextPut: $); nl].
    ^w contents
  ]
  SupervisorItem class >> restartHelp: aSymbol [
    aSymbol == #permanent ifTrue: [^' (relancé à chaque fin)'].
    aSymbol == #transient ifTrue: [^' (relancé sauf fin normale)'].
    ^' (jamais relancé)'
  ]
  SupervisorItem class >> actionName: aSymbol [
    aSymbol == #restarted ifTrue: [^'relancé'].
    aSymbol == #notRestarted ifTrue: [^'non relancé'].
    aSymbol == #stopped ifTrue: [^'terminé'].
    aSymbol == #started ifTrue: [^'ajouté'].
    aSymbol == #shutdown ifTrue: [^'intensité dépassée'].
    ^aSymbol displayString
  ]
  SupervisorItem class >> ago: ms [
    ms < 1000 ifTrue: [^ms printString , ' ms'].
    ms < 120000 ifTrue: [^(ms quo: 1000) printString , ' s'].
    ^(ms quo: 60000) printString , ' min'
  ]
  "une VM d'enfant sans lui envoyer de message lointain"
  SupervisorItem class >> describe: aVm [
    (FarRef isFarRef: aVm) ifTrue: [^'VM d''un pair (référence lointaine)'].
    ^aVm printString
  ]
]

Application subclass: SupervisorTool [
  | window tree info status |
  SupervisorTool class >> appName [ ^'Superviseurs' ]
  SupervisorTool class >> appDescription [ ^'arbres de supervision : enfants, relances, intensité ; relancer, terminer, ajouter' ]
  SupervisorTool class >> appCategory [ ^'Conteneurs' ]
  SupervisorTool class >> isSingleInstance [ ^true ]
  SupervisorTool class >> defineActions: a [
    | act onTree |
    super defineActions: a.
    onTree := [:t | t window focusView == t tree].
    act := [:n :l :blk | ((a name: n label: l do: blk) category: 'Superviseur'; yourself) enabled: onTree; yourself].
    act value: #restartChild value: 'Relancer l''enfant' value: [:t | t restartChild].
    act value: #terminateChild value: 'Terminer l''enfant' value: [:t | t terminateChild].
    act value: #addChild value: 'Nouvel enfant…' value: [:t | t addChild].
    act value: #stopSupervisor value: 'Stopper le superviseur…' value: [:t | t stopSupervisor].
    act value: #inspectVm value: 'Inspecter la VM de l''enfant' value: [:t | t inspectVm].
    act value: #refresh value: 'Lire de nouveau' value: [:t | t refresh].
    act value: #help value: 'Aide' value: [:t | t help]
  ]
  SupervisorTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('r' #restartChild) #('t' #terminateChild) #('n' #addChild) #('s' #stopSupervisor) #('i' #inspectVm) #('l' #refresh) #('?' #help))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  "les superviseurs de la VM qui ne sont l'enfant d'aucun autre"
  SupervisorTool class >> roots [
    | all nested |
    all := NetWatch supervisors.
    nested := IdentitySet new.
    all do: [:s | s childSpecs do: [:c | (c vm isKindOf: Supervisor) ifTrue: [nested add: c vm]]].
    ^(all reject: [:s | nested includes: s]) collect: [:s | SupervisorItem supervisor: s]
  ]
  SupervisorTool class >> openIn: aDesktop [ ^self launchIn: aDesktop ]
  start [ self openIn: desktop ]
  openIn: aDesktop [
    self attachTo: aDesktop.
    tree := Tree roots: #() children: [:x | x children].
    tree labelBlock: [:x | x label].
    tree keyBlock: [:x | x key].
    tree attrBlock: [:x | x isAlive ifTrue: [nil] ifFalse: [tree theme error]].
    tree on: #highlighted do: [:m | self showItem].
    info := TextView new.
    info readOnly: true.
    status := NodeToolStatus new tool: self.
    window := self
      open: ((SplitView vertical: {(SplitView horizontal: {tree. info}) weights: #(3 2); yourself. status}) weights: #(1 -1); yourself)
      title: 'Superviseurs'.
    window menuBlock: [self contextMenuEntries].
    window onClose: [:w | NetWatch unsubscribe: self].
    window focusView: tree.
    NetWatch subscribe: self.
    self refresh.
    tree expandToDepth: 1.
    self showItem.
    ^self
  ]
  window [ ^window ]
  tree [ ^tree ]
  info [ ^info ]
  item [ ^tree selectedNode ]
  activated [ super activated. tree isNil ifFalse: [self refresh] ]
  "notification (processus du changement) : relue dans le processus de l'application"
  netEvent: e [
    (#(#childRestarted #childDied #supervisorDied) includes: e kind) ifTrue: [self post: [self refresh]]
  ]
  refresh [
    tree roots: SupervisorTool roots.
    self showItem
  ]
  showItem [
    | x |
    x := self item.
    info text: (x isNil
      ifTrue: ['Aucun superviseur dans cette VM : en créer un (Supervisor strategy: … maxRestarts: … inMs: …) dans un Workspace']
      ifFalse: [x report]).
    tree invalidate.
    desktop invalidate
  ]
  statusText [
    ^tree roots size printString , ' superviseur(s) · r relancer · t terminer · n nouvel enfant · s stopper · i inspecter · l relire · ? aide'
  ]
  "--- actions"
  needChild [
    (self item notNil and: [self item isChild]) ifTrue: [^true].
    desktop message: 'Choisir un enfant'.
    ^false
  ]
  "superviseur du nœud choisi (celui qu'un enfant superviseur porte compte pour lui-même)"
  selectedSupervisor [
    | x |
    x := self item.
    x isNil ifTrue: [^nil].
    ^x nested ifNil: [x supervisor]
  ]
  act: aBlock done: aString [
    | r |
    r := [aBlock value. aString] on: Error do: [:e | 'Erreur : ' , e messageText].
    self refresh.
    desktop message: r
  ]
  restartChild [
    | x |
    self needChild ifFalse: [^nil].
    x := self item.
    self act: [x supervisor restartChild: x child id] done: 'Relancé : ' , x child id printString
  ]
  terminateChild [
    | x |
    self needChild ifFalse: [^nil].
    x := self item.
    self act: [x supervisor terminateChild: x child id] done: 'Terminé : ' , x child id printString
  ]
  addChild [
    | s |
    s := self selectedSupervisor.
    s isNil ifTrue: [^desktop message: 'Choisir un superviseur'].
    desktop prompt: 'Nom du nouvel enfant :' initial: '' then: [:n |
      desktop prompt: 'Expression qui lance l''enfant (une VM) :' initial: 'VmWorld new' then: [:src | self addChild: n trimSeparators asSymbol to: s source: src]]
  ]
  "l'enfant est relancé (permanent) en évaluant la source à chaque lancement"
  addChild: aName to: aSupervisor source: aString [
    | b r |
    "évaluation protégée des outils : une erreur est un message, pas le débogueur"
    r := ToolEval evaluate: '[' , aString , ']' for: nil live: (WriteStream on: String new).
    (r at: 1) ifFalse: [^desktop message: 'Erreur : ' , (r at: 2) displayString].
    b := r at: 2.
    self act: [aSupervisor addChild: aName start: b restart: #permanent] done: 'Ajouté : ' , aName printString
  ]
  stopSupervisor [
    | s |
    s := self selectedSupervisor.
    s isNil ifTrue: [^desktop message: 'Choisir un superviseur'].
    desktop confirm: 'Stopper le superviseur et tous ses enfants ?' then: [:ok |
      ok ifTrue: [self act: [s stop] done: 'Superviseur stoppé']]
  ]
  inspectVm [
    | v |
    self needChild ifFalse: [^nil].
    v := self item child vm.
    v isNil ifTrue: [^desktop message: 'L''enfant est mort : pas de VM'].
    Inspector inspect: v in: desktop
  ]
  help [
    ResultViewer open: 'Superviseurs : les arbres de supervision de cette VM (d''après le tas). Un enfant qui est un superviseur porte ses propres enfants ; en rouge, ce qui est mort ou arrêté. L''arbre suit les relances et les morts.
r : relancer l''enfant (hors de l''intensité) · t : le terminer sans relance
n : ajouter un enfant au superviseur choisi (nom, puis expression qui lance sa VM : relancé à chaque fin)
s : stopper le superviseur (ses enfants avec) · i : inspecter la VM de l''enfant · l : relire
Stratégies, intensité et modes de relance : docs/distribution.md.' title: 'Aide : Superviseurs' in: desktop
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Delay Error FarRef IdentityKey IdentitySet Inspector NetWatch NodeToolStatus Object
  ResultViewer SplitView String Supervisor TextView ToolEval Tree WriteStream"
