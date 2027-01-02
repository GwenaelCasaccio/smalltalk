"Vector engine (93-vector.st, Apprendre step 4): scenes, SVG text, raster, Braille console output,
 native view; bounds and errors."

TestCase subclass: VectorTest [
  "a triangle with its right angle marked and a circle: a figure of the Pythagoras lesson"
  triangle [
    | s |
    s := VecScene width: 100 height: 60.
    s add: (VecPolyline points: #(10 50 90 50 10 10) closed: true) style: (VecStyle stroke: 0 width: 2 fill: 16rFFE0A0).
    s add: (VecRect x: 10 y: 42 width: 8 height: 8) style: (VecStyle stroke: 0 width: 1).
    s add: (VecCircle cx: 70 cy: 20 r: 8) style: (VecStyle stroke: 16r2050C0 width: 1.5).
    s add: (VecText x: 45 y: 58 text: 'AB' size: 8) style: (VecStyle stroke: 0 width: 0).
    ^s
  ]

  testSvgText [
    | svg |
    svg := self triangle svg.
    (self expect: (svg startsWith: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 60">')) to beTrue.
    (self expect: (svg includesSubstring: '<polygon points="10,50 90,50 10,10" stroke="#000000" stroke-width="2" fill="#ffe0a0"/>')) to beTrue.
    (self expect: (svg includesSubstring: 'stroke-width="1.5"')) to beTrue.
    (self expect: (svg includesSubstring: '<text x="45" y="58" font-size="8" fill="#000000">AB</text>')) to beTrue.
    (self expect: (svg endsWith: '</svg>')) to beTrue
  ]
  testNumbersAreRoundedToHundredths [
    (self expect: ({0. 3. -1.5. 1/3. 2/3. -0.05. 0.1. 12.345} collect: [:x | VecSvg n: x]))
      to equal: #('0' '3' '-1.5' '0.33' '0.67' '-0.05' '0.1' '12.35')
  ]
  testTextIsEscaped [
    | s |
    s := VecScene width: 10 height: 10.
    s add: (VecText x: 0 y: 5 text: 'a<b & "c"' size: 4).
    (self expect: (s svg includesSubstring: 'a&lt;b &amp; &quot;c&quot;')) to beTrue
  ]
  testFingerprintFollowsTheDrawing [
    | a b |
    a := self triangle. b := self triangle.
    (self expect: a fingerprint) to equal: b fingerprint.
    b add: (VecLine x1: 0 y1: 0 x2: 1 y2: 1).
    (self expect: a fingerprint = b fingerprint) to beFalse
  ]
  testRasterIsOpaqueAndDeterministic [
    | f g |
    f := VecRaster render: self triangle width: 200 height: 120.
    g := VecRaster render: self triangle width: 200 height: 120.
    (self expect: (f samePixelsAs: g)) to beTrue.
    "inside the triangle: its fill; outside: the background; on the hypotenuse: ink"
    (self expect: (f pixelAtX: 40 y: 90)) to equal: 16rFFE0A0.
    (self expect: (f pixelAtX: 190 y: 10)) to equal: 16rFFFFFF.
    (self expect: (f pixelAtX: 60 y: 100)) to equal: 0
  ]
  testRasterIsCached [
    | s |
    s := self triangle.
    (self expect: (s formWidth: 50 height: 30) == (s formWidth: 50 height: 30)) to beTrue
  ]
  testBrailleConsole [
    | lines |
    lines := self triangle brailleColumns: 30 rows: 8.
    (self expect: lines size) to equal: 8.
    (self expect: (lines allSatisfy: [:l | l codePoints size = 30])) to beTrue.
    "the bottom side of the triangle is a run of dots, and the label is written as text"
    (self expect: (lines anySatisfy: [:l | l codePoints anySatisfy: [:cp | cp > 16r2800 and: [cp <= 16r28FF]]])) to beTrue.
    (self expect: (lines anySatisfy: [:l | l includesSubstring: 'AB'])) to beTrue
  ]
  testBrailleOfAnEmptySceneIsBlank [
    | lines |
    lines := (VecScene width: 10 height: 10) brailleColumns: 4 rows: 2.
    (self expect: lines) to equal: {String fromCodePoints: #(16r2800 16r2800 16r2800 16r2800). String fromCodePoints: #(16r2800 16r2800 16r2800 16r2800)}
  ]
  testViewRecordsBoundedImageTiles [
    <timeout: 60000>
    | v r |
    v := VecView on: self triangle.
    r := PixelRecorder width: 200 height: 120.
    v record: r.
    (self expect: r ops size) to equal: 2.
    (self expect: (r ops allSatisfy: [:op | op first == #image and: [PixelLook isValidPixelOp: op]])) to beTrue
  ]
  testGroupsAreFlattened [
    | s |
    s := VecScene width: 10 height: 10.
    s add: (VecGroup shapes: {VecLine x1: 0 y1: 0 x2: 5 y2: 5. VecGroup shapes: {VecCircle cx: 5 cy: 5 r: 2}}).
    (self expect: s flat size) to equal: 2.
    (self expect: (s svg includesSubstring: '<g><line')) to beTrue
  ]

  badScenes [
    ^{
      'scene size' -> [VecScene width: 0 height: 10].
      'huge scene' -> [VecScene width: 10 height: 1000000].
      'colour' -> [VecStyle stroke: 16r1000000 width: 1].
      'width' -> [VecStyle stroke: 0 width: -1].
      'points' -> [VecPolyline points: #(1 2 3) closed: false].
      'coordinate' -> [VecLine x1: 0 y1: 0 x2: 1e9 y2: 0].
      'not a number' -> [VecCircle cx: 'a' cy: 0 r: 1].
      'radius' -> [VecCircle cx: 0 cy: 0 r: -1].
      'text' -> [VecText x: 0 y: 0 text: (String new: 201 withAll: $a) size: 4].
      'raster size' -> [(VecScene width: 10 height: 10) formWidth: 5000 height: 5000].
      'console size' -> [(VecScene width: 10 height: 10) brailleColumns: 0 rows: 2]}
  ]
  testBadScene: anAssociation [
    <data: #badScenes>
    (self expect: anAssociation value) to raise: VectorError
  ]
  testTooManyShapes [
    | s |
    s := VecScene width: 10 height: 10.
    1 to: VecScene maxShapes do: [:i | s add: (VecLine x1: 0 y1: 0 x2: 1 y2: 1)].
    (self expect: [s add: (VecLine x1: 0 y1: 0 x2: 1 y2: 1)]) to raise: VectorError
  ]
]
