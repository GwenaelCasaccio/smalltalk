"IHM native (design/ihm-native/PLAN.md, étape 3) : polices vectorielles en Smalltalk.
 FontFace lit un fichier TrueType (glyf) ou OpenType CFF (charstrings Type 2) : tables head, hhea,
 maxp, cmap (formats 4 et 12), loca, glyf (glyphes composés compris), CFF, hmtx, OS/2, post, kern.
 Octets non fiables (une police peut venir de l'utilisateur) : chaque taille et chaque décalage est
 borné par ce qui reste à lire, une erreur est une FontError, jamais une autre Error.
 Font = une face à une taille en pixels : métriques calées (ligne de base et hauteur d'x sur un
 pixel, sans hinting des glyphes), glyphes rastérisés (91-raster.st) gardés dans Color caches.
 Polices embarquées (st/fonts/, op Sys RESOURCE) : Fonts named: #sans size: 13."

"Police illisible : tronquée, décalage hors du fichier, format non pris en charge"
Error subclass: FontError [
  messageText [ ^super messageText ifNil: ['police illisible'] ]
]

"Lecture bornée d'octets big-endian (décalages à partir de 0)"
Object subclass: FontBytes [
  | bytes |
  FontBytes class >> on: aByteArray [ ^self basicNew setBytes: aByteArray ]
  setBytes: b [ bytes := b ]
  bytes [ ^bytes ]
  size [ ^bytes size ]
  check: off size: n [
    (off < 0 or: [n < 0 or: [off + n > bytes size]]) ifTrue: [^FontError signal: 'police : lecture hors du fichier (' , off printString , ')']
  ]
  u8: off [ self check: off size: 1. ^bytes at: off + 1 ]
  u16: off [ self check: off size: 2. ^((bytes at: off + 1) bitShift: 8) + (bytes at: off + 2) ]
  s16: off [ | v | v := self u16: off. ^v >= 32768 ifTrue: [v - 65536] ifFalse: [v] ]
  u24: off [ self check: off size: 3. ^((bytes at: off + 1) bitShift: 16) + ((bytes at: off + 2) bitShift: 8) + (bytes at: off + 3) ]
  u32: off [ self check: off size: 4. ^((bytes at: off + 1) bitShift: 24) + ((bytes at: off + 2) bitShift: 16) + ((bytes at: off + 3) bitShift: 8) + (bytes at: off + 4) ]
  s32: off [ | v | v := self u32: off. ^v >= 2147483648 ifTrue: [v - 4294967296] ifFalse: [v] ]
  "entier de n octets (1 à 4 : décalages du CFF)"
  uint: n at: off [
    n = 1 ifTrue: [^self u8: off]. n = 2 ifTrue: [^self u16: off].
    n = 3 ifTrue: [^self u24: off]. n = 4 ifTrue: [^self u32: off].
    ^FontError signal: 'police : taille de décalage ' , n printString
  ]
  tag: off [ | s | self check: off size: 4. s := String new: 4. 1 to: 4 do: [:i | s at: i put: (Character value: (bytes at: off + i))]. ^s ]
]

"Une police lue : tables, correspondance caractère -> glyphe, contours en unités de la police
 (y vers le haut), avances. Les contours sont lus à la demande et gardés."
Object subclass: FontFace [
  | data name tables unitsPerEm numGlyphs locFormat ascender descender lineGap numHMetrics
    cmapFormat cmapOffset cmapLength xHeight capHeight fixedPitch kernOffset kernPairs cff outlines |
  MaxComponents := 64.
  MaxDepth := 8.
  MaxPoints := 65536.
  FontFace class >> fromBytes: aByteArrayOrString [ ^self fromBytes: aByteArrayOrString name: 'police' ]
  FontFace class >> fromBytes: aByteArrayOrString name: aString [
    | b |
    aByteArrayOrString isString
      ifTrue: [b := ByteArray new: aByteArrayOrString size. b primReplaceFrom: 1 to: b size with: aByteArrayOrString startingAt: 1]
      ifFalse: [b := aByteArrayOrString].
    ^self basicNew setData: (FontBytes on: b) name: aString
  ]
  setData: d name: n [
    data := d. name := n. outlines := Dictionary new.
    self readDirectory; readHead; readMetrics; readCmap; readOptional.
    (tables includesKey: 'CFF ')
      ifTrue: [cff := CffOutlines on: data at: (self tableOffset: 'CFF ') size: (self tableLength: 'CFF ')]
      ifFalse: [(tables includesKey: 'glyf') & (tables includesKey: 'loca') ifFalse: [^FontError signal: 'police : ni glyf ni CFF']]
  ]
  name [ ^name ]
  unitsPerEm [ ^unitsPerEm ]
  numGlyphs [ ^numGlyphs ]
  ascender [ ^ascender ]
  descender [ ^descender ]
  lineGap [ ^lineGap ]
  xHeight [ ^xHeight ]
  capHeight [ ^capHeight ]
  isFixedPitch [ ^fixedPitch ]
  isCff [ ^cff notNil ]
  tableTags [ ^tables keys asSortedCollection asArray ]
  tableOffset: tag [ ^(tables at: tag ifAbsent: [^FontError signal: 'police : table ' , tag , ' absente']) first ]
  tableLength: tag [ ^(tables at: tag ifAbsent: [^FontError signal: 'police : table ' , tag , ' absente']) last ]

  readDirectory [
    | v n |
    v := data u32: 0.
    (v = 16r00010000 or: [v = 16r4F54544F or: [v = 16r74727565]]) ifFalse: [^FontError signal: 'police : ni TrueType ni OpenType'].
    n := data u16: 4.
    data check: 12 size: n * 16.
    tables := Dictionary new.
    0 to: n - 1 do: [:i | | r off len |
      r := 12 + (i * 16).
      off := data u32: r + 8. len := data u32: r + 12.
      data check: off size: len.
      tables at: (data tag: r) put: {off. len}]
  ]
  readHead [
    | h |
    h := self tableOffset: 'head'.
    data check: h size: 54.
    unitsPerEm := data u16: h + 18.
    (unitsPerEm between: 16 and: 16384) ifFalse: [^FontError signal: 'police : unitsPerEm'].
    locFormat := data s16: h + 50.
    numGlyphs := data u16: (self tableOffset: 'maxp') + 4.
    numGlyphs = 0 ifTrue: [^FontError signal: 'police : aucun glyphe']
  ]
  readMetrics [
    | h m |
    h := self tableOffset: 'hhea'.
    data check: h size: 36.
    ascender := data s16: h + 4. descender := data s16: h + 6. lineGap := data s16: h + 8.
    numHMetrics := data u16: h + 34.
    m := self tableLength: 'hmtx'.
    (numHMetrics = 0 or: [numHMetrics * 4 > m]) ifTrue: [^FontError signal: 'police : hmtx']
  ]
  "sous-table préférée : Unicode complet (format 12), sinon BMP (format 4)"
  readCmap [
    | c n best bestRank |
    c := self tableOffset: 'cmap'.
    n := data u16: c + 2.
    data check: c + 4 size: n * 8.
    bestRank := 0.
    0 to: n - 1 do: [:i | | pid eid off fmt rank |
      pid := data u16: c + 4 + (i * 8). eid := data u16: c + 6 + (i * 8).
      off := c + (data u32: c + 8 + (i * 8)).
      fmt := data u16: off.
      rank := 0.
      fmt = 12 ifTrue: [(pid = 0 or: [pid = 3 and: [eid = 10]]) ifTrue: [rank := 3]].
      fmt = 4 ifTrue: [(pid = 0 or: [pid = 3 and: [eid = 1]]) ifTrue: [rank := 2]].
      rank > bestRank ifTrue: [bestRank := rank. best := off. cmapFormat := fmt]].
    best isNil ifTrue: [^FontError signal: 'police : pas de cmap Unicode'].
    cmapOffset := best.
    cmapLength := cmapFormat = 12 ifTrue: [data u32: best + 4] ifFalse: [data u16: best + 2].
    data check: best size: cmapLength
  ]
  readOptional [
    | o p |
    fixedPitch := false.
    (tables includesKey: 'post') ifTrue: [
      p := self tableOffset: 'post'.
      (self tableLength: 'post') >= 16 ifTrue: [fixedPitch := (data u32: p + 12) ~= 0]].
    (tables includesKey: 'OS/2') ifTrue: [
      o := self tableOffset: 'OS/2'.
      ((data u16: o) >= 2 and: [(self tableLength: 'OS/2') >= 90]) ifTrue: [
        xHeight := data s16: o + 86. capHeight := data s16: o + 88]].
    (xHeight isNil or: [xHeight <= 0]) ifTrue: [xHeight := unitsPerEm // 2].
    (capHeight isNil or: [capHeight <= 0]) ifTrue: [capHeight := ascender].
    (tables includesKey: 'kern') ifTrue: [self readKern]
  ]
  "kern version 0, première sous-table au format 0 (paires horizontales)"
  readKern [
    | k n sub |
    k := self tableOffset: 'kern'.
    ((data u16: k) = 0 and: [(data u16: k + 2) > 0]) ifFalse: [^self].
    sub := k + 4.
    ((data u16: sub + 4) bitShift: -8) = 0 ifFalse: [^self].
    n := data u16: sub + 6.
    data check: sub + 14 size: n * 6.
    kernOffset := sub + 14. kernPairs := n
  ]

  "glyphe du point de code cp (0 = .notdef s'il manque)"
  glyphFor: cp [
    | g |
    g := cmapFormat = 12 ifTrue: [self cmap12: cp] ifFalse: [self cmap4: cp].
    ^(g between: 0 and: numGlyphs - 1) ifTrue: [g] ifFalse: [0]
  ]
  cmap4: cp [
    | segX2 ends lo hi seg start delta ro roPos g |
    cp > 65535 ifTrue: [^0].
    segX2 := data u16: cmapOffset + 6.
    (segX2 * 4 + 16 > cmapLength) ifTrue: [^FontError signal: 'police : cmap 4'].
    ends := cmapOffset + 14.
    lo := 0. hi := segX2 // 2 - 1.
    [lo < hi] whileTrue: [ | mid |
      mid := (lo + hi) // 2.
      (data u16: ends + (mid * 2)) < cp ifTrue: [lo := mid + 1] ifFalse: [hi := mid]].
    seg := lo.
    (segX2 = 0 or: [(data u16: ends + (seg * 2)) < cp]) ifTrue: [^0].
    start := data u16: ends + segX2 + 2 + (seg * 2).
    cp < start ifTrue: [^0].
    delta := data u16: ends + (segX2 * 2) + 2 + (seg * 2).
    roPos := ends + (segX2 * 3) + 2 + (seg * 2).
    ro := data u16: roPos.
    ro = 0 ifTrue: [^(cp + delta) \\ 65536].
    g := data u16: roPos + ro + ((cp - start) * 2).
    ^g = 0 ifTrue: [0] ifFalse: [(g + delta) \\ 65536]
  ]
  cmap12: cp [
    | n lo hi base |
    n := data u32: cmapOffset + 12.
    n * 12 + 16 > cmapLength ifTrue: [^FontError signal: 'police : cmap 12'].
    base := cmapOffset + 16.
    lo := 0. hi := n - 1.
    [lo <= hi] whileTrue: [ | mid s e |
      mid := (lo + hi) // 2.
      s := data u32: base + (mid * 12). e := data u32: base + (mid * 12) + 4.
      cp < s ifTrue: [hi := mid - 1] ifFalse: [
        cp > e ifTrue: [lo := mid + 1] ifFalse: [^(data u32: base + (mid * 12) + 8) + cp - s]]].
    ^0
  ]
  "avance en unités de la police"
  advanceOf: g [
    | h |
    h := self tableOffset: 'hmtx'.
    ^data u16: h + ((g min: numHMetrics - 1) * 4)
  ]
  "crénage de la paire (unités) ; 0 sans table kern"
  kernBetween: left and: right [
    | key lo hi |
    kernPairs isNil ifTrue: [^0].
    key := (left bitShift: 16) + right.
    lo := 0. hi := kernPairs - 1.
    [lo <= hi] whileTrue: [ | mid k |
      mid := (lo + hi) // 2.
      k := data u32: kernOffset + (mid * 6).
      k = key ifTrue: [^data s16: kernOffset + (mid * 6) + 4].
      k < key ifTrue: [lo := mid + 1] ifFalse: [hi := mid - 1]].
    ^0
  ]

  "contour du glyphe g : Array de commandes {#m x y} {#l x y} {#q cx cy x y} {#c x1 y1 x2 y2 x y}"
  outlineOf: g [
    (g between: 0 and: numGlyphs - 1) ifFalse: [^FontError signal: 'police : glyphe ' , g printString].
    ^outlines at: g ifAbsent: [ | o |
      o := cff isNil ifTrue: [self glyfOutline: g depth: 0] ifFalse: [cff outlineOf: g].
      outlines at: g put: o.
      o]
  ]
  "rectangle englobant {xMin. yMin. xMax. yMax} en unités, ou nil (glyphe vide)"
  boundsOf: g [
    | minX minY maxX maxY |
    (self outlineOf: g) do: [:cmd |
      2 to: cmd size by: 2 do: [:i | | x y |
        x := cmd at: i. y := cmd at: i + 1.
        minX := minX isNil ifTrue: [x] ifFalse: [minX min: x]. maxX := maxX isNil ifTrue: [x] ifFalse: [maxX max: x].
        minY := minY isNil ifTrue: [y] ifFalse: [minY min: y]. maxY := maxY isNil ifTrue: [y] ifFalse: [maxY max: y]]].
    ^minX isNil ifTrue: [nil] ifFalse: [{minX. minY. maxX. maxY}]
  ]
  glyfOffsetOf: g [
    | l a b |
    l := self tableOffset: 'loca'.
    locFormat = 0
      ifTrue: [a := (data u16: l + (g * 2)) * 2. b := (data u16: l + (g * 2) + 2) * 2]
      ifFalse: [a := data u32: l + (g * 4). b := data u32: l + (g * 4) + 4].
    b < a ifTrue: [^FontError signal: 'police : loca'].
    b > (self tableLength: 'glyf') ifTrue: [^FontError signal: 'police : glyf'].
    ^{(self tableOffset: 'glyf') + a. b - a}
  ]
  glyfOutline: g depth: depth [
    | loc off n |
    depth > MaxDepth ifTrue: [^FontError signal: 'police : composition trop profonde'].
    loc := self glyfOffsetOf: g.
    loc last = 0 ifTrue: [^#()].
    off := loc first.
    data check: off size: (loc last min: 10).
    n := data s16: off.
    ^n >= 0
      ifTrue: [self simpleGlyph: off + 10 contours: n end: off + loc last]
      ifFalse: [self compositeGlyph: off + 10 end: off + loc last depth: depth]
  ]
  simpleGlyph: start contours: n end: end [
    | p npts ends flags xs ys x y cmds last |
    n = 0 ifTrue: [^#()].
    data check: start size: n * 2 + 2.
    ends := (0 to: n - 1) collect: [:i | data u16: start + (i * 2)].
    last := -1.
    ends do: [:e | e <= last ifTrue: [^FontError signal: 'police : contours']. last := e].
    npts := ends last + 1.
    p := start + (n * 2).
    p := p + 2 + (data u16: p).
    npts > (end - p) ifTrue: [^FontError signal: 'police : trop de points'].
    flags := ByteArray new: npts.
    [ | i | i := 1.
      [i <= npts] whileTrue: [ | f r |
        f := data u8: p. p := p + 1.
        flags at: i put: f. i := i + 1.
        (f bitAnd: 8) = 0 ifFalse: [
          r := data u8: p. p := p + 1.
          r timesRepeat: [i <= npts ifTrue: [flags at: i put: f]. i := i + 1]]]] value.
    xs := Array new: npts. ys := Array new: npts.
    x := 0.
    1 to: npts do: [:i | | f |
      f := flags at: i.
      (f bitAnd: 2) = 0
        ifTrue: [(f bitAnd: 16) = 0 ifTrue: [x := x + (data s16: p). p := p + 2]]
        ifFalse: [x := (f bitAnd: 16) = 0 ifTrue: [x - (data u8: p)] ifFalse: [x + (data u8: p)]. p := p + 1].
      xs at: i put: x].
    y := 0.
    1 to: npts do: [:i | | f |
      f := flags at: i.
      (f bitAnd: 4) = 0
        ifTrue: [(f bitAnd: 32) = 0 ifTrue: [y := y + (data s16: p). p := p + 2]]
        ifFalse: [y := (f bitAnd: 32) = 0 ifTrue: [y - (data u8: p)] ifFalse: [y + (data u8: p)]. p := p + 1].
      ys at: i put: y].
    p > end ifTrue: [^FontError signal: 'police : glyphe tronqué'].
    cmds := OrderedCollection new.
    last := 0.
    ends do: [:e |
      self quadContour: ((last + 1 to: e + 1) collect: [:i | {xs at: i. ys at: i. ((flags at: i) bitAnd: 1) = 1}]) into: cmds.
      last := e + 1].
    ^cmds asArray
  ]
  "points {x y surLaCourbe} d'un contour quadratique -> commandes (points hors courbe consécutifs :
   milieu implicite)"
  quadContour: pts into: cmds [
    | n startIdx sx sy cx cy pending |
    n := pts size.
    n = 0 ifTrue: [^self].
    startIdx := (1 to: n) detect: [:i | (pts at: i) last] ifNone: [nil].
    startIdx isNil
      ifTrue: [sx := ((pts at: 1) first + (pts at: n) first) / 2. sy := ((pts at: 1) at: 2) + ((pts at: n) at: 2) / 2. startIdx := 0]
      ifFalse: [sx := (pts at: startIdx) first. sy := (pts at: startIdx) at: 2].
    cmds add: {#m. sx. sy}.
    "point de contrôle en attente : lu seulement quand pending est vrai"
    pending := false. cx := 0. cy := 0.
    1 to: n do: [:k | | pt px py |
      pt := pts at: (startIdx + k - 1) \\ n + 1.
      px := pt first. py := pt at: 2.
      pt last
        ifTrue: [pending ifTrue: [cmds add: {#q. cx. cy. px. py}. pending := false] ifFalse: [cmds add: {#l. px. py}]]
        ifFalse: [
          pending ifTrue: [cmds add: {#q. cx. cy. cx + px / 2. cy + py / 2}].
          cx := px. cy := py. pending := true]].
    "départ au milieu de deux points hors courbe : le tour finit hors du départ ; sinon il y revient"
    startIdx = 0 ifTrue: [pending ifTrue: [cmds add: {#q. cx. cy. sx. sy}] ifFalse: [cmds add: {#l. sx. sy}]]
  ]
  compositeGlyph: start end: end depth: depth [
    | p more cmds count |
    p := start. more := true. cmds := OrderedCollection new. count := 0.
    [more] whileTrue: [ | flags g dx dy a b c d sub |
      count := count + 1.
      count > MaxComponents ifTrue: [^FontError signal: 'police : trop de composants'].
      p + 4 > end ifTrue: [^FontError signal: 'police : composant tronqué'].
      flags := data u16: p. g := data u16: p + 2. p := p + 4.
      (flags bitAnd: 1) = 0
        ifTrue: [dx := (data u8: p). dy := (data u8: p + 1). dx > 127 ifTrue: [dx := dx - 256]. dy > 127 ifTrue: [dy := dy - 256]. p := p + 2]
        ifFalse: [dx := data s16: p. dy := data s16: p + 2. p := p + 4].
      (flags bitAnd: 2) = 0 ifTrue: [dx := 0. dy := 0].
      a := 1. b := 0. c := 0. d := 1.
      (flags bitAnd: 8) = 0 ifFalse: [a := d := (data s16: p) / 16384. p := p + 2].
      (flags bitAnd: 64) = 0 ifFalse: [a := (data s16: p) / 16384. d := (data s16: p + 2) / 16384. p := p + 4].
      (flags bitAnd: 128) = 0 ifFalse: [a := (data s16: p) / 16384. b := (data s16: p + 2) / 16384. c := (data s16: p + 4) / 16384. d := (data s16: p + 6) / 16384. p := p + 8].
      p > end ifTrue: [^FontError signal: 'police : composant tronqué'].
      (g between: 0 and: numGlyphs - 1) ifFalse: [^FontError signal: 'police : composant ' , g printString].
      sub := self glyfOutline: g depth: depth + 1.
      sub do: [:cmd | | t |
        t := cmd copy.
        2 to: t size by: 2 do: [:i | | x y |
          x := cmd at: i. y := cmd at: i + 1.
          t at: i put: (a * x) + (c * y) + dx. t at: i + 1 put: (b * x) + (d * y) + dy].
        cmds add: t].
      cmds size > MaxPoints ifTrue: [^FontError signal: 'police : trop de points'].
      more := (flags bitAnd: 32) ~= 0].
    ^cmds asArray
  ]

  "contour du glyphe g en pixels : x' = ox + x * sx, y' = oy - y * sy (y vers le bas)"
  "contour du glyphe g à l'échelle sx sy (entiers ou fractions : taille / unités par em), origine
   ox oy. Path prend chaque coordonnée en flottant (asFloat) : pour une coordonnée entière, la valeur
   exacte ox + c × sx est calculée en une division flottante d'entiers, (ox × d + c × n) / d, qui
   rend le même flottant que la Fraction réduite convertie (la division flottante est correctement
   arrondie, la fraction est la même) sans l'arithmétique des fractions (pgcd à chaque opération) :
   les pixels ne changent pas"
  pathOf: g scaleX: sx y: sy originX: ox y: oy [
    | p fx fy |
    p := Path new.
    ((sx isInteger or: [sx isFraction]) and: [(sy isInteger or: [sy isFraction]) and: [ox isInteger and: [oy isInteger]]])
      ifTrue: [ | nx dx ny dy ax ay dxf dyf |
        nx := sx numerator. dx := sx denominator. ny := sy numerator. dy := sy denominator.
        ax := ox * dx. ay := oy * dy. dxf := dx asFloat. dyf := dy asFloat.
        fx := [:c | c isInteger ifTrue: [(ax + (c * nx)) asFloat / dxf] ifFalse: [ox + (c * sx)]].
        fy := [:c | c isInteger ifTrue: [(ay - (c * ny)) asFloat / dyf] ifFalse: [oy - (c * sy)]]]
      ifFalse: [
        fx := [:c | ox + (c * sx)].
        fy := [:c | oy - (c * sy)]].
    (self outlineOf: g) do: [:cmd | | k |
      k := cmd first.
      k == #m ifTrue: [p moveTo: (fx value: (cmd at: 2)) y: (fy value: (cmd at: 3))].
      k == #l ifTrue: [p lineTo: (fx value: (cmd at: 2)) y: (fy value: (cmd at: 3))].
      k == #q ifTrue: [p quadTo: (fx value: (cmd at: 2)) y: (fy value: (cmd at: 3)) x: (fx value: (cmd at: 4)) y: (fy value: (cmd at: 5))].
      k == #c ifTrue: [p curveTo: (fx value: (cmd at: 2)) y: (fy value: (cmd at: 3)) c2x: (fx value: (cmd at: 4)) y: (fy value: (cmd at: 5)) x: (fx value: (cmd at: 6)) y: (fy value: (cmd at: 7))]].
    ^p
  ]
  printOn: aStream [ aStream nextPutAll: 'FontFace('; nextPutAll: name; nextPutAll: (cff isNil ifTrue: [', glyf, '] ifFalse: [', CFF, ']); print: numGlyphs; nextPutAll: ' glyphes)' ]
]

"Contours d'une table CFF (version 1, police non CID) : INDEX, DICT, charstrings Type 2 avec leurs
 sous-routines locales et globales. Exécution bornée (profondeur d'appel, nombre d'opérations)."
Object subclass: CffOutlines [
  | data base end charStrings globalSubrs localSubrs |
  MaxOps := 20000.
  CffOutlines class >> on: aFontBytes at: off size: n [ ^self basicNew setData: aFontBytes at: off size: n ]
  setData: d at: off size: n [
    | p names tops top priv cs |
    data := d. base := off. end := off + n.
    (data u8: base) = 1 ifFalse: [^FontError signal: 'CFF : version'].
    p := base + (data u8: base + 2).
    names := self index: p. p := names last.
    tops := self index: p. p := tops last.
    p := (self index: p) last.
    globalSubrs := self index: p.
    tops first isEmpty ifTrue: [^FontError signal: 'CFF : pas de Top DICT'].
    top := self dict: tops first first first to: tops first first last.
    (top includesKey: 1230) ifTrue: [^FontError signal: 'CFF : police CID non prise en charge'].
    (self first: (top at: 1206 ifAbsent: [#(2)])) = 2 ifFalse: [^FontError signal: 'CFF : charstrings de type 1'].
    cs := top at: 17 ifAbsent: [^FontError signal: 'CFF : pas de CharStrings'].
    charStrings := self index: base + (self first: cs).
    localSubrs := {#(). base}.
    priv := top at: 18 ifAbsent: [nil].
    (priv notNil and: [priv size = 2]) ifTrue: [ | pd po |
      po := base + (priv at: 2).
      pd := self dict: po to: po + priv first.
      (pd includesKey: 19) ifTrue: [localSubrs := self index: po + (self first: (pd at: 19))]]
  ]
  first: operands [ operands isEmpty ifTrue: [^FontError signal: 'CFF : opérande manquant']. ^operands first ]
  "INDEX à p : {Array de {début. fin}. fin de l'INDEX}"
  index: p [
    | count offSize offs dataStart items |
    count := data u16: p.
    count = 0 ifTrue: [^{#(). p + 2}].
    offSize := data u8: p + 2.
    (offSize between: 1 and: 4) ifFalse: [^FontError signal: 'CFF : offSize'].
    data check: p + 3 size: count + 1 * offSize.
    dataStart := p + 2 + ((count + 1) * offSize).
    offs := (0 to: count) collect: [:i | dataStart + (data uint: offSize at: p + 3 + (i * offSize))].
    items := (1 to: count) collect: [:i | | a b |
      a := offs at: i. b := offs at: i + 1.
      (b < a or: [a <= dataStart or: [b > end]]) ifTrue: [^FontError signal: 'CFF : INDEX'].
      {a. b}].
    ^{items. offs last}
  ]
  "DICT entre p et e : opérateur (12 x -> 1200 + x) -> Array des opérandes"
  dict: p to: e [
    | d ops q |
    (p < base or: [e > end or: [e < p]]) ifTrue: [^FontError signal: 'CFF : DICT'].
    d := Dictionary new. ops := OrderedCollection new. q := p.
    [q < e] whileTrue: [ | b0 |
      b0 := data u8: q.
      b0 <= 21
        ifTrue: [
          b0 = 12 ifTrue: [d at: 1200 + (data u8: q + 1) put: ops asArray. q := q + 2] ifFalse: [d at: b0 put: ops asArray. q := q + 1].
          ops := OrderedCollection new]
        ifFalse: [
          b0 = 30
            ifTrue: [q := q + 1. [((data u8: q) bitAnd: 15) = 15 or: [((data u8: q) bitShift: -4) = 15]] whileFalse: [q := q + 1]. q := q + 1. ops add: 0]
            ifFalse: [ | r | r := self number: q. ops add: r first. q := r last]].
      ops size > 48 ifTrue: [^FontError signal: 'CFF : DICT']].
    ^d
  ]
  "nombre d'un DICT à q : {valeur. position suivante}"
  number: q [
    | b0 |
    b0 := data u8: q.
    (b0 between: 32 and: 246) ifTrue: [^{b0 - 139. q + 1}].
    (b0 between: 247 and: 250) ifTrue: [^{(b0 - 247) * 256 + (data u8: q + 1) + 108. q + 2}].
    (b0 between: 251 and: 254) ifTrue: [^{0 - ((b0 - 251) * 256) - (data u8: q + 1) - 108. q + 2}].
    b0 = 28 ifTrue: [^{data s16: q + 1. q + 3}].
    b0 = 29 ifTrue: [^{data s32: q + 1. q + 5}].
    ^FontError signal: 'CFF : opérande ' , b0 printString
  ]
  bias: subrs [ | n | n := subrs size. ^n < 1240 ifTrue: [107] ifFalse: [n < 33900 ifTrue: [1131] ifFalse: [32768]] ]

  outlineOf: g [
    | st |
    g >= charStrings first size ifTrue: [^FontError signal: 'CFF : glyphe ' , g printString].
    st := CffCharString new.
    self run: (charStrings first at: g + 1) state: st depth: 0.
    st closePathIfOpen.
    ^st commands asArray
  ]
  run: range state: st depth: depth [
    | p e |
    depth > 10 ifTrue: [^FontError signal: 'CFF : sous-routines trop profondes'].
    p := range first. e := range last.
    [p < e] whileTrue: [ | b0 |
      st tick.
      b0 := data u8: p.
      b0 >= 32 | (b0 = 28) | (b0 = 255)
        ifTrue: [p := self push: p state: st]
        ifFalse: [
          p := p + 1.
          b0 = 10 | (b0 = 29) ifTrue: [ | subrs i |
            subrs := b0 = 10 ifTrue: [localSubrs first] ifFalse: [globalSubrs first].
            i := st pop + (self bias: subrs).
            (i between: 0 and: subrs size - 1) ifFalse: [^FontError signal: 'CFF : sous-routine ' , i printString].
            (self run: (subrs at: i + 1) state: st depth: depth + 1) == #end ifTrue: [^#end]].
          b0 = 11 ifTrue: [^#return].
          b0 = 14 ifTrue: [st endChar. ^#end].
          (b0 = 19 or: [b0 = 20]) ifTrue: [st hintMask. p := p + (st stems + 7 // 8)].
          b0 = 12 ifTrue: [st escape: (data u8: p). p := p + 1].
          (#(10 11 12 14 19 20 29) includes: b0) ifFalse: [st op: b0]]].
    ^#return
  ]
  push: p state: st [
    | b0 |
    b0 := data u8: p.
    b0 = 28 ifTrue: [st push: (data s16: p + 1). ^p + 3].
    b0 = 255 ifTrue: [st push: (data s32: p + 1) / 65536. ^p + 5].
    b0 <= 246 ifTrue: [st push: b0 - 139. ^p + 1].
    b0 <= 250 ifTrue: [st push: (b0 - 247) * 256 + (data u8: p + 1) + 108. ^p + 2].
    st push: 0 - ((b0 - 251) * 256) - (data u8: p + 1) - 108.
    ^p + 2
  ]
]

"État d'un charstring Type 2 : pile d'opérandes, point courant, compte des traits de hinting,
 commandes produites (mêmes commandes que FontFace, en cubiques)"
Object subclass: CffCharString [
  | stack x y commands open stems widthDone ops |
  CffCharString class >> new [ ^self basicNew init ]
  init [ stack := OrderedCollection new. x := 0. y := 0. commands := OrderedCollection new. open := false. stems := 0. widthDone := false. ops := 0 ]
  commands [ ^commands ]
  stems [ ^stems ]
  tick [ ops := ops + 1. ops > 20000 ifTrue: [^FontError signal: 'CFF : charstring trop long'] ]
  push: v [ stack size >= 48 ifTrue: [^FontError signal: 'CFF : pile pleine']. stack add: v ]
  pop [ stack isEmpty ifTrue: [^FontError signal: 'CFF : pile vide']. ^stack removeLast ]
  arg: i [ i > stack size ifTrue: [^FontError signal: 'CFF : opérandes manquants']. ^stack at: i ]
  "la largeur facultative, en tête de la première commande qui vide la pile"
  width: expected [
    widthDone ifTrue: [^self].
    widthDone := true.
    (expected = #even and: [stack size odd]) ifTrue: [stack removeFirst].
    (expected isInteger and: [stack size > expected]) ifTrue: [stack removeFirst]
  ]
  startX [ ^(commands reverse detect: [:c | c first == #m]) at: 2 ]
  startY [ ^(commands reverse detect: [:c | c first == #m]) at: 3 ]
  moveBy: dx by: dy [ self closePathIfOpen. x := x + dx. y := y + dy. commands add: {#m. x. y}. open := true ]
  closePathIfOpen [ open ifTrue: [commands add: {#l. self startX. self startY}. open := false] ]
  lineBy: dx by: dy [ x := x + dx. y := y + dy. commands add: {#l. x. y} ]
  curve: a b: b c: c d: d e: e f: f [
    | x1 y1 x2 y2 |
    x1 := x + a. y1 := y + b. x2 := x1 + c. y2 := y1 + d. x := x2 + e. y := y2 + f.
    commands add: {#c. x1. y1. x2. y2. x. y}
  ]
  hintMask [ self width: #even. stems := stems + (stack size // 2). stack := OrderedCollection new ]
  endChar [ self width: 0. self closePathIfOpen. stack := OrderedCollection new ]
  op: b0 [
    | n i |
    n := stack size.
    (b0 = 1 or: [b0 = 3 or: [b0 = 18 or: [b0 = 23]]]) ifTrue: [self width: #even. stems := stems + (stack size // 2). ^stack := OrderedCollection new].
    b0 = 21 ifTrue: [self width: 2. self moveBy: (self arg: 1) by: (self arg: 2). ^stack := OrderedCollection new].
    b0 = 22 ifTrue: [self width: 1. self moveBy: (self arg: 1) by: 0. ^stack := OrderedCollection new].
    b0 = 4 ifTrue: [self width: 1. self moveBy: 0 by: (self arg: 1). ^stack := OrderedCollection new].
    widthDone := true.
    b0 = 5 ifTrue: [i := 1. [i + 1 <= n] whileTrue: [self lineBy: (stack at: i) by: (stack at: i + 1). i := i + 2]].
    (b0 = 6 or: [b0 = 7]) ifTrue: [ | horiz |
      horiz := b0 = 6.
      1 to: n do: [:k | horiz ifTrue: [self lineBy: (stack at: k) by: 0] ifFalse: [self lineBy: 0 by: (stack at: k)]. horiz := horiz not]].
    b0 = 8 ifTrue: [i := 1. [i + 5 <= n] whileTrue: [self curveFrom: i. i := i + 6]].
    b0 = 24 ifTrue: [i := 1. [i + 5 <= (n - 2)] whileTrue: [self curveFrom: i. i := i + 6]. n >= 2 ifTrue: [self lineBy: (stack at: n - 1) by: (stack at: n)]].
    b0 = 25 ifTrue: [i := 1. [i + 1 <= (n - 6)] whileTrue: [self lineBy: (stack at: i) by: (stack at: i + 1). i := i + 2]. n >= 6 ifTrue: [self curveFrom: n - 5]].
    b0 = 26 ifTrue: [ | dx1 |
      i := 1. dx1 := 0.
      n odd ifTrue: [dx1 := stack first. i := 2].
      [i + 3 <= n] whileTrue: [self curve: dx1 b: (stack at: i) c: (stack at: i + 1) d: (stack at: i + 2) e: 0 f: (stack at: i + 3). dx1 := 0. i := i + 4]].
    b0 = 27 ifTrue: [ | dy1 |
      i := 1. dy1 := 0.
      n odd ifTrue: [dy1 := stack first. i := 2].
      [i + 3 <= n] whileTrue: [self curve: (stack at: i) b: dy1 c: (stack at: i + 1) d: (stack at: i + 2) e: (stack at: i + 3) f: 0. dy1 := 0. i := i + 4]].
    (b0 = 30 or: [b0 = 31]) ifTrue: [ | horiz |
      horiz := b0 = 31. i := 1.
      [i + 3 <= n] whileTrue: [ | last |
        last := (i + 4 = n) ifTrue: [stack at: n] ifFalse: [0].
        horiz
          ifTrue: [self curve: (stack at: i) b: 0 c: (stack at: i + 1) d: (stack at: i + 2) e: last f: (stack at: i + 3)]
          ifFalse: [self curve: 0 b: (stack at: i) c: (stack at: i + 1) d: (stack at: i + 2) e: (stack at: i + 3) f: last].
        horiz := horiz not. i := i + 4]].
    stack := OrderedCollection new
  ]
  curveFrom: i [ self curve: (stack at: i) b: (stack at: i + 1) c: (stack at: i + 2) d: (stack at: i + 3) e: (stack at: i + 4) f: (stack at: i + 5) ]
  "opérateurs 12 x : les quatre flex (tracés comme deux courbes) ; les autres sont refusés"
  escape: b1 [
    | a |
    a := [:k | self arg: k].
    b1 = 35 ifTrue: [self curveFrom: 1; curveFrom: 7].
    b1 = 34 ifTrue: [
      self curve: (a value: 1) b: 0 c: (a value: 2) d: (a value: 3) e: (a value: 4) f: 0.
      self curve: (a value: 5) b: 0 c: (a value: 6) d: 0 - (a value: 3) e: (a value: 7) f: 0].
    b1 = 36 ifTrue: [
      self curve: (a value: 1) b: (a value: 2) c: (a value: 3) d: (a value: 4) e: (a value: 5) f: 0.
      self curve: (a value: 6) b: 0 c: (a value: 7) d: (a value: 8) e: (a value: 9) f: 0 - ((a value: 2) + (a value: 4) + (a value: 8))].
    b1 = 37 ifTrue: [ | sx sy dx dy |
      sx := x. sy := y.
      self curve: (a value: 1) b: (a value: 2) c: (a value: 3) d: (a value: 4) e: (a value: 5) f: (a value: 6).
      dx := x - sx + (a value: 7) + (a value: 9). dy := y - sy + (a value: 8) + (a value: 10).
      dx abs > dy abs
        ifTrue: [self curve: (a value: 7) b: (a value: 8) c: (a value: 9) d: (a value: 10) e: (a value: 11) f: sy - (y + (a value: 8) + (a value: 10))]
        ifFalse: [self curve: (a value: 7) b: (a value: 8) c: (a value: 9) d: (a value: 10) e: sx - (x + (a value: 7) + (a value: 9)) f: (a value: 11)]].
    (#(34 35 36 37) includes: b1) ifFalse: [^FontError signal: 'CFF : opérateur 12 ' , b1 printString].
    stack := OrderedCollection new
  ]
]

"Un glyphe rastérisé à une taille : couverture, position de son coin par rapport au point d'origine
 (stylo sur la ligne de base), avance en pixels (flottant)"
Object subclass: Glyph [
  | coverage left top advance forms |
  Glyph class >> coverage: c left: l top: t advance: a [ ^self basicNew setCoverage: c left: l top: t advance: a ]
  setCoverage: c left: l top: t advance: a [ coverage := c. left := l. top := t. advance := a ]
  coverage [ ^coverage ]
  left [ ^left ]
  top [ ^top ]
  advance [ ^advance ]
  isBlank [ ^coverage isNil ]
  "Form du glyphe en encre sur fond : les quatre derniers couples gardés dans le glyphe (tableau
   remplacé d'un coup : un processus préempté ne le laisse jamais à moitié écrit)"
  formInk: ink paper: paper [
    | f |
    coverage isNil ifTrue: [^nil].
    forms isNil ifFalse: [
      1 to: forms size by: 3 do: [:i | ((forms at: i) = ink and: [(forms at: i + 1) = paper]) ifTrue: [^forms at: i + 2]]].
    f := coverage formInk: ink paper: paper.
    forms := {ink. paper. f} , ((forms ifNil: [#()]) copyFrom: 1 to: ((forms ifNil: [#()]) size min: 9)).
    ^f
  ]
]

"Une face à une taille en pixels (taille en points × échelle de l'écran). Calage léger : la hauteur
 d'x tombe sur un pixel (échelle verticale ajustée), la ligne de base sur une rangée ; les avances
 d'une police à chasse fixe sont entières (grille des caractères)."
Object subclass: Font [
  | face size sx sy ascent descent height tabWidth ellipsis glyphs latin advances |
  "texte plus long : dessiné glyphe par glyphe, sans cache de ligne"
  MaxCachedLine := 400.
  Font class >> face: aFontFace size: px [ ^self basicNew setFace: aFontFace size: px ]
  setFace: f size: px [
    | xh |
    (px > 0 and: [px <= 512]) ifFalse: [^FontError signal: 'police : taille ' , px printString].
    face := f. size := px.
    glyphs := Array new: f numGlyphs.
    advances := Array new: f numGlyphs.
    latin := Array new: 256.
    sx := px / f unitsPerEm.
    xh := (f xHeight * sx) rounded max: 1.
    sy := xh / f xHeight.
    ascent := (f ascender * sy) ceiling.
    descent := (0 - f descender * sy) ceiling max: 0.
    height := ascent + descent + ((f lineGap * sy) rounded max: 0).
    tabWidth := 8 * (self advanceOf: (f glyphFor: 32)).
    ellipsis := (f glyphFor: 16r2026) = 0 ifTrue: ['...'] ifFalse: [String fromCodePoints: #(16r2026)]
  ]
  face [ ^face ]
  size [ ^size ]
  ascent [ ^ascent ]
  descent [ ^descent ]
  height [ ^height ]
  xHeight [ ^(face xHeight * sy) rounded ]
  capHeight [ ^(face capHeight * sy) rounded ]
  isFixedPitch [ ^face isFixedPitch ]
  advanceOf: g [
    ^(advances at: g + 1) ifNil: [ | a |
      a := (face advanceOf: g) * sx.
      face isFixedPitch ifTrue: [a := a rounded].
      advances at: g + 1 put: a]
  ]
  "glyphe du point de code (Latin-1 gardé dans la fonte)"
  glyphIndexFor: cp [
    cp < 256 ifFalse: [^face glyphFor: cp].
    ^(latin at: cp + 1) ifNil: [latin at: cp + 1 put: (face glyphFor: cp)]
  ]
  "la police a-t-elle un glyphe pour cp (autre que .notdef) ?"
  hasGlyphFor: cp [ ^(self glyphIndexFor: cp) > 0 ]
  "largeur d'une cellule (police à chasse fixe : avance de '0')"
  cellWidth [ ^(self advanceOf: (face glyphFor: 48)) ceiling ]

  "glyphe g rastérisé (gardé dans la fonte : une case par glyphe, écrite une fois)"
  glyph: g [
    ^(glyphs at: g + 1) ifNil: [glyphs at: g + 1 put: (self rasterize: g)]
  ]
  "un glyphe plus grand que 4 em de côté (police forgée) est refusé : sa rastérisation serait
   démesurée ; une erreur du rastériseur devient une FontError"
  rasterize: g [
    | b l t r bt c limit |
    b := face boundsOf: g.
    b isNil ifTrue: [^Glyph coverage: nil left: 0 top: 0 advance: (self advanceOf: g)].
    l := ((b at: 1) * sx) floor. r := ((b at: 3) * sx) ceiling.
    t := (0 - ((b at: 4) * sy)) floor. bt := (0 - ((b at: 2) * sy)) ceiling.
    limit := 4 * size + 8.
    (r - l > limit or: [bt - t > limit]) ifTrue: [^FontError signal: 'police : glyphe démesuré ' , g printString].
    c := [Rasterizer coverageOf: (face pathOf: g scaleX: sx y: sy originX: 0 - l y: 0 - t) width: r - l + 1 height: bt - t + 1]
      on: RasterError do: [:e | ^FontError signal: 'police : ' , e messageText].
    ^Glyph coverage: c left: l top: t advance: (self advanceOf: g)
  ]
  glyphFor: cp [ ^self glyph: (self glyphIndexFor: cp) ]

  "largeur du texte en pixels (arrondie au-dessus) ; tabulations tous les 8 espaces"
  widthOf: aString [ ^self widthOfCodePoints: aString codePoints ]
  widthOfCodePoints: cps [ ^(self layout: cps do: [:g :px | ]) ceiling ]
  "pour chaque glyphe : bloc valeur: glyphe valeur: abscisse (flottant, depuis 0) ; rend l'abscisse de fin"
  layout: cps do: aBlock [
    | x prev |
    x := 0. prev := nil.
    cps do: [:cp |
      cp = 9
        ifTrue: [x := (x // tabWidth + 1) * tabWidth. prev := nil]
        ifFalse: [ | g |
          g := self glyphIndexFor: cp.
          prev isNil ifFalse: [ | k | k := face kernBetween: prev and: g. k = 0 ifFalse: [x := x + (k * sx)]].
          aBlock value: g value: x.
          x := x + (self advanceOf: g).
          prev := g]].
    ^x
  ]
  "dessine le texte sur un fond uni paper ; y = haut de la ligne (ligne de base à y + ascent) ;
   rend l'abscisse de fin. La ligne entière est gardée en cache (une Form par texte, encre et fond) :
   la redessiner coûte une copie par rangée, quelle que soit sa longueur."
  draw: aString on: aCanvas atX: x y: y ink: ink paper: paper [
    | l |
    aString size > MaxCachedLine ifTrue: [^self drawGlyphs: aString on: aCanvas atX: x y: y ink: ink paper: paper].
    l := self line: aString ink: ink paper: paper.
    aCanvas draw: l first atX: x + (l at: 2) y: y + (l at: 3).
    ^x + (self widthOf: aString)
  ]
  "ligne en cache : {Form. dx. dy}, la Form couvre aussi ce qui dépasse de la boîte de la ligne
   (approche négative, débord des lissages, accents hauts) ; elle se pose en x + dx, y + dy"
  line: aString ink: ink paper: paper [
    ^Color caches at: {self. aString. ink. paper} in: #lines ifAbsentPut: [ | l t r b f base |
      l := 0. t := 0. r := self widthOf: aString. b := height.
      base := ascent.
      self layout: aString codePoints do: [:g :px | | gl |
        gl := self glyph: g.
        gl isBlank ifFalse: [
          l := l min: px rounded + gl left. r := r max: px rounded + gl left + gl coverage width.
          t := t min: base + gl top. b := b max: base + gl top + gl coverage height]].
      f := Form width: r - l height: b - t color: paper.
      self drawGlyphs: aString on: (PixelCanvas on: f) atX: 0 - l y: 0 - t ink: ink paper: paper.
      {f. l. t}]
  ]
  "Form de la ligne (avec ses marges : voir line:ink:paper:)"
  lineForm: aString ink: ink paper: paper [ ^(self line: aString ink: ink paper: paper) first ]
  "dessine glyphe par glyphe (sans cache de ligne : texte long, fond qui n'est pas uni)"
  drawGlyphs: aString on: aCanvas atX: x y: y ink: ink paper: paper [
    | base end |
    base := y + ascent. end := x.
    self layout: aString codePoints do: [:g :px | | gl f |
      gl := self glyph: g.
      f := gl formInk: ink paper: paper.
      f isNil ifFalse: [aCanvas draw: f atX: x + px rounded + gl left y: base + gl top].
      end := x + px + gl advance].
    ^end ceiling
  ]
  "le texte, coupé avec des points de suspension s'il dépasse w pixels"
  fit: aString width: w [
    | cps lo hi |
    (self widthOf: aString) <= w ifTrue: [^aString].
    cps := aString codePoints.
    lo := 0. hi := cps size.
    [lo < hi] whileTrue: [ | mid |
      mid := (lo + hi + 1) // 2.
      (self widthOfCodePoints: (cps copyFrom: 1 to: mid) , ellipsis codePoints) <= w ifTrue: [lo := mid] ifFalse: [hi := mid - 1]].
    ^(String fromCodePoints: (cps copyFrom: 1 to: lo)) , ellipsis
  ]
  "rastérise d'avance les glyphes du texte (en encre sur fond)"
  prewarm: aString ink: ink paper: paper [ aString codePoints do: [:cp | (self glyphFor: cp) formInk: ink paper: paper] ]
  printOn: aStream [ aStream nextPutAll: 'Font('; nextPutAll: face name; space; print: size; nextPutAll: ' px)' ]
]

"Construit une petite police TrueType (tests, entrées de départ du fuzz) : glyphes simples (contours
 de points {x. y. surLaCourbe}) ou composés ({glyphe. dx. dy} …), avances, correspondance caractère ->
 glyphe (cmap format 4), hauteur d'x (OS/2), chasse fixe (post). Le glyphe 0 est .notdef."
Object subclass: FontBuilder [
  | glyphs advances cmap upem ascender descender xHeight fixed |
  FontBuilder class >> new [ ^self basicNew init ]
  init [ glyphs := OrderedCollection new. advances := OrderedCollection new. cmap := Dictionary new. upem := 1000. ascender := 800. descender := -200. xHeight := 500. fixed := false ]
  unitsPerEm: n [ upem := n ]
  ascender: a descender: d [ ascender := a. descender := d ]
  xHeight: n [ xHeight := n ]
  fixedPitch: aBoolean [ fixed := aBoolean ]
  "ajoute un glyphe simple ; rend son numéro"
  glyph: contours advance: adv [ glyphs add: {#simple. contours}. advances add: adv. ^glyphs size - 1 ]
  composite: components advance: adv [ glyphs add: {#composite. components}. advances add: adv. ^glyphs size - 1 ]
  map: codePoint to: g [ cmap at: codePoint put: g ]
  "rectangle plein (sens horaire, y vers le haut) : contour d'un glyphe"
  FontBuilder class >> boxX: x y: y width: w height: h [ ^{{x. y. true}. {x. y + h. true}. {x + w. y + h. true}. {x + w. y. true}} ]

  bytes [
    | tables glyf loca out dir off |
    glyf := self newStream. loca := self newStream.
    glyphs do: [:g |
      self u32: glyf contents size on: loca.
      g first == #simple ifTrue: [self simple: (g at: 2) on: glyf] ifFalse: [self composite: (g at: 2) on: glyf].
      [glyf contents size \\ 4 = 0] whileFalse: [glyf nextPut: 0]].
    self u32: glyf contents size on: loca.
    tables := OrderedCollection new.
    tables add: {'OS/2'. self os2}; add: {'cmap'. self cmapTable}; add: {'glyf'. glyf contents}; add: {'head'. self head};
      add: {'hhea'. self hhea}; add: {'hmtx'. self hmtx}; add: {'loca'. loca contents}; add: {'maxp'. self maxp}; add: {'post'. self post}.
    out := self newStream.
    self u32: 16r00010000 on: out. self u16: tables size on: out. self u16: 0 on: out; u16: 0 on: out; u16: 0 on: out.
    off := 12 + (tables size * 16).
    dir := OrderedCollection new.
    tables do: [:t |
      (t first) do: [:c | out nextPut: c value].
      self u32: 0 on: out. self u32: off on: out. self u32: (t at: 2) size on: out.
      off := off + ((t at: 2) size + 3 // 4 * 4)].
    tables do: [:t | out nextPutAll: (t at: 2). [out contents size \\ 4 = 0] whileFalse: [out nextPut: 0]].
    ^self asByteArray: out contents
  ]
  asByteArray: aCollection [ | b | b := ByteArray new: aCollection size. 1 to: b size do: [:i | b at: i put: (aCollection at: i)]. ^b ]
  newStream [ ^WriteStream on: (ByteArray new: 0) ]
  u16: v on: s [ | w | w := v \\ 65536. s nextPut: (w bitShift: -8); nextPut: (w bitAnd: 255) ]
  u32: v on: s [ | w | w := v \\ 4294967296. s nextPut: (w bitShift: -24); nextPut: ((w bitShift: -16) bitAnd: 255); nextPut: ((w bitShift: -8) bitAnd: 255); nextPut: (w bitAnd: 255) ]
  simple: contours on: s [
    | pts minX minY maxX maxY px py end |
    pts := OrderedCollection new. contours do: [:c | pts addAll: c].
    pts isEmpty ifTrue: [^self].
    minX := (pts collect: [:p | p first]) inject: pts first first into: [:a :b | a min: b].
    maxX := (pts collect: [:p | p first]) inject: pts first first into: [:a :b | a max: b].
    minY := (pts collect: [:p | p at: 2]) inject: (pts first at: 2) into: [:a :b | a min: b].
    maxY := (pts collect: [:p | p at: 2]) inject: (pts first at: 2) into: [:a :b | a max: b].
    self u16: contours size on: s. self u16: minX on: s; u16: minY on: s; u16: maxX on: s; u16: maxY on: s.
    end := -1.
    contours do: [:c | end := end + c size. self u16: end on: s].
    self u16: 0 on: s.
    pts do: [:p | s nextPut: ((p at: 3) ifTrue: [1] ifFalse: [0])].
    px := 0. pts do: [:p | self u16: p first - px on: s. px := p first].
    py := 0. pts do: [:p | self u16: (p at: 2) - py on: s. py := p at: 2]
  ]
  composite: components on: s [
    self u16: -1 on: s. self u16: 0 on: s; u16: 0 on: s; u16: 0 on: s; u16: 0 on: s.
    components doWithIndex: [:c :i |
      self u16: (i < components size ifTrue: [16r23] ifFalse: [16r03]) on: s.
      self u16: c first on: s. self u16: (c at: 2) on: s. self u16: (c at: 3) on: s]
  ]
  head [ | s | s := self newStream. self u32: 16r00010000 on: s. 1 to: 14 do: [:i | s nextPut: 0]. self u16: upem on: s. 1 to: 30 do: [:i | s nextPut: 0]. self u16: 1 on: s. self u16: 0 on: s. ^s contents ]
  hhea [ | s | s := self newStream. self u32: 16r00010000 on: s. self u16: ascender on: s; u16: descender on: s; u16: 0 on: s. 1 to: 24 do: [:i | s nextPut: 0]. self u16: glyphs size on: s. ^s contents ]
  maxp [ | s | s := self newStream. self u32: 16r00005000 on: s. self u16: glyphs size on: s. ^s contents ]
  hmtx [ | s | s := self newStream. advances do: [:a | self u16: a on: s; u16: 0 on: s]. ^s contents ]
  post [ | s | s := self newStream. self u32: 16r00030000 on: s. 1 to: 8 do: [:i | s nextPut: 0]. self u32: (fixed ifTrue: [1] ifFalse: [0]) on: s. 1 to: 16 do: [:i | s nextPut: 0]. ^s contents ]
  os2 [ | s | s := self newStream. self u16: 2 on: s. 1 to: 84 do: [:i | s nextPut: 0]. self u16: xHeight on: s; u16: ascender on: s. 1 to: 6 do: [:i | s nextPut: 0]. ^s contents ]
  cmapTable [
    | s keys n sub |
    keys := (cmap keys select: [:k | k < 65535]) asSortedCollection asArray.
    n := keys size + 1.
    sub := self newStream.
    self u16: 4 on: sub. self u16: 16 + (n * 8) on: sub. self u16: 0 on: sub. self u16: n * 2 on: sub. self u16: 0 on: sub; u16: 0 on: sub; u16: 0 on: sub.
    keys do: [:k | self u16: k on: sub]. self u16: 65535 on: sub.
    self u16: 0 on: sub.
    keys do: [:k | self u16: k on: sub]. self u16: 65535 on: sub.
    keys do: [:k | self u16: (cmap at: k) - k on: sub]. self u16: 1 on: sub.
    n timesRepeat: [self u16: 0 on: sub].
    s := self newStream.
    self u16: 0 on: s; u16: 1 on: s; u16: 3 on: s; u16: 1 on: s. self u32: 12 on: s.
    s nextPutAll: sub contents.
    ^s contents
  ]
]

"Polices embarquées (st/fonts/, op Sys RESOURCE 90) par rôle : #sans, #sansBold (TeX Gyre Heros),
 #system (IBM Plex Mono), #code, #codeBold (JetBrains Mono). Faces et fontes dans Color caches."
Object subclass: Fonts [
  Fonts class >> files [
    ^#(#(#sans 'fonts/texgyreheros-regular.otf') #(#sansBold 'fonts/texgyreheros-bold.otf')
       #(#system 'fonts/IBMPlexMono-Regular.ttf') #(#code 'fonts/JetBrainsMono-Regular.ttf')
       #(#codeBold 'fonts/JetBrainsMono-Bold.ttf'))
  ]
  Fonts class >> roles [ ^self files collect: [:e | e first] ]
  Fonts class >> resource: aName [ ^(Fs resource: aName) ifNil: [FontError signal: 'police absente : ' , aName] ]
  Fonts class >> face: role [
    ^Color caches at: role in: #faces ifAbsentPut: [ | e |
      e := self files detect: [:f | f first = role] ifNone: [^FontError signal: 'police inconnue : ' , role printString].
      FontFace fromBytes: (self resource: (e at: 2)) name: (e at: 2)]
  ]
  Fonts class >> named: role size: px [ ^Color caches at: {role. px} in: #fonts ifAbsentPut: [Font face: (self face: role) size: px] ]
  "vide les glyphes rastérisés (changement de thème, d'échelle)"
  Fonts class >> flushGlyphs [ Color caches flush: #fonts; flush: #lines ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ByteArray Character Color Dictionary Error Form Fs Object OrderedCollection Path PixelCanvas
  RasterError Rasterizer String WriteStream"
