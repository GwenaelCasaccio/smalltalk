"City Hall (epic #734), step 5 (99-cityhallpolitics.st): list election, campaign, mergers, coalition,
 prices, groups, press, affairs and the courts, organised crime."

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
