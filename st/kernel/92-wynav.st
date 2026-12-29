"Barre d'outils et navigation (épique #504, étapes 7, 11 et 12) : barre d'outils (Toolbar, élément
 ToolItem), fil d'Ariane (Breadcrumb), pagination (Pagination), accordéon (Accordion), pastille
 (BadgeView, et badge: des boutons et des onglets), lien (LinkButton, et liens du texte riche :
 [link:nom]texte[/link] dans un RichLabel). L'assistant en étapes (Wizard) est un dialogue :
 93-dialogswizard.st."

"un élément d'une barre d'outils : bouton (libellé, icône du thème, bloc), bascule (toggle:) ou
 séparateur ; ou une Action d'application (action:target: : libellé, aide, actif, coché)"
Object subclass: ToolItem [
  | label icon block toggle on separator action target tooltip |
  ToolItem class >> label: aString do: aBlock [ ^self new setLabel: aString do: aBlock ]
  ToolItem class >> separator [ ^self new setSeparator ]
  ToolItem class >> action: anAction target: anObject [ ^self new setAction: anAction target: anObject ]
  setLabel: aString do: aBlock [ label := aString. block := aBlock. toggle := false. on := false. separator := false ]
  setSeparator [ label := ''. toggle := false. on := false. separator := true ]
  setAction: anAction target: anObject [ action := anAction. target := anObject. label := ''. toggle := false. on := false. separator := false ]
  label [ ^action isNil ifTrue: [label] ifFalse: [action label] ]
  icon [ ^icon ]
  "nom d'une icône du thème (Icons names) : montrée à l'écran natif, le libellé au terminal"
  icon: aSymbol [ icon := aSymbol ]
  tooltip [ ^tooltip ifNil: [action isNil ifTrue: [self label] ifFalse: [action help isEmpty ifTrue: [self label] ifFalse: [action help]]] ]
  tooltip: aString [ tooltip := aString ]
  isSeparator [ ^separator ]
  isToggle [ ^toggle or: [action notNil and: [action isCheckable]] ]
  toggle: aBoolean [ toggle := aBoolean ]
  isOn [ ^action isNil ifTrue: [on] ifFalse: [action isCheckedFor: target] ]
  on: aBoolean [ on := aBoolean ]
  isEnabled [ ^separator not and: [action isNil or: [action isEnabledFor: target]] ]
  "largeur au terminal : le libellé entre deux espaces (séparateur : une colonne)"
  width [ ^separator ifTrue: [1] ifFalse: [(Utf8 columnsOf: self label) + 2] ]
  press [
    self isEnabled ifFalse: [^false].
    action isNil ifFalse: [^action runFor: target].
    toggle ifTrue: [on := on not].
    block isNil ifFalse: [block numArgs = 0 ifTrue: [block value] ifFalse: [block value: (toggle ifTrue: [on] ifFalse: [self])]].
    ^true
  ]
]

"barre d'outils : boutons côte à côte, séparateurs ; ← → passent d'un bouton à l'autre, Entrée ou
 Espace le pressent, un clic aussi ; bulle d'aide de l'élément survolé ; ce qui ne tient pas passe
 dans le menu » (au bout de la barre) ; #pressed avec l'élément"
Widget subclass: Toolbar [
  | items cursor hoverIndex |
  initView [ super initView. items := OrderedCollection new. cursor := 0 ]
  items [ ^items ]
  add: anItem [ items add: anItem. self invalidate. ^anItem ]
  add: aString do: aBlock [ ^self add: (ToolItem label: aString do: aBlock) ]
  add: aString icon: aSymbol do: aBlock [ ^(self add: aString do: aBlock) icon: aSymbol; yourself ]
  "bascule : aBlock reçoit le nouvel état"
  addToggle: aString do: aBlock [ ^(self add: aString do: aBlock) toggle: true; yourself ]
  addSeparator [ ^self add: ToolItem separator ]
  addAction: anAction target: anObject [ ^self add: (ToolItem action: anAction target: anObject) ]
  preferredHeight [ ^1 ]
  preferredWidth [ ^(items inject: 0 into: [:a :i | a + i width]) + (items size - 1 max: 0) ]
  "{élément. x. largeur} des éléments montrés, et ceux qui débordent (menu »)"
  placement [
    | x shown hidden total |
    total := self preferredWidth.
    shown := OrderedCollection new. hidden := OrderedCollection new.
    x := 0.
    items do: [:i |
      (hidden isEmpty and: [x + i width <= (total <= bounds width ifTrue: [bounds width] ifFalse: [bounds width - 3])])
        ifTrue: [shown add: {i. x. i width}. x := x + i width + 1]
        ifFalse: [hidden add: i]].
    ^{shown. hidden}
  ]
  overflowItems [ ^(self placement at: 2) reject: [:i | i isSeparator] ]
  "éléments qu'on peut atteindre au clavier (montrés et actifs)"
  reachable [ ^((self placement at: 1) collect: [:e | e first]) select: [:i | i isEnabled] ]
  cursorItem [ | r | r := self reachable. ^(cursor between: 1 and: r size) ifTrue: [r at: cursor] ifFalse: [nil] ]
  moveBy: n [
    | r |
    r := self reachable.
    r isEmpty ifTrue: [^true].
    cursor := cursor = 0 ifTrue: [n > 0 ifTrue: [1] ifFalse: [r size]] ifFalse: [(cursor - 1 + n) \\ r size + 1].
    self invalidate.
    ^true
  ]
  focused: aBoolean [ super focused: aBoolean. (aBoolean and: [cursor = 0]) ifTrue: [cursor := 1] ]
  pressItem: anItem [
    (anItem press) ifFalse: [^false].
    self invalidate.
    self emit: #pressed with: anItem.
    ^true
  ]
  "menu » : les éléments qui ne tiennent pas (menu du bureau)"
  openOverflow [
    | w entries |
    w := self enclosingWindow.
    (w isNil or: [w desktop isNil]) ifTrue: [^false].
    entries := self overflowItems collect: [:i | i label -> (i isEnabled ifTrue: [[self pressItem: i]] ifFalse: [#disabled])].
    w desktop openMenu: entries asArray atX: self absoluteX + bounds width - 3 y: self absoluteY + 1.
    ^true
  ]
  itemAtX: x [
    (self placement at: 1) do: [:e | (x >= (e at: 2) and: [x < ((e at: 2) + (e at: 3))]) ifTrue: [^e first]].
    ^nil
  ]
  isOverflowX: x [ ^(self placement at: 2) notEmpty and: [x >= (bounds width - 3)] ]
  handleKey: ev [
    | c i |
    self disabled ifTrue: [^false].
    c := Key code: ev.
    c = Key left ifTrue: [^self moveBy: -1].
    c = Key right ifTrue: [^self moveBy: 1].
    c = Key home ifTrue: [cursor := 1. self invalidate. ^true].
    c = Key end ifTrue: [cursor := self reachable size. self invalidate. ^true].
    (c = Key enter or: [c = 32]) ifTrue: [i := self cursorItem. i isNil ifFalse: [self pressItem: i]. ^true].
    ^false
  ]
  handleMouse: m [
    | i |
    self disabled ifTrue: [^true].
    (self isClick: m) ifFalse: [^true].
    (self isOverflowX: m x) ifTrue: [^self openOverflow].
    i := self itemAtX: m x.
    (i notNil and: [i isSeparator not]) ifTrue: [cursor := (self reachable indexOf: i). self pressItem: i].
    ^true
  ]
  hoverX: x y: y [ hoverIndex := x. ^super hoverX: x y: y ]
  "bulle d'aide : celle de l'élément survolé (puis celle de la barre)"
  tip [
    | i |
    hover == true ifFalse: [^nil].
    i := hoverIndex isNil ifTrue: [nil] ifFalse: [self itemAtX: hoverIndex].
    ^(i notNil and: [i isSeparator not]) ifTrue: [i tooltip] ifFalse: [self tooltip]
  ]
  drawOn: c [
    | t pl cur |
    t := self theme.
    c fill: c bounds attr: t status.
    pl := self placement.
    cur := focused == true ifTrue: [self cursorItem] ifFalse: [nil].
    (pl at: 1) do: [:e | | i a x st |
      i := e first. x := e at: 2.
      i isSeparator
        ifTrue: [c text: '│' x: x y: 0 attr: t status]
        ifFalse: [
          st := i isEnabled not ifTrue: [#disabled] ifFalse: [i == cur ifTrue: [#focus] ifFalse: [#normal]].
          a := (Theme current styleFor: #button state: st) attr.
          i isOn ifTrue: [a := a + Attr inverse].
          c text: ' ' , i label , ' ' x: x y: 0 attr: a.
          c isDecorating ifTrue: [
            c decorate: #toolbutton rect: (Rect x: x y: 0 width: (e at: 3) height: 1) data: {i label. i icon. st. i isOn}]]].
    (pl at: 2) isEmpty ifFalse: [c text: ' » ' x: bounds width - 3 y: 0 attr: (Theme current styleFor: #button state: #normal) attr]
  ]
]

"fil d'Ariane : un chemin de segments séparés par ›, le dernier est le lieu courant ; ← → et
 Entrée, ou un clic, choisissent un segment (#selected avec son indice) ; trop long : le début
 devient …"
Widget subclass: Breadcrumb [
  | segments cursor onSelect |
  Breadcrumb class >> path: anArray [ ^self new path: anArray; yourself ]
  path [ ^segments ifNil: [#()] ]
  path: anArray [ segments := anArray asArray. cursor := segments size. self invalidate ]
  onSelect: aBlock [ onSelect := aBlock ]
  cursor [ ^cursor ifNil: [0] ]
  preferredHeight [ ^1 ]
  separator [ ^' › ' ]
  "{indice. x. largeur} des segments montrés ; les premiers cèdent la place (…)"
  placement [
    | ws total first r x |
    ws := self path collect: [:s | Utf8 columnsOf: s displayString].
    total := (ws inject: 0 into: [:a :b | a + b]) + (3 * (ws size - 1 max: 0)).
    first := 1.
    [first < ws size and: [total > bounds width]] whileTrue: [
      total := total - (ws at: first) - 3 + (first = 1 ifTrue: [4] ifFalse: [0]).
      first := first + 1].
    r := OrderedCollection new.
    x := first > 1 ifTrue: [4] ifFalse: [0].
    first to: ws size do: [:i | r add: {i. x. ws at: i}. x := x + (ws at: i) + 3].
    ^r
  ]
  select: i [
    (i between: 1 and: self path size) ifFalse: [^false].
    cursor := i.
    self invalidate.
    onSelect isNil ifFalse: [onSelect value: i value: (self path at: i)].
    self emit: #selected with: i.
    ^true
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    c = Key left ifTrue: [cursor := (self cursor - 1) max: 1. self invalidate. ^true].
    c = Key right ifTrue: [cursor := (self cursor + 1) min: self path size. self invalidate. ^true].
    (c = Key enter or: [c = 32]) ifTrue: [^self select: self cursor].
    ^false
  ]
  handleMouse: m [
    (self isClick: m) ifTrue: [
      self placement do: [:e | (m x >= (e at: 2) and: [m x < ((e at: 2) + (e at: 3))]) ifTrue: [^self select: e first]]].
    ^true
  ]
  drawOn: c [
    | t pl |
    t := self theme.
    c fill: c bounds attr: t normal.
    pl := self placement.
    (pl notEmpty and: [pl first first > 1]) ifTrue: [c text: '… › ' x: 0 y: 0 attr: t dim].
    pl do: [:e | | i a |
      i := e first.
      a := i = self path size ifTrue: [t normal + Attr bold] ifFalse: [(Theme current styleFor: #accent state: #normal) attr + Attr underline].
      (focused == true and: [i = self cursor]) ifTrue: [a := t selectedFocus].
      c text: (self path at: i) displayString x: (e at: 2) y: 0 attr: a.
      i < self path size ifTrue: [c text: self separator x: (e at: 2) + (e at: 3) y: 0 attr: t dim]]
  ]
]

"pagination : pages 1 à n (nombre d'éléments et taille d'une page), page courante ; ‹ 1 … 4 [5] 6 … 20 ›
 ← → page précédente et suivante, Origine / Fin, clic sur un numéro ou une flèche ; #changed avec la
 page"
Widget subclass: Pagination [
  | page count |
  Pagination class >> pages: n [ ^self new pages: n; yourself ]
  Pagination class >> total: n pageSize: k [ ^self pages: (n + k - 1 quo: k) ]
  initView [ super initView. page := 1. count := 1 ]
  pages [ ^count ]
  pages: n [ count := n max: 1. page := page min: count. self invalidate ]
  page [ ^page ]
  page: i [
    | p |
    p := (i max: 1) min: count.
    p = page ifTrue: [^false].
    page := p.
    self invalidate.
    self emit: #changed with: p.
    ^true
  ]
  "éléments de la page courante (indices de 1 à total) pour une taille de page"
  rangeFor: pageSize total: n [ ^((page - 1) * pageSize + 1) to: (page * pageSize min: n) ]
  "numéros montrés : le premier, le dernier, la page et ses voisines, nil pour …"
  numbers [
    | r last |
    r := OrderedCollection new. last := 0.
    1 to: count do: [:i |
      (i = 1 or: [i = count or: [(i - page) abs <= 1]]) ifTrue: [
        i - last > 1 ifTrue: [r add: nil].
        r add: i. last := i]].
    ^r
  ]
  "{valeur. x. largeur} : #prev, numéros, nil (…), #next"
  placement [
    | r x |
    r := OrderedCollection new.
    r add: {#prev. 0. 1}. x := 2.
    self numbers do: [:n | | s |
      s := n isNil ifTrue: ['…'] ifFalse: [n = page ifTrue: ['[' , n printString , ']'] ifFalse: [n printString]].
      r add: {n. x. Utf8 columnsOf: s}. x := x + (Utf8 columnsOf: s) + 1].
    r add: {#next. x. 1}.
    ^r
  ]
  preferredHeight [ ^1 ]
  preferredWidth [ | p | p := self placement last. ^(p at: 2) + 1 ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    c = Key left ifTrue: [self page: page - 1. ^true].
    c = Key right ifTrue: [self page: page + 1. ^true].
    c = Key home ifTrue: [self page: 1. ^true].
    c = Key end ifTrue: [self page: count. ^true].
    ^false
  ]
  handleMouse: m [
    (self isClick: m) ifFalse: [^true].
    self placement do: [:e | (m x >= (e at: 2) and: [m x < ((e at: 2) + (e at: 3))]) ifTrue: [ | v |
      v := e first.
      v == #prev ifTrue: [self page: page - 1].
      v == #next ifTrue: [self page: page + 1].
      v isInteger ifTrue: [self page: v].
      ^true]].
    ^true
  ]
  drawOn: c [
    | t |
    t := self theme.
    c fill: c bounds attr: t normal.
    self placement do: [:e | | v s a |
      v := e first.
      s := v == #prev ifTrue: ['‹'] ifFalse: [v == #next ifTrue: ['›'] ifFalse: [v isNil ifTrue: ['…'] ifFalse: [v = page ifTrue: ['[' , v printString , ']'] ifFalse: [v printString]]]].
      a := (v isInteger and: [v = page]) ifTrue: [focused == true ifTrue: [t selectedFocus] ifFalse: [t normal + Attr bold]] ifFalse: [
        ((v == #prev and: [page = 1]) or: [v == #next and: [page = count]]) ifTrue: [t dim] ifFalse: [t normal]].
      c text: s x: (e at: 2) y: 0 attr: a]
  ]
]

"accordéon : des sections repliables (Collapsible) dont une seule est ouverte (multiple: true :
 plusieurs) ; ouvrir une section ferme les autres"
Vertical subclass: Accordion [
  add: aString child: aView [
    | s |
    s := Collapsible title: aString child: aView.
    s collapsed: kids notEmpty.
    s on: #toggled do: [:m | self toggled: m sender].
    ^self add: s
  ]
  multiple [ ^(self propertyAt: #multiple) == true ]
  multiple: aBoolean [ self propertyAt: #multiple put: aBoolean ]
  sections [ ^kids select: [:k | k isKindOf: Collapsible] ]
  open [ ^self sections detect: [:s | s isCollapsed not] ifNone: [nil] ]
  toggled: aSection [
    (aSection isCollapsed or: [self multiple]) ifFalse: [
      self sections do: [:s | (s ~~ aSection and: [s isCollapsed not]) ifTrue: [s collapsed: true]]].
    self layout
  ]
  "les sections ouvertes partagent la place qui reste"
  constraintsAlong: axis [
    ^kids collect: [:k |
      ((k isKindOf: Collapsible) and: [k isCollapsed not])
        ifTrue: [Constraint fr: 1]
        ifFalse: [Constraint fixed: ((k preferredHeightForWidth: bounds width) ifNil: [1])]]
  ]
]

"pastille : un compteur ou un état court, en couleur (genre de style : #accent par défaut, #error,
 #success, #warning)"
View subclass: BadgeView [
  | text kind |
  BadgeView class >> text: aString [ ^self new text: aString; yourself ]
  initView [ super initView. text := ''. kind := #accent ]
  text [ ^text ]
  text: anObject [ text := anObject displayString. self invalidate ]
  kind: aSymbol [ kind := aSymbol ]
  styleKind [ ^kind ]
  preferredHeight [ ^1 ]
  preferredWidth [ ^(Utf8 columnsOf: text) + 2 ]
  "attribut d'une pastille d'un genre (aussi pour celles des boutons et des onglets)"
  BadgeView class >> attrFor: aKind [ ^(Theme current styleFor: aKind state: #normal) attr + Attr inverse + Attr bold ]
  drawOn: c [
    c fill: c bounds attr: self theme normal.
    text isEmpty ifFalse: [c text: ' ' , text , ' ' x: 0 y: 0 width: c width attr: (BadgeView attrFor: kind)]
  ]
]

Button extend [
  "pastille à droite du libellé (nil : aucune)"
  badge [ ^self propertyAt: #badge ]
  badge: anObject [ self propertyAt: #badge put: (anObject isNil ifTrue: [nil] ifFalse: [anObject displayString]). self invalidate ]
]

Tabs extend [
  "pastille d'un onglet (nil : aucune)"
  badgeAt: i [ | d | d := self propertyAt: #badges. ^d isNil ifTrue: [nil] ifFalse: [d at: i ifAbsent: [nil]] ]
  badge: anObject at: i [
    | d |
    d := (self propertyAt: #badges) ifNil: [self propertyAt: #badges put: Dictionary new].
    anObject isNil ifTrue: [d removeKey: i ifAbsent: [nil]] ifFalse: [d at: i put: anObject displayString].
    self invalidate
  ]
]

"lien : un texte souligné qu'on suit par Entrée, Espace ou un clic (#pressed, comme un bouton) ;
 LinkButton, pas Link : c'est un élément des plans (99-outline.st)"
Button subclass: LinkButton [
  styleKind [ ^#accent ]
  preferredWidth [ ^Utf8 columnsOf: self label ]
  drawOn: c [
    | a |
    a := self style attr + Attr underline.
    focused == true ifTrue: [a := self theme selectedFocus].
    self disabled ifTrue: [a := self theme dim].
    c fill: c bounds attr: self theme normal.
    c text: self label x: 0 y: 0 width: c width attr: a
  ]
]

RichLabel extend [
  "liens du texte : [link:nom]texte[/link] ; aBlock reçoit le nom du lien suivi (clic, ou Entrée
   sur le lien choisi par Tab)"
  onLink: aBlock [ self propertyAt: #onLink put: aBlock ]
  "{nom. rangée. x. largeur} des liens, dans l'ordre"
  links [
    | r |
    r := OrderedCollection new.
    lines isNil ifTrue: [^r].
    lines doWithIndex: [:l :row | | x |
      x := 0.
      l segments do: [:s | | w name |
        w := Utf8 columnsOf: (s at: 1).
        name := RichText linkNameIn: (s at: 2).
        name isNil ifFalse: [r add: {name. row - 1. x. w}].
        x := x + w]].
    ^r
  ]
  canFocus [ ^(self propertyAt: #onLink) notNil and: [self links notEmpty] ]
  wantsTab [ | k | k := self propertyAt: #linkCursor. ^k notNil and: [k < self links size] ]
  linkCursor [ ^self propertyAt: #linkCursor ]
  follow: aName [ | b | b := self propertyAt: #onLink. b isNil ifFalse: [b value: aName]. self emit: #link with: aName. ^true ]
  handleKey: ev [
    | c k ls |
    c := Key code: ev.
    ls := self links.
    ls isEmpty ifTrue: [^false].
    k := self linkCursor.
    c = Key tab ifTrue: [
      k := k isNil ifTrue: [1] ifFalse: [k + 1].
      k > ls size ifTrue: [^false].
      self propertyAt: #linkCursor put: k. self invalidate. ^true].
    (c = Key enter and: [k notNil]) ifTrue: [^self follow: (ls at: k) first].
    ^false
  ]
  focused: aBoolean [ super focused: aBoolean. aBoolean ifFalse: [self propertyAt: #linkCursor put: nil] ]
  handleMouse: m [
    (m isRelease and: [m isLeft]) ifTrue: [
      self links do: [:l | (m y = (l at: 2) and: [m x >= (l at: 3) and: [m x < ((l at: 3) + (l at: 4))]]) ifTrue: [^self follow: l first]]].
    ^true
  ]
]

RichText class extend [
  "nom du lien d'une pile de balises (#'link:nom'), nil si aucun"
  linkNameIn: tags [
    tags do: [:t | | s | s := t asString. (s size > 5 and: [s startsWith: 'link:']) ifTrue: [^s copyFrom: 6 to: s size]].
    ^nil
  ]
]

"requires: Array Attr Button Collapsible Constraint Dictionary Key Object OrderedCollection Rect RichLabel
  RichText Tabs Theme Utf8 Vertical View Widget"
