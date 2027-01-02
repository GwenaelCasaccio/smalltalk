"City Hall (epic #734), step 3 (99-cityhallorg.st): posts, delegation, hiring and dismissal rules,
 hidden drifts, the union."

TestCase subclass: CityOrgTest [
  | sim city |
  setUp [ sim := CitySim scenario: #dyingVillage seed: 1. city := sim city ]
  "a disloyal technician, and no more maintenance: the roads decay"
  drift [
    (city holderOf: #technician) loyalty: -50.
    sim submit: #setSpending args: #(#maintenance 0).
    sim submit: #submitBudget args: #()
  ]
  badDecisions [
    ^#(#(#delegate #nothing #clerk #cost) #(#delegate #school #nobody #cost) #(#delegate #school #clerk #bribe)
       #(#recruit #technician #titular #friend) #(#recruit #cabinet #titular #professional) #(#dismiss #nobody)
       #(#negotiate 200) #(#visit 99))
  ]

  "done when (step 3): a disloyal director hides a drift that breaks out 6 months later"
  testADisloyalDirectorHidesADriftThatBreaksOutSixMonthsLater [
    <timeout: 600000>
    | f works out |
    self drift.
    [city facts isEmpty and: [city week < 80]] whileTrue: [sim step].
    f := city facts first.
    (self expect: f role) to equal: #technician.
    (self expect: f indicator) to equal: #roads.
    sim run: 26.
    (self expect: f isHidden) to beFalse.
    (self expect: f how) to equal: #breakout.
    (self expect: f revealed - f since) to equal: 26.
    "what the technician reported while he hid it: roads in a fair state, against the truth"
    works := (city info history: #roads) select: [:r | r source == #works and: [r measured between: f since and: f revealed - 1]].
    (self expect: works size) to beAtLeast: 4.
    (self expect: (works allSatisfy: [:r | r value >= 30 and: [r truth < 30]])) to beTrue.
    out := city chronicle detect: [:n | n key == #'city.note.driftOut'] ifNone: [nil].
    (self expect: out week) to equal: f revealed.
    (self expect: (city info latest: #roads) value) to equal: (city info latest: #roads) truth.
    (self expect: (city holderOf: #technician) isExposed) to beTrue
  ]
  testAVisitFindsTheDriftSooner [
    <timeout: 600000>
    | f |
    self drift.
    [city facts isEmpty and: [city week < 80]] whileTrue: [sim step].
    f := city facts first.
    sim run: 4.
    (self expect: (sim submit: #visit args: #(3))) to equal: #ok.
    (self expect: f how) to equal: #visit.
    (self expect: f revealed) to equal: city week.
    (self expect: f revealed - f since) to beLessThan: 26.
    (self expect: (city chronicle anySatisfy: [:n | n key == #'city.note.driftFound'])) to beTrue
  ]
  testAFriendIsNeverATitular [
    | p |
    city vacate: #technician.
    (self expect: (sim submit: #recruit args: #(#technician #titular #loyal))) to equal: #refused.
    (self expect: (sim submit: #recruit args: #(#technician #contract #loyal))) to equal: #ok.
    p := city holderOf: #technician.
    (self expect: p loyalty) to beAtLeast: 50.
    (self expect: city scandalRisk) to equal: 40.
    (self expect: (city post: #technician) status) to equal: #contract
  ]
  testTheCabinetIsCappedByLaw [
    (self expect: (city country cabinetFor: city population)) to equal: 1.
    (self expect: (sim submit: #recruit args: #(#cabinet #cabinet #professional))) to equal: #ok.
    (self expect: (sim submit: #recruit args: #(#cabinet #cabinet #loyal))) to equal: #refused.
    sim step.
    (self expect: city info capacity) to beGreaterThan: 6.
    "the cabinet leaves with the term"
    (self expect: (city post: #cabinet) until) to equal: city country termWeeks - 1
  ]
  testATitularIsDismissedOnlyForAFault [
    <timeout: 600000>
    | f |
    (self expect: (sim submit: #dismiss args: #(#cook))) to equal: #refused.
    (self expect: (city chronicle anySatisfy: [:n | n key == #'city.note.tenured'])) to beTrue.
    self drift.
    [city facts isEmpty and: [city week < 80]] whileTrue: [sim step].
    f := city facts first.
    sim submit: #visit args: #(2).
    (self expect: (sim submit: #dismiss args: #(#technician))) to equal: #ok.
    sim run: 25.
    (self expect: (city post: #technician) isVacant) to beFalse.
    sim run: 2.
    (self expect: (city post: #technician) isVacant) to beTrue
  ]
  testAContractAgentGoesAtOnce [
    | cash salary |
    city vacate: #cook.
    sim submit: #hire args: #(#cook #contract).
    salary := (city post: #cook) salary.
    cash := city budget cash.
    (self expect: (sim submit: #dismiss args: #(#cook))) to equal: #ok.
    (self expect: (city post: #cook) isVacant) to beTrue.
    (self expect: city budget cash) to equal: cash - (salary // 4)
  ]
  testADelegationIsAdoptedAfterSomeWeeks [
    <timeout: 600000>
    | before d |
    (self expect: (sim submit: #delegate args: #(#all #clerk #cost))) to equal: #ok.
    (self expect: (city post: #clerk) topics isEmpty) to beTrue.
    sim run: 5.
    (self expect: ((city post: #clerk) instructionFor: #school)) to equal: #cost.
    before := city chronicle size.
    d := city openDossier: (sim catalog at: #potholes) sim: sim.
    (self expect: d delegate) to equal: #clerk.
    sim run: 4.
    (self expect: d isOpen) to beFalse.
    (self expect: d state) to equal: #decided.
    (self expect: (city chronicle anySatisfy: [:n | n key == #'city.note.delegated'])) to beTrue
  ]
  testADisloyalDelegateBuriesTheDossier [
    <timeout: 600000>
    | d |
    (city holderOf: #clerk) loyalty: -60.
    sim submit: #delegate args: #(#all #clerk #cost).
    sim run: 5.
    d := city openDossier: (sim catalog at: #potholes) sim: sim.
    [d isOpen and: [city week < 60]] whileTrue: [sim step].
    (self expect: d state) to equal: #expired
  ]
  testTheUnionStrikesWhenIgnored [
    <timeout: 900000>
    sim run: 100.
    (self expect: (city chronicle anySatisfy: [:n | n key == #'city.note.unionAngry'])) to beTrue.
    (self expect: (city chronicle anySatisfy: [:n | n key == #'city.note.strike'])) to beTrue
  ]
  testAnAgreementAvoidsTheStrike [
    <timeout: 600000>
    | salary |
    sim run: 41.
    salary := (city post: #clerk) salary.
    (self expect: city union demand) not to beNil.
    (self expect: (sim submit: #negotiate args: {city union demand})) to equal: #ok.
    (self expect: (city post: #clerk) salary) to beGreaterThan: salary.
    sim run: 8.
    (self expect: (city chronicle anySatisfy: [:n | n key == #'city.note.unionAngry' or: [n key == #'city.note.strike']])) to beFalse
  ]
  testBadDecisionsAreRefused: anArray [
    <data: #badDecisions>
    (self expect: (sim submit: anArray first args: (anArray copyFrom: 2 to: anArray size))) to equal: #refused
  ]
  testTheOrgChartShowsTheChain [
    | lines |
    lines := CityScreens lines: #org of: city.
    (self expect: (lines anySatisfy: [:l | (l text indexOfSubstring: '  secrétaire de mairie : ') = 1])) to beTrue.
    (self expect: (lines anySatisfy: [:l | (l text indexOfSubstring: '    agent technique : ') = 1])) to beTrue.
    (self expect: (lines anySatisfy: [:l | (l text indexOfSubstring: '      cantonnier : ') = 1])) to beTrue
  ]
]
