"IHM native, étape 2 : contours, rastérisation en virgule fixe, couverture (st/kernel/91-raster.st)"
TestCase subclass: RasterTest [
  cov: aPath w: w h: h [ ^Rasterizer coverageOf: aPath width: w height: h ]
  rows: aCoverage [ ^(0 to: aCoverage height - 1) collect: [:y | (0 to: aCoverage width - 1) collect: [:x | aCoverage alphaAtX: x y: y]] ]

  testIntegerRectangleIsExact [
    | c |
    c := self cov: (Path rectX: 1 y: 1 width: 4 height: 3) w: 6 h: 5.
    (self expect: (self rows: c) asArray) to equal: #(#(0 0 0 0 0 0) #(0 255 255 255 255 0) #(0 255 255 255 255 0) #(0 255 255 255 255 0) #(0 0 0 0 0 0)).
    (self expect: c area) to equal: 12.0
  ]
  testHalfPixelEdgesGiveHalfCoverage [
    | c |
    c := self cov: (Path rectX: 0.5 y: 0.5 width: 2 height: 2) w: 4 h: 3.
    (self expect: (self rows: c) asArray) to equal: #(#(64 128 64 0) #(128 255 128 0) #(64 128 64 0))
  ]
  "le sens de parcours ne change pas la couverture"
  testOrientationDoesNotMatter [
    | a b |
    a := self cov: (Path rectX: 0.25 y: 1 width: 3 height: 2) w: 5 h: 4.
    b := self cov: (Path new rectX: 0.25 y: 1 width: 3 height: 2 reverse: true; yourself) w: 5 h: 4.
    (self expect: a alphas) to equal: b alphas
  ]
  testCircleAreaIsClose [
    | c exact |
    c := self cov: (Path ellipseX: 1 y: 1 width: 20 height: 20) w: 22 h: 22.
    exact := Float pi * 100.
    (self expect: (c area - exact) abs / exact < 0.02) to beTrue.
    "symétrique"
    (self expect: (c alphaAtX: 3 y: 11)) to equal: (c alphaAtX: 18 y: 11).
    (self expect: (c alphaAtX: 11 y: 3)) to equal: (c alphaAtX: 11 y: 18)
  ]
  testHolesNonZeroAndEvenOdd [
    | ring same eo |
    ring := Path new ellipseX: 0 y: 0 width: 10 height: 10; ellipseX: 3 y: 3 width: 4 height: 4 reverse: true; yourself.
    (self expect: ((self cov: ring w: 10 h: 10) alphaAtX: 5 y: 5)) to equal: 0.
    "même sens : en non nul le centre est plein, en pair-impair c'est un trou"
    same := Path new ellipseX: 0 y: 0 width: 10 height: 10; ellipseX: 3 y: 3 width: 4 height: 4; yourself.
    (self expect: ((self cov: same w: 10 h: 10) alphaAtX: 5 y: 5)) to equal: 255.
    eo := Rasterizer coverageOf: same width: 10 height: 10 rule: #evenOdd.
    (self expect: (eo alphaAtX: 5 y: 5)) to equal: 0.
    (self expect: (eo alphaAtX: 1 y: 5)) to equal: 255
  ]
  "deux formes qui se recouvrent en non nul : 255, jamais plus"
  testOverlapClampsAtFull [
    | p c |
    p := Path new rectX: 0 y: 0 width: 3 height: 1; rectX: 1 y: 0 width: 3 height: 1; yourself.
    c := self cov: p w: 5 h: 1.
    (self expect: (self rows: c) first asArray) to equal: #(255 255 255 255 0)
  ]
  testClippedOnEverySide [
    | c |
    c := self cov: (Path rectX: -5 y: -5 width: 8 height: 20) w: 6 h: 3.
    (self expect: (self rows: c) asArray) to equal: #(#(255 255 255 0 0 0) #(255 255 255 0 0 0) #(255 255 255 0 0 0)).
    c := self cov: (Path rectX: 4 y: 1 width: 8 height: 20) w: 6 h: 3.
    (self expect: (self rows: c) asArray) to equal: #(#(0 0 0 0 0 0) #(0 0 0 0 255 255) #(0 0 0 0 255 255)).
    c := self cov: (Path rectX: 10 y: 10 width: 3 height: 3) w: 6 h: 3.
    (self expect: c isBlank) to beTrue.
    "un bord gauche hors de l'image, en biais"
    c := self cov: (Path new moveTo: -4 y: 0; lineTo: 2 y: 0; lineTo: 2 y: 2; lineTo: -2 y: 2; close; yourself) w: 3 h: 2.
    (self expect: (self rows: c) asArray) to equal: #(#(255 255 0) #(255 255 0))
  ]
  testDegenerateShapes [
    (self expect: (self cov: Path new w: 4 h: 4) isBlank) to beTrue.
    (self expect: (self cov: (Path new moveTo: 0 y: 1; lineTo: 4 y: 1; yourself) w: 4 h: 4) isBlank) to beTrue.
    (self expect: (self cov: (Path rectX: 0 y: 0 width: 3 height: 3) w: 0 h: 0) alphas size) to equal: 0
  ]
  testLimits [
    (self expect: [Rasterizer coverageOf: Path new width: -1 height: 3]) to raise: RasterError.
    (self expect: [Rasterizer coverageOf: Path new width: 100000 height: 100000]) to raise: RasterError.
    "une courbe démesurée reste bornée en segments"
    (self expect: (Path new moveTo: 0 y: 0; quadTo: 1.0e9 y: 1.0e9 x: 0 y: 2.0e9; yourself) segmentCount) to beAtMost: 64.
    (self expect: (Path new moveTo: 0 y: 0; curveTo: 1.0e9 y: 0 c2x: 1.0e9 y: 1.0e9 x: 0 y: 1.0e9; yourself) segmentCount) to beAtMost: 128
  ]
  testThickLine [
    | c |
    c := self cov: (Path new lineFromX: 0 y: 1.5 toX: 5 y: 1.5 width: 1; yourself) w: 5 h: 3.
    (self expect: (self rows: c) asArray) to equal: #(#(0 0 0 0 0) #(255 255 255 255 255) #(0 0 0 0 0)).
    c := self cov: (Path new lineFromX: 0 y: 0 toX: 6 y: 6 width: 1.5; yourself) w: 6 h: 6.
    (self expect: (c alphaAtX: 3 y: 3)) to beAtLeast: 200.
    (self expect: (c alphaAtX: 5 y: 0)) to equal: 0
  ]
  testTransformAndSnap [
    | p q |
    p := Path rectX: 0 y: 0 width: 2 height: 1.
    q := p scaleX: 1.5 y: 1.5 translateX: 0.2 y: 0.
    (self expect: q bounds) to equal: {0.2. 0.0. 3.2. 1.5}.
    (self expect: q snapped bounds) to equal: #(0.0 0.0 3.0 2.0).
    (self expect: Path new bounds) to beNil
  ]
  testRunsSkipEmptyPixels [
    | c |
    c := self cov: (Path rectX: 0.5 y: 0 width: 2 height: 1) w: 5 h: 2.
    (self expect: c runs first) to equal: #(0 1 128 1 1 255 2 1 128).
    (self expect: (c runs at: 2)) to equal: #()
  ]
  "les plages calculées par le rastériseur au passage sont celles que Coverage>>runs tire des alphas
   (formes pleines, trous, pair-impair, coupées aux bords, glyphes)"
  testRunsFromTheRasterizerMatchTheAlphas [
    | shapes face |
    shapes := OrderedCollection new.
    shapes add: {Path ellipseX: 1 y: 1 width: 20 height: 20. 22. 22. #nonzero}.
    shapes add: {Path new ellipseX: 0 y: 0 width: 10 height: 10; ellipseX: 3 y: 3 width: 4 height: 4; yourself. 10. 10. #evenOdd}.
    shapes add: {Path new ellipseX: -3 y: -2 width: 12 height: 9; rectX: 2.3 y: 1.7 width: 9 height: 3; yourself. 7. 6. #nonzero}.
    shapes add: {Path new rectX: 0 y: 0 width: 3 height: 1; rectX: 1 y: 0 width: 3 height: 1; yourself. 5. 1. #nonzero}.
    shapes add: {Path rectX: 0.5 y: 0 width: 2 height: 1. 5. 2. #nonzero}.
    shapes add: {Path new lineFromX: 0.2 y: 7.5 toX: 13.9 y: 0.4 width: 1.3; yourself. 14. 8. #evenOdd}.
    face := Fonts face: #sans.
    #(65 103 38 64 233) do: [:cp |
      shapes add: {face pathOf: (face glyphFor: cp) scaleX: 30 / face unitsPerEm y: 30 / face unitsPerEm originX: 2 y: 26. 34. 34. #nonzero}].
    shapes do: [:t | | c fresh |
      c := Rasterizer coverageOf: (t at: 1) width: (t at: 2) height: (t at: 3) rule: (t at: 4).
      fresh := Coverage width: c width height: c height alphas: c alphas.
      (self expect: c runs) to equal: fresh runs]
  ]
  testDrawOnFormComposesAndKeepsTheBackground [
    | c f |
    c := self cov: (Path rectX: 0.5 y: 0 width: 1 height: 1) w: 3 h: 1.
    f := Form width: 3 height: 1 color: 16r00FF00.
    c drawOn: f atX: 0 y: 0 ink: 0 paper: 16rFFFFFF.
    "pixels partiels : mélange encre/fond prévu ; pixel vide : la couleur déjà là reste"
    (self expect: {f pixelAtX: 0 y: 0. f pixelAtX: 1 y: 0. f pixelAtX: 2 y: 0}) to equal: {16r7F7F7F. 16r7F7F7F. 16r00FF00}.
    f := (self cov: (Path rectX: 1 y: 0 width: 1 height: 1) w: 3 h: 1) formInk: 0 paper: 16rFFFFFF.
    (self expect: {f pixelAtX: 0 y: 0. f pixelAtX: 1 y: 0. f pixelAtX: 2 y: 0}) to equal: {16rFFFFFF. 0. 16rFFFFFF}
  ]
  testDrawOnFormIsClipped [
    | c f |
    c := self cov: (Path rectX: 0 y: 0 width: 3 height: 3) w: 3 h: 3.
    f := Form width: 2 height: 2 color: 16rFFFFFF.
    c drawOn: f atX: -1 y: 1 ink: 0 paper: 16rFFFFFF.
    (self expect: (f asciiWith: (Dictionary new at: 0 put: $#; at: 16rFFFFFF put: $.; yourself))) to equal: '..
##'
  ]
  testCompositionTableIsCached [
    (self expect: (Coverage lutInk: 1 paper: 2)) to beIdenticalTo: (Coverage lutInk: 1 paper: 2).
    (self expect: ((Coverage lutInk: 0 paper: 16rFFFFFF) copyFrom: 1 to: 4) asArray) to equal: #(255 255 255 255).
    (self expect: ((Coverage lutInk: 0 paper: 16rFFFFFF) copyFrom: 1021 to: 1024) asArray) to equal: #(0 0 0 255)
  ]
]
