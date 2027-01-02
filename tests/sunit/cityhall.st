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
    <timeout: 60000>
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
    s run: 52 with: (CityBot named: #spender).
    (self expect: s city journal notEmpty) to beTrue.
    r := CitySim replay: s city.
    (self expect: r city week) to equal: 52.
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
  testOneTermGameEndsAfterTheElection [
    <timeout: 900000>
    | o s e |
    o := CityOptions default.
    o terms: 1.
    s := CitySim scenario: #dyingVillage seed: 21 options: o.
    s run: 320 with: (CityBot named: #spender).
    (self expect: s city isRunning) to beFalse.
    (self expect: (#(#completed #defeated) includes: s city outcome)) to beTrue.
    (self expect: s city week) to equal: 312.
    (self expect: s city elections size) to equal: 1.
    e := s city elections first.
    (self expect: e week) to equal: 311.
    (self expect: e seats + e opposition) to equal: 15.
    (self expect: (e legacy total between: 0 and: 100)) to beTrue.
    (self expect: e won) to equal: (s city outcome == #completed).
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
    <timeout: 120000>
    | before |
    before := I18n locale.
    [I18n locale: #fr.
     (self expect: (CityScreens names collect: [:n | (CityScreens checksum: n of: city) copyFrom: 1 to: 12]))
       to equal: self class checksums]
      ensure: [I18n locale: before]
  ]
  CityVillageTest class >> checksums [ ^#('ac97f48f0a34' '3741fcef23fd' 'daf2b557399c' '53709f31ea96' 'dbbce805bed6' '8bf7835337df' '45d628f79105' 'aa79a19bab8f' '89631fb385a4' 'bc71fa1dfe27' 'c36dc28372ab' '21ebe93a26d1' '75160e2074e4') ]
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
  testABorrowingIsTypedAsAnAmountAndYears [
    | n guard |
    n := app city journal size.
    app askBorrow.
    desktop draw.
    desktop handleEvent: 13.
    guard := 0.
    [app city journal size = n and: [guard < 200]] whileTrue: [guard := guard + 1. Processor yield].
    (self expect: app city journal last kind) to equal: #borrow.
    (self expect: app city journal last args) to equal: #(100000 20)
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
