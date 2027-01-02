"City Hall (epic #734), step 6 (99-cityhalltowneconomy.st): the mid-size town and the local economy.
 The loops of the plan (section 4.6) are watched with CityForecast, which runs the economic model
 alone on a copy: each loop test compares a lever against the same town without it."

TestCase subclass: CityEconomyTest [
  | sim city |
  setUp [ sim := CitySim scenario: #midTown seed: 3. city := sim city ]
  "the forecast of a copy of the town after aBlock changed it"
  forecast: months after: aBlock [
    | c |
    c := City fromData: city asData.
    aBlock value: c.
    ^c forecast: months
  ]
  mobile: aForecastCity [ ^#(#executives #wealthyFamilies #youngWorkers) inject: 0 into: [:s :g | s + (aForecastCity populationOf: g)] ]
  "the copy of the town at the end of a run of the economic model"
  run: months after: aBlock [
    | c |
    c := City fromData: city asData.
    aBlock value: c.
    CityForecast advance: c months: months.
    ^c
  ]
  badStaffing [ ^#(69 131 -5) ]

  testTheMidTownScenario [
    (self expect: city name) to equal: 'Sainte-Claire'.
    (self expect: city population) to equal: 28000.
    (self expect: city tier) to equal: #midTown.
    (self expect: city council members size) to equal: 35.
    (self expect: city hasEconomy) to beTrue.
    (self expect: city economy rating) to equal: #A.
    (self expect: city unemployment) to beAtMost: 10.
    #(#manager #dgaResources #dgaTechnical #dgaPopulation #finance #hr #works #education #cabinetDirector) do: [:r |
      (self expect: (city post: r) isVacant) to beFalse].
    (self expect: ((city post: #finance) reportsTo)) to equal: #dgaResources.
    (self expect: city tierObject attention) to equal: 14.
    (self expect: (city info source: #financeReport)) not to beNil
  ]
  testTheMidTownSurvivesASaveAndReload [
    | copy |
    copy := City fromData: city asData.
    (self expect: copy fingerprint) to equal: city fingerprint.
    (self expect: copy economy jobs) to equal: city economy jobs
  ]
  testTheEconomyScreen [
    | s |
    s := CityScreens text: #economy of: city.
    (self expect: ((s indexOfSubstring: 'Note A (marge 100 pb)') > 0)) to beTrue.
    (self expect: ((s indexOfSubstring: 'Commerce de centre-ville') > 0)) to beTrue.
    (self expect: ((s indexOfSubstring: 'Les Tilleuls') > 0)) to beTrue.
    (self expect: (CityScreens checksum: #economy of: city) size) to equal: 64.
    (self expect: ((CityScreens text: #economy of: (CitySim scenario: #dyingVillage seed: 3) city) indexOfSubstring: '10 000 habitants') > 0) to beTrue
  ]

  "--- tiers: a small town past 10 000 becomes a mid-size town, and back below 9 000"
  testCrossingTenThousandBuildsTheDirections [
    <timeout: 120000>
    | s c |
    s := CitySim scenario: #commuterTown seed: 3.
    c := s city.
    c tier: #smallTown.
    c cohorts do: [:k | k size: k size * 6].
    c changed.
    s run: 5.
    (self expect: c tier) to equal: #midTown.
    (self expect: c hasEconomy) to beTrue.
    (self expect: (c post: #finance) isVacant) to beFalse.
    (self expect: (c openDossiers anySatisfy: [:d | d event == #midThreshold])) to beTrue.
    (self expect: (c chronicle anySatisfy: [:n | n key == #'city.note.tierUpMid'])) to beTrue
  ]
  testFallingBelowNineThousandLeavesTheTier [
    city cohorts do: [:k | k size: k size * 3 // 10].
    city changed.
    sim run: 5.
    (self expect: city tier) to equal: #smallTown
  ]

  "--- loop 1, the town centre: a cleaner centre draws shops and raises prices; modest households leave"
  testLoopOneTheTownCentre [
    <timeout: 300000>
    | a b |
    a := self run: 36 after: [:c | c service: #cleanliness put: 95. c service: #roads put: 80].
    b := self run: 36 after: [:c | ].
    (self expect: (a economy sector: #centreRetail) health) to beGreaterThan: (b economy sector: #centreRetail) health.
    (self expect: a economy priceIndex) to beGreaterThan: b economy priceIndex.
    (self expect: (a populationOf: #modestFamilies) * 1000 // a population) to beLessThan: (b populationOf: #modestFamilies) * 1000 // b population
  ]
  "--- loop 2, the tax spiral: a heavy property tax drives the mobile households out"
  testLoopTwoTheTaxSpiral [
    <timeout: 300000>
    | a b |
    a := self run: 48 after: [:c | c budget rate: #property put: 3400].
    b := self run: 48 after: [:c | ].
    (self expect: (self mobile: a)) to beLessThan: (self mobile: b).
    "the revenue rises less than the rate: 3 400 / 2 400 is +41 %"
    (self expect: (a taxRevenue: #property) * 100 // (b taxRevenue: #property)) to beLessThan: 141
  ]
  "--- loop 3, debt and rating: heavy borrowing lowers the rating, and the next loans cost more"
  testLoopThreeDebtAndRating [
    <timeout: 300000>
    | a |
    a := self run: 13 after: [:c | c loans add: (CityLoan id: c newId principal: 30000000 remaining: 30000000 rateBp: 400 years: 20)].
    (self expect: (City ratings indexOf: a economy rating)) to beGreaterThan: (City ratings indexOf: #A).
    (self expect: a newLoanRate) to beGreaterThan: city newLoanRate.
    (self expect: (#(#watch #alert #red) includes: a financeAlert)) to beTrue
  ]
  "--- loop 4, densification: land open for building brings homes, families, pupils, prefabricated classrooms"
  testLoopFourDensification [
    <timeout: 300000>
    | a b |
    a := self run: 48 after: [:c | c townPlan zoning: #dense].
    b := self run: 48 after: [:c | c townPlan zoning: #green].
    (self expect: a economy homes) to beGreaterThan: b economy homes.
    (self expect: a economy priceIndex) to beLessThan: b economy priceIndex.
    (self expect: a pupils) to beGreaterThan: b pupils.
    (self expect: (a service: #school)) to beAtMost: (b service: #school)
  ]
  "--- loop 5, organisation: fewer staff, more absence, services that slip"
  testLoopFiveOrganisation [
    <timeout: 300000>
    | a b |
    a := self run: 24 after: [:c | c economy staffing: 75].
    b := self run: 24 after: [:c | ].
    (self expect: a economy absenteeism) to beGreaterThan: b economy absenteeism.
    (self expect: (a service: #cleanliness)) to beLessThan: (b service: #cleanliness).
    (self expect: a staffCost) to beLessThan: b staffCost
  ]
  "--- loop 6, information: the directions report every quarter, late, through their chain"
  testLoopSixDirectionReports [
    <timeout: 300000>
    | r |
    sim run: 20.
    r := (city info history: #cash) detect: [:x | x source == #financeReport] ifNone: [nil].
    (self expect: r) not to beNil.
    (self expect: r received - r measured) to equal: 6
  ]

  "--- the regional audit chamber, concessions, tenders, polls, staff levels"
  testTheAuditChamberSeesThroughAConcession [
    | pool |
    city delegatePool: #concession.
    pool := city economy utility: #pool.
    pool quality: 50.
    city economy auditNext: 0.
    city auditChamber: (city random: #economy).
    (self expect: pool perceived) to equal: 50.
    (self expect: (city chronicle anySatisfy: [:n | n key == #'city.note.audit.critical'])) to beTrue.
    (self expect: city economy auditNext) to beAtLeast: 234
  ]
  testAConcessionSlipsMoreThanPeopleSee [
    <timeout: 300000>
    | a pool |
    a := self run: 37 after: [:c | c delegatePool: #concession].
    pool := a economy utility: #pool.
    (self expect: pool quality) to beLessThan: pool perceived.
    (self expect: (a budget recurring anySatisfy: [:x | (x at: 2) == #pool])) to beTrue
  ]
  testWorksGoThroughATender [
    | p |
    CityEffects apply: #(#(#project #pedestrianCentre 2000000 30 40 #cleanliness 10)) to: city sim: sim.
    p := city projects last.
    (self expect: p weeks) to beAtLeast: 40 + 13.
    (self expect: p weeks) to beAtMost: 40 + 39
  ]
  testAVillageHasNoTender [
    | s p |
    s := CitySim scenario: #dyingVillage seed: 3.
    CityEffects apply: #(#(#project #pedestrianCentre 2000000 30 40 #cleanliness 10)) to: s city sim: s.
    p := s city projects last.
    (self expect: p weeks) to equal: 40
  ]
  testAPollCostsAndArrivesInThreeWeeks [
    | cash |
    cash := city budget cash.
    (self expect: (sim submit: #survey args: #())) to equal: #ok.
    (self expect: city budget cash) to equal: cash - 15000.
    sim run: 4.
    (self expect: ((city info history: #approval) anySatisfy: [:x | x source == #poll])) to beTrue
  ]
  testStaffLevels [
    (self expect: (sim submit: #staffing args: #(85))) to equal: #ok.
    (self expect: city economy staffing) to equal: 85.
    (self expect: ((CitySim scenario: #dyingVillage seed: 3) city setStaffing: 90)) to equal: #refused
  ]
  testBadStaffingIsRefused: n [
    <data: #badStaffing>
    (self expect: (sim submit: #staffing args: {n})) to equal: #refused.
    (self expect: city economy staffing) to equal: 100
  ]
  "--- loans: fixed, variable, structured"
  testAStructuredLoanExplodesAfterThreeYears [
    | l |
    city takeLoan: 2000000 years: 15 kind: #structured.
    l := city loans last.
    (self expect: l kind) to equal: #structured.
    (self expect: l rateBp) to equal: 150.
    city repriceLoans.
    (self expect: l rateBp) to equal: 150.
    l kind: #structured margin: 0 since: -200.
    city flags at: #currency put: 130.
    city repriceLoans.
    (self expect: l rateBp) to beAtLeast: 150 + (24 * 60)
  ]
  testAVariableLoanFollowsTheNationalRate [
    | l |
    city takeLoan: 1000000 years: 10 kind: #variable.
    l := city loans last.
    (self expect: l margin) to equal: 100.
    city country loanRateBp: 700.
    city repriceLoans.
    (self expect: l rateBp) to equal: 800.
    (self expect: city loans first rateBp) to equal: 350
  ]
  testAPublicCompanyIsSeenAsItIs [
    city delegatePool: #company.
    (self expect: (city economy utility: #pool) mode) to equal: #company.
    (self expect: (city economy utility: #pool) quality) to equal: (city economy utility: #pool) perceived
  ]
  testRatingsAndMargins [
    (self expect: (City ratings collect: [:r | City marginOf: r]) asArray) to equal: #(30 60 100 150 200 250).
    (self expect: city newLoanRate) to equal: city country loanRateBp + 100.
    "a village has no rating: the national rate of new loans (policy rate + 2.5 points)"
    (self expect: (CitySim scenario: #dyingVillage seed: 3) city newLoanRate) to equal: 350
  ]
  testTheMidTownEventsAreValid [
    | cat |
    cat := CityEventCatalog all.
    (self expect: (CityEventCatalog midData collect: [:a | a first]) size) to equal: 12.
    (CityEventCatalog midData collect: [:a | a first]) do: [:k |
      (self expect: (cat at: k) key) to equal: k.
      (self expect: (CityText at: ('city.ev.' , k , '.title') asSymbol) = ('city.ev.' , k , '.title')) to beFalse].
    (self expect: ((CityEventCatalog keysFor: #midTown) includes: #poolManagement)) to beTrue.
    (self expect: ((CityEventCatalog keysFor: #smallTown) includes: #poolManagement)) to beFalse
  ]

  "done when (step 6): the loops are observable on a 12-year game"
  testTwelveYearsOfTheEconomy [
    <timeout: 900000>
    | c years |
    "a steady mayor: each January, the property tax goes up 5 % when the savings barely cover the capital"
    c := City fromData: city asData.
    years := OrderedCollection new.
    12 timesRepeat: [
      CityForecast advance: c months: 12.
      c grossSavings < (c capitalDue * 3 // 2) ifTrue: [c budget rate: #property put: (c budget rateOf: #property) * 105 // 100].
      years add: {c population. c economy priceIndex. c unemployment. c budget rateOf: #property}].
    (self expect: c isRunning) to beTrue.
    (self expect: c week) to equal: 624.
    (self expect: ((c population) between: 20000 and: 40000)) to beTrue.
    (self expect: ((c economy priceIndex) between: 40 and: 300)) to beTrue.
    (self expect: ((c unemployment) between: 2 and: 40)) to beTrue.
    "the scissors of inflation: costs rise faster than the bases, so the rate had to move"
    (self expect: (years last at: 4)) to beGreaterThan: 2400.
    "the town is not the copy: the forecast changes nothing"
    (self expect: city week) to equal: 0.
    (self expect: city population) to equal: 28000
  ]
  testAYearOfPlayIsDeterministic [
    <timeout: 900000>
    | other |
    sim run: 52 with: (CityBot named: #austere).
    other := CitySim replay: city.
    (self expect: other city fingerprint) to equal: city fingerprint.
    (self expect: city economy rating) not to beNil
  ]
]
