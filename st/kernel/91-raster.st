"IHM native (design/ihm-native/PLAN.md, étape 2) : contours vectoriels (Path), rastérisation en
 virgule fixe (Rasterizer), couverture 8 bits (Coverage) et sa pose sur une Form.
 Le calcul par pixel n'a lieu qu'ici, pour remplir les caches des glyphes et des icônes (le dessin
 courant ne fait que copier : 91-pixels.st). Méthode : accumulation d'aire signée (font-rs) en
 1/256 de pixel ; chaque segment ajoute, cellule par cellule, la part de surface à sa gauche et à
 sa droite ; une somme courante par rangée donne la couverture."

"Erreur d'un contour ou d'une rastérisation (taille démesurée, trop de segments)"
Error subclass: RasterError [
  messageText [ ^super messageText ifNil: ['raster'] ]
]

"Contour : liste de sous-chemins, chacun une suite de points (flottants) ; courbes quadratiques et
 cubiques aplaties en segments à la construction (tolérance en pixels de l'espace du contour)"
Object subclass: Path [
  | contours current startX startY lastX lastY tolerance segments |
  MaxSegments := 200000.
  Path class >> new [ ^self basicNew init ]
  Path class >> tolerance: t [ ^self new tolerance: t ]
  Path class >> rectX: x y: y width: w height: h [ ^self new rectX: x y: y width: w height: h ]
  Path class >> ellipseX: x y: y width: w height: h [ ^self new ellipseX: x y: y width: w height: h ]
  init [ contours := OrderedCollection new. tolerance := 0.2. segments := 0 ]
  tolerance: t [ tolerance := t ]
  contours [ ^contours ]
  isEmpty [ ^contours isEmpty ]
  segmentCount [ ^segments ]

  moveTo: x y: y [
    self close.
    current := OrderedCollection new.
    current add: x asFloat; add: y asFloat.
    contours add: current.
    startX := lastX := x asFloat. startY := lastY := y asFloat
  ]
  lineTo: x y: y [
    current isNil ifTrue: [^self moveTo: x y: y].
    segments := segments + 1.
    segments > MaxSegments ifTrue: [^RasterError signal: 'contour : trop de segments'].
    current add: x asFloat; add: y asFloat.
    lastX := x asFloat. lastY := y asFloat
  ]
  "courbe quadratique (point de contrôle cx cy)"
  quadTo: cx y: cy x: x y: y [
    | dx dy dev n |
    current isNil ifTrue: [self moveTo: (lastX ifNil: [0]) y: (lastY ifNil: [0])].
    dx := lastX - (2.0 * cx) + x. dy := lastY - (2.0 * cy) + y.
    dev := ((dx * dx) + (dy * dy)) sqrt.
    n := ((dev / (8.0 * tolerance)) sqrt ceiling max: 1) min: 64.
    self quadFrom: lastX y: lastY cx: cx asFloat cy: cy asFloat x: x asFloat y: y asFloat steps: n
  ]
  quadFrom: x0 y: y0 cx: cx cy: cy x: x1 y: y1 steps: n [
    1 to: n do: [:i | | t u |
      t := i asFloat / n. u := 1.0 - t.
      self lineTo: (u * u * x0) + (2.0 * u * t * cx) + (t * t * x1) y: (u * u * y0) + (2.0 * u * t * cy) + (t * t * y1)]
  ]
  "courbe cubique (deux points de contrôle)"
  curveTo: c1x y: c1y c2x: c2x y: c2y x: x y: y [
    | d1x d1y d2x d2y dev n x0 y0 |
    current isNil ifTrue: [self moveTo: (lastX ifNil: [0]) y: (lastY ifNil: [0])].
    x0 := lastX. y0 := lastY.
    d1x := x0 - (2.0 * c1x) + c2x. d1y := y0 - (2.0 * c1y) + c2y.
    d2x := c1x - (2.0 * c2x) + x. d2y := c1y - (2.0 * c2y) + y.
    dev := ((d1x * d1x) + (d1y * d1y)) sqrt max: ((d2x * d2x) + (d2y * d2y)) sqrt.
    n := ((3.0 * dev / (4.0 * tolerance)) sqrt ceiling max: 1) min: 128.
    1 to: n do: [:i | | t u a b c d |
      t := i asFloat / n. u := 1.0 - t.
      a := u * u * u. b := 3.0 * u * u * t. c := 3.0 * u * t * t. d := t * t * t.
      self lineTo: (a * x0) + (b * c1x) + (c * c2x) + (d * x) y: (a * y0) + (b * c1y) + (c * c2y) + (d * y)]
  ]
  "ferme le sous-chemin courant (le remplissage le ferme de toute façon)"
  close [
    current isNil ifTrue: [^self].
    (lastX = startX and: [lastY = startY]) ifFalse: [self lineTo: startX y: startY].
    current := nil
  ]
  "formes simples (sens horaire en coordonnées écran) ; reverse: true pour un trou en non nul"
  rectX: x y: y width: w height: h [ ^self rectX: x y: y width: w height: h reverse: false ]
  rectX: x y: y width: w height: h reverse: rev [
    self moveTo: x y: y.
    rev
      ifTrue: [self lineTo: x y: y + h; lineTo: x + w y: y + h; lineTo: x + w y: y]
      ifFalse: [self lineTo: x + w y: y; lineTo: x + w y: y + h; lineTo: x y: y + h].
    self close
  ]
  ellipseX: x y: y width: w height: h [ ^self ellipseX: x y: y width: w height: h reverse: false ]
  ellipseX: x y: y width: w height: h reverse: rev [
    | cx cy rx ry k s |
    cx := x + (w / 2.0). cy := y + (h / 2.0). rx := w / 2.0. ry := h / 2.0. k := 0.5522847498.
    s := rev ifTrue: [-1.0] ifFalse: [1.0].
    self moveTo: cx + rx y: cy.
    self curveTo: cx + rx y: cy + (s * k * ry) c2x: cx + (k * rx) y: cy + (s * ry) x: cx y: cy + (s * ry).
    self curveTo: cx - (k * rx) y: cy + (s * ry) c2x: cx - rx y: cy + (s * k * ry) x: cx - rx y: cy.
    self curveTo: cx - rx y: cy - (s * k * ry) c2x: cx - (k * rx) y: cy - (s * ry) x: cx y: cy - (s * ry).
    self curveTo: cx + (k * rx) y: cy - (s * ry) c2x: cx + rx y: cy - (s * k * ry) x: cx + rx y: cy.
    self close
  ]
  "trait droit d'épaisseur w (bouts carrés, sans débord) : un quadrilatère"
  lineFromX: x0 y: y0 toX: x1 y: y1 width: w [
    | dx dy len nx ny |
    dx := x1 - x0. dy := y1 - y0.
    len := ((dx * dx) + (dy * dy)) sqrt.
    len = 0 ifTrue: [^self].
    nx := 0.0 - dy / len * w / 2.0. ny := dx / len * w / 2.0.
    self moveTo: x0 + nx y: y0 + ny; lineTo: x1 + nx y: y1 + ny; lineTo: x1 - nx y: y1 - ny; lineTo: x0 - nx y: y0 - ny; close
  ]
  "nouveau contour : x' = x * sx + tx, y' = y * sy + ty"
  scaleX: sx y: sy translateX: tx y: ty [
    | p |
    self close.
    p := Path new.
    contours do: [:c | | n |
      n := OrderedCollection new.
      1 to: c size by: 2 do: [:i | n add: (c at: i) * sx + tx; add: (c at: i + 1) * sy + ty].
      p addContour: n].
    ^p
  ]
  "points arrondis au pixel (lignes droites nettes à toute échelle : icônes)"
  snapped [
    | p |
    self close.
    p := Path new.
    contours do: [:c | p addContour: (c collect: [:v | v rounded asFloat])].
    ^p
  ]
  addContour: aCollection [ self close. contours add: aCollection. segments := segments + (aCollection size // 2) ]
  "rectangle englobant (flottants) : {minX. minY. maxX. maxY} ; nil si vide"
  bounds [
    | minX minY maxX maxY |
    contours do: [:c |
      1 to: c size by: 2 do: [:i |
        minX := minX isNil ifTrue: [c at: i] ifFalse: [minX min: (c at: i)].
        maxX := maxX isNil ifTrue: [c at: i] ifFalse: [maxX max: (c at: i)].
        minY := minY isNil ifTrue: [c at: i + 1] ifFalse: [minY min: (c at: i + 1)].
        maxY := maxY isNil ifTrue: [c at: i + 1] ifFalse: [maxY max: (c at: i + 1)]]].
    ^minX isNil ifTrue: [nil] ifFalse: [{minX. minY. maxX. maxY}]
  ]
  printOn: aStream [ aStream nextPutAll: 'Path('; print: contours size; nextPutAll: ' contours, '; print: segments; nextPutAll: ' segments)' ]
]

"Couverture 8 bits (0 = rien, 255 = plein) d'une grille width × height, et ses plages par rangée
 (Array de rangées, chacune un Array plat start len alpha …, alpha 0 omis) : on pose une couverture
 en copiant des morceaux de lignes, jamais pixel à pixel."
Object subclass: Coverage [
  | width height alphas runs |
  Coverage class >> width: w height: h alphas: aByteArray [ ^self basicNew setWidth: w height: h alphas: aByteArray ]
  setWidth: w height: h alphas: a [ width := w. height := h. alphas := a ]
  "plages déjà calculées (Rasterizer, au passage qui écrit les alphas) : mêmes valeurs que runs"
  setRuns: anArray [ runs := anArray ]
  width [ ^width ]
  height [ ^height ]
  alphas [ ^alphas ]
  alphaAtX: x y: y [ ^alphas at: y * width + x + 1 ]
  isBlank [ ^alphas allSatisfy: [:a | a = 0] ]
  "somme des alphas / 255 : l'aire couverte, en pixels"
  area [ ^(alphas inject: 0 into: [:acc :a | acc + a]) / 255.0 ]
  runs [
    runs isNil ifFalse: [^runs].
    runs := (0 to: height - 1) collect: [:y | | r x |
      r := OrderedCollection new. x := 0.
      [x < width] whileTrue: [ | a e |
        a := alphas at: y * width + x + 1. e := x + 1.
        [e < width and: [(alphas at: y * width + e + 1) = a]] whileTrue: [e := e + 1].
        a = 0 ifFalse: [r add: x; add: e - x; add: a].
        x := e].
      r asArray].
    ^runs
  ]
  "pose la couverture en x y de aForm : encre pleine par copies de ligne, bords par la table de
   composition encre / fond ; les pixels à 0 ne sont pas touchés (le fond est déjà là)"
  drawOn: aForm atX: x y: y ink: ink paper: paper [
    | lut row bits stride b fw fh |
    lut := Coverage lutInk: ink paper: paper.
    row := Color row: ink.
    bits := aForm bits. stride := aForm width * 4. fw := aForm width. fh := aForm height.
    self runs doWithIndex: [:r :i | | yy |
      yy := y + i - 1.
      (yy >= 0 and: [yy < fh]) ifTrue: [
        b := yy * stride.
        1 to: r size by: 3 do: [:k | | sx n a l rr |
          sx := x + (r at: k). n := r at: k + 1. a := r at: k + 2.
          l := sx max: 0. rr := (sx + n) min: fw.
          l < rr ifTrue: [
            a = 255
              ifTrue: [bits primReplaceFrom: b + (l * 4) + 1 to: b + (rr * 4) with: row startingAt: 1]
              ifFalse: [l to: rr - 1 do: [:px | bits primReplaceFrom: b + (px * 4) + 1 to: b + (px * 4) + 4 with: lut startingAt: a * 4 + 1]]]]]].
    aForm damaged: (Rect x: x y: y width: width height: height)
  ]
  "pose la couverture en couleur c sur ce qui est déjà dans aForm (couches d'une icône) : encre
   pleine par copies de ligne, bords mélangés pixel par pixel avec la couleur déjà là"
  blendOn: aForm atX: x y: y color: c [
    | row bits stride fw fh |
    row := Color row: c.
    bits := aForm bits. stride := aForm width * 4. fw := aForm width. fh := aForm height.
    self runs doWithIndex: [:r :i | | yy b |
      yy := y + i - 1.
      (yy >= 0 and: [yy < fh]) ifTrue: [
        b := yy * stride.
        1 to: r size by: 3 do: [:k | | sx n a l rr |
          sx := x + (r at: k). n := r at: k + 1. a := r at: k + 2.
          l := sx max: 0. rr := (sx + n) min: fw.
          l < rr ifTrue: [
            a = 255
              ifTrue: [bits primReplaceFrom: b + (l * 4) + 1 to: b + (rr * 4) with: row startingAt: 1]
              ifFalse: [l to: rr - 1 do: [:px | aForm pixelAtX: px y: yy put: (Color mix: (aForm pixelAtX: px y: yy) with: c alpha: a)]]]]]].
    aForm damaged: (Rect x: x y: y width: width height: height)
  ]
  "seuil à mi-hauteur : 0 ou 255 (rendu 1 bit, sans gris)"
  thresholded [ ^Coverage width: width height: height alphas: (alphas collect: [:a | a >= 128 ifTrue: [255] ifFalse: [0]]) ]
  "nouvelle Form : fond paper, couverture en ink"
  formInk: ink paper: paper [
    | f |
    f := Form width: width height: height color: paper.
    self drawOn: f atX: 0 y: 0 ink: ink paper: paper.
    ^f
  ]
  "table 256 pixels BGRA de paper (0) à ink (255), en cache par couple"
  Coverage class >> lutInk: ink paper: paper [
    ^Color caches at: (ink bitShift: 24) + paper in: #lut ifAbsentPut: [ | t |
      t := ByteArray new: 1024.
      0 to: 255 do: [:a | t primReplaceFrom: a * 4 + 1 to: a * 4 + 4 with: (Color bytes: (Color mix: paper with: ink alpha: a)) startingAt: 1].
      t]
  ]
  "dessin en caractères (' ' . + # selon l'alpha) pour la mise au point et les tests"
  ascii [
    | s |
    s := WriteStream on: String new.
    0 to: height - 1 do: [:y |
      0 to: width - 1 do: [:x | | a |
        a := self alphaAtX: x y: y.
        s nextPut: (a = 0 ifTrue: [$ ] ifFalse: [a < 96 ifTrue: [$.] ifFalse: [a < 192 ifTrue: [$+] ifFalse: [$#]]])].
      y < (height - 1) ifTrue: [s nextPut: Character lf]].
    ^s contents
  ]
  printOn: aStream [ aStream nextPutAll: 'Coverage('; print: width; nextPut: $x; print: height; nextPut: $) ]
]

"Rastériseur : contour -> Coverage, règle non nulle (par défaut) ou pair-impair"
Object subclass: Rasterizer [
  MaxPixels := 4194304.
  Rasterizer class >> coverageOf: aPath width: w height: h [ ^self coverageOf: aPath width: w height: h rule: #nonzero ]
  Rasterizer class >> coverageOf: aPath width: w height: h rule: rule [
    | acc out even rows |
    (w < 0 or: [h < 0]) ifTrue: [^RasterError signal: 'raster : taille négative'].
    w * h > MaxPixels ifTrue: [^RasterError signal: 'raster : trop grand'].
    acc := Array new: (w + 2) * h withAll: 0.
    aPath close.
    aPath contours do: [:c | | n |
      n := c size // 2.
      n >= 2 ifTrue: [
        1 to: n do: [:i | | j |
          j := i \\ n + 1.
          self accumulate: acc w: w h: h
            x0: ((c at: 2 * i - 1) * 256.0) rounded y0: ((c at: 2 * i) * 256.0) rounded
            x1: ((c at: 2 * j - 1) * 256.0) rounded y1: ((c at: 2 * j) * 256.0) rounded]]].
    "somme des cases de chaque rangée : la plupart sont à 0 (seules les cellules des bords reçoivent
     quelque chose), la valeur ne change alors pas ; les pixels à 0 restent ceux du ByteArray neuf.
     Contrôles en ligne (ifTrue:), sans envoi par pixel : c'est la boucle la plus chaude du rendu"
    out := ByteArray new: w * h.
    rows := Array new: h.
    even := rule == #evenOdd.
    "les plages (Coverage>>runs) viennent au même passage : une plage ne change qu'avec la somme"
    0 to: h - 1 do: [:y | | sum base o a r start |
      sum := 0. a := 0. base := y * (w + 2). o := y * w. r := OrderedCollection new. start := 0.
      1 to: w do: [:x | | d |
        d := acc at: base + x.
        d = 0 ifFalse: [ | m n |
          sum := sum + d.
          m := sum < 0 ifTrue: [0 - sum] ifFalse: [sum].
          even
            ifTrue: [m := m \\ 131072. m > 65536 ifTrue: [m := 131072 - m]]
            ifFalse: [m > 65536 ifTrue: [m := 65536]].
          n := m * 255 + 32768 bitShift: -16.
          n = a ifFalse: [
            a = 0 ifFalse: [r add: start; add: x - 1 - start; add: a].
            start := x - 1. a := n]].
        a = 0 ifFalse: [out at: o + x put: a]].
      a = 0 ifFalse: [r add: start; add: w - start; add: a].
      rows at: y + 1 put: r asArray].
    ^(Coverage width: w height: h alphas: out) setRuns: rows
  ]
  "segment en 1/256 de pixel ; seules les rangées 0..h-1 comptent"
  Rasterizer class >> accumulate: acc w: w h: h x0: ax0 y0: ay0 x1: ax1 y1: ay1 [
    | dir x0 y0 x1 y1 dx dy yi ytop ybot ylim |
    ay0 = ay1 ifTrue: [^self].
    ay0 < ay1
      ifTrue: [dir := 1. x0 := ax0. y0 := ay0. x1 := ax1. y1 := ay1]
      ifFalse: [dir := -1. x0 := ax1. y0 := ay1. x1 := ax0. y1 := ay0].
    dx := x1 - x0. dy := y1 - y0.
    ylim := h bitShift: 8.
    yi := (y0 max: 0) bitShift: -8.
    [ytop := (yi bitShift: 8) max: y0.
     ybot := ((yi + 1) bitShift: 8) min: y1.
     ytop < ybot and: [ytop < ylim]] whileTrue: [ | xa xb |
      xa := x0 + (dx * (ytop - y0) // dy).
      xb := x0 + (dx * (ybot - y0) // dy).
      self row: acc base: yi * (w + 2) w: w xa: xa xb: xb d: (ybot - ytop) * dir.
      yi := yi + 1]
  ]
  "la part d'un segment dans une rangée (xa, xb en 1/256 ; d = hauteur signée en 1/256), découpée
   aux bords des cellules ; le dernier morceau reçoit le reste (aucune aire perdue à l'arrondi)"
  Rasterizer class >> row: acc base: base w: w xa: xa xb: xb d: d [
    | lo hi c0 c1 given |
    lo := xa min: xb. hi := xa max: xb.
    "à gauche de l'image : tout compte dans la première colonne ; à droite : rien de visible"
    hi <= 0 ifTrue: [^self cell: acc base: base w: w col: 0 mid: 0 d: d].
    lo < 0 ifTrue: [
      self cell: acc base: base w: w col: 0 mid: 0 d: d * (0 - lo) // (hi - lo).
      ^self row: acc base: base w: w xa: 0 xb: hi d: d - (d * (0 - lo) // (hi - lo))].
    c0 := lo bitShift: -8. c1 := (hi - 1 max: lo) bitShift: -8.
    c0 = c1 ifTrue: [^self cell: acc base: base w: w col: c0 mid: (lo + hi) // 2 - (c0 bitShift: 8) d: d].
    given := 0.
    c0 to: c1 do: [:c | | l r part |
      l := lo max: (c bitShift: 8). r := hi min: ((c + 1) bitShift: 8).
      part := c = c1 ifTrue: [d - given] ifFalse: [d * (r - l) // (hi - lo)].
      given := given + part.
      self cell: acc base: base w: w col: c mid: (l + r) // 2 - (c bitShift: 8) d: part]
  ]
  "une cellule : d × (256 - milieu) dans la colonne, d × milieu dans la suivante (unités 1/65536)"
  Rasterizer class >> cell: acc base: base w: w col: c mid: m d: d [
    c > w ifTrue: [^self].
    acc at: base + c + 1 put: (acc at: base + c + 1) + (d * (256 - m)).
    c < (w + 1) ifTrue: [acc at: base + c + 2 put: (acc at: base + c + 2) + (d * m)]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ByteArray Character Color Error Form Object OrderedCollection Rect String WriteStream"
