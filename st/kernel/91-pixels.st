"IHM native (design/ihm-native/PLAN.md, étape 1) : couleurs, images en pixels (Form), canevas en
 pixels (PixelCanvas), dommages (DamageList).
 Règle du rendu : on ne calcule pas de pixel en dessinant. Un rectangle plein, une trame, un trait
 sont des copies de lignes d'octets préparées une fois par couleur (copie par blocs de la VM,
 primReplaceFrom:to:with:startingAt:, qui accepte le recouvrement : memmove). Le calcul par pixel
 ne sert qu'à remplir des caches (glyphes, icônes : 91-raster.st, 91-fonts.st, 91-icons.st)."

"Les caches du rendu (lignes préparées, glyphes, icônes…), en un seul objet : une table par sorte,
 bornée. Les valeurs ne dépendent que de leur clé (des données pures) : le même cache sert l'hôte et
 les vats. Une sorte = deux tables : une petite table récente, remplacée à chaque ajout par une
 copie augmentée, et une grande, refaite (fusion) quand la récente a 64 entrées : un processus
 préempté au milieu ne laisse jamais une table à moitié agrandie (au pire une valeur est calculée
 deux fois), et remplir n entrées coûte n²/128 copies, pas n²/2."
Object subclass: PixelCache [
  | tables limits |
  Recent := 64.
  PixelCache class >> new [ ^self basicNew init ]
  init [ tables := Dictionary new. limits := Dictionary new ]
  "nombre d'entrées au-delà duquel une sorte est vidée (256 par défaut)"
  limit: n for: kind [ | d | d := Dictionary new. limits keysAndValuesDo: [:k :v | d at: k put: v]. d at: kind put: n. limits := d ]
  limitFor: kind [ ^limits at: kind ifAbsent: [256] ]
  "tout oublier (changement d'échelle de l'écran : polices, icônes et décorations à l'ancienne
   taille ne resserviront pas)"
  flush [ tables := Dictionary new ]
  at: key in: kind [
    | t |
    t := tables at: kind ifAbsent: [^nil].
    ^(t at: 2) at: key ifAbsent: [(t at: 1) at: key ifAbsent: [nil]]
  ]
  at: key in: kind put: value [
    | t main recent d |
    t := tables at: kind ifAbsent: [{Dictionary new. Dictionary new}].
    main := t at: 1. recent := t at: 2.
    main size + recent size >= (self limitFor: kind)
      ifTrue: [main := Dictionary new. recent := Dictionary new]
      ifFalse: [
        recent size < Recent
          ifTrue: [recent := self copyOf: recent]
          ifFalse: [
            main := self copyOf: main.
            recent keysAndValuesDo: [:k :v | main at: k put: v].
            recent := Dictionary new]].
    recent at: key put: value.
    d := self copyOf: tables.
    d at: kind put: {main. recent}.
    tables := d.
    ^value
  ]
  "à sa taille dès le départ, avec la place des entrées récentes qui y seront versées : sans
   agrandissements successifs pendant la copie"
  copyOf: aDictionary [ | d | d := Dictionary new: aDictionary size + Recent + 8. aDictionary keysAndValuesDo: [:k :v | d at: k put: v]. ^d ]
  at: key in: kind ifAbsentPut: aBlock [ ^(self at: key in: kind) ifNil: [self at: key in: kind put: aBlock value] ]
  sizeOf: kind [ | t | t := tables at: kind ifAbsent: [^0]. ^(t at: 1) size + (t at: 2) size ]
  kinds [ ^tables keys asSortedCollection: [:a :b | a <= b] ]
  flush: kind [ | d | d := Dictionary new. tables keysAndValuesDo: [:k :v | k = kind ifFalse: [d at: k put: v]]. tables := d ]
  flushAll [ tables := Dictionary new ]
]

"Couleur = entier 16rRRGGBB, toujours opaque (le thème Monolithe n'a pas de transparence). Les
 méthodes de classe préparent les lignes d'octets BGRA d'une couleur ou d'un motif, en cache."
Object subclass: Color [
  "le cache du rendu (constante : l'objet ne change pas, son contenu si)"
  Caches := PixelCache new limit: 64 for: #fonts; limit: 2048 for: #lines; limit: 1024 for: #icons; limit: 16 for: #faces; limit: 128 for: #decorations; yourself.
  "pixels d'une ligne préparée"
  RowPixels := 2048.
  "partagée par tous les domaines : des données pures, calculées de leur clé"
  Color class >> sharedVariables [ ^#(#Caches) ]
  Color class >> caches [ ^Caches ]

  Color class >> r: r g: g b: b [ ^(((r max: 0) min: 255) bitShift: 16) + (((g max: 0) min: 255) bitShift: 8) + ((b max: 0) min: 255) ]
  "'#ffcb00' ou 'ffcb00'"
  Color class >> hex: aString [
    | s |
    s := (aString notEmpty and: [aString first = $#]) ifTrue: [aString copyFrom: 2 to: aString size] ifFalse: [aString].
    s size = 6 ifFalse: [^self error: 'couleur : six chiffres hexadécimaux attendus'].
    ^Integer readFrom: s asUppercase radix: 16
  ]
  Color class >> red: c [ ^(c bitShift: -16) bitAnd: 255 ]
  Color class >> green: c [ ^(c bitShift: -8) bitAnd: 255 ]
  Color class >> blue: c [ ^c bitAnd: 255 ]
  "mélange : alpha 0 = a, 255 = b"
  Color class >> mix: a with: b alpha: k [
    | f |
    f := [:x :y | (x * (255 - k)) + (y * k) + 127 // 255].
    ^self r: (f value: (self red: a) value: (self red: b))
      g: (f value: (self green: a) value: (self green: b))
      b: (f value: (self blue: a) value: (self blue: b))
  ]
  "luminance perçue (0-255), pour choisir une encre lisible sur un fond"
  Color class >> luminance: c [ ^((self red: c) * 299) + ((self green: c) * 587) + ((self blue: c) * 114) // 1000 ]
  Color class >> printHex: c [
    | s |
    s := (c printString: 16) asLowercase.
    ^'#' , (String new: (6 - s size max: 0) withAll: $0) , s
  ]
  "les 4 octets d'un pixel (B G R 255)"
  Color class >> bytes: c [
    | b |
    b := ByteArray new: 4.
    b at: 1 put: (self blue: c); at: 2 put: (self green: c); at: 3 put: (self red: c); at: 4 put: 255.
    ^b
  ]
  "pixels d'une ligne préparée (largeur au-delà de laquelle on copie par morceaux)"
  Color class >> rowPixels [ ^RowPixels ]
  "ligne de RowPixels pixels d'une couleur"
  Color class >> row: c [ ^self patternRow: {c} ]
  "ligne d'un motif répété (Array de couleurs) : RowPixels + taille du motif pixels, pour pouvoir
   commencer à n'importe quelle phase du motif (startingAt: phase * 4 + 1)"
  Color class >> patternRow: colors [
    | key r |
    key := colors size = 1 ifTrue: [colors first] ifFalse: [colors].
    ^Caches at: key in: #rows ifAbsentPut: [self buildRow: colors]
  ]
  "le motif posé une fois, puis doublé par copies"
  Color class >> buildRow: colors [
    | n total r filled |
    n := colors size * 4.
    total := (RowPixels + colors size) * 4.
    r := ByteArray new: total.
    colors doWithIndex: [:c :i | r primReplaceFrom: i - 1 * 4 + 1 to: i * 4 with: (self bytes: c) startingAt: 1].
    filled := n.
    [filled < total] whileTrue: [ | k |
      k := filled min: total - filled.
      r primReplaceFrom: filled + 1 to: filled + k with: r startingAt: 1.
      filled := filled + k].
    ^r
  ]
]

"Ensemble de rectangles modifiés (coordonnées de l'image) : fusionne ce qui se touche, et au-delà de
 limit rectangles se réduit à leur enveloppe (un envoi de plus de pixels vaut mieux que mille petits)"
Object subclass: DamageList [
  | rects limit |
  DamageList class >> new [ ^self basicNew setLimit: 32 ]
  DamageList class >> limit: n [ ^self basicNew setLimit: n ]
  setLimit: n [ limit := n. rects := OrderedCollection new ]
  isEmpty [ ^rects isEmpty ]
  notEmpty [ ^rects notEmpty ]
  size [ ^rects size ]
  rects [ ^rects copy ]
  add: aRect [
    | r merged |
    aRect isEmpty ifTrue: [^self].
    r := aRect.
    "absorbe tout rectangle qui recoupe ou touche r, jusqu'à ce que plus rien ne bouge"
    [merged := false.
     rects copy do: [:q |
       (self touches: q and: r) ifTrue: [r := r merge: q. rects remove: q. merged := true]].
     merged] whileTrue.
    rects add: r.
    rects size > limit ifTrue: [r := self bounds. rects := OrderedCollection with: r]
  ]
  addAll: aCollection [ aCollection do: [:r | self add: r] ]
  touches: a and: b [
    ^a left <= b right and: [b left <= a right and: [a top <= b bottom and: [b top <= a bottom]]]
  ]
  bounds [
    | b |
    rects isEmpty ifTrue: [^Rect x: 0 y: 0 width: 0 height: 0].
    b := rects first.
    rects do: [:r | b := b merge: r].
    ^b
  ]
  "rend les rectangles et vide la liste"
  takeAll [ | r | r := rects. rects := OrderedCollection new. ^r asArray ]
  reset [ rects := OrderedCollection new ]
  printOn: aStream [ aStream nextPutAll: 'DamageList'; print: rects asArray ]
]

"Image en pixels : width × height, 4 octets par pixel (B G R x) dans un ByteArray, lignes contiguës.
 Toute écriture passe par ses méthodes, qui découpent aux bords et notent les dommages si on les suit
 (trackDamage)."
Object subclass: Form [
  | width height bits damage |
  Form class >> width: w height: h [ ^self basicNew setWidth: w height: h ]
  Form class >> width: w height: h color: c [ ^(self width: w height: h) fill: (Rect x: 0 y: 0 width: w height: h) color: c; yourself ]
  setWidth: w height: h [
    (w < 0 or: [h < 0]) ifTrue: [^self error: 'Form : taille négative'].
    width := w. height := h.
    bits := ByteArray new: w * h * 4
  ]
  width [ ^width ]
  height [ ^height ]
  bits [ ^bits ]
  stride [ ^width * 4 ]
  bounds [ ^Rect x: 0 y: 0 width: width height: height ]
  isEmpty [ ^width = 0 or: [height = 0] ]

  "--- dommages"
  trackDamage [ damage isNil ifTrue: [damage := DamageList new]. ^damage ]
  damage [ ^damage ]
  damaged: aRect [ damage isNil ifFalse: [damage add: (aRect intersect: self bounds)] ]
  damagedAll [ self damaged: self bounds ]

  "--- pixels un par un (lents : tests, sondes, pas le dessin)"
  pixelAtX: x y: y [
    | o |
    (x between: 0 and: width - 1) & (y between: 0 and: height - 1) ifFalse: [^nil].
    o := y * width + x * 4.
    ^((bits at: o + 3) bitShift: 16) + ((bits at: o + 2) bitShift: 8) + (bits at: o + 1)
  ]
  pixelAtX: x y: y put: c [
    (x between: 0 and: width - 1) & (y between: 0 and: height - 1) ifFalse: [^c].
    bits primReplaceFrom: y * width + x * 4 + 1 to: y * width + x * 4 + 4 with: (Color bytes: c) startingAt: 1.
    self damaged: (Rect x: x y: y width: 1 height: 1).
    ^c
  ]

  "--- remplissages : r en coordonnées de l'image, découpé aux bords"
  fill: r color: c [ ^self fill: r pattern: {c} phaseX: 0 phaseY: 0 ]
  "motif horizontal (Array de couleurs) répété ; ligne y décalée de y × phaseY pixels dans le motif,
   pour les trames (phaseY 1 sur un motif de 2 couleurs : damier)"
  fill: aRect pattern: colors phaseX: px phaseY: py [
    | r row n stride k |
    r := aRect intersect: self bounds.
    r isEmpty ifTrue: [^self].
    row := Color patternRow: colors.
    k := colors size.
    stride := width * 4.
    r top to: r bottom - 1 do: [:yy | | off x rest phase |
      phase := (r left + px + (yy * py)) \\ k.
      off := yy * stride + (r left * 4).
      x := 0. rest := r width.
      [rest > 0] whileTrue: [
        n := rest min: Color rowPixels.
        bits primReplaceFrom: off + (x * 4) + 1 to: off + (x + n * 4) with: row startingAt: (phase + x) \\ k * 4 + 1.
        x := x + n. rest := rest - n]].
    self damaged: r
  ]
  "damier 2 × 2 (trame du GEM) : a sur les pixels où x + y est pair"
  dither: aRect color: a color: b [ ^self fill: aRect pattern: {a. b} phaseX: 0 phaseY: 1 ]
  "une ligne sur every (la première en c) : rayures horizontales"
  stripes: aRect color: c every: every [
    | r |
    r := aRect intersect: self bounds.
    r top to: r bottom - 1 by: every do: [:yy | self fill: (Rect x: r left y: yy width: r width height: 1) color: c]
  ]

  "--- copies entre images (srcRect dans src, posé en x y dans self ; découpé des deux côtés).
   src peut être self : l'ordre des lignes suit le sens du déplacement (défilement)"
  copy: src rect: srcRect toX: x y: y [
    | s dx dy d srcStride dstStride n rows down sb so do |
    "le plus souvent (glyphes, lignes en cache) : tout tient des deux côtés, sans rectangle à couper"
    (src ~~ self and: [damage isNil]) ifTrue: [ | l t w h |
      l := srcRect left. t := srcRect top. w := srcRect width. h := srcRect height.
      ((l >= 0 and: [t >= 0]) and: [(l + w <= src width and: [t + h <= src height]) and: [(x >= 0 and: [y >= 0]) and: [x + w <= width and: [y + h <= height]]]])
        ifTrue: [^self copyBits: src left: l top: t width: w height: h toX: x y: y]].
    s := srcRect intersect: src bounds.
    "décalage dû à la découpe de la source"
    dx := x + (s left - srcRect left). dy := y + (s top - srcRect top).
    d := (Rect x: dx y: dy width: s width height: s height) intersect: self bounds.
    d isEmpty ifTrue: [^self].
    s := Rect x: s left + (d left - dx) y: s top + (d top - dy) width: d width height: d height.
    srcStride := src width * 4. dstStride := width * 4. n := d width * 4.
    down := src == self and: [d top > s top].
    "une copie par rangée, sans bloc ni produit par rangée : les décalages avancent d'une rangée
     (vers le haut quand la source est au-dessus dans la même image, pour ne pas écraser ce qui
     reste à copier)"
    sb := src bits. rows := d height.
    so := s top * srcStride + (s left * 4) + 1.
    do := d top * dstStride + (d left * 4) + 1.
    down ifTrue: [
      so := so + ((rows - 1) * srcStride). do := do + ((rows - 1) * dstStride).
      srcStride := 0 - srcStride. dstStride := 0 - dstStride].
    n := n - 1.
    [rows > 0] whileTrue: [
      bits primReplaceFrom: do to: do + n with: sb startingAt: so.
      so := so + srcStride. do := do + dstStride. rows := rows - 1].
    self damaged: d
  ]
  draw: src atX: x y: y [ ^self copy: src rect: src bounds toX: x y: y ]
  "toute src en (x, y) ; sans rectangle quand elle tient dans l'image et que rien ne note les dommages"
  drawWhole: src atX: x y: y [
    | w h |
    w := src width. h := src height.
    ((damage isNil and: [src ~~ self]) and: [(x >= 0 and: [y >= 0]) and: [x + w <= width and: [y + h <= height]]])
      ifTrue: [^self copyBits: src left: 0 top: 0 width: w height: h toX: x y: y].
    ^self copy: src rect: src bounds toX: x y: y
  ]
  "copie d'un rectangle de src déjà coupé aux deux images (src n'est pas self)"
  copyBits: src left: l top: t width: w height: h toX: x y: y [
    | srcStride dstStride n rows sb so do |
    (w <= 0 or: [h <= 0]) ifTrue: [^self].
    srcStride := src width * 4. dstStride := width * 4. n := w * 4 - 1.
    sb := src bits. rows := h.
    so := t * srcStride + (l * 4) + 1.
    do := y * dstStride + (x * 4) + 1.
    [rows > 0] whileTrue: [
      bits primReplaceFrom: do to: do + n with: sb startingAt: so.
      so := so + srcStride. do := do + dstStride. rows := rows - 1]
  ]
  "copie d'une partie, nouvelle image"
  copyRect: aRect [
    | r f |
    r := aRect intersect: self bounds.
    f := Form width: r width height: r height.
    f copy: self rect: r toX: 0 y: 0.
    ^f
  ]
  "déplace le contenu de aRect de dx dy, sans sortir de aRect (défilement) ; la bande découverte
   garde l'ancien contenu, à redessiner par l'appelant"
  scroll: aRect dx: dx dy: dy [
    | r src |
    r := aRect intersect: self bounds.
    src := (r translateX: 0 - dx y: 0 - dy) intersect: r.
    self copy: self rect: src toX: src left + dx y: src top + dy
  ]

  "--- comparaisons, mise au point"
  samePixelsAs: aForm [ ^width = aForm width and: [height = aForm height and: [bits = aForm bits]] ]
  "empreinte SHA-256 des pixels (hexadécimal) : tests du rendu"
  digest [ ^Sha256 hexDigestOf: bits ]
  "une lettre par pixel selon aDictionary (couleur -> Character), '?' pour une autre couleur"
  asciiWith: aDictionary [
    | s |
    s := WriteStream on: String new.
    0 to: height - 1 do: [:yy |
      0 to: width - 1 do: [:xx | s nextPut: (aDictionary at: (self pixelAtX: xx y: yy) ifAbsent: [$?])].
      yy < (height - 1) ifTrue: [s nextPut: Character lf]].
    ^s contents
  ]
  "couleurs présentes et leur nombre de pixels (Dictionary)"
  histogram [
    | d |
    d := Dictionary new.
    0 to: height - 1 do: [:yy | 0 to: width - 1 do: [:xx | | c | c := self pixelAtX: xx y: yy. d at: c put: (d at: c ifAbsent: [0]) + 1]].
    ^d
  ]
  printOn: aStream [ aStream nextPutAll: 'Form('; print: width; nextPut: $x; print: height; nextPut: $) ]
]

"Canevas en pixels sur une Form : origine (ox, oy) et rectangle de découpe en coordonnées de l'image ;
 les méthodes prennent des coordonnées locales (0, 0 = coin du canevas), comme Canvas pour les cellules"
Object subclass: PixelCanvas [
  | form ox oy clip |
  PixelCanvas class >> on: aForm [ ^self basicNew setForm: aForm x: 0 y: 0 clip: aForm bounds ]
  setForm: f x: x y: y clip: r [ form := f. ox := x. oy := y. clip := r ]
  form [ ^form ]
  originX [ ^ox ]
  originY [ ^oy ]
  clip [ ^clip ]
  width [ ^(clip right - ox) max: 0 ]
  height [ ^(clip bottom - oy) max: 0 ]
  bounds [ ^Rect x: 0 y: 0 width: self width height: self height ]
  isPixel [ ^true ]
  "sous-canevas : r en coordonnées locales ; découpe réduite à r"
  sub: r [
    ^PixelCanvas basicNew setForm: form x: ox + r x y: oy + r y
      clip: (clip intersect: (Rect x: ox + r x y: oy + r y width: r width height: r height))
  ]
  "rectangle local -> rectangle de l'image, découpé"
  toForm: r [ ^(r translateX: ox y: oy) intersect: clip ]
  visibleX: x y: y [ ^clip containsX: x + ox y: y + oy ]

  fill: r color: c [ form fill: (self toForm: r) color: c ]
  fillX: x y: y width: w height: h color: c [ self fill: (Rect x: x y: y width: w height: h) color: c ]
  clear: c [ self fill: self bounds color: c ]
  hline: x y: y width: w color: c [ self fill: (Rect x: x y: y width: w height: 1) color: c ]
  vline: x y: y height: h color: c [ self fill: (Rect x: x y: y width: 1 height: h) color: c ]
  "trait pointillé horizontal : on pixels en c, off pixels sautés (séparateurs du GEM)"
  "souligné ondulé (erreurs) : zigzag de 2 pixels de haut, période de 4"
  wavyX: x y: y width: w color: c [
    0 to: w - 1 do: [:i | self fillX: x + i y: y + ((i \\ 4) // 2) width: 1 height: 1 color: c]
  ]
  dashX: x y: y width: w on: on off: off color: c [
    | xx |
    xx := x.
    [xx < (x + w)] whileTrue: [self hline: xx y: y width: (on min: x + w - xx) color: c. xx := xx + on + off]
  ]
  "contour d'un pixel (ou n) à l'intérieur de r"
  frame: r color: c [ self frame: r color: c width: 1 ]
  frame: r color: c width: n [
    | k |
    k := n min: (r width min: r height) // 2 + 1.
    self fill: (r topRows: k) color: c.
    self fill: (r bottomRows: k) color: c.
    self fill: ((r leftColumns: k) withoutTop: k) color: c.
    self fill: ((r rightColumns: k) withoutTop: k) color: c
  ]
  "relief : light en haut et à gauche, dark en bas et à droite (1 pixel, à l'intérieur de r)"
  bevel: r light: light dark: dark [
    r isEmpty ifTrue: [^self].
    self fill: (r topRows: 1) color: light.
    self fill: ((r leftColumns: 1) withoutTop: 1) color: light.
    self fill: ((r bottomRows: 1) withoutLeft: 1) color: dark.
    self fill: (((r rightColumns: 1) withoutTop: 1) withoutBottom: 1) color: dark
  ]
  "trame 2 × 2 alignée sur l'image (deux fenêtres voisines se raccordent)"
  dither: r color: a color: b [ form dither: (self toForm: r) color: a color: b ]
  "motif de lignes : Array de couleurs répété, décalé de phaseY pixels par ligne"
  fill: r pattern: colors phaseY: py [ form fill: (self toForm: r) pattern: colors phaseX: 0 phaseY: py ]
  stripes: r color: c every: n [
    | f |
    f := self toForm: r.
    "la première rayure sur la première ligne de r, même si r est coupé en haut"
    f isEmpty ifTrue: [^self].
    (f top - (r top + oy)) \\ n = 0
      ifTrue: [form stripes: f color: c every: n]
      ifFalse: [form stripes: (f withoutTop: n - ((f top - (r top + oy)) \\ n)) color: c every: n]
  ]
  "pose une image (ou une partie srcRect) en x y local"
  draw: aForm atX: x y: y [
    | fx fy w h |
    "toute la Form dans la découpe (un glyphe dans sa ligne) : sans rectangle"
    fx := x + ox. fy := y + oy. w := aForm width. h := aForm height.
    ((fx >= clip left and: [fy >= clip top]) and: [fx + w <= clip right and: [fy + h <= clip bottom]])
      ifTrue: [^form drawWhole: aForm atX: fx y: fy].
    self draw: aForm rect: aForm bounds atX: x y: y
  ]
  draw: aForm rect: srcRect atX: x y: y [
    | d s |
    d := self toForm: (Rect x: x y: y width: srcRect width height: srcRect height).
    d isEmpty ifTrue: [^self].
    s := Rect x: srcRect left + (d left - (x + ox)) y: srcRect top + (d top - (y + oy)) width: d width height: d height.
    form copy: aForm rect: s toX: d left y: d top
  ]
  "défilement d'une zone locale"
  scroll: r dx: dx dy: dy [ form scroll: (self toForm: r) dx: dx dy: dy ]
  printOn: aStream [ aStream nextPutAll: 'PixelCanvas('; print: form; space; print: clip; nextPut: $) ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ByteArray Character Dictionary Integer Object OrderedCollection Rect Sha256 String WriteStream"
