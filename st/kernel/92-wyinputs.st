"Composants de saisie (épique #504, étapes 3 à 6) : curseur à glisser (Slider), champ numérique
 (NumberInput), liste déroulante modifiable et champ à suggestions (ComboBox, liste PopupList),
 sélecteurs de date (DatePicker) et de couleur (ColorPicker, palette ColorPalette).
 Les listes, le calendrier et la palette s'ouvrent dans la surimpression de la fenêtre
 (Window>>openPopup:for:, 93-desktop.st) : posés au-dessus du contenu, ils reçoivent la souris,
 tandis que les touches restent au composant qui a le focus et qui les leur transmet. Sans fenêtre
 (tests), la liste existe quand même (isOpen, list), elle n'est simplement pas montrée.
 Messages : #changed (avec la valeur) pour tous, #selected (ComboBox : élément choisi dans la
 liste ; DatePicker : date choisie dans le calendrier)."

"curseur à glisser : valeur entre min et max, par pas (step) ; ← ↓ et → ↑ d'un pas, PageUp /
 PageDown d'un dixième de l'étendue, Origine / Fin aux bornes, molette d'un pas ; appui et glissé
 sur la piste : la valeur suit le pointeur ; horizontal (défaut) ou vertical (vertical: true, max
 en haut)"
Widget subclass: Slider [
  | min max step value vertical |
  Slider class >> min: a max: b [ ^self new min: a max: b; yourself ]
  initView [ super initView. min := 0. max := 100. step := 1. value := 0. vertical := false ]
  min [ ^min ]
  max [ ^max ]
  min: a max: b [ min := a. max := b max: a. self value: value ]
  step [ ^step ]
  step: n [ step := n max: 1 ]
  vertical [ ^vertical ]
  vertical: aBoolean [ vertical := aBoolean ]
  value [ ^value ]
  "valeur bornée et ramenée au pas (depuis min) ; #changed si elle change"
  value: n [
    | v |
    v := self normalize: n.
    v = value ifTrue: [^self].
    value := v.
    self invalidate.
    self emit: #changed with: v
  ]
  normalize: n [
    | v |
    v := (n max: min) min: max.
    v := min + (((v - min + (step quo: 2)) quo: step) * step).
    ^v min: max
  ]
  stepBy: k [ self disabled ifFalse: [self value: value + (k * step)]. ^true ]
  "part de l'étendue, en millièmes (0 à 1000)"
  fraction [ ^max = min ifTrue: [0] ifFalse: [(value - min) * 1000 quo: max - min] ]
  preferredHeight [ ^vertical ifTrue: [nil] ifFalse: [1] ]
  preferredWidth [ ^vertical ifTrue: [1] ifFalse: [nil] ]
  "longueur de la piste en cellules et position (0 à longueur - 1) du bouton"
  trackLength [ ^(vertical ifTrue: [bounds height] ifFalse: [bounds width]) max: 1 ]
  knobPosition [ ^(self trackLength - 1) * self fraction + 500 quo: 1000 ]
  "valeur au point p de la piste (0 en haut pour un curseur vertical)"
  valueAt: p [
    | n q |
    n := self trackLength - 1.
    n <= 0 ifTrue: [^min].
    q := (p max: 0) min: n.
    vertical ifTrue: [q := n - q].
    ^min + ((max - min) * q + (n quo: 2) quo: n)
  ]
  handleKey: ev [
    | c page |
    self disabled ifTrue: [^false].
    c := Key code: ev.
    page := ((max - min) quo: 10 * step) max: 1.
    (c = Key left or: [c = Key down]) ifTrue: [^self stepBy: -1].
    (c = Key right or: [c = Key up]) ifTrue: [^self stepBy: 1].
    c = Key pageDown ifTrue: [^self stepBy: page negated].
    c = Key pageUp ifTrue: [^self stepBy: page].
    c = Key home ifTrue: [self value: min. ^true].
    c = Key end ifTrue: [self value: max. ^true].
    ^false
  ]
  handleMouse: m [
    self disabled ifTrue: [^true].
    m isWheelUp ifTrue: [^self stepBy: 1].
    m isWheelDown ifTrue: [^self stepBy: -1].
    ((m isPress and: [m isLeft]) or: [m isDrag]) ifTrue: [self value: (self valueAt: (vertical ifTrue: [m y] ifFalse: [m x]))].
    ^true
  ]
  drawOn: c [
    | a on k n |
    a := self style attr.
    on := (Theme current styleFor: #accent state: #normal) attr.
    c fill: c bounds attr: self theme normal.
    n := self trackLength.
    k := self knobPosition.
    0 to: n - 1 do: [:i | | ch at |
      ch := i = k ifTrue: ['●'] ifFalse: [vertical
        ifTrue: [(n - 1 - i) < k ifTrue: ['┃'] ifFalse: ['│']]
        ifFalse: [i < k ifTrue: ['━'] ifFalse: ['─']]].
      at := i = k ifTrue: [a] ifFalse: [((vertical and: [(n - 1 - i) < k]) or: [vertical not and: [i < k]]) ifTrue: [on] ifFalse: [Attr fg: 8]].
      vertical
        ifTrue: [c text: ch x: 0 y: n - 1 - i attr: at]
        ifFalse: [c text: ch x: i y: 0 attr: at]].
    c isDecorating ifTrue: [c decorate: #slider rect: c bounds data: {self fraction. self styleState. vertical ifTrue: [#vertical] ifFalse: [#horizontal]}]
  ]
]

"champ numérique : entier (défaut) ou décimal (decimals: n chiffres après la virgule, valeur exacte
 en Fraction), bornes (min: max:), pas (step:) ; ↑ ↓ d'un pas, PageUp / PageDown de dix, − et + au
 bout du champ (clic) ; seuls les chiffres, le signe et le point passent ; hors des bornes ou mal
 écrit : invalide (rouge, message par error)"
Input subclass: NumberInput [
  | min max step decimals |
  initView [
    super initView.
    step := 1. decimals := 0.
    self filter: [:ch | ch isDigit or: [ch = $- or: [decimals > 0 and: [ch = $.]]]].
    self validator: [:t | self errorFor: t]
  ]
  min [ ^min ]
  max [ ^max ]
  min: a [ min := a ]
  max: b [ max := b ]
  min: a max: b [ min := a. max := b ]
  step [ ^step ]
  step: n [ step := n ]
  decimals [ ^decimals ]
  decimals: n [ decimals := n max: 0 ]
  "le nombre écrit (nil : vide ou mal écrit)"
  value [ ^self parse: self text ]
  value: n [
    self text: (self format: n).
    self moveToEnd.
    lastText := self text.
    self invalidate.
    self emit: #changed with: self value
  ]
  scale [ ^10 raisedTo: decimals ]
  "-12, 3.25 : signe, chiffres, et au plus decimals chiffres après le point"
  parse: t [
    | neg i int frac fd n |
    t isEmpty ifTrue: [^nil].
    neg := t first = $-.
    i := neg ifTrue: [2] ifFalse: [1].
    int := 0. frac := 0. fd := 0. n := 0.
    [i <= t size and: [(t at: i) isDigit]] whileTrue: [int := int * 10 + (t at: i) digitValue. n := n + 1. i := i + 1].
    (i <= t size and: [(t at: i) = $.]) ifTrue: [
      decimals = 0 ifTrue: [^nil].
      i := i + 1.
      [i <= t size and: [(t at: i) isDigit]] whileTrue: [frac := frac * 10 + (t at: i) digitValue. fd := fd + 1. n := n + 1. i := i + 1].
      fd > decimals ifTrue: [^nil]].
    (i <= t size or: [n = 0]) ifTrue: [^nil].
    int := fd = 0 ifTrue: [int] ifFalse: [int + (frac / (10 raisedTo: fd))].
    ^neg ifTrue: [int negated] ifFalse: [int]
  ]
  format: n [
    | s a ip fp |
    decimals = 0 ifTrue: [^n rounded printString].
    a := (n * self scale) rounded.
    s := WriteStream on: String new.
    a < 0 ifTrue: [s nextPut: $-].
    ip := a abs quo: self scale. fp := a abs rem: self scale.
    s print: ip; nextPut: $..
    fp := fp printString.
    decimals - fp size timesRepeat: [s nextPut: $0].
    s nextPutAll: fp.
    ^s contents
  ]
  errorFor: t [
    | v |
    t isEmpty ifTrue: [^nil].
    v := self parse: t.
    v isNil ifTrue: [^'nombre attendu'].
    (min notNil and: [v < min]) ifTrue: [^'au moins ' , (self format: min)].
    (max notNil and: [v > max]) ifTrue: [^'au plus ' , (self format: max)].
    ^nil
  ]
  clamp: v [ | r | r := v. min isNil ifFalse: [r := r max: min]. max isNil ifFalse: [r := r min: max]. ^r ]
  stepBy: k [
    | v |
    self readOnly ifTrue: [^true].
    v := self value ifNil: [min ifNil: [0]].
    self value: (self clamp: v + (k * step)).
    ^true
  ]
  "les deux dernières colonnes portent − et +"
  textColumns [ ^super textColumns - 3 max: 1 ]
  preferredWidth [ ^12 ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    c = Key up ifTrue: [^self stepBy: 1].
    c = Key down ifTrue: [^self stepBy: -1].
    c = Key pageUp ifTrue: [^self stepBy: 10].
    c = Key pageDown ifTrue: [^self stepBy: -10].
    ^super handleKey: ev
  ]
  handleMouse: m [
    (m isPress and: [m isLeft and: [m x >= (bounds width - 2)]]) ifTrue: [^self stepBy: (m x = (bounds width - 1) ifTrue: [1] ifFalse: [-1])].
    m isWheelUp ifTrue: [^self stepBy: 1].
    m isWheelDown ifTrue: [^self stepBy: -1].
    ^super handleMouse: m
  ]
  drawOn: c [
    | a |
    super drawOn: (c sub: (Rect x: 0 y: 0 width: (c width - 3 max: 0) height: c height)).
    a := self style attr.
    c width >= 4 ifTrue: [
      c text: ' ' x: c width - 3 y: 0 attr: a.
      c text: '−+' x: c width - 2 y: 0 attr: a + Attr bold]
  ]
]

"liste d'une surimpression : éléments (libellés par displayString), un choisi ; ne prend jamais le
 focus (son propriétaire le garde et lui transmet ↑ ↓) ; un clic choisit (onPick:)"
View subclass: PopupList [
  | items selection top rows onPick |
  initView [ super initView. items := #(). selection := 0. top := 0. rows := 8 ]
  items [ ^items ]
  items: aCollection [ items := aCollection asArray. selection := items isEmpty ifTrue: [0] ifFalse: [selection min: items size]. top := 0. self invalidate ]
  rows: n [ rows := n ]
  selection [ ^selection ]
  selection: i [ selection := (i max: 0) min: items size. self reveal. self invalidate ]
  selectedItem [ ^selection = 0 ifTrue: [nil] ifFalse: [items at: selection] ]
  onPick: aBlock [ onPick := aBlock ]
  canFocus [ ^false ]
  "↑ ↓ (passe d'un bout à l'autre)"
  moveBy: n [
    items isEmpty ifTrue: [^self].
    self selection: (selection = 0
      ifTrue: [n > 0 ifTrue: [1] ifFalse: [items size]]
      ifFalse: [(selection - 1 + n) \\ items size + 1])
  ]
  pick [ (selection > 0 and: [onPick notNil]) ifTrue: [onPick value: self selectedItem]. ^true ]
  visibleRows [ ^(bounds height max: 1) min: rows ]
  reveal [
    selection = 0 ifTrue: [^self].
    selection <= top ifTrue: [top := selection - 1].
    selection > (top + self visibleRows) ifTrue: [top := selection - self visibleRows]
  ]
  labelOf: e [ ^e displayString ]
  preferredHeight [ ^(items size min: rows) max: 1 ]
  preferredWidth [ ^(items inject: 4 into: [:a :e | a max: (Utf8 columnsOf: (self labelOf: e))]) + 2 ]
  handleMouse: m [
    | i |
    m isWheelUp ifTrue: [top := top - 1 max: 0. self invalidate. ^true].
    m isWheelDown ifTrue: [top := (top + 1) min: (items size - self visibleRows max: 0). self invalidate. ^true].
    i := top + m y + 1.
    (i between: 1 and: items size) ifFalse: [^true].
    (m isPress or: [m isDrag]) ifTrue: [selection := i. self invalidate].
    (m isRelease and: [m isLeft]) ifTrue: [selection := i. self pick].
    ^true
  ]
  drawOn: c [
    | t |
    t := self theme.
    c fill: c bounds attr: t menu.
    1 to: (self visibleRows min: items size - top) do: [:r | | i |
      i := top + r.
      c text: ' ' , (self labelOf: (items at: i)) x: 0 y: r - 1 width: c width attr: (i = selection ifTrue: [t menuSelected] ifFalse: [t menu])].
    c isDecorating ifTrue: [
      c decorate: #menu rect: c bounds data: {
        ((top + 1 to: (top + self visibleRows min: items size)) collect: [:i | {self labelOf: (items at: i). #item. i = selection}]) asArray.
        top > 0.
        top + self visibleRows < items size}]
  ]
]

"liste déroulante modifiable et champ à suggestions : on tape, la liste des propositions (options:
 filtrées, ou source: [:texte | propositions]) s'ouvre sous le champ ; ↑ ↓ y choisissent, Entrée ou
 un clic prend la proposition (#selected), Échap ferme ; ↓ ou un clic sur ▾ ouvre toute la liste.
 restricted: true : seule une option (ou un champ vide) est valide. showsButton: false : champ à
 suggestions, sans ▾ (Input suggestions:)"
Input subclass: ComboBox [
  | options source restricted list maxItems button |
  ComboBox class >> options: anArray [ ^self new options: anArray; yourself ]
  initView [ super initView. restricted := false. maxItems := 50. button := true ]
  options [ ^options ifNil: [#()] ]
  options: anArray [ options := anArray asArray ]
  "propositions pour un texte : bloc [:texte | collection] (à la place du filtre des options)"
  source: aBlock [ source := aBlock ]
  restricted [ ^restricted ]
  restricted: aBoolean [
    restricted := aBoolean.
    self validator: (aBoolean ifTrue: [[:t | (t isEmpty or: [self options anySatisfy: [:o | o displayString = t]]) ifTrue: [nil] ifFalse: ['choix hors de la liste']]] ifFalse: [nil])
  ]
  showsButton: aBoolean [ button := aBoolean ]
  maxItems: n [ maxItems := n ]
  list [ ^list ]
  isOpen [ ^list notNil ]
  "propositions : options qui commencent par le texte, puis celles qui le contiennent (sans tenir
   compte de la casse), au plus maxItems"
  matchesFor: t [
    | r low starts contains |
    source isNil ifFalse: [r := ([source value: t] on: Error do: [:e | #()]) asArray. ^r copyFrom: 1 to: (r size min: maxItems)].
    t isEmpty ifTrue: [^self options copyFrom: 1 to: (self options size min: maxItems)].
    low := t asLowercase.
    starts := self options select: [:o | o displayString asLowercase startsWith: low].
    contains := self options select: [:o | (o displayString asLowercase startsWith: low) not and: [o displayString asLowercase includesSubstring: low]].
    r := (starts , contains) asArray.
    ^r copyFrom: 1 to: (r size min: maxItems)
  ]
  openWith: items [
    | w |
    items isEmpty ifTrue: [^self closeList].
    list isNil ifTrue: [
      list := PopupList new.
      list onPick: [:e | self pick: e]].
    list items: items.
    w := self enclosingWindow.
    (w notNil and: [w popup ~~ list]) ifTrue: [w openPopup: list for: self].
    ^true
  ]
  openList [ ^self openWith: (self matchesFor: (button ifTrue: [''] ifFalse: [self text])) ]
  closeList [
    | w l |
    l := list.
    list := nil.
    l isNil ifTrue: [^false].
    w := self enclosingWindow.
    (w notNil and: [w popup == l]) ifTrue: [w closePopup].
    ^true
  ]
  "la fenêtre a fermé la surimpression (appui ailleurs, focus parti)"
  popupClosed [ list := nil ]
  focused: aBoolean [ super focused: aBoolean. aBoolean ifFalse: [self closeList] ]
  pick: e [
    self closeList.
    self text: e displayString.
    self moveToEnd.
    lastText := self text.
    self invalidate.
    self emit: #changed with: lastText.
    self emit: #selected with: e
  ]
  "après une frappe qui change le texte : propositions à jour"
  refresh [ self text isEmpty ifTrue: [self closeList] ifFalse: [self openWith: (self matchesFor: self text)] ]
  textColumns [ ^button ifTrue: [super textColumns - 2 max: 1] ifFalse: [super textColumns] ]
  handleKey: ev [
    | c before r |
    c := Key code: ev.
    self readOnly ifTrue: [^false].
    c = Key down ifTrue: [self isOpen ifTrue: [list moveBy: 1] ifFalse: [self openList]. ^true].
    c = Key up ifTrue: [self isOpen ifTrue: [list moveBy: -1]. ^true].
    (c = Key escape and: [self isOpen]) ifTrue: [self closeList. ^true].
    (c = Key enter and: [self isOpen and: [list selection > 0]]) ifTrue: [^list pick].
    c = Key enter ifTrue: [self closeList].
    before := self text.
    r := super handleKey: ev.
    self text = before ifFalse: [self refresh].
    ^r
  ]
  handleMouse: m [
    (button and: [m isPress and: [m isLeft and: [m x >= (bounds width - 2)]]]) ifTrue: [
      self isOpen ifTrue: [self closeList] ifFalse: [self openList]. ^true].
    ^super handleMouse: m
  ]
  drawOn: c [
    button ifFalse: [^super drawOn: c].
    super drawOn: (c sub: (Rect x: 0 y: 0 width: (c width - 2 max: 0) height: c height)).
    c width >= 3 ifTrue: [c text: ' ▾' x: c width - 2 y: 0 attr: self style attr]
  ]
]

Input extend [
  "champ à suggestions : un ComboBox sans ▾ dont les propositions viennent de aBlock [:texte | …]"
  Input class >> suggestions: aBlock [ ^ComboBox new source: aBlock; showsButton: false; yourself ]
]

"calendrier d'une surimpression : ne prend pas le focus, un clic choisit le jour"
Calendar subclass: PopupCalendar [
  canFocus [ ^false ]
  handleMouse: m [
    | d |
    (m isPress and: [m isLeft]) ifFalse: [^true].
    d := self dayAtX: m x y: m y.
    d isNil ifFalse: [self date: d. self emit: #selected with: d].
    ^true
  ]
]

"champ de date AAAA-MM-JJ : saisie au clavier (chiffres et tirets) ou calendrier (↓, ou clic sur ▾) ;
 dans le calendrier ouvert, ← → ↑ ↓ jours et semaines, PageUp / PageDown mois, Entrée choisit"
Input subclass: DatePicker [
  | calendar |
  DatePicker class >> date: aDate [ ^self new date: aDate; yourself ]
  initView [
    super initView.
    self filter: [:ch | ch isDigit or: [ch = $-]].
    self maxLength: 10.
    self placeholder: 'AAAA-MM-JJ'.
    self validator: [:t | (t isEmpty or: [(self parse: t) notNil]) ifTrue: [nil] ifFalse: ['date attendue (AAAA-MM-JJ)']]
  ]
  "la date écrite (nil : vide ou mal écrite)"
  date [ ^self parse: self text ]
  date: aDate [
    self text: (aDate isNil ifTrue: [''] ifFalse: [self format: aDate]).
    self moveToEnd.
    lastText := self text.
    self invalidate.
    self emit: #changed with: aDate
  ]
  format: d [
    | two |
    two := [:n | n < 10 ifTrue: ['0' , n printString] ifFalse: [n printString]].
    ^d year printString , '-' , (two value: d month) , '-' , (two value: d day)
  ]
  parse: t [
    | y m d parts |
    (t size = 10 and: [(t at: 5) = $- and: [(t at: 8) = $-]]) ifFalse: [^nil].
    parts := {t copyFrom: 1 to: 4. t copyFrom: 6 to: 7. t copyFrom: 9 to: 10}.
    (parts allSatisfy: [:p | p allSatisfy: [:ch | ch isDigit]]) ifFalse: [^nil].
    y := parts first asNumber. m := (parts at: 2) asNumber. d := parts last asNumber.
    (m between: 1 and: 12) ifFalse: [^nil].
    (d between: 1 and: (Date year: y month: m day: 1) daysInMonth) ifFalse: [^nil].
    ^Date year: y month: m day: d
  ]
  calendar [ ^calendar ]
  isOpen [ ^calendar notNil ]
  openCalendar [
    | w |
    calendar isNil ifFalse: [^true].
    calendar := PopupCalendar new.
    calendar date: (self date ifNil: [Date today]).
    calendar focused: true.
    calendar on: #selected do: [:msg | self pick: msg data].
    w := self enclosingWindow.
    w isNil ifFalse: [w openPopup: calendar for: self].
    ^true
  ]
  closeCalendar [
    | w c |
    c := calendar.
    calendar := nil.
    c isNil ifTrue: [^false].
    w := self enclosingWindow.
    (w notNil and: [w popup == c]) ifTrue: [w closePopup].
    ^true
  ]
  popupClosed [ calendar := nil ]
  focused: aBoolean [ super focused: aBoolean. aBoolean ifFalse: [self closeCalendar] ]
  pick: aDate [ self closeCalendar. self date: aDate. self emit: #selected with: aDate ]
  textColumns [ ^super textColumns - 2 max: 1 ]
  preferredWidth [ ^13 ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    self readOnly ifTrue: [^false].
    self isOpen ifTrue: [
      c = Key escape ifTrue: [^self closeCalendar].
      (calendar handleKey: ev) ifTrue: [^true].
      ^true].
    c = Key down ifTrue: [^self openCalendar].
    ^super handleKey: ev
  ]
  handleMouse: m [
    (m isPress and: [m isLeft and: [m x >= (bounds width - 2)]]) ifTrue: [
      self isOpen ifTrue: [self closeCalendar] ifFalse: [self openCalendar]. ^true].
    ^super handleMouse: m
  ]
  drawOn: c [
    super drawOn: (c sub: (Rect x: 0 y: 0 width: (c width - 2 max: 0) height: c height)).
    c width >= 3 ifTrue: [c text: ' ▾' x: c width - 2 y: 0 attr: self style attr]
  ]
]

"palette de 256 couleurs (indices du terminal) : 16 de base, cube 6 × 6 × 6, 24 gris ; une case par
 couleur (deux colonnes), 16 par rangée ; la dernière rangée montre la couleur et son code
 #RRGGBB (ou celui qu'on tape)"
View subclass: ColorPalette [
  | cursor typed onPick |
  initView [ super initView. cursor := 0. typed := nil ]
  canFocus [ ^false ]
  cursor [ ^cursor ]
  cursor: i [ cursor := (i max: 0) min: 255. self invalidate ]
  typed [ ^typed ]
  onPick: aBlock [ onPick := aBlock ]
  preferredWidth [ ^32 ]
  preferredHeight [ ^17 ]
  pick [ onPick isNil ifFalse: [onPick value: cursor]. ^true ]
  "touches transmises par le ColorPicker : flèches, Entrée ; # puis six chiffres hexadécimaux"
  handleKey: ev [
    | c ch |
    c := Key code: ev.
    c = Key left ifTrue: [self cursor: cursor - 1. ^true].
    c = Key right ifTrue: [self cursor: cursor + 1. ^true].
    c = Key up ifTrue: [self cursor: cursor - 16. ^true].
    c = Key down ifTrue: [self cursor: cursor + 16. ^true].
    c = Key backspace ifTrue: [(typed notNil and: [typed notEmpty]) ifTrue: [typed := typed copyFrom: 1 to: typed size - 1. typed isEmpty ifTrue: [typed := nil]. self invalidate]. ^true].
    c = Key enter ifTrue: [
      (typed notNil and: [typed size = 7]) ifTrue: [cursor := ColorPicker nearestIndexOf: (ColorPicker parseHex: typed)].
      typed := nil.
      ^self pick].
    ((Key isPlain: ev) and: [Key isPrintable: c]) ifTrue: [
      ch := Character value: c.
      ch = $# ifTrue: [typed := '#'. self invalidate. ^true].
      (typed notNil and: [typed size < 7 and: [ch isDigit or: ['abcdefABCDEF' includes: ch]]]) ifTrue: [typed := typed , (String with: ch asLowercase). self invalidate. ^true]].
    ^false
  ]
  handleMouse: m [
    | i |
    (m y < 16 and: [m x < 32]) ifFalse: [^true].
    i := m y * 16 + (m x quo: 2).
    (m isPress or: [m isDrag]) ifTrue: [self cursor: i].
    (m isRelease and: [m isLeft]) ifTrue: [self cursor: i. self pick].
    ^true
  ]
  drawOn: c [
    | t |
    t := self theme.
    c fill: c bounds attr: t menu.
    0 to: 255 do: [:i |
      c text: (i = cursor ifTrue: ['[]'] ifFalse: ['██']) x: (i rem: 16) * 2 y: (i quo: 16) attr: (i = cursor ifTrue: [Attr fg: (i < 8 ifTrue: [15] ifFalse: [0]) bg: i] ifFalse: [Attr fg: i])].
    c text: '██' x: 0 y: 16 attr: (Attr fg: cursor).
    c text: ' ' , (typed ifNil: [ColorPicker hexOf: cursor]) , '  ' , cursor printString x: 2 y: 16 width: c width - 2 attr: t menu
  ]
]

"choix d'une couleur (indice 0-255 de la palette du terminal, qui est aussi celle des styles) : la
 case et son code #RRGGBB ; Entrée, Espace, ↓ ou un clic ouvrent la palette, Échap la ferme ;
 hex: '#3366cc' prend la couleur la plus proche"
Widget subclass: ColorPicker [
  | value palette |
  ColorPicker class >> value: i [ ^self new value: i; yourself ]
  "niveaux du cube 6 × 6 × 6 de xterm"
  ColorPicker class >> levels [ ^#(0 95 135 175 215 255) ]
  "16 couleurs de base de xterm (le thème peut les changer : c'est la référence pour le code)"
  ColorPicker class >> baseColors [
    ^#(16r000000 16r800000 16r008000 16r808000 16r000080 16r800080 16r008080 16rC0C0C0
       16r808080 16rFF0000 16r00FF00 16rFFFF00 16r0000FF 16rFF00FF 16r00FFFF 16rFFFFFF)
  ]
  ColorPicker class >> rgbOf: i [
    | k l |
    i < 16 ifTrue: [^self baseColors at: i + 1].
    i >= 232 ifTrue: [k := (i - 232) * 10 + 8. ^(k bitShift: 16) + (k bitShift: 8) + k].
    l := self levels.
    k := i - 16.
    ^((l at: (k quo: 36) + 1) bitShift: 16) + ((l at: ((k quo: 6) rem: 6) + 1) bitShift: 8) + (l at: (k rem: 6) + 1)
  ]
  ColorPicker class >> hexOf: i [
    | s v |
    v := self rgbOf: i.
    s := WriteStream on: String new.
    s nextPut: $#.
    #(16 8 0) do: [:sh | | b h |
      b := (v bitShift: sh negated) bitAnd: 255.
      h := '0123456789abcdef'.
      s nextPut: (h at: (b quo: 16) + 1); nextPut: (h at: (b rem: 16) + 1)].
    ^s contents
  ]
  "#rrggbb -> entier, nil si mal écrit"
  ColorPicker class >> parseHex: aString [
    | v |
    (aString size = 7 and: [aString first = $#]) ifFalse: [^nil].
    v := 0.
    2 to: 7 do: [:i | | d |
      d := '0123456789abcdef' indexOf: (aString at: i) asLowercase.
      d = 0 ifTrue: [^nil].
      v := v * 16 + d - 1].
    ^v
  ]
  "indice du cube ou des gris le plus proche (les 16 de base dépendent du thème : jamais choisis)"
  "indice proche sans parcourir les 240 couleurs (images) : niveau le plus proche de chaque
   composante dans le cube, ou le gris si la couleur est presque grise"
  ColorPicker class >> quickIndexOf: rgb [
    | r g b near m |
    r := (rgb bitShift: -16) bitAnd: 255. g := (rgb bitShift: -8) bitAnd: 255. b := rgb bitAnd: 255.
    ((r max: (g max: b)) - (r min: (g min: b))) < 12 ifTrue: [
      m := r + g + b quo: 3.
      m < 4 ifTrue: [^16]. m > 246 ifTrue: [^231].
      ^232 + (((m - 8 max: 0) + 5 quo: 10) min: 23)].
    near := [:v | v < 48 ifTrue: [0] ifFalse: [((v - 35) quo: 40) min: 5]].
    ^16 + (36 * (near value: r)) + (6 * (near value: g)) + (near value: b)
  ]
  ColorPicker class >> nearestIndexOf: rgb [
    | best bestD |
    rgb isNil ifTrue: [^nil].
    best := 16. bestD := nil.
    16 to: 255 do: [:i | | c d |
      c := self rgbOf: i.
      d := 0.
      #(16 8 0) do: [:sh | | e | e := ((rgb bitShift: sh negated) bitAnd: 255) - ((c bitShift: sh negated) bitAnd: 255). d := d + (e * e)].
      (bestD isNil or: [d < bestD]) ifTrue: [best := i. bestD := d]].
    ^best
  ]
  initView [ super initView. value := 0 ]
  value [ ^value ]
  value: i [
    | v |
    v := (i max: 0) min: 255.
    v = value ifTrue: [^self].
    value := v.
    self invalidate.
    self emit: #changed with: v
  ]
  hex [ ^self class hexOf: value ]
  hex: aString [ | i | i := self class nearestIndexOf: (self class parseHex: aString). i isNil ifFalse: [self value: i] ]
  palette [ ^palette ]
  isOpen [ ^palette notNil ]
  openPalette [
    | w |
    palette isNil ifFalse: [^true].
    palette := ColorPalette new.
    palette cursor: value.
    palette onPick: [:i | self closePalette. self value: i].
    w := self enclosingWindow.
    w isNil ifFalse: [w openPopup: palette for: self].
    ^true
  ]
  closePalette [
    | w p |
    p := palette.
    palette := nil.
    p isNil ifTrue: [^false].
    w := self enclosingWindow.
    (w notNil and: [w popup == p]) ifTrue: [w closePopup].
    ^true
  ]
  popupClosed [ palette := nil ]
  focused: aBoolean [ super focused: aBoolean. aBoolean ifFalse: [self closePalette] ]
  preferredWidth [ ^14 ]
  preferredHeight [ ^1 ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    self disabled ifTrue: [^false].
    self isOpen ifTrue: [
      c = Key escape ifTrue: [^self closePalette].
      ^palette handleKey: ev].
    (c = Key enter or: [c = 32 or: [c = Key down]]) ifTrue: [^self openPalette].
    ^false
  ]
  handleMouse: m [
    (self isClick: m) ifTrue: [self isOpen ifTrue: [self closePalette] ifFalse: [self openPalette]].
    ^true
  ]
  drawOn: c [
    | a |
    a := self style attr.
    c fill: c bounds attr: a.
    c text: '██' x: 0 y: 0 attr: (Attr fg: value).
    c text: ' ' , self hex x: 2 y: 0 width: (c width - 4 max: 0) attr: a.
    c width >= 4 ifTrue: [c text: ' ▾' x: c width - 2 y: 0 attr: a]
  ]
]

"requires: Array Attr Calendar Character Date Error Input Key Rect String Theme Utf8 View Widget WriteStream"
