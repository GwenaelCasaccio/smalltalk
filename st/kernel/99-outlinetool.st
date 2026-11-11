"Plans (étape 4) : outil d'arbre du bureau. OutlineView (ListView) affiche les nœuds d'un plan,
 indentés par profondeur, avec pliage par nœud (▸ plié, ▾ déplié) ; OutlineTool = fenêtre
 arbre | détail (texte éditable d'une Note ou d'un CodeBlock, description des autres nœuds) et ligne
 d'état. Raccourcis : Tab plier/déplier, Maj-Tab tout plier/déplier, → déplier ou premier enfant,
 ← replier ou parent, Entrée = éditer le texte (Note, code) ou renommer, Ctrl-R renommer, Ctrl-N
 nouveau, Ctrl-O ouvrir, Ctrl-S enregistrer, F12 enregistrer sous. Le libellé d'un nœud vient de
 outlineLabel, son détail de outlineDetail (ou detailText/detailText: s'il est textuel) : un
 nouveau genre de nœud les redéfinit. Commande des shells : outline / outline file: 'plan.st'."

"--- libellés, détails, renommage (par genre de nœud)"
OutlineNode extend [
  "texte d'une ligne de l'arbre (sans indentation ni marque de pliage)"
  outlineLabel [ ^self kind , ' ' , self title ]
  "description du détail (nœuds non textuels)"
  outlineDetail [ ^self outlineLabel ]
  "le détail est un texte éditable (detailText / detailText:)"
  isTextual [ ^false ]
  canRename [ ^self respondsTo: #title: ]
  rename: aString [ self title: aString ]
  progressSuffix [ | p | p := self progress. ^(p at: 2) = 0 ifTrue: [''] ifFalse: [' ' , self progressString] ]
]
Section extend [
  outlineLabel [ ^self title , self progressSuffix ]
  outlineDetail [
    | p |
    p := self progress.
    ^'Section : ' , self title , (String with: (Character value: 10)) ,
      'Tâches et cases : ' , (p at: 1) printString , ' faites sur ' , (p at: 2) printString
  ]
]
Task extend [
  outlineLabel [
    | s |
    s := WriteStream on: (String new: 40).
    s nextPut: $[; nextPutAll: self state; nextPutAll: '] '.
    priority isNil ifFalse: [s nextPut: $#; print: priority; space].
    s nextPutAll: self title.
    due isNil ifFalse: [s nextPutAll: ' <'; nextPutAll: due displayString; nextPut: $>].
    self tags isEmpty ifFalse: [s nextPutAll: ' :'. self tags do: [:t | s nextPutAll: t; nextPut: $:]].
    s nextPutAll: self progressSuffix.
    ^s contents
  ]
  outlineDetail [
    | s nl |
    nl := String with: (Character value: 10).
    s := WriteStream on: (String new: 80).
    s nextPutAll: 'Tâche : '; nextPutAll: self title; nextPutAll: nl.
    s nextPutAll: 'État : '; nextPutAll: self state; nextPutAll: (self isComplete ifTrue: [' (fini)'] ifFalse: ['']); nextPutAll: nl.
    s nextPutAll: 'Priorité : '; nextPutAll: (priority isNil ifTrue: ['aucune'] ifFalse: [priority printString]); nextPutAll: nl.
    s nextPutAll: 'Échéance : '.
    due isNil
      ifTrue: [s nextPutAll: 'aucune']
      ifFalse: [s nextPutAll: ((due respondsTo: #longString) ifTrue: [due longString] ifFalse: [due displayString])].
    s nextPutAll: nl; nextPutAll: 'Étiquettes : '.
    self tags isEmpty ifTrue: [s nextPutAll: 'aucune'] ifFalse: [self tags do: [:t | s nextPutAll: t] separatedBy: [s space]].
    ^s contents
  ]
]
Note extend [
  outlineLabel [ ^'¶ ' , self title ]
  isTextual [ ^true ]
  detailText [ ^self text ]
  detailText: aString [ self text: aString ]
  canRename [ ^false ]
]
Checklist extend [
  outlineLabel [ ^(self isComplete ifTrue: ['☑ '] ifFalse: ['☐ ']) , self title , self progressSuffix ]
]
CheckItem extend [
  outlineLabel [ ^(self isChecked ifTrue: ['[x] '] ifFalse: ['[ ] ']) , self label ]
  rename: aString [ self label: aString ]
  canRename [ ^true ]
]
OutlineTable extend [
  outlineLabel [ ^'▦ ' , (self title isEmpty ifTrue: ['tableau'] ifFalse: [self title]) , ' (' , self width printString , '×' , self height printString , ')' ]
  "grille alignée"
  outlineDetail [
    | widths s cell |
    widths := (1 to: self width) collect: [:c | (self column: c) inject: 0 into: [:m :v | m max: (Utf8 columnsOf: (self cellText: v))]].
    s := WriteStream on: (String new: 128).
    self rows doWithIndex: [:r :i |
      s nextPutAll: '| '.
      r doWithIndex: [:v :c |
        cell := self cellText: v.
        s nextPutAll: cell; nextPutAll: (String new: (widths at: c) - (Utf8 columnsOf: cell) withAll: $ ); nextPutAll: ' | '].
      i < self height ifTrue: [s nl]].
    ^s contents
  ]
  cellText: v [ ^v isNil ifTrue: [''] ifFalse: [v displayString] ]
]
CodeBlock extend [
  outlineLabel [
    | r |
    r := result isNil ifTrue: [''] ifFalse: [' → ' , (result splitLines ifEmpty: [''] ifNotEmpty: [:ls | ls first])].
    ^'» ' , self title , ' (' , self language , ')' , r
  ]
  isTextual [ ^true ]
  detailText [ ^self source ]
  detailText: aString [ self source: aString ]
  canRename [ ^false ]
]
Link extend [
  outlineLabel [ ^'→ ' , self label ]
  outlineDetail [
    | n |
    self isInternal ifFalse: [^'Lien vers le fichier ' , target displayString].
    n := self resolve.
    ^'Lien vers ' , (n isNil ifTrue: ['un nœud absent (' , target printString , ')'] ifFalse: [n outlineLabel])
  ]
  rename: aString [ label := aString ]
  canRename [ ^true ]
]
Collection extend [
  ifEmpty: emptyBlock ifNotEmpty: aBlock [ ^self isEmpty ifTrue: [emptyBlock value] ifFalse: [aBlock value: self] ]
]

"--- vue d'arbre : éléments = nœuds visibles (enfants de la racine, sauf sous un nœud plié)"
ListView subclass: OutlineView [
  | outline folded |
  initView [ super initView. folded := IdentitySet new. displayBlock := [:n | self labelOf: n] ]
  wantsTab [ ^true ]
  outline [ ^outline ]
  outline: anOutline [
    outline := anOutline.
    folded := IdentitySet new.
    selection := 0.
    self refresh.
    items isEmpty ifFalse: [self selection: 1]
  ]
  visibleNodes [
    | r |
    r := OrderedCollection new.
    outline isNil ifFalse: [outline children do: [:c | self collect: c into: r]].
    ^r
  ]
  collect: aNode into: r [
    r add: aNode.
    ((folded includes: aNode) not and: [aNode hasChildren])
      ifTrue: [aNode children do: [:c | self collect: c into: r]]
  ]
  "recalcule les lignes ; garde le nœud sélectionné (ou le plus proche ancêtre visible)"
  refresh [
    | sel |
    sel := self selectedItem.
    self items: self visibleNodes.
    sel isNil ifFalse: [self selectNode: sel]
  ]
  "indice du nœud (par identité) dans les lignes, 0 s'il n'est pas visible"
  rowOf: aNode [
    1 to: items size do: [:i | (items at: i) == aNode ifTrue: [^i]].
    ^0
  ]
  "sélectionne aNode (ses ancêtres pliés sont dépliés)"
  selectNode: aNode [
    | p changed |
    changed := false.
    p := aNode parent.
    [p notNil] whileTrue: [(folded includes: p) ifTrue: [folded remove: p. changed := true]. p := p parent].
    changed ifTrue: [self items: self visibleNodes].
    self selection: (self rowOf: aNode)
  ]
  "libellé d'une ligne seulement"
  refreshNode: aNode [
    | i |
    i := self rowOf: aNode.
    i = 0 ifFalse: [labels at: i put: (self textOf: aNode)]
  ]
  refreshLabels [ self computeLabels ]
  labelOf: aNode [
    | marker |
    marker := aNode hasChildren
      ifTrue: [(folded includes: aNode) ifTrue: ['▸ '] ifFalse: ['▾ ']]
      ifFalse: ['  '].
    ^(String new: (aNode depth - 1 max: 0) * 2 withAll: $ ) , marker , aNode outlineLabel
  ]

  "--- pliage"
  isFolded: aNode [ ^folded includes: aNode ]
  fold: aNode [ aNode hasChildren ifTrue: [folded add: aNode. self refresh] ]
  unfold: aNode [ (folded includes: aNode) ifTrue: [folded remove: aNode. self refresh] ]
  toggleFold [
    | n |
    n := self selectedItem.
    (n isNil or: [n hasChildren not]) ifTrue: [^self].
    (self isFolded: n) ifTrue: [self unfold: n] ifFalse: [self fold: n]
  ]
  foldAll [
    outline isNil ifTrue: [^self].
    outline descendantsDo: [:n | n hasChildren ifTrue: [folded add: n]].
    self refresh
  ]
  unfoldAll [ folded := IdentitySet new. self refresh ]
  "tout déplier si un nœud est plié, sinon tout plier"
  toggleAll [ folded isEmpty ifTrue: [self foldAll] ifFalse: [self unfoldAll] ]
  foldedNodes [ ^folded ]

  handleKey: ev [
    | c n |
    c := Key code: ev.
    n := self selectedItem.
    (c = Key tab and: [(Key shift: ev) not]) ifTrue: [self toggleFold. ^true].
    c = Key right ifTrue: [
      n isNil ifTrue: [^true].
      (self isFolded: n) ifTrue: [self unfold: n. ^true].
      n hasChildren ifTrue: [self selectNode: n children first].
      ^true].
    c = Key left ifTrue: [
      n isNil ifTrue: [^true].
      (n hasChildren and: [(self isFolded: n) not]) ifTrue: [self fold: n. ^true].
      (n parent notNil and: [n parent isOutline not]) ifTrue: [self selectNode: n parent].
      ^true].
    ^super handleKey: ev
  ]
]

"ligne d'état : fichier, nœuds, progression, modifié"
View subclass: OutlineStatus [
  | tool |
  tool: anOutlineTool [ tool := anOutlineTool ]
  canFocus [ ^false ]
  drawOn: c [
    | t o right |
    t := self theme.
    o := tool outline.
    c fill: c bounds attr: t status.
    right := (o allNodes size - 1) printString , ' nœuds' , o progressSuffix ,
      (tool isModified ifTrue: [' · modifié'] ifFalse: ['']).
    c text: ' ' , tool pathString x: 0 y: 0 width: (c width - (Utf8 columnsOf: right) - 1 max: 0) attr: t status.
    c text: right x: (c width - (Utf8 columnsOf: right) max: 0) y: 0 attr: t status
  ]
]

Object subclass: OutlineTool [
  | desktop window tree detail split body status outline path dirty |
  OutlineTool class >> openIn: aDesktop [ ^self openIn: aDesktop outline: (Outline title: 'Sans titre') ]
  OutlineTool class >> openIn: aDesktop outline: anOutline [ ^aDesktop sync: [self new openIn: aDesktop outline: anOutline] ]
  "chemin relatif au répertoire courant du processus appelant ; un fichier absent donne un plan vide"
  OutlineTool class >> openIn: aDesktop file: aPath [
    | p |
    p := Fs absolute: aPath.
    ^aDesktop sync: [(self new openIn: aDesktop outline: (Outline title: 'Sans titre')) loadFile: p; yourself]
  ]
  openIn: aDesktop outline: anOutline [
    desktop := aDesktop.
    outline := anOutline.
    dirty := false.
    tree := OutlineView new.
    tree onSelect: [:n | self showDetail: n].
    tree onOpen: [:n | self editNode: n].
    detail := TextView new readOnly: true; yourself.
    split := SplitView horizontal: (Array with: tree with: detail).
    status := OutlineStatus new tool: self.
    body := SplitView vertical: (Array with: split with: status).
    body weights: #(1 -1).
    window := desktop open: body title: 'Plan'.
    window onKey: [:ev | self handleKey: ev].
    window menuBlock: [self menuEntries].
    window closeGuard: [:close | self confirmDiscardThen: close].
    window dirtyBlock: [self isModified].
    window focusView: tree.
    self setOutline: anOutline.
    ^self
  ]
  window [ ^window ]
  tree [ ^tree ]
  detail [ ^detail ]
  outline [ ^outline ]
  path [ ^path ]
  selectedNode [ ^tree selectedItem ]
  isModified [ ^dirty ]
  isSilentResult [ ^true ]
  pathString [ ^path isNil ifTrue: ['Sans titre'] ifFalse: [path] ]
  updateTitle [ window title: 'Plan : ' , outline title , (dirty ifTrue: [' *'] ifFalse: ['']) ]
  markDirty [ dirty := true. self updateTitle ]
  setOutline: anOutline [
    outline := anOutline.
    tree outline: anOutline.
    self showDetail: tree selectedItem.
    self updateTitle.
    desktop invalidate
  ]

  "--- détail : texte éditable (Note, CodeBlock) ou description en lecture seule"
  showDetail: aNode [
    | v |
    (aNode notNil and: [aNode isTextual])
      ifTrue: [
        v := EditorView new.
        v text: aNode detailText.
        v onChange: [:x | aNode detailText: x text. self markDirty. tree refreshNode: aNode]]
      ifFalse: [
        v := TextView new readOnly: true; yourself.
        v text: (aNode isNil ifTrue: ['(plan vide)'] ifFalse: [aNode outlineDetail])].
    detail := v.
    split setViews: (Array with: tree with: detail) orientation: #horizontal.
    split weights: #(1 1).
    desktop invalidate
  ]
  "Entrée : éditer le texte, ou renommer"
  editNode: aNode [
    aNode isNil ifTrue: [^self].
    aNode isTextual ifTrue: [^window focusView: detail].
    self rename
  ]
  rename [
    | n |
    n := self selectedNode.
    n isNil ifTrue: [^self].
    n canRename ifFalse: [^desktop message: 'Ce nœud se modifie dans le détail'].
    desktop prompt: 'Titre :' initial: n title then: [:s |
      n rename: s.
      self markDirty.
      tree refreshNode: n.
      self showDetail: n]
  ]
  renameOutline [
    desktop prompt: 'Titre du plan :' initial: outline title then: [:s | outline title: s. self markDirty]
  ]

  menuEntries [
    ^{'Nouveau (Ctrl-N)' -> [self newWindow].
      'Ouvrir… (Ctrl-O)' -> [self open].
      'Enregistrer (Ctrl-S)' -> [self save].
      'Enregistrer sous… (F12)' -> [self saveAs].
      'Renommer le nœud (Ctrl-R)' -> [self rename].
      'Titre du plan…' -> [self renameOutline].
      'Tout plier / déplier (Maj-Tab)' -> [tree toggleAll].
      'Voir le source' -> [self showSource].
      'Fermer (F4)' -> [desktop close: window]}
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    (Key ctrl: ev) ifTrue: [
      c = 110 ifTrue: [self newWindow. ^true].
      c = 111 ifTrue: [self open. ^true].
      c = 115 ifTrue: [self save. ^true].
      c = 114 ifTrue: [self rename. ^true]].
    c = (Key function: 12) ifTrue: [self saveAs. ^true].
    (c = Key tab and: [(Key shift: ev) and: [window focusView == tree]]) ifTrue: [tree toggleAll. ^true].
    ^false
  ]
  "le DSL du plan dans un éditeur de texte (document sans nom)"
  showSource [
    | ed |
    ed := TextEditor openIn: desktop.
    ed view text: outline dslString.
    ed window title: 'Source : ' , outline title
  ]

  "--- fichiers"
  loadFile: p [
    | o failed |
    failed := false.
    (Fs exists: p)
      ifTrue: [
        o := [Outline load: p] on: Error do: [:e | desktop message: 'Erreur : ' , e messageText. failed := true. nil].
        failed ifTrue: [^self]]
      ifFalse: [o := Outline title: (self baseName: p). desktop message: 'Nouveau fichier : ' , p].
    path := p.
    dirty := false.
    self setOutline: o
  ]
  baseName: p [
    | i n |
    i := p size.
    [i > 0 and: [(p at: i) ~= $/]] whileTrue: [i := i - 1].
    n := p copyFrom: i + 1 to: p size.
    ^(n endsWith: '.st') ifTrue: [n copyFrom: 1 to: n size - 3] ifFalse: [n]
  ]
  writeTo: p [
    | failed |
    failed := false.
    [outline saveTo: p] on: Error do: [:e | desktop message: 'Erreur : ' , e messageText. failed := true].
    failed ifTrue: [^false].
    path := p.
    dirty := false.
    self updateTitle.
    desktop message: 'Enregistré : ' , p.
    ^true
  ]
  save [ self saveThen: [] ]
  saveThen: aBlock [
    path isNil ifTrue: [^self saveAsThen: aBlock].
    (self writeTo: path) ifTrue: [aBlock value]
  ]
  saveAs [ self saveAsThen: [] ]
  saveAsThen: aBlock [
    desktop prompt: 'Enregistrer sous :' initial: (path ifNil: ['']) then: [:p |
      (p notEmpty and: [self writeTo: (Fs absolute: p)]) ifTrue: [aBlock value]]
  ]
  open [
    self confirmDiscardThen: [
      desktop prompt: 'Ouvrir :' initial: '' then: [:p | p isEmpty ifFalse: [self loadFile: (Fs absolute: p)]]]
  ]
  newWindow [ OutlineTool openIn: desktop ]
  confirmDiscardThen: aBlock [
    self isModified ifFalse: [^aBlock value].
    desktop confirm: 'Enregistrer les modifications de ' , outline title , ' ?' then: [:ok |
      ok ifTrue: [self saveThen: aBlock] ifFalse: [aBlock value]]
  ]
]

"commande des shells du bureau"
Command subclass: OutlineCommand [
  helpText [ ^'outline              open an empty outline (desktop)
  outline file: path  open an outline file (created when saved if it does not exist)' ]
  desktop [ ^Desktop current ifNil: [RunError signal: 'outline: no desktop (st -i --gui)'] ]
  value [ ^OutlineTool openIn: self desktop ]
  file: aPath [ ^OutlineTool openIn: self desktop file: aPath ]
  printOn: aStream [ aStream nextPutAll: 'outline' ]
]

Eval [
  Smalltalk at: 'outline' put: OutlineCommand new.
  Desktop registerTool: 'Plans' action: [:d | OutlineTool openIn: d]
]
