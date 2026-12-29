"Vues de données et d'images (épique #504, étapes 8, 9, 10 et 16) : barre de défilement réutilisable
 (ScrollBar, dont se servent ScrollView, Tree, ListBox et TreeTable), liste à source paresseuse et à
 sélection multiple (ListBox), arbre à colonnes (TreeTable), image (ImageView) et dessin de
 l'application (DrawingView).
 Images et dessins : au terminal, deux pixels par cellule (demi-bloc ▀, couleur la plus proche des
 256) ; à l'écran natif, une décoration #image dont les données sont l'image réduite à 128 × 128
 pixels au plus (octets RGB : elles viennent aussi des VM enfants, vérifiées), mise à l'échelle."

"barre de défilement : total, part visible, position (0 à total - visible) ; verticale (défaut) ou
 horizontale ; molette de trois, appui et glissé sur la piste (la position suit le pointeur), à
 l'écran natif les deux flèches groupées en bas (NeXT) ; onScroll: reçoit la nouvelle position"
View subclass: ScrollBar [
  | total visible position vertical onScroll |
  initView [ super initView. total := 0. visible := 0. position := 0. vertical := true ]
  vertical [ ^vertical ]
  vertical: aBoolean [ vertical := aBoolean ]
  onScroll: aBlock [ onScroll := aBlock ]
  total [ ^total ]
  visible [ ^visible ]
  position [ ^position ]
  total: t visible: v position: p [ total := t max: 0. visible := v max: 0. position := (p max: 0) min: self maxPosition ]
  maxPosition [ ^total - visible max: 0 ]
  isNeeded [ ^total > visible ]
  position: p [
    | q |
    q := (p max: 0) min: self maxPosition.
    q = position ifTrue: [^false].
    position := q.
    self invalidate.
    onScroll isNil ifFalse: [onScroll value: q].
    ^true
  ]
  canFocus [ ^false ]
  length [ ^(vertical ifTrue: [bounds height] ifFalse: [bounds width]) max: 1 ]
  breadth [ ^vertical ifTrue: [bounds width] ifFalse: [bounds height] ]
  preferredWidth [ ^vertical ifTrue: [1] ifFalse: [nil] ]
  preferredHeight [ ^vertical ifTrue: [nil] ifFalse: [1] ]
  "{position. taille} de l'ascenseur en cellules, nil si tout se voit"
  thumb [
    | h size |
    self isNeeded ifFalse: [^nil].
    h := self length.
    size := (h * visible quo: total) max: 1.
    ^{(h - size) * position quo: (self maxPosition max: 1). size}
  ]
  handleMouse: m [
    | p |
    self isNeeded ifFalse: [^true].
    m isWheelUp ifTrue: [self position: position - 3. ^true].
    m isWheelDown ifTrue: [self position: position + 3. ^true].
    p := vertical ifTrue: [m y] ifFalse: [m x].
    (m isPress and: [vertical and: [self breadth > 1 and: [p >= (self length - 2)]]]) ifTrue: [
      self position: position + (p = (self length - 2) ifTrue: [-1] ifFalse: [1]). ^true].
    (m isPress or: [m isDrag]) ifTrue: [self position: (self maxPosition * p quo: (self length - 1 max: 1))].
    ^true
  ]
  drawOn: c [
    | t |
    t := self thumb.
    t isNil ifTrue: [^self].
    0 to: self length - 1 do: [:i | | on |
      on := i >= t first and: [i < (t first + t last)].
      vertical
        ifTrue: [c text: (on ifTrue: ['█'] ifFalse: ['│']) x: 0 y: i attr: (Attr fg: 8)]
        ifFalse: [c text: (on ifTrue: ['█'] ifFalse: ['─']) x: i y: 0 attr: (Attr fg: 8)]].
    (vertical and: [c isDecorating]) ifTrue: [c decorate: #scroll rect: (Rect x: 0 y: 0 width: self breadth height: self length) data: t]
  ]
]

View extend [
  "barre de défilement verticale d'une vue de rangées (gardée dans ses propriétés)"
  rowsBar [
    ^(self propertyAt: #rowsBar) ifNil: [ | b |
      b := ScrollBar new.
      b parent: self.
      self propertyAt: #rowsBar put: b]
  ]
  "largeur de la barre : une colonne au terminal, deux à l'écran natif"
  rowsBarWidth [ ^(self nativeLook and: [bounds width > 8]) ifTrue: [2] ifFalse: [1] ]
  "pose la barre (total rangées, visible, première montrée) au bord droit ; rend la largeur prise"
  placeRowsBar: total visible: v top: t [
    | b w |
    b := self rowsBar.
    total > v ifFalse: [b total: 0 visible: 0 position: 0. ^0].
    w := self rowsBarWidth.
    b total: total visible: v position: t.
    b bounds: (Rect x: bounds width - w y: bounds height - v width: w height: v).
    ^w
  ]
]

"liste : éléments donnés (items:) ou source paresseuse (count: [nombre] item: [:i | élément] :
 un élément n'est demandé que pour être montré, puis gardé jusqu'à reload) ; curseur ; sélection
 multiple (multiple: true) : Maj+↑↓ ou Maj+clic étendent depuis l'ancre, Ctrl+Espace ou Ctrl+clic
 basculent, Ctrl+A choisit tout ; Entrée ou double appui ouvrent (onOpen:, #opened) ; messages
 #highlighted (curseur) et #selectionChanged (éléments choisis)"
View subclass: ListBox [
  | items countBlock itemBlock labelBlock count cache cursor top selection anchor multiple onOpen |
  ListBox class >> items: aCollection [ ^self new items: aCollection; yourself ]
  ListBox class >> count: cBlock item: iBlock [ ^self new count: cBlock item: iBlock; yourself ]
  initView [
    super initView.
    items := #(). labelBlock := [:e | e displayString].
    cursor := 0. top := 0. selection := Set new. multiple := false.
    cache := Dictionary new
  ]
  items: aCollection [ items := aCollection asArray. countBlock := nil. itemBlock := nil. self reload ]
  count: cBlock item: iBlock [ countBlock := cBlock. itemBlock := iBlock. items := nil. self reload ]
  labelBlock: aBlock [ labelBlock := aBlock. self invalidate ]
  multiple [ ^multiple ]
  multiple: aBoolean [ multiple := aBoolean ]
  onOpen: aBlock [ onOpen := aBlock ]
  "données changées : nombre et éléments redemandés, sélection bornée"
  reload [
    count := nil. cache := Dictionary new.
    selection := (selection select: [:i | i <= self size]) asSet.
    cursor := (cursor min: self size) max: (self size > 0 ifTrue: [1] ifFalse: [0]).
    top := top min: (self size - 1 max: 0).
    self invalidate
  ]
  size [ ^count ifNil: [count := countBlock isNil ifTrue: [items size] ifFalse: [(countBlock value) max: 0]] ]
  itemAt: i [
    countBlock isNil ifTrue: [^items at: i].
    ^cache at: i ifAbsent: [cache at: i put: (itemBlock value: i)]
  ]
  labelAt: i [ ^(labelBlock value: (self itemAt: i)) displayString ]
  "éléments demandés à la source (lazy) : pour les tests et la mesure"
  fetchedCount [ ^cache size ]
  cursor [ ^cursor ]
  top [ ^top ]
  selectedItem [ ^cursor = 0 ifTrue: [nil] ifFalse: [self itemAt: cursor] ]
  "indices choisis, croissants (sans sélection multiple : le curseur)"
  selectedIndices [
    multiple ifFalse: [^cursor = 0 ifTrue: [#()] ifFalse: [Array with: cursor]].
    ^selection asSortedCollection asArray
  ]
  selectedItems [ ^self selectedIndices collect: [:i | self itemAt: i] ]
  isSelected: i [ ^multiple ifTrue: [selection includes: i] ifFalse: [i = cursor] ]
  canFocus [ ^true ]
  canSelectAll [ ^multiple ]
  selectAllContent [ multiple ifFalse: [^false]. selection := (1 to: self size) asSet. self changedSelection. ^true ]
  clipboardText [
    | s |
    self selectedIndices isEmpty ifTrue: [^nil].
    s := WriteStream on: String new.
    self selectedIndices do: [:i | s nextPutAll: (self labelAt: i)] separatedBy: [s nl].
    ^s contents
  ]
  visibleRows [ ^bounds height max: 1 ]
  changedSelection [ self invalidate. self emit: #selectionChanged with: self selectedItems ]
  "curseur en i : extend (Maj) étend la sélection depuis l'ancre, sinon elle devient le curseur"
  moveTo: i extend: aBoolean [
    | n |
    n := self size.
    n = 0 ifTrue: [^self].
    cursor := (i max: 1) min: n.
    cursor <= top ifTrue: [top := cursor - 1].
    cursor > (top + self visibleRows) ifTrue: [top := cursor - self visibleRows].
    multiple ifTrue: [
      (aBoolean and: [anchor notNil])
        ifTrue: [selection := ((anchor min: cursor) to: (anchor max: cursor)) asSet]
        ifFalse: [anchor := cursor. selection := Set with: cursor]].
    self invalidate.
    self emit: #highlighted with: self selectedItem.
    self changedSelection
  ]
  toggle: i [
    multiple ifFalse: [^self moveTo: i extend: false].
    (selection includes: i) ifTrue: [selection remove: i] ifFalse: [selection add: i].
    cursor := i. anchor := i.
    self changedSelection
  ]
  open [ cursor = 0 ifTrue: [^false]. onOpen isNil ifFalse: [onOpen value: self selectedItem]. self emit: #opened with: self selectedItem. ^true ]
  handleKey: ev [
    | c sh |
    c := Key code: ev.
    sh := Key shift: ev.
    self size = 0 ifTrue: [^false].
    c = Key up ifTrue: [self moveTo: (cursor - 1 max: 1) extend: sh. ^true].
    c = Key down ifTrue: [self moveTo: cursor + 1 extend: sh. ^true].
    c = Key pageUp ifTrue: [self moveTo: cursor - self visibleRows extend: sh. ^true].
    c = Key pageDown ifTrue: [self moveTo: cursor + self visibleRows extend: sh. ^true].
    c = Key home ifTrue: [self moveTo: 1 extend: sh. ^true].
    c = Key end ifTrue: [self moveTo: self size extend: sh. ^true].
    (multiple and: [c = 0 or: [(Key ctrl: ev) and: [c = 32]]]) ifTrue: [self toggle: (cursor max: 1). ^true].
    (multiple and: [(Key ctrl: ev) and: [c = 97]]) ifTrue: [^self selectAllContent].
    c = Key enter ifTrue: [^self open].
    ^false
  ]
  handleMouse: m [
    | i bw |
    m isWheelUp ifTrue: [top := top - 3 max: 0. self invalidate. ^true].
    m isWheelDown ifTrue: [top := (top + 3) min: (self size - self visibleRows max: 0). self invalidate. ^true].
    bw := self placeRowsBar: self size visible: self visibleRows top: top.
    (bw > 0 and: [m x >= (bounds width - bw)]) ifTrue: [
      self rowsBar onScroll: [:p | top := p. self invalidate].
      ^self rowsBar handleMouse: (m translatedX: (bounds width - bw) negated y: 0)].
    (m isPress and: [m isLeft]) ifFalse: [^true].
    i := top + m y + 1.
    i > self size ifTrue: [^true].
    (multiple and: [m ctrl]) ifTrue: [^self toggle: i].
    (i = cursor and: [m shift not]) ifTrue: [^self open].
    self moveTo: i extend: (multiple and: [m shift]).
    ^true
  ]
  drawOn: c [
    | t bw w sel |
    t := self theme.
    c fill: c bounds attr: t normal.
    bw := self placeRowsBar: self size visible: self visibleRows top: top.
    w := c width - bw.
    sel := focused == true ifTrue: [t selectedFocus] ifFalse: [t selected].
    1 to: (self visibleRows min: self size - top) do: [:r | | i a |
      i := top + r.
      a := (self isSelected: i) ifTrue: [sel] ifFalse: [t normal].
      (multiple and: [i = cursor and: [focused == true and: [(self isSelected: i) not]]]) ifTrue: [a := t normal + Attr underline].
      c text: (self labelAt: i) x: 0 y: r - 1 width: w attr: (c ui: a)].
    bw > 0 ifTrue: [self rowsBar drawOn: (c sub: self rowsBar bounds)]
  ]
]

"arbre à colonnes : les nœuds d'un Tree (enfants paresseux, dépliage, clavier) dont chaque rangée
 a des colonnes (DataColumn : titre, largeur, alignement, key: [:nœud | valeur]) ; la première
 colonne porte l'arbre ; en-tête : un clic (ou s sur la colonne du curseur, ← → avec Ctrl pour la
 changer) trie les enfants de chaque parent par cette colonne, croissant puis décroissant"
Tree subclass: TreeTable [
  | columns sortColumn sortDescending col |
  TreeTable class >> roots: aCollection children: aBlock columns: titles [
    | tt |
    tt := self new.
    tt setRoots: aCollection children: aBlock.
    tt columns: (titles collect: [:t | DataColumn title: t]).
    ^tt
  ]
  columns [ ^columns ifNil: [#()] ]
  columns: anArray [ columns := anArray asArray. col := 1. self refresh ]
  sortColumn [ ^sortColumn ]
  sortDescending [ ^sortDescending == true ]
  sortBy: i [
    sortColumn = i ifTrue: [sortDescending := self sortDescending not] ifFalse: [sortColumn := i. sortDescending := false].
    self refresh.
    self emit: #sorted with: i
  ]
  valueOf: n column: i [ ^(columns at: i) valueIn: n at: i ]
  textOf: n column: i [ | v | v := self valueOf: n column: i. ^v isNil ifTrue: [''] ifFalse: [v displayString] ]
  "enfants triés par la colonne choisie (au sein d'un même parent)"
  childrenOf: n [
    | cs |
    cs := super childrenOf: n.
    sortColumn isNil ifTrue: [^cs].
    ^(cs asSortedCollection: [:a :b | | x y r |
      x := self valueOf: a column: sortColumn. y := self valueOf: b column: sortColumn.
      r := (x isNil or: [y isNil]) ifTrue: [x isNil] ifFalse: [[x <= y] on: Error do: [:e | x displayString <= y displayString]].
      self sortDescending ifTrue: [r not] ifFalse: [r]]) asArray
  ]
  refresh [
    | rs |
    sortColumn isNil ifFalse: [
      rs := roots asSortedCollection: [:a :b | | x y r |
        x := self valueOf: a column: sortColumn. y := self valueOf: b column: sortColumn.
        r := (x isNil or: [y isNil]) ifTrue: [x isNil] ifFalse: [[x <= y] on: Error do: [:e | x displayString <= y displayString]].
        self sortDescending ifTrue: [r not] ifFalse: [r]].
      roots := rs asArray].
    super refresh
  ]
  visibleRows [ ^bounds height - 1 max: 1 ]
  "largeurs : celle de la colonne, sinon d'après le titre et les rangées montrées (la première
   prend ce qui reste)"
  widths [
    | ws rest |
    ws := (1 to: self columns size) collect: [:i | | c |
      c := columns at: i.
      c width ifNil: [i = 1 ifTrue: [0] ifFalse: [(rows inject: (Utf8 columnsOf: c title) + 2 into: [:a :r | a max: (Utf8 columnsOf: (self textOf: (r at: 1) column: i))]) min: 30]]].
    rest := bounds width - (ws inject: 0 into: [:a :b | a + b]) - (ws size - 1)
      - (rows size > self visibleRows ifTrue: [self rowsBarWidth] ifFalse: [0]).
    (columns notEmpty and: [columns first width isNil]) ifTrue: [ws at: 1 put: (rest max: 8)].
    ^ws
  ]
  columnAtX: x [
    | ws p |
    ws := self widths. p := 0.
    ws doWithIndex: [:w :i | (x >= p and: [x < (p + w)]) ifTrue: [^i]. p := p + w + 1].
    ^nil
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    ((Key ctrl: ev) and: [c = Key right]) ifTrue: [col := col \\ self columns size + 1. self invalidate. ^true].
    ((Key ctrl: ev) and: [c = Key left]) ifTrue: [col := (col - 2) \\ self columns size + 1. self invalidate. ^true].
    (c = 115 and: [(Key isPlain: ev)]) ifTrue: [self sortBy: col. ^true].
    ^super handleKey: ev
  ]
  handleMouse: m [
    | i |
    m y = 0 ifTrue: [
      (m isPress and: [m isLeft]) ifTrue: [i := self columnAtX: m x. i isNil ifFalse: [self sortBy: i]].
      ^true].
    ^super handleMouse: (m translatedX: 0 y: -1)
  ]
  drawOn: c [
    | t ws sel x bw |
    t := self theme.
    c fill: c bounds attr: t normal.
    ws := self widths.
    "en-tête : titres, ▲ ▼ sur la colonne du tri, colonne du curseur soulignée"
    x := 0.
    ws doWithIndex: [:w :i | | title a |
      title := (columns at: i) title.
      sortColumn = i ifTrue: [title := title , (self sortDescending ifTrue: [' ▼'] ifFalse: [' ▲'])].
      a := t status + Attr bold.
      (focused == true and: [i = col]) ifTrue: [a := a + Attr underline].
      ((columns at: i) align == #right and: [(Utf8 columnsOf: title) < w])
        ifTrue: [c text: title x: x + w - (Utf8 columnsOf: title) y: 0 attr: (c ui: a)]
        ifFalse: [c text: title x: x y: 0 width: w attr: (c ui: a)].
      x := x + w + 1].
    sel := focused == true ifTrue: [t selectedFocus] ifFalse: [t selected].
    1 to: (self visibleRows min: rows size - top) do: [:k | | r n mark a cx |
      r := rows at: top + k. n := r at: 1.
      mark := (self isLeaf: n) ifTrue: ['  '] ifFalse: [(self isExpanded: n) ifTrue: ['▾ '] ifFalse: ['▸ ']].
      a := top + k = cursor ifTrue: [sel] ifFalse: [(attrBlock isNil ifTrue: [nil] ifFalse: [attrBlock value: n]) ifNil: [t normal]].
      c fill: (Rect x: 0 y: k width: c width height: 1) attr: (c ui: a).
      cx := 0.
      ws doWithIndex: [:w :i | | s sw |
        s := i = 1
          ifTrue: [(String new: (r at: 2) * 2 withAll: $ ) , mark , (labelBlock value: n) displayString]
          ifFalse: [self textOf: n column: i].
        sw := Utf8 columnsOf: s.
        ((columns at: i) align == #right and: [sw < w])
          ifTrue: [c text: s x: cx + w - sw y: k attr: (c ui: a)]
          ifFalse: [c text: s x: cx y: k width: w attr: (c ui: a)].
        cx := cx + w + 1]].
    bw := self placeRowsBar: rows size visible: self visibleRows top: top.
    bw > 0 ifTrue: [self rowsBar drawOn: (c sub: self rowsBar bounds)]
  ]
]

"image : une Form montrée dans la vue, ajustée (défaut : entière, proportions gardées), remplissant
 (#fill : toute la vue, coupée) ou à la taille réelle (#actual : un pixel par point, coin haut
 gauche) ; texte de repli (alt:) quand la vue est trop petite"
View subclass: ImageView [
  | form mode alt |
  ImageView class >> form: aForm [ ^self new form: aForm; yourself ]
  initView [ super initView. mode := #fit. alt := '' ]
  form [ ^form ]
  form: aForm [ form := aForm. self forget. self invalidate ]
  mode [ ^mode ]
  mode: aSymbol [ mode := aSymbol. self forget. self invalidate ]
  alt: aString [ alt := aString ]
  forget [ self propertyAt: #cells put: nil. self propertyAt: #thumb put: nil ]
  "image réduite pour la décoration native : au plus 128 × 128, octets RGB"
  ImageView class >> maxSide [ ^128 ]
  ImageView class >> thumbOf: aForm [
    | w h k bytes i |
    k := ((aForm width max: aForm height) + self maxSide - 1 quo: self maxSide) max: 1.
    w := (aForm width + k - 1 quo: k) max: 1. h := (aForm height + k - 1 quo: k) max: 1.
    bytes := ByteArray new: w * h * 3.
    i := 1.
    0 to: h - 1 do: [:y | 0 to: w - 1 do: [:x | | p |
      p := aForm pixelAtX: (x * k min: aForm width - 1) y: (y * k min: aForm height - 1).
      bytes at: i put: ((p bitShift: -16) bitAnd: 255); at: i + 1 put: ((p bitShift: -8) bitAnd: 255); at: i + 2 put: (p bitAnd: 255).
      i := i + 3]].
    ^{w. h. bytes}
  ]
  thumb [ ^(self propertyAt: #thumb) ifNil: [self propertyAt: #thumb put: (ImageView thumbOf: form)] ]
  "rectangle de l'image dans une surface de w × h (unités quelconques) pour une image iw × ih"
  ImageView class >> placeWidth: iw height: ih in: w by: h mode: m [
    | sw sh |
    (iw = 0 or: [ih = 0]) ifTrue: [^Rect x: 0 y: 0 width: 0 height: 0].
    m == #actual ifTrue: [^Rect x: 0 y: 0 width: iw height: ih].
    m == #fill ifTrue: [
      (w * ih) >= (h * iw)
        ifTrue: [sh := ih * w quo: iw. ^Rect x: 0 y: ((h - sh) quo: 2) width: w height: sh]
        ifFalse: [sw := iw * h quo: ih. ^Rect x: ((w - sw) quo: 2) y: 0 width: sw height: h]].
    (w * ih) <= (h * iw)
      ifTrue: [sh := (ih * w quo: iw) max: 1. ^Rect x: 0 y: ((h - sh) quo: 2) width: w height: sh]
      ifFalse: [sw := (iw * h quo: ih) max: 1. ^Rect x: ((w - sw) quo: 2) y: 0 width: sw height: h]
  ]
  "au terminal : demi-blocs, deux pixels par cellule (haut : encre, bas : fond)"
  cellsFor: w height: h [
    | key r place |
    key := {w. h}.
    r := self propertyAt: #cells.
    (r notNil and: [r first = key]) ifTrue: [^r last].
    place := ImageView placeWidth: form width height: form height in: w by: h * 2 mode: mode.
    r := Array new: h.
    0 to: h - 1 do: [:y | | line |
      line := Array new: w.
      0 to: w - 1 do: [:x | | top bot |
        top := self pixelAt: x y: y * 2 in: place.
        bot := self pixelAt: x y: y * 2 + 1 in: place.
        line at: x + 1 put: {top isNil ifTrue: [nil] ifFalse: [ColorPicker quickIndexOf: top]. bot isNil ifTrue: [nil] ifFalse: [ColorPicker quickIndexOf: bot]}].
      r at: y + 1 put: line].
    self propertyAt: #cells put: {key. r}.
    ^r
  ]
  pixelAt: x y: y in: place [
    | fx fy |
    (place containsX: x y: y) ifFalse: [^nil].
    fx := (x - place x) * form width quo: (place width max: 1).
    fy := (y - place y) * form height quo: (place height max: 1).
    (fx < form width and: [fy < form height]) ifFalse: [^nil].
    ^form pixelAtX: fx y: fy
  ]
  drawOn: c [
    | t cells |
    t := self theme.
    c fill: c bounds attr: t normal.
    form isNil ifTrue: [^c text: alt x: 0 y: 0 width: c width attr: t dim].
    (c width < 2 or: [c height < 1]) ifTrue: [^c text: alt x: 0 y: 0 width: c width attr: t dim].
    cells := self cellsFor: c width height: c height.
    cells doWithIndex: [:line :y | line doWithIndex: [:p :x |
      (p first notNil or: [p last notNil]) ifTrue: [
        p first isNil
          ifTrue: [c text: '▄' x: x - 1 y: y - 1 attr: (Attr fg: p last)]
          ifFalse: [p last isNil
            ifTrue: [c text: '▀' x: x - 1 y: y - 1 attr: (Attr fg: p first)]
            ifFalse: [c text: '▀' x: x - 1 y: y - 1 attr: (Attr fg: p first bg: p last)]]]]].
    c isDecorating ifTrue: [ | th |
      th := self thumb.
      c decorate: #image rect: c bounds data: {th first. th at: 2. th last. mode}]
  ]
]

"dessin de l'application : drawBlock: [:canvas | …] dessine sur une PixelCanvas de la taille de la
 vue à la résolution de pixelsPerCell: (défaut 4 × 8 ; au plus 256 × 256 en tout), refait seulement
 après redraw (ou un changement de taille) ; onMouse: [:x :y :événement] reçoit la souris en pixels
 du dessin"
ImageView subclass: DrawingView [
  | drawBlock mouseBlock resX resY drawn |
  initView [ super initView. resX := 4. resY := 8. mode := #fill ]
  drawBlock: aBlock [ drawBlock := aBlock. self redraw ]
  onMouse: aBlock [ mouseBlock := aBlock ]
  pixelsPerCell: anArray [ resX := anArray first. resY := anArray last. self redraw ]
  "taille du dessin en pixels pour la taille de la vue"
  drawingWidth [ ^(bounds width * resX min: 256) max: 1 ]
  drawingHeight [ ^(bounds height * resY min: 256) max: 1 ]
  redraw [ drawn := nil. self invalidate ]
  ensureDrawn [
    | key f |
    key := {self drawingWidth. self drawingHeight}.
    (drawn notNil and: [drawn = key]) ifTrue: [^form].
    f := Form width: key first height: key last color: 16rFFFFFF.
    drawBlock isNil ifFalse: [drawBlock value: (PixelCanvas on: f)].
    form := f.
    self forget.
    drawn := key.
    ^form
  ]
  "point du dessin sous une cellule (son centre)"
  pixelOfX: x y: y [ ^{(x * self drawingWidth + (self drawingWidth quo: 2)) quo: (bounds width max: 1). (y * self drawingHeight + (self drawingHeight quo: 2)) quo: (bounds height max: 1)} ]
  handleMouse: m [
    | p |
    mouseBlock isNil ifTrue: [^false].
    p := self pixelOfX: m x y: m y.
    mouseBlock value: p first value: p last value: m.
    ^true
  ]
  drawOn: c [ self ensureDrawn. ^super drawOn: c ]
]

"Zone en pixels d'une fenêtre (épique #522, étape 9) : le dessin d'une vue est enregistré en un
 petit programme (PixelRecorder : remplir, cadre, texte, image bornée) dans l'espace en pixels de
 ses cellules, puis rejoué par l'hôte à la taille réelle (décoration #pixels de PixelLook, vérifiée
 quand elle vient d'une VM enfant) ; au terminal, le texte de repli"
Object subclass: PixelRecorder [
  | width height ops |
  PixelRecorder class >> width: w height: h [ ^self basicNew setWidth: w height: h ]
  setWidth: w height: h [ width := w. height := h. ops := OrderedCollection new ]
  width [ ^width ]
  height [ ^height ]
  bounds [ ^Rect x: 0 y: 0 width: width height: height ]
  ops [ ^ops asArray ]
  "au plus 4096 opérations (PixelLook en refuse plus) : les suivantes sont laissées"
  add: anOp [ ops size < 4096 ifTrue: [ops add: anOp] ]
  fill: r color: c [ r isEmpty ifFalse: [self add: {#fill. r x. r y. r width. r height. c}] ]
  fillX: x y: y width: w height: h color: c [ self fill: (Rect x: x y: y width: w height: h) color: c ]
  clear: c [ self fill: self bounds color: c ]
  hline: x y: y width: w color: c [ self fill: (Rect x: x y: y width: w height: 1) color: c ]
  vline: x y: y height: h color: c [ self fill: (Rect x: x y: y width: 1 height: h) color: c ]
  frame: r color: c [ self frame: r color: c width: 1 ]
  frame: r color: c width: n [ r isEmpty ifFalse: [self add: {#frame. r x. r y. r width. r height. c. n}] ]
  "texte dans une police du thème (#sans #sansBold #code #codeBold), taille en pixels"
  text: aString x: x y: y role: aRole size: px color: c [ self add: {#text. x. y. aString. aRole. px. c} ]
  "… sur un fond connu (sélection) : le texte se compose sur lui"
  text: aString x: x y: y role: aRole size: px color: c paper: p [ self add: {#text. x. y. aString. aRole. px. c. p} ]
  "image (au plus 256 × 256, sinon réduite) : octets RGB"
  draw: aForm atX: x y: y [
    | th |
    th := ImageView thumbOf: aForm.
    self add: {#image. x. y. aForm width min: 256. aForm height min: 256. th}
  ]
]

View subclass: PixelView [
  | drawBlock mouseBlock alt fallback ops key |
  PixelView class >> draw: aBlock [ ^self new drawBlock: aBlock; yourself ]
  initView [ super initView. alt := '' ]
  "aBlock value: un PixelRecorder de la taille en pixels de la vue (width, height)"
  drawBlock: aBlock [ drawBlock := aBlock. self redraw ]
  onMouse: aBlock [ mouseBlock := aBlock ]
  "au terminal : un texte, ou un bloc [:canvas | …] qui dessine en cellules"
  alt: aString [ alt := aString ]
  fallback: aBlock [ fallback := aBlock ]
  redraw [ ops := nil. self invalidate ]
  "taille d'une cellule en pixels : celle de l'écran natif du bureau, sinon 8 × 16 (VM enfant,
   tests ; l'hôte met le dessin à l'échelle)"
  PixelView class >> cellPixels [
    | d p |
    d := Desktop current.
    (d notNil and: [d device notNil and: [d device respondsTo: #painter]]) ifFalse: [^#(8 16)].
    p := d device painter.
    ^{p cellWidth. p cellHeight}
  ]
  "couleur du thème natif (MonolitheTheme), même sous un thème en cellules (VM enfant, tests)"
  PixelView class >> color: aName [
    | t |
    t := Theme current.
    ^(t respondsTo: #color:) ifTrue: [t color: aName] ifFalse: [MonolitheTheme default color: aName]
  ]
  "données #pixels pour un rectangle de cellules dessiné par aBlock (value: un PixelRecorder)"
  PixelView class >> dataFor: aRect drawing: aBlock [
    | cp r |
    cp := self cellPixels.
    r := PixelRecorder width: (aRect width * cp first max: 1) height: (aRect height * cp last max: 1).
    aBlock value: r.
    ^{r width. r height. r ops}
  ]
  pixelWidth [ ^(bounds width * self class cellPixels first) max: 1 ]
  pixelHeight [ ^(bounds height * self class cellPixels last) max: 1 ]
  "le programme de dessin, refait quand la taille change ou après redraw"
  ops [
    | k r |
    k := {self pixelWidth. self pixelHeight}.
    (ops notNil and: [key = k]) ifTrue: [^ops].
    r := PixelRecorder width: k first height: k last.
    drawBlock isNil ifFalse: [drawBlock value: r].
    key := k.
    ^ops := r ops
  ]
  drawOn: c [
    | t |
    t := self theme.
    c fill: c bounds attr: t normal.
    c isDecorating ifTrue: [^c decorate: #pixels rect: c bounds data: {self pixelWidth. self pixelHeight. self ops}].
    fallback isNil ifFalse: [^fallback value: c].
    c text: alt x: 0 y: 0 width: c width attr: t dim
  ]
  "clic : le point du dessin (pixels) sous la cellule, en son centre"
  handleMouse: m [
    | cp |
    mouseBlock isNil ifTrue: [^false].
    cp := self class cellPixels.
    mouseBlock value: m x * cp first + (cp first quo: 2) value: m y * cp last + (cp last quo: 2) value: m.
    ^true
  ]
]


"Texte proportionnel (épique #522, étape 10) : paragraphes, titres (# …) et puces (- …) en police
 de l'interface, coupés en pixels d'après les largeurs des glyphes, dans une zone qui garde sa
 taille en cellules (PixelView) ; sélection à la souris et au clavier, curseur, copie. Le code
 reste en chasse fixe (TextView). Au terminal, le même texte coupé en cellules"
PixelView subclass: ProseView [
  | text caret anchor layout layoutKey |
  ProseView class >> text: aString [ ^self new text: aString; yourself ]
  initView [ super initView. text := ''. caret := 0. anchor := 0. self drawBlock: [:p | self paintOn: p] ]
  text [ ^text ]
  text: aString [ text := aString. caret := caret min: text size. anchor := anchor min: text size. layout := nil. self redraw ]
  canFocus [ ^true ]
  focused: aBoolean [ super focused: aBoolean. self redraw ]
  caret [ ^caret ]
  "sélection : indices [début, fin) dans le texte"
  selection [ ^{caret min: anchor. caret max: anchor} ]
  selectedText [ | s | s := self selection. ^text copyFrom: s first + 1 to: s last ]
  select: start to: stop [ anchor := (start max: 0) min: text size. caret := (stop max: 0) min: text size. self redraw ]

  "--- mise en page : lignes {début. fin. y. hauteur. x. police. puce} (indices dans le texte, fin
   exclue), refaite quand la largeur ou le texte changent"
  lineHeight [ ^self class cellPixels last ]
  bodyFont [ ^Fonts named: #sans size: ((self lineHeight * 11 quo: 16) max: 8) ]
  headingFont [ ^Fonts named: #sansBold size: ((self lineHeight * 15 quo: 16) max: 10) ]
  layout [
    | w key |
    w := self pixelWidth.
    key := {w. text. self lineHeight}.
    (layout notNil and: [layoutKey = key]) ifTrue: [^layout].
    layoutKey := key.
    ^layout := self layoutWidth: w
  ]
  layoutWidth: w [
    | out y start |
    out := OrderedCollection new.
    y := 0. start := 0.
    [start <= text size] whileTrue: [ | stop para font x0 h bullet first |
      stop := start.
      [stop < text size and: [(text at: stop + 1) ~= (Character value: 10)]] whileTrue: [stop := stop + 1].
      para := text copyFrom: start + 1 to: stop.
      font := self bodyFont. h := self lineHeight. x0 := 4. bullet := false. first := start.
      (para startsWith: '# ') ifTrue: [font := self headingFont. h := self lineHeight * 3 quo: 2. first := start + 2].
      (para startsWith: '- ') ifTrue: [x0 := 4 + (font widthOf: '•  '). bullet := true. first := start + 2].
      self wrap: first to: stop font: font width: w - x0 - 4 do: [:a :b |
        out add: {a. b. y. h. x0. font. bullet and: [a = first]}.
        y := y + h].
      start := stop + 1].
    ^out asArray
  ]
  "coupe [a, stop) en lignes de moins de w pixels, aux espaces si possible"
  wrap: a to: stop font: f width: w do: aBlock [
    | s |
    s := a.
    s >= stop ifTrue: [^aBlock value: s value: s].
    [s < stop] whileTrue: [ | e sp |
      e := s + 1.
      [e < stop and: [(f widthOf: (text copyFrom: s + 1 to: e + 1)) <= w]] whileTrue: [e := e + 1].
      e < stop ifTrue: [
        sp := e.
        [sp > s and: [(text at: sp) ~= $ ]] whileTrue: [sp := sp - 1].
        sp > s ifTrue: [e := sp]].
      aBlock value: s value: e.
      s := e.
      [s < stop and: [(text at: s + 1) = $ ]] whileTrue: [s := s + 1]]
  ]
  "abscisse (pixels) de la position i dans la ligne l"
  xOf: i in: l [ ^(l at: 5) + ((l at: 6) widthOf: (text copyFrom: (l at: 1) + 1 to: ((i max: (l at: 1)) min: (l at: 2)))) ]
  "position du texte la plus proche du point (pixels)"
  indexAtX: px y: py [
    | lines l best bx |
    lines := self layout.
    lines isEmpty ifTrue: [^0].
    l := lines detect: [:x | py < ((x at: 3) + (x at: 4))] ifNone: [lines last].
    best := l at: 1. bx := nil.
    (l at: 1) to: (l at: 2) do: [:i | | d |
      d := ((self xOf: i in: l) - px) abs.
      (bx isNil or: [d < bx]) ifTrue: [bx := d. best := i]].
    ^best
  ]

  "--- dessin (PixelRecorder) : fond, sélection, texte par segments sur leur fond, puce, curseur"
  paintOn: p [
    | paper ink sel selInk sl |
    paper := self class color: #paper. ink := self class color: #text.
    sel := self class color: #sel. selInk := self class color: #selText.
    sl := self selection.
    p clear: paper.
    self layout do: [:l | | a b f y cuts |
      a := l at: 1. b := l at: 2. f := l at: 6. y := l at: 3.
      (l at: 7) ifTrue: [p text: '•' x: 4 y: y role: #sans size: f size color: ink].
      cuts := (({a. sl first. sl last. b} select: [:c | c between: a and: b]) asSet asArray sort: [:u :v | u <= v]; yourself).
      1 to: cuts size - 1 do: [:k | | s e x0 x1 on |
        s := cuts at: k. e := cuts at: k + 1.
        x0 := self xOf: s in: l. x1 := self xOf: e in: l.
        on := s >= sl first and: [e <= sl last and: [sl first < sl last]].
        on ifTrue: [p fill: (Rect x: x0 y: y width: (x1 - x0 max: 1) height: (l at: 4)) color: sel].
        p text: (text copyFrom: s + 1 to: e) x: x0 y: y + ((l at: 4) - f height quo: 2) role: (f == self headingFont ifTrue: [#sansBold] ifFalse: [#sans]) size: f size
          color: (on ifTrue: [selInk] ifFalse: [ink]) paper: (on ifTrue: [sel] ifFalse: [paper])].
      (self hasFocus == true and: [caret between: a and: b]) ifTrue: [
        p fill: (Rect x: (self xOf: caret in: l) y: y + 1 width: 1 height: (l at: 4) - 2) color: ink]]
  ]
  "au terminal : le texte coupé en cellules"
  drawOn: c [
    c isDecorating ifTrue: [^super drawOn: c].
    c fill: c bounds attr: self theme normal.
    (self cellLines: c width) doWithIndex: [:l :i | i <= c height ifTrue: [c text: l x: 0 y: i - 1 width: c width attr: self theme normal]]
  ]
  cellLines: w [
    | out |
    out := OrderedCollection new.
    text splitLines do: [:para | | s |
      s := para.
      [s size > w] whileTrue: [out add: (s copyFrom: 1 to: w). s := s copyFrom: w + 1 to: s size].
      out add: s].
    ^out
  ]

  "--- souris (point en pixels si l'écran natif le donne, sinon le centre de la cellule) et clavier"
  pointOf: m [
    | cp d lp px py |
    cp := self class cellPixels.
    px := m x * cp first + (cp first quo: 2). py := m y * cp last + (cp last quo: 2).
    d := Desktop current.
    (d notNil and: [d device notNil and: [d device respondsTo: #lastPointerPixels]]) ifFalse: [^{px. py}].
    lp := d device lastPointerPixels.
    lp isNil ifTrue: [^{px. py}].
    lp := {lp first - (self absoluteX * cp first). lp last - (self absoluteY * cp last)}.
    "le dernier point du pointeur n'est pas dans la cellule de l'événement : il a bougé depuis"
    ((lp first quo: cp first) = m x and: [(lp last quo: cp last) = m y]) ifFalse: [^{px. py}].
    ^lp
  ]
  handleMouse: m [
    | pt i |
    pt := self pointOf: m.
    i := self indexAtX: pt first y: pt last.
    m isPress ifTrue: [anchor := i. caret := i. self redraw. ^true].
    (m isDrag or: [m isRelease]) ifTrue: [caret := i. self redraw. ^true].
    ^false
  ]
  handleKey: ev [
    | k shift |
    k := Key code: ev. shift := Key shift: ev.
    (k = 3 or: [(Key ctrl: ev) and: [k = $c value]]) ifTrue: [TextView clipboard: self selectedText. ^true].
    (k = 1 or: [(Key ctrl: ev) and: [k = $a value]]) ifTrue: [self select: 0 to: text size. ^true].
    k = Key left ifTrue: [^self moveTo: caret - 1 extend: shift].
    k = Key right ifTrue: [^self moveTo: caret + 1 extend: shift].
    k = Key home ifTrue: [^self moveTo: (self lineOf: caret) first extend: shift].
    k = Key end ifTrue: [^self moveTo: ((self lineOf: caret) at: 2) extend: shift].
    ^false
  ]
  lineOf: i [ ^self layout detect: [:l | i between: (l at: 1) and: (l at: 2)] ifNone: [{0. text size}] ]
  moveTo: i extend: aBoolean [
    caret := (i max: 0) min: text size.
    aBoolean ifFalse: [anchor := caret].
    self redraw.
    ^true
  ]
]

"requires: Array Attr ByteArray Character ColorPicker DataColumn Desktop Dictionary Error Fonts Form Key OrderedCollection PixelCanvas
  MonolitheTheme Object Rect Set String TextView Theme Tree Utf8 View WriteStream"
