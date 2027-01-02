"City Hall (epic #734), step 7 (99-cityhallnation.st): the nation, its laws and economy, the forced
 intercommunal grouping, the mayor's levers."

TestCase subclass: CityNationTest [
  | sim city |
  setUp [ sim := CitySim scenario: #midTown seed: 3. city := sim city ]
  lawKeys [ ^CityLaw keys ]
  badMergerDecisions [ ^#(#(#mergerSeats 100) #(#mergerSeats 950) #(#mergerCompetence #police) #(#mergerPartner 999) #(#mergerTax 99999)) ]
  merger [ city enactLaw: #forcedMerger. ^city nation merger ]
  "the three small neighbours, as partners"
  smallPartners: m [ (m neighbours reject: [:n | n isBig]) do: [:n | (self expect: (sim submit: #mergerPartner args: {n id})) to equal: #ok] ]

  testTheMidTownLivesInAMovingCountry [
    | n |
    n := city nation.
    (self expect: n) not to beNil.
    (self expect: (CityNation parties includes: n government)) to beTrue.
    (self expect: n mayorParty) to equal: #centre.
    (self expect: city country loanRateBp) to equal: n policyRate + 250.
    (self expect: city country version) to equal: 1.
    (self expect: n neighbours size) to equal: 4.
    (self expect: ((CityScreens text: #nation of: city) indexOfSubstring: 'Gouvernement :') > 0) to beTrue
  ]
  "every game lives in a moving country, scaled to the village"
  testTheVillageLivesInAMovingCountry [
    | s c l |
    s := CitySim scenario: #dyingVillage seed: 3.
    c := s city.
    (self expect: c nation) not to beNil.
    (self expect: (c nation law: #grantCut) stage) to equal: #announced.
    (self expect: (c hints anySatisfy: [:h | h key == #country])) to beTrue.
    l := c loans first.
    (self expect: l kind) to equal: #variable.
    c setPolicyRate: 300.
    (self expect: l rateBp) to equal: 600.
    c nation government: #centre; opinion: -40.
    (self expect: c nationalWave) to equal: -4.
    (self expect: ((CityScreens text: #nation of: c) indexOfSubstring: 'Gouvernement :') > 0) to beTrue
  ]
  testTheRuralSchoolsPactHelpsOnlySmallCommunes [
    | s before |
    s := CitySim scenario: #dyingVillage seed: 3.
    before := s city budget recurring size.
    s city enactLaw: #ruralSchools.
    (self expect: s city budget recurring size) to equal: before + 1.
    (self expect: (s city budget recurring last at: 3)) to equal: s city pupils * 300.
    before := city budget recurring size.
    city enactLaw: #ruralSchools.
    (self expect: city budget recurring size) to equal: before
  ]
  testTheCommuterTownToo [
    | s |
    s := CitySim scenario: #commuterTown seed: 3.
    (self expect: s city nation mayorParty) to equal: #right.
    (self expect: s city nation neighbours size) to equal: 2
  ]
  testTheLawCatalog [
    (self expect: CityLaw keys size) to equal: 16.
    (self expect: CityLaw checkCatalog) to beTrue.
    CityLaw keys do: [:k | (self expect: (CityText at: ('city.law.' , k) asSymbol) = ('city.law.' , k)) to beFalse]
  ]
  testEveryLawCanComeIntoForce: aKey [
    <data: #lawKeys>
    | l |
    l := city enactLaw: aKey.
    (self expect: l stage) to equal: #inForce.
    (self expect: city country version) to equal: 2.
    (self expect: (city chronicle anySatisfy: [:x | x key == #'city.note.lawInForce'])) to beTrue
  ]
  testALawFollowsItsCalendar [
    <timeout: 300000>
    | l stages |
    l := city proposeLaw: #grantCut.
    (self expect: l stage) to equal: #announced.
    (self expect: l next) to equal: 8.
    stages := OrderedCollection with: #announced.
    [l isPending and: [city week < 80]] whileTrue: [sim step. (stages includes: l stage) ifFalse: [stages add: l stage]].
    (self expect: (stages at: 2)) to equal: #debate.
    (self expect: (#(#inForce #rejected) includes: l stage)) to beTrue.
    l stage == #inForce ifTrue: [(self expect: (city country rule: #grantPct)) to equal: -5]
  ]
  testTheGrantCutLowersTheGrant [
    | before |
    before := city country grantFor: 28000.
    city enactLaw: #grantCut.
    (self expect: (city country grantFor: 28000)) to equal: before * 95 // 100
  ]
  "--- the mayor's levers"
  testLobbyingCountsMoreWithTheAssociationAndAMinister [
    | l |
    l := city proposeLaw: #earlyChildhood.
    ((self expect: (sim submit: #lobby args: #(#earlyChildhood)))) to equal: #ok.
    (self expect: l lobbying) to equal: 1.
    ((self expect: (sim submit: #association args: #(#join)))) to equal: #ok.
    ((self expect: (sim submit: #association args: #(#join)))) to equal: #refused.
    (self expect: (city budget recurring anySatisfy: [:x | (x at: 2) == #association])) to beTrue.
    city nation minister: true.
    city info newWeek: 20.
    ((self expect: (sim submit: #lobby args: #(#earlyChildhood)))) to equal: #ok.
    (self expect: l lobbying) to equal: 7.
    city enact: l.
    ((self expect: (sim submit: #lobby args: #(#earlyChildhood)))) to equal: #refused.
    ((self expect: (sim submit: #association args: #(#leave)))) to equal: #ok
  ]
  testAnAmendedLawCompensatesMore [
    | l aid cost |
    l := city proposeLaw: #earlyChildhood.
    l amended: true.
    city enact: l.
    cost := (city budget recurring detect: [:x | (x at: 2) == #earlyChildhood]) at: 3.
    aid := (city budget recurring detect: [:x | (x at: 2) == #earlyChildhoodAid]) at: 3.
    (self expect: cost) to equal: city population * 40.
    (self expect: aid) to equal: cost * 80 // 100
  ]
  testAnAbolishedTaxIsCompensatedByVat [
    | before |
    before := city taxRevenue: #business.
    city enactLaw: #businessTaxAbolished.
    (self expect: (city taxRevenue: #business)) to equal: 0.
    (self expect: ((city budget recurring detect: [:x | (x at: 2) == #vatShare]) at: 3)) to equal: before.
    city budget voted: false.
    (self expect: (city setRate: #business to: 1000)) to equal: #refused
  ]
  testTheDebtRuleForbidsLoans [
    city enactLaw: #debtRule.
    city loans add: (CityLoan id: city newId principal: 90000000 remaining: 90000000 rateBp: 400 years: 30).
    (self expect: (city borrow: 100000 years: 10)) to equal: #refused.
    (self expect: (city chronicle anySatisfy: [:x | x key == #'city.note.debtLimit'])) to beTrue
  ]
  testTheSpendingCapFines [
    city enactLaw: #spendingCap.
    city budget accounts add: (CityAccount year: 2025 revenue: 0 expenses: 30000000 capital: 0 investment: 0 debt: 0 cash: 0).
    city budget accounts add: (CityAccount year: 2026 revenue: 0 expenses: 31000000 capital: 0 investment: 0 debt: 0 cash: 0).
    city checkSpendingCap.
    (self expect: ((city budget recurring detect: [:x | (x at: 2) == #capFine]) at: 3)) to equal: 31000000 - 30360000 // 2
  ]
  "--- national politics and economy"
  testAnUnpopularGovernmentFalls [
    | old |
    old := city nation government.
    city nation opinion: -80; minister: true.
    city nationalElection: (city random: #nation).
    (self expect: city nation government = old) to beFalse.
    (self expect: city nation minister) to beFalse.
    (self expect: city nation election) to equal: 260
  ]
  testTheNationalWave [
    city nation government: #centre; opinion: -40.
    (self expect: city nationalWave) to equal: -8.
    city nation government: #left.
    (self expect: city nationalWave) to equal: 2.
    city nation opinion: 10.
    (self expect: city nationalWave) to equal: 0
  ]
  testInflationRaisesCostsMoreThanBases [
    | salary base general |
    salary := (city post: #finance) salary.
    base := city budget basePerInhabitant: #property.
    general := city budget spendingOf: #maintenance.
    city nation inflation: 500.
    city inflationYear.
    (self expect: (city post: #finance) salary) to equal: salary * 10500 // 10000.
    (self expect: (city budget spendingOf: #maintenance)) to equal: general * 10500 // 10000.
    (self expect: (city budget basePerInhabitant: #property)) to equal: base * 20500 // 20000
  ]
  testTheCentralBankFollowsInflation [
    | rate l |
    city takeLoan: 1000000 years: 10 kind: #variable.
    l := city loans last.
    rate := city nation policyRate.
    city nation inflation: 600.
    4 timesRepeat: [city centralBank].
    (self expect: city nation policyRate) to equal: rate + 100.
    (self expect: city country loanRateBp) to equal: rate + 350.
    (self expect: l rateBp) to equal: rate + 350 + 100
  ]
  "done when (step 7): a rate rise puts an indebted town on alert"
  testARateRisePutsAnIndebtedTownOnAlert [
    <timeout: 300000>
    | calm shock |
    calm := City fromData: city asData.
    shock := City fromData: city asData.
    {calm. shock} do: [:c | c takeLoan: 12000000 years: 15 kind: #variable].
    shock raisePolicyRateTo: 600.
    CityForecast advance: calm months: 12.
    CityForecast advance: shock months: 12.
    (self expect: (#(#alert #red) includes: shock financeAlert)) to beTrue.
    (self expect: (#(#none #watch) includes: calm financeAlert)) to beTrue
  ]

  "--- the forced grouping (done when, step 7: a playable negotiation)"
  testTheMergerLawOpensANegotiation [
    | m |
    m := self merger.
    (self expect: m isOpen) to beTrue.
    (self expect: m minimum) to equal: 40000.
    (self expect: m deadline) to equal: 78.
    (self expect: m neighbours size) to equal: 4.
    (self expect: (city openDossiers anySatisfy: [:d | d event == #mergerLaw])) to beTrue.
    (self expect: ((CityScreens text: #nation of: city) indexOfSubstring: 'Villeneuve-sur-Serre') > 0) to beTrue.
    (self expect: (CityScreens checksum: #nation of: city) size) to equal: 64
  ]
  testANegotiatedGrouping [
    | m general inter |
    m := self merger.
    self smallPartners: m.
    (self expect: (sim submit: #mergerSeats args: #(550))) to equal: #ok.
    (self expect: (sim submit: #mergerTax args: #(1800))) to equal: #ok.
    city info newWeek: 20.
    (self expect: (sim submit: #mergerCompetence args: #(#economy))) to equal: #ok.
    (self expect: m competences) to equal: #(#economy #waste #water).
    general := city budget spendingOf: #general. inter := city budget spendingOf: #intercommunal.
    ((self expect: (sim submit: #mergerSign args: #()))) to equal: #ok.
    (self expect: m state) to equal: #signed.
    (self expect: (city hasFlag: #grouped)) to beTrue.
    (self expect: (city budget rateOf: #business)) to equal: 1800.
    (self expect: (city budget spendingOf: #general)) to beLessThan: general.
    (self expect: (city budget spendingOf: #intercommunal)) to beGreaterThan: inter.
    ((self expect: (sim submit: #mergerSeats args: #(600)))) to equal: #refused
  ]
  testAGreedyDealIsRefused [
    | m |
    m := self merger.
    self smallPartners: m.
    (self expect: (sim submit: #mergerSeats args: #(900))) to equal: #ok.
    ((self expect: (sim submit: #mergerSign args: #()))) to equal: #rejected.
    (self expect: m isOpen) to beTrue.
    (self expect: (city chronicle anySatisfy: [:x | x key == #'city.note.mergerRefused'])) to beTrue
  ]
  testATooSmallGroupingIsRejected [
    | m |
    m := self merger.
    (self expect: (sim submit: #mergerPartner args: {m neighbours last id})) to equal: #ok.
    ((self expect: (sim submit: #mergerSign args: #()))) to equal: #rejected.
    (self expect: (city chronicle anySatisfy: [:x | x key == #'city.note.mergerTooSmall'])) to beTrue
  ]
  testTheStateImposesAfterEighteenMonths [
    <timeout: 300000>
    | m |
    self merger.
    CityForecast advance: city months: 19.
    m := city nation merger.
    (self expect: m state) to equal: #imposed.
    (self expect: m partnerTowns first isBig) to beTrue.
    (self expect: m seatsPm) to beLessThan: 500.
    (self expect: m competences size) to equal: 5
  ]
  testBadMergerDecisionsAreRefused: anArray [
    <data: #badMergerDecisions>
    self merger.
    ((self expect: (sim submit: anArray first args: (anArray copyFrom: 2 to: anArray size)))) to equal: #refused
  ]
  testNoNegotiationWithoutTheLaw [
    ((self expect: (sim submit: #mergerSign args: #()))) to equal: #refused.
    ((self expect: (sim submit: #mergerSeats args: #(500)))) to equal: #refused
  ]

  "twelve years of the country: the cycle turns, bills come, the rules move"
  testTwelveYearsOfTheCountry [
    <timeout: 900000>
    | phases c |
    c := City fromData: city asData.
    phases := Set new.
    144 timesRepeat: [CityForecast advance: c months: 1. phases add: c nation phase].
    (self expect: phases size) to beAtLeast: 2.
    (self expect: c nation laws notEmpty) to beTrue.
    (self expect: c nation election) to beGreaterThan: 144 * 52 // 12
  ]
]
