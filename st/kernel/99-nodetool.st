"Outil des nœuds (plan des nœuds, étape 9 ; docs/distribution.md), à la façon de l'observer
 d'Erlang : les nœuds de cette VM (d'après le tas), et pour le nœud choisi ses écoutes, ses pairs
 (vivants, perdus et pourquoi), ses noms publiés.

 - NodeReport of: unNode : la description d'un nœud en texte.
 - application « Nœuds » (NodeTool) : nœuds | description ; c connecter le nœud à une adresse,
   r rendez-vous dans une salle, e écouter sur un port, f fermer un pair (par son nom), x fermer le
   nœud, g relire, ? aide."
Object subclass: NodeReport [
  NodeReport class >> of: aNode [
    | s peers names |
    s := WriteStream on: (String new: 512).
    s nextPutAll: 'Nœud '; nextPutAll: aNode name;
      nextPutAll: (aNode hasSecret ifTrue: [' — avec secret'] ifFalse: [' — sans secret']);
      nextPutAll: ' ; battements '; print: aNode heartbeatMs; nextPutAll: ' ms, délai '; print: aNode timeoutMs; nextPutAll: ' ms'; nl.
    aNode servers do: [:srv |
      s nextPutAll: 'Écoute '; nextPutAll: (srv socket isClosed ifTrue: ['(fermée)'] ifFalse: [srv socket localAddress ifNil: ['?']]);
        nextPutAll: ' ; poignées de main refusées : '; print: srv refusedCount; nl].
    peers := aNode peers.
    s nextPutAll: 'Pairs ('; print: peers size; nextPutAll: ')'; nextPutAll: (peers isEmpty ifTrue: [''] ifFalse: [' :']); nl.
    peers do: [:p |
      s nextPutAll: '  '; nextPutAll: (p remoteName ifNil: ['?']); nextPutAll: ' — ';
        nextPutAll: (p isAlive ifTrue: ['vivant'] ifFalse: ['perdu (' , p downReason printString , ')']);
        nextPutAll: ', '; nextPutAll: (p address ifNil: ['?']); nl].
    names := aNode registry names.
    names isEmpty ifFalse: [
      s nextPutAll: 'Noms : '.
      names do: [:n | s nextPutAll: n] separatedBy: [s space].
      s nl].
    ^s contents
  ]
]

View subclass: NodeToolStatus [
  | tool |
  tool: aTool [ tool := aTool ]
  canFocus [ ^false ]
  drawOn: c [
    | t |
    t := self theme.
    c fill: c bounds attr: t status.
    c text: ' ' , tool statusText x: 0 y: 0 width: c width attr: t status
  ]
]

Application subclass: NodeTool [
  | window list info status |
  NodeTool class >> appName [ ^'Nœuds' ]
  NodeTool class >> appDescription [ ^'nœuds distribués : écoutes, pairs, noms ; connecter, rendez-vous, fermer' ]
  NodeTool class >> appCategory [ ^'Conteneurs' ]
  NodeTool class >> isSingleInstance [ ^true ]
  NodeTool class >> defineActions: a [
    | act onList |
    super defineActions: a.
    onList := [:t | t window focusView == t list].
    act := [:n :l :blk | ((a name: n label: l do: blk) category: 'Nœud'; yourself) enabled: onList; yourself].
    act value: #connectNode value: 'Connecter à une adresse…' value: [:t | t connect].
    act value: #rendezvousNode value: 'Rendez-vous dans une salle…' value: [:t | t rendezvous].
    act value: #listenNode value: 'Écouter sur un port…' value: [:t | t listen].
    act value: #closePeer value: 'Fermer un pair…' value: [:t | t closePeer].
    act value: #peerWorkspace value: 'Workspace sur le service d''un pair…' value: [:t | t peerWorkspace].
    act value: #closeNode value: 'Tout fermer (écoutes et pairs)…' value: [:t | t closeNode].
    act value: #refresh value: 'Lire de nouveau' value: [:t | t refresh].
    act value: #help value: 'Aide' value: [:t | t help]
  ]
  NodeTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('c' #connectNode) #('r' #rendezvousNode) #('e' #listenNode) #('f' #closePeer) #('w' #peerWorkspace) #('x' #closeNode) #('g' #refresh) #('?' #help))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  "les nœuds de cette VM (d'après le tas)"
  NodeTool class >> nodes [ ^(Node allInstances asArray) sort: [:a :b | a name <= b name]; yourself ]
  NodeTool class >> openIn: aDesktop [ ^(self launchIn: aDesktop) ]
  start [ self openIn: desktop ]
  openIn: aDesktop [
    self attachTo: aDesktop.
    list := ListView new.
    list displayBlock: [:n | n name , '  (' , n peers size printString , ' pair(s))'].
    list onSelect: [:n | self showNode].
    info := TextView new.
    info readOnly: true.
    status := NodeToolStatus new tool: self.
    window := self
      open: ((SplitView vertical: {(SplitView horizontal: {list. info}) weights: #(1 3); yourself. status}) weights: #(1 -1); yourself)
      title: 'Nœuds'.
    window menuBlock: [self contextMenuEntries].
    window focusView: list.
    self refresh.
    ^self
  ]
  window [ ^window ]
  list [ ^list ]
  info [ ^info ]
  node [ ^list selectedItem ]
  activated [ super activated. list isNil ifFalse: [self refresh] ]
  refresh [
    | n |
    n := self node.
    list items: NodeTool nodes.
    (n notNil and: [list items includes: n])
      ifTrue: [list selectItem: n]
      ifFalse: [list items isEmpty ifFalse: [list selection: 1]].
    self showNode
  ]
  showNode [
    | n |
    list computeLabels.
    n := self node.
    info text: (n isNil ifTrue: ['Aucun nœud : en créer un (Node named: ''nom'') dans un Workspace'] ifFalse: [NodeReport of: n]).
    desktop invalidate
  ]
  statusText [
    ^list items size printString , ' nœud(s) · c connecter · r rendez-vous · e écouter · f fermer un pair · x tout fermer · g relire · ? aide'
  ]
  needNode [
    self node isNil ifTrue: [desktop message: 'Choisir un nœud'. ^false].
    ^true
  ]
  "les connexions attendent la poignée de main : dans un calcul, le bureau ne bloque pas"
  run: aBlock done: aString [
    | n |
    n := self node.
    ToolJob run: [[aBlock value: n. aString] on: Error do: [:e | 'Erreur : ' , e messageText]] in: desktop then: [:r |
      desktop message: r.
      self refresh]
  ]
  connect [
    self needNode ifFalse: [^nil].
    desktop prompt: 'Adresse (hôte:port) :' initial: 'localhost:' then: [:a | self connect: a]
  ]
  connect: anAddress [ self run: [:n | n connect: anAddress trimSeparators] done: 'Connecté : ' , anAddress trimSeparators ]
  rendezvous [
    self needNode ifFalse: [^nil].
    desktop prompt: 'Salle :' initial: '' then: [:r | self rendezvous: r]
  ]
  rendezvous: aRoom [ self run: [:n | n rendezvous: aRoom trimSeparators] done: 'Rendez-vous : ' , aRoom trimSeparators ]
  listen [
    self needNode ifFalse: [^nil].
    desktop prompt: 'Port :' initial: '' then: [:p | self listen: p]
  ]
  listen: aString [
    | port |
    port := aString trimSeparators asInteger.
    (port isNil or: [port < 0 or: [port > 65535]]) ifTrue: [^desktop message: 'Port invalide : ' , aString].
    self run: [:n | n listenOn: port] done: 'À l''écoute : ' , port printString
  ]
  closePeer [
    self needNode ifFalse: [^nil].
    desktop prompt: 'Pair à fermer (nom) :' initial: '' then: [:p | self closePeer: p]
  ]
  closePeer: aName [
    | p |
    self needNode ifFalse: [^nil].
    p := self node peerNamed: aName trimSeparators.
    p isNil ifTrue: [^desktop message: 'Pas de pair ' , aName trimSeparators].
    p close.
    self refresh.
    desktop message: 'Pair fermé : ' , aName trimSeparators
  ]
  "Workspace sur le service offert par un pair (99-peerworkspace.st) : envois lointains seulement"
  peerWorkspace [
    self needNode ifFalse: [^nil].
    desktop prompt: 'Pair (nom) :' initial: '' then: [:s | self peerWorkspace: s]
  ]
  peerWorkspace: aName [
    | p |
    self needNode ifFalse: [^nil].
    p := self node peerNamed: aName trimSeparators.
    p isNil ifTrue: [^desktop message: 'Pas de pair ' , aName trimSeparators].
    ^PeerWorkspace openOn: p in: desktop
  ]
  closeNode [
    | n |
    self needNode ifFalse: [^nil].
    n := self node.
    desktop confirm: 'Fermer les écoutes et les pairs du nœud ' , n name , ' ?' then: [:ok |
      ok ifTrue: [n close. self refresh. desktop message: 'Nœud fermé : ' , n name]]
  ]
  help [
    ResultViewer open: 'Nœuds : les nœuds de cette VM (d''après le tas), et pour le nœud choisi ses écoutes, ses pairs et ses noms publiés.
c : connecter le nœud à une adresse (hôte:port ; la poignée de main se fait dans un calcul)
r : rendez-vous dans une salle (page web : par le relais)
e : écouter sur un port · f : fermer un pair (par son nom) · w : Workspace sur le service d''un pair · x : fermer écoutes et pairs · g : relire
Créer un nœud, choisir ce qu''il offre (service:) et son secret : dans un Workspace (docs/distribution.md).' title: 'Aide : Nœuds' in: desktop
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Error ListView Node Object PeerWorkspace ResultViewer SplitView String TextView ToolJob View
  WriteStream"
