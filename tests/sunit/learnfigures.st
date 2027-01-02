"Apprendre (epic #753), step 4 (99-learnfigures.st): the figures of the maths exercises, their SVG
 text, their console form, and their place in the application."

TestCase subclass: MathsFiguresTest [
  testPythagorasItemsHaveATriangleWithTheUnknownSide [
    | g |
    g := ExerciseGenerator forKind: #pythagoras.
    1 to: 20 do: [:seed | | it svg |
      it := g itemFor: seed.
      (self expect: it figure notNil) to beTrue.
      svg := it figure svg.
      (self expect: (svg includesSubstring: '<polygon')) to beTrue.
      (self expect: (svg includesSubstring: '>?</text>')) to beTrue.
      "the answer is never written on the figure"
      (self expect: (svg includesSubstring: '>' , it answer , '</text>')) to beFalse]
  ]
  testFiguresAreReplayedFromTheSeed [
    #(#pythagoras #'affine-image' #percentages #'fraction-sum') do: [:k | | g seed |
      g := ExerciseGenerator forKind: k.
      seed := (1 to: 50) detect: [:i | (g itemFor: i) figure notNil].
      (self expect: (g itemFor: seed) figure fingerprint) to equal: (g itemFor: seed) figure fingerprint]
  ]
  testItemsWithoutFigure [
    (self expect: ((ExerciseGenerator forKind: #'signed-product') itemFor: 1) figure) to beNil
  ]
  testRightTriangleIsToScale [
    | s |
    s := MathsFigures rightTriangleAB: 3 ac: 4 bc: nil.
    "the longer leg (AC = 4) is 80 units long, AB is 60"
    (self expect: (s shapes first points)) to equal: #(20 100 80 100 20 20).
    (self expect: [MathsFigures rightTriangleAB: 3 ac: 4 bc: 5]) to raise: LearnError
  ]
  testAffineGraphMarksTheAbscissa [
    | s |
    s := MathsFigures affineGraphA: 2 b: -3 mark: 4.
    (self expect: (s svg includesSubstring: '<circle cx="85" cy="65"')) to beTrue.
    (self expect: (s svg includesSubstring: '>4</text>')) to beTrue
  ]
  testAffineGraphIsClipped [
    "a steep line stays inside the square of the axes"
    | l |
    l := (MathsFigures affineGraphA: 9 b: 12 mark: 0) shapes detect: [:x | x class == VecLine and: [x style stroke = MathsFigures accent]].
    (self expect: ({l y1. l y2} allSatisfy: [:y | y between: 15 and: 115])) to beTrue
  ]
  testFractionBars [
    | s |
    s := MathsFigures fractionBars: #(#(2 3) #(1 4)).
    (self expect: (s shapes select: [:x | x class == VecRect]) size) to equal: 7.
    (self expect: (s shapes select: [:x | x class == VecRect and: [x style fill notNil]]) size) to equal: 3.
    (self expect: [MathsFigures fractionBars: #(#(5 3))]) to raise: LearnError
  ]
  testPercentBar [
    (self expect: ((MathsFigures percentBar: 25) shapes select: [:x | x style fill notNil]) size) to equal: 25.
    (self expect: (MathsFigures percentBar: 120) shapes size) to equal: 200.
    (self expect: [MathsFigures percentBar: 301]) to raise: LearnError
  ]
  testConsoleForm [
    | lines |
    lines := (MathsFigures rightTriangleAB: 6 ac: 8 bc: nil) brailleColumns: 40 rows: 10.
    (self expect: (lines anySatisfy: [:l | l includesSubstring: '?'])) to beTrue.
    (self expect: (lines anySatisfy: [:l | l includesSubstring: 'A'])) to beTrue
  ]
]

TestCase subclass: LearnToolFigureTest [
  testTheSessionScreenShowsTheItemFigure [
    <timeout: 60000>
    | desktop app s |
    desktop := Desktop on: (Screen width: 110 height: 34).
    app := desktop launch: LearnTool.
    app openOn: ((Learner id: 'ada' name: 'Ada') minutesPerSession: 20; yourself) store: nil day: 1.
    (self expect: app figure scene) to beNil.
    app startSession.
    s := app session.
    [s isOver not and: [s item figure isNil]] whileTrue: [s answer: s item answer. s next].
    (self expect: s isOver) to beFalse.
    app showScreen: #session.
    (self expect: app figure scene notNil) to beTrue.
    (self expect: app figure scene == s item figure) to beTrue.
    app showScreen: #map.
    (self expect: app figure scene) to beNil.
    app quit
  ]
]

TestCase subclass: FigureCostTest [
  "the figure pane of a large native window: the 200 squares of 120 % drawn at 720 × 192 pixels"
  testABusyFigureRastersInBoundedTime [
    <timeout: 20000>
    | f |
    f := VecRaster render: (MathsFigures percentBar: 120) width: 720 height: 192.
    (self expect: f width) to equal: 720
  ]
]
