"City Hall (epic #734), step 10 (99-cityhalltownworld.st): resources and the world. The mine
 closes when the copper price collapses; three reconversion strategies lead to distinct towns."

TestCase subclass: CityWorldTest [
  | sim city |
  setUp [ sim := CitySim scenario: #mineTown seed: 3. city := sim city ]
  mine [ ^city world resource: #mine ]
  "the town after the price shock and the closure, then n months under aStrategy (nil: none)"
  outcome: aStrategy months: n [
    | c |
    c := City fromData: city asData.
    (c world commodity: #copper) shock: -45.
    CityForecast advance: c months: 7.
    aStrategy isNil ifFalse: [c reconvert: aStrategy].
    CityForecast advance: c months: n.
    ^c
  ]

  testEveryGameHasAWorld [
    | v |
    v := CitySim scenario: #dyingVillage seed: 3.
    (self expect: v city world) not to beNil.
    (self expect: v city world resources isEmpty) to beTrue.
    (self expect: v city world commodities size) to equal: 5.
    (self expect: v city resourceJobs) to equal: 0
  ]
  testTheMineTown [
    (self expect: (city population between: 21000 and: 23000)) to beTrue.
    (self expect: city tier) to equal: #midTown.
    (self expect: self mine reserve) to equal: 1800.
    (self expect: self mine isActive) to beTrue.
    (self expect: city resourceJobs) to equal: 1460.
    (self expect: (city depletionEstimate: self mine)) to equal: #(11 18).
    (self expect: (city world resource: #water)) not to beNil
  ]
  testPricesWalkAndStayBounded [
    | c prices |
    c := CityCommodity key: #copper trend: 0 vol: 6.
    prices := (1 to: 600) collect: [:i | c month: (city random: #test). c price].
    (self expect: (prices allSatisfy: [:p | p between: 15 and: 400])) to beTrue.
    (self expect: (prices asSet size)) to beGreaterThan: 10.
    c shock: -45.
    (self expect: c price) to beLessThan: (prices last)
  ]
  testTheWorldIsShared [
    | a b |
    a := CitySim scenario: #dyingVillage seed: 5.
    b := CitySim scenario: #commuterTown seed: 5.
    8 timesRepeat: [a step. b step].
    "two towns of the same seed see the same world prices"
    (self expect: (a city world price: #copper)) to equal: (b city world price: #copper)
  ]
  testTheReserveFallsAndTheEndNarrows [
    | e1 e2 |
    e1 := city depletionEstimate: self mine.
    self mine reserve: 120.
    e2 := city depletionEstimate: self mine.
    (self expect: (e2 at: 2) - e2 first) to beLessThan: (e1 at: 2) - e1 first.
    city resourceMonth: self mine.
    (self expect: self mine reserve) to equal: 110
  ]
  "done when: a mine runs out"
  testTheMineRunsOut [
    | before |
    self mine reserve: 15.
    before := city resourceJobs.
    city resourceMonth: self mine.
    city resourceMonth: self mine.
    (self expect: self mine state) to equal: #depleted.
    (self expect: city resourceJobs) to equal: before - 1400.
    (self expect: (city reconvert: #keepMine)) to equal: #refused
  ]
  "done when: its price collapses"
  testTheMineClosesWhenThePriceCollapses [
    (city world commodity: #copper) price: 50.
    5 timesRepeat: [city resourceMonth: self mine].
    (self expect: self mine isActive) to beTrue.
    city resourceMonth: self mine.
    (self expect: self mine state) to equal: #closed.
    (self expect: self mine jobs) to equal: 0
  ]
  testASubsidyKeepsTheMineOpen [
    | cash |
    (city world commodity: #copper) price: 50.
    (self expect: (city reconvert: #keepMine)) to equal: #ok.
    cash := city budget cash.
    8 timesRepeat: [city resourceMonth: self mine].
    (self expect: self mine isActive) to beTrue.
    (self expect: city budget cash) to beLessThan: cash.
    (self expect: (city reconvert: #heritageTourism)) to equal: #refused
  ]
  testTheCopperFallsTheSecondYear [
    (self expect: (city scheduled anySatisfy: [:x | (x at: 2) == #priceShock and: [(x at: 1) = 60 and: [(x at: 4) = -45]]])) to beTrue
  ]
  testDroughtsGrowWithTheClimate [
    | w r count |
    w := city world.
    count := [:climate | | n | w climate: climate. n := 0.
      r := CityRandom seed: 1 stream: #drought.
      1 to: 1000 do: [:i | (r between: 1 and: 100) <= (4 + w climate) ifTrue: [n := n + 1]]. n].
    (self expect: (count value: 20)) to beGreaterThan: (count value: 0) * 3
  ]
  testADroughtHitsTheWater [
    | h |
    h := city service: #health.
    city droughtMonth.
    (self expect: (city service: #health)) to equal: h - 3
  ]
  testUnknownStrategiesAreRefused [
    (self expect: (city reconvert: #casino)) to equal: #refused.
    (self expect: (sim submit: #reconvert args: #(#industrialZone))) to equal: #ok.
    (self expect: (sim submit: #reconvert args: #(#heritageTourism))) to equal: #refused
  ]
  "done when: three reconversion strategies lead to distinct outcomes"
  testThreeStrategiesLeadToDistinctTowns [
    <timeout: 900000>
    | runs rows |
    runs := #(nil #industrialZone #heritageTourism #keepMine) collect: [:s | self outcome: s months: 48].
    rows := runs collect: [:c | {c unemployment. c budget cash // 1000000. c population // 100. c resourceJobs}].
    Transcript showCr: rows printString.
    (self expect: rows asSet size) to equal: 4.
    "keeping the mine keeps its jobs but costs money"
    (self expect: ((runs at: 4) resourceJobs)) to beGreaterThan: 1000.
    (self expect: ((runs at: 4) unemployment)) to beLessThan: (runs at: 1) unemployment.
    "the industrial zone pays off in jobs after its works"
    (self expect: ((runs at: 2) economy sector: #industry) base) to beGreaterThan: ((runs at: 1) economy sector: #industry) base + 800.
    (self expect: ((runs at: 2) unemployment)) to beLessThan: (runs at: 1) unemployment.
    "tourism: cheaper, more modest"
    (self expect: ((runs at: 3) economy sector: #tourism) base) to beGreaterThan: ((runs at: 1) economy sector: #tourism) base + 300
  ]
  testTheCountryScreenShowsTheWorld [
    | s |
    s := CityScreens text: #nation of: city.
    (self expect: (s indexOfSubstring: 'Cours :') > 0) to beTrue.
    (self expect: (s indexOfSubstring: 'la mine de cuivre') > 0) to beTrue.
    (self expect: (s indexOfSubstring: 'fin annoncée') > 0) to beTrue
  ]
  testDataRoundTrip [
    <timeout: 60000>
    | copy |
    copy := City fromData: city asData.
    (self expect: copy fingerprint) to equal: city fingerprint.
    (self expect: (copy world resource: #mine) reserve) to equal: 1800
  ]
  testAQuarterIsDeterministic [
    <timeout: 900000>
    | other |
    sim run: 13 with: (CityBot named: #austere).
    other := CitySim replay: city.
    (self expect: other city fingerprint) to equal: city fingerprint
  ]
]
