"Plans (étape 4) : outil d'arbre du bureau. OutlineView (ListView) affiche les nœuds d'un plan,
 indentés par profondeur, avec pliage par nœud (▸ plié, ▾ déplié) ; OutlineTool = fenêtre
 arbre | détail (texte éditable d'une Note ou d'un CodeBlock, description des autres nœuds) et ligne
 d'état. Raccourcis : Tab plier/déplier, Maj-Tab tout plier/déplier, → déplier ou premier enfant,
 ← replier ou parent, Entrée = éditer le texte (Note, code) ou renommer, Ctrl-R renommer, Ctrl-N
 nouveau, Ctrl-O ouvrir, Ctrl-S enregistrer, F12 enregistrer sous. Arbre focalisé (keymap
 extensible : OutlineTool bind:to:) : t s n c i k x ajoutent une tâche, section, note, liste, case,
 code, tableau après la sélection (majuscule : comme dernier enfant ; une case sur une liste en
 devient l'enfant ; addNodeKind:label:maker:), Espace état suivant / cocher, p priorité, e échéance,
 : étiquettes, d ou Suppr supprimer, Maj-↑↓ déplacer, Maj-→ sous le frère précédent, Maj-← au
 niveau du parent, Ctrl-Z / Ctrl-Y annuler / rétablir (OutlineHistory ; le texte d'une note ou
 d'un code s'annule dans son éditeur). Tout est aussi accessible à la souris et par le menu
 (clic droit, F10) : actions du nœud selon son genre (menuEntriesIn:), Ajouter après / dans,
 Déplacer, Affichage, Plan (sous-menus) ; le détail des tâches, sections, listes, cases et liens est
 un formulaire (FieldView : Entrée ou clic sur un champ = son action) ; ? (ou le menu) affiche les
 touches, générées depuis la keymap (OutlineTool label:for:) ; clic sur ▸ / ▾ = plier. Le libellé d'un nœud vient de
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
  "Entrée donne le focus au détail (au lieu de renommer)"
  hasEditableDetail [ ^self isTextual or: [self detailFields notNil] ]
  "champs du détail en formulaire : Array de #(libellé texte action) (action : sélecteur unaire
   de l'outil, ou nil) ; nil = description en lecture seule"
  detailFields [ ^nil ]
  "actions propres au genre du nœud pour le menu de l'outil (libellé -> bloc, ou -> sous-menu)"
  menuEntriesIn: aTool [ ^#() ]
  "panneau du détail dans l'outil : #(vue à placer, vue à focaliser) ; par défaut la description en
   lecture seule, ou un éditeur pour un nœud textuel"
  detailPaneIn: aTool [
    | editor fields view |
    self isTextual ifTrue: [
      editor := EditorView new.
      editor text: self detailText.
      editor onChange: [:x | aTool changeText: [self detailText: x text]. aTool tree refreshNode: self].
      ^Array with: editor with: editor].
    self detailFields isNil ifFalse: [
      fields := FieldView new tool: aTool fields: self detailFields.
      ^Array with: fields with: fields].
    view := TextView new readOnly: true; yourself.
    view text: self outlineDetail.
    ^Array with: view with: view
  ]
  progressField [ | p | p := self progress. ^(p at: 2) = 0 ifTrue: [#()] ifFalse: [Array with: (Array with: 'Progression' with: (p at: 1) printString , ' / ' , (p at: 2) printString with: nil)] ]
  progressSuffix [ | p | p := self progress. ^(p at: 2) = 0 ifTrue: [''] ifFalse: [' ' , self progressString] ]
]
Section extend [
  detailFields [ ^(Array with: (Array with: 'Section' with: self title with: #rename)) , self progressField ]
  outlineLabel [ ^self title , self progressSuffix ]
  outlineDetail [
    | p |
    p := self progress.
    ^'Section : ' , self title , (String with: (Character value: 10)) ,
      'Tâches et cases : ' , (p at: 1) printString , ' faites sur ' , (p at: 2) printString
  ]
]
Task extend [
  detailFields [
    | w |
    w := WriteStream on: (String new: 32).
    self tags do: [:t | w nextPutAll: t] separatedBy: [w space].
    ^{{'Tâche'. self title. #rename}.
      {'État'. self state , (self isComplete ifTrue: [' (fini)'] ifFalse: ['']). #cycle}.
      {'Priorité'. priority isNil ifTrue: ['aucune'] ifFalse: [priority printString]. #cyclePriority}.
      {'Échéance'. due isNil ifTrue: ['aucune'] ifFalse: [(due respondsTo: #longString) ifTrue: [due longString] ifFalse: [due displayString]]. #editDue}.
      {'Étiquettes'. w contents isEmpty ifTrue: ['aucune'] ifFalse: [w contents]. #editTags}} , self progressField
  ]
  menuEntriesIn: aTool [
    ^{'État suivant (Espace)' -> [aTool cycle].
      'État' -> (self workflow states collect: [:st | st asString -> [aTool setState: st]]).
      'Priorité' -> {'aucune' -> [aTool setPriority: nil]. '1' -> [aTool setPriority: 1]. '2' -> [aTool setPriority: 2]. '3' -> [aTool setPriority: 3]}.
      'Échéance… (e)' -> [aTool editDue].
      'Étiquettes… (:)' -> [aTool editTags]}
  ]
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
  menuEntriesIn: aTool [ ^{'Éditer le texte (Entrée)' -> [aTool editNode: self]} ]
  outlineLabel [ ^'¶ ' , self title ]
  isTextual [ ^true ]
  detailText [ ^self text ]
  detailText: aString [ self text: aString ]
  canRename [ ^false ]
]
Checklist extend [
  detailFields [ ^(Array with: (Array with: 'Liste' with: self title with: #rename)) , self progressField ]
  menuEntriesIn: aTool [ ^{'Ajouter une case (i)' -> [aTool insertKind: $I]} ]
  outlineLabel [ ^(self isComplete ifTrue: ['☑ '] ifFalse: ['☐ ']) , self title , self progressSuffix ]
]
CheckItem extend [
  detailFields [ ^{{'Case'. self label. #rename}. {'Cochée'. self isChecked ifTrue: ['oui'] ifFalse: ['non']. #cycle}} ]
  menuEntriesIn: aTool [ ^{'Cocher / décocher (Espace)' -> [aTool cycle]} ]
  outlineLabel [ ^(self isChecked ifTrue: ['[x] '] ifFalse: ['[ ] ']) , self label ]
  rename: aString [ self label: aString ]
  canRename [ ^true ]
]
OutlineTable extend [
  outlineLabel [ ^'▦ ' , (self title isEmpty ifTrue: ['tableau'] ifFalse: [self title]) , ' (' , self width printString , '×' , self height printString , ')' ]
  "grille alignée"
  outlineDetail [
    | widths s cell texts |
    texts := self displayTexts.
    widths := (1 to: self width) collect: [:c | texts inject: 0 into: [:m :r | m max: (Utf8 columnsOf: (r at: c))]].
    s := WriteStream on: (String new: 128).
    texts doWithIndex: [:r :i |
      s nextPutAll: '| '.
      r doWithIndex: [:v :c |
        cell := v.
        s nextPutAll: cell; nextPutAll: (String new: (widths at: c) - (Utf8 columnsOf: cell) withAll: $ ); nextPutAll: (c < r size ifTrue: [' | '] ifFalse: [' |'])].
      i < self height ifTrue: [s nl]].
    ^s contents
  ]
  cellText: v [ ^v isNil ifTrue: [''] ifFalse: [v displayString] ]
  "formules : une cellule dont le texte commence par = est une formule du tableur (99-sheet.st),
   A1 étant la cellule en haut à gauche (l'en-tête) ; le tableau est calculé par une feuille, avec
   la confiance du plan (plan non sûr : formules sans autorité) et une limite de temps"
  hasFormulas [ ^self rows anySatisfy: [:r | r anySatisfy: [:v | (Sheet formulaOf: v) notNil]] ]
  computedSheet [
    | s |
    s := Sheet new.
    s timeLimitMs: 500.
    s trusted: (self outline isNil or: [self outline isTrusted]).
    ^s loadRows: self rows
  ]
  "texte affiché de chaque cellule (formules calculées)"
  displayTexts [
    | s |
    self hasFormulas ifFalse: [^self rows collect: [:r | r collect: [:v | self cellText: v]]].
    s := self computedSheet.
    ^(1 to: self height) collect: [:r | (1 to: self width) collect: [:c | s textAtRow: r column: c]]
  ]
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
  detailFields [
    | n |
    n := self resolve.
    ^{{'Lien'. self label. #rename}.
      {'Cible'. self isInternal
        ifTrue: [n isNil ifTrue: ['nœud absent (' , target printString , ')'] ifFalse: [n outlineLabel]]
        ifFalse: [self isPlanLink ifTrue: [self planTargetLabel] ifFalse: [target displayString]]. #followLink}}
  ]
  menuEntriesIn: aTool [ ^{'Aller à la cible' -> [aTool followLink]} ]
  outlineLabel [ ^'→ ' , self label ]
  outlineDetail [
    | n |
    self isPlanLink ifTrue: [^'Lien vers ' , self planTargetLabel].
    self isInternal ifFalse: [^'Lien vers le fichier ' , target displayString].
    n := self resolve.
    ^'Lien vers ' , (n isNil ifTrue: ['un nœud absent (' , target printString , ')'] ifFalse: [n outlineLabel])
  ]
  rename: aString [ label := aString ]
  canRename [ ^true ]
  "cible d'un lien entre plans : le nœud et son plan, ou ce qui manque"
  planTargetLabel [
    | n a |
    n := self resolvePlan.
    a := self planAddress.
    ^(n isNil or: [a isNil])
      ifTrue: [target , ' (absent ou base indisponible)']
      ifFalse: [n outlineLabel , ' — ' , (a at: 1) , ' : ' , n outline title]
  ]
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

  "clic droit : sélectionne (le menu suit) ; clic sur ▸ / ▾ : plier / déplier"
  handleMouse: m [
    | i n indent |
    (m isPress and: [m isLeft not and: [m isWheel not]]) ifTrue: [
      i := top + m y + 1.
      i <= items size ifTrue: [self selection: i].
      ^true].
    (m isPress and: [m isLeft]) ifTrue: [
      i := top + m y + 1.
      i <= items size ifTrue: [
        n := items at: i.
        indent := (n depth - 1 max: 0) * 2.
        (n hasChildren and: [m x between: indent and: indent + 1]) ifTrue: [
          self selection: i.
          (self isFolded: n) ifTrue: [self unfold: n] ifFalse: [self fold: n].
          ^true]]].
    ^super handleMouse: m
  ]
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

"détail en formulaire : une ligne par champ #(libellé texte action) ; Entrée ou clic sur le champ
 sélectionné = son action (sélecteur unaire de l'outil)"
ListView subclass: FieldView [
  | tool |
  tool: anOutlineTool fields: anArray [
    tool := anOutlineTool.
    self displayBlock: [:f | | l |
      l := f at: 1.
      ' ' , l , (String new: (12 - (Utf8 columnsOf: l) max: 1) withAll: $ ) , (f at: 2) , ((f at: 3) isNil ifTrue: [''] ifFalse: ['  ›'])].
    self onOpen: [:f | (f at: 3) isNil ifFalse: [tool perform: (f at: 3)]].
    self items: anArray.
    self selection: 1
  ]
  fields [ ^items ]
  restoreFrom: aFieldView [ self selection: aFieldView selection ]
  handleKey: ev [
    "les lettres ne sautent pas aux champs : elles restent aux raccourcis de l'outil (comme dans l'arbre)"
    ((Key isPlain: ev) and: [(Key code: ev) > 32 and: [(Key code: ev) < 127]]) ifTrue: [^false].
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
      (tool isModified ifTrue: [' · modifié'] ifFalse: ['']) ,
      (o isTrusted ifTrue: [''] ifFalse: [' · non fiable']) , ' · ? aide'.
    c text: ' ' , tool pathString x: 0 y: 0 width: (c width - (Utf8 columnsOf: right) - 1 max: 0) attr: t status.
    c text: right x: (c width - (Utf8 columnsOf: right) max: 0) y: 0 attr: t status
  ]
]

Application subclass: OutlineTool [
  | window tree detail pane detailNode split body status outline path history savedVersion textDirty
    base textProcess textTimer subscription |
  "sélecteur → description (aide)"
  Labels := nil.
  "outils ouverts (retirés à la fermeture de leur fenêtre)"
  Open := nil.
  OutlineTool class >> openTools [ ^Open ifNil: [Open := OrderedCollection new] ]
  "genres de nœuds insérables : caractère → Association (libellé -> bloc qui crée le nœud) ; la
   majuscule insère comme dernier enfant"
  NodeKinds := nil.
  OutlineTool class >> appName [ ^'Plans' ]
  OutlineTool class >> appDescription [ ^'plans en arbre : tâches, notes, listes, tableaux, code' ]
  OutlineTool class >> appCategory [ ^'Organisation' ]
  "commandes de l'arbre (et du formulaire du détail) : actions dont le nom est le sélecteur de l'outil"
  OutlineTool class >> treeCommands [ ^#(#cycle #cyclePriority #editDue #editTags #removeNode #moveUp #moveDown #demote #promote #showHelp) ]
  OutlineTool class >> defineActions: a [
    | tree act |
    super defineActions: a.
    tree := [:t | t treeFocused].
    act := [:n :l :cat :blk | (a name: n label: l do: blk) category: cat; yourself].
    act value: #newWindow value: 'Nouveau' value: 'Fichier' value: [:t | t newWindow].
    act value: #open value: 'Ouvrir…' value: 'Fichier' value: [:t | t open].
    act value: #save value: 'Enregistrer' value: 'Fichier' value: [:t | t save].
    act value: #saveAs value: 'Enregistrer sous…' value: 'Fichier' value: [:t | t saveAs].
    (act value: #undo value: 'Annuler' value: 'Édition' value: [:t | t undo]) enabled: [:t | t textFocused not].
    (act value: #redo value: 'Rétablir' value: 'Édition' value: [:t | t redo]) enabled: [:t | t textFocused not].
    act value: #rename value: 'Renommer le nœud' value: 'Édition' value: [:t | t rename].
    act value: #evaluateCode value: 'Évaluer le bloc de code' value: 'Édition' value: [:t | t evaluateCode].
    self treeCommands do: [:sel |
      (act value: sel value: (self commandLabels at: sel ifAbsent: [sel]) value: 'Nœud' value: [:t | t perform: sel])
        enabled: (sel == #showHelp ifTrue: [nil] ifFalse: [tree])].
    (act value: #toggleAll value: 'Tout plier / déplier' value: 'Affichage' value: [:t | t tree toggleAll]) enabled: tree.
    act value: #agenda value: 'Agenda du plan' value: 'Affichage' value: [:t | t agenda].
    act value: #showSource value: 'Voir le source' value: 'Affichage' value: [:t | t showSource].
    act value: #renameOutline value: 'Titre du plan…' value: 'Plan' value: [:t | t renameOutline].
    act value: #evaluateAll value: 'Évaluer tout le code du plan' value: 'Plan' value: [:t | t evaluateAll].
    act value: #presentOutline value: 'Présenter ce plan' value: 'Plan' value: [:t | t presentOutline]
  ]
  OutlineTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('Ctrl-N' #newWindow) #('Ctrl-O' #open) #('Ctrl-S' #save) #('F12' #saveAs) #('Ctrl-Z' #undo) #('Ctrl-Y' #redo)
      #('Ctrl-R' #rename) #('Ctrl-D' #evaluateCode) #('Space' #cycle) #('p' #cyclePriority) #('e' #editDue)
      #(':' #editTags) #('d' #removeNode) #('Delete' #removeNode) #('Shift-Up' #moveUp) #('Shift-Down' #moveDown)
      #('Shift-Right' #demote) #('Shift-Left' #promote) #('?' #showHelp) #('Shift-Tab' #toggleAll))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  "liaisons ajoutées par l'utilisateur : événement (Key) → sélecteur d'une commande"
  OutlineTool class >> bind: anEvent to: aSelector [
    (self actions includes: aSelector) ifFalse: [
      ((self actions add: (Action name: aSelector label: (self commandLabels at: aSelector ifAbsent: [aSelector asString])
        do: [:t | t perform: aSelector])) category: 'Nœud'; yourself) enabled: [:t | t treeFocused]].
    self keymap bind: (KeyChord fromEvent: anEvent) to: aSelector
  ]
  OutlineTool class >> unbind: anEvent [ self keymap unbind: (KeyChord fromEvent: anEvent) ]
  "plan vide ; sans base de plans dans le registre et avec des plans dans le répertoire courant :
   propose de les importer dans une nouvelle base « plans » (~/.st/plans/plans)"
  start [
    | files |
    self openIn: desktop outline: (Outline title: 'Sans titre').
    PlanBases current names isEmpty ifFalse: [^desktop message: 'Ctrl-O : plans des bases'].
    files := [OutlineTool outlineFilesIn: Fs cwd] on: Error do: [:e | #()].
    files isEmpty ifTrue: [^self].
    desktop confirm: 'Importer les ' , files size printString , ' plan(s) du répertoire dans une base « plans » ?' then: [:ok |
      ok ifTrue: [self importFirstBase]]
  ]
  "fichiers de plans (*.st qui commencent par « Outline title: ») d'un répertoire"
  OutlineTool class >> outlineFilesIn: aDir [
    | d |
    d := Fs absolute: aDir.
    ^((Fs names: d) select: [:n | n endsWith: '.st'])
      inject: OrderedCollection new into: [:r :n | | p |
        p := d = '/' ifTrue: ['/' , n] ifFalse: [d , '/' , n].
        (Agenda isOutlineFile: p) ifTrue: [r add: p].
        r]
  ]
  importFirstBase [
    | b r |
    b := [PlanBases current create: 'plans' in: (Fs expand: '~/.st/plans/plans')] on: PlanBaseError do: [:e | ^desktop message: e messageText].
    r := b importDirectory: Fs cwd.
    desktop message: (r at: 1) size printString , ' plan(s) importé(s) dans la base plans' ,
      ((r at: 2) isEmpty ifTrue: [''] ifFalse: [', ' , (r at: 2) size printString , ' refusé(s)']).
    (r at: 1) isEmpty ifFalse: [self openPlan: (b numberOf: (r at: 1) first) in: b]
  ]
  tree [ ^tree ]
  treeFocused [ ^window focusView == tree or: [window focusView isKindOf: FieldView] ]
  textFocused [ ^window focusView isKindOf: TextView ]
  OutlineTool class >> nodeKinds [ ^NodeKinds ifNil: [NodeKinds := self defaultNodeKinds] ]
  OutlineTool class >> addNodeKind: aCharacter label: aString maker: aBlock [
    self nodeKinds at: aCharacter put: aString -> aBlock
  ]
  OutlineTool class >> defaultNodeKinds [
    | k |
    k := Dictionary new.
    k at: $t put: 'tâche' -> [Task title: ''].
    k at: $s put: 'section' -> [Section title: ''].
    k at: $n put: 'note' -> [Note text: ''].
    k at: $c put: 'liste' -> [Checklist title: ''].
    k at: $i put: 'case' -> [CheckItem label: '' checked: false].
    k at: $k put: 'code' -> [CodeBlock source: '' language: #smalltalk].
    k at: $x put: 'tableau' -> [OutlineTable rows: #(#('' '') #('' ''))].
    ^k
  ]
  OutlineTool class >> openIn: aDesktop [ ^self openIn: aDesktop outline: (Outline title: 'Sans titre') ]
  OutlineTool class >> openIn: aDesktop outline: anOutline [ ^self runNew: [:app | app openIn: aDesktop outline: anOutline] in: aDesktop ]
  "chemin relatif au répertoire courant du processus appelant ; un fichier absent donne un plan vide"
  OutlineTool class >> openIn: aDesktop file: aPath [
    | p |
    p := Fs absolute: aPath.
    ^self runNew: [:app | (app openIn: aDesktop outline: (Outline title: 'Sans titre')) loadFile: p; yourself] in: aDesktop
  ]
  "plan n° aNumber d'une base (chargé par le processus de l'outil : la session de la base est
   celle de ce processus)"
  OutlineTool class >> openIn: aDesktop base: aPlanBase number: aNumber [
    ^self runNew: [:app | app openIn: aDesktop base: aPlanBase number: aNumber] in: aDesktop
  ]
  "nouveau plan rangé dans la base"
  OutlineTool class >> openIn: aDesktop base: aPlanBase title: aString [
    ^self runNew: [:app | | o |
      o := Outline title: aString.
      app openIn: aDesktop base: aPlanBase number: (aPlanBase add: o)] in: aDesktop
  ]
  "outil déjà ouvert sur ce plan de cette base (nil sinon)"
  OutlineTool class >> toolFor: aPlanBase number: aNumber in: aDesktop [
    ^self openTools detect: [:t | t desktop == aDesktop and: [t base == aPlanBase and: [t number = aNumber]]] ifNone: [nil]
  ]
  openIn: aDesktop base: aPlanBase number: aNumber [
    | o |
    o := aPlanBase loadedOutlineAt: aNumber.
    o isNil ifTrue: [^PlanBaseError signal: 'plan absent de la base ' , aPlanBase name , ' : n° ' , aNumber printString].
    base := aPlanBase.
    self openIn: aDesktop outline: o.
    self subscribe.
    window onClose: [:w | self class openTools remove: self ifAbsent: [nil]. self unsubscribe].
    self updateTitle.
    ^self
  ]
  "avis des modifications faites ailleurs (agenda, autre outil, code) : plan relu"
  subscribe [
    self unsubscribe.
    base isNil ifFalse: [subscription := base subscribe: self do: [:n | self baseChanged]]
  ]
  unsubscribe [ (subscription notNil and: [base notNil]) ifTrue: [base unsubscribe: subscription]. subscription := nil ]
  "(pendant une frappe ou une transaction de l'outil : relu plus tard, par la validation)"
  baseChanged [
    (base isNil or: [base isOpen not]) ifTrue: [^self].
    (textProcess notNil or: [self db inTransaction]) ifTrue: [^self].
    self reloadFromBase
  ]
  openIn: aDesktop outline: anOutline [
    self attachTo: aDesktop.
    outline := anOutline.
    history := OutlineHistory new.
    savedVersion := 0.
    textDirty := false.
    tree := OutlineView new.
    tree onSelect: [:n | self showDetail: n].
    tree onOpen: [:n | self editNode: n].
    detail := TextView new readOnly: true; yourself.
    split := SplitView horizontal: (Array with: tree with: detail).
    status := OutlineStatus new tool: self.
    body := SplitView vertical: (Array with: split with: status).
    body weights: #(1 -1).
    window := self open: body title: 'Plan'.
    window onKey: [:ev | self handleKey: ev].
    window menuBlock: [self menuEntries].
    window closeGuard: [:close | self flushText. self confirmDiscardThen: close].
    window dirtyBlock: [self isModified].
    window onClose: [:w | self class openTools remove: self ifAbsent: [nil]].
    self class openTools add: self.
    window focusView: tree.
    self setOutline: anOutline.
    ^self
  ]
  window [ ^window ]
  desktop [ ^desktop ]
  tree [ ^tree ]
  detail [ ^detail ]
  outline [ ^outline ]
  path [ ^path ]
  selectedNode [ ^tree selectedItem ]
  history [ ^history ]
  "plan d'une base : enregistré au fil des modifications (jamais « modifié »)"
  isModified [ base isNil ifFalse: [^false]. ^textDirty or: [history version ~= savedVersion] ]
  base [ ^base ]
  "numéro du plan dans sa base (nil : plan de fichier)"
  number [ ^base isNil ifTrue: [nil] ifFalse: [base numberOf: outline] ]
  isSilentResult [ ^true ]
  pathString [
    base isNil ifFalse: [^'base ' , base name , ' · plan n° ' , self number printString].
    ^path isNil ifTrue: ['Sans titre'] ifFalse: [path]
  ]
  updateTitle [
    window title: 'Plan : ' , outline title , (outline isTrusted ifTrue: [''] ifFalse: [' (non fiable)']) ,
      (self isModified ifTrue: [' *'] ifFalse: [''])
  ]
  "confiance du plan (session seulement : un fichier relu n'est jamais fiable)"
  trustEntry [
    ^outline isTrusted
      ifTrue: ['Retirer la confiance au plan' -> [self changing: [outline trusted: false] touching: #(). self updateTitle. desktop invalidate]]
      ifFalse: ['Faire confiance au plan…' -> [self trustOutline]]
  ]
  trustOutline [
    desktop confirm: 'Faire confiance à ce plan ? Son code s''exécutera dans la session' then: [:ok |
      ok ifTrue: [self changing: [outline trusted: true] touching: #(). self updateTitle.
        desktop message: (base isNil ifTrue: ['Plan fiable (pour cette session)'] ifFalse: ['Plan fiable']). desktop invalidate]]
  ]
  "modification hors historique (texte d'une note ou d'un code : annulé par son éditeur)"
  markDirty [ textDirty := true. self updateTitle ]

  "--- plan d'une base (99-outlinebase.st) : toute modification est une transaction de la session
   du processus de l'outil. La frappe dans une note ou un code ouvre une transaction gardée
   ouverte (une seule pour une suite de frappes) : elle est validée par la modification suivante,
   un changement de sélection, l'enregistrement, la fermeture, ou après TextCommitMs sans frappe
   (minuterie, quand l'outil a son processus)"
  TextCommitMs := 1000.
  OutlineTool class >> textCommitMs [ ^TextCommitMs ]
  OutlineTool class >> textCommitMs: n [ TextCommitMs := n ]
  db [ ^base isNil ifTrue: [nil] ifFalse: [base db] ]
  "aBlock modifie le plan : dans une transaction pour un plan de base (le texte en cours d'abord) ;
   nodes : les nœuds changés (index des tâches), nil = tout le plan"
  changing: aBlock [ ^self changing: aBlock touching: nil ]
  changing: aBlock touching: nodes [
    | r |
    base isNil ifTrue: [^aBlock value].
    self flushText.
    r := nil.
    "le gestionnaire rend d'abord la main (le commit tient encore son verrou), puis le plan est relu"
    ([r := PlanBase origin: self do: [base update: outline touching: nodes do: aBlock]. true] on: CommitConflict do: [:e | e return: false])
      ifFalse: [
        desktop message: 'Conflit : le plan a changé ailleurs, modification annulée'.
        self reloadFromBase.
        ^nil].
    ^r
  ]
  "identifiants des nœuds ajoutés (attribués dans la transaction)"
  assignIds [ outline allDo: [:n | n rawId isNil ifTrue: [n id]] ]
  "frappe dans un texte du détail : transaction gardée ouverte"
  changeText: aBlock [
    base isNil ifTrue: [aBlock value. ^self markDirty].
    textProcess isNil ifTrue: [
      self db inTransaction ifFalse: [self db begin].
      textProcess := Processor activeProcess].
    aBlock value.
    self scheduleTextCommit
  ]
  isTextPending [ ^textProcess notNil ]
  scheduleTextCommit [
    (self isAsync and: [TextCommitMs notNil]) ifFalse: [^self].
    textTimer isNil ifFalse: [textTimer cancel].
    textTimer := desktop after: TextCommitMs do: [textTimer := nil. self flushText]
  ]
  "valide la frappe en cours (rien si elle a été ouverte par un autre processus)"
  flushText [
    textProcess isNil ifTrue: [^self].
    textProcess == Processor activeProcess ifFalse: [^self].
    textProcess := nil.
    textTimer isNil ifFalse: [textTimer cancel. textTimer := nil].
    self db inTransaction ifTrue: [
      ([PlanBase origin: self do: [self db commit]. true] on: CommitConflict do: [:e | e return: false]) ifFalse: [
        self db inTransaction ifTrue: [self db abort].
        desktop message: 'Conflit : le texte a changé ailleurs, frappe annulée'.
        self reloadFromBase]]
  ]
  "plan relu depuis la base (après un conflit, ou s'il a été changé ailleurs)"
  reloadFromBase [
    | n sel |
    base isNil ifTrue: [^self].
    n := self number.
    sel := self selectedNode.
    self db inTransaction ifFalse: [self db refresh].
    (n notNil and: [(base outlineAt: n) notNil]) ifFalse: [^desktop message: 'Plan retiré de la base'].
    tree refresh.
    tree refreshLabels.
    (sel notNil and: [sel outline == outline]) ifTrue: [tree selectNode: sel].
    self showDetail: tree selectedItem.
    self updateTitle
  ]
  markSaved [ textDirty := false. savedVersion := history version. self updateTitle ]
  setOutline: anOutline [
    outline := anOutline.
    history clear.
    savedVersion := 0.
    textDirty := false.
    tree outline: anOutline.
    self showDetail: tree selectedItem.
    self updateTitle.
    desktop invalidate
  ]

  "--- détail : panneau choisi par le nœud (detailPaneIn: → #(panneau vue-à-focaliser)) ; un
   nouveau panneau pour le même nœud reprend l'état de l'ancien (restoreFrom:) et son focus"
  pane [ ^pane ]
  showDetail: aNode [
    | r old same hadFocus |
    old := detail.
    same := aNode notNil and: [aNode == detailNode].
    same ifFalse: [self flushText].
    hadFocus := old notNil and: [window focusView == old].
    r := aNode isNil
      ifTrue: [| v | v := TextView new readOnly: true; yourself. v text: '(plan vide)'. Array with: v with: v]
      ifFalse: [aNode detailPaneIn: self].
    pane := r at: 1.
    detail := r at: 2.
    detailNode := aNode.
    (same and: [old notNil and: [(old class == detail class) and: [detail respondsTo: #restoreFrom:]]]) ifTrue: [detail restoreFrom: old].
    split setViews: (Array with: tree with: pane) orientation: #horizontal.
    split weights: #(1 1).
    (same and: [hadFocus]) ifTrue: [window focusView: detail].
    desktop invalidate
  ]
  "Entrée : éditer le détail (nœud textuel ou à panneau éditable), ou renommer"
  editNode: aNode [
    aNode isNil ifTrue: [^self].
    aNode hasEditableDetail ifTrue: [^window focusView: detail].
    self rename
  ]
  rename [
    | n |
    n := self selectedNode.
    n isNil ifTrue: [^self].
    n canRename ifFalse: [^desktop message: 'Ce nœud se modifie dans le détail'].
    desktop prompt: 'Titre :' initial: n title then: [:s | self run: (n editSet: #rename: get: #title to: s)]
  ]
  renameOutline [
    desktop prompt: 'Titre du plan :' initial: outline title then: [:s | self run: (outline editSet: #title: get: #title to: s)]
  ]

  "--- modifications annulables : exécutées par l'historique, puis arbre, sélection et détail à jour"
  run: anEdit [
    anEdit isNil ifTrue: [^desktop message: 'Impossible ici'].
    base isNil ifTrue: [history run: anEdit. ^self afterEdit: anEdit focus].
    (self changing: [history run: anEdit] touching: anEdit touchedNodes) isNil ifTrue: [history forgetLast: anEdit. ^self].
    self afterEdit: anEdit focus
  ]
  afterEdit: aNode [
    tree refresh.
    tree refreshLabels.
    aNode isNil ifFalse: [tree selectNode: aNode].
    self showDetail: tree selectedItem.
    self updateTitle
  ]
  undo [
    | e |
    history canUndo ifFalse: [^desktop message: 'Rien à annuler'].
    e := self changing: [history undo] touching: history nextUndo touchedNodes.
    e isNil ifTrue: [^self].
    self afterEdit: e undoFocus
  ]
  redo [
    | e |
    history canRedo ifFalse: [^desktop message: 'Rien à rétablir'].
    e := self changing: [history redo] touching: history nextRedo touchedNodes.
    e isNil ifTrue: [^self].
    self afterEdit: e focus
  ]
  "nouveau nœud du genre aCharacter (majuscule : dernier enfant de la sélection) ; une case
   ajoutée sur une liste en devient l'enfant ; titre demandé d'abord (Échap : rien n'est ajouté),
   texte édité ensuite pour une note ou du code"
  insertKind: aCharacter [
    | kind child node sel edit |
    kind := self class nodeKinds at: aCharacter asLowercase ifAbsent: [nil].
    kind isNil ifTrue: [^nil].
    child := aCharacter isUppercase.
    node := kind value value.
    sel := self selectedNode.
    (node isCheckItem and: [sel notNil and: [sel isChecklist]]) ifTrue: [child := true].
    edit := sel isNil
      ifTrue: [outline editAppend: node]
      ifFalse: [child ifTrue: [sel editAppend: node] ifFalse: [sel editInsertAfter: node]].
    node isTextual ifTrue: [self run: edit. ^window focusView: detail].
    node canRename ifFalse: [^self run: edit].
    desktop prompt: 'Titre (' , kind key , ') :' initial: '' then: [:s | node rename: s. self run: edit]
  ]
  "tâche : état suivant ; case : cocher / décocher"
  cycle [
    | n |
    n := self selectedNode.
    n isNil ifTrue: [^self].
    n isTask ifTrue: [^self run: n editAdvance].
    n isCheckItem ifTrue: [^self run: n editToggle].
    desktop message: 'Espace : état d''une tâche ou case à cocher'
  ]
  cyclePriority [
    | n |
    n := self selectedNode.
    (n notNil and: [n isTask]) ifFalse: [^desktop message: 'Priorité : seulement pour une tâche'].
    self run: n editCyclePriority
  ]
  editDue [
    | n |
    n := self selectedNode.
    (n notNil and: [n isTask]) ifFalse: [^desktop message: 'Échéance : seulement pour une tâche'].
    desktop prompt: 'Échéance (AAAA-MM-JJ, vide = aucune) :' initial: (n due isNil ifTrue: [''] ifFalse: [n due displayString]) then: [:s | | d |
      s trimSeparators isEmpty
        ifTrue: [self run: (n editSet: #due: get: #due to: nil)]
        ifFalse: [
          d := Date fromString: s.
          d isNil
            ifTrue: [desktop message: 'Date invalide : ' , s]
            ifFalse: [self run: (n editSet: #due: get: #due to: d)]]]
  ]
  editTags [
    | n w |
    n := self selectedNode.
    (n notNil and: [n isTask]) ifFalse: [^desktop message: 'Étiquettes : seulement pour une tâche'].
    w := WriteStream on: (String new: 32).
    n tags do: [:t | w nextPutAll: t] separatedBy: [w space].
    desktop prompt: 'Étiquettes (séparées par des blancs) :' initial: w contents then: [:s |
      self run: (n editSet: #tags: get: #tags to: (s substrings collect: [:x | x asSymbol]) asArray)]
  ]
  removeNode [ self selectedNode isNil ifFalse: [self run: self selectedNode editRemove] ]
  moveUp [ self selectedNode isNil ifFalse: [self run: self selectedNode editMoveUp] ]
  moveDown [ self selectedNode isNil ifFalse: [self run: self selectedNode editMoveDown] ]
  demote [ self selectedNode isNil ifFalse: [self run: self selectedNode editDemote] ]
  promote [ self selectedNode isNil ifFalse: [self run: self selectedNode editPromote] ]

  "menu de la fenêtre (clic droit, F10) : actions de la grille (si elle a le focus), du nœud
   (selon son genre : menuEntriesIn:), ajout, déplacement, affichage, plan"
  menuEntries [
    | r n |
    r := OrderedCollection new.
    n := self selectedNode.
    ((detail isKindOf: TableView) and: [window focusView == detail]) ifTrue: [r addAll: (self tableEntriesFor: detail)].
    n isNil ifFalse: [
      r addAll: (n menuEntriesIn: self).
      n canRename ifTrue: [r add: 'Renommer… (Ctrl-R)' -> [self rename]]].
    r add: 'Ajouter après' -> (self addEntriesAsChild: false).
    n isNil ifFalse: [
      r add: 'Ajouter dans' -> (self addEntriesAsChild: true).
      r add: 'Déplacer' -> {'Monter (Maj-↑)' -> [self moveUp]. 'Descendre (Maj-↓)' -> [self moveDown].
        'Sous le précédent (Maj-→)' -> [self demote]. 'Au niveau du parent (Maj-←)' -> [self promote]}.
      r add: 'Supprimer (d)' -> [self removeNode]].
    r add: 'Annuler (Ctrl-Z)' -> [self undo].
    r add: 'Rétablir (Ctrl-Y)' -> [self redo].
    r add: 'Affichage' -> {'Plier / déplier (Tab)' -> [tree toggleFold]. 'Tout plier / déplier (Maj-Tab)' -> [tree toggleAll].
      'Agenda du plan' -> [self agenda]. 'Voir le source' -> [self showSource]}.
    r add: 'Plan' -> {'Nouveau (Ctrl-N)' -> [self newWindow]. 'Ouvrir… (Ctrl-O)' -> [self open].
      'Enregistrer (Ctrl-S)' -> [self save]. 'Enregistrer sous… (F12)' -> [self saveAs].
      'Titre du plan…' -> [self renameOutline]. 'Évaluer tout le code du plan' -> [self evaluateAll].
      'Bases' -> (self openEntries , {'Ranger dans la base' -> self moveEntries. 'Importer un fichier' -> self importEntries}).
      'Exporter' -> self exportEntries.
      self trustEntry}.
    r add: 'Aide des touches (?)' -> [self showHelp].
    r add: 'Fermer (F4)' -> [desktop close: window].
    ^r asArray
  ]
  "genres insérables (triés par lettre) : après la sélection, ou comme dernier enfant"
  addEntriesAsChild: aBoolean [
    | keys |
    keys := (self class nodeKinds keys sortedCopyBy: [:a :b | a value <= b value]).
    ^keys collect: [:ch | | k |
      k := aBoolean ifTrue: [ch asUppercase] ifFalse: [ch].
      ((self class nodeKinds at: ch) key , ' (' , (String with: k) , ')') -> [self insertKind: k]]
  ]
  setState: aSymbol [
    | n |
    n := self selectedNode.
    (n notNil and: [n isTask]) ifTrue: [self run: (n editSet: #rawState: get: #rawState to: aSymbol)]
  ]
  setPriority: anInteger [
    | n |
    n := self selectedNode.
    (n notNil and: [n isTask]) ifTrue: [self run: (n editSet: #priority: get: #priority to: anInteger)]
  ]
  "lien : sélectionne le nœud visé, ou ouvre le fichier (plan ou texte)"
  followLink [
    | n t p |
    n := self selectedNode.
    (n notNil and: [n isLink]) ifFalse: [^desktop message: 'Pas un lien'].
    n isPlanLink ifTrue: [^self followPlanLink: n].
    n isInternal ifTrue: [
      t := n resolve.
      t isNil ifTrue: [^desktop message: 'Cible absente'].
      tree selectNode: t.
      window focusView: tree.
      ^self].
    p := Fs absolute: n target.
    ((p endsWith: '.st') and: [Agenda isOutlineFile: p])
      ifTrue: [OutlineTool openIn: desktop file: p]
      ifFalse: [TextEditor openIn: desktop file: p]
  ]

  "lien vers un nœud d'un plan rangé : outil ouvert (ou activé) sur son plan, nœud choisi"
  followPlanLink: aLink [
    | a b k tool node |
    a := aLink planAddress.
    a isNil ifTrue: [^desktop message: 'Lien de plan invalide : ' , aLink target].
    b := [PlanBases named: (a at: 1)] on: PlanBaseError do: [:e | ^desktop message: e messageText].
    k := a at: 2.
    (b outlineAt: k) isNil ifTrue: [^desktop message: 'Plan absent : ' , aLink target].
    tool := OutlineTool toolFor: b number: k in: desktop.
    tool isNil
      ifTrue: [tool := OutlineTool openIn: desktop base: b number: k]
      ifFalse: [desktop activate: tool window].
    tool isNil ifTrue: [^self].
    tool post: [
      node := tool outline nodeWithId: (a at: 3).
      node isNil
        ifTrue: [desktop message: 'Nœud absent : ' , aLink target]
        ifFalse: [tool tree selectNode: node. tool showDetail: node]]
  ]

  "--- aide : touches générées depuis la keymap, les genres de nœuds et les touches fixes"
  OutlineTool class >> commandLabels [
    ^Labels ifNil: [Labels := Dictionary new
      at: #cycle put: 'état suivant / cocher';
      at: #cyclePriority put: 'priorité (aucune, 1, 2, 3)';
      at: #editDue put: 'échéance (AAAA-MM-JJ)';
      at: #editTags put: 'étiquettes';
      at: #removeNode put: 'supprimer le nœud';
      at: #moveUp put: 'monter';
      at: #moveDown put: 'descendre';
      at: #demote put: 'sous le frère précédent';
      at: #promote put: 'au niveau du parent';
      at: #undo put: 'annuler';
      at: #redo put: 'rétablir';
      at: #showHelp put: 'cette aide';
      yourself]
  ]
  OutlineTool class >> label: aString for: aSelector [ self commandLabels at: aSelector put: aString ]
  OutlineTool class >> keyName: ev [
    | c s |
    c := Key code: ev.
    s := WriteStream on: (String new: 16).
    (Key ctrl: ev) ifTrue: [s nextPutAll: 'Ctrl-'].
    (Key alt: ev) ifTrue: [s nextPutAll: 'Alt-'].
    (Key shift: ev) ifTrue: [s nextPutAll: 'Maj-'].
    s nextPutAll: (c = 32 ifTrue: ['Espace'] ifFalse: [
      c = Key delete ifTrue: ['Suppr'] ifFalse: [
      c = Key up ifTrue: ['↑'] ifFalse: [c = Key down ifTrue: ['↓'] ifFalse: [
      c = Key right ifTrue: ['→'] ifFalse: [c = Key left ifTrue: ['←'] ifFalse: [
      c = Key enter ifTrue: ['Entrée'] ifFalse: [c = Key tab ifTrue: ['Tab'] ifFalse: [
      c < 128 ifTrue: [(Key ctrl: ev) ifTrue: [String with: (Character value: c) asUppercase] ifFalse: [String with: (Character value: c)]]
        ifFalse: [c printString]]]]]]]]]).
    ^s contents
  ]
  helpText [
    | s nl line keys |
    nl := String with: (Character value: 10).
    s := WriteStream on: (String new: 1024).
    line := [:k :text | s nextPutAll: '  '; nextPutAll: k; nextPutAll: (String new: (16 - (Utf8 columnsOf: k) max: 1) withAll: $ ); nextPutAll: text; nextPutAll: nl].
    s nextPutAll: 'Arbre (et formulaire du détail)'; nextPutAll: nl.
    line value: 'Entrée' value: 'éditer le détail, ou renommer'.
    line value: 'Tab / Maj-Tab' value: 'plier / tout plier ou déplier'.
    line value: '→ / ←' value: 'déplier, premier enfant / replier, parent'.
    keys := OrderedCollection new.
    self keymap bindingsDo: [:seq :v | | sel |
      sel := (v isKindOf: Action) ifTrue: [v name] ifFalse: [v].
      (seq size = 1 and: [(self class commandLabels includesKey: sel) or: [self class treeCommands includes: sel]])
        ifTrue: [keys add: (OutlineTool keyName: seq chords first asEvent) -> sel]].
    (keys asArray sortedCopyBy: [:a :b | a key <= b key]) do: [:k |
      line value: k key value: (self class commandLabels at: k value ifAbsent: [k value])].
    s nextPutAll: nl; nextPutAll: 'Ajouter (après la sélection ; majuscule : comme dernier enfant)'; nextPutAll: nl.
    (self class nodeKinds keys sortedCopyBy: [:a :b | a value <= b value]) do: [:ch | line value: (String with: ch) value: (self class nodeKinds at: ch) key].
    s nextPutAll: nl; nextPutAll: 'Partout'; nextPutAll: nl.
    line value: 'Ctrl-N / Ctrl-O' value: 'nouveau plan / ouvrir'.
    line value: 'Ctrl-S / F12' value: 'enregistrer / enregistrer sous'.
    line value: 'Ctrl-R' value: 'renommer le nœud'.
    line value: 'Ctrl-D' value: 'évaluer le bloc de code'.
    line value: 'Clic droit, F10' value: 'menu du nœud et du plan'.
    s nextPutAll: nl; nextPutAll: 'Tableau (grille du détail)'; nextPutAll: nl.
    line value: 'flèches, Tab' value: 'changer de cellule'.
    line value: 'Entrée' value: 'modifier la cellule'.
    line value: 'o / O' value: 'ligne dessous / dessus'.
    line value: 'a / A' value: 'colonne à droite / à gauche'.
    line value: 'd / x' value: 'supprimer la ligne / la colonne'.
    s nextPutAll: nl; nextPutAll: 'Souris : clic = sélectionner (sur l''élément déjà sélectionné : éditer), clic sur ▸ / ▾ = plier, clic droit = menu'.
    ^s contents
  ]
  showHelp [
    | v w |
    v := TextView new readOnly: true; yourself.
    v text: self helpText.
    w := desktop open: v title: 'Aide des plans'.
    w focusView: v.
    ^w
  ]
  "les raccourcis sont des actions (defineKeys:) ; reste ici l'insertion par la lettre d'un genre de
   nœud (genres extensibles : addNodeKind:label:maker:), arbre ou formulaire focalisé"
  handleKey: ev [
    | c |
    c := Key code: ev.
    self treeFocused ifFalse: [^false].
    ((Key isPlain: ev) and: [c < 128 and: [self class nodeKinds includesKey: (Character value: c) asLowercase]])
      ifTrue: [self insertKind: (Character value: c). ^true].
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
    self markSaved.
    desktop message: 'Enregistré : ' , p.
    ^true
  ]
  "plan d'une base : la frappe en cours est validée (le reste l'est déjà) ; fichier : enregistré"
  save [
    base isNil ifTrue: [^self saveThen: []].
    self flushText.
    desktop message: 'Enregistré dans la base ' , base name
  ]
  saveThen: aBlock [
    path isNil ifTrue: [^self saveAsThen: aBlock].
    (self writeTo: path) ifTrue: [aBlock value]
  ]
  saveAs [ self saveAsThen: [] ]
  saveAsThen: aBlock [
    base isNil ifFalse: [^self exportFile].
    desktop chooseNewFile: 'Enregistrer le plan sous' initial: path then: [:p |
      (self writeTo: p) ifTrue: [aBlock value]]
  ]
  "plan d'une base : écrit en DSL dans un fichier (relisible par import:)"
  exportFile [
    self flushText.
    desktop chooseNewFile: 'Exporter le plan (DSL)' initial: outline title , '.st' then: [:p |
      [base export: outline to: p. desktop message: 'Exporté : ' , p] on: Error do: [:e | desktop message: 'Erreur : ' , e messageText]]
  ]
  "--- bases de plans : ouvrir, créer, déplacer, importer"
  "sous-menus : une entrée par base disponible, chacune avec ses plans"
  openEntries [
    ^(PlanBases current available collect: [:b |
      b name -> ((b numbers collect: [:k | | o |
        o := b outlineAt: k.
        (o title isEmpty ifTrue: ['(sans titre)'] ifFalse: [o title]) , '  n° ' , k printString -> [self openPlan: k in: b]]) asArray
        , {'+ Nouveau plan…' -> [self newPlanIn: b]})]) asArray
  ]
  openPlan: k in: aPlanBase [
    | t |
    t := OutlineTool toolFor: aPlanBase number: k in: desktop.
    t isNil ifFalse: [^desktop activate: t window].
    OutlineTool openIn: desktop base: aPlanBase number: k
  ]
  newPlanIn: aPlanBase [
    desktop prompt: 'Titre du nouveau plan (' , aPlanBase name , ') :' initial: '' then: [:s |
      OutlineTool openIn: desktop base: aPlanBase title: s]
  ]
  "Ctrl-O : menu des bases et de leurs plans (et des fichiers)"
  openBasesMenu [
    | entries |
    entries := self openEntries , {'Fichier…' -> [self openFileDialog]. 'Importer un fichier dans une base…' -> self importEntries}.
    desktop openMenu: entries atX: window bounds x + 2 y: window bounds y + 1
  ]
  importEntries [ ^(PlanBases current available collect: [:b | b name -> [self importInto: b]]) asArray ]
  importInto: aPlanBase [
    desktop chooseFile: 'Importer un plan dans ' , aPlanBase name in: nil filter: '*.st' then: [:p |
      [| o | o := aPlanBase import: p. self openPlan: (aPlanBase numberOf: o) in: aPlanBase]
        on: Error do: [:e | desktop message: 'Import refusé : ' , e messageText]]
  ]
  "déplace le plan vers une autre base (ou y range un plan de fichier) ; l'outil suit la copie"
  moveEntries [
    ^((PlanBases current available reject: [:b | b == base]) collect: [:b | b name -> [self moveTo: b]]) asArray
  ]
  moveTo: aPlanBase [
    | c |
    self flushText.
    [base isNil
      ifTrue: [c := outline. aPlanBase add: c]
      ifFalse: [c := base move: outline to: aPlanBase]] on: Error do: [:e | ^desktop message: 'Refusé : ' , e messageText].
    self unsubscribe.
    base := aPlanBase.
    path := nil.
    self subscribe.
    self setOutline: (aPlanBase outlineAt: (aPlanBase numberOf: c)).
    desktop message: 'Plan rangé dans la base ' , aPlanBase name
  ]
  open [ self openBasesMenu ]
  openFileDialog [
    self confirmDiscardThen: [
      desktop chooseFile: 'Ouvrir un plan' in: (path ifNotNil: [:p | Fs dirname: p]) filter: '*.st' then: [:p | self loadFile: p]]
  ]
  "Ctrl-N : nouveau plan dans la même base (plan d'une base), sinon un plan vide"
  newWindow [
    base isNil ifFalse: [^self newPlanIn: base].
    OutlineTool openIn: desktop
  ]
  confirmDiscardThen: aBlock [
    self isModified ifFalse: [^aBlock value].
    desktop confirm: 'Enregistrer les modifications de ' , outline title , ' ?' then: [:ok |
      ok ifTrue: [self saveThen: aBlock] ifFalse: [aBlock value]]
  ]
]

"commande des shells du bureau"
Command subclass: PlansCommand [
  helpText [ ^'plans                      outline databases: name, directory, outlines, tasks
  plans create: name in: dir         create a database (the first one becomes the default)
  plans register: dir                add an existing database (its own name)
  plans import: dir into: name       import the outline files (*.st) of a directory
  plans importFile: path into: name  import one outline file
  plans default: name     plans rename: old to: new     plans forget: name
  plans verify: name      plans reindex: name           (task index)' ]
  value [
    | reg |
    reg := PlanBases current.
    ^reg names collect: [:n | | b |
      b := [reg named: n] on: PlanBaseError do: [:e | nil].
      b isNil
        ifTrue: [n , '  ' , (reg directoryOf: n) , '  (indisponible : ' , (reg problemOf: n) , ')']
        ifFalse: [n , (n = reg defaultName ifTrue: [' *'] ifFalse: ['']) , '  ' , b directory , '  ' ,
          b size printString , ' plan(s), ' , b taskEntries size printString , ' tâche(s)']]
  ]
  create: aName in: aDir [ ^PlanBases current create: aName in: aDir ]
  register: aDir [ ^PlanBases current register: aDir ]
  "rend #(plans importés  Associations chemin -> raison des refus)"
  import: aDir into: aName [ | r | r := (PlanBases named: aName) importDirectory: aDir. ^{(r at: 1) collect: [:o | o title]. r at: 2} ]
  importFile: aPath into: aName [ ^((PlanBases named: aName) import: aPath) title ]
  default: aName [ PlanBases current default: aName. ^aName ]
  rename: old to: new [ ^(PlanBases current rename: old to: new) name ]
  forget: aName [ ^PlanBases current forget: aName ]
  verify: aName [ ^(PlanBases named: aName) verifyIndex ]
  reindex: aName [ ^(PlanBases named: aName) reindex ]
  printOn: aStream [ aStream nextPutAll: 'plans' ]
]

Command subclass: OutlineCommand [
  helpText [ ^'outline              open an empty outline (desktop)
  outline file: path  open an outline file (created when saved if it does not exist)
  outline bases        names of the outline databases (PlanBases)
  outline plans: base  titles of the outlines of a database
  outline plan: title in: base   open an outline of a database (created if absent)' ]
  desktop [ ^Desktop forCommands ifNil: [RunError signal: 'outline: no desktop (st -i --gui)'] ]
  value [ ^OutlineTool openIn: self desktop ]
  file: aPath [ ^OutlineTool openIn: self desktop file: aPath ]
  bases [ ^PlanBases names ]
  plans: aBaseName [ ^(PlanBases named: aBaseName) outlines collect: [:o | o title] ]
  plan: aTitle in: aBaseName [
    | b o t |
    b := PlanBases named: aBaseName.
    o := b outlineNamed: aTitle.
    o isNil ifTrue: [^OutlineTool openIn: self desktop base: b title: aTitle].
    t := OutlineTool toolFor: b number: (b numberOf: o) in: self desktop.
    t isNil ifFalse: [self desktop activate: t window. ^t].
    ^OutlineTool openIn: self desktop base: b number: (b numberOf: o)
  ]
  printOn: aStream [ aStream nextPutAll: 'outline' ]
]

Eval [
  Smalltalk at: 'outline' put: OutlineCommand new.
  Smalltalk at: 'plans' put: PlansCommand new.
  Application register: OutlineTool
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Action Agenda Application Array Character CheckItem Checklist CodeBlock Collection Command
  CommitConflict Date Desktop Dictionary EditorView Error Fs IdentitySet Key KeyChord Link ListView Note
  OrderedCollection Outline OutlineHistory OutlineNode OutlineTable PlanBase PlanBaseError PlanBases Processor
  RunError Section Sheet Smalltalk SplitView String TableView Task TextEditor TextView Utf8 View WriteStream"
