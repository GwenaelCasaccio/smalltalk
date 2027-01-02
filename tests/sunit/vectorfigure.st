"Geometry figures with constraints (93-vectorfigure.st, Apprendre step 4): exact constructions,
 moves that keep the constraints, refused moves, manipulation with the keyboard and the mouse, and
 the console and native checksums of a manipulated figure."

TestCase subclass: GeoFigureTest [
  "ABC with the midpoints of its sides, two medians and their intersection G, the foot H of the
   altitude from C, and P sliding on [AB]"
  triangle [
    | f |
    f := GeoFigure width: 120 height: 90.
    f point: #A x: 10 y: 80; point: #B x: 110 y: 80; point: #C x: 40 y: 10.
    f segment: #AB from: #A to: #B; segment: #BC from: #B to: #C; segment: #CA from: #C to: #A.
    f midpoint: #I of: #B and: #C; midpoint: #J of: #C and: #A.
    f segment: #AI from: #A to: #I; segment: #BJ from: #B to: #J.
    f intersection: #G of: #AI and: #BJ.
    f foot: #H from: #C to: #AB.
    f pointOn: #P segment: #AB at: 1/4.
    ^f
  ]
  centroidOf: f [ ^{(f xOf: #A) + (f xOf: #B) + (f xOf: #C) / 3. (f yOf: #A) + (f yOf: #B) + (f yOf: #C) / 3} ]

  testConstructionsAreExact [
    | f |
    f := self triangle.
    (self expect: (f positionOf: #I)) to equal: {75. 45}.
    (self expect: (f positionOf: #G)) to equal: (self centroidOf: f).
    (self expect: (f positionOf: #H)) to equal: {40. 80}.
    (self expect: (f positionOf: #P)) to equal: {35. 80}.
    (self expect: f violations) to equal: #()
  ]
  testMovesKeepTheConstraints [
    | f |
    f := self triangle.
    #(#(#A 3 71) #(#C 97 5) #(#B 50 1) #(#C 1 2)) do: [:m |
      f move: m first x: (m at: 2) y: (m at: 3).
      (self expect: f violations) to equal: #().
      (self expect: (f positionOf: #G)) to equal: (self centroidOf: f)].
    "midpoints stay exact fractions"
    (self expect: (f xOf: #J)) to equal: 1 + 3 / 2
  ]
  testAPointOnASegmentSlidesAndStaysOnIt [
    | f |
    f := self triangle.
    f move: #P x: 60 y: 0.
    (self expect: (f positionOf: #P)) to equal: {60. 80}.
    f move: #P x: 500 y: 80.
    (self expect: (f positionOf: #P)) to equal: (f positionOf: #B).
    f move: #A x: 10 y: 20.
    (self expect: f violations) to equal: #()
  ]
  testConstructedPointsCannotBeMoved [
    (self expect: [self triangle move: #G x: 1 y: 1]) to raise: GeoError
  ]
  testAMeaninglessMoveIsRefusedAndChangesNothing [
    | f before |
    f := self triangle.
    before := f names collect: [:n | [f positionOf: n] on: GeoError do: [:e | nil]].
    "C on A: the side CA has two equal points"
    (self expect: [f move: #C x: 10 y: 80]) to raise: GeoError.
    (self expect: (f names collect: [:n | [f positionOf: n] on: GeoError do: [:e | nil]])) to equal: before.
    (self expect: (f positionOf: #C)) to equal: {40. 10}
  ]
  testParallelLinesHaveNoIntersection [
    | f |
    f := GeoFigure width: 10 height: 10.
    f point: #A x: 0 y: 0; point: #B x: 5 y: 0; point: #C x: 0 y: 3; point: #D x: 5 y: 3.
    f line: #d1 through: #A and: #B; line: #d2 through: #C and: #D.
    (self expect: [f intersection: #I of: #d1 and: #d2]) to raise: GeoError.
    (self expect: (f names includes: #I)) to beFalse
  ]
  badDefinitions [
    ^{
      'unknown point' -> [(GeoFigure width: 10 height: 10) segment: #s from: #A to: #B].
      'float coordinate' -> [(GeoFigure width: 10 height: 10) point: #A x: 0.5 y: 0].
      'huge coordinate' -> [(GeoFigure width: 10 height: 10) point: #A x: 10000000 y: 0].
      'name used twice' -> [(GeoFigure width: 10 height: 10) point: #A x: 0 y: 0; point: #A x: 1 y: 1].
      'a point is not a line' -> [(GeoFigure width: 10 height: 10) point: #A x: 0 y: 0; point: #B x: 1 y: 1; foot: #H from: #A to: #B].
      'fraction out of the segment' -> [(GeoFigure width: 10 height: 10) point: #A x: 0 y: 0; point: #B x: 1 y: 1; segment: #s from: #A to: #B; pointOn: #P segment: #s at: 2].
      'bad size' -> [GeoFigure width: 0 height: 10]}
  ]
  testBadDefinition: anAssociation [
    <data: #badDefinitions>
    (self expect: anAssociation value) to raise: VectorError
  ]
]

TestCase subclass: GeoViewTest [
  triangle [ ^GeoFigureTest new triangle ]

  testKeyboardMovesTheChosenPoint [
    | v f x |
    f := self triangle.
    v := GeoView on: f.
    (self expect: f selected) to equal: #A.
    v handleKey: Key right; handleKey: Key right; handleKey: Key up.
    (self expect: (f positionOf: #A)) to equal: {12. 79}.
    v handleKey: 32.
    (self expect: f selected) to equal: #B.
    "Space goes through the movable points only: A B C P"
    v handleKey: 32; handleKey: 32.
    (self expect: f selected) to equal: #P.
    "P slides along [AB], which is no longer horizontal: it moves left and stays on it"
    x := f xOf: #P.
    v handleKey: Key left.
    (self expect: (f xOf: #P) < x) to beTrue.
    (self expect: f violations) to equal: #()
  ]
  testMouseDragsAFreePoint [
    | v f s |
    f := self triangle.
    v := GeoView on: f.
    v bounds: (Rect x: 0 y: 0 width: 30 height: 12).
    "8 × 16 pixels per cell: 240 × 192 pixels, 2 pixels per unit"
    s := 2.
    v mouse: (MouseEvent button: 0 action: 0 x: 0 y: 0) atX: 40 * s y: 10 * s.
    (self expect: f selected) to equal: #C.
    v mouse: (MouseEvent button: 0 action: 2 x: 0 y: 0) atX: 60 * s y: 30 * s.
    v mouse: (MouseEvent button: 0 action: 1 x: 0 y: 0) atX: 60 * s y: 30 * s.
    (self expect: (f positionOf: #C)) to equal: {60. 30}.
    (self expect: (f positionOf: #H)) to equal: {60. 80}.
    (self expect: f violations) to equal: #()
  ]
  "done when (#743): a manipulated figure keeps its constraints; console and native checksums"
  testChecksumsOfAManipulatedFigure [
    <timeout: 60000>
    | f v braille native |
    f := self triangle.
    v := GeoView on: f.
    v handleKey: Key down; handleKey: Key down; handleKey: 32; handleKey: 32; handleKey: Key right.
    (self expect: f violations) to equal: #().
    braille := Sha256 hexDigestOf: (VecBraille text: f scene columns: 60 rows: 22).
    native := (f scene formWidth: 240 height: 180) digest.
    (self expect: {braille copyFrom: 1 to: 12. native copyFrom: 1 to: 12}) to equal: self class checksums
  ]
  GeoViewTest class >> checksums [ ^#('2b06acc15f01' '7aee0151b404') ]
]
