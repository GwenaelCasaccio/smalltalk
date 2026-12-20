"Noyau : widgets de l'interface texte. Une View a des bornes relatives à son parent, se dessine
 sur un Canvas déjà réduit à ses bornes (`drawOn:`) et traite les événements :
 `handleKey: ev` (entier brut, voir Key) et `handleMouse: aMouseEvent` (coordonnées locales) rendent
 true si l'événement est consommé. Le focus est attribué par la fenêtre (`focused:`)."

Key class extend [
  withShift: code [ ^code bitOr: 16777216 ]
  withAlt: code [ ^code bitOr: 33554432 ]
  withCtrl: code [ ^code bitOr: 67108864 ]
  withSuper: code [ ^code bitOr: 134217728 ]
  "touche « nue » (sans modificateur)"
  isPlain: ev [ ^ev < 16777216 ]
  isPrintable: ev [ ^ev >= 32 and: [ev < 1114112 and: [ev ~= 127]] ]
]

Utf8 class extend [
  "indice d'octet (0..size) du début de la colonne col (0..) de aString"
  byteIndexOf: aString column: col [ ^aString primByteIndexOfColumn: col ]
  "nombre de colonnes de aString (largeur d'affichage : caractères larges 2, marques combinantes 0)"
  columnsOf: aString [ ^self widthOf: aString upTo: aString size ]
]

MouseEvent extend [
  "copie aux coordonnées décalées (passage aux coordonnées d'une sous-vue)"
  translatedX: dx y: dy [ ^MouseEvent basicNew setButton: button action: action x: x + dx y: y + dy mods: mods ]
]

"Couleurs de l'interface (attributs Attr) ; Theme current peut être remplacé"
Object subclass: Theme [
  | normal selected selectedFocus border borderFocus title titleFocus status menu menuSelected error dim accent syntax syntaxAttrs scrollSide |
  Current := nil.
  "styles par thème (92-wlayout.st : styleTable)"
  StyleTable := nil.
  Theme class >> current [ Current isNil ifTrue: [Current := self basicNew setDefault]. ^Current ]
  Theme class >> current: aTheme [ Current := aTheme ]
  setDefault [
    normal := Attr plain.
    selected := Attr inverse.
    selectedFocus := (Attr fg: 15 bg: 4) + Attr bold.
    border := Attr fg: 8.
    borderFocus := (Attr fg: 14) + Attr bold.
    title := Attr fg: 7.
    titleFocus := (Attr fg: 15) + Attr bold.
    status := Attr fg: 0 bg: 7.
    menu := Attr fg: 0 bg: 7.
    menuSelected := Attr fg: 15 bg: 4.
    error := (Attr fg: 9) + Attr bold.
    dim := Attr fg: 8.
    accent := Attr fg: 11.
    "coloration syntaxique (mêmes couleurs que le REPL)"
    syntax := Dictionary new.
    syntax at: #string put: (Attr fg: 2); at: #char put: (Attr fg: 2); at: #comment put: (Attr fg: 8);
      at: #symbol put: (Attr fg: 6); at: #number put: (Attr fg: 3); at: #keyword put: (Attr fg: 4);
      at: #pseudo put: (Attr fg: 5) + Attr bold; at: #class put: Attr bold; at: #special put: (Attr fg: 1).
    syntaxAttrs := nil
  ]
  "attribut d'un genre de segment du Highlighter (nil : texte ordinaire)"
  syntax: kind [ ^kind isNil ifTrue: [nil] ifFalse: [syntax at: kind ifAbsent: [nil]] ]
  "attributs dans l'ordre de Highlighter kinds (pour la primitive de recoloration)"
  syntaxAttrs [ ^syntaxAttrs ifNil: [syntaxAttrs := Highlighter kinds collect: [:k | self syntax: k]] ]
  "change l'attribut d'un genre (#string, #comment… voir Highlighter kinds)"
  syntax: kind attr: a [ syntax at: kind put: a. syntaxAttrs := nil ]
  normal [ ^normal ]
  selected [ ^selected ]
  selectedFocus [ ^selectedFocus ]
  border [ ^border ]
  borderFocus [ ^borderFocus ]
  title [ ^title ]
  titleFocus [ ^titleFocus ]
  status [ ^status ]
  menu [ ^menu ]
  menuSelected [ ^menuSelected ]
  error [ ^error ]
  dim [ ^dim ]
  accent [ ^accent ]
  "côté des barres de défilement : #right (défaut) ou #left (réglage de l'IHM native)"
  scrollSide [ ^scrollSide ifNil: [#right] ]
  scrollSide: aSymbol [ scrollSide := aSymbol ]
]

Object subclass: View [
  | bounds parent focused props |
  View class >> new [ ^self basicNew initView ]
  initView [ bounds := Rect x: 0 y: 0 width: 0 height: 0. focused := false ]
  bounds [ ^bounds ]
  bounds: aRect [ bounds := aRect. self layout ]
  x: x y: y width: w height: h [ self bounds: (Rect x: x y: y width: w height: h) ]
  width [ ^bounds width ]
  height [ ^bounds height ]
  parent [ ^parent ]
  parent: aView [ parent := aView ]
  "placement des sous-vues après un changement de bornes"
  layout [ ]
  children [ ^#() ]
  theme [ ^Theme current ]

  "--- focus"
  canFocus [ ^false ]
  hasFocus [ ^focused ]
  focused: aBoolean [
    | was |
    was := focused.
    focused := aBoolean.
    (was ~~ aBoolean and: [props notNil]) ifTrue: [self emit: (aBoolean ifTrue: [#focus] ifFalse: [#blur])]
  ]
  "vues focalisables, dans l'ordre (feuilles d'abord en profondeur)"
  focusableViewsInto: aCollection [
    self canFocus ifTrue: [aCollection add: self].
    self children do: [:c | c focusableViewsInto: aCollection]
  ]
  "vues focalisables : celles qui ont un tabIndex d'abord (croissant), puis les autres dans l'ordre"
  focusableViews [
    | r numbered |
    r := OrderedCollection new.
    self focusableViewsInto: r.
    "sans tabIndex (cas courant) : l'ordre de l'arbre, sans autre collection"
    (r anySatisfy: [:v | v hasProps and: [v tabIndex notNil]]) ifFalse: [^r].
    numbered := r select: [:v | v tabIndex notNil].
    ^(numbered asArray sort: [:a :b | a tabIndex <= b tabIndex]; yourself) asOrderedCollection , (r reject: [:v | v tabIndex notNil])
  ]
  hasProps [ ^props notNil ]
  "la vue veut-elle recevoir Tab (sinon Tab change de focus)"
  wantsTab [ ^false ]
  "raccourcis propres à la vue (couche « widget » du dispatcher) : nil = aucun"
  keymap [ ^nil ]
  actionNamed: aSymbol [ ^nil ]

  "--- coordonnées"
  "position absolue (écran) de l'origine de la vue"
  absoluteX [ ^parent isNil ifTrue: [bounds x] ifFalse: [parent absoluteX + parent contentX + bounds x] ]
  absoluteY [ ^parent isNil ifTrue: [bounds y] ifFalse: [parent absoluteY + parent contentY + bounds y] ]
  "décalage du contenu (les sous-vues sont placées dans le contenu ; 1 pour une fenêtre à cadre)"
  contentX [ ^0 ]
  contentY [ ^0 ]
  "dessinée pour l'écran natif (fenêtre d'un bureau dont l'écran note les décorations) : sert aux
   vues dont la mise en page change en natif (barres de défilement de deux colonnes)"
  nativeLook [ ^parent notNil and: [parent nativeLook] ]
  "vue la plus profonde sous le point local (x, y), ou self"
  viewAtX: x y: y [
    | cs c |
    cs := self children.
    cs size to: 1 by: -1 do: [:i |
      c := cs at: i.
      (c bounds containsX: x - self contentX y: y - self contentY)
        ifTrue: [^c viewAtX: x - self contentX - c bounds x y: y - self contentY - c bounds y]].
    ^self
  ]

  "--- dessin et événements"
  "par défaut : fond uni (les sous-classes recouvrent toute leur surface)"
  drawOn: aCanvas [ aCanvas fill: aCanvas bounds attr: self theme normal ]
  drawChildrenOn: aCanvas [
    | inner |
    inner := (self contentX = 0 and: [self contentY = 0])
      ifTrue: [aCanvas]
      ifFalse: [aCanvas sub: (Rect x: self contentX y: self contentY width: aCanvas width - (2 * self contentX) height: aCanvas height - (2 * self contentY))].
    self children do: [:c | c drawOn: (inner sub: c bounds)]
  ]
  handleKey: ev [ ^false ]
  handleMouse: m [ ^false ]
  "--- presse-papiers (menus Édition, clic droit, Ctrl-C hors d'un texte) : texte que la vue copie
   (sélection, élément choisi) ou nil ; une vue de texte modifiable sait aussi couper et coller"
  clipboardText [ ^nil ]
  hasClipboardText [ ^self clipboardText notNil ]
  canCutText [ ^false ]
  canPasteText [ ^false ]
  canSelectAll [ ^false ]
  copyToClipboard [ | t | t := self clipboardText. t isNil ifTrue: [^false]. TextView clipboard: t. ^true ]
  cutToClipboard [ ^false ]
  pasteFromClipboard [ ^false ]
  "colle aString (collage du terminal : texte reçu entre Key pasteStart et pasteEnd) ; faux si la vue
   ne prend pas de texte"
  pasteText: aString [ ^false ]
  selectAllContent [ ^false ]
  "survol de la souris (point local) ; vrai si l'affichage change"
  hoverX: x y: y [ ^false ]
  hideTip [ ^false ]
  wantsHover [ ^false ]
  tip [ ^nil ]
  "dessine la vue seule sur un écran (tests)"
  drawOnScreen: aScreen [ self drawOn: ((Canvas on: aScreen) sub: bounds) ]
]

View subclass: Label [
  | text attr align |
  Label class >> text: aString [ ^self new text: aString ]
  initView [ super initView. text := ''. attr := nil. align := #left ]
  text [ ^text ]
  text: aString [ text := aString ]
  attr: a [ attr := a ]
  align: aSymbol [ align := aSymbol ]
  drawOn: c [
    | a n x |
    a := attr isNil ifTrue: [self theme normal] ifFalse: [attr].
    c fill: c bounds attr: a.
    n := Utf8 columnsOf: text.
    x := align == #center ifTrue: [(c width - n) // 2 max: 0] ifFalse: [align == #right ifTrue: [(c width - n) max: 0] ifFalse: [0]].
    c text: text x: x y: 0 width: c width - x attr: a
  ]
]

"Barre d'état : texte à gauche et à droite"
View subclass: StatusBar [
  | left right |
  initView [ super initView. left := ''. right := '' ]
  left [ ^left ]
  left: aString [ left := aString ]
  right: aString [ right := aString ]
  drawOn: c [
    | a n |
    a := self theme status.
    c fill: c bounds attr: a.
    c text: left x: 1 y: 0 width: (c width - 2 max: 0) attr: a.
    n := Utf8 columnsOf: right.
    n > 0 ifTrue: [c text: right x: (c width - n - 1 max: 0) y: 0 width: n attr: a]
  ]
]

"Liste à sélection unique. displayBlock : élément -> texte ; onSelect: [:item | ] ; onOpen: [:item | ]
 (Entrée, ou clic sur l'élément déjà sélectionné)"
View extend [
  "--- barre de défilement de NeXT des vues qui défilent seules (texte, listes) : deux colonnes à
   droite, à l'écran natif seulement (décoration #scroll : ascenseur en rangées, flèches groupées
   en bas) ; au terminal, rien. La vue note au dessin si elle l'a montrée (#vbar)"
  hasVBar [ ^(self propertyAt: #vbar) == true ]
  noteVBar: aBoolean [ (aBoolean or: [props notNil]) ifTrue: [self propertyAt: #vbar put: aBoolean] ]
  vBarOn: c top: t visible: v total: n [
    | h size pos x |
    h := c height. x := c width - 2.
    n > v
      ifTrue: [size := (h * v // n) max: 1. pos := ((h - size) * t // (n - v max: 1) min: h - size) max: 0]
      ifFalse: [size := h. pos := 0].
    c fill: (Rect x: x y: 0 width: 2 height: h) attr: (c ui: self theme normal).
    c decorate: #scroll rect: (Rect x: x y: 0 width: 2 height: h) data: {pos. size}
  ]
  "un appui ou un glisser sur la barre : la nouvelle première rangée (flèches : une rangée), sinon nil"
  vBarTopFor: m top: t visible: v total: n [
    | h |
    (self hasVBar and: [m x >= (bounds width - 2) and: [m isPress or: [m isDrag]]]) ifFalse: [^nil].
    h := bounds height.
    (m isPress and: [h >= 4 and: [m y >= (h - 2)]]) ifTrue: [^m y = (h - 2) ifTrue: [t - 1] ifFalse: [t + 1]].
    ^(n - v max: 0) * m y // (h - 3 max: 1)
  ]
]

View subclass: ListView [
  | items labels selection top displayBlock onSelect onOpen arrows |
  initView [ super initView. items := #(). labels := #(). selection := 0. top := 0. displayBlock := [:e | e displayString] ]
  canFocus [ ^true ]
  items [ ^items ]
  "remplace les éléments ; garde la sélection si possible"
  items: aCollection [
    items := aCollection asArray.
    self computeLabels.
    selection := selection min: items size.
    top := top min: (items size - 1 max: 0).
    self scrollToSelection
  ]
  displayBlock: aBlock [ displayBlock := aBlock. self computeLabels ]
  "textes affichés, calculés une fois par changement d'éléments"
  computeLabels [ labels := items collect: [:e | self textOf: e] ]
  labels [ ^labels ]
  onSelect: aBlock [ onSelect := aBlock ]
  onOpen: aBlock [ onOpen := aBlock ]
  selection [ ^selection ]
  selectedItem [ ^selection = 0 ifTrue: [nil] ifFalse: [items at: selection] ]
  "copie : le libellé de l'élément choisi (sans les blancs de tête)"
  clipboardText [ ^selection = 0 ifTrue: [nil] ifFalse: [(labels at: selection) trimSeparators] ]
  top [ ^top ]
  "sélectionne l'indice i (0 = aucun) et prévient onSelect si elle change"
  selection: i [
    | j |
    j := items isEmpty ifTrue: [0] ifFalse: [(i max: 1) min: items size].
    i = 0 ifTrue: [j := 0].
    j = selection ifTrue: [^self].
    selection := j.
    self scrollToSelection.
    onSelect isNil ifFalse: [onSelect value: self selectedItem]
  ]
  "sélectionne l'indice i (0 = aucun) sans prévenir onSelect (liste relue par son propriétaire)"
  selectSilently: i [
    selection := items isEmpty ifTrue: [0] ifFalse: [(i max: 0) min: items size].
    self scrollToSelection
  ]
  selectItem: anObject [
    1 to: items size do: [:i | (items at: i) = anObject ifTrue: [^self selection: i]].
    ^self selection: 0
  ]
  open [ (selection > 0 and: [onOpen notNil]) ifTrue: [onOpen value: self selectedItem] ]
  visibleRows [ ^bounds height max: 1 ]
  scrollToSelection [
    selection = 0 ifTrue: [^self].
    selection - 1 < top ifTrue: [top := selection - 1].
    selection - 1 >= (top + self visibleRows) ifTrue: [top := selection - self visibleRows]
  ]
  scrollBy: n [ top := ((top + n) min: (items size - self visibleRows max: 0)) max: 0 ]
  textOf: item [ ^(displayBlock value: item) displayString ]
  "à l'écran natif : un ▸ au bout de chaque ligne (liste qui mène à une autre, navigateur des maquettes)"
  arrows: aBoolean [ arrows := aBoolean ]
  drawOn: c [
    | t sel bar w |
    t := self theme.
    sel := c ui: (focused ifTrue: [t selectedFocus] ifFalse: [t selected]).
    "écran natif : la barre de NeXT quand la liste déborde"
    bar := c isDecorating and: [items size > c height and: [c width > 8]].
    (bar or: [props notNil]) ifTrue: [self noteVBar: bar].
    w := bar ifTrue: [c width - 2] ifFalse: [c width].
    "à l'écran natif, dans la police de l'interface"
    c lines: labels from: top + 1 x: 0 y: 0 width: w height: c height attr: (c ui: t normal)
      mark: selection markAttr: sel skip: 0 ellipsis: true.
    bar ifTrue: [self vBarOn: c top: top visible: c height total: items size].
    (arrows == true and: [c isDecorating and: [w > 4]]) ifFalse: [^self].
    0 to: ((c height min: items size - top) - 1) do: [:k |
      c text: ' ▸' x: w - 2 y: k attr: (top + k + 1 = selection ifTrue: [sel] ifFalse: [c ui: t normal])]
  ]
  "premier caractère non blanc (les libellés peuvent être indentés)"
  firstCodeOf: s [
    1 to: s size do: [:i | (s at: i) value = 32 ifFalse: [^(s at: i) value]].
    ^0
  ]
  "saut au prochain élément commençant par le caractère c (après la sélection)"
  jumpTo: code [
    | n k s |
    n := items size.
    1 to: n do: [:d |
      k := (selection + d - 1) \\ n + 1.
      s := labels at: k.
      (s notEmpty and: [(self firstCodeOf: s) = code]) ifTrue: [^self selection: k]].
    ^self
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    items isEmpty ifTrue: [^false].
    c = Key up ifTrue: [self selection: (selection - 1 max: 1). ^true].
    c = Key down ifTrue: [self selection: selection + 1. ^true].
    c = Key home ifTrue: [self selection: 1. ^true].
    c = Key end ifTrue: [self selection: items size. ^true].
    c = Key pageUp ifTrue: [self selection: (selection - self visibleRows max: 1). ^true].
    c = Key pageDown ifTrue: [self selection: selection + self visibleRows. ^true].
    c = Key enter ifTrue: [self open. ^true].
    ((Key isPlain: ev) and: [c > 32 and: [c < 127]]) ifTrue: [self jumpTo: c. ^true].
    ^false
  ]
  handleMouse: m [
    | i |
    m isWheelUp ifTrue: [self scrollBy: -3. ^true].
    m isWheelDown ifTrue: [self scrollBy: 3. ^true].
    (self vBarTopFor: m top: top visible: self visibleRows total: items size) ifNotNil: [:t | self scrollBy: t - top. ^true].
    (m isPress and: [m isLeft]) ifFalse: [^m isRelease or: [m isDrag]].
    i := top + m y + 1.
    i > items size ifTrue: [^true].
    i = selection ifTrue: [self open] ifFalse: [self selection: i].
    ^true
  ]
]

"Texte multi-ligne éditable. Les lignes sont des String d'octets UTF-8 ; le curseur est
 (ligne 0.., octet 0..) ; la sélection va de l'ancre au curseur."
"une modification enregistrée pour annuler / rétablir : à partir de la ligne row, les lignes
 oldLines ont été remplacées par newLines ; position du curseur et version avant / après"
Object subclass: TextUndo [
  | row oldLines newLines before after versionBefore versionAfter |
  TextUndo class >> row: r old: o new: n before: b after: a versions: v0 and: v1 [
    ^self new setRow: r old: o new: n before: b after: a versions: v0 and: v1
  ]
  setRow: r old: o new: n before: b after: a versions: v0 and: v1 [
    row := r. oldLines := o. newLines := n. before := b. after := a. versionBefore := v0. versionAfter := v1
  ]
  row [ ^row ]
  oldLines [ ^oldLines ]
  newLines [ ^newLines ]
  before [ ^before ]
  after [ ^after ]
  versionBefore [ ^versionBefore ]
  versionAfter [ ^versionAfter ]
  "frappe ajoutée au même groupe"
  extendTo: lines after: a version: v [ newLines := lines. after := a. versionAfter := v ]
  isBatch [ ^false ]
]

"plusieurs modifications de lignes éparses annulées ensemble (remplacer partout) ; jamais étendue
 par la frappe"
TextUndo subclass: TextUndoBatch [
  | parts |
  TextUndoBatch class >> parts: anArray before: b after: a versions: v0 and: v1 [
    ^(self row: -1 old: #() new: #() before: b after: a versions: v0 and: v1) setParts: anArray
  ]
  setParts: anArray [ parts := anArray ]
  parts [ ^parts ]
  isBatch [ ^true ]
]

View subclass: TextView [
  | buffer row col goal top left anchorRow anchorCol readOnly onChange version undoStack redoStack typingOpen recording highlight hlOut hlValid hlDirty carets rect altPress tip typeSource typeCache problemMarks lastClick vbar |
  Clipboard := ''.
  Versions := 0.
  DoubleClick := 400.
  "texte à coller : le presse-papiers du système s'il y en a un (copié par une autre application),
   sinon le dernier texte copié dans le bureau (88-clipboard.st)"
  TextView class >> clipboard [ ^SystemClipboard paste ifNil: [Clipboard] ]
  "copie : gardée ici et envoyée au presse-papiers du système"
  TextView class >> clipboard: aString [ Clipboard := aString. SystemClipboard copy: aString ]
  "le dernier texte copié dans le bureau (sans lire le système)"
  TextView class >> internalClipboard [ ^Clipboard ]
  initView [
    super initView.
    buffer := LineBuffer on: ''.
    row := 0. col := 0. goal := nil. top := 0. left := 0. readOnly := false
  ]
  canFocus [ ^true ]
  wantsTab [ ^readOnly not ]
  readOnly [ ^readOnly ]
  readOnly: aBoolean [ readOnly := aBoolean ]
  onChange: aBlock [ onChange := aBlock ]
  changed [
    Versions := (Versions ifNil: [0]) + 1.
    version := Versions.
    self notifyChange
  ]
  notifyChange [ onChange isNil ifFalse: [onChange value: self] ]
  "identifiant du contenu : change à chaque modification, revient à sa valeur précédente quand on
   annule (éditeur : état modifié)"
  version [ ^version ifNil: [0] ]

  "--- contenu"
  text [ ^buffer text ]
  text: aString [ self buffer: (LineBuffer on: aString) ]
  "nouveau contenu : un tampon de texte (TextBuffer), curseur au début, historique vidé"
  "même contenu dans un autre tampon (après un enregistrement) : curseur et historique gardés"
  rebase: aTextBuffer [ buffer := aTextBuffer. self resetHighlight ]
  buffer: aTextBuffer [
    buffer := aTextBuffer.
    self resetHighlight.
    row := 0. col := 0. top := 0. left := 0. goal := nil. anchorRow := nil.
    self clearCarets.
    undoStack := nil. redoStack := nil. typingOpen := false.
    Versions := (Versions ifNil: [0]) + 1.
    version := Versions
  ]
  buffer [ ^buffer ]
  "toutes les lignes (Array) ; le dessin ne lit que les lignes visibles"
  lines [ ^buffer allLines ]
  lineCount [ ^buffer lineCount ]
  lineAt: r [ ^buffer lineAt: r ]
  currentLine [ ^buffer lineAt: row ]
  "--- modifications des lignes (toutes passent par ici : la coloration suit)"
  setLine: r to: aString [ buffer lineAt: r put: aString. self hlChanged: r ]
  insertLine: aString at: r [ buffer insertLine: aString at: r. self hlInserted: r ]
  removeLineAt: r [ buffer removeLineAt: r. self hlRemoved: r ]
  row [ ^row ]
  col [ ^col ]
  top [ ^top ]
  "curseur en (ligne, octet), borné"
  row: r col: c [
    self clearCarets.
    row := (r max: 0) min: buffer lineCount - 1.
    col := (c max: 0) min: self currentLine size.
    goal := nil.
    self scrollToCursor
  ]
  moveToEnd [ self row: buffer lineCount - 1 col: (buffer lineAt: buffer lineCount - 1) size ]
  "ajoute du texte à la fin (même en lecture seule) et y place le curseur"
  appendText: aString [
    | ro |
    ro := readOnly.
    readOnly := false.
    anchorRow := nil.
    self moveToEnd.
    "sortie ajoutée par programme : pas dans l'historique d'annulation"
    recording := false.
    [self insert: aString] ensure: [recording := true].
    readOnly := ro
  ]
  "ajoute une ligne (saut de ligne avant si la dernière n'est pas vide)"
  appendLine: aString [
    (buffer lineCount = 1 and: [(buffer lineAt: 0) isEmpty])
      ifTrue: [self appendText: aString]
      ifFalse: [self appendText: (String new: 1 withAll: (Character value: 10)), aString]
  ]
  "garde au plus n lignes (les plus récentes)"
  keepLast: n [
    | k |
    k := buffer lineCount - n.
    k > 0 ifTrue: [
      buffer removeFirstLines: k.
      row := row - k max: 0.
      self resetHighlight].
    top := top min: (buffer lineCount - 1 max: 0)
  ]
  "colonne d'affichage du curseur"
  cursorColumn [ ^Utf8 widthOf: self currentLine upTo: col ]
  visibleRows [ ^bounds height max: 1 ]
  scrollToCursor [
    | cc |
    row < top ifTrue: [top := row].
    row >= (top + self visibleRows) ifTrue: [top := row - self visibleRows + 1].
    cc := self cursorColumn.
    cc < left ifTrue: [left := cc].
    cc >= (left + (self textColumns max: 1)) ifTrue: [left := cc - (self textColumns max: 1) + 1]
  ]
  "colonnes du texte (sans la barre de défilement de l'écran natif)"
  textColumns [ ^vbar == true ifTrue: [bounds width - 2] ifFalse: [bounds width] ]
  "barre montrée au dernier dessin : une variable (scrollToCursor la lit à chaque mouvement)"
  hasVBar [ ^vbar == true ]
  noteVBar: aBoolean [ vbar := aBoolean ]
  "barre de défilement à l'écran natif : pas pour une saisie d'une ligne ni dans une ScrollView"
  wantsVBar [ ^(parent isKindOf: ScrollView) not ]
  scrollBy: n [ top := ((top + n) min: (buffer lineCount - 1 max: 0)) max: 0 ]

  "--- sélection"
  hasSelection [ ^anchorRow notNil and: [anchorRow ~= row or: [anchorCol ~= col]] ]
  clearSelection [ anchorRow := nil ]
  startSelection [ anchorRow isNil ifTrue: [anchorRow := row. anchorCol := col] ]
  selectAll [
    self clearCarets.
    anchorRow := 0. anchorCol := 0.
    row := buffer lineCount - 1. col := (buffer lineAt: row) size. goal := nil.
    self scrollToCursor
  ]
  "début et fin de la sélection : #(ligne octet ligne octet)"
  selectionRange [
    (anchorRow < row or: [anchorRow = row and: [anchorCol <= col]])
      ifTrue: [^Array with: anchorRow with: anchorCol with: row with: col].
    ^Array with: row with: col with: anchorRow with: anchorCol
  ]
  textFrom: r1 col: c1 to: r2 col: c2 [
    | s |
    r1 = r2 ifTrue: [^(buffer lineAt: r1) copyFrom: c1 + 1 to: c2].
    s := WriteStream on: (String new: 64).
    s nextPutAll: ((buffer lineAt: r1) copyFrom: c1 + 1 to: (buffer lineAt: r1) size); nl.
    r1 + 1 to: r2 - 1 do: [:r | s nextPutAll: (buffer lineAt: r); nl].
    s nextPutAll: ((buffer lineAt: r2) copyFrom: 1 to: c2).
    ^s contents
  ]
  selectedText [
    | r |
    self hasSelection ifFalse: [^''].
    r := self selectionRange.
    ^self textFrom: (r at: 1) col: (r at: 2) to: (r at: 3) col: (r at: 4)
  ]
  "sélection, ou à défaut la ligne du curseur (pour « do it »)"
  selectionOrLine [ ^self hasSelection ifTrue: [self selectedText] ifFalse: [self currentLine] ]
  deleteSelection [
    | r head tail |
    self hasSelection ifFalse: [^self].
    r := self selectionRange.
    head := (buffer lineAt: (r at: 1)) copyFrom: 1 to: (r at: 2).
    tail := (buffer lineAt: (r at: 3)) copyFrom: (r at: 4) + 1 to: (buffer lineAt: (r at: 3)) size.
    self replaceLinesAt: (r at: 1) count: (r at: 3) - (r at: 1) + 1 with: (Array with: head , tail).
    anchorRow := nil.
    self row: (r at: 1) col: (r at: 2)
  ]

"--- recherche et remplacement (le motif tient sur une ligne, sensible à la casse)"
  "sélectionne de (r1, c1) à (r2, c2) ; le curseur est à la fin"
  selectFrom: r1 col: c1 to: r2 col: c2 [
    self row: r1 col: c1.
    anchorRow := row. anchorCol := col.
    self row: r2 col: c2
  ]
  "position #(ligne octet) de la prochaine occurrence de s à partir de (r, c), nil sinon ; wrap :
   reprend au début du texte"
  find: s fromRow: r col: c wrap: wrap [ ^buffer find: s fromRow: r col: c wrap: wrap ]
  "fin de la sélection, ou le curseur : #(ligne octet)"
  searchStart [
    | r |
    self hasSelection ifFalse: [^Array with: row with: col].
    r := self selectionRange.
    ^Array with: (r at: 3) with: (r at: 4)
  ]
  "sélectionne l'occurrence suivante (après la sélection ou le curseur) : #found, #wrapped (reprise
   au début) ou nil (absente)"
  findNext: s [
    | start p |
    start := self searchStart.
    p := self find: s fromRow: (start at: 1) col: (start at: 2) wrap: true.
    p isNil ifTrue: [^nil].
    typingOpen := false.
    self selectFrom: (p at: 1) col: (p at: 2) to: (p at: 1) col: (p at: 2) + s size.
    ((p at: 1) < (start at: 1) or: [(p at: 1) = (start at: 1) and: [(p at: 2) < (start at: 2)]]) ifTrue: [^#wrapped].
    ^#found
  ]
  "vrai si la sélection est exactement s"
  selectionIs: s [ ^self hasSelection and: [self selectedText = s] ]
  "remplace toutes les occurrences de s par t à partir de (r, c) jusqu'à la fin, en une seule
   étape d'annulation ; renvoie le nombre de remplacements"
  replaceAll: s with: t fromRow: r col: c [
    ^self replaceAll: s with: t where: [:k :j | k > r or: [k = r and: [j >= c]]]
  ]
  "remplace, en une seule étape d'annulation, les occurrences de s (position de départ (ligne,
   octet) dans le texte actuel) pour lesquelles aBlock value: ligne value: octet est vrai ; le
   curseur va après le dernier remplacement ; renvoie le nombre de remplacements"
  replaceAll: s with: t where: aBlock [
    | hits p rows parts last endCol before v0 count |
    (readOnly or: [s isEmpty]) ifTrue: [^0].
    "occurrences par la recherche du tampon (fenêtres pour une PieceTable), pas ligne par ligne"
    hits := OrderedCollection new.
    p := Array with: 0 with: 0.
    [(p := self find: s fromRow: (p at: 1) col: (p at: 2) wrap: false) notNil] whileTrue: [
      (aBlock value: (p at: 1) value: (p at: 2)) ifTrue: [hits add: p].
      p := Array with: (p at: 1) with: (p at: 2) + s size].
    hits isEmpty ifTrue: [^0].
    count := hits size.
    typingOpen := false.
    anchorRow := nil.
    before := Array with: row with: col.
    v0 := self version.
    "une ligne réécrite par ligne touchée ; l'annulation ne garde que celles-là (TextUndoBatch)"
    rows := OrderedCollection new.
    hits do: [:h | (rows isEmpty or: [rows last first ~= (h at: 1)]) ifTrue: [rows add: (OrderedCollection with: (h at: 1))]. rows last add: (h at: 2)].
    parts := OrderedCollection new.
    rows do: [:e | | k line out from |
      k := e first.
      line := buffer lineAt: k.
      out := WriteStream on: (String new: line size + 16).
      from := 1.
      (e copyFrom: 2 to: e size) do: [:c |
        out nextPutAll: (line copyFrom: from to: c).
        out nextPutAll: t.
        from := c + s size + 1].
      endCol := out contents size.
      out nextPutAll: (line copyFrom: from to: line size).
      parts add: (TextUndo row: k old: (Array with: line) new: (Array with: out contents) before: nil after: nil versions: nil and: nil).
      self setLine: k to: out contents].
    last := rows last first.
    row := last. col := endCol. goal := nil.
    self scrollToCursor.
    self changed.
    recording == false ifFalse: [
      self undoStack add: (TextUndoBatch parts: parts asArray before: before after: (Array with: row with: col) versions: v0 and: self version).
      undoStack size > 500 ifTrue: [undoStack removeFirst].
      self redoStack removeAll].
    ^count
  ]
  "début de la sélection, ou le curseur : #(ligne octet)"
  selectionStart [
    self hasSelection ifFalse: [^Array with: row with: col].
    ^self selectionRange copyFrom: 1 to: 2
  ]
  "la position a #(ligne octet) précède b"
  position: a before: b [ ^(a at: 1) < (b at: 1) or: [(a at: 1) = (b at: 1) and: [(a at: 2) < (b at: 2)]] ]
  "curseur au début de la ligne n (à partir de 1, bornée), placée vers le haut de la vue"
  goToLine: n [
    self clearSelection.
    typingOpen := false.
    self row: n - 1 col: 0.
    top := (row - (self visibleRows // 3)) max: 0
  ]

"--- annuler / rétablir (Ctrl-Z / Ctrl-Y) : chaque modification enregistre les lignes touchées avant
   et après (références : les chaînes ne sont jamais modifiées sur place). La frappe est regroupée
   par mot : les caractères tapés à la suite sur la ligne s'ajoutent au groupe ouvert ; une espace ou
   une ponctuation le ferme, comme toute autre touche, un clic ou une autre commande."
  undoStack [ ^undoStack ifNil: [undoStack := OrderedCollection new] ]
  redoStack [ ^redoStack ifNil: [redoStack := OrderedCollection new] ]
  canUndo [ ^undoStack notNil and: [undoStack notEmpty] ]
  canRedo [ ^redoStack notNil and: [redoStack notEmpty] ]
  closeUndoGroup [ typingOpen := false ]
  linesFrom: a to: b [
    | r |
    r := Array new: (b - a + 1 max: 0).
    a to: b do: [:i | r at: i - a + 1 put: (buffer lineAt: i)].
    ^r
  ]
  "exécute aBlock (modification des lignes r1..r2) et l'enregistre ; typing : frappe d'un caractère"
  record: r1 to: r2 typing: typing during: aBlock [
    | old size0 before v0 n last |
    (readOnly or: [recording == false]) ifTrue: [^aBlock value].
    old := self linesFrom: r1 to: r2.
    size0 := buffer lineCount.
    before := Array with: row with: col.
    v0 := self version.
    aBlock value.
    n := (r2 - r1 + 1) + (buffer lineCount - size0).
    last := self canUndo ifTrue: [undoStack last] ifFalse: [nil].
    (typing and: [typingOpen == true and: [last notNil and: [last row = r1 and: [n = (r2 - r1 + 1) and: [last newLines size = n]]]]])
      ifTrue: [last extendTo: (self linesFrom: r1 to: r2) after: (Array with: row with: col) version: self version]
      ifFalse: [
        self undoStack add: (TextUndo row: r1 old: old new: (self linesFrom: r1 to: r1 + n - 1)
          before: before after: (Array with: row with: col) versions: v0 and: self version).
        undoStack size > 500 ifTrue: [undoStack removeFirst]].
    typingOpen := typing.
    self redoStack removeAll
  ]
  replaceLinesAt: r count: n with: anArray [
    buffer replaceLinesAt: r count: n with: anArray.
    self hlReplaced: r count: n with: anArray size
  ]
  undo [
    | u |
    (readOnly or: [self canUndo not]) ifTrue: [^false].
    u := undoStack removeLast.
    self clearCarets.
    self applyUndo: u.
    anchorRow := nil.
    self row: (u before at: 1) col: (u before at: 2).
    version := u versionBefore.
    self redoStack add: u.
    typingOpen := false.
    self notifyChange.
    ^true
  ]
  redo [
    | u |
    (readOnly or: [self canRedo not]) ifTrue: [^false].
    u := redoStack removeLast.
    self clearCarets.
    self applyRedo: u.
    anchorRow := nil.
    self row: (u after at: 1) col: (u after at: 2).
    version := u versionAfter.
    self undoStack add: u.
    typingOpen := false.
    self notifyChange.
    ^true
  ]
  applyUndo: u [
    u isBatch
      ifTrue: [u parts reverseDo: [:p | self applyUndo: p]]
      ifFalse: [self replaceLinesAt: u row count: u newLines size with: u oldLines]
  ]
  applyRedo: u [
    u isBatch
      ifTrue: [u parts do: [:p | self applyRedo: p]]
      ifFalse: [self replaceLinesAt: u row count: u oldLines size with: u newLines]
  ]
  "lignes (première, dernière) touchées par la sélection, ou la ligne du curseur"
  editRows [
    | r |
    self hasSelection ifFalse: [^Array with: row with: row].
    r := self selectionRange.
    ^Array with: (r at: 1) with: (r at: 3)
  ]
  isWordChar: aString [
    | v |
    aString size = 1 ifFalse: [^false].
    v := (aString at: 1) value.
    ^(v >= 48 and: [v <= 57]) or: [(v >= 65 and: [v <= 90]) or: [(v >= 97 and: [v <= 122]) or: [v = 95 or: [v >= 128]]]]
  ]

  "--- édition"
  insert: aString [
    | rows typing |
    readOnly ifTrue: [^self].
    self hasCarets ifTrue: [^self multiEdit: #insert text: aString].
    rows := self editRows.
    typing := aString size = 1 and: [self hasSelection not and: [(aString at: 1) value ~= 10]].
    self record: (rows at: 1) to: (rows at: 2) typing: typing during: [self basicInsert: aString].
    "une espace, une ponctuation ou un saut de ligne ferme le mot en cours"
    (self isWordChar: aString) ifFalse: [typingOpen := false]
  ]
  "insère aString au curseur (une seule opération du tampon, même pour un long texte)"
  basicInsert: aString [
    | line head tail parts new |
    readOnly ifTrue: [^self].
    self deleteSelection.
    line := self currentLine.
    head := line copyFrom: 1 to: col.
    tail := line copyFrom: col + 1 to: line size.
    parts := aString linesWithFinal asArray.
    parts size = 1
      ifTrue: [self setLine: row to: head , parts first , tail. col := head size + parts first size]
      ifFalse: [
        new := parts copy.
        new at: 1 put: head , parts first.
        new at: new size put: parts last , tail.
        self replaceLinesAt: row count: 1 with: new.
        row := row + parts size - 1.
        col := parts last size].
    goal := nil.
    self scrollToCursor.
    self changed
  ]
  newline [ self insert: (String new: 1 withAll: (Character value: 10)) ]
  backspace [
    | rows |
    readOnly ifTrue: [^self].
    self hasCarets ifTrue: [^self multiEdit: #backspace text: ''].
    rows := self editRows.
    (self hasSelection not and: [col = 0]) ifTrue: [
      row = 0 ifTrue: [^self].
      rows := Array with: row - 1 with: row].
    self record: (rows at: 1) to: (rows at: 2) typing: false during: [self basicBackspace]
  ]
  basicBackspace [
    | line p prev |
    readOnly ifTrue: [^self].
    self hasSelection ifTrue: [self deleteSelection. ^self changed].
    col > 0 ifTrue: [
      line := self currentLine.
      p := self leftOf: col in: line.
      self setLine: row to: (line copyFrom: 1 to: p), (line copyFrom: col + 1 to: line size).
      col := p]
    ifFalse: [
      row > 0 ifTrue: [
        prev := buffer lineAt: row - 1.
        self setLine: row - 1 to: prev, self currentLine.
        self removeLineAt: row.
        row := row - 1.
        col := prev size]].
    goal := nil.
    self scrollToCursor.
    self changed
  ]
  deleteForward [
    | rows |
    readOnly ifTrue: [^self].
    self hasCarets ifTrue: [^self multiEdit: #delete text: ''].
    rows := self editRows.
    (self hasSelection not and: [col >= self currentLine size]) ifTrue: [
      row >= (buffer lineCount - 1) ifTrue: [^self].
      rows := Array with: row with: row + 1].
    self record: (rows at: 1) to: (rows at: 2) typing: false during: [self basicDeleteForward]
  ]
  basicDeleteForward [
    | line p |
    readOnly ifTrue: [^self].
    self hasSelection ifTrue: [self deleteSelection. ^self changed].
    line := self currentLine.
    col < line size
      ifTrue: [
        p := self rightOf: col in: line.
        self setLine: row to: (line copyFrom: 1 to: col), (line copyFrom: p + 1 to: line size)]
      ifFalse: [
        row < (buffer lineCount - 1) ifTrue: [
          self setLine: row to: line, (buffer lineAt: row + 1).
          self removeLineAt: row + 1]].
    self changed
  ]
  "efface le mot avant le curseur (les blancs qui le suivent compris) ; une étape d'annulation ; en
   début de ligne, avec une sélection ou plusieurs curseurs : comme Retour arrière"
  deleteWordLeft [
    | line p |
    readOnly ifTrue: [^self].
    (self hasCarets or: [self hasSelection or: [col = 0]]) ifTrue: [^self backspace].
    line := self currentLine.
    p := self wordLeft.
    self record: row to: row typing: false during: [
      self setLine: row to: (line copyFrom: 1 to: p) , (line copyFrom: col + 1 to: line size).
      col := p.
      goal := nil.
      self scrollToCursor.
      self changed]
  ]
  "efface le mot après le curseur ; en fin de ligne, avec une sélection ou plusieurs curseurs :
   comme Suppr"
  deleteWordRight [
    | line p |
    readOnly ifTrue: [^self].
    (self hasCarets or: [self hasSelection or: [col >= self currentLine size]]) ifTrue: [^self deleteForward].
    line := self currentLine.
    p := self wordRight.
    self record: row to: row typing: false during: [
      self setLine: row to: (line copyFrom: 1 to: col) , (line copyFrom: p + 1 to: line size).
      goal := nil.
      self changed]
  ]
  killLine [
    | line |
    readOnly ifTrue: [^self].
    self clearCarets.
    line := self currentLine.
    col < line size ifFalse: [^self deleteForward].
    self record: row to: row typing: false during: [
      self class clipboard: (line copyFrom: col + 1 to: line size).
      self setLine: row to: (line copyFrom: 1 to: col).
      self changed]
  ]
  "plusieurs curseurs : une ligne par sélection"
  copySelection [
    | t |
    t := self clipboardText.
    t isNil ifFalse: [self class clipboard: t]
  ]
  "texte copié : la sélection (une ligne par sélection avec plusieurs curseurs), ou nil"
  clipboardText [
    | ts |
    self hasCarets ifFalse: [^self hasSelection ifTrue: [self selectedText] ifFalse: [nil]].
    ts := self caretTexts.
    ts isEmpty ifTrue: [^nil].
    ^ts inject: '' into: [:a :t | a isEmpty ifTrue: [t] ifFalse: [a , (String with: (Character value: 10)) , t]]
  ]
  canCutText [ ^readOnly not and: [self clipboardText notNil] ]
  canPasteText [ ^readOnly not ]
  canSelectAll [ ^true ]
  cutToClipboard [ self canCutText ifFalse: [^false]. self cutSelection. ^true ]
  pasteFromClipboard [ readOnly ifTrue: [^false]. self paste. ^true ]
  pasteText: aString [ readOnly ifTrue: [^false]. self pasteString: aString. self changed. ^true ]
  selectAllContent [ self selectAll. self changed. ^true ]
  cutSelection [
    | rows |
    self hasCarets ifTrue: [readOnly ifTrue: [^self]. self copySelection. ^self multiEdit: #cut text: ''].
    (readOnly or: [self hasSelection not]) ifTrue: [^self].
    self copySelection.
    rows := self editRows.
    self record: (rows at: 1) to: (rows at: 2) typing: false during: [self deleteSelection. self changed]
  ]
  "plusieurs curseurs et autant de lignes que de curseurs : une ligne par curseur"
  paste [ readOnly ifTrue: [^self]. self pasteString: self class clipboard ]
  pasteString: t [
    | ls |
    readOnly ifTrue: [^self].
    self hasCarets ifFalse: [^self insert: t].
    ls := t linesWithFinal asArray.
    (ls size = self caretCount and: [ls size > 1])
      ifTrue: [self multiEdit: #insert texts: ls]
      ifFalse: [self multiEdit: #insert text: t]
  ]

  "--- déplacements (octets, en respectant UTF-8)"
  "caractère précédent / suivant : un caractère et ses marques combinantes (primitive)"
  leftOf: p in: line [
    | q |
    q := line primCharStep: p by: -1.
    q isNil ifFalse: [^q].
    q := p - 1.
    [q > 0 and: [Utf8 isContinuation: (line at: q + 1) value]] whileTrue: [q := q - 1].
    ^q max: 0
  ]
  rightOf: p in: line [
    | q |
    q := line primCharStep: p by: 1.
    q isNil ifFalse: [^q].
    q := p + 1.
    [q < line size and: [Utf8 isContinuation: (line at: q + 1) value]] whileTrue: [q := q + 1].
    ^q min: line size
  ]
  isWordByte: b [ ^b >= 128 or: [Highlighter isWordByte: b] ]
  wordLeft [
    | line p |
    line := self currentLine. p := col.
    [p > 0 and: [(self isWordByte: (line at: p) value) not]] whileTrue: [p := p - 1].
    [p > 0 and: [self isWordByte: (line at: p) value]] whileTrue: [p := p - 1].
    ^p
  ]
  wordRight [
    | line p |
    line := self currentLine. p := col.
    [p < line size and: [(self isWordByte: (line at: p + 1) value) not]] whileTrue: [p := p + 1].
    [p < line size and: [self isWordByte: (line at: p + 1) value]] whileTrue: [p := p + 1].
    ^p
  ]
  moveLeft [
    col > 0 ifTrue: [col := self leftOf: col in: self currentLine]
      ifFalse: [row > 0 ifTrue: [row := row - 1. col := self currentLine size]].
    goal := nil
  ]
  moveRight [
    col < self currentLine size ifTrue: [col := self rightOf: col in: self currentLine]
      ifFalse: [row < (buffer lineCount - 1) ifTrue: [row := row + 1. col := 0]].
    goal := nil
  ]
  moveVertically: n [
    | g |
    g := goal isNil ifTrue: [self cursorColumn] ifFalse: [goal].
    row := ((row + n) max: 0) min: buffer lineCount - 1.
    col := Utf8 byteIndexOf: self currentLine column: g.
    goal := g
  ]
  "applique un déplacement ; avec shift, étend la sélection"
  move: aBlock extend: shift [
    rect := nil.
    self hasCarets ifTrue: [^self moveAll: aBlock extend: shift].
    shift ifTrue: [self startSelection] ifFalse: [self clearSelection].
    aBlock value.
    self scrollToCursor
  ]

  handleKey: ev [
    | c ctrl alt shift |
    c := Key code: ev. ctrl := Key ctrl: ev. alt := Key alt: ev. shift := Key shift: ev.
    "bulle : Alt-T montre le type sous le curseur ; toute autre touche la ferme"
    (alt and: [c = 116 and: [ctrl not and: [self wantsHover]]]) ifTrue: [self toggleTypeTip. ^true].
    self hideTip.
    "toute touche autre que la frappe d'un caractère ferme le mot en cours (annulation)"
    ((c >= 32 and: [(Key isSpecial: c) not and: [(ctrl or: [alt or: [Key super: ev]]) not]]) or: [c = Key backspace])
      ifFalse: [typingOpen := false].
    "curseurs multiples, sélection verticale"
    self multiCaretsAllowed ifTrue: [
      (c = Key escape and: [self hasCarets]) ifTrue: [self clearCarets. ^true].
      (ctrl and: [shift and: [c = Key up or: [c = Key down]]]) ifTrue: [self addCaretVertically: (c = Key up ifTrue: [-1] ifFalse: [1]). ^true].
      (alt and: [c = 106]) ifTrue: [self selectNextOccurrence. ^true].
      (alt and: [c = 98]) ifTrue: [self toggleRectangle. ^true].
      (rect notNil and: [shift and: [ctrl not and: [(Array with: Key up with: Key down with: Key left with: Key right) includes: c]]])
        ifTrue: [self extendRectangle: c. ^true]].
    c = Key left ifTrue: [self move: [(ctrl or: [alt]) ifTrue: [self moveLeft. col := self wordLeft] ifFalse: [self moveLeft]] extend: shift. ^true].
    c = Key right ifTrue: [self move: [(ctrl or: [alt]) ifTrue: [col := self wordRight] ifFalse: [self moveRight]] extend: shift. ^true].
    c = Key up ifTrue: [self move: [self moveVertically: -1] extend: shift. ^true].
    c = Key down ifTrue: [self move: [self moveVertically: 1] extend: shift. ^true].
    c = Key pageUp ifTrue: [self move: [self moveVertically: self visibleRows negated] extend: shift. ^true].
    c = Key pageDown ifTrue: [self move: [self moveVertically: self visibleRows] extend: shift. ^true].
    (c = Key home or: [ctrl and: [c = 97]]) ifTrue: [self move: [(ctrl and: [c = Key home]) ifTrue: [row := 0]. col := 0. goal := nil] extend: shift. ^true].
    (c = Key end or: [ctrl and: [c = 101]]) ifTrue: [self move: [(ctrl and: [c = Key end]) ifTrue: [row := buffer lineCount - 1]. col := self currentLine size. goal := nil] extend: shift. ^true].
    (ctrl and: [c = 99]) ifTrue: [self copySelection. ^true].
    (ctrl and: [c = 120]) ifTrue: [self cutSelection. ^true].
    (ctrl and: [c = 118]) ifTrue: [self paste. ^true].
    (ctrl and: [c = 107]) ifTrue: [self killLine. ^true].
    (ctrl and: [(c = 98 or: [c = 109 or: [c = 110]]) and: [(self codeNavigation: c)]]) ifTrue: [^true].
    (alt and: [c = 97]) ifTrue: [self selectAll. ^true].
    readOnly ifTrue: [^false].
    (ctrl and: [c = 122]) ifTrue: [self undo. ^true].
    (ctrl and: [c = 121]) ifTrue: [self redo. ^true].
    c = Key enter ifTrue: [self newline. ^true].
    "un mot : Ctrl-Retour arrière (le terminal envoie souvent ^H), Alt-Retour arrière ; Ctrl/Alt-Suppr"
    ((c = Key backspace and: [ctrl or: [alt]]) or: [ctrl and: [c = 104]]) ifTrue: [self deleteWordLeft. ^true].
    (c = Key delete and: [ctrl or: [alt]]) ifTrue: [self deleteWordRight. ^true].
    c = Key backspace ifTrue: [self backspace. ^true].
    c = Key delete ifTrue: [self deleteForward. ^true].
    (c = Key tab and: [(Key isPlain: ev)]) ifTrue: [
      (typeSource notNil and: [self completeAtCaret]) ifTrue: [^true].
      self insert: '  '. ^true].
    (Key isSpecial: c) ifTrue: [^false].
    (ctrl or: [alt or: [Key super: ev]]) ifTrue: [^false].
    c >= 32 ifTrue: [self insert: (Utf8 encode: c). ^true].
    ^false
  ]
  "position (ligne, octet) sous le point local"
  placeCursorX: x y: y [
    row := ((top + y) max: 0) min: buffer lineCount - 1.
    col := Utf8 byteIndexOf: self currentLine column: (left + x max: 0).
    goal := nil
  ]
  handleMouse: m [
    self hideTip.
    m isWheelUp ifTrue: [self scrollBy: -3. ^true].
    m isWheelDown ifTrue: [self scrollBy: 3. ^true].
    (self vBarTopFor: m top: top visible: self visibleRows total: buffer lineCount) ifNotNil: [:t |
      top := (t min: (buffer lineCount - self visibleRows max: 0)) max: 0. ^true].
    (m isPress and: [m isLeft and: [m alt and: [self multiCaretsAllowed]]]) ifTrue: [
      typingOpen := false.
      altPress := self pointAtX: m x y: m y.
      ^true].
    (m isDrag and: [m isLeft and: [altPress notNil]]) ifTrue: [
      self rectangleFrom: (altPress at: 1) column: (altPress at: 2) to: ((self pointAtX: m x y: m y) at: 1) column: ((self pointAtX: m x y: m y) at: 2).
      ^true].
    (m isRelease and: [altPress notNil]) ifTrue: [
      rect isNil ifTrue: [self toggleCaretAt: altPress].
      altPress := nil.
      ^true].
    (m isPress and: [m isLeft]) ifTrue: [| now n |
      typingOpen := false.
      self clearCarets.
      self placeCursorX: m x y: m y.
      "double-clic : le mot ; triple-clic : la ligne (au même endroit, à moins de 400 ms)"
      now := Delay millisecondClock.
      n := (lastClick notNil and: [now - (lastClick at: 1) <= TextView doubleClickMs
              and: [(lastClick at: 2) = row and: [(lastClick at: 3) = col]]])
        ifTrue: [(lastClick at: 4) + 1] ifFalse: [1].
      lastClick := Array with: now with: row with: col with: n.
      n = 2 ifTrue: [self selectWordAtCursor. ^true].
      n >= 3 ifTrue: [self selectCurrentLine. ^true].
      anchorRow := row. anchorCol := col.
      ^true].
    (m isDrag and: [m isLeft]) ifTrue: [
      self placeCursorX: m x y: m y.
      self scrollToCursor.
      ^true].
    "relâché sans avoir glissé : pas de sélection, l'ancre posée à l'appui est oubliée"
    (m isRelease and: [self hasSelection not]) ifTrue: [anchorRow := nil].
    ^m isRelease
  ]

  "--- coloration syntaxique (Smalltalk) : highlight: true. hlOut = état de fin de chaque ligne
   (0 aucun, 1 commentaire ouvert, 2 chaîne ouverte : il passe à la ligne suivante) ; les lignes
   0..hlValid-1 sont à jour ; une modification de la ligne r ramène hlValid à r et étend hlDirty
   (dernière ligne touchée) ; le recalcul s'arrête dès qu'une ligne à partir de hlDirty retrouve
   son ancien état de fin (la suite, inchangée, avait été calculée depuis lui). Les segments ne sont calculés que pour les lignes
   dessinées (Highlighter primScan:state:)."
  highlight [ ^highlight == true ]
  highlight: aBoolean [ highlight := aBoolean. self resetHighlight ]
  resetHighlight [ hlOut := nil. hlValid := 0. hlDirty := -1 ]
  hlChanged: r [ hlOut isNil ifFalse: [hlValid := hlValid min: r. hlDirty := hlDirty max: r] ]
  hlInserted: r [
    hlOut isNil ifTrue: [^self].
    r < hlOut size ifTrue: [hlOut add: 0 beforeIndex: r + 1].
    hlDirty >= r ifTrue: [hlDirty := hlDirty + 1].
    self hlChanged: r
  ]
  hlRemoved: r [
    hlOut isNil ifTrue: [^self].
    r < hlOut size ifTrue: [hlOut removeIndex: r + 1].
    hlDirty > r ifTrue: [hlDirty := hlDirty - 1].
    self hlChanged: (r min: buffer lineCount - 1)
  ]
  hlReplaced: r count: n with: m [
    hlOut isNil ifTrue: [^self].
    n timesRepeat: [self hlRemoved: r].
    m timesRepeat: [self hlInserted: r].
    self hlChanged: r
  ]
  "état d'entrée de la ligne r (lignes 0..r-1 à jour)"
  hlStateAt: r [ ^r = 0 ifTrue: [0] ifFalse: [hlOut at: r] ]
  "états à jour pour les lignes 0..last"
  highlightTo: last [
    | k stop out n |
    hlOut isNil ifTrue: [hlOut := OrderedCollection new. hlValid := 0. hlDirty := -1].
    n := buffer lineCount.
    [hlOut size > n] whileTrue: [hlOut removeLast].
    last := last min: n - 1.
    k := hlValid. stop := false.
    [stop not and: [k <= last]] whileTrue: [
      out := ((Highlighter primScan: (buffer lineAt: k) state: (self hlStateAt: k)) ifNil: [#(0)]) at: 1.
      (k >= hlDirty and: [k < hlOut size and: [(hlOut at: k + 1) = out]])
        ifTrue: [stop := true. hlValid := hlOut size. hlDirty := -1]
        ifFalse: [
          k < hlOut size ifTrue: [hlOut at: k + 1 put: out] ifFalse: [hlOut add: out].
          k := k + 1]].
    stop ifFalse: [hlValid := k].
    ^hlOut
  ]
  "segments de la ligne r (Highlighter primScan:state:, en octets)"
  hlSpansAt: r [
    self highlightTo: r.
    ^(Highlighter primScan: (buffer lineAt: r) state: (self hlStateAt: r)) ifNil: [#(0)]
  ]
  "segments de la ligne r : Array (début fin genre…) en octets, genres de Highlighter kinds"
  highlightAt: r [
    | sp k |
    sp := self hlSpansAt: r.
    k := Highlighter kinds.
    ^(2 to: sp size by: 3) asArray collect: [:i | Array with: (sp at: i) with: (sp at: i + 1) with: (k at: (sp at: i + 2))]
  ]
  drawHighlightOn: c [
    | attrs n line |
    n := (c height min: buffer lineCount - top) - 1.
    n < 0 ifTrue: [^self].
    self highlightTo: top + n.
    attrs := self theme syntaxAttrs.
    0 to: n do: [:y |
      line := buffer lineAt: top + y.
      c recolor: ((Highlighter primScan: line state: (self hlStateAt: top + y)) ifNil: [#(0)]) line: line attrs: attrs x: 0 y: y skip: left width: c width]
  ]

  "--- curseurs multiples : le curseur principal (row col anchorRow anchorCol goal) et les autres
   (carets : Arrays #(ligne octet ligne-ancre octet-ancre colonne-visée), ancre nil sans
   sélection). Chaque déplacement s'applique à tous ; une modification aussi, des positions les
   plus hautes aux plus basses en décalant les suivantes, en une seule étape d'annulation. Les
   curseurs qui se rejoignent fusionnent. Sélection verticale (rect = #(ligne colonne ligne
   colonne), colonnes d'affichage) : un curseur par ligne, chacun avec sa sélection."
  multiCaretsAllowed [ ^true ]
  carets [ ^carets ifNil: [#()] ]
  caretCount [ ^self carets size + 1 ]
  hasCarets [ ^carets notNil and: [carets notEmpty] ]
  isRectangle [ ^rect notNil ]
  clearCarets [ carets := nil. rect := nil ]
  snapshot [ ^{row. col. anchorRow. anchorCol. goal} ]
  load: c [ row := c at: 1. col := c at: 2. anchorRow := c at: 3. anchorCol := c at: 4. goal := c at: 5 ]
  "tous les curseurs, le principal d'abord"
  allCarets [ ^(Array with: self snapshot) , self carets asArray ]
  posOf: c [ ^Array with: (c at: 1) with: (c at: 2) ]
  caretHasSelection: c [ ^(c at: 3) notNil and: [(c at: 3) ~= (c at: 1) or: [(c at: 4) ~= (c at: 2)]] ]
  startOf: c [
    | a |
    (c at: 3) isNil ifTrue: [^self posOf: c].
    a := Array with: (c at: 3) with: (c at: 4).
    ^(self position: a before: (self posOf: c)) ifTrue: [a] ifFalse: [self posOf: c]
  ]
  endOf: c [
    | a |
    (c at: 3) isNil ifTrue: [^self posOf: c].
    a := Array with: (c at: 3) with: (c at: 4).
    ^(self position: a before: (self posOf: c)) ifTrue: [self posOf: c] ifFalse: [a]
  ]
  sortedCarets: aCollection [
    | a |
    a := aCollection asArray copy.
    a sort: [:x :y | (self position: (self startOf: y) before: (self startOf: x)) not].
    ^a
  ]
  "p (un élément de all) devient le curseur principal, les autres les curseurs secondaires"
  setCarets: all primary: p [
    self load: p.
    carets := (all reject: [:c | c == p]) asOrderedCollection.
    self mergeCarets
  ]
  "curseurs à la même place ou sélections qui se chevauchent : un seul (le principal gardé)"
  mergeCarets [
    | all p kept |
    self hasCarets ifFalse: [carets := nil. ^self].
    p := self snapshot.
    all := self sortedCarets: (Array with: p) , carets asArray.
    kept := OrderedCollection new.
    all do: [:c | | prev |
      prev := kept isEmpty ifTrue: [nil] ifFalse: [kept last].
      (prev notNil and: [(self position: (self startOf: c) before: (self endOf: prev)) or: [(self startOf: c) = (self startOf: prev)]])
        ifTrue: [c == p ifTrue: [kept removeLast. kept add: c]]
        ifFalse: [kept add: c]].
    carets := (kept reject: [:c | c == p]) asOrderedCollection.
    carets isEmpty ifTrue: [carets := nil]
  ]
  "déplacement de tous les curseurs"
  moveAll: aBlock extend: shift [
    | all p |
    all := self allCarets. p := all first.
    all do: [:c |
      self load: c.
      shift ifTrue: [self startSelection] ifFalse: [self clearSelection].
      aBlock value.
      c at: 1 put: row; at: 2 put: col; at: 3 put: anchorRow; at: 4 put: anchorCol; at: 5 put: goal].
    self setCarets: all primary: p.
    self scrollToCursor
  ]
  "remplace le texte de a à b (#(ligne octet)) par t ; rend la fin du texte inséré"
  replaceFrom: a to: b with: t [
    | head tail parts r new |
    head := (buffer lineAt: (a at: 1)) copyFrom: 1 to: (a at: 2).
    tail := (buffer lineAt: (b at: 1)) copyFrom: (b at: 2) + 1 to: (buffer lineAt: (b at: 1)) size.
    parts := t isEmpty ifTrue: [#('')] ifFalse: [t linesWithFinal asArray].
    r := a at: 1.
    (parts size = 1 and: [(b at: 1) = r]) ifTrue: [
      self setLine: r to: head , parts first , tail.
      ^Array with: r with: head size + parts first size].
    new := parts copy.
    new at: 1 put: head , parts first.
    new at: new size put: (new at: new size) , tail.
    self replaceLinesAt: r count: (b at: 1) - r + 1 with: new.
    ^Array with: r + parts size - 1 with: (parts size = 1 ifTrue: [head size + parts first size] ifFalse: [parts last size])
  ]
  "position p (après b) décalée par un remplacement qui finissait en b et finit maintenant en e"
  shift: p from: b to: e [
    (p at: 1) = (b at: 1) ifTrue: [^Array with: (e at: 1) with: (e at: 2) + (p at: 2) - (b at: 2)].
    ^Array with: (p at: 1) + (e at: 1) - (b at: 1) with: (p at: 2)
  ]
  "plage modifiée par un curseur : sa sélection, sinon selon l'opération (#insert #backspace
   #delete #cut) ; nil : rien à faire"
  rangeFor: c kind: kind [
    | p line |
    (self caretHasSelection: c) ifTrue: [^Array with: (self startOf: c) with: (self endOf: c)].
    kind == #cut ifTrue: [^nil].
    p := self posOf: c.
    kind == #insert ifTrue: [^Array with: p with: p].
    line := buffer lineAt: (p at: 1).
    kind == #backspace ifTrue: [
      (p at: 2) > 0 ifTrue: [^Array with: (Array with: (p at: 1) with: (self leftOf: (p at: 2) in: line)) with: p].
      (p at: 1) = 0 ifTrue: [^nil].
      ^Array with: (Array with: (p at: 1) - 1 with: (buffer lineAt: (p at: 1) - 1) size) with: p].
    (p at: 2) < line size ifTrue: [^Array with: p with: (Array with: (p at: 1) with: (self rightOf: (p at: 2) in: line))].
    (p at: 1) >= (buffer lineCount - 1) ifTrue: [^nil].
    ^Array with: p with: (Array with: (p at: 1) + 1 with: 0)
  ]
  "modification à tous les curseurs ; texts : un texte par curseur (ordre du document) ou nil"
  multiEdit: kind texts: texts [
    | all p order ranges r1 r2 typing |
    all := self allCarets. p := all first.
    order := self sortedCarets: all.
    ranges := (order collect: [:c | self rangeFor: c kind: kind]) asArray.
    r1 := nil. r2 := nil.
    ranges do: [:x | x isNil ifFalse: [
      r1 := r1 isNil ifTrue: [(x at: 1) at: 1] ifFalse: [r1 min: ((x at: 1) at: 1)].
      r2 := r2 isNil ifTrue: [(x at: 2) at: 1] ifFalse: [r2 max: ((x at: 2) at: 1)]]].
    r1 isNil ifTrue: [^self].
    typing := kind == #insert and: [texts first size = 1 and: [(texts first at: 1) value ~= 10
      and: [(all anySatisfy: [:c | self caretHasSelection: c]) not]]].
    rect := nil.
    self record: r1 to: r2 typing: typing during: [
      1 to: order size do: [:i | | x e c b |
        x := ranges at: i. c := order at: i.
        x isNil ifFalse: [
          e := self replaceFrom: (x at: 1) to: (x at: 2) with: (kind == #insert ifTrue: [texts at: i] ifFalse: ['']).
          b := x at: 2.
          c at: 1 put: (e at: 1); at: 2 put: (e at: 2); at: 3 put: nil; at: 5 put: nil.
          i + 1 to: order size do: [:j | | y cj q |
            y := ranges at: j. cj := order at: j.
            y isNil ifFalse: [ranges at: j put: (Array with: (self shift: (y at: 1) from: b to: e) with: (self shift: (y at: 2) from: b to: e))].
            q := self shift: (self posOf: cj) from: b to: e.
            cj at: 1 put: (q at: 1); at: 2 put: (q at: 2).
            (cj at: 3) isNil ifFalse: [
              q := self shift: (Array with: (cj at: 3) with: (cj at: 4)) from: b to: e.
              cj at: 3 put: (q at: 1); at: 4 put: (q at: 2)]]]].
      self setCarets: all primary: p.
      self scrollToCursor.
      self changed].
    (kind == #insert and: [(self isWordChar: texts first) not]) ifTrue: [typingOpen := false]
  ]
  multiEdit: kind text: aString [ ^self multiEdit: kind texts: (Array new: self caretCount withAll: aString) ]
  "textes sélectionnés des curseurs, dans l'ordre du document"
  caretTexts [
    ^((self sortedCarets: self allCarets) select: [:c | self caretHasSelection: c])
      collect: [:c | | a b | a := self startOf: c. b := self endOf: c. self textFrom: (a at: 1) col: (a at: 2) to: (b at: 1) col: (b at: 2)]
  ]
  "un curseur de plus sur la ligne au-dessus (n = -1) ou au-dessous (n = 1) des curseurs, même colonne"
  addCaretVertically: n [
    | all ref r g c |
    all := self allCarets.
    ref := all first.
    all do: [:x | (n < 0 ifTrue: [(x at: 1) < (ref at: 1)] ifFalse: [(x at: 1) > (ref at: 1)]) ifTrue: [ref := x]].
    r := (ref at: 1) + n.
    (r between: 0 and: buffer lineCount - 1) ifFalse: [^self].
    g := (ref at: 5) ifNil: [Utf8 widthOf: (buffer lineAt: (ref at: 1)) upTo: (ref at: 2)].
    c := {r. Utf8 byteIndexOf: (buffer lineAt: r) column: g. nil. nil. g}.
    self setCarets: all , (Array with: c) primary: c.
    self scrollToCursor
  ]
  "Alt-J : sans sélection, le mot sous le curseur ; sinon un curseur de plus sur l'occurrence
   suivante du texte sélectionné (après le dernier curseur, reprise au début)"
  "bornes (octets) du mot qui contient le curseur ; un caractère seul hors d'un mot"
  wordBoundsAtCursor [
    | line a b |
    line := self currentLine. a := col. b := col.
    [a > 0 and: [self isWordByte: (line at: a) value]] whileTrue: [a := a - 1].
    [b < line size and: [self isWordByte: (line at: b + 1) value]] whileTrue: [b := b + 1].
    (a = b and: [b < line size]) ifTrue: [b := b + 1].
    ^Array with: a with: b
  ]
  selectWordAtCursor [
    | w |
    w := self wordBoundsAtCursor.
    (w at: 1) = (w at: 2) ifTrue: [anchorRow := row. anchorCol := col. ^self].
    anchorRow := row. anchorCol := w at: 1. col := w at: 2. goal := nil
  ]
  TextView class >> doubleClickMs [ ^DoubleClick ]
  TextView class >> doubleClickMs: n [ DoubleClick := n ]
  selectCurrentLine [ anchorRow := row. anchorCol := 0. col := self currentLine size. goal := nil ]
  "texte visé par une commande sur le code (Ctrl-B, Ctrl-M, Ctrl-N) : la sélection, sinon le mot
   sous le curseur, avec les deux-points d'un mot-clé qui le suivent (at:)"
  wordOrSelection [
    | w line b |
    self hasSelection ifTrue: [^self selectedText trimSeparators].
    w := self wordBoundsAtCursor.
    line := self currentLine.
    b := w at: 2.
    (b < line size and: [(line at: b + 1) = $:]) ifTrue: [b := b + 1].
    ^(line copyFrom: (w at: 1) + 1 to: b) trimSeparators
  ]
  "Ctrl-B (98), Ctrl-M (109), Ctrl-N (110) : naviguer dans le code (95-codenav.st) ; rien ici"
  codeNavigation: c [ ^false ]
  selectNextOccurrence [
    | s line a b all last p c |
    self hasSelection ifFalse: [
      line := self currentLine. a := col. b := col.
      [a > 0 and: [self isWordByte: (line at: a) value]] whileTrue: [a := a - 1].
      [b < line size and: [self isWordByte: (line at: b + 1) value]] whileTrue: [b := b + 1].
      a = b ifFalse: [anchorRow := row. anchorCol := a. col := b. goal := nil].
      ^self].
    s := self selectedText.
    (s includes: (Character value: 10)) ifTrue: [^self].
    all := self sortedCarets: self allCarets.
    last := self endOf: all last.
    p := self find: s fromRow: (last at: 1) col: (last at: 2) wrap: true.
    p isNil ifTrue: [^self].
    (all anySatisfy: [:x | (self startOf: x) = p]) ifTrue: [^self].
    c := {p at: 1. (p at: 2) + s size. p at: 1. p at: 2. nil}.
    self setCarets: self allCarets , (Array with: c) primary: c.
    self scrollToCursor
  ]
  "un curseur (avec sa sélection) sur chaque occurrence de s ; rend leur nombre"
  selectAllOccurrences: s [
    | all p |
    (s isEmpty or: [s includes: (Character value: 10)]) ifTrue: [^0].
    all := OrderedCollection new.
    p := Array with: 0 with: 0.
    [(p := self find: s fromRow: (p at: 1) col: (p at: 2) wrap: false) notNil] whileTrue: [
      all add: {p at: 1. (p at: 2) + s size. p at: 1. p at: 2. nil}.
      p := Array with: (p at: 1) with: (p at: 2) + s size].
    all isEmpty ifTrue: [^0].
    rect := nil.
    self setCarets: all asArray primary: all first.
    self scrollToCursor.
    ^all size
  ]
  "Alt-B : sélection verticale depuis le curseur (Maj-flèches l'étendent), ou fin du mode"
  toggleRectangle [
    rect isNil
      ifTrue: [rect := Array with: row with: self cursorColumn with: row with: self cursorColumn. self applyRectangle]
      ifFalse: [rect := nil]
  ]
  rectangleFrom: r0 column: x0 to: r1 column: x1 [ rect := Array with: r0 with: x0 with: r1 with: x1. self applyRectangle ]
  applyRectangle [
    | r0 x0 r1 x1 all p |
    r0 := rect at: 1. x0 := rect at: 2. r1 := rect at: 3. x1 := rect at: 4.
    all := OrderedCollection new.
    (r0 min: r1) to: (r0 max: r1) do: [:r | | line c |
      line := buffer lineAt: r.
      c := {r. Utf8 byteIndexOf: line column: x1. r. Utf8 byteIndexOf: line column: x0. x1}.
      all add: c.
      r = r1 ifTrue: [p := c]].
    self load: p.
    carets := (all reject: [:c | c == p]) asOrderedCollection.
    carets isEmpty ifTrue: [carets := nil].
    self scrollToCursor
  ]
  "Maj-flèches en mode rectangle : déplace le coin courant"
  extendRectangle: key [
    | r x |
    r := rect at: 3. x := rect at: 4.
    key = Key up ifTrue: [r := r - 1 max: 0].
    key = Key down ifTrue: [r := r + 1 min: buffer lineCount - 1].
    key = Key left ifTrue: [x := x - 1 max: 0].
    key = Key right ifTrue: [x := x + 1].
    rect at: 3 put: r; at: 4 put: x.
    self applyRectangle
  ]
  "Alt-clic : ajoute un curseur en (ligne, colonne d'affichage), ou retire celui qui y est"
  toggleCaretAt: point [
    | r b all hit c |
    r := point at: 1.
    b := Utf8 byteIndexOf: (buffer lineAt: r) column: (point at: 2).
    all := self allCarets.
    hit := all detect: [:x | (x at: 1) = r and: [(x at: 2) = b]] ifNone: [nil].
    hit notNil ifTrue: [
      all size = 1 ifTrue: [^self].
      all := (all reject: [:x | x == hit]) asArray.
      ^self setCarets: all primary: all first].
    c := {r. b. nil. nil. nil}.
    self setCarets: all , (Array with: c) primary: c
  ]
  pointAtX: x y: y [ ^Array with: (((top + y) max: 0) min: buffer lineCount - 1) with: (left + x max: 0) ]
  "sélections et cases des curseurs secondaires"
  drawCaretsOn: c [
    | t |
    t := self theme.
    self carets do: [:k |
      (self caretHasSelection: k) ifTrue: [self drawSelection: (Array with: ((self startOf: k) at: 1) with: ((self startOf: k) at: 2) with: ((self endOf: k) at: 1) with: ((self endOf: k) at: 2)) on: c].
      (((k at: 1) between: top and: top + c height - 1)) ifTrue: [ | line x ch |
        line := buffer lineAt: (k at: 1).
        x := (Utf8 widthOf: line upTo: (k at: 2)) - left.
        ch := (k at: 2) < line size
          ifTrue: [line copyFrom: (k at: 2) + 1 to: (self rightOf: (k at: 2) in: line)]
          ifFalse: [' '].
        (x between: 0 and: c width - 1) ifTrue: [c text: ch x: x y: (k at: 1) - top attr: Attr inverse]]]
  ]
  drawSelection: sel on: c [
    | t r line s1 s2 a b |
    t := self theme.
    0 to: c height - 1 do: [:y |
      r := top + y.
      r < buffer lineCount ifTrue: [
        (r >= (sel at: 1) and: [r <= (sel at: 3)]) ifTrue: [
          line := buffer lineAt: r.
          s1 := r = (sel at: 1) ifTrue: [Utf8 widthOf: line upTo: (sel at: 2)] ifFalse: [0].
          s2 := r = (sel at: 3) ifTrue: [Utf8 widthOf: line upTo: (sel at: 4)] ifFalse: [(Utf8 columnsOf: line) + 1].
          a := s1 - left max: 0. b := (s2 - left) min: c width.
          b > a ifTrue: [
            c text: (line copyFrom: (Utf8 byteIndexOf: line column: left + a) + 1 to: (Utf8 byteIndexOf: line column: left + b))
              x: a y: y width: b - a attr: (c mark: t selected)]]]]
  ]

  "--- dessin"
  "à l'écran natif, la barre de défilement de NeXT à droite (toujours, comme les maquettes)"
  drawOn: c [
    "au terminal : rien de plus que le texte"
    c isDecorating ifFalse: [^self drawTextOn: c].
    (c width > 12 and: [c height > 3 and: [self wantsVBar]]) ifFalse: [
      self noteVBar: false.
      ^self drawTextOn: c].
    self noteVBar: true.
    self drawTextOn: (c sub: (Rect x: 0 y: 0 width: c width - 2 height: c height)).
    self vBarOn: c top: top visible: self visibleRows total: buffer lineCount
  ]
  drawTextOn: c [
    | t line r sel s1 s2 a b |
    t := self theme.
    c fill: c bounds attr: t normal.
    sel := self hasSelection ifTrue: [self selectionRange] ifFalse: [nil].
    c lines: (buffer linesFrom: top count: c height) from: 1 x: 0 y: 0 width: c width height: c height attr: t normal
      mark: 0 markAttr: 0 skip: left ellipsis: false.
    self highlight ifTrue: [self drawHighlightOn: c].
    sel isNil ifFalse: [self drawSelection: sel on: c].
    self hasCarets ifTrue: [self drawCaretsOn: c].
    focused ifTrue: [c cursorX: self cursorColumn - left y: row - top].
    problemMarks isNil ifFalse: [self drawProblemMarksOn: c].
    tip isNil ifFalse: [self drawTipOn: c]
  ]
  "⚠ au bord droit des lignes qui ont un problème ; à l'écran natif, un trait ondulé (calque
   #squiggle) sous le sélecteur que le message nomme (#sel), sinon sous le texte de la ligne"
  drawProblemMarksOn: c [
    c isDecorating ifTrue: [^self drawSquigglesOn: c].
    self problemRows do: [:r |
      (r between: top and: top + c height - 1) ifTrue: [c text: '⚠' x: c width - 1 y: r - top attr: self theme error]]
  ]
  drawSquigglesOn: c [
    self problems do: [:p | | r range |
      r := p line - 1.
      (r between: top and: (top + c height - 1 min: buffer lineCount - 1)) ifTrue: [
        range := self squiggleColumnsIn: (buffer lineAt: r) message: p message.
        range isNil ifFalse: [ | a b |
          a := (range first - left) max: 0. b := (range last - left) min: c width.
          b > a ifTrue: [c decorate: #squiggle rect: (Rect x: a y: r - top width: b - a height: 1) data: #()]]]]
  ]
  "colonnes {début. fin} à souligner dans line : le premier #mot du message s'il y est, sinon le
   texte sans les blancs ; nil pour une ligne vide"
  squiggleColumnsIn: line message: aString [
    | i j word k a b |
    i := aString indexOf: $#.
    i > 0 ifTrue: [
      j := i + 1.
      [j <= aString size and: [(aString at: j) isLetter or: [(aString at: j) isDigit or: [(aString at: j) = $:]]]] whileTrue: [j := j + 1].
      word := aString copyFrom: i + 1 to: j - 1.
      word isEmpty ifFalse: [
        k := line indexOfSubstring: word startingAt: 1.
        k > 0 ifTrue: [
          a := Utf8 widthOf: line upTo: k - 1.
          ^{a. a + (Utf8 columnsOf: word)}]]].
    a := 0.
    [a < line size and: [(line at: a + 1) isSeparator]] whileTrue: [a := a + 1].
    b := line size.
    [b > a and: [(line at: b) isSeparator]] whileTrue: [b := b - 1].
    b <= a ifTrue: [^nil].
    ^{Utf8 widthOf: line upTo: a. Utf8 widthOf: line upTo: b}
  ]

  "--- bulle et types (outils : typeSource: [:vue | une TypeMap du texte, ou nil])"
  typeSource: aBlock [ typeSource := aBlock. typeCache := nil ]
  hasTypes [ ^typeSource notNil ]
  wantsHover [ ^typeSource notNil or: [self problems notEmpty] ]
  "problèmes marqués (vérification à la sauvegarde : objets qui répondent à line et message, lignes à
   partir de 1) ; valables tant que le texte n'a pas changé depuis"
  showProblems: aCollection [ problemMarks := {self version. aCollection asArray} ]
  "problèmes d'une vérification du texte de cette version (calcul en arrière-plan)"
  showProblems: aCollection version: v [ problemMarks := {v. aCollection asArray} ]
  clearProblems [ problemMarks := nil ]
  problems [ ^(problemMarks notNil and: [(problemMarks at: 1) = self version]) ifTrue: [problemMarks at: 2] ifFalse: [#()] ]
  problemRows [ ^(self problems collect: [:p | p line - 1]) asSet ]
  "carte des types du texte, gardée tant que le texte ne change pas ; nil sans source ou en erreur"
  typeMap [
    | v m |
    typeSource isNil ifTrue: [^nil].
    v := self version.
    (typeCache notNil and: [(typeCache at: 1) = v]) ifTrue: [^typeCache at: 2].
    m := [typeSource value: self] on: Error do: [:e | nil].
    typeCache := {v. m}.
    ^m
  ]
  "lignes de la bulle pour (ligne, octet) : type de la plage, puis problèmes de la ligne"
  tipLinesAtRow: r byte: b [
    | m d out |
    m := self typeMap.
    out := OrderedCollection new.
    m isNil
      ifTrue: [(self problems select: [:p | p line = (r + 1)]) do: [:p | out add: '⚠ ' , p message]]
      ifFalse: [
        d := m describeAtLine: r + 1 byte: b.
        d isNil ifFalse: [out add: d].
        (m problemsOnLine: r + 1) do: [:p | out add: '⚠ ' , p message]].
    ^out isEmpty ifTrue: [nil] ifFalse: [out asArray]
  ]
  "bulle : #(lignes ligne colonne) ; showTip:… et hideTip rendent vrai si l'affichage change"
  tip [ ^tip ]
  tipText [ ^tip isNil ifTrue: [nil] ifFalse: [(tip at: 1) inject: '' into: [:a :l | a isEmpty ifTrue: [l] ifFalse: [a , (String with: (Character value: 10)) , l]]] ]
  showTip: someLines row: r column: x [
    (tip notNil and: [(tip at: 1) = someLines and: [(tip at: 2) = r]]) ifTrue: [^false].
    tip := {someLines. r. x}.
    ^true
  ]
  hideTip [ tip isNil ifTrue: [^false]. tip := nil. ^true ]
  toggleTypeTip [
    | ls |
    tip notNil ifTrue: [^self hideTip].
    ls := self tipLinesAtRow: row byte: col.
    ls isNil ifTrue: [ls := #('(pas de type ici)')].
    ^self showTip: ls row: row column: self cursorColumn
  ]
  "Tab après un début de nom : messages compris par le type du receveur (ou noms visibles) ; un seul
   candidat est inséré (jusqu'au premier mot-clé), plusieurs : leur préfixe commun, liste dans la bulle ;
   faux s'il n'y a pas de nom commencé (Tab indente)"
  completeAtCaret [
    | line ws prefix e ch recvCol m cands one common more |
    line := self currentLine.
    ws := col.
    [ws > 0 and: [| k | k := line at: ws. k isLetter or: [k isDigit or: [k = $_]]]] whileTrue: [ws := ws - 1].
    ws = col ifTrue: [^false].
    prefix := line copyFrom: ws + 1 to: col.
    e := ws.
    [e > 0 and: [(line at: e) = $ ]] whileTrue: [e := e - 1].
    recvCol := nil.
    e > 0 ifTrue: [
      ch := line at: e.
      (ch isLetter or: [ch isDigit or: [ch = $_ or: [ch = $) or: [ch = $] or: [ch = $} or: [ch = $']]]]]]) ifTrue: [recvCol := e]].
    m := self typeMap.
    m isNil ifTrue: [^false].
    cands := [m completionsAtLine: row + 1 byte: recvCol prefix: prefix] on: Error do: [:x | #()].
    cands isEmpty ifTrue: [self showTip: #('(aucune complétion)') row: row column: self cursorColumn. ^true].
    one := [:sel | | i | i := sel indexOf: $:. i = 0 ifTrue: [sel] ifFalse: [(sel copyFrom: 1 to: i) , ' ']].
    cands size = 1 ifTrue: [
      self insert: ((one value: cands first) copyFrom: prefix size + 1 to: (one value: cands first) size).
      ^true].
    common := cands first.
    cands do: [:x | | n | n := 0.
      [n < common size and: [n < x size and: [(common at: n + 1) = (x at: n + 1)]]] whileTrue: [n := n + 1].
      common := common copyFrom: 1 to: n].
    (common indexOf: $:) > 0 ifTrue: [common := common copyFrom: 1 to: (common indexOf: $:)].
    common size > prefix size ifTrue: [self insert: (common copyFrom: prefix size + 1 to: common size)].
    more := cands size > 12 ifTrue: [{'… (+' , (cands size - 12) printString , ')'}] ifFalse: [#()].
    self showTip: (cands size > 12 ifTrue: [cands copyFrom: 1 to: 12] ifFalse: [cands]) , more row: row column: self cursorColumn.
    ^true
  ]
  "survol au point local (x, y) : bulle du type sous le pointeur"
  hoverX: x y: y [
    | p r line b ls |
    self wantsHover ifFalse: [^false].
    (y < 0 or: [y >= self height or: [x < 0 or: [x >= self width]]]) ifTrue: [^self hideTip].
    (top + y) >= buffer lineCount ifTrue: [^self hideTip].
    p := self pointAtX: x y: y.
    r := p at: 1.
    line := buffer lineAt: r.
    ((p at: 2) >= (Utf8 columnsOf: line) and: [typeSource notNil]) ifTrue: [^self hideTip].
    b := Utf8 byteIndexOf: line column: (p at: 2).
    ls := self tipLinesAtRow: r byte: b.
    ls isNil ifTrue: [^self hideTip].
    ^self showTip: ls row: r column: (p at: 2)
  ]
  drawTipOn: c [
    | ls w h x y |
    ls := tip at: 1.
    w := (ls inject: 0 into: [:a :l | a max: (Utf8 columnsOf: l)]) + 2 min: c width.
    h := ls size + 2 min: c height.
    y := (tip at: 2) - top + 1.
    y + h > c height ifTrue: [y := (tip at: 2) - top - h].
    y := y max: 0.
    x := ((tip at: 3) - left) min: c width - w.
    x := x max: 0.
    c fill: (Rect x: x y: y width: w height: h) attr: self theme menu.
    c box: (Rect x: x y: y width: w height: h) style: #rounded attr: self theme menu.
    1 to: (ls size min: h - 2) do: [:i | c text: (ls at: i) x: x + 1 y: y + i width: w - 2 attr: self theme menu]
  ]
]

"Champ d'une ligne : Entrée appelle onAccept: [:text | ], haut/bas parcourent l'historique"
TextView subclass: LineInput [
  | onAccept history histPos masked completer onCompletions |
  wantsVBar [ ^false ]
  initView [ super initView. history := OrderedCollection new. histPos := 1 ]
  multiCaretsAllowed [ ^false ]
  "saisie masquée (mot de passe) : un • par caractère, ni copie ni historique"
  masked: aBoolean [ masked := aBoolean ]
  isMasked [ ^masked == true ]
  copySelection [ self isMasked ifFalse: [super copySelection] ]
  cutSelection [ self isMasked ifFalse: [super cutSelection] ]
  clipboardText [ ^self isMasked ifTrue: [nil] ifFalse: [super clipboardText] ]
  drawOn: c [
    | s n |
    self isMasked ifFalse: [^super drawOn: c].
    n := (Utf8 columnsOf: self text) - left max: 0.
    s := WriteStream on: (String new: n * 3).
    n timesRepeat: [s nextPutAll: '•'].
    c fill: c bounds attr: self theme normal.
    c text: s contents x: 0 y: 0 width: c width attr: self theme normal.
    focused ifTrue: [c cursorX: self cursorColumn - left y: 0]
  ]
  onAccept: aBlock [ onAccept := aBlock ]
  history [ ^history ]
  wantsTab [ ^completer notNil ]
  "Tab : completer value: texte value: curseur (octets) -> ShellCompletion ou nil ; un candidat ou un
   début commun est inséré, sinon onCompletions: reçoit la complétion (liste à montrer)"
  completer: aBlock [ completer := aBlock ]
  onCompletions: aBlock [ onCompletions := aBlock ]
  completeLine [
    | c r |
    c := [completer value: self text value: col] on: Error do: [:e | nil].
    (c isNil or: [c isEmpty]) ifTrue: [^true].
    r := c applyTo: self text.
    r notNil ifTrue: [self setCompleted: r. ^true].
    onCompletions isNil ifFalse: [onCompletions value: c].
    ^true
  ]
  "#(texte curseur) d'une complétion"
  setCompleted: anArray [
    self text: (anArray at: 1).
    self row: 0 col: (anArray at: 2).
    self changed
  ]
  insert: aString [
    "pas de saut de ligne dans un champ"
    | s |
    s := aString copy.
    1 to: s size do: [:i | (s at: i) value = 10 ifTrue: [s at: i put: (Character value: 32)]].
    super insert: s
  ]
  accept [
    | s |
    s := self text.
    (s notEmpty and: [self isMasked not and: [history isEmpty or: [history last ~= s]]]) ifTrue: [history add: s].
    histPos := history size + 1.
    self text: ''.
    onAccept isNil ifFalse: [onAccept value: s]
  ]
  historyStep: n [
    history isEmpty ifTrue: [^self].
    histPos := ((histPos + n) max: 1) min: history size + 1.
    self text: (histPos > history size ifTrue: [''] ifFalse: [history at: histPos]).
    self moveToEnd
  ]
  "Ctrl-A : toute l'entrée sélectionnée (Origine : début de ligne, Ctrl-E : fin)"
  handleKey: ev [
    | c |
    c := Key code: ev.
    ((Key ctrl: ev) and: [c = 97]) ifTrue: [self selectAll. self changed. ^true].
    c = Key enter ifTrue: [self accept. ^true].
    c = Key up ifTrue: [self historyStep: -1. ^true].
    c = Key down ifTrue: [self historyStep: 1. ^true].
    (c = Key tab and: [completer notNil and: [Key isPlain: ev]]) ifTrue: [^self completeLine].
    ^super handleKey: ev
  ]
]

"Champ d'une barre de saisie (InputBar) : focalisable seulement quand la barre est active ;
 Entrée, Échap et Tab vont à la barre"
LineInput subclass: InputField [
  | bar |
  bar: anInputBar [ bar := anInputBar ]
  canFocus [ ^bar notNil and: [bar isActive] ]
  wantsTab [ ^bar notNil and: [bar hasCompleter] ]
  focused: aBoolean [
    super focused: aBoolean.
    (aBoolean not and: [bar notNil]) ifTrue: [bar fieldLostFocus]
  ]
  handleKey: ev [
    | c before r |
    c := Key code: ev.
    c = Key escape ifTrue: [bar cancel. ^true].
    c = Key enter ifTrue: [bar accept. ^true].
    (c = Key tab and: [Key isPlain: ev]) ifTrue: [^bar complete].
    before := self text.
    r := super handleKey: ev.
    self text = before ifFalse: [bar textChanged].
    ^r
  ]
  handleMouse: m [ bar isActive ifFalse: [^bar handleMouse: m]. ^super handleMouse: m ]
]

"Barre de saisie d'une ligne, intégrable dans un outil (barre d'adresse, de recherche…) : libellé,
 champ, texte d'aide. Inactive, elle affiche display (bloc → texte), sinon le texte d'aide en
 grisé ; un clic l'active (onClick: [ ], sinon activate: avec le texte affiché). activate: donne
 le focus au champ (texte proposé sélectionné : la frappe le remplace) ; Entrée → onAccept:
 [:texte | ] puis la barre se désactive (sauf keepOpen: true), Échap → onCancel: [ ] ; à chaque
 désactivation (aussi quand le focus part ailleurs) onDeactivate: [ ], et le focus revient à la vue
 qui l'avait avant ; onChange: [:texte | ] à chaque modification ; Tab complète
 (completer: [:texte | candidats] : préfixe commun, puis chaque candidat à tour de rôle) ;
 historique ↑↓ (textes acceptés)."
View subclass: InputBar [
  | label placeholder field display onAccept onCancel onChange onDeactivate onClick completer
    active previous keepOpen cycle cycleIndex |
  initView [
    super initView.
    label := ''. placeholder := ''. active := false. keepOpen := false.
    field := InputField new.
    field bar: self.
    field parent: self
  ]
  label [ ^label ]
  label: aString [ label := aString. self layout ]
  placeholder: aString [ placeholder := aString ]
  display: aBlock [ display := aBlock ]
  onAccept: aBlock [ onAccept := aBlock ]
  onCancel: aBlock [ onCancel := aBlock ]
  onChange: aBlock [ onChange := aBlock ]
  onDeactivate: aBlock [ onDeactivate := aBlock ]
  onClick: aBlock [ onClick := aBlock ]
  completer: aBlock [ completer := aBlock ]
  hasCompleter [ ^completer notNil ]
  keepOpen: aBoolean [ keepOpen := aBoolean ]
  field [ ^field ]
  text [ ^field text ]
  text: aString [ field text: aString. field moveToEnd ]
  history [ ^field history ]
  isActive [ ^active ]
  children [ ^Array with: field ]
  labelWidth [ ^label isEmpty ifTrue: [0] ifFalse: [(Utf8 columnsOf: label) + 1] ]
  layout [ field bounds: (Rect x: self labelWidth y: 0 width: (bounds width - self labelWidth max: 1) height: 1) ]
  displayText [ ^display isNil ifTrue: [''] ifFalse: [display value] ]
  "fenêtre qui contient la barre (nil si elle n'est pas placée)"
  window [
    | v |
    v := parent.
    [v notNil and: [(v isKindOf: Window) not]] whileTrue: [v := v parent].
    ^v
  ]
  activate: aString [
    | w |
    w := self window.
    active ifFalse: [previous := w isNil ifTrue: [nil] ifFalse: [w focusView]].
    active := true.
    cycle := nil.
    self layout.
    field text: aString.
    "texte vide : pas de sélection ancrée (elle mangerait la première lettre)"
    aString isEmpty ifTrue: [field moveToEnd] ifFalse: [field selectAll].
    w isNil ifTrue: [field focused: true] ifFalse: [w focusView: field]
  ]
  "fin de la saisie : le focus revient à la vue d'avant"
  deactivate [
    | w p |
    active ifFalse: [^self].
    active := false.
    cycle := nil.
    w := self window. p := previous. previous := nil.
    (w notNil and: [p notNil and: [p ~~ field]]) ifTrue: [w focusView: p].
    field focused: false.
    onDeactivate isNil ifFalse: [onDeactivate value]
  ]
  "le focus est parti ailleurs (clic, Tab) : la barre se désactive sans le reprendre"
  fieldLostFocus [
    active ifFalse: [^self].
    previous := nil.
    self deactivate
  ]
  accept [
    | t h |
    t := field text.
    h := field history.
    (t notEmpty and: [h isEmpty or: [h last ~= t]]) ifTrue: [h add: t].
    "onAccept d'abord : le propriétaire connaît encore son mode ; puis la barre se ferme"
    onAccept isNil ifFalse: [onAccept value: t].
    keepOpen ifFalse: [self deactivate]
  ]
  cancel [
    self deactivate.
    onCancel isNil ifFalse: [onCancel value]
  ]
  textChanged [
    cycle := nil.
    onChange isNil ifFalse: [onChange value: field text]
  ]
  "Tab : préfixe commun des candidats, puis chacun à tour de rôle"
  complete [
    | t cands p |
    completer isNil ifTrue: [^false].
    (cycle notNil and: [field text = (cycle at: cycleIndex)]) ifTrue: [
      cycleIndex := cycleIndex \\ cycle size + 1.
      self setCompletion: (cycle at: cycleIndex).
      ^true].
    t := field text.
    cands := (completer value: t) asArray.
    cands isEmpty ifTrue: [^true].
    p := self commonPrefix: cands.
    p size > t size ifTrue: [self setCompletion: p. ^true].
    cands size > 1 ifTrue: [cycle := cands. cycleIndex := 1. self setCompletion: cands first].
    ^true
  ]
  setCompletion: aString [
    | c |
    c := cycle. field text: aString. field moveToEnd.
    onChange isNil ifFalse: [onChange value: aString].
    cycle := c
  ]
  commonPrefix: strings [
    | p |
    p := strings first.
    strings do: [:s | | n |
      n := 0.
      [n < p size and: [n < s size and: [(p at: n + 1) = (s at: n + 1)]]] whileTrue: [n := n + 1].
      p := p copyFrom: 1 to: n].
    ^p
  ]
  drawOn: c [
    | a t |
    a := self theme status.
    c fill: c bounds attr: a.
    label isEmpty ifFalse: [c text: label x: 0 y: 0 width: c width attr: a + Attr bold].
    active ifTrue: [
      field scrollToCursor.
      ^field drawOn: (c sub: field bounds)].
    t := self displayText.
    t isEmpty
      ifTrue: [c text: placeholder x: self labelWidth y: 0 width: (c width - self labelWidth max: 0) attr: (Attr with: a fg: 8)]
      ifFalse: [c text: t x: self labelWidth y: 0 width: (c width - self labelWidth max: 0) attr: a]
  ]
  handleMouse: m [
    (m isPress and: [m isLeft]) ifFalse: [^true].
    active ifTrue: [^true].
    onClick isNil ifTrue: [self activate: self displayText] ifFalse: [onClick value].
    ^true
  ]
]

"Cadre : une barre d'une ligne en haut (affichable ou non), le corps dessous, sans trait de
 séparation"
View subclass: BarFrame [
  | bar body showsBar |
  initView [ super initView. showsBar := true ]
  bar: aView [ bar := aView. bar parent: self. self layout ]
  bar [ ^bar ]
  body: aView [ body := aView. body parent: self. self layout ]
  body [ ^body ]
  showsBar [ ^showsBar and: [bar notNil] ]
  showBar: aBoolean [ showsBar := aBoolean. self layout ]
  children [
    | r |
    r := OrderedCollection new.
    self showsBar ifTrue: [r add: bar].
    body isNil ifFalse: [r add: body].
    ^r asArray
  ]
  layout [
    | h |
    h := self showsBar ifTrue: [1] ifFalse: [0].
    self showsBar ifTrue: [bar bounds: (Rect x: 0 y: 0 width: bounds width height: 1)].
    body isNil ifFalse: [body bounds: (Rect x: 0 y: h width: bounds width height: (bounds height - h max: 0))]
  ]
  drawOn: c [ self drawChildrenOn: c ]
]

"Juxtaposition de vues : #horizontal (côte à côte) ou #vertical (empilées), séparées par un trait.
 Les poids fixent la répartition ; un séparateur se déplace à la souris."
View subclass: SplitView [
  | views weights orientation dragging |
  SplitView class >> horizontal: anArray [ ^self new setViews: anArray orientation: #horizontal ]
  SplitView class >> vertical: anArray [ ^self new setViews: anArray orientation: #vertical ]
  setViews: anArray orientation: o [
    views := anArray asArray.
    views do: [:v | v parent: self].
    weights := Array new: views size withAll: 1.
    orientation := o.
    dragging := 0
  ]
  children [ ^views ]
  orientation [ ^orientation ]
  weights [ ^weights ]
  weights: anArray [ weights := anArray asArray. self layout ]
  isHorizontal [ ^orientation == #horizontal ]
  total [ ^self isHorizontal ifTrue: [bounds width] ifFalse: [bounds height] ]
  "tailles des vues (le trait de séparation prend une cellule)"
  "un poids négatif -k = taille fixe de k cellules ; le reste est réparti selon les poids positifs"
  sizes [
    | avail sum r acc n fixed rest lastFlex |
    n := views size.
    avail := (self total - (n - 1)) max: 0.
    fixed := 0. sum := 0. lastFlex := 0.
    1 to: n do: [:i | | w |
      w := weights at: i.
      w < 0 ifTrue: [fixed := fixed + w negated] ifFalse: [sum := sum + w. lastFlex := i]].
    rest := (avail - fixed) max: 0.
    sum = 0 ifTrue: [sum := 1].
    r := Array new: n.
    acc := 0.
    1 to: n do: [:i | | w |
      w := weights at: i.
      w < 0
        ifTrue: [r at: i put: (w negated min: avail - acc)]
        ifFalse: [r at: i put: (i = lastFlex ifTrue: [0] ifFalse: [rest * w // sum])].
      acc := acc + (r at: i)].
    lastFlex > 0 ifTrue: [r at: lastFlex put: (avail - acc max: 0)].
    ^r
  ]
  layout [
    | sz pos |
    views isNil ifTrue: [^self].
    sz := self sizes.
    pos := 0.
    1 to: views size do: [:i |
      (views at: i) bounds: (self isHorizontal
        ifTrue: [Rect x: pos y: 0 width: (sz at: i) height: bounds height]
        ifFalse: [Rect x: 0 y: pos width: bounds width height: (sz at: i)]).
      pos := pos + (sz at: i) + 1]
  ]
  drawOn: c [
    | t v |
    t := self theme.
    self drawChildrenOn: c.
    1 to: views size - 1 do: [:i |
      v := views at: i.
      self isHorizontal
        ifTrue: [c vline: v bounds right y: 0 height: bounds height code: 9474 attr: t border]
        ifFalse: [c hline: 0 y: v bounds bottom width: bounds width code: 9472 attr: t border]]
  ]
  "indice du séparateur sous la position p (0 si aucun)"
  separatorAt: p [
    1 to: views size - 1 do: [:i |
      (self isHorizontal ifTrue: [(views at: i) bounds right] ifFalse: [(views at: i) bounds bottom]) = p ifTrue: [^i]].
    ^0
  ]
  viewAtX: x y: y [
    (self separatorAt: (self isHorizontal ifTrue: [x] ifFalse: [y])) > 0 ifTrue: [^self].
    ^super viewAtX: x y: y
  ]
  "place le séparateur i à la position p (en gardant au moins 1 cellule de chaque côté)"
  moveSeparator: i to: p [
    | a b start sz both |
    sz := self sizes.
    start := 0. 1 to: i - 1 do: [:k | start := start + (sz at: k) + 1].
    both := (sz at: i) + (sz at: i + 1).
    a := ((p - start) max: 1) min: both - 1.
    b := both - a.
    weights := sz copy.
    weights at: i put: a; at: i + 1 put: b.
    self layout
  ]
  handleMouse: m [
    | p |
    p := self isHorizontal ifTrue: [m x] ifFalse: [m y].
    (m isPress and: [m isLeft]) ifTrue: [dragging := self separatorAt: p. ^dragging > 0].
    (m isDrag and: [dragging > 0]) ifTrue: [self moveSeparator: dragging to: p. ^true].
    m isRelease ifFalse: [^false].
    p := dragging.
    dragging := 0.
    ^p > 0
  ]
]

"Menu surgissant : éléments (libellé -> bloc), Entrée/clic = choix, Échap = annulation.
 onClose: [:item | ] reçoit l'Association choisie ou nil ; le bloc de l'élément est exécuté."
"menu : entrées libellé -> bloc ; une entrée dont la valeur est un Array d'entrées est un
 sous-menu (« ▸ » ; il remplace le menu, « ‹ Retour » revient) ; une entrée de valeur #separator
 est un trait (jamais choisie) ; défile s'il est plus haut que la zone où il est placé. À l'écran
 natif (compact: true) : sans rangées de bord ; en style #vertical (menus de NeXT), chaque niveau
 a son titre et un sous-menu s'ouvre à droite de son parent, qui reste montré (cascade)"
View subclass: PopupMenu [
  | entries selection onClose top stack area origin onSide compact style title titles pitch |
  PopupMenu class >> entries: aCollection [ ^self new setEntries: aCollection ]
  setEntries: aCollection [ entries := aCollection asArray. selection := 1. top := 0. compact := false. style := #bar. self skipSeparator: 1. self fitAtX: 0 y: 0 ]
  entries [ ^entries ]
  selection [ ^selection ]
  canFocus [ ^true ]
  onClose: aBlock [ onClose := aBlock ]
  "menu d'une barre de menus : ← / → au premier niveau appellent aBlock avec -1 / 1"
  onSide: aBlock [ onSide := aBlock ]
  "écran natif : pas de rangées de bord (le dessin en pixels a son cadre)"
  compact: aBoolean [ compact := aBoolean. self refit ]
  isCompact [ ^compact == true ]
  "#bar (menu déroulant) ou #vertical (menus de NeXT : titre et cascade) ; title : titre du premier niveau"
  "les menus de NeXT n'ont pas de traits entre les groupes (maquettes) : les séparateurs sont retirés"
  style: aSymbol title: aString [
    style := aSymbol. title := aString.
    style == #vertical ifTrue: [entries := self withoutSeparators: entries. selection := 1. self skipSeparator: 1].
    self refit
  ]
  withoutSeparators: anArray [ ^(anArray reject: [:e | self isSeparator: e]) asArray ]
  style [ ^style ]
  isCascade [ ^style == #vertical and: [self isCompact] ]
  "écran natif : rangées des menus de NeXT d'une hauteur à elles (20 px des maquettes), sans suivre
   la grille ; {hauteur d'une cellule. hauteur d'une rangée (px). bloc : décalage vertical du
   pointeur dans sa cellule (px)}"
  pitch: anArray [ pitch := anArray. self refit ]
  hasPitch [ ^pitch notNil and: [self isCascade] ]
  cellPx [ ^pitch first ]
  rowPx [ ^pitch at: 2 ]
  "cellules d'un niveau de n rangées sous son titre (et l'ombre de deux pixels)"
  cellsForRows: n [ ^(n + 1) * self rowPx + 2 + self cellPx - 1 // self cellPx ]
  isSubmenu: entry [ ^entry value isArray ]
  "entrée inactive (valeur #disabled) : grisée, sans effet"
  isDisabled: entry [ ^entry value == #disabled ]
  isSeparator: entry [ ^entry value == #separator ]
  labelOf: entry [ ^(self isSubmenu: entry) ifTrue: [entry key , ' ▸'] ifFalse: [entry key] ]
  "largeur d'un niveau (ses entrées, son titre en cascade)"
  widthOf: anArray title: aString [
    | w |
    self isCompact ifTrue: [^self compactWidthOf: anArray title: aString].
    w := 4.
    anArray do: [:e | (self isSeparator: e) ifFalse: [w := w max: (Utf8 columnsOf: (self labelOf: e)) + 4]].
    (aString notNil and: [self isCascade]) ifTrue: [w := w max: (Utf8 columnsOf: aString) + 3].
    ^w
  ]
  "écran natif : libellé, puis son raccourci court (^D) ; au moins 27 colonnes (190 pixels des
   maquettes) pour un menu déroulant, 22 pour un menu de NeXT"
  compactWidthOf: anArray title: aString [
    | w |
    w := style == #vertical ifTrue: [22] ifFalse: [27].
    anArray do: [:e | (self isSeparator: e) ifFalse: [ | label key |
      label := PopupMenu labelWithoutShortcut: e key.
      key := PopupMenu shortcutOf: e key.
      w := w max: (Utf8 columnsOf: label) + 6 + (key isNil ifTrue: [0] ifFalse: [(Utf8 columnsOf: (PopupMenu gemShortcutOf: key)) + 3])]].
    (aString notNil and: [self isCascade]) ifTrue: [w := w max: (Utf8 columnsOf: aString) + 3].
    ^w
  ]
  border [ ^self isCompact ifTrue: [0] ifFalse: [1] ]
  "rangée du titre d'un niveau (cascade)"
  titleRows [ ^self isCascade ifTrue: [1] ifFalse: [0] ]
  "niveaux montrés : {entrées. titre. x. y. sélection. haut} du premier au courant"
  levels [
    | out x y es ts |
    self isCascade ifFalse: [^{{entries. title. 0. 0. selection. top}}].
    out := OrderedCollection new.
    es := (stack ifNil: [#()]) asArray , {{entries. selection. top}}.
    ts := titles ifNil: [#()].
    x := 0. y := 0.
    es doWithIndex: [:lv :k | | t |
      t := k = 1 ifTrue: [title] ifFalse: [k - 1 <= ts size ifTrue: [ts at: k - 1] ifFalse: [nil]].
      out add: {lv first. t. x. y. lv at: 2. lv at: 3}.
      k < es size ifTrue: [
        "le titre du sous-menu à la hauteur de l'entrée choisie (à la cellule la plus proche : une
         décoration commence au bord d'une cellule)"
        y := self hasPitch
          ifTrue: [(y * self cellPx + (self rowPx * ((lv at: 2) - (lv at: 3))) + (self cellPx quo: 2)) // self cellPx]
          ifFalse: [y + 1 + ((lv at: 2) - 1 - (lv at: 3))].
        "écran natif (rangées en pixels) : le sous-menu collé à son parent, comme les maquettes"
        x := x + (self widthOf: lv first title: t) + (self hasPitch ifTrue: [0] ifFalse: [1])]].
    ^out asArray
  ]
  preferredWidth [
    | ls last |
    ls := self levels.
    last := ls last.
    ^(last at: 3) + (self widthOf: last first title: (last at: 2))
  ]
  preferredHeight [
    | ls |
    ls := self levels.
    self hasPitch ifTrue: [^ls inject: 0 into: [:m :lv | m max: (lv at: 4) + (self cellsForRows: lv first size)]].
    ^ls inject: 0 into: [:m :lv | m max: (lv at: 4) + lv first size + self titleRows + (2 * self border)]
  ]
  "lignes d'entrées visibles (niveau courant)"
  visibleRows [
    self hasPitch ifTrue: [^((bounds height - (self levels last at: 4)) * self cellPx - 2) // self rowPx - 1 max: 1].
    ^bounds height - (2 * self border) - self titleRows - (self levels last at: 4) max: 1
  ]
  "place le menu en (x, y), à l'intérieur de area si fourni"
  fitAtX: x y: y [ origin := Array with: x with: y. self bounds: (Rect x: x y: y width: self preferredWidth height: self preferredHeight) ]
  fitAtX: x y: y in: anArea [
    | w h |
    area := anArea. origin := Array with: x with: y.
    w := self preferredWidth min: area width. h := self preferredHeight min: area height.
    self bounds: (Rect x: ((x min: area right - w) max: area left) y: ((y min: area bottom - h) max: area top) width: w height: h).
    self scrollToSelection
  ]
  refit [ origin isNil ifTrue: [^self]. area isNil ifTrue: [self fitAtX: (origin at: 1) y: (origin at: 2)] ifFalse: [self fitAtX: (origin at: 1) y: (origin at: 2) in: area] ]
  scrollToSelection [
    selection - 1 < top ifTrue: [top := selection - 1].
    selection - 1 >= (top + self visibleRows) ifTrue: [top := selection - self visibleRows].
    top := (top min: (entries size - self visibleRows max: 0)) max: 0
  ]
  "première entrée choisissable à partir de i dans le sens dir (les traits sont sautés)"
  skipSeparator: dir [
    | i |
    entries isEmpty ifTrue: [^self].
    i := selection.
    [i between: 1 and: entries size] whileTrue: [
      (self isSeparator: (entries at: i)) ifFalse: [selection := i. ^self].
      i := i + dir]
  ]
  select: i [
    | dir |
    dir := i < selection ifTrue: [-1] ifFalse: [1].
    selection := (i max: 1) min: entries size.
    self skipSeparator: dir.
    (entries notEmpty and: [self isSeparator: (entries at: selection)]) ifTrue: [self skipSeparator: dir negated].
    self scrollToSelection
  ]
  kindOf: e [
    (self isSeparator: e) ifTrue: [^#sep].
    (self isSubmenu: e) ifTrue: [^#sub].
    (self isDisabled: e) ifTrue: [^#disabled].
    ^#item
  ]
  drawOn: c [
    | t ls b |
    t := self theme.
    "en cascade, seuls les niveaux sont peints : le reste du rectangle laisse voir ce qui est dessous"
    self isCascade ifFalse: [c fill: c bounds attr: t menu].
    b := self border.
    b > 0 ifTrue: [c box: c bounds style: #single attr: t menu].
    ls := self levels.
    ls doWithIndex: [:lv :k | | es sel tp n x y w current |
      es := lv first. sel := lv at: 5. tp := lv at: 6.
      x := lv at: 3. y := (lv at: 4) + b.
      w := k = ls size ifTrue: [c width - x - b] ifFalse: [self widthOf: es title: (lv at: 2)].
      current := k = ls size.
      self hasPitch
        ifTrue: [self drawPitchedLevel: lv current: current x: x width: w on: c]
        ifFalse: [
          self isCascade ifTrue: [
            c fill: (Rect x: x y: y width: w height: (current ifTrue: [(self visibleRows min: es size - tp) + 1] ifFalse: [es size + 1])) attr: t menu.
            c text: ' ' , ((lv at: 2) ifNil: ['']) x: x y: y width: w attr: t menuSelected + Attr bold.
            y := y + 1].
          n := current ifTrue: [self visibleRows] ifFalse: [es size].
          1 to: (n min: es size - tp) do: [:i | | e a |
            e := es at: i + tp.
            a := i + tp = sel ifTrue: [t menuSelected] ifFalse: [t menu].
            ((self isDisabled: e) and: [i + tp ~= sel]) ifTrue: [a := (Attr fg: 8 bg: 7)].
            (self isSeparator: e)
              ifTrue: [c text: (String new: w withAll: $-) x: x + b y: y + i - 1 width: w - b attr: (Attr fg: 8 bg: 7)]
              ifFalse: [c text: ' ', (self labelOf: e) x: x + b y: y + i - 1 width: w - b attr: (c ui: a)]].
          c isDecorating ifTrue: [
            c decorate: #menu rect: (Rect x: x y: (lv at: 4) width: w + (2 * b) height: (n min: es size - tp) + self titleRows + (2 * b)) data: {
              ((1 to: (n min: es size - tp)) collect: [:i | | e |
                e := es at: i + tp.
                {e key. self kindOf: e. i + tp = sel}]) asArray.
              tp > 0. tp + n < es size. style. (self isCascade ifTrue: [(lv at: 2) ifNil: ['']] ifFalse: [nil])}]]].
    c isDecorating ifTrue: [^self].
    top > 0 ifTrue: [c text: '▴' x: c width - 2 y: 0 attr: t menu].
    top + self visibleRows < entries size ifTrue: [c text: '▾' x: c width - 2 y: c height - 1 attr: t menu]
  ]
  "un niveau à rangées de pixels (menus de NeXT à l'écran natif) : seulement le fond des cellules et
   la décoration, qui dessine titre et rangées à leur hauteur"
  drawPitchedLevel: lv current: current x: x width: w on: c [
    | es tp n shown r |
    es := lv first. tp := lv at: 6.
    n := current ifTrue: [self visibleRows] ifFalse: [es size].
    shown := n min: es size - tp.
    r := Rect x: x y: (lv at: 4) width: w height: (self cellsForRows: shown).
    c fill: r attr: self theme menu.
    c decorate: #menu rect: r data: {
      ((1 to: shown) collect: [:i | | e | e := es at: i + tp. {e key. self kindOf: e. i + tp = (lv at: 5)}]) asArray.
      tp > 0. tp + n < es size. style. (lv at: 2) ifNil: ['']. self rowPx}
  ]
  "ouvre le sous-menu (les entrées remplacent celles du menu ; en cascade, le parent reste montré)"
  enter: subEntries [
    stack isNil ifTrue: [stack := OrderedCollection new].
    titles isNil ifTrue: [titles := OrderedCollection new].
    stack addLast: {entries. selection. top}.
    titles addLast: (entries at: selection) key.
    entries := self isCascade ifTrue: [self withoutSeparators: subEntries asArray] ifFalse: [(Array with: (I18n ui: '‹ Retour') -> #back) , subEntries asArray].
    selection := 1. top := 0.
    self skipSeparator: 1.
    self refit
  ]
  back [
    | lv |
    (stack isNil or: [stack isEmpty]) ifTrue: [^self].
    lv := stack removeLast.
    titles isEmpty ifFalse: [titles removeLast].
    entries := lv first.
    self isCascade
      ifTrue: [selection := lv at: 2. top := lv at: 3]
      ifFalse: [selection := 1. top := 0].
    self refit
  ]
  close: entry [
    (entry notNil and: [entry value == #back]) ifTrue: [^self back].
    (entry notNil and: [(self isDisabled: entry) or: [self isSeparator: entry]]) ifTrue: [^self].
    (entry notNil and: [self isSubmenu: entry]) ifTrue: [^self enter: entry value].
    onClose isNil ifFalse: [onClose value: entry].
    entry isNil ifFalse: [entry value value]
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    c = Key up ifTrue: [self select: selection - 1. ^true].
    c = Key down ifTrue: [self select: selection + 1. ^true].
    c = Key home ifTrue: [self select: 1. ^true].
    c = Key end ifTrue: [self select: entries size. ^true].
    c = Key pageUp ifTrue: [self select: selection - self visibleRows. ^true].
    c = Key pageDown ifTrue: [self select: selection + self visibleRows. ^true].
    c = Key enter ifTrue: [self close: (entries isEmpty ifTrue: [nil] ifFalse: [entries at: selection]). ^true].
    c = Key right ifTrue: [
      (entries notEmpty and: [self isSubmenu: (entries at: selection)])
        ifTrue: [self enter: (entries at: selection) value]
        ifFalse: [onSide isNil ifFalse: [onSide value: 1]].
      ^true].
    (c = Key left and: [onSide notNil and: [stack isNil or: [stack isEmpty]]]) ifTrue: [onSide value: -1. ^true].
    (c = Key left or: [c = Key backspace]) ifTrue: [self back. ^true].
    c = Key escape ifTrue: [self close: nil. ^true].
    ((Key isPlain: ev) and: [c > 32 and: [c < 127]]) ifTrue: [
      I18n locale = #en ifTrue: [| i |
        i := self mnemonics indexOf: (Character value: c) asLowercase.
        i > 0 ifTrue: [self select: i. self close: (entries at: i)].
        ^true].
      self keyChoice: c ifNone: [^true]].
    ^true
  ]
  "une lettre choisit l'entrée : en cascade (menus de NeXT), par son raccourci affiché à droite (la
   lettre de « (Ctrl-D) ») ; sinon par l'initiale de son libellé"
  keyChoice: c ifNone: aBlock [
    self isCascade ifTrue: [
      1 to: entries size do: [:i | (self shortcutLetterOf: (entries at: i) key) = (String with: (Character value: c)) ifTrue: [self select: i. ^self close: (entries at: i)]]].
    1 to: entries size do: [:i |
      (((entries at: i) key isEmpty not) and: [((entries at: i) key at: 1) value = c]) ifTrue: [self select: i. ^self close: (entries at: i)]].
    ^aBlock value
  ]
  "lettre de NeXT du raccourci d'un libellé « … (Ctrl-D) » : d, D avec Maj, nil sans raccourci"
  shortcutLetterOf: aLabel [ ^PopupMenu nextLetterOf: (PopupMenu shortcutOf: aLabel) ]
  "raccourci d'un libellé « … (Ctrl-D) » / « … (F2) » ; nil si la parenthèse finale n'en est pas un
   (« Variables (types) »)"
  PopupMenu class >> shortcutOf: aLabel [
    | i |
    i := self shortcutStartIn: aLabel.
    i isNil ifTrue: [^nil].
    ^aLabel copyFrom: i + 2 to: aLabel size - 1
  ]
  PopupMenu class >> labelWithoutShortcut: aLabel [
    | i |
    i := self shortcutStartIn: aLabel.
    i isNil ifTrue: [^aLabel].
    ^aLabel copyFrom: 1 to: i - 1
  ]
  PopupMenu class >> shortcutStartIn: aLabel [
    | i k |
    (aLabel notEmpty and: [aLabel last = $)]) ifFalse: [^nil].
    i := 0.
    [(k := aLabel indexOfSubstring: ' (' startingAt: i + 1) > 0] whileTrue: [i := k].
    i > 1 ifFalse: [^nil].
    k := aLabel copyFrom: i + 2 to: aLabel size - 1.
    (self isShortcut: k) ifFalse: [^nil].
    ^i
  ]
  "« Ctrl-D », « Maj-F8 », « F2 », « Esc »…  : sans espace, une touche nommée ou des modificateurs"
  PopupMenu class >> isShortcut: k [
    (k isEmpty or: [k size > 16 or: [k includes: $ ]]) ifTrue: [^false].
    (k includes: $-) ifTrue: [^true].
    (k first = $F and: [(k size between: 2 and: 3) and: [(k copyFrom: 2 to: k size) allSatisfy: [:ch | ch isDigit]]]) ifTrue: [^true].
    ^#('Esc' 'Tab' 'Entrée' 'Enter' 'Suppr' 'Del') includes: k
  ]
  "« Ctrl-D » -> « d », « Maj-Ctrl-D » / « Ctrl-Shift-D » -> « D » (une touche d'un caractère, sinon nil)"
  PopupMenu class >> nextLetterOf: aShortcut [
    | parts k shift |
    aShortcut isNil ifTrue: [^nil].
    parts := (aShortcut splitOn: $-) asArray.
    parts isEmpty ifTrue: [^nil].
    k := parts last.
    k size = 1 ifFalse: [^nil].
    shift := parts anySatisfy: [:p | p = 'Maj' or: [p = 'Shift' or: [p = 'S']]].
    ^shift ifTrue: [k asUppercase] ifFalse: [k asLowercase]
  ]
  "« Ctrl-D » -> « ^D », « Maj-Ctrl-D » -> « ⇧^D », « Alt-T » -> « ◆T » (barre du GEM) ; le reste tel quel"
  PopupMenu class >> gemShortcutOf: aShortcut [
    | parts s mods |
    aShortcut isNil ifTrue: [^nil].
    parts := (aShortcut splitOn: $-) asArray.
    parts size < 2 ifTrue: [^aShortcut].
    mods := parts copyFrom: 1 to: parts size - 1.
    s := WriteStream on: String new.
    (mods anySatisfy: [:p | p = 'Maj' or: [p = 'Shift' or: [p = 'S']]]) ifTrue: [s nextPutAll: '⇧'].
    (mods anySatisfy: [:p | p = 'Alt' or: [p = 'Meta' or: [p = 'M']]]) ifTrue: [s nextPutAll: '◆'].
    (mods anySatisfy: [:p | p = 'Ctrl' or: [p = 'C']]) ifTrue: [s nextPutAll: '^'].
    s nextPutAll: parts last.
    ^s contents
  ]
  "niveau et entrée sous un point (cascade : un clic dans un parent y revient)"
  levelAtX: x y: y [
    | ls b |
    ls := self levels.
    b := self border.
    ls size to: 1 by: -1 do: [:k | | lv w i |
      lv := ls at: k.
      w := self widthOf: lv first title: (lv at: 2).
      i := self hasPitch
        ifTrue: [ | py | py := (y - (lv at: 4)) * self cellPx + ((pitch at: 3) value min: self cellPx - 1).
          py < self rowPx ifTrue: [0] ifFalse: [py // self rowPx + (lv at: 6)]]
        ifFalse: [y - (lv at: 4) - b - self titleRows + 1 + (lv at: 6)].
      ((x between: (lv at: 3) and: (lv at: 3) + w - 1) and: [i between: 1 and: lv first size]) ifTrue: [^{k. i}]].
    ^nil
  ]
  handleMouse: m [
    | hit k i |
    m isWheelUp ifTrue: [top := top - 3 max: 0. ^true].
    m isWheelDown ifTrue: [top := (top + 3) min: (entries size - self visibleRows max: 0). ^true].
    hit := self levelAtX: m x y: m y.
    hit isNil ifTrue: [m isPress ifTrue: [self close: nil]. ^true].
    k := hit first. i := hit last.
    "un parent : on y revient (son sous-menu se ferme)"
    [k < self levels size] whileTrue: [self back].
    (self isSeparator: (entries at: i)) ifTrue: [^true].
    (m isPress or: [m isDrag]) ifTrue: [selection := i].
    m isRelease ifTrue: [self close: (entries at: i)].
    ^true
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Attr Canvas Character Delay Dictionary Error Highlighter I18n Key LineBuffer MouseEvent
  Object OrderedCollection Rect ScrollView String SystemClipboard Utf8 Window WriteStream"
