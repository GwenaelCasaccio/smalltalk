"City Hall (epic #734), step 12 (99-cityhalltownmetro.st): the metropolis, its member towns, directives,
 agencies, crisis mode, and the cost of a metropolis week."

TestCase subclass: CityMetroTest [
  | sim city |
  setUp [ sim := CitySim scenario: #baronsMetropolis seed: 3. city := sim city ]
  backAll [ city metro members do: [:m | m relation: 50] ]
  dropAll [ city metro members do: [:m | m relation: -50] ]

  testTheBaronsMetropolis [
    (self expect: city tier) to equal: #metropolis.
    (self expect: city isMetropolis) to beTrue.
    (self expect: (city population between: 680000 and: 700000)) to beTrue.
    (self expect: city metro members size) to equal: 48.
    (self expect: city metro members first isCentral) to beTrue.
    (self expect: (city metro members select: [:m | m isBaron]) size) to equal: 4.
    (self expect: city metro seats) to equal: 120.
    (self expect: city tierObject attention) to equal: 22.
    (self expect: city satellites size) to equal: 5.
    (self expect: city debtYears) to beLessThan: 150
  ]
  testTheTierThresholds [
    (self expect: (CityTier named: #largeCity) upAt) to equal: 250000.
    (self expect: (CityTier named: #largeCity) next) to equal: #metropolis.
    (self expect: (CityTier named: #metropolis) downAt) to equal: 225000.
    (self expect: (CityTier named: #metropolis) previous) to equal: #largeCity
  ]
  testSeatsFollowPopulationAndBarons [
    | m |
    m := city metro members first.
    (self expect: m seats) to equal: 56.
    (self expect: (city metro members last) seats) to equal: 1
  ]
  testTheCouncilVotes [
    self backAll.
    (self expect: city metroVote) to beTrue.
    (self expect: (sim submit: #centreShare args: #(30))) to equal: #ok.
    (self expect: city metro centreShare) to equal: 30.
    self dropAll.
    (self expect: (sim submit: #centreShare args: #(70))) to equal: #rejected.
    (self expect: city metro centreShare) to equal: 30.
    (self expect: (sim submit: #centreShare args: #(101))) to equal: #refused
  ]
  testTwoWeakQuartersParalyse [
    self dropAll.
    city metroQuarter.
    (self expect: city metro paralysed) to beFalse.
    city metroQuarter.
    (self expect: city metro paralysed) to beTrue.
    self backAll.
    (self expect: city metroVote) to beFalse.
    city metroQuarter.
    (self expect: city metro paralysed) to beFalse.
    (self expect: city metroVote) to beTrue
  ]
  testThePeripheryWantsItsShare [
    | small before |
    small := city metro members last.
    small relation: 0.
    before := small relation.
    city metro centreShare: 90.
    6 timesRepeat: [city membersMonth: (city random: #metro)].
    (self expect: small relation) to beLessThan: before.
    (self expect: city metro members first relation) to beGreaterThan: 0
  ]
  testABaronDeal [
    | b other cash |
    b := city metro member: 2.
    other := city metro member: 3.
    b relation: -10. other relation: 0.
    cash := city budget cash.
    (self expect: (sim submit: #baronDeal args: #(2))) to equal: #ok.
    (self expect: b relation) to equal: 15.
    (self expect: other relation) to equal: -2.
    (self expect: city budget cash) to equal: cash - 2000000.
    (self expect: (sim submit: #baronDeal args: #(99))) to equal: #refused
  ]
  testDirectives [
    | risk cash |
    (self expect: (sim submit: #directive args: #(#housing #bold))) to equal: #ok.
    (self expect: (city metro directiveFor: #housing)) to equal: #bold.
    (self expect: (sim submit: #directive args: #(#housing #reckless))) to equal: #refused.
    (self expect: (sim submit: #directive args: #(#school #bold))) to equal: #refused.
    risk := city scandalRisk. cash := city budget cash.
    city directivesMonth: (city random: #metro).
    (self expect: city scandalRisk) to equal: risk + 1.
    "one bold topic (300 k€), four balanced ones (100 k€ each)"
    (self expect: city budget cash) to equal: cash - 700000.
    "nine files in ten are handled without the president"
    (self expect: city metro filesAuto) to beGreaterThan: city metro filesSeen * 8
  ]
  testACrisisCellBringsTheCrisisDown [
    city metro crisis: #flood; crisisSeverity: 40.
    (self expect: (sim submit: #crisisCell args: #())) to equal: #ok.
    (self expect: (sim submit: #crisisCell args: #())) to equal: #refused.
    2 timesRepeat: [city crisisMonth: (city random: #metro)].
    (self expect: city metro crisis) to beNil
  ]
  testAnUnmanagedCrisisIsLost [
    city metro crisis: #riots; crisisSeverity: 40.
    6 timesRepeat: [city crisisMonth: (city random: #metro)].
    (self expect: city metro crisis) to beNil.
    (self expect: (city chronicle anySatisfy: [:e | e key == #'city.note.crisisLost'])) to beTrue
  ]
  testRentControl [
    | h |
    self backAll.
    h := city economy housing first.
    h price: 140.
    (self expect: (sim submit: #rentControl args: #(#on))) to equal: #ok.
    city agenciesMonth.
    (self expect: h price) to equal: 138.
    (self expect: (sim submit: #rentControl args: #(#maybe))) to equal: #refused
  ]
  testTheStrategy [
    (self expect: (sim submit: #metroStrategy args: #(#international))) to equal: #ok.
    (self expect: city metro strategy) to equal: #international.
    (self expect: (sim submit: #metroStrategy args: #(#casino))) to equal: #refused
  ]
  "done when: a metropolis week under 50 ms. The profiler counts VM instructions (about a billion a
   second on the development machine): a quarter averages well under 30 million a week, and the
   heaviest week, the one that opens a month, stays under 60 million"
  testAWeekIsCheap [
    <timeout: 600000>
    | costs |
    9 timesRepeat: [sim step].
    costs := (1 to: 13) collect: [:i | (Profiler spyOn: [sim step]) total].
    (self expect: (costs inject: 0 into: [:a :x | a + x]) // 13) to beLessThan: 30000000.
    (self expect: (costs inject: 0 into: [:a :x | a max: x])) to beLessThan: 60000000
  ]
  testTheScreen [
    | s |
    s := CityScreens text: #economy of: city.
    (self expect: (s indexOfSubstring: 'Conseil métropolitain') > 0) to beTrue.
    (self expect: (s indexOfSubstring: 'Sainte-Marthe') > 0) to beTrue.
    (self expect: (s indexOfSubstring: 'Directives') > 0) to beTrue
  ]
  testDataRoundTrip [
    <timeout: 60000>
    | copy |
    copy := City fromData: city asData.
    (self expect: copy fingerprint) to equal: city fingerprint.
    (self expect: copy metro members size) to equal: 48
  ]
  testAQuarterIsDeterministic [
    <timeout: 900000>
    | other |
    sim run: 13 with: (CityBot named: #austere).
    other := CitySim replay: city.
    (self expect: other city fingerprint) to equal: city fingerprint
  ]
]
