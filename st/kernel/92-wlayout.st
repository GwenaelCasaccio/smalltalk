"Mise en page et styles (plan des applications, étape 5).
 - Constraint (à la ratatui) : taille d'un enfant le long d'un conteneur : fixed: n, percent: p,
   fr: f (part du reste), avec min: / max: ; résolue par Constraint class>>split:among:gap:.
 - Conteneurs : Vertical, Horizontal (enfants empilés avec un écart), Grid (colonnes et rangées
   à contraintes), Stack (couches superposées), ScrollView (un enfant plus grand que la vue,
   défilement vertical et horizontal), Block (cadre, titre, marges autour d'un enfant).
 - Alignement (épique #504, étape 1) : align: sur l'axe secondaire (#stretch par défaut, #start
   #center #end : l'enfant prend sa taille préférée), justify: sur l'axe principal quand les enfants
   ne remplissent pas tout (#start par défaut, #center #end #spaceBetween #spaceAround) ; un enfant
   peut avoir son propre alignement (alignSelf:). Grid : align: dans la largeur de la case,
   verticalAlign: dans sa hauteur.
 - Hauteur selon la largeur (preferredHeightForWidth:) : une vue dont la hauteur dépend de sa
   largeur (Flow, texte coupé) la donne ; Vertical, Block et ScrollView la demandent.
 - Styles en objets : Style (couleurs, gras, italique, souligné, inverse, atténué, cadre, marges) ;
   le thème donne le style d'un genre de composant dans un état (#normal #focus #disabled #hover
   #selected), un état non défini retombe sur #normal."

Object subclass: Constraint [
  | kind value min max |
  Constraint class >> kind: k value: v [ ^self new setKind: k value: v ]
  Constraint class >> fixed: n [ ^self kind: #fixed value: n ]
  Constraint class >> percent: p [ ^self kind: #percent value: p ]
  Constraint class >> fr: f [ ^self kind: #fr value: f ]
  "taille préférée de la vue (preferredSize: …), sinon une part du reste"
  Constraint class >> auto [ ^self kind: #auto value: 1 ]
  setKind: k value: v [ kind := k. value := v ]
  kind [ ^kind ]
  value [ ^value ]
  min: n [ min := n ]
  max: n [ max := n ]
  minimum [ ^min ifNil: [0] ]
  maximum [ ^max ]
  clamp: n [ | r | r := n max: self minimum. max isNil ifFalse: [r := r min: max]. ^r ]
  isFlexible [ ^kind == #fr ]
  printOn: aStream [ aStream nextPutAll: kind; space; print: value ]
  "tailles (entiers) de contraintes le long de total cellules, gap entre deux : fixes et
   pourcentages d'abord (bornés), puis le reste partagé selon les parts (fr), bornées à leur tour
   (ce qu'une borne retire ou ajoute est repris par les parts suivantes) ; la somme ne dépasse pas
   total"
  Constraint class >> split: total among: constraints gap: gap [
    | n sizes avail free frs rest weight |
    n := constraints size.
    n = 0 ifTrue: [^#()].
    avail := (total - (gap * (n - 1))) max: 0.
    sizes := Array new: n withAll: 0.
    free := avail.
    constraints doWithIndex: [:c :i |
      c kind == #fixed ifTrue: [sizes at: i put: (c clamp: c value)].
      c kind == #percent ifTrue: [sizes at: i put: (c clamp: avail * c value // 100)].
      c isFlexible ifFalse: [free := free - (sizes at: i)]].
    frs := (1 to: n) select: [:i | (constraints at: i) isFlexible].
    "parts : un tour par borne atteinte"
    [rest := free max: 0.
     weight := frs inject: 0 into: [:a :i | a + (constraints at: i) value].
     frs isEmpty or: [weight = 0]] whileFalse: [| clamped |
      clamped := frs detect: [:i | | c share | c := constraints at: i. share := rest * c value // weight. (c clamp: share) ~= share] ifNone: [nil].
      clamped isNil
        ifTrue: [| used last |
          used := 0. last := frs last.
          frs do: [:i | | s |
            s := i = last ifTrue: [rest - used] ifFalse: [rest * (constraints at: i) value // weight].
            sizes at: i put: s. used := used + s].
          frs := #()]
        ifFalse: [| c s |
          c := constraints at: clamped.
          s := c clamp: rest * c value // weight.
          sizes at: clamped put: s.
          free := free - s.
          frs := frs reject: [:i | i = clamped]]].
    "trop grand : les dernières tailles cèdent"
    [(sizes inject: 0 into: [:a :b | a + b]) > avail] whileTrue: [| k over |
      over := (sizes inject: 0 into: [:a :b | a + b]) - avail.
      k := n. [k > 1 and: [(sizes at: k) = 0]] whileTrue: [k := k - 1].
      sizes at: k put: ((sizes at: k) - over max: 0)].
    ^sizes
  ]
]

"marges : haut, droite, bas, gauche"
Object subclass: Insets [
  | top right bottom left |
  Insets class >> all: n [ ^self top: n right: n bottom: n left: n ]
  Insets class >> vertical: v horizontal: h [ ^self top: v right: h bottom: v left: h ]
  Insets class >> top: t right: r bottom: b left: l [ ^self new setTop: t right: r bottom: b left: l ]
  Insets class >> none [ ^self all: 0 ]
  setTop: t right: r bottom: b left: l [ top := t. right := r. bottom := b. left := l ]
  top [ ^top ]
  right [ ^right ]
  bottom [ ^bottom ]
  left [ ^left ]
  horizontal [ ^left + right ]
  vertical [ ^top + bottom ]
  "rectangle intérieur d'un rectangle"
  inside: r [ ^Rect x: r x + left y: r y + top width: r width - left - right height: r height - top - bottom ]
]

"Style d'un composant : couleurs (0-255, nil = celle du terminal), styles de texte, cadre
 (#none #single #double #rounded #heavy), marges"
Object subclass: Style [
  | fg bg bold dim italic underline inverse border padding |
  Style class >> new [ ^self basicNew setUp ]
  Style class >> fg: f [ ^self new fg: f; yourself ]
  Style class >> fg: f bg: b [ ^self new fg: f; bg: b; yourself ]
  setUp [ bold := false. dim := false. italic := false. underline := false. inverse := false. border := #none ]
  fg [ ^fg ]
  fg: n [ fg := n ]
  bg [ ^bg ]
  bg: n [ bg := n ]
  bold [ ^bold ]
  bold: b [ bold := b ]
  dim [ ^dim ]
  dim: b [ dim := b ]
  italic: b [ italic := b ]
  underline: b [ underline := b ]
  inverse [ ^inverse ]
  inverse: b [ inverse := b ]
  border [ ^border ]
  border: aSymbol [ border := aSymbol ]
  padding [ ^padding ifNil: [Insets none] ]
  padding: anInsets [ padding := anInsets ]
  "attribut de l'écran (Attr)"
  attr [
    | a |
    a := (fg isNil and: [bg isNil]) ifTrue: [Attr plain] ifFalse: [
      fg isNil ifTrue: [Attr fg: 7 bg: bg] ifFalse: [bg isNil ifTrue: [Attr fg: fg] ifFalse: [Attr fg: fg bg: bg]]].
    bold ifTrue: [a := a + Attr bold].
    dim ifTrue: [a := a + Attr dim].
    italic ifTrue: [a := a + Attr italic].
    underline ifTrue: [a := a + Attr underline].
    inverse ifTrue: [a := a + Attr inverse].
    ^a
  ]
  "copie avec les réglages de aStyle par-dessus (couleurs et cadre seulement s'ils y sont donnés)"
  over: aStyle [
    | s |
    s := self copy.
    aStyle isNil ifTrue: [^s].
    aStyle fg isNil ifFalse: [s fg: aStyle fg].
    aStyle bg isNil ifFalse: [s bg: aStyle bg].
    aStyle bold ifTrue: [s bold: true].
    aStyle dim ifTrue: [s dim: true].
    aStyle inverse ifTrue: [s inverse: true].
    aStyle border == #none ifFalse: [s border: aStyle border].
    ^s
  ]
]

Theme extend [
  "styles par (genre, état) : Dictionary genre -> Dictionary état -> Style"
  styles [
    | d |
    d := Theme stylesOf: self.
    d isNil ifTrue: [d := self defaultStyles. Theme styles: d of: self].
    ^d
  ]
  defaultStyles [
    | d put |
    d := Dictionary new.
    put := [:kind :state :style | (d at: kind ifAbsent: [d at: kind put: Dictionary new]) at: state put: style].
    put value: #view value: #normal value: Style new.
    put value: #view value: #disabled value: (Style new dim: true; yourself).
    put value: #view value: #focus value: Style new.
    put value: #block value: #normal value: ((Style fg: 8) border: #rounded; yourself).
    put value: #block value: #focus value: ((Style fg: 14) border: #rounded; bold: true; yourself).
    put value: #button value: #normal value: ((Style fg: 0 bg: 7) yourself).
    put value: #button value: #focus value: ((Style fg: 15 bg: 4) bold: true; yourself).
    put value: #button value: #hover value: ((Style fg: 0 bg: 15) yourself).
    put value: #button value: #disabled value: ((Style fg: 8 bg: 7) yourself).
    put value: #input value: #normal value: ((Style fg: 15 bg: 236) yourself).
    put value: #input value: #focus value: ((Style fg: 15 bg: 238) yourself).
    put value: #accent value: #normal value: (Style fg: 11).
    put value: #success value: #normal value: (Style fg: 10).
    put value: #warning value: #normal value: (Style fg: 11).
    put value: #error value: #normal value: ((Style fg: 9) bold: true; yourself).
    put value: #muted value: #normal value: (Style fg: 8).
    put value: #selected value: #normal value: (Style new inverse: true; yourself).
    put value: #selected value: #focus value: ((Style fg: 15 bg: 4) bold: true; yourself).
    ^d
  ]
  "style d'un genre dans un état (repli : #normal du genre, puis #view)"
  styleFor: kind state: state [
    | k |
    k := self styles at: kind ifAbsent: [self styles at: #view].
    ^k at: state ifAbsent: [k at: #normal ifAbsent: [(self styles at: #view) at: #normal]]
  ]
  style: kind state: state put: aStyle [
    (self styles at: kind ifAbsent: [self styles at: kind put: Dictionary new]) at: state put: aStyle.
    ^aStyle
  ]
]

Theme class extend [
  "styles par thème (le thème est créé sans eux par setDefault : table à part)"
  stylesOf: aTheme [ ^(self styleTable) at: aTheme ifAbsent: [nil] ]
  styles: d of: aTheme [ self styleTable at: aTheme put: d ]
  "(variable de classe, pas une globale de Smalltalk : une application dans un vat n'écrit pas les
   globales du système)"
  styleTable [ StyleTable isNil ifTrue: [StyleTable := IdentityDictionary new]. ^StyleTable ]
]

View extend [
  "genre de style du composant (#view par défaut) et état courant"
  styleKind [ ^#view ]
  styleState [ ^focused == true ifTrue: [#focus] ifFalse: [#normal] ]
  style [ ^self theme styleFor: self styleKind state: self styleState ]
  "taille voulue (nil = pas de préférence) : sert aux contraintes #auto"
  preferredWidth [ ^nil ]
  preferredHeight [ ^nil ]
  "contrainte de la vue dans son conteneur (layoutSize: ; #auto par défaut)"
  layoutSize [ ^(self propertyAt: #layoutSize) ifNil: [Constraint auto] ]
  layoutSize: aConstraint [ self propertyAt: #layoutSize put: aConstraint ]
  "hauteur voulue pour une largeur donnée (par défaut : preferredHeight, qui n'en dépend pas)"
  preferredHeightForWidth: w [ ^self preferredHeight ]
  "alignement propre de la vue dans son conteneur (nil : celui du conteneur)"
  alignSelf [ ^self propertyAt: #alignSelf ]
  alignSelf: aSymbol [ self propertyAt: #alignSelf put: aSymbol ]
]

"Conteneur : des enfants placés par layout ; ajouter / retirer"
View subclass: Container [
  | kids gap |
  initView [ super initView. kids := OrderedCollection new. gap := 0 ]
  children [ ^kids ]
  gap [ ^gap ]
  gap: n [ gap := n. self layout ]
  "(propriétés de la vue : ni variable de plus, ni table pour les conteneurs qui n'en ont pas)"
  align [ ^(self propertyAt: #align) ifNil: [#stretch] ]
  "axe secondaire : #stretch (défaut : toute la place), #start #center #end (taille préférée)"
  align: aSymbol [ self propertyAt: #align put: aSymbol. self layout ]
  justify [ ^(self propertyAt: #justify) ifNil: [#start] ]
  "axe principal, quand les enfants laissent de la place : #start (défaut) #center #end
   #spaceBetween #spaceAround"
  justify: aSymbol [ self propertyAt: #justify put: aSymbol. self layout ]
  "{position. taille} d'un enfant sur l'axe secondaire : avail cellules, taille préférée donnée par
   prefBlock (demandée seulement si l'enfant ne s'étire pas ; nil : il s'étire)"
  cross: k avail: avail pref: prefBlock [ ^self cross: k align: (k alignSelf ifNil: [self align]) avail: avail pref: prefBlock ]
  cross: k align: a avail: avail pref: prefBlock [
    | p s |
    (a == #stretch or: [a isNil]) ifTrue: [^{0. avail}].
    p := prefBlock value.
    p isNil ifTrue: [^{0. avail}].
    s := (p min: avail) max: 0.
    a == #center ifTrue: [^{(avail - s) quo: 2. s}].
    a == #end ifTrue: [^{avail - s. s}].
    ^{0. s}
  ]
  "positions sur l'axe principal des tailles sizes (écart gap) dans total cellules, selon justify ;
   le reste d'une division va aux premiers écarts (le dernier enfant finit au bord)"
  positionsOf: sizes in: total [
    | n used free lead between rem pos p justify |
    n := sizes size.
    justify := self justify.
    used := (sizes inject: 0 into: [:a :b | a + b]) + (gap * (n - 1 max: 0)).
    free := total - used max: 0.
    lead := 0. between := 0. rem := 0.
    justify == #center ifTrue: [lead := free quo: 2].
    justify == #end ifTrue: [lead := free].
    (justify == #spaceBetween and: [n > 1]) ifTrue: [between := free quo: n - 1. rem := free rem: n - 1].
    justify == #spaceAround ifTrue: [between := free quo: n. lead := between quo: 2].
    pos := Array new: n.
    p := lead.
    1 to: n do: [:i |
      pos at: i put: p.
      p := p + (sizes at: i) + gap + between + (i <= rem ifTrue: [1] ifFalse: [0])].
    ^pos
  ]
  add: aView [ kids add: aView. aView parent: self. self layout. ^aView ]
  add: aView size: aConstraint [ aView layoutSize: aConstraint. ^self add: aView ]
  remove: aView [ kids remove: aView ifAbsent: [nil]. aView parent: nil. self layout. ^aView ]
  removeAll [ kids do: [:k | k parent: nil]. kids := OrderedCollection new. self layout ]
  drawOn: c [ c fill: c bounds attr: self style attr. self drawChildrenOn: c ]
  "contraintes effectives : #auto devient la taille préférée (fixe) ou une part"
  constraintsAlong: axis [
    ^kids collect: [:k | | c p |
      c := k layoutSize.
      c kind == #auto
        ifTrue: [
          p := axis == #vertical ifTrue: [k preferredHeightForWidth: bounds width] ifFalse: [k preferredWidth].
          p isNil ifTrue: [Constraint fr: 1] ifFalse: [Constraint fixed: p]]
        ifFalse: [c]]
  ]
]

"enfants empilés de haut en bas"
Container subclass: Vertical [
  layout [
    | sizes pos |
    kids isEmpty ifTrue: [^self].
    sizes := Constraint split: bounds height among: (self constraintsAlong: #vertical) gap: gap.
    pos := self positionsOf: sizes in: bounds height.
    kids doWithIndex: [:k :i | | x |
      x := self cross: k avail: bounds width pref: [k preferredWidth].
      k bounds: (Rect x: x first y: (pos at: i) width: x last height: (sizes at: i))]
  ]
  preferredHeight [ ^self preferredHeightForWidth: bounds width ]
  preferredHeightForWidth: w [
    | ps |
    ps := kids collect: [:k | k layoutSize kind == #fixed ifTrue: [k layoutSize value] ifFalse: [k preferredHeightForWidth: w]].
    (ps anySatisfy: [:p | p isNil]) ifTrue: [^nil].
    ^(ps inject: 0 into: [:a :b | a + b]) + (gap * (kids size - 1 max: 0))
  ]
]

"enfants côte à côte de gauche à droite"
Container subclass: Horizontal [
  layout [
    | sizes x |
    kids isEmpty ifTrue: [^self].
    sizes := Constraint split: bounds width among: (self constraintsAlong: #horizontal) gap: gap.
    x := self positionsOf: sizes in: bounds width.
    kids doWithIndex: [:k :i | | y |
      y := self cross: k avail: bounds height pref: [k preferredHeightForWidth: (sizes at: i)].
      k bounds: (Rect x: (x at: i) y: y first width: (sizes at: i) height: y last)]
  ]
  preferredHeight [
    | ps |
    ps := kids collect: [:k | k preferredHeight].
    (ps anySatisfy: [:p | p isNil]) ifTrue: [^nil].
    ^ps inject: 0 into: [:a :b | a max: b]
  ]
]

"grille : contraintes des colonnes et des rangées ; les enfants remplissent les cases dans l'ordre
 (de gauche à droite puis de haut en bas), un enfant peut couvrir plusieurs cases (span:)"
Container subclass: Grid [
  | columns rows |
  columns: constraints [ columns := constraints asArray. self layout ]
  "alignement dans la hauteur de la case : #stretch (défaut) #start #center #end"
  verticalAlign [ ^(self propertyAt: #verticalAlign) ifNil: [#stretch] ]
  verticalAlign: aSymbol [ self propertyAt: #verticalAlign put: aSymbol. self layout ]
  "enfant dans sa case (x, y, w, h) : align: (ou alignSelf:) en largeur, verticalAlign: en hauteur"
  place: k x: x y: y width: w height: h [
    | cx cy |
    cx := self cross: k avail: w pref: [k preferredWidth].
    cy := self cross: k align: self verticalAlign avail: h pref: [k preferredHeightForWidth: cx last].
    k bounds: (Rect x: x + cx first y: y + cy first width: cx last height: cy last)
  ]
  rows: constraints [ rows := constraints asArray. self layout ]
  columnCount [ ^columns isNil ifTrue: [1] ifFalse: [columns size] ]
  layout [
    | cw rh rowCons col row xs ys |
    kids isEmpty ifTrue: [^self].
    cw := Constraint split: bounds width among: (columns ifNil: [Array with: (Constraint fr: 1)]) gap: gap.
    rowCons := rows ifNil: [Array new: (kids size + self columnCount - 1) // self columnCount withAll: (Constraint fr: 1)].
    rh := Constraint split: bounds height among: rowCons gap: 0.
    xs := Array new: cw size. ys := Array new: rh size.
    xs at: 1 put: 0. 2 to: cw size do: [:i | xs at: i put: (xs at: i - 1) + (cw at: i - 1) + gap].
    ys at: 1 put: 0. 2 to: rh size do: [:i | ys at: i put: (ys at: i - 1) + (rh at: i - 1)].
    col := 1. row := 1.
    kids do: [:k | | span w |
      span := ((k propertyAt: #span) ifNil: [1]) min: cw size - col + 1.
      row <= rh size
        ifTrue: [
          w := (col to: col + span - 1) inject: 0 into: [:a :i | a + (cw at: i)].
          w := w + (gap * (span - 1)).
          self place: k x: (xs at: col) y: (ys at: row) width: w height: (rh at: row)]
        ifFalse: [k bounds: (Rect x: 0 y: 0 width: 0 height: 0)].
      col := col + span.
      col > cw size ifTrue: [col := 1. row := row + 1]]
  ]
]

View extend [
  "nombre de cases couvertes dans une grille"
  span: n [ self propertyAt: #span put: n ]
]

"enfants côte à côte qui passent à la ligne quand la largeur manque (étiquettes, puces, vignettes ;
 épique #504, étape 2) : largeur d'un enfant = sa contrainte fixe ou sa largeur préférée (sans
 elle : toute la ligne, bornée à la largeur) ; hauteur d'une ligne = la plus grande hauteur voulue de
 ses enfants (1 sans préférence) ; gap: entre deux enfants, rowGap: entre deux lignes ; justify:
 place chaque ligne, align: chaque enfant dans la hauteur de sa ligne"
Container subclass: Flow [
  rowGap [ ^(self propertyAt: #rowGap) ifNil: [0] ]
  rowGap: n [ self propertyAt: #rowGap put: n. self layout ]
  widthOf: k in: w [
    | c p |
    c := k layoutSize.
    c kind == #fixed ifTrue: [^(c clamp: c value) min: w].
    p := k preferredWidth.
    ^p isNil ifTrue: [w] ifFalse: [p min: w]
  ]
  "lignes pour une largeur w : tableaux {indices. largeurs}"
  rowsFor: w [
    | rows idx ws used |
    rows := OrderedCollection new.
    idx := OrderedCollection new. ws := OrderedCollection new. used := 0.
    kids doWithIndex: [:k :i | | kw need |
      kw := self widthOf: k in: w.
      need := idx isEmpty ifTrue: [kw] ifFalse: [used + gap + kw].
      (idx notEmpty and: [need > w]) ifTrue: [
        rows add: {idx asArray. ws asArray}.
        idx := OrderedCollection new. ws := OrderedCollection new. need := kw].
      idx add: i. ws add: kw. used := need].
    idx isEmpty ifFalse: [rows add: {idx asArray. ws asArray}].
    ^rows
  ]
  heightOfRow: row [
    | h |
    h := 0.
    row first with: row last do: [:i :kw | | c p |
      c := (kids at: i) layoutSize.
      p := c kind == #fixed ifTrue: [nil] ifFalse: [(kids at: i) preferredHeightForWidth: kw].
      h := h max: (p ifNil: [1])].
    ^h
  ]
  preferredHeight [ ^bounds width > 0 ifTrue: [self preferredHeightForWidth: bounds width] ifFalse: [nil] ]
  preferredHeightForWidth: w [
    | rows |
    (w isNil or: [w <= 0]) ifTrue: [^nil].
    rows := self rowsFor: w.
    rows isEmpty ifTrue: [^0].
    ^(rows inject: 0 into: [:a :r | a + (self heightOfRow: r)]) + (self rowGap * (rows size - 1))
  ]
  "pas de largeur voulue : un Flow prend la largeur qu'on lui donne (dans un ScrollView, il passe à
   la ligne à la largeur de la vue au lieu de défiler) ; oneLineWidth : tout sur une ligne"
  oneLineWidth [
    | ws |
    ws := kids collect: [:k | k layoutSize kind == #fixed ifTrue: [k layoutSize value] ifFalse: [k preferredWidth]].
    (ws isEmpty or: [ws anySatisfy: [:x | x isNil]]) ifTrue: [^nil].
    ^(ws inject: 0 into: [:a :b | a + b]) + (gap * (kids size - 1))
  ]
  layout [
    | y |
    kids isEmpty ifTrue: [^self].
    y := 0.
    (self rowsFor: bounds width) do: [:row | | h xs |
      h := self heightOfRow: row.
      xs := self positionsOf: row last in: bounds width.
      row first doWithIndex: [:i :j | | k cy |
        k := kids at: i.
        cy := self cross: k avail: h pref: [k preferredHeightForWidth: (row last at: j)].
        k bounds: (Rect x: (xs at: j) y: y + cy first width: (row last at: j) height: cy last)].
      y := y + h + self rowGap]
  ]
]

"couches superposées : tous les enfants ont les bornes du conteneur, le dernier dessiné au-dessus
 (et le premier à recevoir la souris)"
Container subclass: Stack [
  layout [ kids do: [:k | k bounds: (Rect x: 0 y: 0 width: bounds width height: bounds height)] ]
]

"un enfant plus grand que la vue : défilement (molette, flèches et pages quand elle a le focus) ;
 taille de l'enfant = sa taille préférée (au moins celle de la vue)"
View subclass: ScrollView [
  | child offsetX offsetY |
  ScrollView class >> on: aView [ ^self new child: aView; yourself ]
  initView [ super initView. offsetX := 0. offsetY := 0 ]
  child [ ^child ]
  child: aView [ child := aView. aView parent: self. self layout ]
  children [ ^child isNil ifTrue: [#()] ifFalse: [Array with: child] ]
  canFocus [ ^true ]
  offsetY [ ^offsetY ]
  offsetX [ ^offsetX ]
  contentHeight [ ^child isNil ifTrue: [0] ifFalse: [((child preferredHeightForWidth: self contentWidth) ifNil: [bounds height]) max: bounds height] ]
  contentWidth [ ^child isNil ifTrue: [0] ifFalse: [(child preferredWidth ifNil: [bounds width - self barWidth]) max: bounds width - self barWidth] ]
  maxOffsetY [ ^(self contentHeight - bounds height) max: 0 ]
  maxOffsetX [ ^(self contentWidth - (bounds width - self barWidth)) max: 0 ]
  scrollTo: y [ offsetY := (y max: 0) min: self maxOffsetY. self layout. self invalidate ]
  scrollToX: x [ offsetX := (x max: 0) min: self maxOffsetX. self layout. self invalidate ]
  scrollBy: n [ self scrollTo: offsetY + n ]
  "fait voir la rangée y (de l'enfant)"
  reveal: y [ y < offsetY ifTrue: [^self scrollTo: y]. y >= (offsetY + bounds height) ifTrue: [self scrollTo: y - bounds height + 1] ]
  "colonne de la barre de défilement : à droite, ou à gauche (réglage scrollSide du thème) ; le
   contenu laisse cette colonne libre"
  barX [ ^self theme scrollSide == #left ifTrue: [0] ifFalse: [bounds width - self barWidth] ]
  contentX [ ^self theme scrollSide == #left ifTrue: [self barWidth] ifFalse: [0] ]
  "largeur de la barre : une colonne au terminal, deux à l'écran natif (16 pixels de NeXT)"
  barWidth [ ^(self nativeLook and: [bounds width > 8]) ifTrue: [2] ifFalse: [1] ]
  isOnBarX: x [ ^x >= self barX and: [x < (self barX + self barWidth)] ]
  layout [
    child isNil ifTrue: [^self].
    child bounds: (Rect x: self contentX - offsetX y: offsetY negated width: self contentWidth height: self contentHeight)
  ]
  "{position. taille} de l'ascenseur en rangées, nil si tout le contenu se voit"
  thumb [
    | h total size |
    total := self contentHeight.
    h := bounds height.
    total > h ifFalse: [^nil].
    size := (h * h // total) max: 1.
    ^{(h - size) * offsetY // (self maxOffsetY max: 1). size}
  ]
  drawOn: c [
    | h t x |
    c fill: c bounds attr: self style attr.
    child isNil ifFalse: [
      child bounds x > 0
        ifTrue: [child drawOn: ((c sub: (Rect x: self barWidth y: 0 width: bounds width - self barWidth height: bounds height))
          sub: (child bounds translateX: self barWidth negated y: 0))]
        ifFalse: [child drawOn: (c sub: child bounds)]].
    t := self thumb.
    t isNil ifTrue: [^self].
    h := bounds height. x := self barX.
    0 to: h - 1 do: [:i | c text: ((i >= t first and: [i < (t first + t last)]) ifTrue: ['█'] ifFalse: ['│']) x: x y: i attr: (Attr fg: 8)].
    c isDecorating ifTrue: [c decorate: #scroll rect: (Rect x: x y: 0 width: self barWidth height: h) data: t]
  ]
  handleKey: ev [
    | k |
    k := Key code: ev.
    k = Key up ifTrue: [self scrollBy: -1. ^true].
    k = Key down ifTrue: [self scrollBy: 1. ^true].
    k = Key pageUp ifTrue: [self scrollBy: bounds height negated. ^true].
    k = Key pageDown ifTrue: [self scrollBy: bounds height. ^true].
    k = Key home ifTrue: [self scrollTo: 0. ^true].
    k = Key end ifTrue: [self scrollTo: self maxOffsetY. ^true].
    k = Key left ifTrue: [self scrollToX: offsetX - 2. ^true].
    k = Key right ifTrue: [self scrollToX: offsetX + 2. ^true].
    ^false
  ]
  handleMouse: m [
    m isWheelUp ifTrue: [self scrollBy: -3. ^true].
    m isWheelDown ifTrue: [self scrollBy: 3. ^true].
    "clic ou glisser sur la barre : la position suit le pointeur"
    "écran natif : les flèches groupées en bas de la barre (NeXT)"
    (m isPress and: [self barWidth > 1 and: [(self isOnBarX: m x) and: [self thumb notNil and: [m y >= (bounds height - 2)]]]]) ifTrue: [
      self scrollBy: (m y = (bounds height - 2) ifTrue: [-1] ifFalse: [1]). ^true].
    ((m isPress or: [m isDrag]) and: [(self isOnBarX: m x) and: [self thumb notNil]]) ifTrue: [
      self scrollTo: self maxOffsetY * m y // (bounds height - 1 max: 1). ^true].
    ^false
  ]
  "la vue sous le point est cherchée dans l'enfant décalé"
  viewAtX: x y: y [
    child isNil ifTrue: [^self].
    ((self isOnBarX: x) and: [self thumb notNil]) ifTrue: [^self].
    (child bounds containsX: x y: y) ifTrue: [^child viewAtX: x - child bounds x y: y - child bounds y].
    ^self
  ]
]

"cadre (style #block : bordure, titre) et marges autour d'un enfant"
View subclass: Block [
  | child title padding kind |
  Block class >> on: aView [ ^self new child: aView; yourself ]
  Block class >> on: aView title: aString [ ^(self on: aView) title: aString; yourself ]
  initView [ super initView. title := ''. padding := Insets none. kind := #block ]
  child [ ^child ]
  child: aView [ child := aView. aView parent: self. self layout ]
  title [ ^title ]
  title: aString [ title := aString ]
  padding: anInsets [ padding := anInsets. self layout ]
  styleKind [ ^kind ]
  styleKind: aSymbol [ kind := aSymbol ]
  children [ ^child isNil ifTrue: [#()] ifFalse: [Array with: child] ]
  "le cadre prend une cellule de chaque côté (sauf #none)"
  frame [ ^self style border == #none ifTrue: [0] ifFalse: [1] ]
  "l'état #focus quand l'enfant (ou un de ses descendants) a le focus"
  styleState [ ^(self focusableViews anySatisfy: [:v | v hasFocus]) ifTrue: [#focus] ifFalse: [#normal] ]
  layout [
    | f |
    child isNil ifTrue: [^self].
    f := self frame.
    child bounds: (padding inside: (Rect x: f y: f width: bounds width - (2 * f) height: bounds height - (2 * f)))
  ]
  preferredHeight [ ^self preferredHeightForWidth: bounds width ]
  preferredHeightForWidth: w [
    | p |
    child isNil ifTrue: [^2].
    p := child preferredHeightForWidth: (w - (2 * self frame) - padding horizontal max: 0).
    ^p isNil ifTrue: [nil] ifFalse: [p + (2 * self frame) + padding vertical]
  ]
  preferredWidth [ | p | child isNil ifTrue: [^2]. p := child preferredWidth. ^p isNil ifTrue: [nil] ifFalse: [p + (2 * self frame) + padding horizontal] ]
  drawOn: c [
    | s a |
    s := self style.
    a := s attr.
    c fill: c bounds attr: a.
    s border == #none ifFalse: [
      title isEmpty
        ifTrue: [c box: c bounds style: s border attr: a]
        ifFalse: [c box: c bounds style: s border title: title attr: a]].
    child isNil ifFalse: [child drawOn: (c sub: child bounds)]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Attr Dictionary IdentityDictionary Key Object OrderedCollection Rect Theme View"
