"Mises en page de fenêtre (épique #504, étapes 13 et 14) : disposition qui suit la largeur
 (Adaptive), formulaire étiquette + champ hors des dialogues (FormLayout, dont FormDialog se sert),
 panneaux ancrés sur les bords d'une vue centrale (DockView, panneau DockPanel)."

View extend [
  "sous cette largeur (cellules), la vue disparaît d'un Adaptive (nil : toujours là)"
  hideBelow [ ^self propertyAt: #hideBelow ]
  hideBelow: n [ self propertyAt: #hideBelow put: n ]
  "contrainte de la vue quand un Adaptive l'empile (nil : sa hauteur voulue, sinon une part)"
  narrowSize [ ^self propertyAt: #narrowSize ]
  narrowSize: aConstraint [ self propertyAt: #narrowSize put: aConstraint ]
]

"disposition qui suit la largeur : enfants côte à côte (contraintes layoutSize:, en largeur) quand
 la vue a au moins breakpoint colonnes, empilés sinon (contraintes narrowSize:, en hauteur) ; un
 enfant hideBelow: n disparaît sous n colonnes (barre latérale repliée) : ni dessiné, ni focalisable"
Container subclass: Adaptive [
  breakpoint [ ^(self propertyAt: #breakpoint) ifNil: [60] ]
  breakpoint: n [ self propertyAt: #breakpoint put: n. self layout ]
  isWide [ ^bounds width >= self breakpoint ]
  isShown: k [ ^k hideBelow isNil or: [bounds width >= k hideBelow] ]
  children [ ^kids select: [:k | self isShown: k] ]
  layout [
    | shown cons sizes pos |
    kids do: [:k | (self isShown: k) ifFalse: [k bounds: (Rect x: 0 y: 0 width: 0 height: 0)]].
    shown := self children.
    shown isEmpty ifTrue: [^self].
    self isWide
      ifTrue: [
        cons := shown collect: [:k | | c p |
          c := k layoutSize.
          c kind == #auto ifTrue: [p := k preferredWidth. c := p isNil ifTrue: [Constraint fr: 1] ifFalse: [Constraint fixed: p]].
          c].
        sizes := Constraint split: bounds width among: cons gap: gap.
        pos := self positionsOf: sizes in: bounds width.
        shown doWithIndex: [:k :i | k bounds: (Rect x: (pos at: i) y: 0 width: (sizes at: i) height: bounds height)]]
      ifFalse: [
        cons := shown collect: [:k | | p |
          k narrowSize ifNil: [
            p := k preferredHeightForWidth: bounds width.
            p isNil ifTrue: [Constraint fr: 1] ifFalse: [Constraint fixed: p]]].
        sizes := Constraint split: bounds height among: cons gap: gap.
        pos := self positionsOf: sizes in: bounds height.
        shown doWithIndex: [:k :i | k bounds: (Rect x: 0 y: (pos at: i) width: bounds width height: (sizes at: i))]]
  ]
  preferredHeightForWidth: w [
    | shown hs |
    shown := kids select: [:k | k hideBelow isNil or: [w >= k hideBelow]].
    hs := shown collect: [:k | k preferredHeightForWidth: w].
    (hs isEmpty or: [hs anySatisfy: [:h | h isNil]]) ifTrue: [^nil].
    w >= self breakpoint ifTrue: [^hs inject: 0 into: [:a :b | a max: b]].
    ^(hs inject: 0 into: [:a :b | a + b]) + (gap * (hs size - 1))
  ]
]

"formulaire : une rangée par champ, l'étiquette à gauche (largeur de la plus longue, ou
 labelWidth:), le composant à droite ; sous un champ invalide (Input et ses sous-classes : validator),
 son message en rouge ; values : Dictionary nom -> valeur ; isValid : tous les champs valides"
View subclass: FormLayout [
  | fields labelWidth labelAlign rowGap |
  initView [ super initView. fields := OrderedCollection new. labelAlign := #left. rowGap := 0. self on: #changed do: [:m | self refresh] ]
  labelWidth: n [ labelWidth := n. self layout ]
  labelAlign: aSymbol [ labelAlign := aSymbol. fields do: [:f | (f at: 2) align: aSymbol] ]
  rowGap: n [ rowGap := n. self layout ]
  "{nom. étiquette. composant. message}"
  add: aName label: aString field: aWidget [
    | l e |
    l := Label text: aString.
    l align: labelAlign.
    e := Label text: ''.
    e attr: (Theme current styleFor: #error state: #normal) attr.
    fields add: {aName. l. aWidget. e}.
    l parent: self. aWidget parent: self. e parent: self.
    self layout.
    ^aWidget
  ]
  names [ ^fields collect: [:f | f first] ]
  field: aName [ ^(fields detect: [:f | f first = aName] ifNone: [nil]) ifNotNil: [:f | f at: 3] ]
  widgets [ ^fields collect: [:f | f at: 3] ]
  "message d'un composant (nil : valide, ou rien à valider)"
  errorOf: aWidget [ ^((aWidget isKindOf: Input) and: [aWidget text notEmpty or: [aWidget isValid not]]) ifTrue: [aWidget error] ifFalse: [nil] ]
  invalidNames [ ^(fields select: [:f | ((f at: 3) isKindOf: Input) and: [(f at: 3) isValid not]]) collect: [:f | f first] ]
  isValid [ ^self invalidNames isEmpty ]
  valueOf: aWidget [
    (aWidget isKindOf: NumberInput) ifTrue: [^aWidget value].
    (aWidget isKindOf: DatePicker) ifTrue: [^aWidget date].
    (aWidget isKindOf: Input) ifTrue: [^aWidget text].
    (aWidget isKindOf: Checkbox) ifTrue: [^aWidget value].
    (aWidget isKindOf: RadioSet) ifTrue: [^aWidget selectedOption].
    (aWidget respondsTo: #value) ifTrue: [^aWidget value].
    ^nil
  ]
  values [ | d | d := Dictionary new. fields do: [:f | d at: f first put: (self valueOf: (f at: 3))]. ^d ]
  children [
    | r |
    r := OrderedCollection new.
    fields do: [:f | r add: (f at: 2); add: (f at: 3). (self errorOf: (f at: 3)) isNil ifFalse: [r add: (f at: 4)]].
    ^r
  ]
  shownLabelWidth [ ^labelWidth ifNil: [fields inject: 0 into: [:a :f | a max: (Utf8 columnsOf: (f at: 2) text)]] ]
  heightOf: aWidget width: w [ ^((aWidget preferredHeightForWidth: w) ifNil: [1]) max: 1 ]
  layout [
    | lw fw y |
    lw := self shownLabelWidth min: (bounds width - 4 max: 0).
    fw := bounds width - lw - 1 max: 1.
    y := 0.
    fields do: [:f | | h m |
      h := self heightOf: (f at: 3) width: fw.
      (f at: 2) bounds: (Rect x: 0 y: y width: lw height: 1).
      (f at: 3) bounds: (Rect x: lw + 1 y: y width: fw height: h).
      y := y + h.
      m := self errorOf: (f at: 3).
      m isNil
        ifTrue: [(f at: 4) bounds: (Rect x: 0 y: 0 width: 0 height: 0)]
        ifFalse: [(f at: 4) text: m. (f at: 4) bounds: (Rect x: lw + 1 y: y width: fw height: 1). y := y + 1].
      y := y + rowGap]
  ]
  "un composant a changé : messages et rangées à jour"
  refresh [ self layout. self invalidate ]
  preferredHeight [ ^self preferredHeightForWidth: bounds width ]
  preferredHeightForWidth: w [
    | fw |
    fw := w - self shownLabelWidth - 1 max: 1.
    ^(fields inject: 0 into: [:a :f | a + (self heightOf: (f at: 3) width: fw) + ((self errorOf: (f at: 3)) isNil ifTrue: [0] ifFalse: [1])])
      + (rowGap * (fields size - 1 max: 0))
  ]
  drawOn: c [
    c fill: c bounds attr: self theme normal.
    self children do: [:k | k drawOn: (c sub: k bounds)]
  ]
]

"un panneau ancré : vue, titre, bord (#left #right #top #bottom), taille (colonnes ou rangées),
 replié ou non"
Object subclass: DockPanel [
  | view title edge size collapsed |
  DockPanel class >> view: aView title: aString edge: aSymbol size: n [ ^self new setView: aView title: aString edge: aSymbol size: n ]
  setView: aView title: aString edge: aSymbol size: n [ view := aView. title := aString. edge := aSymbol. size := n. collapsed := false ]
  view [ ^view ]
  title [ ^title ]
  edge [ ^edge ]
  edge: aSymbol [ edge := aSymbol ]
  size [ ^size ]
  size: n [ size := n max: 3 ]
  isCollapsed [ ^collapsed ]
  collapsed: aBoolean [ collapsed := aBoolean ]
  isVertical [ ^edge == #left or: [edge == #right] ]
  "place prise sur le bord : replié, une colonne ou une rangée ; sinon la taille plus le séparateur"
  extent [ ^collapsed ifTrue: [1] ifFalse: [size + 1] ]
]

"panneaux ancrés autour d'une vue centrale : en haut et en bas sur toute la largeur, à gauche et à
 droite entre eux ; chaque panneau a un titre (▾ le replie, ⇄ le passe au bord suivant), un
 séparateur qu'on glisse pour le redimensionner ; layoutState / layoutState: gardent la disposition
 (titres, bords, tailles, repliés) pour l'application"
View subclass: DockView [
  | center panels drag |
  initView [ super initView. panels := OrderedCollection new ]
  center [ ^center ]
  center: aView [ center := aView. aView parent: self. self layout ]
  panels [ ^panels ]
  add: aView title: aString edge: aSymbol size: n [
    | p |
    p := DockPanel view: aView title: aString edge: aSymbol size: n.
    panels add: p.
    aView parent: self.
    self layout.
    ^p
  ]
  panelTitled: aString [ ^panels detect: [:p | p title = aString] ifNone: [nil] ]
  collapse: aPanel [ aPanel collapsed: aPanel isCollapsed not. self layout. self invalidate ]
  move: aPanel to: aSymbol [ aPanel edge: aSymbol. self layout. self invalidate ]
  nextEdgeOf: aSymbol [ | es | es := #(#left #right #bottom #top). ^es at: (es indexOf: aSymbol) \\ es size + 1 ]
  children [
    | r |
    r := OrderedCollection new.
    panels do: [:p | p isCollapsed ifFalse: [r add: p view]].
    center isNil ifFalse: [r add: center].
    ^r
  ]
  "rectangles : {panneau. région (titre compris). séparateur} et la région centrale"
  regions [
    | x y w h r |
    x := 0. y := 0. w := bounds width. h := bounds height.
    r := OrderedCollection new.
    #(#top #bottom #left #right) do: [:edge |
      (panels select: [:p | p edge == edge]) do: [:p | | e region sep |
        e := p extent.
        p isVertical
          ifTrue: [e := e min: (w - 1 max: 0)]
          ifFalse: [e := e min: (h - 1 max: 0)].
        edge == #top ifTrue: [region := Rect x: x y: y width: w height: e - 1. sep := Rect x: x y: y + e - 1 width: w height: 1. y := y + e. h := h - e].
        edge == #bottom ifTrue: [region := Rect x: x y: y + h - e + 1 width: w height: e - 1. sep := Rect x: x y: y + h - e width: w height: 1. h := h - e].
        edge == #left ifTrue: [region := Rect x: x y: y width: e - 1 height: h. sep := Rect x: x + e - 1 y: y width: 1 height: h. x := x + e. w := w - e].
        edge == #right ifTrue: [region := Rect x: x + w - e + 1 y: y width: e - 1 height: h. sep := Rect x: x + w - e y: y width: 1 height: h. w := w - e].
        p isCollapsed ifTrue: [region := sep. sep := nil].
        r add: {p. region. sep}]].
    ^{r. Rect x: x y: y width: (w max: 0) height: (h max: 0)}
  ]
  layout [
    | rs |
    rs := self regions.
    (rs at: 1) do: [:e | | p reg |
      p := e first. reg := e at: 2.
      p isCollapsed
        ifTrue: [p view bounds: (Rect x: 0 y: 0 width: 0 height: 0)]
        ifFalse: [p view bounds: (Rect x: reg x y: reg y + 1 width: reg width height: (reg height - 1 max: 0))]].
    center isNil ifFalse: [center bounds: (rs at: 2)]
  ]
  "--- souris : titre (▾ ⇄), séparateurs glissés"
  handleMouse: m [
    | rs |
    (drag notNil and: [m isDrag]) ifTrue: [^self dragTo: m].
    m isRelease ifTrue: [drag := nil].
    m isPress ifFalse: [^true].
    rs := self regions.
    (rs at: 1) do: [:e | | p reg sep |
      p := e first. reg := e at: 2. sep := e at: 3.
      (sep notNil and: [sep containsX: m x y: m y]) ifTrue: [drag := p. ^true].
      (reg containsX: m x y: m y) ifTrue: [
        p isCollapsed ifTrue: [self collapse: p. ^true].
        m y = reg y ifTrue: [
          m x = (reg right - 1) ifTrue: [self move: p to: (self nextEdgeOf: p edge). ^true].
          m x = (reg right - 3) ifTrue: [self collapse: p. ^true]]]].
    ^true
  ]
  dragTo: m [
    | p |
    p := drag.
    p edge == #left ifTrue: [p size: m x - (self offsetOf: p)].
    p edge == #right ifTrue: [p size: (self offsetOf: p) - m x - 1].
    p edge == #top ifTrue: [p size: m y - (self offsetOf: p)].
    p edge == #bottom ifTrue: [p size: (self offsetOf: p) - m y - 1].
    self layout.
    self invalidate.
    ^true
  ]
  "bord intérieur de la région du panneau (gauche/haut : début ; droite/bas : fin)"
  offsetOf: aPanel [
    | e r |
    e := (self regions at: 1) detect: [:x | x first == aPanel].
    r := e at: 2.
    (aPanel edge == #left or: [aPanel edge == #top]) ifTrue: [^aPanel edge == #left ifTrue: [r x] ifFalse: [r y]].
    ^aPanel edge == #right ifTrue: [r right] ifFalse: [r bottom]
  ]
  "--- disposition gardée"
  layoutState [ ^(panels collect: [:p | {p title. p edge. p size. p isCollapsed}]) asArray ]
  layoutState: anArray [
    anArray do: [:s | | p |
      p := self panelTitled: s first.
      (p notNil and: [(#(#left #right #top #bottom) includes: (s at: 2)) and: [(s at: 3) isInteger]]) ifTrue: [
        p edge: (s at: 2). p size: (s at: 3). p collapsed: (s at: 4) == true]].
    self layout
  ]
  "--- dessin"
  drawOn: c [
    | t rs |
    t := self theme.
    c fill: c bounds attr: t normal.
    rs := self regions.
    (rs at: 1) do: [:e | | p reg sep |
      p := e first. reg := e at: 2. sep := e at: 3.
      p isCollapsed
        ifTrue: [
          c fill: reg attr: t status.
          c text: (p isVertical ifTrue: ['▸'] ifFalse: ['▾']) x: reg x y: reg y attr: t status]
        ifFalse: [
          c fill: (Rect x: reg x y: reg y width: reg width height: 1) attr: t status.
          c text: ' ' , p title x: reg x y: reg y width: (reg width - 4 max: 0) attr: t status + Attr bold.
          reg width >= 4 ifTrue: [c text: '▾ ⇄' x: reg right - 3 y: reg y attr: t status].
          p view drawOn: (c sub: p view bounds).
          p isVertical
            ifTrue: [0 to: sep height - 1 do: [:i | c text: '│' x: sep x y: sep y + i attr: t border]]
            ifFalse: [c fill: sep code: 9472 attr: t border]]].
    center isNil ifFalse: [center drawOn: (c sub: center bounds)]
  ]
]

"requires: Array Attr Checkbox Constraint Container DatePicker Dictionary Input Label NumberInput Object
  OrderedCollection RadioSet Rect Theme Utf8 View"
