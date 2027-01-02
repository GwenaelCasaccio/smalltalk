"City Hall (epic #734), step 15 (99-cityhalltownzgen.st): generated towns, the sandbox and the day
 after the scandal. A hundred seeds are checked for consistency; bots then play terms in a sample of
 them (bench/cityhall.sh plays them all, and many more, on the multicore pool)."

"what a town must be, whatever the seed: the list of what is wrong"
Object subclass: CityConsistency [
  CityConsistency class >> problemsOf: c [
    | out must o ids names size catalog |
    out := OrderedCollection new.
    must := [:ok :what | ok ifFalse: [out add: what]].
    o := c origin.
    size := #(#(#village 250 1700 4) #(#smallTown 2300 8800 6) #(#midTown 11500 44000 9) #(#largeCity 56000 210000 12) #(#metropolis 270000 800000 14))
      detect: [:a | a first == c tier].
    must value: (c population between: (size at: 2) and: (size at: 3)) value: #population.
    must value: (c districts size between: 2 and: (size at: 4)) value: #districtCount.
    must value: (c districts allSatisfy: [:d | (c populationIn: d id) > 0]) value: #emptyDistrict.
    must value: (c districts inject: 0 into: [:s :d | s + (c populationIn: d id)]) = c population value: #populationSum.
    names := (c districts collect: [:d | d name]) asArray.
    must value: names asSet size = names size value: #districtNames.
    must value: (c cohorts allSatisfy: [:k | k size >= 0]) value: #cohorts.
    "history in order, one founding era"
    must value: ((2 to: o eras size) allSatisfy: [:i | ((o eras at: i - 1) at: 2) <= ((o eras at: i) at: 2)]) value: #eraOrder.
    must value: (o eras count: [:e | ((CityOrigin eraSpecs detect: [:a | a first == e first]) at: 2) == #founding]) = 1 value: #founding.
    must value: (o eras allSatisfy: [:e | | a | a := CityOrigin eraSpecs detect: [:x | x first == e first]. (a at: 5) isNil or: [(a at: 5) includes: o relief]]) value: #eraRelief.
    must value: o sites size = c districts size value: #sites.
    must value: (o sites collect: [:s | {s at: 2. s at: 3} printString]) asSet size = o sites size value: #sameSite.
    "people and posts"
    ids := (c people collect: [:p | p id]) asSet.
    must value: ids size = c people size value: #ids.
    must value: c council members size = (c country seatsFor: c population) value: #councilSize.
    must value: (c council members allSatisfy: [:i | ids includes: i]) value: #councilMembers.
    must value: ((c councillors count: [:p | p isMajority]) * 2) > c council members size value: #majority.
    must value: (c posts allSatisfy: [:p | (p holder isNil or: [ids includes: p holder]) and: [p reportsTo == #mayor or: [(c post: p reportsTo) notNil]]]) value: #posts.
    must value: c mayor notNil value: #mayor.
    "money: it starts balanced, with a debt the town can carry"
    must value: c keepsGoldenRule value: #goldenRule.
    must value: (c netSavings // c population between: 4 and: 100) value: #savings.
    must value: (c debtYears between: 5 and: 300) value: #debtYears.
    must value: c budget cash > 0 value: #cash.
    must value: (City services allSatisfy: [:k | (c service: k) between: 20 and: 80]) value: #services.
    (#(#midTown #largeCity #metropolis) includes: c tier) ifTrue: [
      must value: c hasEconomy value: #economy.
      must value: (c economy jobs * 100 // c actives between: 70 and: 105) value: #jobs.
      must value: (c economy housing allSatisfy: [:h | h stock > 0]) value: #housing].
    must value: c hasMetro == (c tier == #metropolis) value: #metro.
    c hasMetro ifTrue: [
      must value: (c metro members inject: 0 into: [:s :m | s + m population]) = c population value: #memberSum.
      must value: (c metro members allSatisfy: [:m | m population > 0]) value: #memberPopulation].
    "three to ten files, all of them known events, one after the other"
    catalog := CityEventCatalog all.
    must value: (o files size between: 3 and: 10) value: #fileCount.
    must value: o files asSet size = o files size value: #sameFile.
    must value: (o files allSatisfy: [:k | (catalog at: k) notNil]) value: #unknownFile.
    must value: (o files allSatisfy: [:k | c scheduled anySatisfy: [:s | (s at: 2) == #event and: [(s at: 3) == k]]]) value: #fileNotScheduled.
    must value: ((CityNation parties includes: c nation government) and: [CityNation parties includes: c nation mayorParty]) value: #parties.
    must value: (c nation neighbours size between: 2 and: 4) value: #neighbours.
    ^out asArray
  ]
]

Object subclass: CityGenCase [
  | tier bot seed |
  CityGenCase class >> tier: t bot: b seed: n [ ^self new setTier: t bot: b seed: n ]
  setTier: t bot: b seed: n [ tier := t. bot := b. seed := n ]
  tier [ ^tier ] bot [ ^bot ] seed [ ^seed ]
  printOn: s [ s nextPutAll: tier; space; nextPutAll: bot; space; print: seed ]
]

TestCase subclass: CityGeneratorTest [
  any [ ^CityOptions default startTier: #any; yourself ]
  sandbox: seed options: o [ ^CitySim scenario: #sandbox seed: seed options: o ]

  "done when: 100 generated towns pass the consistency checks"
  ranges [ ^#(#(1 25) #(26 50) #(51 75) #(76 100)) ]
  testAHundredTownsAreConsistent: aRange [
    <data: #ranges>
    <timeout: 240000>
    | bad |
    bad := OrderedCollection new.
    aRange first to: (aRange at: 2) do: [:seed | | p |
      p := CityConsistency problemsOf: (self sandbox: seed options: self any) city.
      p isEmpty ifFalse: [bad add: {seed. p}]].
    (self expect: bad asArray) to equal: #()
  ]
  testTheHundredTownsAreVaried [
    <timeout: 240000>
    | names tiers reliefs cultures plans |
    plans := (1 to: 100) asArray collect: [:seed | CityBlueprint seed: seed options: self any].
    names := (plans collect: [:p | p name]) asSet. tiers := (plans collect: [:p | p tier]) asSet.
    reliefs := (plans collect: [:p | p relief]) asSet. cultures := (plans collect: [:p | p culture]) asSet.
    (self expect: names size) to beGreaterThan: 70.
    (self expect: tiers size) to equal: 5.
    (self expect: reliefs size) to equal: 4.
    (self expect: cultures size) to equal: 4
  ]
  "bots finish a term: to its end, or to a defeat the rules know"
  games [
    ^{CityGenCase tier: #village bot: #austere seed: 11. CityGenCase tier: #village bot: #idle seed: 12.
      CityGenCase tier: #smallTown bot: #spender seed: 13. CityGenCase tier: #smallTown bot: #clientelist seed: 14.
      CityGenCase tier: #midTown bot: #austere seed: 15. CityGenCase tier: #largeCity bot: #spender seed: 16.
      CityGenCase tier: #metropolis bot: #clientelist seed: 17}
  ]
  testBotsFinishATerm: aCase [
    <data: #games>
    <timeout: 600000>
    | sim c |
    sim := self sandbox: aCase seed options: (CityOptions default startTier: aCase tier; terms: 1; yourself).
    sim run: 312 with: (CityBot named: aCase bot).
    c := sim city.
    (self expect: c isOver) to beTrue.
    (self expect: (#(#completed #defeated #trusteeship #ineligible) includes: c outcome)) to beTrue.
    (self expect: c outcome == #trusteeship | (c outcome == #ineligible) | (c week = 312)) to beTrue.
    (self expect: c population) to beGreaterThan: 100
  ]
  testTheSameSeedGivesTheSameTown [
    <timeout: 60000>
    | a b |
    a := (self sandbox: 42 options: self any) city. b := (self sandbox: 42 options: self any) city.
    (self expect: a fingerprint) to equal: b fingerprint.
    (self expect: (self sandbox: 43 options: self any) city name = a name) to beFalse
  ]
  testAGeneratedGameIsSavedAndReplayed [
    <timeout: 120000>
    | sim copy |
    sim := self sandbox: 21 options: (CityOptions default startTier: #smallTown; profile: #troubled; yourself).
    sim run: 30 with: (CityBot named: #spender).
    copy := City fromData: sim city asData.
    (self expect: copy fingerprint) to equal: sim city fingerprint.
    (self expect: copy origin files) to equal: sim city origin files.
    (self expect: (CitySim replay: sim city) city fingerprint) to equal: sim city fingerprint
  ]
  testADamagedOriginIsRefused [
    | c bad |
    c := (self sandbox: 5 options: (CityOptions default startTier: #village; yourself)) city.
    c origin files: 12.
    (self expect: [City fromData: c asData]) to raise: CityError.
    bad := CityOrigin relief: #moon river: 'x' eras: #() culture: #swing profile: #calm.
    (self expect: [CityOrigin fromData: bad asData]) to raise: CityError
  ]
  testSizesAndTimesAreOptions [
    <timeout: 60000>
    | o |
    #(#village #smallTown #midTown #largeCity #metropolis) do: [:t |
      (self expect: (CityBlueprint seed: 3 options: (CityOptions default startTier: t; yourself)) tier) to equal: t].
    o := CityOptions default.
    (self expect: [o startTier: #planet]) to raise: CityError.
    (self expect: [o profile: #sunny]) to raise: CityError.
    o profile: #dark.
    (self expect: [CitySim scenario: #sandbox seed: 1 options: o]) to raise: CityError.
    o darkTimes: true.
    (self expect: ((CitySim scenario: #sandbox seed: 1 options: o) city scheduled anySatisfy: [:s | (s at: 2) == #regime])) to beTrue
  ]
  testTheFilesOfTheHandoverArrive [
    <timeout: 60000>
    | sim |
    sim := self sandbox: 8 options: (CityOptions default startTier: #village; yourself).
    sim run: 26.
    (self expect: (sim city origin files allSatisfy: [:k | sim city dossiers anySatisfy: [:d | d event == k]])) to beTrue
  ]
  testEveryScenarioHasAnOrigin [
    <timeout: 120000>
    CityScenario names do: [:k | | c |
      c := (CitySim scenario: k seed: 2 options: (CityOptions default darkTimes: k == #homeFront; yourself)) city.
      (self expect: c origin sites size) to equal: c districts size.
      (self expect: c origin eras notEmpty) to beTrue]
  ]
  testTheDayAfterTheScandal [
    <timeout: 120000>
    | sim c low |
    sim := CitySim scenario: #afterScandal seed: 4. c := sim city.
    low := c posts count: [:p | p holder notNil and: [(c person: p holder) isDisloyal]].
    (self expect: low) to beGreaterThan: 3.
    (self expect: (c post: #finance) isVacant) to beTrue.
    (self expect: (c opinionOn: #integrity)) to beLessThan: -20.
    sim run: 22.
    (self expect: (c dossiers anySatisfy: [:d | d event == #scandalHandover])) to beTrue.
    (self expect: (c dossiers anySatisfy: [:d | d event == #scandalTrial])) to beTrue.
    (self expect: (c dossiers detect: [:d | d event == #scandalHandover]) title) to equal: 'Votre premier jour'
  ]
]
