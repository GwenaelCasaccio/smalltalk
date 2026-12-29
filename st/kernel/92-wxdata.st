"Composants avancés (plan des applications, étape 8) : DataTable (colonnes triables et
 redimensionnables, données paresseuses), Tree (nœuds paresseux), Tabs / TabbedContent, RichLog,
 MarkdownViewer, Sparkline, BarChart, Gauge, Calendar."

"colonne d'une DataTable : titre, largeur (nil = d'après le contenu), alignement, bloc de valeur"
Object subclass: DataColumn [
  | title width align key |
  DataColumn class >> title: aString [ ^self new setTitle: aString ]
  setTitle: aString [ title := aString. align := #left ]
  title [ ^title ]
  width [ ^width ]
  width: n [ width := n ]
  align [ ^align ]
  align: aSymbol [ align := aSymbol ]
  "valeur de la colonne pour une rangée (Array : rang de la colonne, sinon bloc key:)"
  key: aBlock [ key := aBlock ]
  valueIn: row at: i [ ^key isNil ifTrue: [(row isKindOf: SequenceableCollection) ifTrue: [row at: i ifAbsent: [nil]] ifFalse: [row]] ifFalse: [key value: row] ]
]

"table de données : rangées (Array, ou source paresseuse rowCount: / rowAt:), en-tête, curseur de
 rangée (ou de case : cellMode: true), tri par colonne (s ou clic sur l'en-tête : croissant puis
 décroissant), largeurs (+ / - sur la colonne du curseur) ; Entrée → #selected (la rangée).
 Une source paresseuse est appelée au plus une fois par rangée : rangées lues et largeurs calculées
 sont gardées jusqu'à `reload` (données changées) ou un nouveau contenu"
Widget subclass: DataTable [
  | columns rows countBlock rowBlock order sortColumn sortDescending cursor col top left cellMode rowCache autoWidths |
  DataTable class >> columns: titles [ ^self new columns: (titles collect: [:t | DataColumn title: t]) ]
  columns: anArray [ columns := anArray asArray. cursor := 1. col := 1. top := 0. left := 0. cellMode := false ]
  columns [ ^columns ]
  rows: aCollection [ rows := aCollection asArray. countBlock := nil. order := nil. self forgetCaches. self clampCursor. self invalidate ]
  "source paresseuse : nombre de rangées et rangée n (1..)"
  rowCount: countBlk rowAt: rowBlk [ countBlock := countBlk. rowBlock := rowBlk. rows := nil. order := nil. self forgetCaches. self clampCursor ]
  "données de la source changées : rangées et largeurs relues, tri refait"
  reload [
    self forgetCaches.
    order := nil.
    sortColumn isNil ifFalse: [self applySort].
    self clampCursor. self invalidate
  ]
  forgetCaches [ rowCache := nil. autoWidths := nil ]
  cellMode: aBoolean [ cellMode := aBoolean ]
  rowCount [ ^countBlock isNil ifTrue: [rows isNil ifTrue: [0] ifFalse: [rows size]] ifFalse: [countBlock value] ]
  rawRowAt: i [
    countBlock isNil ifTrue: [^rows at: i].
    rowCache isNil ifTrue: [rowCache := Dictionary new].
    rowCache size >= 10000 ifTrue: [rowCache := Dictionary new].
    ^rowCache at: i ifAbsent: [rowCache at: i put: (rowBlock value: i)]
  ]
  "rangée affichée en position i (après tri)"
  rowAt: i [ ^self rawRowAt: (order isNil ifTrue: [i] ifFalse: [order at: i]) ]
  cursor [ ^cursor ]
  cursorColumn [ ^col ]
  selectedRow [ ^self rowCount = 0 ifTrue: [nil] ifFalse: [self rowAt: cursor] ]
  "copie : la case choisie (mode case), sinon les cases de la rangée séparées par des tabulations"
  clipboardText [
    | row s |
    row := self selectedRow.
    row isNil ifTrue: [^nil].
    cellMode ifTrue: [^self cellText: row column: col].
    s := WriteStream on: String new.
    1 to: columns size do: [:i | i > 1 ifTrue: [s tab]. s nextPutAll: (self cellText: row column: i)].
    ^s contents
  ]
  cellText: row column: i [ | v | v := (columns at: i) valueIn: row at: i. ^v isNil ifTrue: [''] ifFalse: [v displayString] ]
  "--- tri"
  sortBy: i [
    sortColumn = i ifTrue: [sortDescending := sortDescending not] ifFalse: [sortColumn := i. sortDescending := false].
    self applySort.
    self invalidate
  ]
  "ordre des rangées d'après la colonne et le sens du tri"
  applySort [
    | n keys i |
    i := sortColumn.
    n := self rowCount.
    keys := (1 to: n) collect: [:k | (columns at: i) valueIn: (self rawRowAt: k) at: i].
    order := ((1 to: n) asArray) sort: [:a :b | | x y |
      x := keys at: a. y := keys at: b.
      sortDescending ifTrue: [self value: y lessOrEqual: x] ifFalse: [self value: x lessOrEqual: y]]; yourself
  ]
  value: a lessOrEqual: b [
    a isNil ifTrue: [^true]. b isNil ifTrue: [^false].
    ((a isKindOf: Magnitude) and: [b isKindOf: a class]) ifTrue: [^a <= b].
    (a isNumber and: [b isNumber]) ifTrue: [^a <= b].
    ^a displayString <= b displayString
  ]
  sortColumn [ ^sortColumn ]
  "--- largeurs : fixées, sinon d'après le titre et les 200 premières rangées"
  widths [
    ^(1 to: columns size) collect: [:i | (columns at: i) width ifNil: [self autoWidthOf: i]]
  ]
  "largeur d'une colonne sans largeur fixée, calculée une fois (titre et 200 premières rangées)"
  autoWidthOf: i [
    (autoWidths isNil or: [autoWidths size ~= columns size]) ifTrue: [autoWidths := Array new: columns size].
    ^(autoWidths at: i) ifNil: [autoWidths at: i put: (self computeWidthOf: i)]
  ]
  computeWidthOf: i [
    | w |
    w := (Utf8 columnsOf: (columns at: i) title) + 2.
    1 to: (self rowCount min: 200) do: [:k | w := w max: (Utf8 columnsOf: (self cellText: (self rowAt: k) column: i))].
    ^w min: 40
  ]
  resizeColumn: i by: n [ | w | w := self widths at: i. (columns at: i) width: (w + n max: 1). self invalidate ]
  "--- curseur"
  clampCursor [ cursor := ((cursor ifNil: [1]) max: 1) min: (self rowCount max: 1) ]
  visibleRows [ ^bounds height - 2 max: 1 ]
  moveTo: i [
    cursor := (i max: 1) min: (self rowCount max: 1).
    cursor - 1 < top ifTrue: [top := cursor - 1].
    cursor - 1 >= (top + self visibleRows) ifTrue: [top := cursor - self visibleRows].
    self invalidate.
    self emit: #highlighted with: self selectedRow
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    self rowCount = 0 ifTrue: [^false].
    c = Key up ifTrue: [self moveTo: cursor - 1. ^true].
    c = Key down ifTrue: [self moveTo: cursor + 1. ^true].
    c = Key pageUp ifTrue: [self moveTo: cursor - self visibleRows. ^true].
    c = Key pageDown ifTrue: [self moveTo: cursor + self visibleRows. ^true].
    c = Key home ifTrue: [self moveTo: 1. ^true].
    c = Key end ifTrue: [self moveTo: self rowCount. ^true].
    c = Key left ifTrue: [cellMode ifTrue: [col := col - 1 max: 1] ifFalse: [left := left - 4 max: 0]. self invalidate. ^true].
    c = Key right ifTrue: [cellMode ifTrue: [col := col + 1 min: columns size] ifFalse: [left := left + 4]. self invalidate. ^true].
    c = Key enter ifTrue: [self emit: #selected with: (cellMode ifTrue: [Array with: self selectedRow with: col] ifFalse: [self selectedRow]). ^true].
    ((Key isPlain: ev) and: [c = 115]) ifTrue: [self sortBy: col. ^true].
    ((Key isPlain: ev) and: [c = 43]) ifTrue: [self resizeColumn: col by: 1. ^true].
    ((Key isPlain: ev) and: [c = 45]) ifTrue: [self resizeColumn: col by: -1. ^true].
    ^false
  ]
  "colonne sous la colonne d'écran x"
  columnAtX: x [
    | ws p |
    ws := self widths. p := left negated.
    1 to: ws size do: [:i | (x >= p and: [x < (p + (ws at: i) + 1)]) ifTrue: [^i]. p := p + (ws at: i) + 1].
    ^nil
  ]
  handleMouse: m [
    | i |
    m isWheelUp ifTrue: [top := top - 3 max: 0. self invalidate. ^true].
    m isWheelDown ifTrue: [top := top + 3 min: (self rowCount - self visibleRows max: 0). self invalidate. ^true].
    (m isPress and: [m isLeft]) ifFalse: [^true].
    m y = 0 ifTrue: [i := self columnAtX: m x. i isNil ifFalse: [self sortBy: i]. ^true].
    m y >= 2 ifTrue: [
      i := top + m y - 1.
      i <= self rowCount ifTrue: [
        (self columnAtX: m x) ifNotNil: [:k | col := k].
        i = cursor ifTrue: [self emit: #selected with: self selectedRow] ifFalse: [self moveTo: i]]].
    ^true
  ]
  drawOn: c [
    | ws t x header sel |
    t := self theme.
    "remplir la vue : le curseur a pu être placé quand elle n'avait pas sa taille"
    top := (top min: (self rowCount - self visibleRows max: 0)) max: 0.
    cursor - 1 >= (top + self visibleRows) ifTrue: [top := cursor - self visibleRows].
    c fill: c bounds attr: t normal.
    ws := self widths.
    x := left negated.
    columns doWithIndex: [:cl :i | | title |
      title := cl title , (sortColumn = i ifTrue: [sortDescending ifTrue: [' ▼'] ifFalse: [' ▲']] ifFalse: ['']).
      c text: title x: x y: 0 width: (ws at: i) attr: t normal + Attr bold.
      x := x + (ws at: i) + 1].
    c fill: (Rect x: 0 y: 1 width: c width height: 1) code: 9472 attr: (Attr fg: 8).
    sel := focused == true ifTrue: [t selectedFocus] ifFalse: [t selected].
    1 to: (self visibleRows min: self rowCount - top) do: [:k | | row a |
      row := self rowAt: top + k.
      a := top + k = cursor ifTrue: [sel] ifFalse: [t normal].
      top + k = cursor ifTrue: [c fill: (Rect x: 0 y: k + 1 width: c width height: 1) attr: (cellMode ifTrue: [t normal] ifFalse: [a])].
      x := left negated.
      columns doWithIndex: [:cl :i | | s w ca |
        s := self cellText: row column: i.
        w := ws at: i.
        ca := (cellMode and: [top + k = cursor and: [i = col]]) ifTrue: [sel] ifFalse: [cellMode ifTrue: [t normal] ifFalse: [a]].
        cl align == #right ifTrue: [s := (String new: (w - (Utf8 columnsOf: s) max: 0) withAll: $ ) , s].
        c text: s x: x y: k + 1 width: w attr: ca.
        x := x + w + 1]]
  ]
]

"arbre aux nœuds paresseux : racines, enfants (childrenBlock: [:n | collection]) demandés au
 dépliement, libellé (labelBlock:) ; → déplie (ou va au premier enfant), ← replie (ou va au
 parent), Espace bascule, Entrée → #selected, curseur déplacé → #highlighted ; molette, clic (▸ / ▾ bascule). Enfants et
 feuilles sont demandés une fois par nœud et gardés jusqu'à `reload`.
 Données vivantes (outils réseau, #141) : keyBlock: [:n | clé] (nœuds recréés à chaque relecture :
 dépliage et curseur suivent la clé, comparée par =, au lieu de l'identité), roots: (nouvelles
 racines, état gardé), attrBlock: [:n | attribut ou nil] (couleur d'un nœud), selectNode:,
 expandAll, expandToDepth:, expandedKeys"
Widget subclass: Tree [
  | roots childrenBlock labelBlock leafBlock expanded cache leaves rows cursor top keyBlock attrBlock |
  Tree class >> roots: aCollection children: aBlock [ ^self new setRoots: aCollection children: aBlock ]
  setRoots: aCollection children: aBlock [
    roots := aCollection asArray. childrenBlock := aBlock. labelBlock := [:n | n displayString].
    expanded := Set new. cursor := 1. top := 0. self forgetCaches.
    self refresh
  ]
  "clé d'un nœud pour l'état (dépliage, curseur) ; par défaut le nœud lui-même (identité)"
  keyBlock: aBlock [ keyBlock := aBlock. expanded := Set new. self refresh ]
  keyOf: n [ ^keyBlock isNil ifTrue: [IdentityKey on: n] ifFalse: [keyBlock value: n] ]
  "attribut d'affichage d'un nœud (Attr…, nil : normal) ; jamais à la place de la sélection"
  attrBlock: aBlock [ attrBlock := aBlock. self invalidate ]
  roots [ ^roots ]
  "nouvelles racines (données relues) : enfants redemandés, dépliage et nœud courant gardés par clé"
  roots: aCollection [
    | k |
    k := self selectedNode ifNotNil: [:n | self keyOf: n].
    roots := aCollection asArray.
    self forgetCaches.
    self refresh.
    k isNil ifFalse: [self selectKey: k]
  ]
  "clés des nœuds dépliés"
  expandedKeys [ ^expanded asArray ]
  "met le curseur sur le nœud (s'il est visible ; sans prévenir, comme une relecture)"
  selectNode: n [ ^self selectKey: (self keyOf: n) ]
  selectKey: k [
    | i |
    i := rows findFirstIndex: [:r | (self keyOf: (r at: 1)) = k].
    i = 0 ifTrue: [^false].
    cursor := i.
    cursor - 1 < top ifTrue: [top := cursor - 1].
    cursor - 1 >= (top + self visibleRows) ifTrue: [top := cursor - self visibleRows].
    self invalidate.
    ^true
  ]
  "déplie tout (enfants demandés jusqu'aux feuilles : pour des arbres finis)"
  expandAll [ self expandToDepth: SmallInteger maxVal ]
  expandToDepth: d [
    roots do: [:r | self expand: r upTo: d].
    self refresh
  ]
  expand: n upTo: d [
    (d <= 0 or: [self isLeaf: n]) ifTrue: [^self].
    expanded add: (self keyOf: n).
    (self childrenOf: n) do: [:c | self expand: c upTo: d - 1]
  ]
  labelBlock: aBlock [ labelBlock := aBlock. self refresh ]
  "nœud sans enfants sans les demander (évite de les calculer pour l'affichage)"
  leafBlock: aBlock [ leafBlock := aBlock. leaves := IdentityDictionary new ]
  forgetCaches [ cache := IdentityDictionary new. leaves := IdentityDictionary new ]
  childrenOf: n [ ^cache at: n ifAbsent: [cache at: n put: (childrenBlock value: n) asArray] ]
  isLeaf: n [
    ^leaves at: n ifAbsent: [
      leaves at: n put: (leafBlock isNil ifTrue: [(self childrenOf: n) isEmpty] ifFalse: [(leafBlock value: n) == true])]
  ]
  isExpanded: n [ ^expanded includes: (self keyOf: n) ]
  "rangées visibles : #(nœud profondeur parent)"
  refresh [
    rows := OrderedCollection new.
    roots do: [:r | self addRow: r depth: 0 parent: nil].
    cursor := (cursor max: 1) min: (rows size max: 1).
    self invalidate
  ]
  addRow: n depth: d parent: p [
    rows add: (Array with: n with: d with: p).
    (self isExpanded: n) ifTrue: [(self childrenOf: n) do: [:c | self addRow: c depth: d + 1 parent: n]]
  ]
  rows [ ^rows ]
  selectedNode [ ^rows isEmpty ifTrue: [nil] ifFalse: [(rows at: cursor) at: 1] ]
  "copie : le libellé du nœud choisi"
  clipboardText [ | n | n := self selectedNode. ^n isNil ifTrue: [nil] ifFalse: [(labelBlock value: n) displayString] ]
  expand: n [ (self isLeaf: n) ifFalse: [expanded add: (self keyOf: n). self refresh. self emit: #expanded with: n] ]
  collapse: n [ expanded remove: (self keyOf: n) ifAbsent: [nil]. self refresh ]
  toggle: n [ (self isExpanded: n) ifTrue: [self collapse: n] ifFalse: [self expand: n] ]
  "oublie les enfants calculés (données changées)"
  reload [ self forgetCaches. self refresh ]
  visibleRows [ ^bounds height max: 1 ]
  moveTo: i [
    cursor := (i max: 1) min: (rows size max: 1).
    cursor - 1 < top ifTrue: [top := cursor - 1].
    cursor - 1 >= (top + self visibleRows) ifTrue: [top := cursor - self visibleRows].
    self invalidate.
    self emit: #highlighted with: self selectedNode
  ]
  handleKey: ev [
    | c n r |
    c := Key code: ev.
    rows isEmpty ifTrue: [^false].
    r := rows at: cursor. n := r at: 1.
    c = Key up ifTrue: [self moveTo: cursor - 1. ^true].
    c = Key down ifTrue: [self moveTo: cursor + 1. ^true].
    c = Key pageUp ifTrue: [self moveTo: cursor - self visibleRows. ^true].
    c = Key pageDown ifTrue: [self moveTo: cursor + self visibleRows. ^true].
    c = Key right ifTrue: [
      (self isExpanded: n) ifTrue: [(self isLeaf: n) ifFalse: [self moveTo: cursor + 1]] ifFalse: [self expand: n].
      ^true].
    c = Key left ifTrue: [
      (self isExpanded: n)
        ifTrue: [self collapse: n]
        ifFalse: [(r at: 3) isNil ifFalse: [self moveTo: (rows findFirstIndex: [:x | (x at: 1) == (r at: 3)])]].
      ^true].
    c = 32 ifTrue: [self toggle: n. ^true].
    c = Key enter ifTrue: [self emit: #selected with: n. ^true].
    ^false
  ]
  handleMouse: m [
    | i r |
    m isWheelUp ifTrue: [top := top - 3 max: 0. self invalidate. ^true].
    m isWheelDown ifTrue: [top := top + 3 min: (rows size - self visibleRows max: 0). self invalidate. ^true].
    (m isPress and: [m isLeft]) ifFalse: [^true].
    i := top + m y + 1.
    i > rows size ifTrue: [^true].
    r := rows at: i.
    m x = ((r at: 2) * 2) ifTrue: [self toggle: (r at: 1). ^true].
    i = cursor ifTrue: [self emit: #selected with: (r at: 1)] ifFalse: [self moveTo: i].
    ^true
  ]
  drawOn: c [
    | t sel |
    t := self theme.
    c fill: c bounds attr: t normal.
    sel := focused == true ifTrue: [t selectedFocus] ifFalse: [t selected].
    1 to: (self visibleRows min: rows size - top) do: [:k | | r n mark a |
      r := rows at: top + k. n := r at: 1.
      mark := (self isLeaf: n) ifTrue: ['  '] ifFalse: [(self isExpanded: n) ifTrue: ['▾ '] ifFalse: ['▸ ']].
      a := top + k = cursor ifTrue: [sel] ifFalse: [(attrBlock isNil ifTrue: [nil] ifFalse: [attrBlock value: n]) ifNil: [t normal]].
      c text: (String new: (r at: 2) * 2 withAll: $ ) , mark , (labelBlock value: n) displayString x: 0 y: k - 1 width: c width attr: (c ui: a)]
  ]
]

"clé d'état d'un nœud comparée par identité (Tree sans keyBlock:)"
Object subclass: IdentityKey [
  | object |
  IdentityKey class >> on: anObject [ ^self new setObject: anObject ]
  setObject: anObject [ object := anObject ]
  object [ ^object ]
  = other [ ^other class == IdentityKey and: [other object == object] ]
  hash [ ^object identityHash ]
]

Collection extend [
  "rang (1..) du premier élément qui vérifie aBlock, 0 sinon"
  findFirstIndex: aBlock [ | i | i := 0. self do: [:e | i := i + 1. (aBlock value: e) ifTrue: [^i]]. ^0 ]
]

"barre d'onglets : titres, onglet actif ; ← / → (quand elle a le focus), clic ; #tabChanged"
Widget subclass: Tabs [
  | titles active |
  Tabs class >> titles: anArray [ ^self new titles: anArray; yourself ]
  titles: anArray [ titles := anArray asArray. active := 1 ]
  titles [ ^titles ]
  active [ ^active ]
  active: i [
    (i between: 1 and: titles size) ifFalse: [^self].
    i = active ifTrue: [^self].
    active := i.
    self invalidate.
    self emit: #tabChanged with: i
  ]
  preferredHeight [ ^1 ]
  tabRanges [
    | x r |
    x := 0. r := OrderedCollection new.
    titles doWithIndex: [:t :i | | w b |
      w := (Utf8 columnsOf: t) + 2.
      b := (self propertyAt: #badges) isNil ifTrue: [nil] ifFalse: [(self propertyAt: #badges) at: i ifAbsent: [nil]].
      b isNil ifFalse: [w := w + (Utf8 columnsOf: b) + 1].
      r add: (Array with: x with: w). x := x + w + 1].
    ^r
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    c = Key left ifTrue: [self active: (active - 2) \\ titles size + 1. ^true].
    c = Key right ifTrue: [self active: active \\ titles size + 1. ^true].
    ^false
  ]
  handleMouse: m [
    (m isPress and: [m isLeft]) ifTrue: [
      self tabRanges doWithIndex: [:r :i | (m x >= (r at: 1) and: [m x < ((r at: 1) + (r at: 2))]) ifTrue: [self active: i]]].
    ^true
  ]
  drawOn: c [
    | t |
    t := self theme.
    c fill: c bounds attr: t normal.
    self tabRanges doWithIndex: [:r :i | | a |
      a := i = active
        ifTrue: [(focused == true ifTrue: [t selectedFocus] ifFalse: [t selected])]
        ifFalse: [t dim].
      c text: ' ' , (titles at: i) , ' ' x: (r at: 1) y: 0 attr: a.
      "pastille (badge:at:, 92-wynav.st)"
      ((self propertyAt: #badges) notNil and: [((self propertyAt: #badges) at: i ifAbsent: [nil]) notNil]) ifTrue: [
        c text: ((self propertyAt: #badges) at: i) x: (r at: 1) + (Utf8 columnsOf: (titles at: i)) + 2 y: 0 attr: (BadgeView attrFor: #accent)]]
  ]
]

"onglets et leurs contenus : seul le contenu de l'onglet actif est montré (et focalisable) ;
 Ctrl-PageUp / Ctrl-PageDown changent d'onglet depuis le contenu"
View subclass: TabbedContent [
  | tabs panes |
  TabbedContent class >> new [ ^self basicNew initView setUp ]
  setUp [ panes := OrderedCollection new. tabs := Tabs titles: #(). tabs parent: self. tabs on: #tabChanged do: [:m | self layout. self invalidate] ]
  add: aView title: aString [
    panes add: aView. aView parent: self.
    tabs titles: (tabs titles , (Array with: aString)).
    tabs active: 1.
    self layout.
    ^aView
  ]
  tabs [ ^tabs ]
  activePane [ ^panes isEmpty ifTrue: [nil] ifFalse: [panes at: tabs active] ]
  select: i [ tabs active: i ]
  children [ ^self activePane isNil ifTrue: [Array with: tabs] ifFalse: [Array with: tabs with: self activePane] ]
  layout [
    tabs bounds: (Rect x: 0 y: 0 width: bounds width height: 1).
    self activePane isNil ifFalse: [self activePane bounds: (Rect x: 0 y: 1 width: bounds width height: (bounds height - 1 max: 0))]
  ]
  bubbleKey: ev [
    | c |
    (Key ctrl: ev) ifFalse: [^false].
    c := Key code: ev.
    c = Key pageDown ifTrue: [tabs active: tabs active \\ panes size + 1. ^true].
    c = Key pageUp ifTrue: [tabs active: (tabs active - 2) \\ panes size + 1. ^true].
    ^false
  ]
  drawOn: c [ self drawChildrenOn: c ]
]

"journal en texte riche (RichText) : write: ajoute une ligne, au plus maxLines ; suit la fin tant
 qu'on n'est pas remonté (↑ ↓ pages, Fin, molette)"
Widget subclass: RichLog [
  | lines maxLines top follow |
  initView [ super initView. lines := OrderedCollection new. maxLines := 1000. top := 0. follow := true ]
  maxLines: n [ maxLines := n ]
  lines [ ^lines ]
  write: aString [
    (aString splitLines ifEmpty: [#('')]) do: [:l | lines add: (RichText parse: l)].
    [lines size > maxLines] whileTrue: [lines removeFirst. top := top - 1 max: 0].
    follow ifTrue: [self scrollToEnd].
    self invalidate
  ]
  clear [ lines := OrderedCollection new. top := 0. follow := true. self invalidate ]
  plainLines [ ^lines collect: [:l | l plainText] ]
  visibleRows [ ^bounds height max: 1 ]
  scrollToEnd [ top := lines size - self visibleRows max: 0 ]
  scrollBy: n [
    top := (top + n max: 0) min: (lines size - self visibleRows max: 0).
    follow := top >= (lines size - self visibleRows max: 0).
    self invalidate
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    c = Key up ifTrue: [self scrollBy: -1. ^true].
    c = Key down ifTrue: [self scrollBy: 1. ^true].
    c = Key pageUp ifTrue: [self scrollBy: self visibleRows negated. ^true].
    c = Key pageDown ifTrue: [self scrollBy: self visibleRows. ^true].
    c = Key end ifTrue: [follow := true. self scrollToEnd. self invalidate. ^true].
    c = Key home ifTrue: [self scrollBy: lines size negated. ^true].
    ^false
  ]
  handleMouse: m [
    m isWheelUp ifTrue: [self scrollBy: -3. ^true].
    m isWheelDown ifTrue: [self scrollBy: 3. ^true].
    ^false
  ]
  drawOn: c [
    c fill: c bounds attr: self theme normal.
    1 to: (self visibleRows min: lines size - top) do: [:k | (lines at: top + k) drawOn: c x: 0 y: k - 1]
  ]
]

Collection extend [ ifEmpty: aBlock [ ^self isEmpty ifTrue: [aBlock value] ifFalse: [self] ] ]

"Markdown (sous-ensemble) : titres #, ##, ###, paragraphes (coupés à la largeur), listes - et *,
 blocs de code ```, citations >, code `x`, **gras**, *italique*, règle --- , liens [texte](cible) ;
 défilement. Un lien s'active au clic, ou par Tab (lien suivant, puis la vue suivante) et Entrée :
 onLink: reçoit la cible (texte sans espace, interprété par l'application)."
Widget subclass: MarkdownViewer [
  | source rendered width top links pending focusedLink onLink |
  markdown: aString [ source := aString. rendered := nil. links := nil. top := 0. focusedLink := 0. self invalidate ]
  "garde la position de lecture (contenu mis à jour, par exemple un résultat affiché)"
  updateMarkdown: aString [
    | old |
    old := top.
    source := aString. rendered := nil. links := nil.
    top := old. focusedLink := focusedLink ifNil: [0].
    self invalidate
  ]
  source [ ^source ]
  onLink: aBlock [ onLink := aBlock ]
  "lignes rendues pour la largeur w : Array de #(texte riche, retrait)"
  renderedFor: w [
    (rendered notNil and: [width = w]) ifTrue: [^rendered].
    width := w.
    links := OrderedCollection new. pending := OrderedCollection new.
    rendered := self render: w.
    links := links asArray.
    ^rendered
  ]
  "liens rendus pour la largeur w : #(ligne colonneDébut colonneFin cible libellé), ligne à partir de 1"
  linksFor: w [ self renderedFor: w. ^links ]
  linkTargets: w [ ^(self linksFor: w) collect: [:l | l at: 4] ]
  "une ligne de texte riche ; ses segments [lk] sont les liens, dans l'ordre des cibles relevées"
  add: markup to: out [
    | rt x |
    rt := RichText parse: markup.
    x := 0.
    rt segments do: [:s | | n |
      n := Utf8 columnsOf: (s at: 1).
      ((s at: 2) includes: #lk) ifTrue: [
        pending isEmpty ifFalse: [links add: {out size + 1. x. x + n. pending removeFirst. s at: 1}]].
      x := x + n].
    out add: rt
  ]
  render: w [
    | out code para flush |
    out := OrderedCollection new.
    code := false.
    para := WriteStream on: String new.
    flush := [para contents isEmpty ifFalse: [(self wrap: para contents width: w) do: [:l | self add: (self inline: l) to: out]]. para := WriteStream on: String new].
    (source ifNil: ['']) splitLines do: [:raw | | l |
      l := raw.
      (l startsWith: '```')
        ifTrue: [flush value. code := code not]
        ifFalse: [
          code
            ifTrue: [out add: (RichText new setSegments: {{'  ' , l. #(#muted)}})]
            ifFalse: [
              l trimSeparators isEmpty ifTrue: [flush value. out add: (RichText parse: '')] ifFalse: [
              (l startsWith: '### ') ifTrue: [flush value. out add: (RichText parse: '[b]' , (self escape: (l copyFrom: 5 to: l size)) , '[/b]')] ifFalse: [
              (l startsWith: '## ') ifTrue: [flush value. out add: (RichText parse: '[accent][b]' , (self escape: (l copyFrom: 4 to: l size)) , '[/b][/accent]')] ifFalse: [
              (l startsWith: '# ') ifTrue: [flush value. out add: (RichText parse: '[accent][b][u]' , (self escape: (l copyFrom: 3 to: l size)) , '[/u][/b][/accent]')] ifFalse: [
              (l = '---') ifTrue: [flush value. out add: (RichText parse: '[muted]' , (String new: (w min: 60) withAll: $-) , '[/muted]')] ifFalse: [
              ((l startsWith: '- ') or: [l startsWith: '* ']) ifTrue: [
                flush value.
                (self wrap: (l copyFrom: 3 to: l size) width: w - 2) doWithIndex: [:x :i | self add: (i = 1 ifTrue: ['• '] ifFalse: ['  ']) , (self inline: x) to: out]] ifFalse: [
              (l startsWith: '> ') ifTrue: [flush value. self add: '[muted]│ ' , (self inline: (l copyFrom: 3 to: l size)) , '[/muted]' to: out] ifFalse: [
                para contents isEmpty ifFalse: [para space]. para nextPutAll: (self protectLinks: l trimSeparators)]]]]]]]]]].
    flush value.
    ^out asArray
  ]
  "les crochets du texte ne doivent pas devenir des balises"
  escape: s [
    | out |
    out := WriteStream on: String new.
    s do: [:c | c = $[ ifTrue: [out nextPut: $[]. out nextPut: c].
    ^out contents
  ]
  "fin (indice de la parenthèse fermante) du lien [texte](cible) qui commence en i, 0 sinon"
  linkEndIn: s at: i [
    | k m |
    k := i + 1.
    [k <= s size and: [((s at: k) = $]) not]] whileTrue: [
      ((s at: k) = $[ or: [(s at: k) = $(]) ifTrue: [^0]. k := k + 1].
    (k > s size or: [k = (i + 1) or: [k = s size or: [((s at: k + 1) = $() not]]]) ifTrue: [^0].
    m := k + 2.
    [m <= s size and: [((s at: m) = $)) not]] whileTrue: [
      ((s at: m) isSeparator or: [(s at: m) = $( or: [(s at: m) = $[]]) ifTrue: [^0]. m := m + 1].
    (m > s size or: [m = (k + 2)]) ifTrue: [^0].
    ^m
  ]
  "les blancs d'un libellé de lien ne coupent pas la ligne (caractère 31 le temps de la coupe, rendu en espace)"
  protectLinks: s [
    | out i nbsp |
    (s includes: $]) ifFalse: [^s].
    nbsp := String with: (Character value: 31).
    out := WriteStream on: String new.
    i := 1.
    [i <= s size] whileTrue: [| j |
      j := (s at: i) = $[ ifTrue: [self linkEndIn: s at: i] ifFalse: [0].
      j > 0
        ifTrue: [(s copyFrom: i to: j) do: [:c | c = $  ifTrue: [out nextPutAll: nbsp] ifFalse: [out nextPut: c]]. i := j + 1]
        ifFalse: [out nextPut: (s at: i). i := i + 1]].
    ^out contents
  ]
  "texte visible d'un mot (libellés des liens à la place de leur syntaxe)"
  visibleText: s [
    | out i |
    (s includes: $]) ifFalse: [^s].
    out := WriteStream on: String new.
    i := 1.
    [i <= s size] whileTrue: [| j |
      j := (s at: i) = $[ ifTrue: [self linkEndIn: s at: i] ifFalse: [0].
      j > 0
        ifTrue: [out nextPutAll: ((s copyFrom: i + 1 to: (self find: $] in: s from: i) - 1) collect: [:ch | ch value = 31 ifTrue: [$ ] ifFalse: [ch]]). i := j + 1]
        ifFalse: [out nextPut: (s at: i). i := i + 1]].
    ^out contents
  ]
  "**gras**, *italique*, `code`, [lien](cible) → balises du texte riche"
  inline: s [
    | out i |
    out := WriteStream on: String new.
    i := 1.
    [i <= s size] whileTrue: [| c j |
      c := s at: i.
      j := c = $[ ifTrue: [self linkEndIn: s at: i] ifFalse: [0].
      j > 0
        ifTrue: [| k label |
          k := self find: $] in: s from: i.
          label := (s copyFrom: i + 1 to: k - 1) collect: [:ch | ch value = 31 ifTrue: [$ ] ifFalse: [ch]].
          pending isNil ifFalse: [pending add: (s copyFrom: k + 2 to: j - 1)].
          out nextPutAll: '[accent][u][lk]'; nextPutAll: (self escape: label); nextPutAll: '[/lk][/u][/accent]'.
          i := j + 1]
        ifFalse: [
      ((c = $*) and: [i < s size and: [(s at: i + 1) = $*]])
        ifTrue: [j := s indexOfSubstring: '**' startingAt: i + 2.
          j > 0 ifTrue: [out nextPutAll: '[b]'; nextPutAll: (self escape: (s copyFrom: i + 2 to: j - 1)); nextPutAll: '[/b]'. i := j + 2] ifFalse: [out nextPut: c. i := i + 1]]
        ifFalse: [
          c = $` ifTrue: [j := self find: $` in: s from: i + 1.
            j > 0 ifTrue: [out nextPutAll: '[accent]'; nextPutAll: (self escape: (s copyFrom: i + 1 to: j - 1)); nextPutAll: '[/accent]'. i := j + 1] ifFalse: [out nextPut: c. i := i + 1]]
          ifFalse: [
            (c = $* and: [i < s size]) ifTrue: [j := self find: $* in: s from: i + 1.
              j > (i + 1) ifTrue: [out nextPutAll: '[i]'; nextPutAll: (self escape: (s copyFrom: i + 1 to: j - 1)); nextPutAll: '[/i]'. i := j + 1] ifFalse: [out nextPut: c. i := i + 1]]
            ifFalse: [c = $[ ifTrue: [out nextPut: $[]. out nextPut: c. i := i + 1]]]]].
    ^out contents
  ]
  find: aChar in: t from: i [ i to: t size do: [:k | (t at: k) = aChar ifTrue: [^k]]. ^0 ]
  "coupe aux blancs pour tenir dans w colonnes"
  wrap: s width: w [
    | r line cols |
    r := OrderedCollection new. line := ''. cols := 0.
    s substrings do: [:word | | n |
      n := Utf8 columnsOf: (self visibleText: word).
      (line isEmpty not and: [cols + 1 + n > w])
        ifTrue: [r add: line. line := word. cols := n]
        ifFalse: [line isEmpty ifTrue: [line := word. cols := n] ifFalse: [line := line , ' ' , word. cols := cols + 1 + n]]].
    line isEmpty ifFalse: [r add: line].
    ^r
  ]
  plainLines: w [ ^(self renderedFor: w) collect: [:l | l plainText] ]
  "--- liens au clavier : Tab va au lien suivant tant qu'il y en a un, Entrée l'active"
  focusedLink [ ^focusedLink ifNil: [0] ]
  focusedTarget [
    | ls |
    ls := self linksFor: bounds width.
    ^(self focusedLink between: 1 and: ls size) ifTrue: [(ls at: self focusedLink) at: 4] ifFalse: [nil]
  ]
  wantsTab [ ^bounds notNil and: [(self linksFor: bounds width) size > self focusedLink] ]
  focused: aBoolean [ super focused: aBoolean. aBoolean ifFalse: [focusedLink := 0] ]
  focusLink: index [
    | l |
    focusedLink := index.
    l := (self linksFor: bounds width) at: index.
    (l at: 1) <= top ifTrue: [top := (l at: 1) - 1].
    (l at: 1) > (top + bounds height) ifTrue: [top := (l at: 1) - bounds height].
    self invalidate
  ]
  "fait voir la ligne du lien de cette cible et les n lignes qui la suivent (rien sans ce lien)"
  revealLink: aTarget lines: n [
    | l h |
    bounds isNil ifTrue: [^self].
    l := (self linksFor: bounds width) detect: [:each | (each at: 4) = aTarget] ifNone: [^self].
    h := bounds height max: 1.
    (l at: 1) + n > (top + h) ifTrue: [top := (l at: 1) + n - h].
    (l at: 1) <= top ifTrue: [top := (l at: 1) - 1].
    self invalidate
  ]
  activateLink: aTarget [ onLink isNil ifFalse: [onLink value: aTarget]. ^true ]
  handleKey: ev [
    | c n |
    c := Key code: ev.
    n := (self renderedFor: bounds width) size.
    (c = Key tab and: [(Key shift: ev) not and: [self wantsTab]]) ifTrue: [self focusLink: self focusedLink + 1. ^true].
    (c = Key enter and: [self focusedTarget notNil]) ifTrue: [^self activateLink: self focusedTarget].
    c = Key up ifTrue: [top := top - 1 max: 0. self invalidate. ^true].
    c = Key down ifTrue: [top := top + 1 min: (n - bounds height max: 0). self invalidate. ^true].
    c = Key pageDown ifTrue: [top := top + bounds height min: (n - bounds height max: 0). self invalidate. ^true].
    c = Key pageUp ifTrue: [top := top - bounds height max: 0. self invalidate. ^true].
    ^false
  ]
  "lien sous la colonne x de la ligne affichée y (0 en haut), nil sinon"
  linkAtX: x y: y [
    ^(self linksFor: bounds width) detect: [:l | (l at: 1) = (top + y + 1) and: [x >= (l at: 2) and: [x < (l at: 3)]]] ifNone: [nil]
  ]
  handleMouse: m [
    | n l |
    n := (self renderedFor: bounds width) size.
    m isWheelUp ifTrue: [top := top - 3 max: 0. self invalidate. ^true].
    m isWheelDown ifTrue: [top := top + 3 min: (n - bounds height max: 0). self invalidate. ^true].
    (self isClick: m) ifFalse: [^false].
    l := self linkAtX: m x y: m y.
    l isNil ifTrue: [^false].
    focusedLink := (self linksFor: bounds width) indexOf: l.
    self invalidate.
    ^self activateLink: (l at: 4)
  ]
  drawOn: c [
    | ls lk |
    c fill: c bounds attr: self theme normal.
    ls := self renderedFor: c width.
    1 to: (c height min: ls size - top) do: [:k | (ls at: top + k) drawOn: c x: 0 y: k - 1].
    (focused == true and: [self focusedLink between: 1 and: links size]) ifTrue: [
      lk := links at: self focusedLink.
      ((lk at: 1) between: top + 1 and: top + c height) ifTrue: [
        c text: (lk at: 5) x: (lk at: 2) y: (lk at: 1) - top - 1 attr: (Theme current styleFor: #selected state: #focus) attr]]
  ]
]

"courbe d'une rangée : les dernières valeurs en ▁▂▃▄▅▆▇█ (min / max de ce qui est montré)"
View subclass: Sparkline [
  | values |
  Bars := nil.
  Sparkline class >> bars [ ^Bars ifNil: [Bars := #('▁' '▂' '▃' '▄' '▅' '▆' '▇' '█')] ]
  values: aCollection [ values := aCollection asArray. self invalidate ]
  preferredHeight [ ^1 ]
  textFor: w [
    | vs lo hi s |
    vs := values isNil ifTrue: [#()] ifFalse: [values copyFrom: ((values size - w + 1) max: 1) to: values size].
    vs isEmpty ifTrue: [^''].
    lo := vs inject: vs first into: [:a :b | a min: b].
    hi := vs inject: vs first into: [:a :b | a max: b].
    s := WriteStream on: String new.
    vs do: [:v | s nextPutAll: (self class bars at: (hi = lo ifTrue: [4] ifFalse: [(v - lo) * 7 // (hi - lo) + 1]))].
    ^s contents
  ]
  drawOn: c [ c fill: c bounds attr: self theme normal. c text: (self textFor: c width) x: 0 y: 0 attr: (Theme current styleFor: #accent state: #normal) attr ]
]

"barres horizontales : Associations libellé -> valeur, barre proportionnelle au maximum"
View subclass: BarChart [
  | data |
  data: assocs [ data := assocs asArray. self invalidate ]
  preferredHeight [ ^data isNil ifTrue: [1] ifFalse: [data size max: 1] ]
  linesFor: w [
    | lw vw max |
    data isNil ifTrue: [^#()].
    lw := data inject: 0 into: [:a :d | a max: (Utf8 columnsOf: d key displayString)].
    vw := data inject: 0 into: [:a :d | a max: d value printString size].
    max := data inject: 1 into: [:a :d | a max: d value].
    ^data collect: [:d | | n bar |
      n := (w - lw - vw - 3 max: 1) * d value // max.
      bar := String new: 0.
      bar := (1 to: n) inject: '' into: [:acc :i | acc , '█'].
      (d key displayString , (String new: lw - (Utf8 columnsOf: d key displayString) withAll: $ )) , ' ' , bar , ' ' , d value printString]
  ]
  drawOn: c [
    c fill: c bounds attr: self theme normal.
    (self linesFor: c width) doWithIndex: [:l :i | c text: l x: 0 y: i - 1 width: c width attr: self theme normal]
  ]
]

"jauge (ratatui Gauge) : barre pleine largeur, pourcentage (ou libellé) au milieu"
ProgressBar subclass: Gauge [
  | label |
  label: aString [ label := aString ]
  total [ ^super total ifNil: [100] ]
  fraction [ ^(self value * 1000 // (self total max: 1) min: 1000) max: 0 ]
  drawOn: c [
    | n t x on off |
    on := (Theme current styleFor: #accent state: #normal) attr.
    n := c width * self fraction // 1000.
    c fill: c bounds attr: self theme normal.
    c fill: (Rect x: 0 y: 0 width: n height: c height) code: 9608 attr: on.
    t := label isNil ifTrue: [self percentText] ifFalse: [label , ' ' , self percentText].
    x := (c width - (Utf8 columnsOf: t)) // 2 max: 0.
    c text: t x: x y: c height // 2 attr: Attr bold
  ]
]

"calendrier d'un mois : jour choisi (flèches : jour et semaine, PageUp / PageDown : mois), jours
 marqués (marks:), aujourd'hui souligné ; Entrée → #selected avec la Date"
Widget subclass: Calendar [
  | date marks |
  date [ ^date ifNil: [date := Date today] ]
  date: aDate [ date := aDate. self invalidate. self emit: #changed with: aDate ]
  marks: aCollection [ marks := aCollection asSet. self invalidate ]
  preferredHeight [ ^8 ]
  preferredWidth [ ^22 ]
  handleKey: ev [
    | c d |
    c := Key code: ev. d := self date.
    c = Key left ifTrue: [self date: d - 1. ^true].
    c = Key right ifTrue: [self date: d + 1. ^true].
    c = Key up ifTrue: [self date: d - 7. ^true].
    c = Key down ifTrue: [self date: d + 7. ^true].
    c = Key pageUp ifTrue: [self date: (d addMonths: -1). ^true].
    c = Key pageDown ifTrue: [self date: (d addMonths: 1). ^true].
    c = Key enter ifTrue: [self emit: #selected with: d. ^true].
    ^false
  ]
  "case (colonne, rangée) du jour n du mois affiché"
  firstColumn [ ^self date firstOfMonth dayOfWeek ]
  dayAtX: x y: y [
    | col n |
    (y < 2 or: [x \\ 3 = 2]) ifTrue: [^nil].
    col := x // 3 + 1.
    n := (y - 2) * 7 + col - self firstColumn + 1.
    (n between: 1 and: self date daysInMonth) ifFalse: [^nil].
    ^Date year: self date year month: self date month day: n
  ]
  handleMouse: m [
    | d |
    (m isPress and: [m isLeft]) ifFalse: [^true].
    d := self dayAtX: m x y: m y.
    d isNil ifFalse: [d = self date ifTrue: [self emit: #selected with: d] ifFalse: [self date: d]].
    ^true
  ]
  lines [
    | d first col row r line |
    d := self date. first := self firstColumn.
    r := OrderedCollection new.
    r add: d monthName , ' ' , d year printString.
    r add: 'lu ma me je ve sa di'.
    line := WriteStream on: String new.
    (first - 1) timesRepeat: [line nextPutAll: '   '].
    col := first.
    1 to: d daysInMonth do: [:n |
      line nextPutAll: (n < 10 ifTrue: [' '] ifFalse: ['']) , n printString.
      col = 7 ifTrue: [r add: line contents. line := WriteStream on: String new. col := 1] ifFalse: [line space. col := col + 1]].
    line contents isEmpty ifFalse: [r add: line contents].
    ^r
  ]
  drawOn: c [
    | t d first |
    t := self theme.
    d := self date. first := self firstColumn.
    c fill: c bounds attr: t normal.
    c text: d monthName , ' ' , d year printString x: 0 y: 0 attr: t normal + Attr bold.
    c text: 'lu ma me je ve sa di' x: 0 y: 1 attr: t dim.
    1 to: d daysInMonth do: [:n | | k x y day a |
      k := first - 1 + n - 1.
      x := k \\ 7 * 3. y := k // 7 + 2.
      day := Date year: d year month: d month day: n.
      a := t normal.
      (marks notNil and: [marks includes: day]) ifTrue: [a := (Theme current styleFor: #accent state: #normal) attr].
      day isToday ifTrue: [a := a + Attr underline].
      n = d day ifTrue: [a := focused == true ifTrue: [t selectedFocus] ifFalse: [t selected]].
      c text: (n < 10 ifTrue: [' '] ifFalse: ['']) , n printString x: x y: y attr: a]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Attr BadgeView Character Collection Date Dictionary IdentityDictionary Key Magnitude Object
  OrderedCollection ProgressBar Rect RichText SequenceableCollection Set SmallInteger String Theme Utf8 View
  Widget WriteStream"
