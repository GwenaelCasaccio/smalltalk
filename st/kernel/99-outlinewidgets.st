"Plans (étape 7) : tableaux et blocs de code dans l'outil.
 - Tableaux : modifications annulables (editCell:col:to:, editInsertRow:at:, editRemoveRow:,
   editInsertColumnAt:, editRemoveColumn: ; il reste toujours une ligne et une colonne) ; cellule
   tapée : vide = nil, entier, sinon texte (OutlineTable parseCell:). TableView (détail d'un
   tableau) : flèches, Tab cellule suivante, Entrée modifier la cellule, o / O ligne dessous /
   dessus, a / A colonne à droite / à gauche, d supprimer la ligne, x supprimer la colonne, clic =
   cellule ; Ctrl-Z / Ctrl-Y annulent dans le plan.
 - Code : CodeBlock evaluate (texte du résultat) par l'évaluateur de son langage (CodeBlock
   evaluators : #smalltalk = Compiler (sortie du Transcript puis valeur, ou « Erreur : … »), #sh =
   Fs run: ; extensible : CodeBlock evaluator: #lang put: [:source | texte]). Outil : Ctrl-D évalue
   le bloc sélectionné (calcul par ToolJob, résultat gardé dans le nœud, annulable), menu « Évaluer
   tout le code du plan » (une seule annulation : OutlineGroup). Détail d'un bloc : source
   (éditable) | résultat."

"--- modification groupée : faites dans l'ordre, défaites dans l'ordre inverse"
OutlineEdit subclass: OutlineGroup [
  | edits |
  edits: aCollection [ edits := aCollection asArray ]
  do [ edits do: [:e | e do] ]
  undo [ edits reverseDo: [:e | e undo] ]
  focus [ ^edits isEmpty ifTrue: [nil] ifFalse: [edits first focus] ]
  touchedNodes [ ^edits inject: #() into: [:r :e | r , e touchedNodes] ]
  label [ ^'groupe' ]
]

"--- tableaux"
OutlineTable class extend [
  "valeur d'une cellule tapée : vide = nil, entier, sinon le texte"
  parseCell: aString [
    | t n |
    t := aString trimSeparators.
    t isEmpty ifTrue: [^nil].
    n := t asSignedInteger.
    ^n isNil ifTrue: [aString] ifFalse: [n]
  ]
]
OutlineTable extend [
  insertColumnAt: index values: anArray [
    | k |
    k := 0.
    rows := self rows collect: [:r |
      k := k + 1.
      (r copyFrom: 1 to: index - 1) , (Array with: (anArray at: k)) , (r copyFrom: index to: r size)]
  ]
  hasEditableDetail [ ^true ]
  detailPaneIn: aTool [ | v | v := TableView new table: self tool: aTool. ^Array with: v with: v ]
  menuEntriesIn: aTool [
    ^{'Modifier le tableau (Entrée)' -> [aTool editNode: self]. 'Titre du tableau… (Ctrl-R)' -> [aTool rename].
      'Ouvrir dans le tableur' -> [aTool openInSheet: self]}
  ]
  editCell: r col: c to: aValue [ ^OutlineTableCell new table: self row: r col: c value: aValue ]
  editInsertRow: anArray at: index [ ^OutlineTableRows new table: self index: index row: anArray insert: true ]
  editRemoveRow: index [ ^self height <= 1 ifTrue: [nil] ifFalse: [OutlineTableRows new table: self index: index row: nil insert: false] ]
  editInsertColumnAt: index [ ^OutlineTableColumns new table: self index: index insert: true ]
  editRemoveColumn: index [ ^self width <= 1 ifTrue: [nil] ifFalse: [OutlineTableColumns new table: self index: index insert: false] ]
]

OutlineEdit subclass: OutlineTableCell [
  | table row col old new |
  table: t row: r col: c value: v [ table := t. row := r. col := c. new := v ]
  do [ old := table at: row at: col. table at: row at: col put: new ]
  undo [ table at: row at: col put: old ]
  focus [ ^table ]
  label [ ^'cellule' ]
]
OutlineEdit subclass: OutlineTableRows [
  | table index row insert |
  table: t index: i row: anArray insert: aBoolean [ table := t. index := i. row := anArray. insert := aBoolean ]
  do [ insert ifTrue: [self add] ifFalse: [self drop] ]
  undo [ insert ifTrue: [self drop] ifFalse: [self add] ]
  add [ table insertRow: (row ifNil: [Array new: table width]) at: index ]
  drop [ row := (table rows at: index) copy. table removeRow: index ]
  focus [ ^table ]
  label [ ^'ligne' ]
]
OutlineEdit subclass: OutlineTableColumns [
  | table index values insert |
  table: t index: i insert: aBoolean [ table := t. index := i. insert := aBoolean ]
  do [ insert ifTrue: [self add] ifFalse: [self drop] ]
  undo [ insert ifTrue: [self drop] ifFalse: [self add] ]
  add [ table insertColumnAt: index values: (values ifNil: [Array new: table height]) ]
  drop [ values := (table column: index) asArray. table removeColumn: index ]
  focus [ ^table ]
  label [ ^'colonne' ]
]

"grille d'un tableau : ligne 1 = en-tête (gras, suivie d'un trait) ; curseur (ligne, colonne)"
View subclass: TableView [
  | table tool row col top texts |
  MaxWidth := 24.
  table: aTable tool: aTool [ table := aTable. tool := aTool. row := 1. col := 1. top := 0 ]
  table [ ^table ]
  canFocus [ ^true ]
  wantsTab [ ^true ]
  row [ ^row ]
  col [ ^col ]
  "le défilement suit le curseur au dessin (hauteur réelle connue)"
  row: r col: c [
    row := (r max: 1) min: table height.
    col := (c max: 1) min: table width
  ]
  restoreFrom: aTableView [ top := aTableView topRow. self row: aTableView row col: aTableView col ]
  topRow [ ^top ]
  cellText: v [ ^table cellText: v ]
  "textes affichés (formules calculées : OutlineTable>>displayTexts), refaits à chaque dessin"
  texts [ ^texts ifNil: [texts := table displayTexts] ]
  textAt: r at: c [ ^(self texts at: r) at: c ]
  "largeur de chaque colonne (au moins 1, au plus MaxWidth)"
  widths [ ^(1 to: table width) collect: [:c | ((self texts inject: 1 into: [:m :r | m max: (Utf8 columnsOf: (r at: c))]) min: MaxWidth)] ]
  "n = lignes de données visibles (hors en-tête et trait)"
  scrollToCursorIn: n [
    top := (top min: (table height - 1 - n max: 0)) max: 0.
    row <= 1 ifTrue: [^self].
    row - 2 < top ifTrue: [top := row - 2].
    row - 2 >= (top + n) ifTrue: [top := row - 1 - n]
  ]
  drawOn: c [
    | t ws y |
    t := self theme.
    c fill: c bounds attr: t normal.
    self scrollToCursorIn: (c height - 2 max: 1).
    texts := nil.
    ws := self widths.
    self drawRow: 1 widths: ws y: 0 on: c header: true.
    c text: (String new: ((ws inject: 1 into: [:s :w | s + w + 3]) min: c width) withAll: $-) x: 0 y: 1 attr: t dim.
    y := 2.
    top + 2 to: table height do: [:r |
      y < c height ifTrue: [self drawRow: r widths: ws y: y on: c header: false].
      y := y + 1]
  ]
  drawRow: r widths: ws y: y on: c header: isHeader [
    | t x attr cell |
    t := self theme.
    x := 0.
    c text: '|' x: x y: y attr: t dim.
    ws doWithIndex: [:w :k |
      cell := self textAt: r at: k.
      attr := (r = row and: [k = col])
        ifTrue: [focused ifTrue: [t selectedFocus] ifFalse: [t selected]]
        ifFalse: [isHeader ifTrue: [t normal + Attr bold] ifFalse: [t normal]].
      c text: ' ' , cell x: x + 1 y: y width: w + 2 attr: attr.
      x := x + w + 3.
      c text: '|' x: x y: y attr: t dim]
  ]
  handleKey: ev [
    | k |
    k := Key code: ev.
    k = Key up ifTrue: [self row: row - 1 col: col. ^true].
    k = Key down ifTrue: [self row: row + 1 col: col. ^true].
    k = Key left ifTrue: [self row: row col: col - 1. ^true].
    k = Key right ifTrue: [self row: row col: col + 1. ^true].
    (k = Key tab and: [(Key shift: ev) not]) ifTrue: [
      col < table width ifTrue: [self row: row col: col + 1] ifFalse: [self row: row + 1 col: 1]. ^true].
    k = Key enter ifTrue: [tool editCellIn: self. ^true].
    (Key isPlain: ev) ifFalse: [^false].
    k = $o value ifTrue: [tool tableEdit: (table editInsertRow: (Array new: table width) at: row + 1) row: row + 1 col: col. ^true].
    k = $O value ifTrue: [tool tableEdit: (table editInsertRow: (Array new: table width) at: row) row: row col: col. ^true].
    k = $a value ifTrue: [tool tableEdit: (table editInsertColumnAt: col + 1) row: row col: col + 1. ^true].
    k = $A value ifTrue: [tool tableEdit: (table editInsertColumnAt: col) row: row col: col. ^true].
    k = $d value ifTrue: [tool tableEdit: (table editRemoveRow: row) row: row col: col. ^true].
    k = $x value ifTrue: [tool tableEdit: (table editRemoveColumn: col) row: row col: col. ^true].
    ^false
  ]
  handleMouse: m [
    | x ws c r |
    (m isPress and: [m isLeft]) ifFalse: [^m isRelease or: [m isDrag]].
    m y = 1 ifTrue: [^true].
    r := m y = 0 ifTrue: [1] ifFalse: [m y - 2 + top + 2].
    ws := self widths.
    x := 0. c := 0.
    ws doWithIndex: [:w :k | (c = 0 and: [m x < (x + w + 3)]) ifTrue: [c := k]. x := x + w + 3].
    c = 0 ifTrue: [c := table width].
    r <= table height ifTrue: [self row: r col: c].
    ^true
  ]
]

"--- code"
CodeBlock extend [
  "langage → [:source | texte du résultat]"
  Evaluators := nil.
  SandboxEvaluators := nil.
]
CodeBlock class extend [
  evaluators [ ^Evaluators ifNil: [Evaluators := self defaultEvaluators] ]
  evaluator: aLanguage put: aBlock [ self evaluators at: aLanguage put: aBlock ]
  defaultEvaluators [
    | d |
    d := Dictionary new.
    d at: #smalltalk put: [:src | | r out v |
      r := ToolEval evaluate: src for: nil.
      out := r at: 3.
      (out notEmpty and: [out last value = 10]) ifTrue: [out := out copyFrom: 1 to: out size - 1].
      v := (r at: 1) ifTrue: [ToolEval print: (r at: 2) max: 2000] ifFalse: ['Erreur : ' , (r at: 2)].
      out isEmpty ifTrue: [v] ifFalse: [out , (String with: (Character value: 10)) , v]].
    d at: #sh put: [:src | | out |
      out := [Fs run: src] on: Error do: [:e | 'Erreur : ' , e messageText].
      (out notEmpty and: [out last value = 10]) ifTrue: [out := out copyFrom: 1 to: out size - 1].
      out].
    ^d
  ]
]
CodeBlock class extend [
  "évaluateurs des plans non fiables (sans eux, un langage demande confirmation : sh) :
   #smalltalk = dans le conteneur du bac à sable"
  sandboxEvaluators [ ^SandboxEvaluators ifNil: [SandboxEvaluators := Dictionary new at: #smalltalk put: [:src | OutlineSandbox evaluateCode: src]; yourself] ]
  sandboxEvaluator: aLanguage put: aBlock [ self sandboxEvaluators at: aLanguage put: aBlock ]
]
CodeBlock extend [
  canEvaluate [ ^CodeBlock evaluators includesKey: self language ]
  "dans un plan non fiable : évaluable dans le conteneur ?"
  canEvaluateSandboxed [ ^CodeBlock sandboxEvaluators includesKey: self language ]
  isTrustedHere [ ^self outline isNil or: [self outline isTrusted] ]
  "il faut confirmer avant d'exécuter ce bloc dans la session (plan non fiable, langage sans
   évaluateur isolé)"
  needsConfirmation [ ^self isTrustedHere not and: [self canEvaluateSandboxed not and: [self canEvaluate]] ]
  evaluateSandboxed [
    | e |
    e := CodeBlock sandboxEvaluators at: self language ifAbsent: [nil].
    e isNil ifTrue: [^'Erreur : langage non exécutable dans un plan non fiable ' , self language printString].
    ^e value: self source
  ]
  "selon la confiance du plan : dans la session, ou dans le conteneur"
  evaluateHere [ ^self isTrustedHere ifTrue: [self evaluate] ifFalse: [self evaluateSandboxed] ]
  menuEntriesIn: aTool [
    ^{'Évaluer (Ctrl-D)' -> [aTool evaluateCode].
      'Éditer le code (Entrée)' -> [aTool editNode: self].
      'Langage' -> ((CodeBlock evaluators keys sortedCopyBy: [:a :b | a <= b]) collect: [:l | l asString -> [aTool setLanguage: l]])}
  ]
  "texte du résultat (évalué dans le processus courant)"
  evaluate [
    | e |
    e := CodeBlock evaluators at: self language ifAbsent: [nil].
    e isNil ifTrue: [^'Erreur : langage inconnu ' , self language printString].
    ^e value: self source
  ]
  "source (éditable) | résultat"
  detailPaneIn: aTool [
    | ed res sp |
    ed := EditorView new.
    ed text: self source.
    ed onChange: [:x | aTool changeText: [self source: x text]. aTool tree refreshNode: self].
    res := TextView new readOnly: true; yourself.
    res text: (result isNil ifTrue: ['(pas encore évalué : Ctrl-D)'] ifFalse: ['→ ' , result]).
    sp := SplitView vertical: (Array with: ed with: res).
    sp weights: #(2 1).
    ^Array with: sp with: ed
  ]
]

OutlineTool extend [
  "modification d'un tableau depuis sa vue, puis curseur en (r, c)"
  tableEdit: anEdit row: r col: c [
    anEdit isNil ifTrue: [^desktop message: 'Impossible ici'].
    self run: anEdit.
    (detail isKindOf: TableView) ifTrue: [detail row: r col: c. window focusView: detail]
  ]
  editCellIn: aTableView [
    | t r c |
    t := aTableView table. r := aTableView row. c := aTableView col.
    desktop prompt: 'Cellule (' , r printString , ', ' , c printString , ') :' initial: (t cellText: (t at: r at: c)) then: [:s |
      self tableEdit: (t editCell: r col: c to: (OutlineTable parseCell: s)) row: r col: c]
  ]
  "le tableau dans le Tableur (99-sheettool.st) ; « Renvoyer au plan » y remplace les cellules du
   tableau par celles de la feuille (une modification annulable du plan)"
  openInSheet: aTable [
    | s |
    s := Sheet rows: aTable rows trusted: (aTable outline isNil or: [aTable outline isTrusted]).
    s name: (aTable title isEmpty ifTrue: ['tableau'] ifFalse: [aTable title]).
    s timeLimitMs: 2000.
    (SheetTool openIn: desktop on: s) sendBack: [:rows | self post: [self replaceTable: aTable rows: rows]]
  ]
  "remplace les cellules de aTable (lignes et colonnes ajoutées ou retirées) : une modification"
  replaceTable: aTable rows: newRows [
    | edits h w |
    edits := OrderedCollection new.
    h := newRows size max: 1.
    w := (newRows inject: 1 into: [:m :r | m max: r size]).
    "colonnes d'abord : une rangée insérée complète les autres à sa largeur"
    aTable width + 1 to: w do: [:j | edits add: (OutlineTableColumns new table: aTable index: j insert: true)].
    aTable height + 1 to: h do: [:i | edits add: (aTable editInsertRow: (Array new: w) at: i)].
    h + 1 to: aTable height do: [:i | edits add: (OutlineTableRows new table: aTable index: h + 1 row: nil insert: false)].
    w + 1 to: aTable width do: [:j | edits add: (OutlineTableColumns new table: aTable index: w + 1 insert: false)].
    1 to: h do: [:i | 1 to: w do: [:j | | v old |
      v := (i <= newRows size and: [j <= (newRows at: i) size]) ifTrue: [(newRows at: i) at: j] ifFalse: [nil].
      old := (i <= aTable height and: [j <= aTable width]) ifTrue: [aTable at: i at: j] ifFalse: [nil].
      v = old ifFalse: [edits add: (aTable editCell: i col: j to: v)]]].
    edits isEmpty ifTrue: [^desktop message: 'Tableau inchangé'].
    self run: (OutlineGroup new edits: edits)
  ]
  "actions de la grille (menu, quand elle a le focus)"
  tableEntriesFor: v [
    | t |
    t := v table.
    ^{'Modifier la cellule (Entrée)' -> [self editCellIn: v].
      'Ligne dessous (o)' -> [self tableEdit: (t editInsertRow: (Array new: t width) at: v row + 1) row: v row + 1 col: v col].
      'Ligne dessus (O)' -> [self tableEdit: (t editInsertRow: (Array new: t width) at: v row) row: v row col: v col].
      'Colonne à droite (a)' -> [self tableEdit: (t editInsertColumnAt: v col + 1) row: v row col: v col + 1].
      'Colonne à gauche (A)' -> [self tableEdit: (t editInsertColumnAt: v col) row: v row col: v col].
      'Supprimer la ligne (d)' -> [self tableEdit: (t editRemoveRow: v row) row: v row col: v col].
      'Supprimer la colonne (x)' -> [self tableEdit: (t editRemoveColumn: v col) row: v row col: v col]}
  ]
  setLanguage: aSymbol [
    | n |
    n := self currentCode.
    n isNil ifFalse: [self run: (n editSet: #language: get: #language to: aSymbol)]
  ]
  "bloc de code du détail, sinon de la sélection"
  currentCode [
    (detailNode notNil and: [detailNode isCode]) ifTrue: [^detailNode].
    ^(self selectedNode notNil and: [self selectedNode isCode]) ifTrue: [self selectedNode] ifFalse: [nil]
  ]
  "plan fiable : dans la session ; non fiable : dans le conteneur, ou (sh…) après confirmation"
  evaluateCode [
    | n |
    n := self currentCode.
    n isNil ifTrue: [^desktop message: 'Ctrl-D : sélectionner un bloc de code'].
    n canEvaluate ifFalse: [^desktop message: 'Langage inconnu : ' , n language].
    n needsConfirmation ifTrue: [
      ^desktop confirm: 'Plan non fiable : exécuter ce ' , n language , ' dans la session ? ' , n title
        then: [:ok | ok ifTrue: [self runCode: n with: [n evaluate]]]].
    self runCode: n with: [n evaluateHere]
  ]
  runCode: n with: aBlock [
    desktop message: (n isTrustedHere ifTrue: ['Évaluation…'] ifFalse: ['Évaluation dans le conteneur…']).
    ToolJob run: aBlock in: desktop then: [:text |
      self run: (n editSet: #result: get: #result to: text).
      desktop message: 'Résultat : ' , (text splitLines ifEmpty: [''] ifNotEmpty: [:ls | ls last])]
  ]
  "tous les blocs du plan, dans l'ordre ; une seule annulation"
  "dans un plan non fiable, les blocs qui demanderaient confirmation (sh…) ne sont pas exécutés"
  evaluateAll [
    | blocks skipped |
    blocks := (outline allSelect: [:n | n isCode]) select: [:n | n canEvaluate].
    skipped := (blocks select: [:n | n needsConfirmation]) size.
    blocks := blocks reject: [:n | n needsConfirmation].
    blocks isEmpty ifTrue: [^desktop message: (skipped = 0 ifTrue: ['Aucun bloc de code'] ifFalse: ['Plan non fiable : aucun bloc exécutable sans confirmation'])].
    desktop message: 'Évaluation de ' , blocks size printString , ' bloc(s)…'.
    ToolJob run: [blocks collect: [:b | b evaluateHere]] in: desktop then: [:texts | | edits |
      edits := (1 to: blocks size) collect: [:i | (blocks at: i) editSet: #result: get: #result to: (texts at: i)].
      self run: (OutlineGroup new edits: edits).
      desktop message: blocks size printString , ' bloc(s) évalué(s)' ,
        (skipped = 0 ifTrue: [''] ifFalse: [', ' , skipped printString , ' non exécuté(s) (plan non fiable)'])]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Attr Character CodeBlock Dictionary EditorView Error Fs Key OrderedCollection OutlineEdit
  OutlineSandbox OutlineTable OutlineTool Sheet SheetTool SplitView String TextView ToolEval ToolJob Utf8 View"
