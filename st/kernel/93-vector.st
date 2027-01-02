"Vector engine shared by Apprendre (epic #753, step 4) and City Hall (epic #734, step 8): drawings
 as objects, drawn by code, with the same result everywhere.
 - VecScene: a drawing of width × height units (y downwards, as in SVG), a background and shapes
   (VecLine, VecPolyline, VecCircle, VecRect, VecText, VecGroup), each with a VecStyle (stroke
   colour and width, fill colour; colours are 16rRRGGBB integers, nil for none). Coordinates are
   numbers: integers, fractions or floats. A scene's fingerprint is the SHA-256 of its SVG text.
 - VecSvg: the SVG export (numbers rounded to hundredths, so the text is the same on every machine).
 - VecRaster: rasterisation in Smalltalk on the kernel's Path, Rasterizer and Coverage, at any
   pixel size, onto a Form (opaque: composed on the scene's background). Forms are cached by
   fingerprint and size (Color caches, kind #vectors).
 - VecBraille: the console output: the scene rasterised at 2 × 4 dots per cell and written with
   Braille patterns; texts are written as characters over the drawing.
 - VecView: the native output: a PixelView whose drawing program is the raster cut into tiles of at
   most 128 × 128 pixels (the bounded #image operations of PixelLook: nothing new for the display
   helper, the web page or child VMs); at the terminal, the Braille text.
 A scene is data: its size and number of shapes are bounded, and a bad scene raises VectorError."

Error subclass: VectorError [ ]

Object subclass: VecStyle [
  | stroke width fill |
  VecStyle class >> stroke: c width: w [ ^self new setStroke: c width: w fill: nil ]
  VecStyle class >> fill: c [ ^self new setStroke: nil width: 0 fill: c ]
  VecStyle class >> stroke: c width: w fill: f [ ^self new setStroke: c width: w fill: f ]
  VecStyle class >> default [ ^self stroke: 0 width: 1 ]
  setStroke: c width: w fill: f [
    (c isNil or: [c isInteger and: [c between: 0 and: 16rFFFFFF]]) ifFalse: [^VectorError signal: 'vector: bad colour'].
    (f isNil or: [f isInteger and: [f between: 0 and: 16rFFFFFF]]) ifFalse: [^VectorError signal: 'vector: bad colour'].
    (w isNumber and: [w >= 0 and: [w <= 100]]) ifFalse: [^VectorError signal: 'vector: bad width'].
    stroke := c. width := w. fill := f
  ]
  stroke [ ^stroke ]
  width [ ^width ]
  fill [ ^fill ]
]

Object subclass: VecShape [
  | style |
  style [ ^style ifNil: [VecStyle default] ]
  style: aStyle [ style := aStyle ]
  "the shapes to draw, groups flattened"
  flattenInto: aCollection [ aCollection add: self ]
  checkNumber: n [ (n isNumber and: [n abs <= 1000000]) ifFalse: [^VectorError signal: 'vector: bad coordinate'] ]
  printSvgOn: aStream [ self subclassResponsibility ]
  addToPath: aPath scale: s [ self subclassResponsibility ]
  isText [ ^false ]
]

VecShape subclass: VecLine [
  | x1 y1 x2 y2 |
  VecLine class >> x1: a y1: b x2: c y2: d [ ^self new setX1: a y1: b x2: c y2: d ]
  setX1: a y1: b x2: c y2: d [ {a. b. c. d} do: [:n | self checkNumber: n]. x1 := a. y1 := b. x2 := c. y2 := d ]
  x1 [ ^x1 ] y1 [ ^y1 ] x2 [ ^x2 ] y2 [ ^y2 ]
  printSvgOn: s [ s nextPutAll: '<line x1="'; nextPutAll: (VecSvg n: x1); nextPutAll: '" y1="'; nextPutAll: (VecSvg n: y1);
    nextPutAll: '" x2="'; nextPutAll: (VecSvg n: x2); nextPutAll: '" y2="'; nextPutAll: (VecSvg n: y2); nextPut: $"; nextPutAll: (VecSvg style: self style); nextPutAll: '/>' ]
  strokeInto: aPath scale: s [
    (x1 = x2 and: [y1 = y2]) ifTrue: [^self].
    aPath lineFromX: x1 * s y: y1 * s toX: x2 * s y: y2 * s width: (self style width * s max: 1)
  ]
  fillInto: aPath scale: s [ ]
]

VecShape subclass: VecPolyline [
  | points closed |
  "points: an Array x1 y1 x2 y2 …"
  VecPolyline class >> points: anArray closed: aBoolean [ ^self new setPoints: anArray closed: aBoolean ]
  setPoints: anArray closed: aBoolean [
    (anArray isArray and: [anArray size even and: [anArray size between: 4 and: 20000]]) ifFalse: [^VectorError signal: 'vector: bad points'].
    anArray do: [:n | self checkNumber: n].
    points := anArray. closed := aBoolean == true
  ]
  points [ ^points ]
  closed [ ^closed ]
  printSvgOn: s [
    s nextPutAll: (closed ifTrue: ['<polygon points="'] ifFalse: ['<polyline points="']).
    1 to: points size by: 2 do: [:i | i > 1 ifTrue: [s space]. s nextPutAll: (VecSvg n: (points at: i)); nextPut: $,; nextPutAll: (VecSvg n: (points at: i + 1))].
    s nextPut: $"; nextPutAll: (VecSvg style: self style); nextPutAll: '/>'
  ]
  strokeInto: aPath scale: s [
    | n w |
    w := self style width * s max: 1.
    n := points size // 2.
    1 to: (closed ifTrue: [n] ifFalse: [n - 1]) do: [:i | | j a b c d |
      j := i \\ n + 1.
      a := points at: i * 2 - 1. b := points at: i * 2. c := points at: j * 2 - 1. d := points at: j * 2.
      (a = c and: [b = d]) ifFalse: [aPath lineFromX: a * s y: b * s toX: c * s y: d * s width: w]]
  ]
  fillInto: aPath scale: s [
    closed ifFalse: [^self].
    aPath moveTo: (points at: 1) * s y: (points at: 2) * s.
    3 to: points size by: 2 do: [:i | aPath lineTo: (points at: i) * s y: (points at: i + 1) * s].
    aPath close
  ]
]

VecShape subclass: VecCircle [
  | cx cy r |
  VecCircle class >> cx: x cy: y r: radius [ ^self new setCx: x cy: y r: radius ]
  setCx: x cy: y r: radius [ {x. y. radius} do: [:n | self checkNumber: n]. radius < 0 ifTrue: [^VectorError signal: 'vector: negative radius']. cx := x. cy := y. r := radius ]
  cx [ ^cx ] cy [ ^cy ] r [ ^r ]
  printSvgOn: s [ s nextPutAll: '<circle cx="'; nextPutAll: (VecSvg n: cx); nextPutAll: '" cy="'; nextPutAll: (VecSvg n: cy);
    nextPutAll: '" r="'; nextPutAll: (VecSvg n: r); nextPut: $"; nextPutAll: (VecSvg style: self style); nextPutAll: '/>' ]
  strokeInto: aPath scale: s [
    | w ro ri |
    w := self style width * s max: 1.
    ro := r * s + (w / 2). ri := r * s - (w / 2) max: 0.
    aPath ellipseX: cx * s - ro y: cy * s - ro width: ro * 2 height: ro * 2.
    ri > 0 ifTrue: [aPath ellipseX: cx * s - ri y: cy * s - ri width: ri * 2 height: ri * 2 reverse: true]
  ]
  fillInto: aPath scale: s [ r > 0 ifTrue: [aPath ellipseX: (cx - r) * s y: (cy - r) * s width: r * 2 * s height: r * 2 * s] ]
]

VecShape subclass: VecRect [
  | x y w h |
  VecRect class >> x: a y: b width: c height: d [ ^self new setX: a y: b width: c height: d ]
  setX: a y: b width: c height: d [ {a. b. c. d} do: [:n | self checkNumber: n]. (c < 0 or: [d < 0]) ifTrue: [^VectorError signal: 'vector: negative size']. x := a. y := b. w := c. h := d ]
  printSvgOn: s [ s nextPutAll: '<rect x="'; nextPutAll: (VecSvg n: x); nextPutAll: '" y="'; nextPutAll: (VecSvg n: y);
    nextPutAll: '" width="'; nextPutAll: (VecSvg n: w); nextPutAll: '" height="'; nextPutAll: (VecSvg n: h); nextPut: $"; nextPutAll: (VecSvg style: self style); nextPutAll: '/>' ]
  strokeInto: aPath scale: s [
    | t |
    t := self style width * s max: 1.
    aPath rectX: x * s - (t / 2) y: y * s - (t / 2) width: w * s + t height: h * s + t.
    (w * s > t and: [h * s > t]) ifTrue: [aPath rectX: x * s + (t / 2) y: y * s + (t / 2) width: w * s - t height: h * s - t reverse: true]
  ]
  fillInto: aPath scale: s [ aPath rectX: x * s y: y * s width: w * s height: h * s ]
]

"a label: position of its baseline start, text, size in units"
VecShape subclass: VecText [
  | x y text size |
  VecText class >> x: a y: b text: aString size: n [ ^self new setX: a y: b text: aString size: n ]
  setX: a y: b text: aString size: n [
    {a. b. n} do: [:k | self checkNumber: k].
    (aString isString and: [aString size <= 200]) ifFalse: [^VectorError signal: 'vector: bad text'].
    x := a. y := b. text := aString. size := n
  ]
  x [ ^x ] y [ ^y ] text [ ^text ] size [ ^size ]
  isText [ ^true ]
  printSvgOn: s [ s nextPutAll: '<text x="'; nextPutAll: (VecSvg n: x); nextPutAll: '" y="'; nextPutAll: (VecSvg n: y);
    nextPutAll: '" font-size="'; nextPutAll: (VecSvg n: size); nextPutAll: '" fill="'; nextPutAll: (VecSvg colour: (self style stroke ifNil: [0])); nextPutAll: '">';
    nextPutAll: (VecSvg escape: text); nextPutAll: '</text>' ]
  strokeInto: aPath scale: s [ ]
  fillInto: aPath scale: s [ ]
]

VecShape subclass: VecGroup [
  | shapes |
  VecGroup class >> shapes: aCollection [ ^self new setShapes: aCollection ]
  setShapes: aCollection [ shapes := aCollection asArray ]
  shapes [ ^shapes ]
  flattenInto: aCollection [ shapes do: [:x | x flattenInto: aCollection] ]
  printSvgOn: s [ s nextPutAll: '<g>'. shapes do: [:x | x printSvgOn: s]. s nextPutAll: '</g>' ]
]

Object subclass: VecScene [
  | width height background shapes |
  VecScene class >> maxShapes [ ^5000 ]
  VecScene class >> width: w height: h [ ^self new setWidth: w height: h ]
  setWidth: w height: h [
    ((w isNumber and: [w > 0 and: [w <= 100000]]) and: [h isNumber and: [h > 0 and: [h <= 100000]]]) ifFalse: [^VectorError signal: 'vector: bad scene size'].
    width := w. height := h. background := 16rFFFFFF. shapes := OrderedCollection new
  ]
  width [ ^width ]
  height [ ^height ]
  background [ ^background ]
  background: c [ (c isInteger and: [c between: 0 and: 16rFFFFFF]) ifFalse: [^VectorError signal: 'vector: bad colour']. background := c ]
  shapes [ ^shapes asArray ]
  add: aShape [
    shapes size >= VecScene maxShapes ifTrue: [^VectorError signal: 'vector: too many shapes'].
    shapes add: aShape. ^aShape
  ]
  add: aShape style: aStyle [ aShape style: aStyle. ^self add: aShape ]
  "every shape to draw, groups flattened, in order"
  flat [ | out | out := OrderedCollection new. shapes do: [:x | x flattenInto: out]. ^out ]
  svg [ ^VecSvg of: self ]
  fingerprint [ ^Sha256 hexDigestOf: self svg ]
  "the raster at pixel size w × h (cached)"
  formWidth: w height: h [ ^VecRaster form: self width: w height: h ]
  brailleColumns: c rows: r [ ^VecBraille lines: self columns: c rows: r ]
]

Object subclass: VecSvg [
  "a number rounded to hundredths: 3, -1.5, 0.33"
  VecSvg class >> n: x [
    | k s sign |
    k := (x * 100) rounded.
    sign := k < 0 ifTrue: ['-'] ifFalse: [''].
    k := k abs.
    s := (k // 100) printString.
    k \\ 100 = 0 ifTrue: [^sign , s].
    ^sign , s , '.' , (k \\ 100 < 10 ifTrue: ['0'] ifFalse: ['']) , (k \\ 100 \\ 10 = 0 ifTrue: [(k \\ 100 // 10) printString] ifFalse: [(k \\ 100) printString])
  ]
  VecSvg class >> colour: c [
    ^'#' , (c printString: 16 paddedWith: $0 to: 6) asLowercase
  ]
  VecSvg class >> style: aStyle [
    ^' stroke="' , (aStyle stroke isNil ifTrue: ['none'] ifFalse: [self colour: aStyle stroke]) , '" stroke-width="' , (self n: aStyle width)
      , '" fill="' , (aStyle fill isNil ifTrue: ['none'] ifFalse: [self colour: aStyle fill]) , '"'
  ]
  VecSvg class >> escape: aString [
    | s |
    s := WriteStream on: String new.
    aString do: [:ch |
      ch = $< ifTrue: [s nextPutAll: '&lt;'] ifFalse: [
      ch = $> ifTrue: [s nextPutAll: '&gt;'] ifFalse: [
      ch = $& ifTrue: [s nextPutAll: '&amp;'] ifFalse: [
      ch = $" ifTrue: [s nextPutAll: '&quot;'] ifFalse: [s nextPut: ch]]]]].
    ^s contents
  ]
  VecSvg class >> of: aScene [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 '; nextPutAll: (self n: aScene width); space; nextPutAll: (self n: aScene height); nextPutAll: '">'.
    s nextPutAll: '<rect width="100%" height="100%" fill="'; nextPutAll: (self colour: aScene background); nextPutAll: '"/>'.
    aScene shapes do: [:x | x printSvgOn: s].
    s nextPutAll: '</svg>'.
    ^s contents
  ]
]

Object subclass: VecRaster [
  VecRaster class >> maxPixels [ ^4194304 ]
  VecRaster class >> form: aScene width: w height: h [
    (w isInteger and: [h isInteger and: [w > 0 and: [h > 0 and: [w * h <= self maxPixels]]]]) ifFalse: [^VectorError signal: 'vector: bad raster size'].
    ^Color caches at: {aScene fingerprint. w. h} in: #vectors ifAbsentPut: [self render: aScene width: w height: h]
  ]
  "each shape filled then stroked, in order; texts with the interface font, on the background"
  VecRaster class >> render: aScene width: w height: h [
    | form s |
    form := Form width: w height: h color: aScene background.
    s := (w / aScene width) min: (h / aScene height).
    aScene flat do: [:shape |
      shape isText
        ifTrue: [self text: shape on: form scale: s paper: aScene background]
        ifFalse: [
          shape style fill isNil ifFalse: [self paint: [:p | shape fillInto: p scale: s] on: form color: shape style fill].
          shape style stroke isNil ifFalse: [self paint: [:p | shape strokeInto: p scale: s] on: form color: shape style stroke]]].
    ^form
  ]
  VecRaster class >> paint: aBlock on: aForm color: c [
    | p cov b x0 y0 x1 y1 |
    p := Path new.
    aBlock value: p.
    p isEmpty ifTrue: [^self].
    "only the shape's bounding box, clipped to the form, is rasterised"
    b := p bounds.
    b isNil ifTrue: [^self].
    x0 := (b first floor - 1) max: 0. y0 := ((b at: 2) floor - 1) max: 0.
    x1 := ((b at: 3) ceiling + 1) min: aForm width. y1 := ((b at: 4) ceiling + 1) min: aForm height.
    (x0 < x1 and: [y0 < y1]) ifFalse: [^self].
    cov := Rasterizer coverageOf: (p scaleX: 1 y: 1 translateX: 0 - x0 y: 0 - y0) width: x1 - x0 height: y1 - y0.
    cov blendOn: aForm atX: x0 y: y0 color: c
  ]
  "glyph coverages blended over what is already drawn (no opaque box around the text)"
  VecRaster class >> text: aText on: aForm scale: s paper: paper [
    | px font x base ink |
    px := (aText size * s) rounded.
    (px between: 4 and: 256) ifFalse: [^self].
    font := [Fonts named: #sans size: px] on: Error do: [:e | ^self].
    x := (aText x * s) rounded. base := (aText y * s) rounded.
    ink := aText style stroke ifNil: [0].
    font layout: aText text codePoints do: [:g :gx | | gl |
      gl := font glyph: g.
      gl isBlank ifFalse: [gl coverage blendOn: aForm atX: x + gx rounded + gl left y: base + gl top color: ink]]
  ]
]

"console: 2 × 4 dots per cell (U+2800 Braille patterns); texts written over the drawing"
Object subclass: VecBraille [
  VecBraille class >> dotBits [ ^#(#(1 8) #(2 16) #(4 32) #(64 128)) ]
  VecBraille class >> lines: aScene columns: c rows: r [
    | form cells s |
    (c isInteger and: [r isInteger and: [(c between: 1 and: 400) and: [r between: 1 and: 200]]]) ifFalse: [^VectorError signal: 'vector: bad console size'].
    form := self monochrome: aScene width: c * 2 height: r * 4.
    cells := (1 to: r) collect: [:y | Array new: c withAll: 16r2800].
    0 to: r * 4 - 1 do: [:py | 0 to: c * 2 - 1 do: [:px |
      (self isInk: (form pixelAtX: px y: py) background: aScene background) ifTrue: [| row k |
        row := cells at: py // 4 + 1.
        k := px // 2 + 1.
        row at: k put: (row at: k) + (((self dotBits at: py \\ 4 + 1) at: px \\ 2 + 1))]]].
    s := (aScene width * 1.0 / (c * 2)) max: (aScene height * 1.0 / (r * 4)).
    aScene flat do: [:t | t isText ifTrue: [| x y |
      x := (t x / s / 2) rounded + 1. y := (t y / s / 4) rounded.
      (y between: 1 and: r) ifTrue: [
        t text codePoints doWithIndex: [:cp :i | ((x + i - 1) between: 1 and: c) ifTrue: [(cells at: y) at: x + i - 1 put: cp]]]]].
    ^cells collect: [:row | String fromCodePoints: row]
  ]
  "the drawing without its texts"
  VecBraille class >> monochrome: aScene width: w height: h [
    | copy |
    copy := VecScene width: aScene width height: aScene height.
    copy background: aScene background.
    aScene flat do: [:x | x isText ifFalse: [copy add: x]].
    ^VecRaster form: copy width: w height: h
  ]
  VecBraille class >> isInk: p background: bg [
    | d |
    d := ((Color red: p) - (Color red: bg)) abs + ((Color green: p) - (Color green: bg)) abs + ((Color blue: p) - (Color blue: bg)) abs.
    ^d > 192
  ]
  VecBraille class >> text: aScene columns: c rows: r [
    | s |
    s := WriteStream on: String new.
    (self lines: aScene columns: c rows: r) do: [:l | s nextPutAll: l; nl].
    ^s contents
  ]
]

"the native output of a scene: a PixelView; at the terminal, the Braille text"
PixelView subclass: VecView [
  | scene |
  VecView class >> tile [ ^128 ]
  VecView class >> on: aScene [ ^self new scene: aScene; yourself ]
  scene [ ^scene ]
  scene: aScene [
    scene := aScene.
    self drawBlock: [:r | self record: r].
    self fallback: [:c | self drawBrailleOn: c]
  ]
  "the raster at the view's pixel size, cut in tiles"
  record: aRecorder [
    | form t |
    scene isNil ifTrue: [^self].
    form := scene formWidth: aRecorder width height: aRecorder height.
    t := VecView tile.
    0 to: form height - 1 by: t do: [:y | 0 to: form width - 1 by: t do: [:x | | tile |
      tile := Form width: (t min: form width - x) height: (t min: form height - y).
      tile copy: form rect: (Rect x: x y: y width: tile width height: tile height) toX: 0 y: 0.
      aRecorder draw: tile atX: x y: y]]
  ]
  drawBrailleOn: c [
    scene isNil ifTrue: [^self].
    (scene brailleColumns: c width rows: c height) doWithIndex: [:l :i | c text: l x: 0 y: i - 1 attr: self theme normal]
  ]
]

"rasters are large (a native pane is hundreds of kilobytes): few are kept"
Eval [ Color caches limit: 24 for: #vectors ]

"requires: Array Color Error Fonts Form Object OrderedCollection Path PixelView Rasterizer Rect Sha256 String WriteStream"
