"Tableur, application du bureau (épique #168, étape 4) : grille (SheetView), barre de formule
 (SheetInput), ligne d'état ; une feuille (Sheet, 99-sheet.st) par fenêtre.

 Grille : flèches (Maj : étend la sélection), Ctrl-flèches (bord des données), Page haut/bas,
 Début/Fin, Tab / Maj-Tab, Entrée ou une lettre : éditer la case (= : formule), Suppr : effacer la
 sélection ; souris : clic, glisser, en-têtes (colonne ou rangée entière), molette.
 Barre de formule : Entrée (valide, case suivante en bas), Tab (à droite), Échap (abandonne),
 haut/bas (valide et se déplace).
 Le calcul se fait dans le processus de l'application, par tranches entre deux événements, avec une
 limite de temps par formule (Sheet>>timeLimitMs) ; Ctrl-C interrompt une formule (#INTERROMPU)."

"grille d'une feuille : en-têtes des colonnes et des rangées, curseur, sélection rectangulaire
 (ancre et curseur), volets figés, défilement"
View subclass: SheetView [
  | sheet tool row col anchorRow anchorCol firstRow firstCol dragging |
  initView [ super initView. row := 1. col := 1. anchorRow := 1. anchorCol := 1. firstRow := 1. firstCol := 1 ]
  sheet: aSheet tool: aTool [ sheet := aSheet. tool := aTool ]
  sheet [ ^sheet ]
  canFocus [ ^true ]
  wantsTab [ ^true ]
  row [ ^row ]
  col [ ^col ]
  firstRow [ ^firstRow ]
  firstCol [ ^firstCol ]
  address [ ^Sheet nameOfRow: row column: col ]
  "--- sélection : rectangle de l'ancre au curseur"
  selTop [ ^row min: anchorRow ]
  selBottom [ ^row max: anchorRow ]
  selLeft [ ^col min: anchorCol ]
  selRight [ ^col max: anchorCol ]
  hasRange [ ^row ~= anchorRow or: [col ~= anchorCol] ]
  selectionName [
    self hasRange ifFalse: [^self address].
    ^(Sheet nameOfRow: self selTop column: self selLeft) , ':' , (Sheet nameOfRow: self selBottom column: self selRight)
  ]
  isSelectedRow: r column: c [ ^(r between: self selTop and: self selBottom) and: [c between: self selLeft and: self selRight] ]
  moveTo: r column: c [ self moveTo: r column: c extend: false ]
  moveTo: r column: c extend: aBoolean [
    row := (r max: 1) min: Sheet maxRows.
    col := (c max: 1) min: Sheet maxColumns.
    aBoolean ifFalse: [anchorRow := row. anchorCol := col].
    self scrollToCursor.
    self invalidate.
    tool isNil ifFalse: [tool cursorMoved]
  ]
  "sélection d'un rectangle (curseur en bas à droite)"
  selectTop: t left: l bottom: b right: r [
    anchorRow := t. anchorCol := l.
    self moveTo: b column: r extend: true
  ]
  "--- géométrie"
  gutterWidth [ ^((firstRow + self rowsHeight) printString size + 1) max: 4 ]
  rowsHeight [ ^bounds isNil ifTrue: [20] ifFalse: [bounds height - 1 max: 1] ]
  columnsWidth [ ^bounds isNil ifTrue: [70] ifFalse: [bounds width - self gutterWidth max: 1] ]
  "rangées montrées : figées, puis à partir de firstRow"
  visibleRows [
    | r n fr |
    fr := sheet frozenRows.
    n := self rowsHeight.
    r := OrderedCollection new.
    1 to: (fr min: n) do: [:i | r add: i].
    firstRow to: Sheet maxRows do: [:i | r size >= n ifTrue: [^r asArray]. r add: i].
    ^r asArray
  ]
  "colonnes montrées : #(colonne x largeur), x depuis la gouttière"
  visibleColumns [
    | r x w fc add |
    fc := sheet frozenColumns.
    w := self columnsWidth.
    r := OrderedCollection new.
    x := 0.
    add := [:c | | cw | cw := sheet widthOfColumn: c. x < w ifTrue: [r add: (Array with: c with: x with: cw)]. x := x + cw + 1].
    1 to: fc do: [:c | add value: c].
    firstCol to: Sheet maxColumns do: [:c | x >= w ifTrue: [^r asArray]. add value: c].
    ^r asArray
  ]
  scrollToCursor [
    | fr fc n w x |
    fr := sheet frozenRows. fc := sheet frozenColumns.
    firstRow := firstRow max: fr + 1.
    firstCol := firstCol max: fc + 1.
    row > fr ifTrue: [
      n := self rowsHeight - fr max: 1.
      row < firstRow ifTrue: [firstRow := row].
      row >= (firstRow + n) ifTrue: [firstRow := row - n + 1]].
    col > fc ifTrue: [
      col < firstCol ifTrue: [firstCol := col].
      w := self columnsWidth - ((1 to: fc) inject: 0 into: [:s :c | s + (sheet widthOfColumn: c) + 1]).
      [x := (firstCol to: col) inject: 0 into: [:s :c | s + (sheet widthOfColumn: c) + 1].
       x > w and: [firstCol < col]] whileTrue: [firstCol := firstCol + 1]]
  ]
  "--- dessin"
  drawOn: c [
    | t gw cols rows sel |
    t := self theme.
    c fill: c bounds attr: t normal.
    sheet isNil ifTrue: [^self].
    self scrollToCursor.
    gw := self gutterWidth.
    cols := self visibleColumns.
    rows := self visibleRows.
    sel := focused == true ifTrue: [t selectedFocus] ifFalse: [t selected].
    c fill: (Rect x: 0 y: 0 width: c width height: 1) attr: t dim.
    cols do: [:e | | name a w |
      w := e at: 3.
      name := Sheet columnName: (e at: 1).
      a := ((e at: 1) between: self selLeft and: self selRight) ifTrue: [t selected] ifFalse: [t dim + Attr bold].
      c fill: (Rect x: gw + (e at: 2) y: 0 width: w height: 1) attr: a.
      c text: name x: gw + (e at: 2) + ((w - name size) // 2 max: 0) y: 0 width: w attr: a.
      c text: '│' x: gw + (e at: 2) + w y: 0 attr: t dim].
    rows doWithIndex: [:r :i | | ga num |
      num := r printString.
      ga := (r between: self selTop and: self selBottom) ifTrue: [t selected] ifFalse: [t dim].
      c fill: (Rect x: 0 y: i width: gw - 1 height: 1) attr: ga.
      c text: num x: gw - 1 - num size y: i attr: ga.
      cols do: [:e | self drawCellRow: r column: (e at: 1) x: gw + (e at: 2) y: i width: (e at: 3) on: c theme: t sel: sel]]
  ]
  drawCellRow: r column: k x: x y: y width: w on: c theme: t sel: sel [
    | v f txt a n |
    v := sheet valueAtRow: r column: k.
    f := sheet formatAtRow: r column: k.
    txt := f isNil ifTrue: [sheet textOf: v] ifFalse: [f textOf: v].
    a := self attrFor: v format: f theme: t.
    (r = row and: [k = col])
      ifTrue: [a := sel]
      ifFalse: [(self hasRange and: [self isSelectedRow: r column: k]) ifTrue: [a := t selected]].
    c fill: (Rect x: x y: y width: w height: 1) attr: a.
    (c isDecorating and: [v isSheetChart]) ifTrue: [^c decorate: #chart rect: (Rect x: x y: y width: w height: 1) data: (v decorationData: w * 2)].
    n := Utf8 columnsOf: txt.
    n > w
      ifTrue: [
        c text: txt x: x y: y width: w attr: a.
        c text: '…' x: x + w - 1 y: y attr: a]
      ifFalse: [
        c text: txt x: (((f notNil and: [f align notNil]) ifTrue: [f align] ifFalse: [self alignOf: v]) == #right ifTrue: [x + w - n] ifFalse: [x]) y: y width: w attr: a]
  ]
  alignOf: v [ ^[v sheetAlign] on: Error do: [:e | #left] ]
  attrFor: v format: f theme: t [
    | a |
    a := v isSheetFault ifTrue: [t error] ifFalse: [t normal].
    f isNil ifTrue: [^a].
    f bold ifTrue: [a := a + Attr bold].
    f fill isNil ifFalse: [a := Attr with: a bg: (SheetView colorIndexOf: f fill)].
    ^a
  ]
  "couleurs de fond nommées (format) → couleur du terminal"
  SheetView class >> colorNames [ ^#(#red #green #yellow #blue #magenta #cyan #gray) ]
  SheetView class >> colorIndexOf: aSymbol [ | i | i := self colorNames indexOf: aSymbol. ^i = 0 ifTrue: [8] ifFalse: [#(1 2 3 4 5 6 8) at: i] ]
  "--- clavier"
  handleKey: ev [
    | k sh ctrl n |
    k := Key code: ev.
    sh := Key shift: ev.
    ctrl := Key ctrl: ev.
    n := self rowsHeight - sheet frozenRows max: 1.
    k = Key up ifTrue: [self moveTo: (ctrl ifTrue: [self edgeFrom: row step: -1 column: col vertical: true] ifFalse: [row - 1]) column: col extend: sh. ^true].
    k = Key down ifTrue: [self moveTo: (ctrl ifTrue: [self edgeFrom: row step: 1 column: col vertical: true] ifFalse: [row + 1]) column: col extend: sh. ^true].
    k = Key left ifTrue: [self moveTo: row column: (ctrl ifTrue: [self edgeFrom: col step: -1 column: row vertical: false] ifFalse: [col - 1]) extend: sh. ^true].
    k = Key right ifTrue: [self moveTo: row column: (ctrl ifTrue: [self edgeFrom: col step: 1 column: row vertical: false] ifFalse: [col + 1]) extend: sh. ^true].
    k = Key pageUp ifTrue: [firstRow := firstRow - n max: sheet frozenRows + 1. self moveTo: row - n column: col extend: sh. ^true].
    k = Key pageDown ifTrue: [firstRow := firstRow + n. self moveTo: row + n column: col extend: sh. ^true].
    k = Key home ifTrue: [self moveTo: (ctrl ifTrue: [1] ifFalse: [row]) column: 1 extend: sh. ^true].
    k = Key end ifTrue: [self moveTo: (ctrl ifTrue: [sheet rowCount max: 1] ifFalse: [row]) column: (ctrl ifTrue: [sheet columnCount max: 1] ifFalse: [self lastColumnOfRow: row]) extend: sh. ^true].
    k = Key tab ifTrue: [self moveTo: row column: (sh ifTrue: [col - 1] ifFalse: [col + 1]). ^true].
    k = Key enter ifTrue: [tool isNil ifFalse: [tool startEdit: nil]. ^true].
    (k = Key delete or: [k = Key backspace]) ifTrue: [tool isNil ifFalse: [tool clearSelection]. ^true].
    ((Key isPlain: ev) and: [Key isPrintable: k]) ifTrue: [
      tool isNil ifFalse: [tool startEdit: (String new: 1 withAll: (Character value: k))]. ^true].
    ^false
  ]
  lastColumnOfRow: r [
    | m |
    m := 1.
    sheet cells do: [:c | c row = r ifTrue: [m := m max: c column]].
    ^m
  ]
  "Ctrl-flèche : jusqu'au bord du bloc de cases pleines (ou à la prochaine case pleine)"
  edgeFrom: start step: d column: other vertical: v [
    | full i limit |
    full := [:p | (v ifTrue: [sheet valueAtRow: p column: other] ifFalse: [sheet valueAtRow: other column: p]) notNil].
    limit := v ifTrue: [(sheet rowCount max: start) + 1] ifFalse: [(sheet columnCount max: start) + 1].
    i := start + d.
    (i < 1 or: [i > limit]) ifTrue: [^start].
    ((full value: start) and: [full value: i])
      ifTrue: [[i + d >= 1 and: [i + d <= limit and: [full value: i + d]]] whileTrue: [i := i + d]. ^i].
    [i >= 1 and: [i <= limit and: [(full value: i) not]]] whileTrue: [i := i + d].
    ^(i max: 1) min: limit
  ]
  "--- souris"
  cellAtX: x y: y [
    | gw r c rows |
    gw := self gutterWidth.
    rows := self visibleRows.
    r := (y between: 1 and: rows size) ifTrue: [rows at: y] ifFalse: [nil].
    c := nil.
    x >= gw ifTrue: [self visibleColumns do: [:e | (x - gw between: (e at: 2) and: (e at: 2) + (e at: 3)) ifTrue: [c := e at: 1]]].
    ^Array with: r with: c
  ]
  handleMouse: m [
    | a |
    m isWheelUp ifTrue: [firstRow := firstRow - 3 max: sheet frozenRows + 1. self invalidate. ^true].
    m isWheelDown ifTrue: [firstRow := firstRow + 3. self invalidate. ^true].
    m isRelease ifTrue: [dragging := false. ^true].
    a := self cellAtX: m x y: m y.
    (m isDrag and: [dragging == true]) ifTrue: [
      ((a at: 1) notNil and: [(a at: 2) notNil]) ifTrue: [self moveTo: (a at: 1) column: (a at: 2) extend: true].
      ^true].
    (m isPress and: [m isLeft]) ifFalse: [^true].
    m y = 0 ifTrue: [
      (a at: 2) isNil ifFalse: [self selectTop: 1 left: (a at: 2) bottom: (sheet extentOfColumn: (a at: 2)) right: (a at: 2)].
      ^true].
    (a at: 1) isNil ifTrue: [^true].
    (a at: 2) isNil ifTrue: [self selectTop: (a at: 1) left: 1 bottom: (a at: 1) right: (sheet columnCount max: 1). ^true].
    dragging := true.
    self moveTo: (a at: 1) column: (a at: 2) extend: m shift.
    ^true
  ]
  "--- presse-papiers : TSV des textes de la sélection"
  clipboardText [ ^tool isNil ifTrue: [nil] ifFalse: [tool selectionAsText] ]
  canCutText [ ^true ]
  canPasteText [ ^true ]
  canSelectAll [ ^true ]
  copyToClipboard [ tool isNil ifTrue: [^false]. ^tool copySelection ]
  cutToClipboard [ tool isNil ifTrue: [^false]. tool copySelection. tool clearSelection. ^true ]
  pasteFromClipboard [ tool isNil ifTrue: [^false]. tool paste. ^true ]
  pasteText: aString [ tool isNil ifTrue: [^false]. tool pasteText: aString. ^true ]
  selectAllContent [ self selectTop: 1 left: 1 bottom: (sheet rowCount max: 1) right: (sheet columnCount max: 1). ^true ]
]

"barre de formule : Entrée, Tab, Échap, haut et bas sont pour l'outil"
Input subclass: SheetInput [
  | tool |
  tool: aTool [ tool := aTool ]
  wantsTab [ ^true ]
  handleKey: ev [
    | k |
    k := Key code: ev.
    tool isNil ifTrue: [^super handleKey: ev].
    k = Key escape ifTrue: [tool cancelEdit. ^true].
    k = Key enter ifTrue: [tool commitEditMoving: #down. ^true].
    k = Key tab ifTrue: [tool commitEditMoving: ((Key shift: ev) ifTrue: [#left] ifFalse: [#right]). ^true].
    k = Key up ifTrue: [tool commitEditMoving: #up. ^true].
    k = Key down ifTrue: [tool commitEditMoving: #down. ^true].
    ^super handleKey: ev
  ]
  handleMouse: m [
    (m isPress and: [tool notNil and: [tool isEditing not]]) ifTrue: [tool startEdit: nil].
    ^super handleMouse: m
  ]
]

Application subclass: SheetTool [
  | window grid input addressLabel status sheet editing computeScheduled clip listener sendBack charts path |
  SheetTool class >> appName [ ^'Tableur' ]
  SheetTool class >> appInitial [ ^$U ]
  SheetTool class >> appDescription [ ^'tableur objet : cellules d''objets, formules en Smalltalk' ]
  SheetTool class >> appCategory [ ^'Organisation' ]
  "limite de temps d'une formule dans l'outil (ms)"
  SheetTool class >> timeLimitMs [ ^2000 ]
  SheetTool class >> defineActions: a [
    | act |
    super defineActions: a.
    act := [:name :label :cat :blk | (a name: name label: label do: blk) category: cat; yourself].
    act value: #newSheet value: 'Nouvelle feuille' value: 'Fichier' value: [:t | t newSheet].
    act value: #openFile value: 'Ouvrir…' value: 'Fichier' value: [:t | t openFile].
    act value: #save value: 'Enregistrer' value: 'Fichier' value: [:t | t save].
    act value: #saveAs value: 'Sous un autre nom…' value: 'Fichier' value: [:t | t saveAs].
    act value: #importCsv value: 'Importer un CSV…' value: 'Fichier' value: [:t | t importCsv].
    act value: #exportCsv value: 'CSV : exporter…' value: 'Fichier' value: [:t | t exportCsv].
    act value: #sendBack value: 'Renvoyer au plan' value: 'Fichier' value: [:t | t sendBack].
    act value: #undoSheet value: 'Annuler' value: 'Édition' value: [:t | t undo].
    act value: #redoSheet value: 'Rétablir' value: 'Édition' value: [:t | t redo].
    act value: #clearCells value: 'Effacer' value: 'Édition' value: [:t | t clearSelection].
    act value: #fillDown value: 'Vers le bas (recopier)' value: 'Édition' value: [:t | t fillDown].
    act value: #fillRight value: 'À droite (recopier)' value: 'Édition' value: [:t | t fillRight].
    act value: #find value: 'Trouver…' value: 'Édition' value: [:t | t find].
    act value: #insertRow value: 'Insérer une rangée' value: 'Feuille' value: [:t | t insertRows].
    act value: #deleteRow value: 'Supprimer la rangée' value: 'Feuille' value: [:t | t deleteRows].
    act value: #insertColumn value: 'Ajouter une colonne' value: 'Feuille' value: [:t | t insertColumns].
    act value: #deleteColumn value: 'Retirer la colonne' value: 'Feuille' value: [:t | t deleteColumns].
    act value: #sortUp value: 'Trier (croissant)' value: 'Feuille' value: [:t | t sortDescending: false].
    act value: #sortDown value: 'Décroissant (trier)' value: 'Feuille' value: [:t | t sortDescending: true].
    act value: #wider value: 'Largeur +' value: 'Feuille' value: [:t | t widen: 1].
    act value: #narrower value: 'Moins large' value: 'Feuille' value: [:t | t widen: -1].
    act value: #freeze value: 'Figer les volets' value: 'Feuille' value: [:t | t freeze].
    act value: #nameCell value: 'Nommer la case…' value: 'Feuille' value: [:t | t nameCell].
    act value: #recalc value: 'Calculer tout' value: 'Feuille' value: [:t | t recalc].
    act value: #chart value: 'Graphique de la sélection' value: 'Feuille' value: [:t | t openChart: #bars].
    act value: #lineChart value: 'Évolution (graphique en ligne)' value: 'Feuille' value: [:t | t openChart: #line].
    act value: #trust value: 'Pleine confiance (formules)…' value: 'Feuille' value: [:t | t toggleTrust].
    act value: #decimals value: 'Décimales…' value: 'Format' value: [:t | t askDecimals].
    act value: #bold value: 'Gras' value: 'Format' value: [:t | t toggleBold].
    act value: #alignRight value: 'Alignement à droite' value: 'Format' value: [:t | t align: #right].
    act value: #alignLeft value: 'Le texte à gauche' value: 'Format' value: [:t | t align: #left].
    act value: #fill value: 'Fond…' value: 'Format' value: [:t | t chooseFill].
    act value: #noFormat value: 'Pas de format' value: 'Format' value: [:t | t clearFormat].
    act value: #inspectValue value: 'Inspecter la valeur' value: 'Case' value: [:t | t inspectValue].
    act value: #debugFormula value: 'Déboguer la formule' value: 'Case' value: [:t | t debugFormula].
    act value: #explain value: 'Expliquer l''erreur' value: 'Case' value: [:t | t explain].
    act value: #macro value: 'Macro…' value: 'Case' value: [:t | t chooseMacro]
  ]
  SheetTool class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'Ctrl-N' to: #newSheet.
    k bind: 'Ctrl-S' to: #save.
    k bind: 'Ctrl-O' to: #openFile.
    k bind: 'Ctrl-Z' to: #undoSheet.
    k bind: 'Ctrl-Y' to: #redoSheet.
    k bind: 'Ctrl-D' to: #fillDown.
    k bind: 'Ctrl-R' to: #fillRight.
    k bind: 'Ctrl-F' to: #find.
    k bind: 'Ctrl-B' to: #bold.
    k bind: 'Ctrl-I' to: #inspectValue.
    k bind: 'F5' to: #recalc.
    k bind: 'F6' to: #macro
  ]
  start [ self openOn: (Sheet named: 'Feuille') ]
  SheetTool class >> openIn: aDesktop [ ^self openIn: aDesktop on: (Sheet named: 'Feuille') ]
  SheetTool class >> openIn: aDesktop on: aSheet [ ^self runNew: [:app | app attachTo: aDesktop. app openOn: aSheet] in: aDesktop ]
  openOn: aSheet [
    | bar v |
    input := SheetInput new tool: self; yourself.
    addressLabel := Label text: 'A1'.
    status := StatusBar new.
    grid := SheetView new.
    bar := Horizontal new.
    bar add: addressLabel size: (Constraint fixed: 9).
    bar add: input size: (Constraint fr: 1).
    v := Vertical new.
    v add: bar size: (Constraint fixed: 1).
    v add: grid size: (Constraint fr: 1).
    v add: status size: (Constraint fixed: 1).
    window := self open: v title: 'Tableur : ' , aSheet name.
    window menuBlock: [self contextMenuEntries].
    self setSheet: aSheet.
    ^self
  ]
  "--- feuille"
  sheet [ ^sheet ]
  grid [ ^grid ]
  input [ ^input ]
  window [ ^window ]
  status [ ^status ]
  setSheet: aSheet [
    (sheet notNil and: [listener notNil]) ifTrue: [sheet removeListener: listener].
    sheet := aSheet.
    sheet timeLimitMs isNil ifTrue: [sheet timeLimitMs: self class timeLimitMs].
    sheet autoCompute: false.
    listener := [:s | self sheetChanged].
    sheet onChange: listener.
    grid sheet: sheet tool: self.
    editing := false.
    window title: 'Tableur : ' , sheet name.
    window focusView: grid.
    grid moveTo: 1 column: 1.
    self scheduleCompute
  ]
  newSheet [ sendBack := nil. path := nil. self setSheet: (Sheet named: 'Feuille') ]
  path [ ^path ]
  "le seul nom du service des fichiers de l'outil"
  fs [ ^Fs ]
  "--- fichiers : format du tableur (.sheet, 99-sheetfile.st) ; une feuille lue est sans autorité"
  openFile [ desktop chooseFile: 'Ouvrir une feuille' in: (path ifNotNil: [:p | self fs dirname: p]) filter: '*.sheet' then: [:p | self loadFile: p] ]
  "une feuille déposée sur la fenêtre (la première .sheet) : le tableur l'ouvre"
  SheetTool class >> acceptsDroppedFiles [ ^true ]
  acceptFiles: paths [
    (paths detect: [:p | p endsWith: '.sheet'] ifNone: [nil])
      ifNil: [desktop message: 'Pas de feuille (.sheet) parmi les fichiers déposés']
      ifNotNil: [:p | self loadFile: p]
  ]
  loadFile: aPath [
    | s |
    s := [Sheet fromBytes: (self fs read: aPath)] on: Error do: [:e | ^desktop message: 'Lecture impossible : ' , e messageText].
    sendBack := nil.
    path := aPath.
    s name: (self fs basename: aPath).
    self setSheet: s
  ]
  "Ctrl-S : renvoie au plan d'où vient la feuille, sinon l'écrit dans son fichier"
  save [
    sendBack isNil ifFalse: [^self sendBack].
    path isNil ifTrue: [^self saveAs].
    self writeTo: path
  ]
  saveAs [
    desktop chooseNewFile: 'Enregistrer la feuille' initial: (path ifNil: [sheet name , '.sheet']) then: [:p |
      path := p. sendBack := nil. self writeTo: p]
  ]
  writeTo: aPath [
    [self fs write: aPath with: sheet asBytes] on: Error do: [:e | ^desktop message: 'Écriture impossible : ' , e messageText].
    sheet name: (self fs basename: aPath).
    window title: 'Tableur : ' , sheet name.
    desktop message: 'Enregistrée : ' , aPath
  ]
  "CSV et TSV : valeurs seulement (un champ =… reste du texte) ; collés à la case du curseur"
  importCsv [ desktop chooseFile: 'Importer un CSV ou un TSV' in: nil filter: nil then: [:p | self importCsv: p] ]
  importCsv: aPath [
    | text rows r0 c0 |
    text := [self fs read: aPath] on: Error do: [:e | ^desktop message: 'Lecture impossible : ' , e messageText].
    rows := [SheetCsv parse: text separator: (SheetCsv guessSeparator: text)] on: SheetFileError do: [:e | ^desktop message: e messageText].
    r0 := grid row. c0 := grid col.
    sheet group: [:g | g label: 'importer'.
      rows doWithIndex: [:row :i | row doWithIndex: [:f :j | | v |
        v := Sheet valueOfField: f.
        v isNil ifFalse: [g add: (SheetCellEdit row: r0 + i - 1 column: c0 + j - 1 contents: v formula: nil)]]]]
  ]
  exportCsv [
    desktop chooseNewFile: 'Exporter les valeurs (.csv : virgules, .tsv : tabulations)' initial: sheet name , '.csv' then: [:p |
      [self fs write: p with: (sheet asCsv: ((p endsWith: '.tsv') ifTrue: [Character value: 9] ifFalse: [$,]))]
        on: Error do: [:e | desktop message: 'Écriture impossible : ' , e messageText]]
  ]
  "une feuille sans autorité (lue d'un fichier) : ses formules ne voient pas les globales du système"
  toggleTrust [
    sheet trusted ifTrue: [sheet trusted: false. ^desktop message: 'Formules sans autorité'].
    desktop confirm: 'Donner aux formules de cette feuille l''accès à tout le système ?' then: [:ok |
      ok == true ifTrue: [sheet trusted: true. self updateStatus]]
  ]
  "feuille ouverte depuis un tableau d'un plan : aBlock reçoit ses rangées (Sheet>>asRows)"
  sendBack: aBlock [ sendBack := aBlock ]
  sendBack [
    sendBack isNil ifTrue: [^desktop message: 'Cette feuille ne vient pas d''un plan'].
    sendBack value: sheet asRows.
    desktop message: 'Renvoyé au plan'
  ]
  stopped [ (sheet notNil and: [listener notNil]) ifTrue: [sheet removeListener: listener] ]
  "la feuille a changé (édition, script d'un autre processus, tranche de calcul)"
  sheetChanged [
    Application current == self
      ifTrue: [self refreshViews. self scheduleCompute]
      ifFalse: [self post: [self refreshViews. self scheduleCompute]]
  ]
  refreshViews [
    grid isNil ifTrue: [^self].
    grid invalidate.
    charts isNil ifFalse: [charts do: [:v | v invalidate]].
    editing == true ifFalse: [self showCell].
    self updateStatus
  ]
  "calcul par tranches entre deux événements"
  scheduleCompute [
    (computeScheduled == true or: [sheet stale isEmpty]) ifTrue: [^self].
    computeScheduled := true.
    self postQuiet: [self computeSlice]
  ]
  computeSlice [
    computeScheduled := false.
    (sheet computeStaleFor: 40) ifFalse: [self scheduleCompute].
    grid invalidate.
    self updateStatus
  ]
  "--- curseur, barre de formule, état"
  cursorMoved [
    editing == true ifTrue: [^self].
    self showCell.
    self updateStatus
  ]
  showCell [
    | cell |
    addressLabel text: grid selectionName.
    addressLabel invalidate.
    cell := sheet cellAtRow: grid row column: grid col.
    input text: (cell isNil ifTrue: [''] ifFalse: [cell editText]).
    input invalidate
  ]
  updateStatus [
    | v s n sum |
    v := sheet cellAtRow: grid row column: grid col.
    s := WriteStream on: String new.
    v isNil ifFalse: [| val |
      val := v value.
      val isSheetFault
        ifTrue: [s nextPutAll: val description]
        ifFalse: [val isNil ifFalse: [s nextPutAll: val class name]]].
    sheet stale isEmpty ifFalse: [s nextPutAll: ' · calcul…'].
    status left: s contents.
    grid hasRange
      ifTrue: [
        n := 0. sum := 0.
        grid selTop to: grid selBottom do: [:r | grid selLeft to: grid selRight do: [:c | | x |
          x := sheet valueAtRow: r column: c.
          x isNil ifFalse: [n := n + 1. x isNumber ifTrue: [sum := sum + x]]]].
        status right: 'n=' , n printString , ' Σ=' , sum printString]
      ifFalse: [status right: (sheet trusted ifTrue: [''] ifFalse: ['sans autorité · ']) , sheet name].
    status invalidate
  ]
  "--- édition"
  isEditing [ ^editing == true ]
  "commence l'édition de la case (texte initial : celui de la case, ou aString qui le remplace)"
  startEdit: aString [
    editing := true.
    aString isNil ifFalse: [input text: aString].
    window focusView: input.
    input moveToEnd.
    input invalidate
  ]
  cancelEdit [
    editing := false.
    window focusView: grid.
    self showCell
  ]
  commitEditMoving: aDirection [
    | t r c |
    t := input text.
    editing := false.
    r := grid row. c := grid col.
    window focusView: grid.
    self enter: t row: r column: c.
    aDirection == #down ifTrue: [grid moveTo: r + 1 column: c].
    aDirection == #up ifTrue: [grid moveTo: r - 1 column: c].
    aDirection == #right ifTrue: [grid moveTo: r column: c + 1].
    aDirection == #left ifTrue: [grid moveTo: r column: c - 1].
    self showCell
  ]
  enter: aString row: r column: c [
    | cell |
    cell := sheet cellAtRow: r column: c.
    (cell isNil ifTrue: [''] ifFalse: [cell editText]) = aString ifTrue: [^self].
    "colonne typée : une saisie hors du type est refusée, avec son message (types valeurs 7)"
    (sheet errorOf: (Sheet parseInput: aString) last column: c) ifNotNil: [:msg |
      ((Sheet parseInput: aString) first isNil) ifTrue: [^desktop message: msg]].
    sheet enter: aString at: (Array with: r with: c)
  ]
  "rectangle de la sélection : #(haut gauche bas droite)"
  selection [ ^Array with: grid selTop with: grid selLeft with: grid selBottom with: grid selRight ]
  clearSelection [
    sheet group: [:g | g label: 'effacer'.
      grid selTop to: grid selBottom do: [:r | grid selLeft to: grid selRight do: [:c |
        (sheet cellAtRow: r column: c) isNil ifFalse: [g add: (SheetCellEdit row: r column: c contents: nil formula: nil)]]]]
  ]
  undo [ sheet undo isNil ifTrue: [desktop message: 'Rien à annuler'] ]
  redo [ sheet redo isNil ifTrue: [desktop message: 'Rien à rétablir'] ]
  fillDown [
    grid hasRange ifFalse: [^desktop message: 'Sélectionner la plage à remplir (Maj-flèches)'].
    sheet fillDownTop: grid selTop left: grid selLeft bottom: grid selBottom right: grid selRight
  ]
  fillRight [
    grid hasRange ifFalse: [^desktop message: 'Sélectionner la plage à remplir (Maj-flèches)'].
    sheet fillRightTop: grid selTop left: grid selLeft bottom: grid selBottom right: grid selRight
  ]
  "--- presse-papiers : texte (TSV) pour les autres programmes, et formules relatives entre cases"
  selectionAsText [
    | s nl |
    nl := String new: 1 withAll: (Character value: 10).
    s := WriteStream on: String new.
    grid selTop to: grid selBottom do: [:r |
      grid selLeft to: grid selRight do: [:c |
        c > grid selLeft ifTrue: [s tab].
        s nextPutAll: (sheet textAtRow: r column: c)].
      s nextPutAll: nl].
    ^s contents
  ]
  copySelection [
    | t |
    t := self selectionAsText.
    clip := Array with: t with: self selection.
    TextView clipboard: t.
    ^true
  ]
  paste [ self pasteText: (TextView clipboard ifNil: ['']) ]
  "le texte copié depuis cette feuille : les cases (formules décalées) ; sinon une case par champ"
  pasteText: aString [
    | r0 c0 src lines |
    r0 := grid row. c0 := grid col.
    (clip notNil and: [(clip at: 1) = aString]) ifTrue: [
      src := clip at: 2.
      ^sheet group: [:g | g label: 'coller'.
        (src at: 1) to: (src at: 3) do: [:r | (src at: 2) to: (src at: 4) do: [:c |
          sheet copyCellRow: r column: c toRow: r0 + r - (src at: 1) column: c0 + c - (src at: 2) into: g]]]].
    lines := SheetTool linesOf: aString.
    ^sheet group: [:g | g label: 'coller'.
      lines doWithIndex: [:line :i |
        (SheetTool fieldsOf: line) doWithIndex: [:f :j | | p |
          p := Sheet parseInput: f.
          g add: (SheetCellEdit row: r0 + i - 1 column: c0 + j - 1 contents: (p at: 2) formula: (p at: 1))]]]
  ]
  "lignes d'un texte (sans la dernière vide), champs séparés par des tabulations"
  SheetTool class >> linesOf: aString [
    | ls |
    ls := aString splitLines asOrderedCollection.
    [ls notEmpty and: [ls last isEmpty]] whileTrue: [ls removeLast].
    ^ls asArray
  ]
  SheetTool class >> fieldsOf: aLine [
    | r s |
    r := OrderedCollection new.
    s := WriteStream on: String new.
    aLine do: [:ch | ch value = 9 ifTrue: [r add: s contents. s := WriteStream on: String new] ifFalse: [s nextPut: ch]].
    r add: s contents.
    ^r asArray
  ]
  "--- structure"
  insertRows [ sheet insertRows: grid selBottom - grid selTop + 1 at: grid selTop ]
  deleteRows [ sheet deleteRows: grid selBottom - grid selTop + 1 at: grid selTop. grid moveTo: grid selTop column: grid col ]
  insertColumns [ sheet insertColumns: grid selRight - grid selLeft + 1 at: grid selLeft ]
  deleteColumns [ sheet deleteColumns: grid selRight - grid selLeft + 1 at: grid selLeft. grid moveTo: grid row column: grid selLeft ]
  "trie la sélection (sans sélection : les rangées occupées) selon la colonne du curseur"
  sortDescending: aBoolean [
    | t l b r |
    grid hasRange
      ifTrue: [t := grid selTop. l := grid selLeft. b := grid selBottom. r := grid selRight]
      ifFalse: [t := 1. l := 1. b := sheet rowCount. r := sheet columnCount].
    b < t ifTrue: [^self].
    sheet sortTop: t left: l bottom: b right: r by: grid col descending: aBoolean
  ]
  widen: n [
    grid selLeft to: grid selRight do: [:c | sheet column: c width: (sheet widthOfColumn: c) + n].
    grid invalidate
  ]
  "fige les rangées au-dessus et les colonnes à gauche du curseur (ou défige)"
  freeze [
    (sheet frozenRows > 0 or: [sheet frozenColumns > 0])
      ifTrue: [sheet freezeRows: 0 columns: 0]
      ifFalse: [sheet freezeRows: grid row - 1 columns: grid col - 1].
    grid invalidate
  ]
  nameCell [
    window ask: 'Nom de ' , grid address , ' (minuscule) :' initial: '' then: [:s |
      [sheet name: s trimSeparators at: grid address] on: Error do: [:e | desktop message: e messageText]]
  ]
  recalc [ sheet autoCompute: false. sheet recalc. self scheduleCompute ]
  "--- graphiques : une fenêtre par graphique, refaite quand la feuille change ; la sélection d'une
   seule colonne ou rangée de nombres, la première rangée (ou colonne) en libellés si elle est du texte"
  openChart: aKind [
    | t l b r sheetRef view win name |
    t := grid selTop. l := grid selLeft. b := grid selBottom. r := grid selRight.
    sheetRef := sheet.
    name := grid selectionName.
    view := ChartView new source: [SheetTool chartOf: sheetRef top: t left: l bottom: b right: r kind: aKind title: name].
    win := self open: view title: 'Graphique ' , name.
    charts isNil ifTrue: [charts := OrderedCollection new].
    charts add: view.
    ^win
  ]
  SheetTool class >> chartOf: aSheet top: t left: l bottom: b right: r kind: aKind title: aString [
    | vals labs ch byRows |
    byRows := (r - l) > (b - t).
    vals := OrderedCollection new. labs := OrderedCollection new.
    byRows
      ifTrue: [l to: r do: [:c | vals add: (aSheet valueAtRow: b column: c). b > t ifTrue: [labs add: (aSheet valueAtRow: t column: c)]]]
      ifFalse: [t to: b do: [:row | vals add: (aSheet valueAtRow: row column: r). r > l ifTrue: [labs add: (aSheet valueAtRow: row column: l)]]].
    "un en-tête en texte n'est pas une valeur"
    ch := SheetChart values: vals kind: aKind.
    vals size = ch values size ifFalse: [labs isEmpty ifFalse: [ch labels: (labs asArray copyFrom: vals size - ch values size + 1 to: labs size)]].
    ch title: aString.
    ^ch
  ]
  "--- recherche : prochaine case dont le texte affiché ou la formule contient le motif"
  find [ window ask: 'Trouver :' initial: '' then: [:s | self findNext: s] ]
  findNext: aString [
    | keys start |
    aString isEmpty ifTrue: [^self].
    keys := (sheet cells values asArray select: [:c |
      ((sheet textAtRow: c row column: c column) indexOfSubstring: aString) > 0 or: [(c editText indexOfSubstring: aString) > 0]])
        sort: [:a :b | a key <= b key]; yourself.
    keys isEmpty ifTrue: [^desktop message: 'Introuvable : ' , aString].
    start := sheet keyOfRow: grid row column: grid col.
    start := keys detect: [:c | c key > start] ifNone: [keys first].
    grid moveTo: start row column: start column
  ]
  "--- format"
  formatsDo: aBlock [
    grid selTop to: grid selBottom do: [:r | grid selLeft to: grid selRight do: [:c | | f |
      f := (sheet formatAtRow: r column: c) ifNil: [SheetFormat new] ifNotNil: [:x | x copy].
      aBlock value: f.
      sheet setFormat: (f isEmpty ifTrue: [nil] ifFalse: [f]) row: r column: c]].
    grid invalidate
  ]
  askDecimals [
    window ask: 'Décimales (vide : aucune) :' initial: '2' then: [:s | | n |
      n := s trimSeparators isEmpty ifTrue: [nil] ifFalse: [s trimSeparators asInteger].
      self formatsDo: [:f | f decimals: (n isNil ifTrue: [nil] ifFalse: [(n max: 0) min: 15])]]
  ]
  toggleBold [
    | b |
    b := ((sheet formatAtRow: grid row column: grid col) ifNil: [SheetFormat new]) bold not.
    self formatsDo: [:f | f bold: b]
  ]
  align: aSymbol [ self formatsDo: [:f | f align: aSymbol] ]
  chooseFill [
    window ask: 'Fond (' , ((SheetView colorNames collect: [:s | s asString]) inject: '' into: [:a :b | a isEmpty ifTrue: [b] ifFalse: [a , ' ' , b]]) , ', vide : aucun) :' initial: '' then: [:s | | c |
      c := s trimSeparators.
      self formatsDo: [:f | f fill: (c isEmpty ifTrue: [nil] ifFalse: [c asSymbol])]]
  ]
  clearFormat [ self formatsDo: [:f | f decimals: nil; align: nil; bold: false; fill: nil] ]
  "--- case"
  inspectValue [
    | v |
    v := (sheet cellAtRow: grid row column: grid col) ifNotNil: [:c | c value].
    Inspector inspect: v in: desktop
  ]
  explain [
    | v |
    v := sheet valueAtRow: grid row column: grid col.
    v isSheetFault ifFalse: [^desktop message: 'Pas d''erreur dans ' , grid address].
    window alert: v description
  ]
  "rejoue la formule de la case dans le débogueur (arrêtée à sa première ligne)"
  debugFormula [
    | cell |
    cell := sheet cellAtRow: grid row column: grid col.
    (cell isNil or: [cell hasFormula not]) ifTrue: [^desktop message: 'Pas de formule dans ' , grid address].
    ToolJob run: [cell debugIn: Debugger] in: desktop then: [:r | ]
  ]
  "--- macros (99-sheetscript.st) : au plus neuf, choisies par leur chiffre, sur la sélection"
  selectionRange [ ^SheetRange sheet: sheet left: grid selLeft right: grid selRight top: grid selTop bottom: grid selBottom owner: nil ]
  chooseMacro [
    | ms w |
    ms := sheet allMacros.
    ms isEmpty ifTrue: [^desktop message: 'Pas de macro (aSheet macro: ''nom'' do: [:sheet :range | …] ou <macro: ''nom''>)'].
    ms := ms copyFrom: 1 to: (ms size min: 9).
    w := WriteStream on: String new.
    ms doWithIndex: [:m :i | w print: i; nextPutAll: ' '; nextPutAll: m key; nextPutAll: '  '].
    desktop choose: w contents keys: ('123456789' copyFrom: 1 to: ms size) then: [:k | | i |
      i := (k isString ifTrue: [k first] ifFalse: [k]) value - 48.
      (i between: 1 and: ms size) ifTrue: [self runMacro: (ms at: i) value]]
  ]
  runMacro: aBlock [
    [sheet runMacro: aBlock on: self selectionRange] on: Error do: [:e | desktop message: 'Macro : ' , e messageText]
  ]
  "menu du clic droit"
  contextMenuEntries [ ^super contextMenuEntries ]
]

SheetCell extend [
  "la formule exécutée par aDebugger (debug: [ ]) avec les valeurs actuelles de ses cases"
  debugIn: aDebugger [
    | args |
    block isNil ifTrue: [self compileFormula].
    block isNil ifTrue: [^fault].
    args := slots collect: [:sl | (sl at: 1) == #cell
      ifTrue: [sheet valueAtRow: (sl at: 2) column: (sl at: 3)]
      ifFalse: [SheetRange column: (sl at: 2) sheet: sheet owner: self]].
    ^aDebugger debug: [block valueWithArguments: args]
  ]
]

"commande des shells du bureau"
Command subclass: SheetCommand [
  helpText [ ^'sheet                open an empty sheet (desktop)
  sheet on: aSheet     open a sheet (Sheet new, Sheet named:)' ]
  desktop [ ^Desktop forCommands ifNil: [RunError signal: 'sheet: no desktop (st -i --gui)'] ]
  value [ ^SheetTool openIn: self desktop ]
  on: aSheet [ ^SheetTool openIn: self desktop on: aSheet ]
  printOn: aStream [ aStream nextPutAll: 'sheet' ]
]

Eval [
  Smalltalk at: 'sheet' put: SheetCommand new.
  Application register: SheetTool
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Attr Character ChartView Command Constraint Debugger Desktop Error Fs Horizontal
  Input Inspector Key Label OrderedCollection Rect RunError Sheet SheetCell SheetCellEdit SheetChart SheetCsv
  SheetFileError SheetFormat SheetRange Smalltalk StatusBar String TextView ToolJob Utf8 Vertical View
  WriteStream"
