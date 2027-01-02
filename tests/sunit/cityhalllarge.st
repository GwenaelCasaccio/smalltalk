"City Hall (epic #734), step 9 (99-cityhalltownlarge.st): the large city, its satellites,
 neighbourhood councils, the legality control and the tram, a project over two terms."

TestCase subclass: CityLargeTest [
  | sim city |
  setUp [ sim := CitySim scenario: #industrialCity seed: 3. city := sim city ]
  launch [
    city councillors do: [:p | p isNil ifFalse: [p relation: 100]].
    ^sim submit: #tram args: #(#launch)
  ]
  consultAll [ city districts do: [:d | (self expect: (sim submit: #consult args: {d id})) to equal: #ok] ]
  "months of the tram alone, on the town itself"
  tramMonths: n [ n timesRepeat: [city bigProjectMonth: city economy tram random: (city random: #projects)] ]

  testTheIndustrialCity [
    (self expect: city tier) to equal: #largeCity.
    (self expect: city isLargeCity) to beTrue.
    (self expect: (city population between: 59000 and: 61000)) to beTrue.
    (self expect: city satellites size) to equal: 5.
    (self expect: city economy councils size) to equal: 6.
    (self expect: (city economy sector: #industry) health) to equal: 25.
    (self expect: city consolidatedDebt) to equal: city debt + 135000000.
    (self expect: city nation mayorParty) to equal: #left.
    (self expect: city tierObject attention) to equal: 18
  ]
  testTheTierThresholds [
    (self expect: (CityTier named: #midTown) upAt) to equal: 50000.
    (self expect: (CityTier named: #midTown) next) to equal: #largeCity.
    (self expect: (CityTier named: #largeCity) downAt) to equal: 45000.
    (self expect: (CityTier named: #largeCity) previous) to equal: #midTown
  ]
  testTheRatingReadsTheConsolidatedDebt [
    (self expect: city consolidatedDebtYears) not to beNil.
    (self expect: city consolidatedDebtYears) to beGreaterThan: city debtYears
  ]
  testALoyalDirectorFlattersTheReports [
    | s |
    s := city satellite: #housingOffice.
    (self expect: (sim submit: #director args: #(#housingOffice #loyal))) to equal: #ok.
    (self expect: s director) to equal: #loyal.
    city satellitesMonth: (city random: #economy).
    (self expect: s reported - s quality) to beGreaterThan: 5.
    (self expect: (sim submit: #director args: #(#housingOffice #friend))) to equal: #refused.
    (self expect: (sim submit: #director args: #(#nowhere #loyal))) to equal: #refused
  ]
  testAnAuditCorrectsTheReports [
    | s |
    s := city satellite: #transport.
    s director: #loyal; reported: 90.
    city satelliteAudit.
    (self expect: s reported) to equal: s quality.
    (self expect: s director) to equal: #professional
  ]
  testConsultingACouncil [
    | d |
    d := city districts first.
    (self expect: (sim submit: #consult args: {d id})) to equal: #ok.
    (self expect: city economy councils first) to equal: 20.
    (self expect: (sim submit: #consult args: #(99))) to equal: #refused.
    "the mood fades a point a month"
    city satellitesMonth: (city random: #economy).
    (self expect: city economy councils first) to equal: 19
  ]
  testTheTramNeedsTheCouncil [
    city councillors do: [:p | p isNil ifFalse: [p relation: -100]].
    (self expect: (sim submit: #tram args: #(#launch))) to equal: #rejected.
    (self expect: city economy tram) to beNil.
    (self expect: (sim submit: #tram args: #(#contingency))) to equal: #refused.
    (self expect: (sim submit: #tram args: #(#abandon))) to equal: #refused
  ]
  testTheTramIsLaunched [
    | t |
    (self expect: self launch) to equal: #ok.
    t := city economy tram.
    (self expect: t budget) to equal: 380000000.
    (self expect: t phase) to equal: #study.
    (self expect: t state) to equal: #running.
    (self expect: self launch) to equal: #refused
  ]
  "done when: the tram can succeed, drift or be abandoned"
  testTheTramSucceedsWhenPrepared [
    <timeout: 120000>
    | t |
    self launch.
    t := city economy tram.
    self consultAll.
    (self expect: t consulted) to beTrue.
    (self expect: (sim submit: #tram args: #(#contingency))) to equal: #ok.
    (self expect: t budget) to equal: 418000000.
    self tramMonths: 130.
    (self expect: t state) to equal: #done.
    (self expect: t phase) to equal: #service.
    (self expect: t overrun) to beLessThan: 16.
    (self expect: (city hasFlag: #tramReferred)) to beFalse
  ]
  testTheTramDriftsWithoutConsultation [
    <timeout: 120000>
    | t |
    self launch.
    t := city economy tram.
    self tramMonths: 30.
    "the prefect referred the declaration to the court"
    (self expect: (city hasFlag: #tramReferred)) to beTrue.
    (self expect: t delay) to beGreaterThan: 25.
    (self expect: t state) to equal: #drifting
  ]
  testTheTramIsAbandoned [
    <timeout: 120000>
    | t cash |
    self launch.
    t := city economy tram.
    self consultAll.
    self tramMonths: 40.
    (self expect: t phase) to equal: #works.
    (self expect: t spent) to beGreaterThan: 0.
    cash := city budget cash.
    (self expect: (sim submit: #tram args: #(#abandon))) to equal: #ok.
    (self expect: t state) to equal: #abandoned.
    (self expect: city budget cash) to beLessThan: cash.
    (self expect: (sim submit: #tram args: #(#abandon))) to equal: #refused.
    "an abandoned project no longer moves"
    city satellitesMonth: (city random: #economy).
    (self expect: t state) to equal: #abandoned
  ]
  testTheWorksAreFinancedByTheTransportCompany [
    <timeout: 120000>
    | debt |
    self launch.
    self consultAll.
    debt := (city satellite: #transport) debt.
    self tramMonths: 30.
    (self expect: city economy tram phase) to equal: #works.
    (self expect: (city satellite: #transport) debt) to beGreaterThan: debt
  ]
  testTheTramEventOpensAtTheStart [
    sim step.
    sim step.
    (self expect: (city dossiers anySatisfy: [:d | d event == #tramProject])) to beTrue
  ]
  testTheScreens [
    self launch.
    (self expect: ((CityScreens text: #economy of: city) indexOfSubstring: 'Office HLM') > 0) to beTrue.
    (self expect: ((CityScreens text: #economy of: city) indexOfSubstring: 'Tramway') > 0) to beTrue.
    (self expect: ((CityScreens text: #economy of: city) indexOfSubstring: 'Conseils de quartier') > 0) to beTrue
  ]
  testDataRoundTrip [
    <timeout: 60000>
    | copy |
    self launch.
    copy := City fromData: city asData.
    (self expect: copy fingerprint) to equal: city fingerprint.
    (self expect: copy economy tram budget) to equal: 380000000.
    (self expect: copy satellites size) to equal: 5
  ]
  testAQuarterIsDeterministic [
    <timeout: 900000>
    | other |
    sim run: 13 with: (CityBot named: #austere).
    other := CitySim replay: city.
    (self expect: other city fingerprint) to equal: city fingerprint
  ]
]
