"City Hall (epic #734), step 4 (99-cityhalltown.st): tiers, the small town, the manager's notes,
 zoning, social housing, the local paper."

TestCase subclass: CityTownTest [
  | sim city |
  setUp [ sim := CitySim scenario: #commuterTown seed: 3. city := sim city ]
  "newcomers push the town past 2 000; the tier changes at the next month start"
  grow [
    city migrate: #youngWorkers count: 120.
    [city tier == #village and: [city week < 10]] whileTrue: [sim step]
  ]
  answer: anOption [
    | d |
    d := city openDossiers detect: [:x | x event == #townThreshold].
    ^sim submit: #decide args: {d id. anOption}
  ]
  badDecisions [ ^#(#(#zoning #sprawl) #(#socialHousing 5) #(#socialHousing 301)) ]

  "done when (step 4): a game crosses 2 000 inhabitants and the interface changes"
  testCrossingTwoThousandChangesTheInterface [
    <timeout: 900000>
    | desk |
    (self expect: city tier) to equal: #village.
    (self expect: city population) to beLessThan: 2000.
    [city tier == #village and: [city week < 104]] whileTrue: [sim step].
    (self expect: city tier) to equal: #smallTown.
    (self expect: city population) to beAtLeast: 2000.
    (self expect: (city chronicle anySatisfy: [:n | n key == #'city.note.tierUp'])) to beTrue.
    (self expect: (self answer: #hire)) to equal: #ok.
    sim run: 5.
    desk := CityScreens text: #desk of: city.
    (self expect: ((desk indexOfSubstring: 'directeur général des services (') > 0)) to beTrue.
    (self expect: ((desk indexOfSubstring: 'La semaine dans la commune') > 0)) to beTrue.
    (self expect: ((CityScreens text: #dashboard of: city) indexOfSubstring: 'Notes du directeur général') > 0) to beTrue
  ]
  testTheTransitionBuildsAManagerAndThreeDepartments [
    self grow.
    (self expect: city tier) to equal: #smallTown.
    (self expect: (city post: #manager) isVacant) to beTrue.
    #(#adminHead #worksHead #childhoodHead) do: [:r |
      (self expect: (city post: r) reportsTo) to equal: #manager.
      (self expect: (city holderOf: r)) not to beNil].
    (self expect: (city post: #clerk) reportsTo) to equal: #adminHead.
    (self expect: (city post: #cook) reportsTo) to equal: #childhoodHead.
    (self expect: city attentionCapacity) to beAtLeast: 10.
    (self expect: (city openDossiers anySatisfy: [:d | d event == #townThreshold])) to beTrue
  ]
  testTheClerkCanBePromoted [
    | clerk |
    self grow.
    clerk := city holderOf: #clerk.
    (self expect: (self answer: #promote)) to equal: #ok.
    (self expect: (city holderOf: #manager)) to beIdenticalTo: clerk.
    (self expect: (city post: #clerk) isVacant) to beTrue
  ]
  testNoCafeConversationsInASmallTown [
    <timeout: 600000>
    | heard |
    self grow.
    self answer: #hire.
    heard := city info rumours size.
    sim run: 20.
    (self expect: city info rumours size) to equal: heard.
    (self expect: city info notes size) to beAtLeast: 4
  ]
  testTheManagerKeepsBadNewsWhenDisloyal [
    <timeout: 600000>
    self grow.
    self answer: #hire.
    (city holderOf: #manager) loyalty: -60.
    city union mood: 10.
    sim run: 5.
    (self expect: (city info notes last last anySatisfy: [:l | l first == #'city.mnote.union'])) to beFalse.
    (city holderOf: #manager) loyalty: 60.
    sim run: 4.
    (self expect: (city info notes last last anySatisfy: [:l | l first == #'city.mnote.union'])) to beTrue
  ]
  testTheTownFallsBackBelowEighteenHundred [
    self grow.
    #(#youngWorkers #modestFamilies #executives #modestRetirees) do: [:g | city migrate: g count: -100].
    (self expect: city population) to beLessThan: 1800.
    sim run: 6.
    (self expect: city tier) to equal: #village
  ]
  testZoningIsForSmallTowns [
    (self expect: (sim submit: #zoning args: #(#densify))) to equal: #refused
  ]
  testDensifyingTakesThreeYears [
    <timeout: 900000>
    | exodus |
    self grow.
    exodus := city flags at: #exodus.
    (self expect: (sim submit: #zoning args: #(#densify))) to equal: #ok.
    (self expect: city townPlan zoning) to equal: #revising.
    (self expect: (sim submit: #zoning args: #(#protect))) to equal: #refused.
    sim run: 157.
    (self expect: city townPlan zoning) to equal: #dense.
    (self expect: (city flags at: #exodus)) to equal: exodus + 2
  ]
  testSocialHousingIsDeliveredInTwoYears [
    <timeout: 900000>
    self grow.
    (self expect: (sim submit: #socialHousing args: #(40))) to equal: #ok.
    sim run: 103.
    (self expect: city townPlan socialUnits) to equal: 0.
    sim run: 2.
    (self expect: city townPlan socialUnits) to equal: 40
  ]
  testTheQuotaCostsAPenalty [
    <timeout: 600000>
    | missing cash |
    city country socialHousingFrom: 1000.
    self grow.
    missing := city socialMissing.
    (self expect: missing) to equal: city households // 5.
    [city isYearStart] whileFalse: [sim step].
    cash := city budget cash.
    sim step.
    (self expect: (city chronicle anySatisfy: [:n | n key == #'city.note.socialPenalty'])) to beTrue.
    (self expect: ((CityScreens text: #town of: city) indexOfSubstring: 'logements sous le quota') > 0) to beTrue
  ]
  testThePaperPublishesEveryWeek [
    sim run: 6.
    (self expect: (city media collect: [:m | m key]) asArray) to equal: #(#paper).
    (self expect: city media first headlines size) to equal: 6.
    (self expect: ((CityScreens text: #town of: city) indexOfSubstring: 'L''Écho du canton') > 0) to beTrue
  ]
  testTheSmallTownHasFiftyEvents [
    | keys |
    "the small town's own 30 and 20 of the village's (step 5 adds the politics events)"
    keys := (CityEventCatalog townData collect: [:e | e first]) , CityEventCatalog sharedKeys.
    (self expect: keys size) to equal: 50.
    (self expect: keys asSet size) to equal: 50.
    (self expect: (keys allSatisfy: [:k | (CityEventCatalog keysFor: #smallTown) includes: k])) to beTrue.
    keys do: [:k | (self expect: (sim catalog at: k)) not to beNil].
    (self expect: ((sim catalog eventsFor: #village) anySatisfy: [:e | e key == #municipalPolice])) to beFalse
  ]
  testEveryProjectHasAText [
    sim catalog events do: [:e | e options do: [:o | (o at: 2) do: [:fx | fx first == #project ifTrue: [
      (self expect: (I18n catalog includesKey: ('city.project.' , (fx at: 2)) asSymbol)) to beTrue]]]]
  ]
  testBadDecisionsAreRefused: anArray [
    <data: #badDecisions>
    self grow.
    (self expect: (sim submit: anArray first args: (anArray copyFrom: 2 to: anArray size))) to equal: #refused
  ]
  testATownGameReplaysToTheSameFingerprint [
    <timeout: 900000>
    | other |
    "grown by itself (a replay replays decisions only)"
    [city tier == #village and: [city week < 104]] whileTrue: [sim step].
    self answer: #hire.
    sim submit: #zoning args: #(#protect).
    sim run: 10.
    other := CitySim replay: city.
    (self expect: other city fingerprint) to equal: city fingerprint
  ]
]
