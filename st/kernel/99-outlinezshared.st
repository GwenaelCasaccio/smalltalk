"Croquet, étape 8 : plan partagé. Le plan est un modèle de la réplique d'une session
 (SharedOutlineModel) ; chaque hôte l'édite dans l'outil des plans ordinaire (SharedOutlineTool),
 sur sa propre copie, avec sa sélection et ses plis.

 Une modification de l'outil (OutlineEdit, 99-outlineedit.st) n'est pas faite tout de suite : elle
 est décrite par des opérations sur l'arbre, sans objet ni code — insert (sous-arbre encodé par le
 registre des plans, 99-outlinesandbox.st), remove, move, replace (attributs d'un nœud, encodés de
 même) — et part au modèle avec la version du plan sur laquelle elle a été faite. Le modèle
 l'applique si sa version n'a pas bougé (sinon : refusée, l'outil le dit), puis la publie ; chaque
 hôte l'applique alors à sa copie, dans le même ordre. Les nœuds sont désignés par leur chemin
 (rangs depuis la racine). Les données d'un pair passent par le registre (classes, champs et types
 vérifiés, arbre vérifié) : rien de ce qu'il envoie n'est évalué.

 Pour décrire une modification quelconque (groupes, tableaux, attributs), l'outil la fait sur sa
 copie, en relève l'effet, puis la défait : insert, remove et move sont lus dans la modification,
 tout le reste devient le remplacement des attributs des nœuds qu'elle touche."

"--- les opérations, communes au modèle et aux vues"
OutlineNode extend [
  "rangs depuis la racine (#() : la racine)"
  sharedPath [ ^parent isNil ifTrue: [#()] ifFalse: [parent sharedPath , {self index}] ]
  "le nœud au chemin aPath sous celui-ci (nil s'il n'y en a pas)"
  sharedAt: aPath [
    | n |
    (aPath isKindOf: Array) ifFalse: [^nil].
    n := self.
    aPath do: [:i |
      ((i isKindOf: Integer) and: [i between: 1 and: n children size]) ifFalse: [^nil].
      n := n children at: i].
    ^n
  ]
  "copie des attributs seuls (sans parent, enfants ni identifiant)"
  sharedAttributes [ | c | c := self shallowCopy. c clearSharedLinks. ^c ]
  clearSharedLinks [ parent := nil. children := nil. id := nil ]
  "prend les attributs de aNode (même classe) ; parent, enfants et identifiant gardés"
  takeSharedAttributes: aNode [
    4 to: self class allInstVarNames size do: [:i | self instVarAt: i put: (aNode instVarAt: i)]
  ]
]
OutlineInsert extend [ sharedParent [ ^parent ] sharedIndex [ ^index ] sharedNode [ ^node ] ]
OutlineRemove extend [ sharedNode [ ^node ] ]
OutlineMove extend [ sharedNode [ ^node ] sharedParent [ ^newParent ] sharedIndex [ ^newIndex ] ]
OutlineGroup extend [ sharedEdits [ ^edits ] ]

Object subclass: SharedOutlineOps [
  "un nœud (et son sous-arbre) → données du registre des plans"
  SharedOutlineOps class >> encodeNode: aNode [
    | o |
    aNode isOutline ifTrue: [^OutlineSandbox registry encode: aNode root: #outline].
    o := Outline title: ''.
    o childList add: aNode.
    ^OutlineSandbox registry encode: o root: #outline
  ]
  "données → nœud (vérifié par le registre) : le plan lui-même si root, sinon son seul enfant"
  SharedOutlineOps class >> decode: data root: isRoot [
    | o n |
    "le registre vérifie tout (données d'un pair : un tableau quelconque)"
    o := [OutlineSandbox build: data] on: Error do: [:e | ^nil].
    (o isKindOf: Outline) ifFalse: [^nil].
    isRoot ifTrue: [^o].
    o children size = 1 ifFalse: [^nil].
    n := o children first.
    n remove.
    ^n
  ]
  "--- description d'une modification (faite puis défaite sur anOutline) : tableau d'opérations"
  SharedOutlineOps class >> describe: anEdit in: anOutline [
    | ops |
    ops := OrderedCollection new.
    self describe: anEdit into: ops in: anOutline.
    ^ops asArray
  ]
  SharedOutlineOps class >> describe: anEdit into: ops in: anOutline [
    | touched |
    (anEdit isKindOf: OutlineGroup) ifTrue: [
      | done |
      done := OrderedCollection new.
      [anEdit sharedEdits do: [:e | self describe: e into: ops in: anOutline. e do. done add: e]]
        ensure: [done reverseDo: [:e | e undo]].
      ^ops].
    (anEdit isKindOf: OutlineInsert) ifTrue: [
      ^ops add: {#insert. anEdit sharedParent sharedPath. anEdit sharedIndex. self encodeNode: anEdit sharedNode}].
    (anEdit isKindOf: OutlineRemove) ifTrue: [^ops add: {#remove. anEdit sharedNode sharedPath}].
    (anEdit isKindOf: OutlineMove) ifTrue: [
      ^ops add: {#move. anEdit sharedNode sharedPath. anEdit sharedParent sharedPath. anEdit sharedIndex}].
    "le reste : attributs des nœuds touchés, relevés après la modification"
    touched := anEdit touchedNodes.
    anEdit do.
    [touched do: [:n |
      n root == anOutline root ifTrue: [
        ops add: {#replace. n sharedPath. self encodeNode: n sharedAttributes}]]]
      ensure: [anEdit undo].
    ^ops
  ]
  "--- application (modèle et vues) : vrai si toutes les opérations ont un sens ; rien n'est fait
   sinon (vérifiées d'abord sur une copie)"
  SharedOutlineOps class >> apply: ops to: anOutline [
    | probe |
    (ops isKindOf: Array) ifFalse: [^false].
    probe := self copyOf: anOutline.
    probe isNil ifTrue: [^false].
    (ops allSatisfy: [:op | self apply1: op to: probe]) ifFalse: [^false].
    ops do: [:op | self apply1: op to: anOutline].
    ^true
  ]
  SharedOutlineOps class >> copyOf: anOutline [ ^self decode: (self encodeNode: anOutline) root: true ]
  SharedOutlineOps class >> apply1: op to: anOutline [
    | kind n p new |
    ((op isKindOf: Array) and: [op notEmpty]) ifFalse: [^false].
    kind := op first.
    (kind = #insert and: [op size = 4]) ifTrue: [
      p := anOutline sharedAt: (op at: 2).
      (p notNil and: [((op at: 3) isKindOf: Integer) and: [(op at: 3) between: 1 and: p children size + 1]]) ifFalse: [^false].
      new := self decode: (op at: 4) root: false.
      new isNil ifTrue: [^false].
      p insert: new at: (op at: 3).
      new allDo: [:x | x rawId isNil ifFalse: [anOutline noteId: x rawId]].
      ^true].
    (kind = #remove and: [op size = 2]) ifTrue: [
      n := anOutline sharedAt: (op at: 2).
      (n isNil or: [n == anOutline]) ifTrue: [^false].
      n remove.
      ^true].
    (kind = #move and: [op size = 4]) ifTrue: [
      n := anOutline sharedAt: (op at: 2).
      p := anOutline sharedAt: (op at: 3).
      (n isNil or: [p isNil or: [n == anOutline or: [p == n or: [p isDescendantOf: n]]]]) ifTrue: [^false].
      n remove.
      (((op at: 4) isKindOf: Integer) and: [(op at: 4) between: 1 and: p children size + 1]) ifFalse: [^false].
      p insert: n at: (op at: 4).
      ^true].
    (kind = #replace and: [op size = 3]) ifTrue: [
      n := anOutline sharedAt: (op at: 2).
      n isNil ifTrue: [^false].
      new := self decode: (op at: 3) root: n == anOutline.
      (new isNil or: [new class ~~ n class or: [new hasChildren]]) ifTrue: [^false].
      n takeSharedAttributes: new.
      ^true].
    ^false
  ]
]

"--- dans la réplique"
SharedModel subclass: SharedOutlineModel [
  | outline version |
  SharedOutlineModel class >> inputs [ ^#(#load: #apply:base: #refresh) ]
  outline [ ^outline ifNil: [outline := Outline title: 'Plan partagé'] ]
  version [ ^version ifNil: [version := 0] ]
  "le plan de départ (données du registre), du premier participant ; seulement sur un plan vide"
  load: data [
    | o |
    (self version = 0 and: [self outline hasChildren not]) ifFalse: [^self].
    o := SharedOutlineOps decode: data root: true.
    o isNil ifFalse: [outline := o]
  ]
  refresh [ self publish: {#state. self version. SharedOutlineOps encodeNode: self outline. participant} ]
  apply: ops base: base [
    (base = self version and: [SharedOutlineOps apply: ops to: self outline]) ifFalse: [
      ^self publish: {#refused. self version. participant}].
    version := self version + 1.
    self publish: {#edit. version. ops. participant}
  ]
]

"--- sur chaque hôte"
"éléments choisis par les autres participants (présence, #148) : {nœud. couleur 1-6} ; une pastille
 de la couleur au bout de la ligne, et à l'écran natif un filet (calque #peercaret)"
OutlineView extend [
  peerMarks [ ^(self propertyAt: #peerMarks) ifNil: [#()] ]
  peerMarks: anArray [ self propertyAt: #peerMarks put: anArray. self invalidate ]
  drawOn: c [
    super drawOn: c.
    (self propertyAt: #peerMarks) isNil ifFalse: [self drawPeerMarksOn: c]
  ]
  drawPeerMarksOn: c [
    | its |
    its := self items.
    self peerMarks do: [:m | | i y |
      i := (1 to: its size) detect: [:k | (its at: k) == (m at: 1)] ifNone: [0].
      y := i - 1 - self top.
      (i > 0 and: [y between: 0 and: c height - 1]) ifTrue: [
        c text: '●' x: c width - 1 y: y attr: (Attr fg: (m at: 2)).
        c isDecorating ifTrue: [
          c decorate: #peercaret rect: (Rect x: 0 y: y width: 1 height: 1) data: {#(#red #green #yellow #blue #magenta #cyan) at: (m at: 2)}]]]
  ]
]

OutlineTool subclass: SharedOutlineTool [
  | link room known presenceTimer |
  SharedOutlineTool class >> appName [ ^'Plan partagé' ]
  "rejoint (ou crée) la salle aRoom du réflecteur anAddress ; le premier y met anOutline (nil : un
   plan vide)"
  SharedOutlineTool class >> join: aRoom at: anAddress in: aDesktop outline: anOutline [
    ^self runNew: [:app | app openIn: aDesktop room: aRoom address: anAddress outline: anOutline] in: aDesktop
  ]
  SharedOutlineTool class >> join: aRoom at: anAddress in: aDesktop [ ^self join: aRoom at: anAddress in: aDesktop outline: nil ]
  openIn: aDesktop room: aRoom address: anAddress outline: anOutline [
    | first |
    room := SharedModelView labelOf: aRoom.
    first := anOutline.
    self openIn: aDesktop outline: (Outline title: room).
    window title: 'Plan partagé : ' , room , ' (arrivée…)'.
    window onClose: [:w | self class openTools remove: self ifAbsent: [nil]. self leave].
    link := SharedModelView join: aRoom at: anAddress model: #SharedOutlineModel onEvent: [:e |
      e = #(#joined)
        ifTrue: [
          self post: [self startPresence].
          (first notNil and: [link session client members size = 1]) ifTrue: [
            link do: #load: with: {SharedOutlineOps encodeNode: first}].
          link do: #refresh with: #()]
        ifFalse: [self post: [self modelEvent: e]]].
    ^self
  ]
  link [ ^link ]
  "la session répliquée (moniteur de session), nil avant l'arrivée"
  sharedSession [ ^link isNil ifTrue: [nil] ifFalse: [link session] ]
  isReady [ ^known notNil ]
  knownVersion [ ^known ]
  "une modification part au modèle ; elle sera faite à son retour"
  run: anEdit [
    | ops |
    anEdit isNil ifTrue: [^desktop message: 'Impossible ici'].
    known isNil ifTrue: [^desktop message: 'Plan partagé : pas encore arrivé'].
    ops := SharedOutlineOps describe: anEdit in: outline.
    ops isEmpty ifTrue: [^self].
    link do: #apply:base: with: {ops. known}
  ]
  undo [ desktop message: 'Pas d''annulation dans un plan partagé' ]
  redo [ desktop message: 'Pas d''annulation dans un plan partagé' ]
  "rien à enregistrer : le plan est celui de la session (Enregistrer sous en garde une copie)"
  isModified [ ^false ]
  modelEvent: e [
    | sel |
    (e isKindOf: Array) ifFalse: [^self].
    e = #(#failed) ifTrue: [^window title: 'Plan partagé : ' , room , ' (échec)'].
    (e first = #state and: [e size = 4]) ifTrue: [
      (e at: 4) = link me ifFalse: [^self].
      (SharedOutlineOps decode: (e at: 3) root: true) ifNotNil: [:o |
        known := e at: 2.
        self setOutline: o.
        self showPresence].
      ^self].
    known isNil ifTrue: [^self].
    (e first = #refused and: [e size = 3]) ifTrue: [
      (e at: 3) = link me ifTrue: [desktop message: 'Modification refusée : le plan a changé entre-temps'].
      ^self].
    (e first = #edit and: [e size = 4 and: [(e at: 2) = (known + 1)]]) ifTrue: [
      sel := tree selectedItem.
      (SharedOutlineOps apply: (e at: 3) to: outline) ifFalse: [^link do: #refresh with: #()].
      known := e at: 2.
      self afterEdit: ((sel notNil and: [sel root == outline]) ifTrue: [sel] ifFalse: [nil]).
      ^self showPresence].
    "une modification manquée : tout redemander"
    (e first = #edit and: [e size = 4 and: [(e at: 2) > (known + 1)]]) ifTrue: [link do: #refresh with: #()]
  ]
  "--- présence (#148) : l'élément choisi publié à part (jamais dans le modèle), ceux des autres
   marqués de leur couleur ; les présents dans le titre"
  startPresence [
    | s |
    s := self sharedSession.
    s isNil ifTrue: [^self].
    s onPresence: [:p | self postQuiet: [self showPresence]].
    presenceTimer isNil ifTrue: [presenceTimer := desktop every: 300 do: [self postQuiet: [self publishPresence. self refreshTitle]]].
    window onClose: [:w | presenceTimer isNil ifFalse: [presenceTimer cancel]. self class openTools remove: self ifAbsent: [nil]. self leave]
  ]
  publishPresence [
    | s n |
    s := self sharedSession.
    (s isNil or: [known isNil]) ifTrue: [^self].
    n := tree selectedItem.
    (n isNil or: [n root ~~ outline]) ifTrue: [^self].
    s publishPresence: (SessionPresence app: 'outline' path: n sharedPath)
  ]
  presenceTimer [ ^presenceTimer ]
  showPresence [
    | s marks |
    s := self sharedSession.
    (s isNil or: [known isNil]) ifTrue: [^self].
    marks := OrderedCollection new.
    s presence keysAndValuesDo: [:p :v |
      (v app = 'outline' and: [v path notNil]) ifTrue: [
        (outline sharedAt: v path) ifNotNil: [:n | marks add: {n. SessionPresence colorIndexOf: p}]]].
    tree peerMarks: marks asArray.
    self refreshTitle.
    desktop invalidate
  ]
  refreshTitle [
    | s t w |
    s := self sharedSession.
    (s isNil or: [known isNil]) ifTrue: [^self].
    w := WriteStream on: String new.
    w nextPutAll: 'Plan partagé : '; nextPutAll: room; nextPutAll: ' — présents : '; print: link me; nextPutAll: ' (moi)'.
    (s participants reject: [:p | p = link me]) do: [:p | w nextPutAll: ', '; print: p; nextPutAll: ' '; nextPutAll: (SessionPresence colorOf: p)].
    t := w contents.
    window title = t ifFalse: [window title: t. desktop invalidate]
  ]
  leave [ link isNil ifFalse: [link close. link := nil] ]
  stopProcess [
    self leave.
    super stopProcess
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Attr Error Integer Object OrderedCollection Outline OutlineGroup OutlineInsert OutlineMove
  OutlineNode OutlineRemove OutlineSandbox OutlineTool OutlineView Rect SessionPresence SharedModel SharedModelView
  String WriteStream"
