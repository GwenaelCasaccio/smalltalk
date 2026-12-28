"Outils réseau 4 (épique #149, #142) : l'application « Carte des nœuds ». En haut la carte, en
 cellules : les nœuds de la VM (et les pairs distants qu'ils connaissent) sur une ellipse, un trait
 par lien (─ │ ╱ ╲ vivant, ┄ coupé, · perdu). En bas la liste des liens et, pour le lien choisi,
 son état (vivant ou perdu et pourquoi, dernier battement, messages et octets dans chaque sens,
 retard, coupure) puis le journal : pannes injectées et ce qu'elles provoquent (pairs perdus,
 enfants relancés : NetWatch).
 Sur le réseau simulé (SimNetwork) : c couper, r rétablir, d délai…, f fermer (RST), n nouvelle
 connexion ; l relire, ? aide. Relue chaque seconde et à chaque notification."

"un lien de la carte : deux noms, le pair vu de chaque côté (ou nil), la liaison simulée (ou nil)"
Object subclass: NodeMapLink [
  | a b peerA peerB net sim |
  NodeMapLink class >> between: x and: y [ ^self new setA: (x <= y ifTrue: [x] ifFalse: [y]) b: (x <= y ifTrue: [y] ifFalse: [x]) ]
  setA: x b: y [ a := x. b := y ]
  a [ ^a ]
  b [ ^b ]
  key [ ^{a. b} ]
  peerA [ ^peerA ]
  peerB [ ^peerB ]
  "le pair vu du nœud nommé x"
  peer: aPeer from: x [ x = a ifTrue: [peerA := aPeer] ifFalse: [peerB := aPeer] ]
  net [ ^net ]
  sim [ ^sim ]
  net: aSimNetwork sim: aSimLink [ net := aSimNetwork. sim := aSimLink ]
  isSimulated [ ^net notNil ]
  "un pair vivant d'un côté au moins"
  isAlive [ ^(peerA notNil and: [peerA isAlive]) or: [peerB notNil and: [peerB isAlive]] ]
  isHeld [ ^sim notNil and: [sim isHeld] ]
  "le pair dont on lit les compteurs (celui de la VM, vivant de préférence)"
  peer [ ^(peerA notNil and: [peerA isAlive]) ifTrue: [peerA] ifFalse: [(peerB notNil and: [peerB isAlive]) ifTrue: [peerB] ifFalse: [peerA ifNil: [peerB]]] ]
  stateText [
    | p |
    self isAlive ifTrue: [^self isHeld ifTrue: ['coupé'] ifFalse: ['vivant']].
    p := self peer.
    ^'perdu' , ((p notNil and: [p downReason notNil]) ifTrue: [' (' , p downReason displayString , ')'] ifFalse: [''])
  ]
  label [ ^a , ' — ' , b , '  ' , self stateText , (self isSimulated ifTrue: ['  (simulé)'] ifFalse: ['']) ]
  report [
    | w p st |
    w := WriteStream on: String new.
    w nextPutAll: 'Lien '; nextPutAll: a; nextPutAll: ' — '; nextPutAll: b; nextPutAll: ' : '; nextPutAll: self stateText; nl.
    p := self peer.
    p isNil ifFalse: [
      st := p stats.
      (st at: 6) isNil ifFalse: [w nextPutAll: 'Dernier message reçu il y a '; nextPutAll: (SupervisorItem ago: Delay millisecondClock - (st at: 6)); nl].
      w nextPutAll: 'Envoyés : '; print: (st at: 1); nextPutAll: ' message(s), '; print: (st at: 2); nextPutAll: ' octets'; nl.
      w nextPutAll: 'Reçus : '; print: (st at: 3); nextPutAll: ' message(s), '; print: (st at: 4); nextPutAll: ' octets'; nl.
      w nextPutAll: 'Questions en attente : '; print: (st at: 5); nl].
    sim isNil ifFalse: [
      w nextPutAll: 'Réseau simulé : retard '; print: sim delayMs; nextPutAll: ' ms'.
      sim isHeld ifTrue: [w nextPutAll: ' · coupé (rien ne passe)'].
      w nl].
    ^w contents
  ]
]

"la carte en cellules : nœuds sur une ellipse, un trait par lien"
View subclass: NodeMapView [
  | nodes links selected |
  initView [ super initView. nodes := #(). links := #() ]
  nodes: names links: aCollection selected: aLink [ nodes := names. links := aCollection. selected := aLink ]
  nodes [ ^nodes ]
  canFocus [ ^false ]
  "positions {colonne. ligne} des noms, au milieu de chacun"
  positionsIn: w height: h [
    | n cx cy rx ry d pi |
    n := nodes size.
    d := Dictionary new.
    n = 0 ifTrue: [^d].
    cx := w quo: 2. cy := h quo: 2.
    pi := 3.141592653589793.
    n = 1 ifTrue: [d at: nodes first put: {cx. cy}. ^d].
    rx := (w quo: 2) - ((nodes inject: 0 into: [:m :x | m max: (Utf8 columnsOf: x)]) quo: 2) - 2 max: 1.
    ry := (h quo: 2) - 1 max: 0.
    nodes doWithIndex: [:x :i | | ang |
      ang := pi * 2 * (i - 1) / n - (pi / 2) + (n = 2 ifTrue: [pi / 2] ifFalse: [0]).
      d at: x put: {cx + (rx * ang cos) rounded. cy + (ry * ang sin) rounded}].
    ^d
  ]
  "caractère d'un trait de direction (dx, dy)"
  charFor: dx dy: dy [
    dy = 0 ifTrue: [^'─'].
    dx = 0 ifTrue: [^'│'].
    (dx abs * 2) < dy abs ifTrue: [^'│'].
    dx abs > (dy abs * 4) ifTrue: [^'─'].
    ^(dx > 0) = (dy > 0) ifTrue: ['╲'] ifFalse: ['╱']
  ]
  drawOn: c [
    | t pos |
    t := self theme.
    c fill: c bounds attr: t normal.
    pos := self positionsIn: c width height: c height.
    links do: [:l | | p q a ch |
      p := pos at: l a ifAbsent: [nil]. q := pos at: l b ifAbsent: [nil].
      (p notNil and: [q notNil]) ifTrue: [
        a := l == selected ifTrue: [t accent] ifFalse: [l isAlive ifTrue: [t normal] ifFalse: [t dim]].
        ch := l isAlive
          ifTrue: [l isHeld ifTrue: ['┄'] ifFalse: [self charFor: (q at: 1) - (p at: 1) dy: (q at: 2) - (p at: 2)]]
          ifFalse: ['·'].
        self line: p to: q char: ch attr: a on: c]].
    pos keysAndValuesDo: [:name :p | | s |
      s := '[' , name , ']'.
      c text: s x: ((p at: 1) - ((Utf8 columnsOf: s) quo: 2) max: 0) y: (p at: 2) attr: t title]
  ]
  "trait de p à q (sans les extrémités, où sont les noms)"
  line: p to: q char: ch attr: a on: c [
    | n |
    n := ((q at: 1) - (p at: 1)) abs max: ((q at: 2) - (p at: 2)) abs.
    n <= 1 ifTrue: [^self].
    1 to: n - 1 do: [:k | | x y |
      x := (p at: 1) + (((q at: 1) - (p at: 1)) * k / n) rounded.
      y := (p at: 2) + (((q at: 2) - (p at: 2)) * k / n) rounded.
      ((x between: 0 and: c width - 1) and: [y between: 0 and: c height - 1]) ifTrue: [c text: ch x: x y: y attr: a]]
  ]
]

Application subclass: NodeMapTool [
  | window map list info status journal known timer |
  NodeMapTool class >> appName [ ^'Carte des nœuds' ]
  NodeMapTool class >> appDescription [ ^'liens entre les nœuds, battements, débits ; pannes à la main sur le réseau simulé' ]
  NodeMapTool class >> appCategory [ ^'Conteneurs' ]
  NodeMapTool class >> isSingleInstance [ ^true ]
  NodeMapTool class >> defineActions: a [
    | act onList |
    super defineActions: a.
    onList := [:t | t window focusView == t list].
    act := [:n :l :blk | ((a name: n label: l do: blk) category: 'Lien'; yourself) enabled: onList; yourself].
    act value: #cutLink value: 'Couper le lien (simulé)' value: [:t | t cut].
    act value: #healLink value: 'Rétablir le lien (simulé)' value: [:t | t heal].
    act value: #delayLink value: 'Délai du lien (simulé)…' value: [:t | t delay].
    act value: #resetLink value: 'Fermer le lien (RST, simulé)' value: [:t | t reset].
    act value: #reconnectLink value: 'Nouvelle connexion (simulée)' value: [:t | t reconnect].
    act value: #refresh value: 'Lire de nouveau' value: [:t | t refresh].
    act value: #help value: 'Aide' value: [:t | t help]
  ]
  NodeMapTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('c' #cutLink) #('r' #healLink) #('d' #delayLink) #('f' #resetLink) #('n' #reconnectLink) #('l' #refresh) #('?' #help))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  NodeMapTool class >> openIn: aDesktop [ ^self launchIn: aDesktop ]
  start [ self openIn: desktop ]
  openIn: aDesktop [
    self attachTo: aDesktop.
    journal := OrderedCollection new.
    known := Dictionary new.
    map := NodeMapView new.
    list := ListView new.
    list displayBlock: [:l | l label].
    list onSelect: [:l | self showLink].
    info := TextView new.
    info readOnly: true.
    status := NodeToolStatus new tool: self.
    window := self
      open: ((SplitView vertical: {map. (SplitView horizontal: {list. info}) weights: #(1 1); yourself. status}) weights: #(3 2 -1); yourself)
      title: 'Carte des nœuds'.
    window menuBlock: [self contextMenuEntries].
    window onClose: [:w | NetWatch unsubscribe: self. timer isNil ifFalse: [timer cancel]].
    window focusView: list.
    NetWatch subscribe: self.
    timer := desktop every: 1000 do: [self post: [self refresh]].
    self refresh.
    ^self
  ]
  window [ ^window ]
  map [ ^map ]
  list [ ^list ]
  info [ ^info ]
  link [ ^list selectedItem ]
  journal [ ^journal ]
  activated [ super activated. list isNil ifFalse: [self refresh] ]
  "notification (processus du changement) : notée au journal, puis relue dans le processus de
   l'application"
  netEvent: e [
    (#(#peerUp #peerDown #childRestarted #supervisorDied #fault) includes: e kind) ifFalse: [^self].
    self post: [self note: e. self refresh]
  ]
  note: e [
    | s d |
    d := e detail.
    s := e kind == #fault
      ifTrue: [(NodeMapTool faultName: (d at: 2)) , ' ' , (d at: 3) , ' — ' , (d at: 4) , ((d at: 5) isNil ifTrue: [''] ifFalse: [' (' , (d at: 5) printString , ' ms)'])]
      ifFalse: [
        e kind == #peerUp ifTrue: [e source node name , ' voit ' , d displayString] ifFalse: [
        e kind == #peerDown ifTrue: [e source node name , ' perd ' , e source remoteName displayString , ' (' , d displayString , ')'] ifFalse: [
        e kind == #childRestarted ifTrue: ['enfant ' , (d at: 1) printString , ' relancé (' , (d at: 2) displayString , ')'] ifFalse: [
        'superviseur arrêté (' , d displayString , ')']]]].
    journal addLast: {e time. s}.
    journal size > 64 ifTrue: [journal removeFirst]
  ]
  NodeMapTool class >> faultName: aSymbol [
    aSymbol == #partition ifTrue: [^'coupure'].
    aSymbol == #heal ifTrue: [^'rétablissement'].
    aSymbol == #delay ifTrue: [^'délai'].
    ^'fermeture (RST)'
  ]
  "les liens : pairs des nœuds de la VM (gardés après leur perte), liaisons des réseaux simulés"
  links [
    | ls get |
    ls := Dictionary new.
    get := [:x :y | | l | l := NodeMapLink between: x and: y. ls at: l key ifAbsent: [ls at: l key put: l]].
    known keysAndValuesDo: [:k :p | (get value: (k at: 1) value: p remoteName) peer: p from: (k at: 1)].
    NetWatch nodes do: [:n | n peers do: [:p |
      p remoteName isNil ifFalse: [
        known at: {n name. p remoteName} put: p.
        (get value: n name value: p remoteName) peer: p from: n name]]].
    NetWatch simNetworks do: [:net | net links keysAndValuesDo: [:k :sl | (get value: (k at: 1) value: (k at: 2)) net: net sim: sl]].
    ^(ls values asSortedCollection: [:x :y | x key printString <= y key printString]) asArray
  ]
  refresh [
    | sel ls names |
    sel := self link ifNotNil: [:l | l key].
    ls := self links.
    names := Set new.
    NetWatch nodes do: [:n | names add: n name].
    ls do: [:l | names add: l a; add: l b].
    list items: ls.
    sel isNil ifFalse: [list selectSilently: ((1 to: ls size) detect: [:i | (ls at: i) key = sel] ifNone: [0])].
    (list selection = 0 and: [ls notEmpty]) ifTrue: [list selectSilently: 1].
    self showLink.
    map nodes: names asSortedCollection asArray links: ls selected: self link.
    map invalidate
  ]
  showLink [
    | w l |
    list computeLabels.
    l := self link.
    w := WriteStream on: String new.
    w nextPutAll: (l isNil ifTrue: ['Aucun lien : connecter des nœuds (Node, SimNetwork) dans un Workspace'] ifFalse: [l report]).
    w nl; nextPutAll: 'Journal'; nl.
    journal isEmpty ifTrue: [w nextPutAll: '  (rien encore)'; nl].
    journal reverseDo: [:j | w nextPutAll: '  il y a '; nextPutAll: (SupervisorItem ago: Delay millisecondClock - (j at: 1)); nextPutAll: '  '; nextPutAll: (j at: 2); nl].
    info text: w contents.
    map nodes: map nodes links: list items selected: l.
    desktop invalidate
  ]
  statusText [
    ^list items size printString , ' lien(s) · c couper · r rétablir · d délai · f fermer · n reconnecter · l relire · ? aide'
  ]
  "le lien simulé choisi : {réseau. nœud. nœud}, ou nil (message)"
  simulated [
    | l a b |
    l := self link.
    (l isNil or: [l isSimulated not]) ifTrue: [desktop message: 'Choisir un lien du réseau simulé'. ^nil].
    a := NetWatch nodes detect: [:n | n name = l a] ifNone: [nil].
    b := NetWatch nodes detect: [:n | n name = l b] ifNone: [nil].
    (a isNil or: [b isNil]) ifTrue: [desktop message: 'Les deux nœuds doivent être dans cette VM'. ^nil].
    ^{l net. a. b}
  ]
  inject: aBlock done: aString [
    | x |
    x := self simulated.
    x isNil ifTrue: [^nil].
    aBlock value: (x at: 1) value: (x at: 2) value: (x at: 3).
    self refresh.
    desktop message: aString
  ]
  cut [ self inject: [:net :a :b | net partition: a from: b] done: 'Lien coupé' ]
  heal [ self inject: [:net :a :b | net heal: a with: b] done: 'Lien rétabli' ]
  reset [ self inject: [:net :a :b | net reset: a with: b] done: 'Lien fermé' ]
  delay [
    self simulated isNil ifTrue: [^nil].
    desktop prompt: 'Retard (ms) :' initial: self link sim delayMs printString then: [:s | self delay: s]
  ]
  delay: aString [
    | ms |
    ms := aString trimSeparators asInteger.
    (ms isNil or: [ms < 0]) ifTrue: [^desktop message: 'Retard invalide : ' , aString].
    self inject: [:net :a :b | net delay: ms between: a and: b] done: 'Retard : ' , ms printString , ' ms'
  ]
  "nouvelle connexion simulée entre les deux nœuds (poignée de main : dans un calcul)"
  reconnect [
    | x |
    x := self simulated.
    x isNil ifTrue: [^nil].
    ToolJob run: [[(x at: 1) connect: (x at: 2) to: (x at: 3). 'Connectés'] on: Error do: [:e | 'Erreur : ' , e messageText]] in: desktop then: [:r |
      desktop message: r.
      self refresh]
  ]
  help [
    ResultViewer open: 'Carte des nœuds : les nœuds de cette VM et les pairs qu''ils connaissent, un trait par lien (─ │ ╱ ╲ vivant, ┄ coupé, · perdu). Pour le lien choisi : état, dernier message reçu, messages et octets dans chaque sens, questions en attente, retard. Le journal garde les pannes injectées et ce qu''elles ont provoqué (pairs perdus, enfants relancés).
Réseau simulé (SimNetwork, les deux nœuds dans cette VM) :
c : couper le lien (rien ne passe : les battements manquent, le pair est perdu après timeoutMs)
r : rétablir · d : délai (ms) · f : fermer (RST : les deux côtés voient la fin tout de suite)
n : nouvelle connexion · l : relire
Guide : docs/distribution.md (Tester sans réseau).' title: 'Aide : Carte des nœuds' in: desktop
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Delay Dictionary Error ListView NetWatch NodeToolStatus Object OrderedCollection ResultViewer Set
  SplitView String SupervisorItem TextView ToolJob Utf8 View WriteStream"
