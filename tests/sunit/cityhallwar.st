"City Hall (epic #734), step 13 (99-cityhalltownwar.st): dark times. War and regimes stay at a
 distance by default; the full version is behind the option darkTimes, which the home-front
 scenario requires."

TestCase subclass: CityWarTest [
  | sim city |
  setUp [ sim := CitySim scenario: #homeFront seed: 1 options: self dark. city := sim city ]
  dark [ ^CityOptions default darkTimes: true; yourself ]
  "plays n weeks, deciding every open dossier with its first option"
  play: n [
    n timesRepeat: [
      city isOver ifFalse: [
        sim step.
        city isOver ifFalse: [
          (city dossiers select: [:d | d state == #open]) do: [:d |
            sim submit: #decide args: {d id. (sim catalog at: d event) options first first}]]]]
  ]
  notes: aKey [ ^city chronicle select: [:n | n key == aKey] ]

  testTheHomeFrontNeedsTheOption [
    (self expect: [CitySim scenario: #homeFront seed: 1]) to raise: CityError.
    (self expect: CityOptions default darkTimes) to beFalse
  ]
  testTheHomeFrontTown [
    (self expect: city population) to beLessThan: 35000.
    (self expect: city population) to beGreaterThan: 33000.
    (self expect: city regime state) to equal: #emergency.
    (self expect: city conflict phase) to equal: #distant.
    (self expect: city conflict mobilised) to beGreaterThan: 0.
    (self expect: (city hasFlag: #curfew)) to beTrue.
    (self expect: (city hasFlag: #policeRequisitioned)) to beTrue
  ]
  "done when: the home-front town playable end to end (war, regime, ceasefire, transition, democracy)"
  testTheHomeFrontEndToEnd [
    <timeout: 600000>
    self play: 240.
    (self expect: city isOver) to beFalse.
    (self expect: (self notes: #'city.note.regime.authoritarian') size) to equal: 1.
    (self expect: (self notes: #'city.note.ceasefire') size) to equal: 1.
    (self expect: (self notes: #'city.note.regime.transition') size) to equal: 1.
    (self expect: city regime state) to equal: #democracy.
    (self expect: city conflict atWar) to beFalse.
    (self expect: city conflict mobilised) to equal: 0.
    (self expect: (city hasFlag: #censorship)) to beFalse
  ]
  "done when: a democratic transition re-reads the hidden facts of the previous regime"
  testTheTransitionRereadsTheRecords [
    | before |
    city regimeTo: #authoritarian.
    sim submit: #stance args: #(#collaborate).
    1 to: 10 do: [:i | city stanceMonth: (city random: #regime)].
    (self expect: (city regime countOf: #collaboration)) to equal: 10.
    before := city opinionOn: #integrity.
    city regimeTo: #transition.
    (self expect: (city regime countOf: #collaboration)) to equal: 0.
    (self expect: (city regime records allSatisfy: [:r | r at: 4])) to beTrue.
    (self expect: (self notes: #'city.note.reread') size) to equal: 1.
    (self expect: (city opinionOn: #integrity)) to beLessThan: before
  ]
  testResistanceIsRewardedAtTheTransition [
    | before |
    city regimeTo: #authoritarian.
    city regime stance: #resistInside.
    1 to: 8 do: [:i | city regime record: #resistance week: i witnesses: 2].
    before := city opinionOn: #integrity.
    city regimeTo: #transition.
    (self expect: (city opinionOn: #integrity)) to beGreaterThan: before
  ]
  testALongCollaborationMayEndInAPurge [
    | purged |
    purged := (1 to: 6) anySatisfy: [:seed | | s c |
      s := CitySim scenario: #homeFront seed: seed options: self dark. c := s city.
      c regimeTo: #authoritarian.
      1 to: 30 do: [:i | c regime record: #collaboration week: i witnesses: 3].
      c regimeTo: #transition.
      c outcome == #purged].
    (self expect: purged) to beTrue
  ]
  testTheAuthoritarianRegime [
    city regimeTo: #authoritarian.
    (self expect: (city hasFlag: #censorship)) to beTrue.
    (self expect: (city hasFlag: #delegate)) to beTrue.
    (self expect: city regime postponed) to beTrue.
    (self expect: city regime isDark) to beTrue.
    (self expect: (city media allSatisfy: [:m | m line = 0])) to beTrue.
    city regime stance: #collaborate.
    city stanceMonth: (city random: #regime).
    (self expect: city media first line) to equal: 30
  ]
  testElectionsArePostponed [
    city regimeTo: #authoritarian.
    [(city week + 1) \\ city country termWeeks = 0] whileFalse: [city advanceWeek].
    city politicsPhase: sim.
    (self expect: (self notes: #'city.note.electionPostponed') size) to equal: 1
  ]
  testAJuntaRemovesAHostileMayor [
    city regimeTo: #authoritarian.
    city regime stance: #resistInside.
    city regimeTo: #junta.
    (self expect: city regime stance) to equal: #exile.
    (self expect: city isExiled) to beTrue.
    (self expect: (sim submit: #shelters args: #())) to equal: #refused.
    (self expect: (sim submit: #stance args: #(#opposition))) to equal: #ok.
    (self expect: city isExiled) to beFalse
  ]
  testResigningEndsTheGame [
    (self expect: (sim submit: #stance args: #(#resign))) to equal: #ok.
    (self expect: city outcome) to equal: #resigned.
    (self expect: city isOver) to beTrue
  ]
  testRefugeesAndTension [
    | pop |
    pop := city population.
    (self expect: (sim submit: #refugees args: #(400))) to equal: #ok.
    (self expect: city population) to beGreaterThan: pop + 350.
    (self expect: city conflict refugees) to equal: 400.
    (self expect: (sim submit: #refugees args: #(9000))) to equal: #refused.
    city service: #school put: 30.
    30 timesRepeat: [city advanceWeek].
    city conflictMonth: (city random: #regime).
    (self expect: (city hasFlag: #tension)) to beTrue
  ]
  testRequisitionsAndShelters [
    | leisure |
    leisure := city service: #leisure.
    (self expect: (city requisition: #negotiate)) to equal: #ok.
    (self expect: city conflict requisitioned) to equal: #(#gym).
    (self expect: (city service: #leisure)) to equal: leisure - 5.
    (self expect: (sim submit: #shelters args: #())) to equal: #ok.
    (self expect: city conflict shelters) to beTrue.
    (self expect: (sim submit: #shelters args: #())) to equal: #refused
  ]
  testTheNearFrontEmptiesTheTown [
    | pop |
    pop := city population.
    city nearFront.
    (self expect: city conflict phase) to equal: #near.
    city conflictMonth: (city random: #regime).
    (self expect: city population) to beLessThan: pop
  ]
  testReconstruction [
    | cash |
    city ceasefire.
    (self expect: city conflict phase) to equal: #reconstruction.
    (self expect: city conflict mobilised) to equal: 0.
    (self expect: (sim submit: #rebuild args: #(#otherwise))) to equal: #ok.
    (self expect: (sim submit: #rebuild args: #(#identical))) to equal: #refused.
    cash := city budget cash.
    city reconstructionMonth.
    (self expect: city budget cash) to beGreaterThan: cash.
    30 timesRepeat: [city reconstructionMonth].
    (self expect: city conflict phase) to equal: #peace.
    (self expect: (self notes: #'city.note.rebuilt') size) to equal: 1
  ]
  testTransitionalJusticeAndOldDebts [
    | n rate |
    city regimeTo: #authoritarian.
    city takeLoan: 1000000 years: 10 kind: #fixed.
    n := city loans size.
    (self expect: (sim submit: #justice args: #(#purge))) to equal: #refused.
    city regimeTo: #transition.
    (self expect: (sim submit: #justice args: #(#amnesty))) to equal: #ok.
    rate := city newLoanRate.
    (self expect: (sim submit: #oldDebts args: #(#repudiate))) to equal: #ok.
    (self expect: city loans size) to equal: n - 1.
    (self expect: city newLoanRate) to equal: rate + 300
  ]
  "by default the dark times stay at a distance: no regime change, no war, no decision"
  testAtADistanceByDefault [
    <timeout: 300000>
    | s c |
    s := CitySim scenario: #midTown seed: 2. c := s city.
    (self expect: c darkTimes) to beFalse.
    (self expect: (s submit: #stance args: #(#opposition))) to equal: #refused.
    (self expect: (s submit: #refugees args: #(100))) to equal: #refused.
    s run: 40 with: (CityBot named: #austere).
    (self expect: c regime state) to equal: #democracy.
    (self expect: c conflict phase) to equal: #peace.
    (self expect: ((CityScreens text: #nation of: c) indexOfSubstring: 'Régime') = 0) to beTrue
  ]
  testTheScreen [
    | s |
    s := CityScreens text: #nation of: city.
    (self expect: (s indexOfSubstring: 'état d''urgence') > 0) to beTrue.
    (self expect: (s indexOfSubstring: 'Guerre') > 0) to beTrue
  ]
  testDataRoundTrip [
    | copy |
    city regimeTo: #authoritarian.
    city regime record: #collaboration week: 3 witnesses: 3.
    copy := City fromData: city asData.
    (self expect: copy fingerprint) to equal: city fingerprint.
    (self expect: copy regime records size) to equal: 1
  ]
  testReplayIsDeterministic [
    <timeout: 300000>
    | other |
    sim submit: #stance args: #(#opposition).
    self play: 30.
    other := CitySim replay: city.
    (self expect: other city fingerprint) to equal: city fingerprint
  ]
]
