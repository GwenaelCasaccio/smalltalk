"City Hall (epic #734), steps 0 and 1 (99-cityhall*.st): the deterministic engine (random streams,
 data, decisions, replay, fingerprint, ObjectDB save) and the playable village (budget, council,
 dossiers, staff, election, bots, tutorial, screens, the desktop application)."
TestCase subclass: CityEngineTest [
  sim [ ^CitySim scenario: #dyingVillage seed: 11 ]

  "--- random streams"
  testStreamsAreIndependentOfTheirOrder [
    | a b |
    a := City seed: 5.
    b := City seed: 5.
    (a random: #economy) nextWord; nextWord.
    (self expect: ((1 to: 5) collect: [:i | (a random: #events) nextWord])) to equal: ((1 to: 5) collect: [:i | (b random: #events) nextWord]).
    (self expect: ((a random: #events) nextWord = ((City seed: 6) random: #events) nextWord)) to beFalse
  ]
  testRandomHelpersStayInBounds [
    | r |
    r := CityRandom seed: 3.
    1 to: 200 do: [:i |
      (self expect: ((r between: -3 and: 4) between: -3 and: 4)) to beTrue.
      (self expect: ((r round: 7 over: 3) between: 2 and: 3)) to beTrue].
    (self expect: (r pickIndex: #(0 0 5 0))) to equal: 3.
    (self expect: (r pickIndex: #(0 0))) to equal: 0.
    (self expect: (r pick: #())) to beNil
  ]
  "stochastic rounding keeps the mean"
  testRoundOverKeepsTheMean [
    | r total |
    r := CityRandom seed: 9.
    total := 0.
    1000 timesRepeat: [total := total + (r round: 1 over: 4)].
    (self expect: (total between: 200 and: 300)) to beTrue
  ]

  "--- data"
  testDataRoundTrip [
    | c d |
    c := self sim city.
    d := City fromData: c asData.
    (self expect: d asData) to equal: c asData.
    (self expect: d fingerprint) to equal: c fingerprint.
    (self expect: d population) to equal: 640
  ]
  testDataOfAnotherClassIsRefused [
    (self expect: [City fromData: (CityOptions default asData)]) to raise: CityError.
    (self expect: [City fromData: #(#o 'NotAModelClass')]) to raise: CityError.
    (self expect: [City fromData: #(#zz 1)]) to raise: CityError.
    (self expect: [City fromData: 42]) to raise: CityError
  ]
  badData [
    ^{'odd object' -> #(#o 'City' 'seed'). 'field name' -> #(#o 'City' 3 4). 'bad fraction' -> #(#o 'CityOptions' 'terms' #(#f 1 0)).
      'random state' -> #(#o 'City' 'randoms' #(#d #events #(#r 0 0 0 0))). 'bad decision' -> #(#o 'Decision' 'kind' #nope).
      'empty array' -> #(#o 'City' 'seed' #())}
  ]
  "damaged data raises only CityError"
  testDamagedDataRaisesCityError: assoc [
    <data: #badData>
    (self expect: [City fromData: assoc value]) to raise: CityError
  ]
  testDeepDataIsRefused [
    | x |
    x := 1.
    100 timesRepeat: [x := {#a. x}].
    (self expect: [CityData decode: x]) to raise: CityError
  ]

  "--- decisions"
  testDecisionsAreChecked [
    (self expect: [Decision kind: #launchMissiles]) to raise: CityError.
    (self expect: [Decision kind: #borrow args: #(100000)]) to raise: CityError.
    (self expect: [Decision kind: #borrow args: #(#a 10)]) to raise: CityError.
    (self expect: [Decision kind: #note args: {String new: 3000 withAll: $a}]) to raise: CityError.
    (self expect: (Decision kind: #borrow args: #(100000 10)) kind) to equal: #borrow
  ]
  testJournalRecordsWeekAndOrder [
    | s |
    s := self sim.
    s run: 3.
    s submit: #setRate args: #(#property 2300).
    s step.
    s submit: #note args: #('bonjour').
    (self expect: (s city journal collect: [:d | {d seq. d week. d kind}]) asArray) to equal: #(#(1 3 #setRate) #(2 4 #note))
  ]
  testTheGameOverRefusesDecisions [
    | s |
    s := self sim.
    s city endGame: #desert.
    (self expect: [s submit: #note args: #('x')]) to raise: CityError.
    s step.
    (self expect: s city week) to equal: 0
  ]

  "--- determinism"
  "done when (step 0): 520 weeks simulated twice give the same fingerprint"
  testTenYearsTwiceGiveTheSameFingerprint [
    <timeout: 900000>
    | a b |
    "the austere mayor keeps the town hall for a second term with this seed"
    a := CitySim scenario: #dyingVillage seed: 7. a run: 520 with: (CityBot named: #austere).
    b := CitySim scenario: #dyingVillage seed: 7. b run: 520 with: (CityBot named: #austere).
    (self expect: a city week) to equal: 520.
    (self expect: a city fingerprint) to equal: b city fingerprint.
    (self expect: (CitySim scenario: #dyingVillage seed: 12) city fingerprint = (CitySim scenario: #dyingVillage seed: 11) city fingerprint) to beFalse
  ]
  testReplayGivesTheSameCity [
    <timeout: 600000>
    | s r |
    s := self sim.
    s run: 104 with: (CityBot named: #spender).
    (self expect: s city journal notEmpty) to beTrue.
    r := CitySim replay: s city.
    (self expect: r city week) to equal: 104.
    (self expect: r city fingerprint) to equal: s city fingerprint
  ]
  testReplayStopsAtAWeek [
    <timeout: 600000>
    | s t r |
    s := self sim.
    s run: 30 with: (CityBot named: #austere).
    t := CitySim scenario: #dyingVillage seed: 11.
    t run: 20 with: (CityBot named: #austere).
    r := CitySim replay: s city until: 20.
    (self expect: r city fingerprint) to equal: t city fingerprint
  ]

  "--- saves: done when (step 0) a reloaded save is identical"
  testSaveAndReload [
    <timeout: 300000>
    | s c fp |
    s := self sim.
    s run: 60 with: (CityBot named: #clientelist).
    fp := CitySave write: s city to: '/cityhall/save1'.
    c := CitySave read: '/cityhall/save1'.
    (self expect: c fingerprint) to equal: fp.
    (self expect: c asData) to equal: s city asData.
    "the reloaded game goes on like the original"
    s run: 10.
    (CitySim on: c) run: 10.
    (self expect: c fingerprint) to equal: s city fingerprint
  ]
  testDamagedSaveRaisesCityError [
    <timeout: 120000>
    | db |
    (self expect: [CitySave read: '/cityhall/none']) to raise: CityError.
    CitySave ensureParentOf: '/cityhall/bad'.
    db := ObjectDB openUnshared: '/cityhall/bad'.
    db transaction: [db at: #cityhall put: #(#cityhall 1 #(#o 'Nope') 'x')].
    db close.
    (self expect: [CitySave read: '/cityhall/bad']) to raise: CityError.
    db := ObjectDB openUnshared: '/cityhall/bad2'.
    db transaction: [db at: #cityhall put: {#cityhall. 1. self sim city asData. 'not the fingerprint'}].
    db close.
    (self expect: [CitySave read: '/cityhall/bad2']) to raise: CityError
  ]

  "--- properties"
  seeds [ ^#(1 2 3 4) ]
  "over three years: the population stays positive, every year has a budget, a closed account"
  testPropertiesHold: seed [
    <data: #seeds>
    <timeout: 600000>
    | s c |
    s := CitySim scenario: #dyingVillage seed: seed.
    c := s city.
    1 to: 156 do: [:w |
      s step.
      (self expect: (c cohorts allSatisfy: [:k | k size >= 0])) to beTrue.
      (c weekOfYear = 20) ifTrue: [(self expect: c budget isVoted) to beTrue]].
    (self expect: c budget accounts size) to equal: 2.
    (self expect: (c population between: 300 and: 1200)) to beTrue.
    (self expect: (c approval between: -100 and: 100)) to beTrue
  ]
]

TestCase subclass: CityVillageTest [
  | sim city |
  setUp [ sim := CitySim scenario: #dyingVillage seed: 21. city := sim city ]
  open: aKey [ ^city openDossier: (sim catalog at: aKey) sim: sim ]

  "--- the budget"
  testOperatingSection [
    | rev |
    rev := Dictionary new.
    city revenueLines do: [:l | rev at: l first put: (l at: 2)].
    (self expect: (rev at: #property)) to equal: 1500 * 640 * 2200 // 10000.
    (self expect: (rev at: #grant)) to equal: 40000 + (190 * 640).
    (self expect: city staffCost) to equal: 142000.
    (self expect: city interestDue) to equal: 262500 * 400 // 10000.
    (self expect: city grossSavings) to equal: city operatingRevenue - city operatingExpenses.
    (self expect: city netSavings) to equal: city grossSavings - 17500.
    (self expect: city keepsGoldenRule) to beTrue
  ]
  testMonthlySharesAddUpToTheYear [
    <timeout: 300000>
    | rev |
    rev := city operatingRevenue.
    sim run: 53.
    "the population moves during the year: the revenue follows it, within a few percent"
    (self expect: ((city budget accounts first revenue - rev) abs * 100 // rev) < 8) to beTrue.
    (self expect: city budget accounts first year) to equal: 2026
  ]
  testGoldenRuleRefusesTheBudget [
    sim submit: #setSpending args: #(#general 600000).
    (self expect: city keepsGoldenRule) to beFalse.
    (self expect: (sim submit: #submitBudget args: #())) to equal: #rejected.
    (self expect: city budget isVoted) to beFalse
  ]
  testRatesAreVotedWithTheBudget [
    (self expect: (sim submit: #setRate args: #(#property 2500))) to equal: #ok.
    (self expect: (sim submit: #setRate args: #(#property 9000))) to equal: #refused.
    (self expect: (sim submit: #submitBudget args: #())) to equal: #ok.
    (self expect: city budget isVoted) to beTrue.
    (self expect: (sim submit: #setRate args: #(#property 2000))) to equal: #refused.
    (self expect: (city budget rateOf: #property)) to equal: 2500
  ]
  testTheClerkSubmitsAContinuationBudget [
    sim run: 13.
    (self expect: city budget isVoted) to beTrue.
    (self expect: city budget stateBudgets) to equal: 0
  ]
  testWithoutAClerkTheStateSettlesTheBudget [
    city vacate: #clerk.
    sim run: 17.
    (self expect: city budget isVoted) to beTrue.
    (self expect: city budget stateBudgets) to equal: 1.
    (self expect: (city budget rateOf: #property)) to equal: 2420
  ]
  testBorrowing [
    | cash |
    cash := city budget cash.
    (self expect: (sim submit: #borrow args: #(400000 15))) to equal: #ok.
    (self expect: city budget cash) to equal: cash + 400000.
    (self expect: city debt) to equal: 662500.
    (self expect: (sim submit: #borrow args: #(400000 50))) to equal: #refused
  ]
  testTheCouncilCanSayNo [
    city councillors do: [:p | p role == #mayor ifFalse: [p relation: -100; majority: false]].
    (self expect: (sim submit: #borrow args: #(100000 10))) to equal: #rejected.
    (self expect: city loans size) to equal: 1.
    (self expect: (city forecast: #taxes stake: 0)) to equal: 1
  ]

  "--- dossiers"
  testADecisionAppliesItsEffects [
    | d cash pop |
    d := self open: #gite.
    cash := city budget cash. pop := city population.
    (self expect: (sim submit: #decide args: {d id. #sell})) to equal: #ok.
    (self expect: d state) to equal: #decided.
    (self expect: city budget cash) to equal: cash + 70000.
    (self expect: city population) to equal: pop + 2.
    (self expect: (sim submit: #decide args: {d id. #lease})) to equal: #refused
  ]
  testAnUnknownOptionIsRefused [
    | d |
    d := self open: #gite.
    (self expect: (sim submit: #decide args: {d id. #burnIt})) to equal: #refused.
    (self expect: d isOpen) to beTrue
  ]
  testPastItsDeadlineTheDefaultApplies [
    | d |
    d := self open: #landSale.
    sim run: 7.
    (self expect: d state) to equal: #expired.
    (self expect: d choice) to equal: #keep
  ]
  testAProjectIsPaidWeekByWeek [
    | d cash p |
    d := self open: #churchRoof.
    cash := city budget cash.
    (self expect: (sim submit: #decide args: {d id. #repair})) to equal: #ok.
    p := city projects last.
    (self expect: p netCost) to equal: 48000.
    sim run: 30.
    (self expect: p state) to equal: #done.
    (self expect: (city chronicle anySatisfy: [:n | n key == #'city.note.projectDone'])) to beTrue
  ]
  testChainsOpenLaterDossiers [
    | d |
    d := self open: #bankerOffer.
    (self expect: (sim submit: #decide args: {d id. #accept})) to equal: #ok.
    (self expect: (city scheduled anySatisfy: [:s | (s at: 3) == #bankerTrap])) to beTrue.
    (self expect: (city scheduled detect: [:s | (s at: 3) == #bankerTrap]) first) to equal: 156
  ]

  "--- staff"
  testHiringAContractAgent [
    city vacate: #technician.
    (self expect: (city holderOf: #technician)) to beNil.
    (self expect: (sim submit: #hire args: #(#technician #contract))) to equal: #ok.
    (self expect: (city holderOf: #technician)) not to beNil.
    (self expect: (city post: #technician) salary) to equal: 32000 * 115 // 100
  ]
  testATitularComesAfterTheCompetition [
    city vacate: #clerk.
    (self expect: (sim submit: #hire args: #(#clerk #titular))) to equal: #ok.
    (self expect: (sim submit: #hire args: #(#clerk #titular))) to equal: #refused.
    sim run: 12.
    (self expect: (city holderOf: #clerk)) to beNil.
    sim step.
    (self expect: (city holderOf: #clerk)) not to beNil
  ]
  testSimplifiedRealismHalvesDelays [
    | o s |
    o := CityOptions default.
    o realism: #simplified.
    s := CitySim scenario: #dyingVillage seed: 21 options: o.
    s city vacate: #clerk.
    s submit: #hire args: #(#clerk #titular).
    s run: 7.
    (self expect: (s city holderOf: #clerk)) not to beNil.
    (self expect: [o realism: #arcade]) to raise: CityError
  ]

  "--- the catalog"
  testTheCatalogHasFortyEvents [
    | cat |
    cat := CityEventCatalog village.
    (self expect: cat size >= 40) to beTrue.
    cat events do: [:e |
      (self expect: (I18n catalog includesKey: ('city.ev.' , e key , '.title') asSymbol)) to beTrue.
      e optionKeys do: [:o | (self expect: (I18n catalog includesKey: ('city.ev.' , e key , '.' , o) asSymbol)) to beTrue]]
  ]
  badEvents [
    ^{'unknown effect' -> #(#x 1 0 4 #living #a #() #(#(#a #(#(#nuke 3))))).
      'unknown condition' -> #(#x 1 0 4 #living #a #(#(#moonPhase 3)) #(#(#a #()))).
      'default not an option' -> #(#x 1 0 4 #living #b #() #(#(#a #()))).
      'huge number' -> #(#x 1 0 4 #living #a #() #(#(#a #(#(#cash 1000000000000))))).
      'bad segment' -> #(#x 1 0 4 #living #a #() #(#(#a #(#(#opinion #school 3 #(#aliens)))))).
      'short entry' -> #(#x 1 0)}
  ]
  testBadEventsAreRefused: assoc [
    <data: #badEvents>
    (self expect: [CityEventCatalog fromLiterals: {assoc value}]) to raise: CityError
  ]

  "--- the term: done when (step 1) a player finishes a 6-year term"
  testATermEndsWithAnElection [
    <timeout: 900000>
    | e |
    sim run: 312 with: (CityBot named: #spender).
    (self expect: city elections size) to equal: 1.
    e := city elections first.
    (self expect: e week) to equal: 311.
    (self expect: e seats + e opposition) to equal: 15.
    (self expect: (e legacy total between: 0 and: 100)) to beTrue.
    (self expect: (e won and: [city isRunning]) | (e won not and: [city outcome == #defeated])) to beTrue
  ]
  testOneTermGameEndsAfterTheElection [
    <timeout: 900000>
    | o s |
    o := CityOptions default.
    o terms: 1.
    s := CitySim scenario: #dyingVillage seed: 21 options: o.
    s run: 320 with: (CityBot named: #spender).
    (self expect: s city isRunning) to beFalse.
    (self expect: (#(#completed #defeated) includes: s city outcome)) to beTrue.
    (self expect: s city week) to equal: 312.
    "the replay opens at the end of the game"
    (self expect: (((CityScreens text: #replay of: s city) indexOfSubstring: 'ce qui était vrai') > 0)) to beTrue
  ]
  "done when (step 1): 3 bots get different, plausible results"
  testThreeBotsGetDifferentPlausibleResults [
    <timeout: 1800000>
    | results |
    results := #(#austere #spender #clientelist) collect: [:b | | s c |
      s := CitySim scenario: #dyingVillage seed: 7.
      s run: 312 with: (CityBot named: b).
      c := s city.
      (self expect: c elections size) to equal: 1.
      (self expect: (c population between: 350 and: 900)) to beTrue.
      (self expect: (c budget cash between: -100000 and: 2000000)) to beTrue.
      (self expect: (c approval between: -60 and: 60)) to beTrue.
      "done when (step 2): the replay shows at least 3 notable gaps between perceived and real values"
      (self expect: (CityReplay of: c) gaps size) to beAtLeast: 3.
      {c fingerprint. c budget cash. c scandalRisk. c elections first share}].
    (self expect: (results collect: [:r | r first]) asSet size) to equal: 3.
    (self expect: (results collect: [:r | r at: 2]) asSet size) to equal: 3.
    "the clientelist is the one who takes risks"
    (self expect: ((results at: 3) at: 3)) to beGreaterThan: ((results at: 1) at: 3)
  ]

  "--- the tutorial: The dying village"
  testTheDyingVillageTutorial [
    | d |
    (self expect: city name) to equal: 'Saint-Aubrac'.
    (self expect: city population) to equal: 640.
    (self expect: city currentHint key) to equal: #signBook.
    sim run: 6.
    d := city openDossiers detect: [:x | x event == #schoolThreat] ifNone: [nil].
    (self expect: d) not to beNil.
    (self expect: (sim submit: #decide args: {d id. #renovate})) to equal: #ok.
    (self expect: city currentHint key) to equal: #budget.
    sim submit: #submitBudget args: #().
    (self expect: city currentHint key) to equal: #school.
    (self expect: (city scheduled collect: [:s | s at: 3]) asArray) to equal: #(#schoolSaved #schoolLost)
  ]
  testTheSchoolVerdictFollowsThePupils [
    <timeout: 300000>
    | d |
    sim run: 6.
    d := city openDossiers detect: [:x | x event == #schoolThreat].
    sim submit: #decide args: {d id. #renovate}.
    city migrate: #modestFamilies count: 40.
    sim run: 32.
    (self expect: (city dossiers anySatisfy: [:x | x event == #schoolSaved])) to beTrue.
    (self expect: (city dossiers anySatisfy: [:x | x event == #schoolLost])) to beFalse
  ]

  "--- screens"
  testScreensAreTranslated [
    <timeout: 300000>
    | before |
    sim run: 40.
    before := I18n locale.
    [#(#fr #en) do: [:loc |
      I18n locale: loc.
      CityScreens names do: [:n | | t |
        t := CityScreens text: n of: city.
        (self expect: ((t indexOfSubstring: '[missing') > 0)) to beFalse.
        (self expect: ((t indexOfSubstring: '[city.') > 0)) to beFalse]].
     I18n locale: #en.
     (self expect: (((CityScreens text: #budget of: city) indexOfSubstring: 'Gross savings') > 0)) to beTrue]
      ensure: [I18n locale: before]
  ]
  "the screens at the start of a game (French): checksums of their text"
  testScreenChecksums [
    | before |
    before := I18n locale.
    [I18n locale: #fr.
     (self expect: (CityScreens names collect: [:n | (CityScreens checksum: n of: city) copyFrom: 1 to: 12]))
       to equal: self class checksums]
      ensure: [I18n locale: before]
  ]
  CityVillageTest class >> checksums [ ^#('a4cae8691be5' '3741fcef23fd' 'daf2b557399c' '53709f31ea96' 'dbbce805bed6' '8bf7835337df' '45d628f79105' '21ebe93a26d1' '75160e2074e4') ]
  testTheBookListsOptionsWithLetters [
    | d lines |
    d := self open: #gite.
    lines := CityScreens lines: #book of: city.
    (self expect: (lines anySatisfy: [:l | l text = '    c) Refuser'])) to beTrue.
    (self expect: (lines select: [:l | l action = {#dossier. d id}]) size) to equal: 6
  ]
]

TestCase subclass: CityHallToolTest [
  | screen desktop app |
  setUp [
    screen := Screen width: 100 height: 30.
    desktop := Desktop on: screen.
    app := desktop launch: CityHallTool.
    app newGame: 1.
    desktop handleEvent: (Key function: 3)
  ]
  tearDown [ app quit ]
  ctrl: aCharacter [ ^aCharacter value + 67108864 ]
  screenText [ desktop draw. ^screen lines inject: '' into: [:a :l | a , l , (String new: 1 withAll: (Character value: 10))] ]
  shows: aString [ ^(self screenText indexOfSubstring: aString) > 0 ]

  testOpensOnTheDesk [
    (self expect: (self shows: 'Saint-Aubrac')) to beTrue.
    (self expect: (self shows: 'Parapheur')) to beTrue.
    (self expect: app screen) to equal: #desk
  ]
  testCtrlNPlaysAWeek [
    desktop handleEvent: (self ctrl: $n).
    (self expect: app city week) to equal: 1.
    (self expect: (self shows: 'semaine 2')) to beTrue
  ]
  testScreensFollowTheList [
    app showScreen: #budget.
    (self expect: (self shows: 'Épargne brute')) to beTrue.
    app showScreen: #council.
    (self expect: (self shows: 'Conseil municipal (15 sièges)')) to beTrue
  ]
  testAnOptionIsChosenByItsLetter [
    | d guard |
    app play: 6.
    d := app city openDossiers detect: [:x | x event == #schoolThreat].
    app askOption: d id.
    desktop handleEvent: $b value.
    guard := 0.
    [d isOpen and: [guard < 200]] whileTrue: [guard := guard + 1. Processor yield].
    (self expect: d choice) to equal: #renovate
  ]
]

TestCase subclass: CityFormatTest [
  testPercentages [
    (self expect: (#('22' '22,5' '22.25' ' 7 %' '0,05') collect: [:s | CityFormat parsePercent: s])) to equal: #(2200 2250 2225 700 5).
    (self expect: (#('' 'abc' '1,2,3' '22,' '-3' '1234567') collect: [:s | CityFormat parsePercent: s])) to equal: #(nil nil nil nil nil nil).
    (self expect: (CityFormat percent: 2205)) to equal: '22,05 %'
  ]
  testMoney [
    (self expect: (CityFormat money: 1234567)) to equal: '1 234 567 €'.
    (self expect: (CityFormat money: -950)) to equal: '-950 €'.
    (self expect: (CityFormat money: 0)) to equal: '0 €'
  ]
]

TestCase subclass: CityInfoTest [
  | sim city |
  setUp [ sim := CitySim scenario: #dyingVillage seed: 3. city := sim city ]
  indicators [ ^CityInfo indicators ]

  testAttentionIsLimitedEachWeek [
    (self expect: city attentionLeft) to equal: 6.
    #(#modestFamilies #executives #students) do: [:g | (self expect: (sim submit: #meet args: {g})) to equal: #ok].
    (self expect: city attentionLeft) to equal: 0.
    (self expect: (sim submit: #meet args: #(#precarious))) to equal: #noTime.
    "setting a rate is part of the budget work: it costs nothing"
    (self expect: (sim submit: #setRate args: #(#property 2300))) to equal: #ok.
    sim step.
    (self expect: city attentionLeft) to equal: 6
  ]
  testNothingIsKnownBeforeTheSourcesReport [
    self indicators do: [:i | (self expect: (city info latest: i)) to beNil]
  ]
  testReadingsArriveAfterTheirDelay [
    | r |
    sim run: 3.
    r := city info latest: #pupils.
    (self expect: r) not to beNil.
    (self expect: r received - r measured) to equal: 1.
    (self expect: r source) to equal: #teacher.
    (self expect: (city info pending anySatisfy: [:x | x received > city week])) to beTrue
  ]
  "every indicator comes with a source and a range around the value"
  testIndicatorsHaveASourceAndARange: anIndicator [
    <data: #indicators>
    | r |
    sim run: 20.
    r := city info latest: anIndicator.
    (self expect: r) not to beNil.
    (self expect: (r low <= r value and: [r value <= r high])) to beTrue.
    (self expect: (city info source: r source)) not to beNil
  ]
  testTheDeskShowsWhatTheMayorKnows [
    | r t |
    sim run: 2.
    (city info source: #cafe) bias: 9.
    sim run: 1.
    r := city info latest: #approval.
    (self expect: r error) to beAtLeast: 9 - 6.
    t := CityScreens text: #desk of: city.
    (self expect: ((t indexOfSubstring: (CityFormat signed: r value)) > 0)) to beTrue
  ]
  testAMeetingHearsOneGroup [
    | r |
    (self expect: (sim submit: #meet args: #(#modestRetirees))) to equal: #ok.
    sim step.
    r := (city info history: #approval) detect: [:x | x source == #meeting].
    (self expect: (r value - (city approvalOf: #modestRetirees)) abs) to beAtMost: 10.
    (self expect: (sim submit: #meet args: #(#aliens))) to equal: #refused
  ]
  testAnAuditTellsTheTruthAndChecksTheSources [
    <timeout: 300000>
    | cash teacher |
    sim run: 20.
    cash := city budget cash.
    (self expect: (sim submit: #audit args: #(#pupils))) to equal: #ok.
    (self expect: city budget cash) to equal: cash - City auditCost.
    sim run: 7.
    teacher := city info source: #teacher.
    (self expect: teacher checks) to beAtLeast: 1.
    "the teacher is a little optimistic"
    (self expect: teacher knownBias) to beAtLeast: 0.
    (self expect: ((city info history: #pupils) anySatisfy: [:x | x source == #audit and: [x value = x truth]])) to beTrue.
    (self expect: (sim submit: #audit args: #(#weather))) to equal: #refused
  ]
  testTheCafeSpreadsRumoursTrueAndFalse [
    <timeout: 600000>
    sim run: 156.
    (self expect: city info rumours size) to beAtLeast: 5.
    (self expect: (city info rumours anySatisfy: [:r | r isTrue])) to beTrue.
    (self expect: (city info rumours anySatisfy: [:r | r isTrue not])) to beTrue
  ]
  testNoReportWithoutTheReporter [
    <timeout: 300000>
    city vacate: #technician.
    sim run: 20.
    (self expect: ((city info history: #roads) anySatisfy: [:r | r source == #works])) to beFalse
  ]
]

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

TestCase subclass: CityPoliticsTest [
  | sim city |
  setUp [ sim := CitySim scenario: #commuterTown seed: 3. city := sim city ]
  "with one-year terms the campaign opens in week 25 and the rounds are in weeks 50 and 51"
  toCampaign [ city country termYears: 1. [city campaign isNil and: [city week < 60]] whileTrue: [sim step] ]
  toFirstRound [ self toCampaign. [city campaign round = 0] whileTrue: [sim step] ]
  open: aKey [ ^city openDossier: (sim catalog at: aKey) sim: sim ]
  accept: aKey option: anOption [ | d | d := self open: aKey. ^sim submit: #decide args: {d id. anOption} ]
  badDecisions [
    ^#(#(#promise #housing) #(#merge 1) #(#bargain 1) #(#bargain 99999) #(#respond 99999 #deny) #(#pressConference #weather)
       #(#protect 99999))
  ]

  "done when (step 5): a campaign is played with a list merger"
  testACampaignIsPlayedWithAListMerger [
    <timeout: 900000>
    | camp mine cit e |
    self toCampaign.
    (self expect: city campaign opened) to equal: 25.
    (self expect: (sim submit: #promise args: #(#housing))) to equal: #ok.
    [city campaign round = 0] whileTrue: [sim step].
    camp := city campaign.
    mine := camp listKeyed: #mayor.
    cit := camp listKeyed: #citizens.
    (self expect: (camp lists allSatisfy: [:l | (camp share1Of: l) <= 50])) to beTrue.
    (self expect: (camp share1Of: cit)) to beAtLeast: 5.
    (self expect: (sim submit: #merge args: {cit id})) to equal: #ok.
    sim step.
    e := city elections last.
    (self expect: e mayorElected) to beTrue.
    (self expect: e share) to beGreaterThan: (camp share1Of: mine).
    (self expect: e seats + e opposition) to equal: (city country seatsFor: city population).
    (self expect: e seats * 2) to beGreaterThan: e seats + e opposition.
    (self expect: city coalition first) to equal: cit topic.
    (self expect: ((city coalition at: 2) allSatisfy: [:id | (city person: id) isMajority and: [city council members includes: id]])) to beTrue.
    (self expect: city campaign) to beNil.
    (self expect: city status) to equal: #running
  ]
  testWithoutTheMergerTheMayorLoses [
    <timeout: 900000>
    self toFirstRound.
    sim step.
    (self expect: city elections last mayorElected) to beFalse.
    (self expect: city outcome) to equal: #defeated
  ]
  testTheCoalitionLeavesAfterTwoBadQuarters [
    <timeout: 900000>
    | partners |
    self toFirstRound.
    sim submit: #merge args: {(city campaign listKeyed: #citizens) id}.
    sim step.
    partners := city coalition at: 2.
    city opinion: city coalition first by: -80 for: #all.
    sim run: 30.
    (self expect: city coalition) to beNil.
    (self expect: (partners anySatisfy: [:id | (city person: id) isMajority])) to beFalse.
    (self expect: (city chronicle anySatisfy: [:n | n key == #'city.note.coalitionWarns'])) to beTrue
  ]
  testPromisesOnlyDuringTheCampaign [
    <timeout: 600000>
    (self expect: (sim submit: #promise args: #(#housing))) to equal: #refused.
    self toCampaign.
    (self expect: (sim submit: #promise args: #(#housing))) to equal: #ok.
    (self expect: (sim submit: #promise args: #(#housing))) to equal: #refused.
    (self expect: city promises first deadline) to equal: city week + 26 + city country termWeeks
  ]
  testABrokenPromiseIsRemembered [
    <timeout: 600000>
    | p |
    self toCampaign.
    sim submit: #promise args: #(#housing).
    p := city promises first.
    city opinion: #housing by: -30 for: #all.
    p deadline: city week.
    city checkPromises.
    (self expect: p state) to equal: #broken.
    (self expect: (city group: #developer) memory) to equal: 1.
    (self expect: (city group: #landlord) relation) to equal: -10
  ]
  testAnOpponentHasAPrice [
    | p |
    p := city councillors detect: [:x | x notNil and: [x isMajority not and: [(city priceOf: x) == #equipment]]].
    (self expect: (sim submit: #bargain args: {p id})) to equal: #ok.
    (self expect: p relation) to equal: 10.
    (self expect: (sim submit: #bargain args: {p id})) to equal: #refused.
    (self expect: city scandalRisk) to beAtLeast: 5
  ]
  testABargainCanBringAnOpponentIn [
    | p |
    p := city councillors detect: [:x | x notNil and: [x isMajority not]].
    p relation: 0.
    sim submit: #bargain args: {p id}.
    (self expect: p isMajority) to beTrue
  ]
  testGroupsFollowTheirFigures [
    self accept: #barNoise option: #ignore.
    (self expect: (city group: #residents) relation) to equal: -15
  ]
  testAPressConferenceSetsTheTopic [
    (self expect: (sim submit: #pressConference args: #(#school))) to equal: #ok.
    (self expect: city media first headlines last) to equal: {city week. #school. #good}
  ]
  "done when (step 5): a scandal arises from a hidden fact and follows its judicial chain"
  testABribeComesOutAndGoesToCourt [
    <timeout: 1800000>
    | a stages |
    city options realism: #simplified.
    (self expect: (self accept: #developerOffer option: #accept)) to equal: #ok.
    a := city affairs first.
    (self expect: a isHidden) to beTrue.
    (self expect: a target) to equal: #mayor.
    (self expect: a witnesses notEmpty) to beTrue.
    (self expect: ((CityScreens text: #politics of: city) indexOfSubstring: 'pot-de-vin') = 0) to beTrue.
    [a isHidden and: [city week < 200]] whileTrue: [sim step].
    (self expect: a stage) to equal: #article.
    (self expect: city isOver) to beFalse.
    (self expect: (city chronicle anySatisfy: [:n | n key == #'city.note.affairOut'])) to beTrue.
    (self expect: (sim submit: #respond args: {a id. #deny})) to equal: #ok.
    [a isOpen and: [city week < 600 and: [city isOver not]]] whileTrue: [sim step].
    stages := a history collect: [:h | h at: 2].
    (self expect: stages asArray) to equal: #(#article #investigation #indictment #trial #closed).
    "a denial that falls makes it worse: the court declares the mayor ineligible"
    (self expect: a outcome) to equal: #ineligible.
    (self expect: city outcome) to equal: #ineligible
  ]
  testTheInvestigationTakesSixMonthsToFourYears [
    <timeout: 900000>
    | a |
    self accept: #deputyConflict option: #allow.
    a := city affairs first.
    city discover: a.
    sim submit: #respond args: {a id. #assume}.
    (self expect: a stage) to equal: #investigation.
    (self expect: a next - city week) to beAtLeast: 26.
    (self expect: a next - city week) to beAtMost: 208
  ]
  testAScapegoatLosesHisPost [
    | a |
    self accept: #riggedTender option: #award.
    a := city affairs first.
    city discover: a.
    (self expect: (sim submit: #respond args: {a id. #scapegoat})) to equal: #ok.
    (self expect: (city post: #technician) isVacant) to beTrue.
    (self expect: a target == #mayor | (a target = (a witnesses first))) to beTrue
  ]
  testReportingTheRacketSendsTheGangToCourt [
    <timeout: 1800000>
    | a |
    city options realism: #simplified.
    self accept: #racket option: #report.
    a := city affairs first.
    (self expect: a target) to equal: #crime.
    (self expect: a stage) to equal: #investigation.
    (self expect: city fear) to equal: 10.
    [a isOpen and: [city week < 300 and: [city isOver not]]] whileTrue: [sim step].
    (self expect: a outcome) to equal: #convicted.
    (self expect: city fear) to equal: 0
  ]
  testAnIgnoredRacketSpreadsFear [
    <timeout: 1200000>
    | control |
    control := CitySim scenario: #commuterTown seed: 3.
    control run: 52.
    self accept: #racket option: #ignore.
    sim run: 52.
    (self expect: city fear) to beAtLeast: 30.
    (self expect: city climate == #calm) to beFalse.
    (self expect: (city opinionOn: #safety)) to beLessThan: (control city opinionOn: #safety) - 3
  ]
  testFearSilencesWitnesses [
    | a quiet |
    self accept: #deputyConflict option: #allow.
    a := city affairs first.
    quiet := city discoveryOf: a.
    city fear: 60.
    (self expect: (city discoveryOf: a)) to beLessThan: quiet
  ]
  testAThreatenedWitnessCanBeProtected [
    | a |
    self accept: #racket option: #report.
    a := city affairs first.
    city intimidateWitnesses.
    (self expect: (city talkingWitnesses: a)) to equal: 0.
    (self expect: (sim submit: #protect args: {a witnesses first})) to equal: #ok.
    (self expect: a isSilenced) to beFalse
  ]
  testHonestBotsRefuseTheBribe [
    | d |
    d := self open: #developerOffer.
    #(#austere #spender) do: [:b | (self expect: ((CityBot named: b) choose: d in: city sim: sim) == #accept) to beFalse].
    (self expect: ((CityBot named: #clientelist) choose: d in: city sim: sim)) to equal: #accept
  ]
  testBadDecisionsAreRefused: anArray [
    <data: #badDecisions>
    (self expect: (sim submit: anArray first args: (anArray copyFrom: 2 to: anArray size))) to equal: #refused
  ]
  testThePoliticsScreenShowsTheOpinionMatrix [
    | t |
    t := CityScreens text: #politics of: city.
    (self expect: (t indexOfSubstring: 'Opinions par groupe et par sujet') > 0) to beTrue.
    (self expect: (t indexOfSubstring: 'familles modestes') > 0) to beTrue.
    (self expect: (t indexOfSubstring: 'prix : ') > 0) to beTrue
  ]
  testTheReplayShowsHiddenAffairs [
    self accept: #deputyConflict option: #allow.
    city endGame: #completed.
    (self expect: ((CityScreens text: #replay of: city) indexOfSubstring: 'un conflit d''intérêts') > 0) to beTrue
  ]
  "a replay replays decisions only: a clientelist's game, affairs and all, drawn by the events"
  testAPoliticalGameReplaysToTheSameFingerprint [
    <timeout: 1800000>
    sim run: 120 with: (CityBot named: #clientelist).
    (self expect: (CitySim replay: city) city fingerprint) to equal: city fingerprint
  ]
]
