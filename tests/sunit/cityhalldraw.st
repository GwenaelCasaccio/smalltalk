"City Hall (epic #734), step 8 (99-cityhalldraw.st): the drawings (map, chamber, chart) in their
 three outputs (SVG, Braille cells, native raster tiles) and the exports to the system tools."

TestCase subclass: CityDrawTest [
  | sim city |
  setUp [ sim := CitySim scenario: #midTown seed: 3. city := sim city ]
  village [ ^(CitySim scenario: #dyingVillage seed: 3) city ]

  testLayersFollowTheTown [
    (self expect: (CityDrawing layersOf: self village) asArray) to equal: #(#approval #roads).
    (self expect: (CityDrawing layersOf: city) asArray) to equal: #(#approval #roads #housing #vacancy).
    (self expect: (CityDrawing layersOf: (CitySim scenario: #industrialCity seed: 3) city) asArray) to equal: #(#approval #roads #housing #vacancy #councils)
  ]
  testTheMapHasADistrictPerPolygon [
    | s polys texts |
    s := CityDrawing map: city layer: #housing.
    polys := s flat select: [:x | x class == VecPolyline and: [x closed and: [x style stroke = 16r333333]]].
    texts := s flat select: [:x | x isText].
    (self expect: polys size) to equal: city districts size.
    (self expect: (texts collect: [:t | t text]) asArray) to equal: (city districts collect: [:d | d name]) asArray
  ]
  "nothing known yet: every district of a perceived layer is hatched; the truth is never hatched"
  testUnknownIsHatchedAndTheTruthIsNot [
    | hatched |
    hatched := [:s | (s shapes select: [:x | x class == VecGroup]) size].
    (self expect: (hatched value: (CityDrawing map: city layer: #approval))) to equal: city districts size.
    (self expect: (hatched value: (CityDrawing map: city layer: #approval truth: true))) to equal: 0.
    (self expect: (hatched value: (CityDrawing map: city layer: #housing))) to equal: 0
  ]
  "each stripe lies inside its district"
  testTheHatchingStaysInItsDistrict [
    (CityDrawing polygonsOf: city) do: [:p | | y0 y1 x0 x1 |
      x0 := x1 := p first. y0 := y1 := p at: 2.
      1 to: p size by: 2 do: [:i | x0 := x0 min: (p at: i). x1 := x1 max: (p at: i). y0 := y0 min: (p at: i + 1). y1 := y1 max: (p at: i + 1)].
      (CityDrawing hatching: p) shapes do: [:l |
        (self expect: (l x1 >= x0 and: [l x2 <= x1 and: [l y1 >= y0 and: [l y1 <= y1]]])) to beTrue]]
  ]
  testAFreshReadingRemovesTheHatching [
    | r |
    r := CityReading indicator: #approval source: #poll measured: 0 received: 0 value: 10 width: 2 truth: 10.
    city info receive: r.
    (self expect: ((CityDrawing value: #approval district: city districts first city: city truth: false) at: 2)) to beFalse.
    (self expect: ((CityDrawing value: #approval district: city districts first city: city truth: false) first)) to equal: 55
  ]
  testTheMapIsStableAndChangesWithTheLayer [
    | a b |
    a := (CityDrawing map: city layer: #housing) fingerprint.
    (self expect: (CityDrawing map: city layer: #housing) fingerprint) to equal: a.
    b := (CityDrawing map: city layer: #vacancy) fingerprint.
    (self expect: a = b) to beFalse
  ]
  testTheChamberHasASeatPerCouncillor [
    | s |
    s := CityDrawing chamber: city.
    (self expect: (s flat select: [:x | x class == VecCircle]) size) to equal: city councillors size.
    (self expect: ((s flat collect: [:x | x style fill]) includes: 16r1F3A93)) to beTrue
  ]
  testTheChartHasABandAndTheTruthInTheReplay [
    <timeout: 120000>
    | s t |
    sim run: 16 with: (CityBot named: #austere).
    s := CityDrawing chart: city indicator: #approval truth: false.
    t := CityDrawing chart: city indicator: #approval truth: true.
    (self expect: (city info history: #approval) size) to beGreaterThan: 1.
    (self expect: (s flat select: [:x | x class == VecPolyline]) size) to equal: 2.
    (self expect: (t flat select: [:x | x class == VecPolyline]) size) to equal: 3
  ]
  testTheSvgExport [
    | svg |
    svg := (CityDrawing map: city layer: #housing) svg.
    (self expect: (svg startsWith: '<svg')) to beTrue.
    (self expect: (svg includesSubstring: 'Les Tilleuls')) to beTrue
  ]
  "native: the raster goes to the display as bounded image tiles"
  testTheNativeViewRecordsValidTiles [
    <timeout: 300000>
    | r |
    r := PixelRecorder width: 200 height: 120.
    (VecView on: (CityDrawing chamber: city)) record: r.
    (self expect: r ops isEmpty) to beFalse.
    (self expect: (r ops allSatisfy: [:op | op first == #image and: [PixelLook isValidPixelOp: op]])) to beTrue
  ]
  "done when: every main screen has its checksum in console and native; the drawings' checksums
   are the SHA-256 of their SVG (the native raster is drawn from it)"
  testDrawingChecksums [
    (self expect: ((Array with: (CityDrawing map: city layer: #housing) with: (CityDrawing chamber: city))
      collect: [:s | s fingerprint copyFrom: 1 to: 12])) to equal: #('04eea9d66161' '45ae8a8ebda3')
  ]
  testTheMapScreen [
    <timeout: 120000>
    | t |
    t := CityScreens text: #map of: city.
    (self expect: (t indexOfSubstring: 'Plan : popularité') > 0) to beTrue.
    (self expect: (t indexOfSubstring: 'Les Tilleuls : grand ensemble') > 0) to beTrue.
    (self expect: (t indexOfSubstring: 'Salle du conseil') > 0) to beTrue.
    (self expect: (t codePoints anySatisfy: [:cp | cp > 16r2800 and: [cp <= 16r28FF]])) to beTrue
  ]
  testTheBudgetInASheet [
    | s |
    s := CityExport budget: city.
    (self expect: (s at: 'A2')) to equal: (CityText at: #'city.line.property').
    (self expect: (s at: 'B2')) to equal: (city revenueLines first at: 2).
    (self expect: (s at: 'B' , (3 + city revenueLines size + city expenseLines size) printString)) to equal: city grossSavings
  ]
  testTheAgenda [
    | cal |
    cal := CityExport agenda: city.
    (self expect: cal events size) to beGreaterThan: 1.
    (self expect: (cal events anySatisfy: [:e | e title = (CityText at: #'city.export.election')])) to beTrue
  ]
  testTheProgrammeAsAnOutline [
    | o |
    city promises add: (CityPromise topic: #school week: 0 baseline: 50 deadline: 100).
    o := CityExport programme: city.
    (self expect: o children size) to equal: 1.
    (self expect: o children first children size) to equal: 1
  ]
]
