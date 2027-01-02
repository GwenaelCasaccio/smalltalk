"City Hall (epic #734), step 15 (99-cityhallart.st, 99-cityhallview.st): the pictures. A checksum per
 generator, the constraints over a hundred seeds (metal on colour, charges inside the shield,
 districts that touch, texts that hold in their frame), and the town from above drawn again after a
 change against the same town drawn from nothing."

TestCase subclass: CityArtTest [
  any [ ^CityOptions default startTier: #any; yourself ]
  town: seed [ ^(CitySim scenario: #sandbox seed: seed options: self any) city ]
  tier: t seed: seed [ ^CitySim scenario: #sandbox seed: seed options: (CityOptions default startTier: t; yourself) ]
  plans: aBlock [ 1 to: 100 do: [:seed | aBlock value: seed value: (CityBlueprint seed: seed options: self any)] ]

  "metal on colour and colour on metal, over a hundred towns, each rank included"
  testTincturesContrast [
    <timeout: 240000>
    | bad |
    bad := OrderedCollection new.
    self plans: [:seed :p | | a |
      a := CityArms new draw: (CityRandom seed: seed stream: #'art.arms') origin: p origin tier: p tier.
      (a division ~~ #plain and: [(CityArms isMetal: a field) == (CityArms isMetal: a second)]) ifTrue: [bad add: {seed. #field}].
      (a ordinary ~~ #none and: [(CityArms isMetal: a field) == (CityArms isMetal: a ordinaryTincture)]) ifTrue: [bad add: {seed. #ordinary}].
      a charges do: [:c | (CityArms isMetal: (c at: 2)) == (CityArms isMetal: (c at: 6)) ifTrue: [bad add: {seed. c first}]]].
    (self expect: bad asArray) to equal: #()
  ]
  "no part outside the shield: each polygon, cut by the shield, keeps its surface"
  testChargesStayInsideTheShield [
    <timeout: 240000>
    | bad shield |
    bad := OrderedCollection new. shield := CityArms shield.
    self plans: [:seed :p | | a |
      a := CityArms new draw: (CityRandom seed: seed stream: #'art.arms') origin: p origin tier: p tier.
      a parts do: [:part | | pts |
        pts := part first.
        1 to: pts size by: 2 do: [:i |
          "a point is inside a clockwise convex shield when it is on the right of each side"
          (self is: (pts at: i) y: (pts at: i + 1) inside: shield) ifFalse: [bad add: {seed. part}]]]].
    (self expect: bad size) to equal: 0
  ]
  is: x y: y inside: convex [
    | n px py |
    n := convex size. px := convex at: n - 1. py := convex at: n.
    1 to: n by: 2 do: [:i | | qx qy |
      qx := convex at: i. qy := convex at: i + 1.
      ((qx - px) * (y - py)) - ((qy - py) * (x - px)) < -0.01 ifTrue: [^false].
      px := qx. py := qy].
    ^true
  ]
  "the cells cover the map, and one can walk from any district to any other"
  testDistrictsAreConnected [
    <timeout: 240000>
    | bad frame |
    bad := OrderedCollection new. frame := #(0 0 1000 0 1000 1000 0 1000).
    self plans: [:seed :p | | sites cells seen pairs grew total |
      sites := p origin sites collect: [:s | {s at: 2. s at: 3}].
      cells := CityGeometry cells: sites in: frame.
      (cells anySatisfy: [:c | c size < 6]) ifTrue: [bad add: {seed. #empty}].
      total := cells inject: 0 into: [:s :c | s + (CityGeometry areaOf: c)].
      (total - 1000000) abs > 1 ifTrue: [bad add: {seed. #surface}].
      pairs := CityGeometry neighbours: sites in: frame.
      seen := Set new. seen add: 1. grew := true.
      [grew] whileTrue: [
        grew := false.
        pairs do: [:q | (seen includes: q first) == (seen includes: q last) ifFalse: [seen add: q first; add: q last. grew := true]]].
      seen size = sites size ifFalse: [bad add: {seed. #apart}]].
    (self expect: bad asArray) to equal: #()
  ]
  textsOf: aScene outside: w height: h [
    ^aScene flat select: [:x | x isText and: [x x < 0 or: [x y > h or: [x y - x size < -2 or: [x x + (CityArt width: x text at: x size) > (w + 1)]]]]]
  ]
  ranges [ ^#(#(1 25) #(26 50) #(51 75) #(76 100)) ]
  testTextsHoldInTheirFrame: aRange [
    <data: #ranges>
    <timeout: 300000>
    | bad |
    bad := OrderedCollection new.
    aRange first to: (aRange at: 2) do: [:seed | | c |
      c := self town: seed.
      {#front -> (CityPress frontPage: c). #poster -> (CityPress poster: c). #leaflet -> (CityPress leaflet: c). #logo -> (CityLogo of: c). #map -> (CityDrawing map: c layer: #roads)} do: [:a |
        (self textsOf: a value outside: a value width height: a value height) do: [:t | bad add: {seed. a key. t text}]]].
    (self expect: bad asArray) to equal: #()
  ]
  testALongTextIsCutToItsFrame [
    | lines |
    lines := CityArt wrap: 'Le conseil municipal a voté hier soir, après six heures de débats, la construction du nouveau groupe scolaire' size: 11 width: 90 max: 3.
    (self expect: lines size) to equal: 3.
    (self expect: (lines allSatisfy: [:l | (CityArt width: l at: 11) <= 90])) to beTrue.
    (self expect: (CityArt cut: 'Anticonstitutionnellement' size: 20 width: 60) codePoints last) to equal: 16r2026
  ]
  "a checksum per generator: the SHA-256 of the drawing's SVG"
  testChecksums [
    <timeout: 240000>
    | c sums |
    c := (self tier: #midTown seed: 7) city.
    sums := {(CityArms of: c) scene. CityLogo of: c. CitySkyline of: c. CityPortrait of: c mayor in: c. CityPress frontPage: c. CityPress poster: c. CityPress leaflet: c.
      (CityIso on: c) scene: #town} collect: [:s | s fingerprint copyFrom: 1 to: 10].
    (self expect: sums) to equal: #('62bd0be8d0' 'a87954070b' '93a34e6445' 'b540066fb7' 'ae55753431' 'bd42665021' '0d971c3793' '99879c9b33')
  ]
  "looking at the pictures does not move the game"
  testPicturesLeaveTheGameAlone [
    <timeout: 240000>
    | sim before |
    sim := self tier: #smallTown seed: 9. sim run: 3. before := sim city fingerprint.
    (CityArms of: sim city) scene. CitySkyline of: sim city. CityPress frontPage: sim city. CityPress poster: sim city.
    (CityIso on: sim city) scene: #town. CityScreens lines: #view of: sim city.
    (self expect: sim city fingerprint) to equal: before
  ]
  "what the mayor does not know never shows: another truth, the same pictures"
  testPicturesReadOnlyWhatIsSeen [
    <timeout: 240000>
    | sim c a b |
    sim := self tier: #midTown seed: 12. c := sim city.
    a := (CityScreens text: #view of: c).
    c cohorts do: [:k | 1 to: 10 do: [:i | k opinion at: i put: 77]]. c scandalRisk: 900. c service: #roads put: 3.
    c people do: [:p | p loyalty: -90; integrity: 1].
    c createAffair: #bribe gravity: 80 target: #mayor.
    b := (CityScreens text: #view of: c).
    (self expect: b) to equal: a
  ]
  "incremental = full repaint: the same CityIso after each change, against a new one"
  testTheTownDrawnAgainIsTheTownDrawnFromNothing [
    <timeout: 600000>
    | sim c iso check |
    sim := self tier: #largeCity seed: 5. c := sim city. iso := CityIso on: c.
    check := [:what | | fresh |
      fresh := CityIso on: c. fresh hour: iso hour.
      (self expect: {what. (iso scene: #district district: 1) svg hash}) to equal: {what. (fresh scene: #district district: 1) svg hash}].
    check value: #start.
    c projects add: (CityProject id: c newId key: #parking cost: 1000 subsidy: 0 weeks: 10 service: #roads delta: 1). check value: #site.
    (c economy sector: #industry) health: 10. check value: #closed.
    c union strike: 3. check value: #crowd.
    iso hour: 23. check value: #night.
    c advanceWeek. 30 timesRepeat: [c advanceWeek]. check value: #summer
  ]
  "each change is seen"
  testWhatHappensShows [
    <timeout: 600000>
    | sim c seen shows |
    sim := self tier: #largeCity seed: 5. c := sim city. seen := OrderedCollection new.
    shows := [| h | h := ((CityIso on: c) scene: #town) svg hash. (seen includes: h) ifTrue: [false] ifFalse: [seen add: h. true]].
    (self expect: shows value) to beTrue.
    c projects add: (CityProject id: c newId key: #parking cost: 1000 subsidy: 0 weeks: 10 service: #roads delta: 1).
    (self expect: shows value) to beTrue.
    c union strike: 3.
    (self expect: shows value) to beTrue.
    26 timesRepeat: [c advanceWeek].
    (self expect: shows value) to beTrue.
    c startWar. c nearFront.
    (self expect: shows value) to beTrue.
    (self expect: shows value) to beFalse
  ]
  testZoomsAndBadArguments [
    <timeout: 240000>
    | iso |
    iso := CityIso on: (self tier: #village seed: 3) city.
    (self expect: ((CityIso zooms collect: [:z | (iso scene: z) shapes size]) allSatisfy: [:k | k between: 20 and: VecScene maxShapes])) to beTrue.
    (self expect: [iso scene: #moon]) to raise: CityError.
    (self expect: [iso scene: #town district: 99]) to raise: CityError
  ]
  testTheFaceFollowsTheRelation [
    | c p a b |
    c := (self tier: #village seed: 3) city. p := c councillors last.
    p relation: 60. a := (CityPortrait of: p in: c) fingerprint.
    p relation: -80. b := (CityPortrait of: p in: c) fingerprint.
    (self expect: a = b) to beFalse.
    (self expect: (#(-100 -40 -39 -5 0 30 31 100) collect: [:n | CityPortrait moodOf: n])) to equal: #(#angry #angry #cold #neutral #neutral #neutral #warm #warm)
  ]
  testTheLogoChangesWithTheEvent [
    | c a |
    c := (self tier: #midTown seed: 3) city. a := (CityLogo of: c) fingerprint.
    (self expect: (CityLogo isUsedBy: c)) to beTrue.
    c flag: #newLogo.
    (self expect: (CityLogo of: c) fingerprint = a) to beFalse.
    c flag: #armsOnly.
    (self expect: (CityLogo isUsedBy: c)) to beFalse.
    (self expect: (CityLogo isUsedBy: (self tier: #village seed: 3) city)) to beFalse
  ]
  "the flat raster: a square, its border, the average of four pixels"
  testTheRaster [
    | s f |
    s := CityScene width: 10 height: 10. s background: 16rFFFFFF.
    s rect: 2 y: 2 width: 4 height: 4 fill: 16rFF0000.
    f := s formWidth: 10 height: 10.
    (self expect: (f pixelAtX: 3 y: 3)) to equal: 16rFF0000.
    (self expect: (f pixelAtX: 0 y: 0)) to equal: 16rFFFFFF.
    (self expect: (f pixelAtX: 8 y: 8)) to equal: 16rFFFFFF.
    (self expect: [s formWidth: 0 height: 10]) to raise: VectorError.
    (self expect: [s formWidth: 100000 height: 100000]) to raise: VectorError
  ]
  testLinesOfTheRasterInEveryDirection [
    #(#(1 1 18 1) #(18 1 1 1) #(3 1 3 18) #(3 18 3 1) #(1 1 18 9) #(18 9 1 1) #(1 18 9 1) #(9 1 1 18) #(5 5 5 5)) do: [:p | | s f |
      s := CityScene width: 20 height: 20.
      s path: p color: 0 width: 1.
      f := CityRaster paint: s width: 20 height: 20 inks: false.
      (self expect: {p. f pixelAtX: p first y: (p at: 2)}) to equal: {p. 0}.
      (self expect: {p. f pixelAtX: (p at: 3) y: (p at: 4)}) to equal: {p. 0}]
  ]
  testTheWindowZoomsAndMoves [
    <timeout: 300000>
    | v |
    v := CityIsoView on: (self tier: #village seed: 3) city.
    (self expect: v zoom) to equal: #town.
    (self expect: (v handleKey: $+ value)) to beTrue.
    (self expect: v zoom) to equal: #district.
    v handleKey: Key right. (self expect: v district) to equal: 2.
    v handleKey: Key left. v handleKey: Key left. (self expect: v district) to equal: v iso districts.
    v handleKey: $h value. (self expect: v iso hour) to equal: 15.
    v handleKey: $- value. v handleKey: $- value. (self expect: v zoom) to equal: #town.
    (self expect: (v handleKey: $z value)) to beFalse
  ]
  testTheViewRecordsValidTiles [
    <timeout: 300000>
    | r |
    r := PixelRecorder width: 240 height: 150.
    (CityIsoView on: (self tier: #village seed: 3) city) record: r.
    (self expect: (r ops notEmpty and: [r ops allSatisfy: [:op | op first == #image and: [PixelLook isValidPixelOp: op]]])) to beTrue
  ]
  testTheViewScreen [
    <timeout: 240000>
    | t c |
    c := (self tier: #midTown seed: 7) city.
    t := CityScreens text: #view of: c.
    (self expect: (t includesSubstring: c name)) to beTrue.
    (self expect: (t includesSubstring: 'Son passé')) to beTrue.
    (self expect: (t includesSubstring: 'Blason')) to beTrue.
    (self expect: (t codePoints anySatisfy: [:cp | cp > 16r2800 and: [cp <= 16r28FF]])) to beTrue
  ]
  testTheSandboxPrompt [
    | sim |
    sim := CityHallTool sandbox: '12 village calm'.
    (self expect: sim city tier) to equal: #village.
    (self expect: sim city seed) to equal: 12.
    (self expect: sim city origin profile) to equal: #calm.
    (self expect: (CityHallTool sandbox: '12') city seed) to equal: 12.
    #('' 'abc' '12 moon' '12 village dusk' '12 village dark' '1 2 3 4' '9999999999') do: [:s |
      (self expect: [CityHallTool sandbox: s]) to raise: CityError]
  ]
]
