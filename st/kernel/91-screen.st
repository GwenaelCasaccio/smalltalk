"Noyau : écran texte en double tampon (Screen), rectangles (Rect), attributs (Attr), dessin
 clippé (Canvas). Coordonnées à partir de 0 (colonne x, ligne y). Une cellule = un point de code
 + un attribut ; un caractère large (idéogramme, emoji) occupe deux cellules, la seconde de code 0
 (continuation) ; `render` n'émet que les cellules modifiées depuis la trame précédente."

String extend [
  endsWith: p [ ^p size <= self size and: [(self copyFrom: self size - p size + 1 to: self size) = p] ]
  "nombre d'occurrences (sans chevauchement) de aString"
  occurrencesOfString: aString [
    | n i |
    n := 0. i := 1.
    [i <= (self size - aString size + 1)] whileTrue: [
      (self copyFrom: i to: i + aString size - 1) = aString
        ifTrue: [n := n + 1. i := i + aString size]
        ifFalse: [i := i + 1]].
    ^n
  ]
]

Utf8 class extend [
  "points de code d'une chaîne UTF-8 (octet invalide = lui-même)"
  decode: aString [
    | r i n b c k |
    r := OrderedCollection new.
    i := 1. n := aString size.
    [i <= n] whileTrue: [
      b := (aString at: i) value.
      k := b < 128 ifTrue: [0] ifFalse: [b >= 240 ifTrue: [3] ifFalse: [b >= 224 ifTrue: [2] ifFalse: [b >= 192 ifTrue: [1] ifFalse: [0]]]].
      (k > 0 and: [i + k <= n])
        ifTrue: [
          c := b bitAnd: (#(31 15 7) at: k).
          1 to: k do: [:j | c := (c bitShift: 6) + (((aString at: i + j) value) bitAnd: 63)].
          r add: c. i := i + k + 1]
        ifFalse: [r add: b. i := i + 1]].
    ^r
  ]
]

"Attribut = entier : bits 0-8 avant-plan + 1 (0 = défaut), bits 9-17 fond + 1, bits 18.. styles
 (bold 1, dim 2, underline 4, inverse 8, italic 16, ui 32, system 64, mark 128). Couleurs 0..255 (palette
 xterm). ui et system ne changent rien au terminal (aucune séquence) : à l'écran natif, le texte de
 la cellule est dessiné dans la police de l'interface (grotesque proportionnelle) ou la police
 système (chasse fixe des menus et des lignes d'info) au lieu de celle du code."
Object subclass: Attr [
  Attr class >> plain [ ^0 ]
  Attr class >> fg: f [ ^f + 1 ]
  Attr class >> bg: b [ ^(b + 1) bitShift: 9 ]
  Attr class >> fg: f bg: b [ ^(self fg: f) + (self bg: b) ]
  Attr class >> bold [ ^1 bitShift: 18 ]
  Attr class >> dim [ ^2 bitShift: 18 ]
  Attr class >> underline [ ^4 bitShift: 18 ]
  Attr class >> inverse [ ^8 bitShift: 18 ]
  Attr class >> italic [ ^16 bitShift: 18 ]
  Attr class >> ui [ ^32 bitShift: 18 ]
  Attr class >> system [ ^64 bitShift: 18 ]
  "texte choisi d'un éditeur, à l'écran natif : fond #textSel du thème (jaune des maquettes) ; rien
   au terminal (aucune séquence)"
  Attr class >> mark [ ^128 bitShift: 18 ]
  Attr class >> fgOf: a [ ^(a bitAnd: 511) - 1 ]
  Attr class >> bgOf: a [ ^((a bitShift: -9) bitAnd: 511) - 1 ]
  Attr class >> styleOf: a [ ^a bitShift: -18 ]
  Attr class >> has: style in: a [ ^(a bitAnd: style) ~= 0 ]
  "remplace l'avant-plan / le fond, garde le reste"
  Attr class >> with: a fg: f [ ^(a - (a bitAnd: 511)) + (f + 1) ]
  Attr class >> with: a bg: b [ ^(a - (a bitAnd: 261632)) + ((b + 1) bitShift: 9) ]
  "séquence SGR complète (remise à zéro puis attributs)"
  Attr class >> sgr: a [
    | s f b st |
    s := WriteStream on: (String new: 24).
    s nextPutAll: Ansi escape; nextPutAll: '[0'.
    st := self styleOf: a.
    (st bitAnd: 1) ~= 0 ifTrue: [s nextPutAll: ';1'].
    (st bitAnd: 2) ~= 0 ifTrue: [s nextPutAll: ';2'].
    (st bitAnd: 16) ~= 0 ifTrue: [s nextPutAll: ';3'].
    (st bitAnd: 4) ~= 0 ifTrue: [s nextPutAll: ';4'].
    (st bitAnd: 8) ~= 0 ifTrue: [s nextPutAll: ';7'].
    f := self fgOf: a. b := self bgOf: a.
    f >= 0 ifTrue: [f < 8 ifTrue: [s nextPut: $;; print: 30 + f] ifFalse: [s nextPutAll: ';38;5;'; print: f]].
    b >= 0 ifTrue: [b < 8 ifTrue: [s nextPut: $;; print: 40 + b] ifFalse: [s nextPutAll: ';48;5;'; print: b]].
    s nextPut: $m.
    ^s contents
  ]
  "lisible, pour les tests : fg=1,bg=4,bold,inverse"
  Attr class >> describe: a [
    | s sep |
    s := WriteStream on: (String new: 24).
    sep := ''.
    (self fgOf: a) >= 0 ifTrue: [s nextPutAll: 'fg='; print: (self fgOf: a). sep := ','].
    (self bgOf: a) >= 0 ifTrue: [s nextPutAll: sep; nextPutAll: 'bg='; print: (self bgOf: a). sep := ','].
    #(1 2 4 8 16 32 64) with: #('bold' 'dim' 'underline' 'inverse' 'italic' 'ui' 'system') do: [:bit :name |
      ((self styleOf: a) bitAnd: bit) ~= 0 ifTrue: [s nextPutAll: sep; nextPutAll: name. sep := ',']].
    ^s isEmpty ifTrue: ['plain'] ifFalse: [s contents]
  ]
]

Object subclass: Rect [
  | x y width height |
  Rect class >> x: ax y: ay width: w height: h [ ^self basicNew setX: ax y: ay width: w height: h ]
  Rect class >> left: l top: t right: r bottom: b [ ^self x: l y: t width: r - l height: b - t ]
  "comparaisons en ligne plutôt que min: / max: (de vrais envois) : Rect est sur le chemin de
   chaque image de l'écran natif"
  setX: ax y: ay width: w height: h [
    x := ax. y := ay.
    width := w < 0 ifTrue: [0] ifFalse: [w].
    height := h < 0 ifTrue: [0] ifFalse: [h]
  ]
  x [ ^x ]
  y [ ^y ]
  width [ ^width ]
  height [ ^height ]
  left [ ^x ]
  top [ ^y ]
  "bords exclus"
  right [ ^x + width ]
  bottom [ ^y + height ]
  isEmpty [ ^width <= 0 or: [height <= 0] ]
  area [ ^width * height ]
  containsX: px y: py [ ^px >= x and: [py >= y and: [px < (x + width) and: [py < (y + height)]]] ]
  intersect: r [
    | l t rr b v |
    l := x. v := r left. v > l ifTrue: [l := v].
    t := y. v := r top. v > t ifTrue: [t := v].
    rr := x + width. v := r right. v < rr ifTrue: [rr := v].
    b := y + height. v := r bottom. v < b ifTrue: [b := v].
    ^Rect basicNew setX: l y: t width: rr - l height: b - t
  ]
  "même réponse que (self intersect: r) isEmpty not, sans rectangle intermédiaire"
  intersects: r [
    | l rr v |
    l := x. v := r left. v > l ifTrue: [l := v].
    rr := x + width. v := r right. v < rr ifTrue: [rr := v].
    rr > l ifFalse: [^false].
    l := y. v := r top. v > l ifTrue: [l := v].
    rr := y + height. v := r bottom. v < rr ifTrue: [rr := v].
    ^rr > l
  ]
  "ce qui reste de self hors de r : au plus quatre rectangles (bandes du haut et du bas, côtés)"
  without: r [
    | k out |
    k := self intersect: r.
    k isEmpty ifTrue: [^{self}].
    out := OrderedCollection new.
    k top > y ifTrue: [out add: (Rect left: x top: y right: self right bottom: k top)].
    k bottom < self bottom ifTrue: [out add: (Rect left: x top: k bottom right: self right bottom: self bottom)].
    k left > x ifTrue: [out add: (Rect left: x top: k top right: k left bottom: k bottom)].
    k right < self right ifTrue: [out add: (Rect left: k right top: k top right: self right bottom: k bottom)].
    ^out
  ]
  "union englobante"
  merge: r [
    | l t rr b v |
    l := x. v := r left. v < l ifTrue: [l := v].
    t := y. v := r top. v < t ifTrue: [t := v].
    rr := x + width. v := r right. v > rr ifTrue: [rr := v].
    b := y + height. v := r bottom. v > b ifTrue: [b := v].
    ^Rect basicNew setX: l y: t width: rr - l height: b - t
  ]
  translateX: dx y: dy [ ^Rect x: x + dx y: y + dy width: width height: height ]
  moveToX: ax y: ay [ ^Rect x: ax y: ay width: width height: height ]
  insetBy: n [ ^Rect x: x + n y: y + n width: width - (2 * n) height: height - (2 * n) ]
  withWidth: w [ ^Rect x: x y: y width: w height: height ]
  withHeight: h [ ^Rect x: x y: y width: width height: h ]
  "découpes : bandes du haut/bas/gauche/droite de n cellules, et le reste"
  topRows: n [ ^Rect x: x y: y width: width height: (n min: height) ]
  bottomRows: n [ ^Rect x: x y: y + height - (n min: height) width: width height: (n min: height) ]
  leftColumns: n [ ^Rect x: x y: y width: (n min: width) height: height ]
  rightColumns: n [ ^Rect x: x + width - (n min: width) y: y width: (n min: width) height: height ]
  withoutTop: n [ ^Rect x: x y: y + n width: width height: height - n ]
  withoutBottom: n [ ^Rect x: x y: y width: width height: height - n ]
  withoutLeft: n [ ^Rect x: x + n y: y width: width - n height: height ]
  withoutRight: n [ ^Rect x: x y: y width: width - n height: height ]
  = r [ ^(r isKindOf: Rect) and: [x = r x and: [y = r y and: [width = r width and: [height = r height]]]] ]
  hash [ ^((x * 31 + y) * 31 + width) * 31 + height bitAnd: 1073741823 ]
  printOn: aStream [
    aStream nextPutAll: 'Rect('; print: x; nextPut: $,; print: y; space; print: width; nextPut: $x; print: height; nextPut: $)
  ]
]

"Cellule = point de code + attribut * 2^24 (SmallInteger). Les boucles sur les cellules sont des
 primitives (st/48-screen.lisp) : l'ordre des variables d'instance est fixé."
Object subclass: Screen [
  | width height cells old cursorX cursorY cursorOn lastCells decorations |
  Screen class >> width: w height: h [ ^self basicNew setWidth: w height: h ]
  "taille du terminal"
  Screen class >> forTerminal [ ^self width: Terminal columns height: Terminal rows ]
  setWidth: w height: h [
    width := w. height := h.
    cells := Array new: w * h withAll: 32.
    cursorX := 0. cursorY := 0. cursorOn := false. lastCells := 0.
    decorations isNil ifFalse: [decorations := OrderedCollection new].
    self invalidate
  ]
  width [ ^width ]
  height [ ^height ]
  bounds [ ^Rect x: 0 y: 0 width: width height: height ]
  resizeTo: w height: h [ (w = width and: [h = height]) ifFalse: [self setWidth: w height: h] ]
  "la prochaine trame est entièrement émise"
  invalidate [ old := Array new: width * height withAll: -1 ]
  "le rendu précédent (old) décalé comme l'image qui le montre : cellules de aRect déplacées de dx dy
   sans sortir de aRect (même découpe que Form>>scroll:dx:dy:) ; la bande découverte garde
   l'ancienne valeur, que le rendu suivant compare comme les autres"
  scrollRendered: aRect dx: dx dy: dy [
    | r src rows |
    r := aRect intersect: self bounds.
    src := (r translateX: 0 - dx y: 0 - dy) intersect: r.
    src isEmpty ifTrue: [^self].
    rows := (0 to: src height - 1) collect: [:i | | a |
      a := (src top + i) * width + src left + 1.
      old copyFrom: a to: a + src width - 1].
    rows doWithIndex: [:row :i | | a |
      a := (src top + dy + i - 1) * width + src left + dx + 1.
      old primReplaceFrom: a to: a + src width - 1 with: row startingAt: 1]
  ]
  "cellules du rendu précédent dans r (rangées), pour les reposer ailleurs (putRendered:of:at:)"
  renderedRowsIn: r [
    ^(0 to: r height - 1) collect: [:i | | a | a := (r top + i) * width + r left + 1. old copyFrom: a to: a + r width - 1]
  ]
  "les rangées rows (renderedRowsIn: k) de la partie src de k reposées en dest (même taille)"
  putRendered: rows of: k from: src at: dest [
    0 to: dest height - 1 do: [:i | | a |
      a := (dest top + i) * width + dest left + 1.
      old primReplaceFrom: a to: a + dest width - 1 with: (rows at: src top - k top + i + 1) startingAt: src left - k left + 1]
  ]
  "la cellule x y sera émise au prochain rendu"
  invalidateX: x y: y [ (self inBoundsX: x y: y) ifTrue: [old at: y * width + x + 1 put: -1] ]
  invalidateRect: aRect [
    | r |
    r := aRect intersect: self bounds.
    r top to: r bottom - 1 do: [:yy | r left to: r right - 1 do: [:xx | old at: yy * width + xx + 1 put: -1]]
  ]

  "--- cellules"
  primText: s x: x y: y attr: a clip: r max: mw pad: p [ <primitive: #screenTextAttrClip> ^self error: 'bad text arguments' ]
  primFill: r value: v [ <primitive: #screenFillValue> ^self error: 'bad fill arguments' ]
  primRender [ <primitive: #screenRender> ^self error: 'bad screen' ]
  inBoundsX: x y: y [ ^x >= 0 and: [y >= 0 and: [x < width and: [y < height]]] ]
  atX: x y: y put: code attr: a [
    (self inBoundsX: x y: y) ifTrue: [cells at: y * width + x + 1 put: code + (a bitShift: 24)]
  ]
  charAtX: x y: y [ ^(cells at: y * width + x + 1) bitAnd: 16777215 ]
  attrAtX: x y: y [ ^(cells at: y * width + x + 1) bitShift: -24 ]
  "écrit aString (UTF-8) dans le rectangle de clip r ; mw < 0 = sans limite, sinon tronqué à mw
   colonnes (… final) et complété par des blancs si pad ; renvoie la colonne qui suit"
  text: aString x: x y: y attr: a clip: r max: mw pad: p [ ^self primText: aString x: x y: y attr: a clip: r max: mw pad: p ]
  primLines: arr from: first x: x y: y width: w height: h attr: a mark: mark markAttr: ma clip: r skip: skip ellipsis: e [
    <primitive: #screenLinesFromWidth> ^self error: 'bad lines arguments'
  ]
  "attributs des cellules de la ligne y (caractères gardés) : spans = Highlighter primScan:state:
   de la ligne line, attrs = attribut de chaque genre (Theme>>syntaxAttrs) ; la colonne skip du
   texte est affichée en x"
  primRecolor: spans line: line attrs: attrs x: x y: y skip: skip width: w clip: r [ <primitive: #screenRecolorLineAttrs> ^self error: 'bad recolor arguments' ]
  clear [ self primFill: self bounds value: 32 ]
  fill: r code: code attr: a [
    self primFill: r value: code + (a bitShift: 24).
    decorations isNil ifFalse: [self clearDecorationsIn: r]
  ]

  "--- décorations : dessins en pixels d'un composant (bouton en relief, case en croix…) notés par
   les vues sur leurs cellules, que seul l'écran natif peint (CellPainter). Un terminal n'en garde
   aucune (decorations à nil : rien n'est noté). Une décoration est {genre. rectangle. clip.
   données}, en cellules ; un remplissage ou une composition qui la recouvre en partie la coupe (son
   clip perd la partie recouverte, en morceaux rectangulaires), en entier l'efface."
  collectDecorations [ decorations isNil ifTrue: [decorations := OrderedCollection new] ]
  isDecorating [ ^decorations notNil ]
  decorations [ ^decorations ]
  "remplace les décorations (fenêtre distante : celles que l'enfant a notées)"
  decorations: aCollection [ decorations := aCollection asOrderedCollection ]
  "une décoration ordinaire remplace celles de ses cellules ; un calque (Screen overlayKinds : filet
   d'un pixel, ombre, soulignement) se pose par-dessus sans rien effacer ni être effacé par elles.
   Un remplissage ou une composition efface les deux"
  decorate: kind rect: r clip: c data: d [
    | k |
    decorations isNil ifTrue: [^self].
    k := (c intersect: r) intersect: self bounds.
    k isEmpty ifTrue: [^self].
    (Screen isOverlay: kind) ifFalse: [self clearDecorationsIn: k overlays: false].
    decorations add: {kind. r. k. d}
  ]
  Screen class >> overlayKinds [ ^#(#wedge #shadow #squiggle #peercaret) ]
  Screen class >> isOverlay: kind [ ^kind == #wedge or: [kind == #shadow or: [kind == #squiggle or: [kind == #peercaret]]] ]
  clearDecorationsIn: r [ self clearDecorationsIn: r overlays: true ]
  "un seul parcours : la liste n'est recopiée qu'à partir de la première décoration touchée (le plus
   souvent aucune : un remplissage du bureau sur des cellules sans décoration)"
  clearDecorationsIn: r overlays: all [
    | out n |
    n := decorations size.
    1 to: n do: [:i | | e |
      e := decorations at: i.
      (((e at: 3) intersects: r) and: [all or: [(Screen isOverlay: e first) not]])
        ifTrue: [
          out isNil ifTrue: [
            out := OrderedCollection new: n + 4.
            1 to: i - 1 do: [:j | out add: (decorations at: j)]].
          ((e at: 3) without: r) do: [:k | out add: {e first. e at: 2. k. e at: 4}]]
        ifFalse: [out isNil ifFalse: [out add: e]]].
    out isNil ifFalse: [decorations := out]
  ]

  "--- composition (bureau) : cellules d'un autre écran (le tampon d'une fenêtre) recopiées en (x, y),
   seulement dans le rectangle clip ; une rangée = une copie de blocs"
  cells [ ^cells ]
  blit: aScreen x: x y: y clip: aRect [
    self primBlit: aScreen x: x y: y clip: aRect.
    decorations isNil ifFalse: [self blitDecorations: aScreen x: x y: y clip: aRect]
  ]
  primBlit: aScreen x: x y: y clip: aRect [ <primitive: #screenBlitClip> ^self blitSlow: aScreen x: x y: y clip: aRect ]
  "les décorations suivent les cellules recopiées"
  blitDecorations: aScreen x: x y: y clip: aRect [
    | r |
    r := ((Rect x: x y: y width: aScreen width height: aScreen height) intersect: aRect) intersect: self bounds.
    r isEmpty ifTrue: [^self].
    self clearDecorationsIn: r.
    aScreen isDecorating ifFalse: [^self].
    aScreen decorations do: [:e |
      self decorate: e first rect: ((e at: 2) translateX: x y: y) clip: (((e at: 3) translateX: x y: y) intersect: r) data: (e at: 4)]
  ]
  blitSlow: aScreen x: x y: y clip: aRect [
    | r src sw n |
    r := ((Rect x: x y: y width: aScreen width height: aScreen height) intersect: aRect) intersect: self bounds.
    r isEmpty ifTrue: [^self].
    src := aScreen cells. sw := aScreen width. n := r width.
    r y to: r bottom - 1 do: [:row | | d |
      d := row * width + r x + 1.
      cells primReplaceFrom: d to: d + n - 1 with: src startingAt: (row - y) * sw + (r x - x) + 1]
  ]
  "--- curseur matériel (affiché seulement si showCursor)"
  cursorX [ ^cursorX ]
  cursorY [ ^cursorY ]
  isCursorShown [ ^cursorOn ]
  cursorX: x y: y [ cursorX := x. cursorY := y ]
  showCursor [ cursorOn := true ]
  hideCursor [ cursorOn := false ]

  "--- texte (tests et débogage)"
  lineAt: y [
    | s n |
    s := WriteStream on: (String new: width).
    n := width.
    [n > 0 and: [(self charAtX: n - 1 y: y) = 32]] whileTrue: [n := n - 1].
    "la seconde cellule d'un caractère large (code 0) n'ajoute rien"
    0 to: n - 1 do: [:x | (self charAtX: x y: y) = 0 ifFalse: [self put: (self charAtX: x y: y) on: s]].
    ^s contents
  ]
  lines [ ^(0 to: height - 1) collect: [:y | self lineAt: y] ]
  "lignes jointes par des sauts de ligne, sans les lignes vides finales"
  text [
    | ls n s |
    ls := self lines.
    n := ls size.
    [n > 0 and: [(ls at: n) isEmpty]] whileTrue: [n := n - 1].
    s := WriteStream on: (String new: 256).
    1 to: n do: [:i | s nextPutAll: (ls at: i). i < n ifTrue: [s nl]].
    ^s contents
  ]
  put: code on: aStream [
    code < 128 ifTrue: [aStream nextPut: (Character value: code)] ifFalse: [aStream nextPutAll: (Utf8 encode: code)]
  ]

  "--- rendu : séquence ANSI des cellules modifiées ; `lastCells` = nombre de cellules émises"
  lastCells [ ^lastCells ]
  render [ ^self primRender ]
  "rend sur le terminal"
  show [ Transcript show: self render. Terminal flush ]
]

"Dessin dans un rectangle de l'écran : coordonnées relatives à `origin`, tout ce qui sort du
 rectangle `clip` (absolu) est ignoré."
Object subclass: Canvas [
  | screen ox oy clip |
  Canvas class >> on: aScreen [ ^self basicNew setScreen: aScreen x: 0 y: 0 clip: aScreen bounds ]
  setScreen: s x: x y: y clip: r [ screen := s. ox := x. oy := y. clip := r ]
  screen [ ^screen ]
  originX [ ^ox ]
  originY [ ^oy ]
  clip [ ^clip ]
  "taille visible à partir de l'origine"
  width [ ^(clip right - ox) max: 0 ]
  height [ ^(clip bottom - oy) max: 0 ]
  bounds [ ^Rect x: 0 y: 0 width: self width height: self height ]
  "sous-canevas pour le rectangle r (relatif) : origine en r, clip réduit"
  sub: r [
    | abs |
    abs := r translateX: ox y: oy.
    ^Canvas basicNew setScreen: screen x: abs x y: abs y clip: (abs intersect: clip)
  ]
  visibleX: x y: y [ ^clip containsX: x + ox y: y + oy ]

  atX: x y: y put: code attr: a [
    (self visibleX: x y: y) ifTrue: [screen atX: x + ox y: y + oy put: code attr: a]
  ]
  atX: x y: y char: aCharacter attr: a [ self atX: x y: y put: aCharacter value attr: a ]
  "écrit aString (UTF-8) ; renvoie la colonne qui suit le texte"
  text: aString x: x y: y attr: a [
    ^(screen text: aString x: x + ox y: y + oy attr: a clip: clip max: -1 pad: false) - ox
  ]
  text: aString x: x y: y [ ^self text: aString x: x y: y attr: 0 ]
  "vrai si l'écran note les décorations (écran natif) : les vues ne calculent leurs données qu'alors"
  isDecorating [ ^screen isDecorating ]
  "l'attribut a dans la police de l'interface, à l'écran natif seulement (le terminal garde ses
   attributs : rien ne change pour lui)"
  ui: a [ ^screen isDecorating ifTrue: [a bitOr: Attr ui] ifFalse: [a] ]
  system: a [ ^screen isDecorating ifTrue: [a bitOr: Attr system] ifFalse: [a] ]
  mark: a [ ^screen isDecorating ifTrue: [a bitOr: Attr mark] ifFalse: [a] ]
  "dessin en pixels du composant sur le rectangle r (local), pour l'écran natif ; rien au terminal"
  decorate: kind rect: r data: d [
    screen isDecorating ifTrue: [screen decorate: kind rect: (r translateX: ox y: oy) clip: clip data: d]
  ]
  "texte tronqué (… final) / complété par des blancs sur w colonnes"
  text: aString x: x y: y width: w attr: a [
    w > 0 ifTrue: [screen text: aString x: x + ox y: y + oy attr: a clip: clip max: w pad: true]
  ]
  fill: r code: code attr: a [
    | abs |
    abs := (r translateX: ox y: oy) intersect: clip.
    abs isEmpty ifFalse: [screen fill: abs code: code attr: a]
  ]
  fill: r attr: a [ self fill: r code: 32 attr: a ]
  "h rangées à partir de (x, y) : éléments arr[first..] (Array de chaînes) sur w colonnes, sans les
   skip premières colonnes ; l'élément d'indice mark prend l'attribut ma ; … final si e et tronqué"
  lines: arr from: first x: x y: y width: w height: h attr: a mark: mark markAttr: ma skip: skip ellipsis: e [
    (w > 0 and: [h > 0]) ifTrue: [
      screen primLines: arr from: first x: x + ox y: y + oy width: w height: h attr: a mark: mark markAttr: ma clip: clip skip: skip ellipsis: e]
  ]
  recolor: spans line: line attrs: attrs x: x y: y skip: skip width: w [
    (w > 0 and: [spans size > 1]) ifTrue: [
      screen primRecolor: spans line: line attrs: attrs x: x + ox y: y + oy skip: skip width: w clip: clip]
  ]
  clear: a [ self fill: self bounds attr: a ]
  hline: x y: y width: w code: code attr: a [ w > 0 ifTrue: [self fill: (Rect x: x y: y width: w height: 1) code: code attr: a] ]
  vline: x y: y height: h code: code attr: a [ h > 0 ifTrue: [self fill: (Rect x: x y: y width: 1 height: h) code: code attr: a] ]

  "cadres : #single ─│┌┐└┘, #double ═║╔╗╚╝, #rounded ╭╮╰╯, #heavy ━┃┏┓┗┛"
  Canvas class >> boxChars: style [
    style == #double ifTrue: [^#(9552 9553 9556 9559 9562 9565)].
    style == #rounded ifTrue: [^#(9472 9474 9581 9582 9584 9583)].
    style == #heavy ifTrue: [^#(9473 9475 9487 9491 9495 9499)].
    ^#(9472 9474 9484 9488 9492 9496)
  ]
  box: r attr: a [ self box: r style: #single attr: a ]
  box: r style: style attr: a [
    | b l t rr bb |
    (r width < 2 or: [r height < 2]) ifTrue: [^self].
    b := Canvas boxChars: style.
    l := r left. t := r top. rr := r right - 1. bb := r bottom - 1.
    self hline: l + 1 y: t width: r width - 2 code: (b at: 1) attr: a.
    self hline: l + 1 y: bb width: r width - 2 code: (b at: 1) attr: a.
    self vline: l y: t + 1 height: r height - 2 code: (b at: 2) attr: a.
    self vline: rr y: t + 1 height: r height - 2 code: (b at: 2) attr: a.
    self atX: l y: t put: (b at: 3) attr: a.
    self atX: rr y: t put: (b at: 4) attr: a.
    self atX: l y: bb put: (b at: 5) attr: a.
    self atX: rr y: bb put: (b at: 6) attr: a
  ]
  "cadre avec titre centré sur le bord haut"
  box: r style: style title: aString attr: a [
    | n w x0 |
    self box: r style: style attr: a.
    aString isEmpty ifTrue: [^self].
    w := r width - 4.
    w < 1 ifTrue: [^self].
    n := (Utf8 decode: aString) size min: w.
    x0 := r left + ((r width - n - 2) // 2).
    self text: ' ' x: x0 y: r top attr: a.
    self text: aString x: x0 + 1 y: r top width: n attr: a.
    self text: ' ' x: x0 + n + 1 y: r top attr: a
  ]
  "place le curseur matériel (s'il est visible dans le clip)"
  cursorX: x y: y [
    (self visibleX: x y: y)
      ifTrue: [screen cursorX: x + ox y: y + oy; showCursor]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Ansi Array Character Object OrderedCollection String Terminal Transcript Utf8 WriteStream"
