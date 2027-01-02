"City Hall (epic #734), step 7: the town in its country.
 - CityNation, a coarse automaton on its own random stream (#nation), stepped every month: the
   government and its party, national opinion, an economic cycle (expansion, overheating, recession,
   recovery) with growth, inflation and unemployment, a central bank whose policy rate sets the rate
   of new loans and of variable loans, an energy price, national elections every five years.
 - Laws (CityLaw) follow a calendar: announced, debate (the window for lobbying), vote, decrees,
   in force. Fifteen laws change the versioned CountryModel: grants, a mandatory service, an
   abolished tax compensated by a share of VAT, the staff statute, a spending cap, a debt rule, a
   forced intercommunal grouping...
 - The forced grouping is a negotiation (CityMerger): partners among the neighbours, seats,
   competences and a harmonised tax; after 18 months without an agreement the State imposes one.
 - Inflation raises salaries, contracts and energy every January; tax bases follow at half pace.
 - The mayor's levers: lobbying on a law, the mayors' association, a minister from the town.
 Every game lives in a moving country, the village tutorial included: the effects scale with the
 town (a village feels half the national wave, transfers follow the population, a rural-schools
 law helps only small communes, the village loan is variable)."

"a national law: its stage in the calendar and the week of the next stage"
CityObject subclass: CityLaw [
  | key stage next lobbying amended |
  CityLaw class >> key: k week: w [ ^self new setKey: k week: w ]
  CityLaw class >> stages [ ^#(#announced #debate #voted #decrees #inForce #rejected) ]
  "weeks spent in announced, debate, voted and decrees"
  CityLaw class >> stageWeeks [ ^#(8 12 4 12) ]
  "{key. weight (0: only by a scenario). effects on the country}"
  CityLaw class >> catalog [
    ^#(
      #(#decentralisation 20 #(#(#transfer 30 1500000) #(#competence #roads)))
      #(#forcedMerger 0 #(#(#mergerMin 40000)))
      #(#earlyChildhood 15 #(#(#mandatory #earlyChildhood 40000 60)))
      #(#businessTaxAbolished 15 #(#(#abolish #business)))
      #(#staffStatute 10 #(#(#statute #contract)))
      #(#officeLimits 10 #(#(#flag #officeLimits)))
      #(#spendingCap 15 #(#(#spendingCap 12)))
      #(#grantCut 20 #(#(#grantPct -5)))
      #(#socialQuota 10 #(#(#socialPct 25)))
      #(#municipalPolice 10 #(#(#mandatory #police 15000 30)))
      #(#buildingRenovation 10 #(#(#mandatory #renovation 20000 50)))
      #(#ruralRevival 10 #(#(#ruralGrant 30)))
      #(#participatoryBudget 10 #(#(#flag #participatory)))
      #(#debtRule 10 #(#(#debtLimit 150)))
      #(#schoolRhythm 10 #(#(#mandatory #schoolActivities 10000 40)))
      #(#ruralSchools 15 #(#(#schoolAid 300) #(#flag #ruralSchoolPact))))
  ]
  CityLaw class >> keys [ ^self catalog collect: [:a | a first] ]
  CityLaw class >> effectsOf: aKey [ ^((self catalog detect: [:a | a first == aKey] ifNone: [^#()]) at: 3) ]
  CityLaw class >> effectKinds [
    ^#(#(#transfer #int #int) #(#competence #sym) #(#mergerMin #int) #(#mandatory #sym #int #int) #(#abolish #sym)
       #(#statute #sym) #(#flag #sym) #(#schoolAid #int) #(#spendingCap #int) #(#grantPct #int) #(#socialPct #int) #(#ruralGrant #int) #(#debtLimit #int))
  ]
  CityLaw class >> checkCatalog [
    ^self catalog allSatisfy: [:a | (a at: 3) allSatisfy: [:e | CityEffects check: e against: self effectKinds]]
  ]
  setKey: k week: w [ key := k. stage := #announced. next := w + (self class stageWeeks at: 1). lobbying := 0. amended := false ]
  dataLoaded [ self check: (key isSymbol and: [(self class stages includes: stage) and: [next isInteger and: [lobbying isInteger]]]) ]
  key [ ^key ]
  stage [ ^stage ]
  stage: aSymbol [ stage := aSymbol ]
  next [ ^next ]
  next: w [ next := w ]
  lobbying [ ^lobbying ]
  addLobbying: n [ lobbying := lobbying + n ]
  amended [ ^amended == true ]
  amended: aBoolean [ amended := aBoolean ]
  isPending [ ^#(#announced #debate #voted #decrees) includes: stage ]
  canBeLobbied [ ^stage == #announced or: [stage == #debate] ]
]

"a neighbouring town in an intercommunal negotiation"
CityObject subclass: CityNeighbour [
  | id name population taxBp relation big |
  CityNeighbour class >> id: n literal: a [ ^self new setId: n literal: a ]
  setId: n literal: a [ id := n. name := a at: 1. population := a at: 2. taxBp := a at: 3. relation := a at: 4. big := a at: 5 ]
  dataLoaded [ self check: ((name isString and: [name size <= 60]) and: [(population isInteger and: [population between: 0 and: 10000000]) and: [relation isInteger]]) ]
  id [ ^id ]
  name [ ^name ]
  population [ ^population ]
  taxBp [ ^taxBp ]
  relation [ ^relation ]
  relation: n [ relation := (n max: -100) min: 100 ]
  "a big neighbour wants the presidency of the grouping"
  isBig [ ^big == true ]
]

"the negotiation of a forced grouping"
CityObject subclass: CityMerger [
  | neighbours partners seatsPm competences taxBp deadline state minimum |
  CityMerger class >> competenceKeys [ ^#(#economy #waste #water #transport #culture) ]
  setUp: anArray taxBp: bp deadline: w minimum: n first: anId [
    neighbours := OrderedCollection new.
    anArray doWithIndex: [:a :i | neighbours add: (CityNeighbour id: anId + i - 1 literal: a)].
    partners := OrderedCollection new. seatsPm := 1000. competences := #(#waste #water). taxBp := bp.
    deadline := w. state := #open. minimum := n
  ]
  dataLoaded [
    self check: ((neighbours isKindOf: OrderedCollection) and: [(partners isKindOf: OrderedCollection) and: [competences isArray]]).
    self check: ((seatsPm isInteger and: [seatsPm between: 0 and: 1000]) and: [#(#open #signed #imposed) includes: state])
  ]
  neighbours [ ^neighbours ]
  neighbour: anId [ ^neighbours detect: [:n | n id = anId] ifNone: [nil] ]
  partners [ ^partners ]
  partnerTowns [ ^partners collect: [:i | self neighbour: i] ]
  seatsPm [ ^seatsPm ]
  seatsPm: n [ seatsPm := n ]
  competences [ ^competences ]
  competences: anArray [ competences := anArray ]
  taxBp [ ^taxBp ]
  taxBp: n [ taxBp := n ]
  deadline [ ^deadline ]
  state [ ^state ]
  state: aSymbol [ state := aSymbol ]
  minimum [ ^minimum ]
  isOpen [ ^state == #open ]
  toggle: anId [ (partners includes: anId) ifTrue: [partners remove: anId] ifFalse: [partners add: anId] ]
  populationWith: cityPopulation [ ^self partnerTowns inject: cityPopulation into: [:s :n | s + n population] ]
  "what a partner thinks of the deal (0 and more: it signs)"
  acceptanceOf: aNeighbour city: cityPopulation [
    | total others fair offered s |
    total := self populationWith: cityPopulation.
    others := total - cityPopulation max: 1.
    fair := aNeighbour population * 1000 // total.
    offered := (1000 - seatsPm) * aNeighbour population // others.
    s := aNeighbour relation + (offered - fair // 10) - ((taxBp - aNeighbour taxBp) abs // 50).
    (competences includes: #economy) ifFalse: [s := s - 5].
    (aNeighbour isBig and: [seatsPm >= 500]) ifTrue: [s := s - 40].
    ^s
  ]
]

"the nation"
CityObject subclass: CityNation [
  | government mayorParty opinion phase phaseLeft growth inflation unemployment policyRate energy election laws
    association minister merger neighbours regime conflict |
  CityNation class >> parties [ ^#(#left #centre #right) ]
  CityNation class >> phases [ ^#(#expansion #overheating #recession #recovery) ]
  setUp: r party: aParty [
    government := self class parties at: (r between: 1 and: 3).
    mayorParty := aParty.
    opinion := 10.
    phase := #expansion. phaseLeft := r between: 12 and: 36.
    growth := 15. inflation := 200. unemployment := 8. policyRate := 100. energy := 100.
    election := r between: 52 and: 260.
    laws := OrderedCollection new.
    association := false. minister := false.
    "step 13 (99-cityhalltownwar.st)"
    regime := CityRegime new setUp.
    conflict := CityConflict new setUp
  ]
  regime [ ^regime ]
  conflict [ ^conflict ]
  dataLoaded [
    self check: ((self class parties includes: government) and: [(self class phases includes: phase) and: [laws isKindOf: OrderedCollection]]).
    self check: ((policyRate isInteger and: [policyRate between: 0 and: 3000]) and: [(inflation isInteger and: [inflation abs <= 5000]) and: [election isInteger]]).
    self check: (merger isNil or: [merger isKindOf: CityMerger]).
    self check: ((regime isNil or: [regime isKindOf: CityRegime]) and: [conflict isNil or: [conflict isKindOf: CityConflict]])
  ]
  government [ ^government ]
  government: aParty [ government := aParty ]
  mayorParty [ ^mayorParty ]
  isAligned [ ^government == mayorParty ]
  opinion [ ^opinion ]
  opinion: n [ opinion := (n max: -100) min: 100 ]
  phase [ ^phase ]
  phaseLeft [ ^phaseLeft ]
  phaseLeft: n [ phaseLeft := n ]
  "the next phase of the cycle, for a number of months"
  nextPhase: r [
    | i |
    i := self class phases indexOf: phase.
    phase := self class phases at: i \\ 4 + 1.
    phaseLeft := r between: (#(24 6 9 12) at: (self class phases indexOf: phase)) and: (#(48 12 18 24) at: (self class phases indexOf: phase))
  ]
  "growth in per mille a year, inflation in basis points a year, unemployment in percent"
  growth [ ^growth ]
  growth: n [ growth := (n max: -60) min: 60 ]
  growthTarget [ ^#(20 30 -10 10) at: (self class phases indexOf: phase) ]
  inflation [ ^inflation ]
  inflation: n [ inflation := (n max: -200) min: 2000 ]
  inflationTarget [ ^#(200 450 100 150) at: (self class phases indexOf: phase) ]
  unemployment [ ^unemployment ]
  unemployment: n [ unemployment := (n max: 3) min: 25 ]
  policyRate [ ^policyRate ]
  policyRate: n [ policyRate := (n max: 0) min: 3000 ]
  energy [ ^energy ]
  energy: n [ energy := (n max: 50) min: 300 ]
  election [ ^election ]
  election: w [ election := w ]
  laws [ ^laws ]
  law: aKey [ ^laws detect: [:l | l key == aKey] ifNone: [nil] ]
  pendingLaws [ ^laws select: [:l | l isPending] ]
  association [ ^association == true ]
  association: aBoolean [ association := aBoolean ]
  minister [ ^minister == true ]
  minister: aBoolean [ minister := aBoolean ]
  merger [ ^merger ]
  merger: aMerger [ merger := aMerger ]
  "the neighbouring towns: {name. inhabitants. business tax. relation. wants the presidency}"
  neighbours [ ^neighbours ifNil: [#()] ]
  neighbours: anArray [ neighbours := anArray ]
]

City extend [
  nation [ ^nation ]
  hasNation [ ^nation notNil ]
  "a scenario puts the town in a moving country"
  startNationParty: aParty neighbours: anArray [
    nation := CityNation new setUp: (self random: #nation) party: aParty.
    nation neighbours: anArray.
    country loanRateBp: nation policyRate + 250
  ]
  "--- the month of the nation"
  nationMonth: aSim [
    | r n |
    r := self random: #nation.
    n := nation.
    n phaseLeft: n phaseLeft - 1.
    n phaseLeft <= 0 ifTrue: [
      n nextPhase: r.
      self note: #'city.note.cycle' args: {#phase. CityText at: ('city.phase.' , n phase) asSymbol}].
    n growth: n growth + (n growthTarget - n growth quo: 4) + (r between: -2 and: 2).
    n inflation: n inflation + (n inflationTarget - n inflation quo: 4) + (r between: -10 and: 10).
    n unemployment: n unemployment + (n growth < 5 ifTrue: [r between: 0 and: 1] ifFalse: [(r between: 0 and: 3) = 0 ifTrue: [-1] ifFalse: [0]]).
    n energy: n energy + (r between: -3 and: 3).
    n opinion: n opinion + (n growth - 10 // 10) + (r between: -2 and: 2).
    self centralBank.
    self lawsMonth: r sim: aSim.
    week >= n election ifTrue: [self nationalElection: r].
    (n isAligned and: [n minister not and: [(r between: 1 and: 120) = 1]]) ifTrue: [
      n minister: true.
      self note: #'city.note.minister'].
    self mergerMonth: aSim.
    self isYearStart ifTrue: [self inflationYear].
    (n regime notNil and: [status == #running]) ifTrue: [self darkMonth]
  ]
  "the central bank steers toward 2 % inflation, 25 basis points a month at most"
  centralBank [
    | target step |
    target := City clamp: 100 + ((nation inflation - 200) * 2) low: 0 high: 800.
    step := City clamp: target - nation policyRate low: -25 high: 25.
    step = 0 ifTrue: [^self].
    self setPolicyRate: nation policyRate + step
  ]
  setPolicyRate: bp [
    nation policyRate: bp.
    country loanRateBp: nation policyRate + 250.
    loans do: [:l | l kind == #variable ifTrue: [l rateBp: country loanRateBp + l margin]]
  ]
  "a shock: the central bank moves to bp at once, with the inflation that justifies it"
  raisePolicyRateTo: bp [
    nation inflation: bp - 100 // 2 + 200.
    self setPolicyRate: bp.
    self note: #'city.note.rateShock' args: {#rate. bp}
  ]
  "every January: salaries, contracts and energy follow inflation; tax bases at half pace"
  inflationYear [
    | i |
    i := nation inflation.
    posts do: [:p | p salary: p salary * (10000 + i) // 10000].
    economy isNil ifFalse: [economy salary: economy salary * (10000 + i) // 10000].
    #(#general #maintenance) do: [:k |
      budget spending: k put: (budget spendingOf: k) * (10000 + i + ((k == #general) ifTrue: [(nation energy - 100) * 10] ifFalse: [0])) // 10000].
    City taxes do: [:t | budget base: t perInhabitant: (budget basePerInhabitant: t) * (20000 + i) // 20000].
    budget recurring do: [:x | (x at: 2) == #vatShare ifTrue: [x at: 3 put: (x at: 3) * (1000 + nation growth) // 1000]].
    self checkSpendingCap
  ]
  "the spending cap: above it, a fine of half the excess"
  checkSpendingCap [
    | cap accs a b fine |
    cap := country rule: #spendingCap.
    cap isNil ifTrue: [^self].
    accs := budget accounts.
    accs size < 2 ifTrue: [^self].
    a := accs at: accs size - 1. b := accs last.
    fine := b expenses - (a expenses * (1000 + cap) // 1000) // 2.
    fine > 0 ifTrue: [
      budget recurring add: {#expense. #capFine. fine. self year}.
      self note: #'city.note.capFine' args: {#amount. fine}]
  ]
  "--- national elections every five years: an unpopular government falls"
  nationalElection: r [
    | old |
    old := nation government.
    (nation opinion < 0 and: [(r between: 1 and: 100) <= (50 - nation opinion)]) ifTrue: [
      nation government: ((CityNation parties reject: [:p | p == old]) at: (r between: 1 and: 2))].
    nation government == old ifFalse: [nation minister: false].
    nation opinion: 15.
    nation election: week + 260.
    self note: #'city.note.nationalElection' args: {#party. CityText at: ('city.party.' , nation government) asSymbol}
  ]
  "what the national mood does to the mayor's list: an aligned mayor pays for an unpopular government"
  nationalWave [
    nation isNil ifTrue: [^0].
    nation opinion >= 0 ifTrue: [^0].
    "a village feels the national mood half as much"
    ^(nation isAligned ifTrue: [nation opinion // 5] ifFalse: [2]) // (self population < 3500 ifTrue: [2] ifFalse: [1])
  ]
  "--- laws"
  lawsMonth: r sim: aSim [
    | cands |
    nation laws do: [:l | (l isPending and: [week >= l next]) ifTrue: [self advanceLaw: l random: r]].
    (nation pendingLaws size < 2 and: [(r between: 1 and: 12) = 1]) ifTrue: [
      cands := CityLaw catalog select: [:a | (a at: 2) > 0 and: [(nation law: a first) isNil]].
      cands isEmpty ifFalse: [self proposeLaw: (cands at: (r pickIndex: (cands collect: [:a | a at: 2]))) first]]
  ]
  proposeLaw: aKey [
    | l |
    (nation law: aKey) isNil ifFalse: [^nil].
    l := CityLaw key: aKey week: week.
    nation laws add: l.
    self note: #'city.note.lawAnnounced' args: {#law. CityText at: ('city.law.' , aKey) asSymbol}.
    ^l
  ]
  advanceLaw: l random: r [
    | pass |
    l stage == #announced ifTrue: [l stage: #debate. ^l next: week + (CityLaw stageWeeks at: 2)].
    l stage == #debate ifTrue: [
      pass := (r between: 1 and: 100) <= (City clamp: 75 + (nation opinion // 4) - (l lobbying * 4) low: 20 high: 95).
      pass ifFalse: [l stage: #rejected. ^self note: #'city.note.lawRejected' args: {#law. CityText at: ('city.law.' , l key) asSymbol}].
      "lobbying that did not stop the law buys an amendment: six more months and a better compensation"
      l amended: l lobbying >= 3.
      l stage: #voted.
      self note: #'city.note.lawVoted' args: {#law. CityText at: ('city.law.' , l key) asSymbol}.
      ^l next: week + (CityLaw stageWeeks at: 3)].
    l stage == #voted ifTrue: [l stage: #decrees. ^l next: week + (CityLaw stageWeeks at: 4) + (l amended ifTrue: [26] ifFalse: [0])].
    l stage == #decrees ifTrue: [self enact: l]
  ]
  "a law in force: its effects on the country and the town; the country's rules get a new version"
  enact: aLaw [
    aLaw stage: #inForce.
    country rule: #version put: country version + 1.
    (CityLaw effectsOf: aLaw key) do: [:e | self applyLawEffect: e law: aLaw].
    self note: #'city.note.lawInForce' args: {#law. CityText at: ('city.law.' , aLaw key) asSymbol}
  ]
  "the same, at once (a scenario, a test)"
  enactLaw: aKey [ | l | l := (nation law: aKey) ifNil: [self proposeLaw: aKey]. self enact: l. ^l ]
  applyLawEffect: e law: aLaw [
    | k bonus |
    k := e first.
    bonus := aLaw amended ifTrue: [20] ifFalse: [0].
    k == #transfer ifTrue: [| agents |
      "agents and compensation in proportion to a town of 30 000"
      agents := (e at: 2) * self population // 30000.
      economy isNil
        ifTrue: [budget recurring add: {#expense. #transferredStaff. agents * 35000. 2099}]
        ifFalse: [economy agents: economy agents + agents].
      budget recurring add: {#revenue. #transferCompensation. (e at: 3) * self population // 30000 * (100 + bonus) // 100. 2099}.
      self service: #roads put: (self service: #roads) - 10].
    k == #schoolAid ifTrue: [
      self population < 3500 ifTrue: [budget recurring add: {#revenue. #ruralSchoolAid. self pupils * (e at: 2). 2099}]].
    k == #competence ifTrue: [country rule: #competences put: ((country rule: #competences) ifNil: [#()]) , {e at: 2}].
    k == #mergerMin ifTrue: [country rule: #mergerMin put: (e at: 2). self openMerger: (e at: 2)].
    k == #mandatory ifTrue: [| cost |
      cost := self population * (e at: 3) // 1000.
      budget recurring add: {#expense. e at: 2. cost. 2099}.
      budget recurring add: {#revenue. ((e at: 2) , 'Aid') asSymbol. cost * ((e at: 4) + bonus min: 100) // 100. 2099}].
    k == #abolish ifTrue: [
      budget recurring add: {#revenue. #vatShare. self taxRevenue: (e at: 2). 2099}.
      country rule: #abolished put: ((country rule: #abolished) ifNil: [#()]) , {e at: 2}].
    k == #statute ifTrue: [country rule: #statute put: (e at: 2). union mood: union mood - 20].
    k == #flag ifTrue: [self flag: (e at: 2)].
    k == #spendingCap ifTrue: [country rule: #spendingCap put: (e at: 2)].
    k == #grantPct ifTrue: [country rule: #grantPct put: ((country rule: #grantPct) ifNil: [0]) + (e at: 2)].
    k == #socialPct ifTrue: [country socialHousingPct: (e at: 2)].
    k == #ruralGrant ifTrue: [country rule: #ruralGrant put: (e at: 2)].
    k == #debtLimit ifTrue: [country rule: #debtLimit put: (e at: 2)]
  ]
  isAbolished: aTax [ ^((country rule: #abolished) ifNil: [#()]) includes: aTax ]
  "--- the mayor's levers"
  lobby: aKey [
    | l |
    nation isNil ifTrue: [^#refused].
    l := nation law: aKey.
    (l isNil or: [l canBeLobbied not]) ifTrue: [^#refused].
    l addLobbying: (nation association ifTrue: [2] ifFalse: [1]) * (nation minister ifTrue: [3] ifFalse: [1]).
    self note: #'city.note.lobbied' args: {#law. CityText at: ('city.law.' , aKey) asSymbol}.
    ^#ok
  ]
  association: aChoice [
    nation isNil ifTrue: [^#refused].
    aChoice == #join ifTrue: [
      nation association ifTrue: [^#refused].
      nation association: true.
      budget recurring add: {#expense. #association. self population // 10. 2099}.
      ^#ok].
    aChoice == #leave ifTrue: [
      nation association ifFalse: [^#refused].
      nation association: false.
      budget recurring: (budget recurring reject: [:x | (x at: 2) == #association]).
      ^#ok].
    ^#refused
  ]
  "--- the forced grouping"
  openMerger: minimum [
    | m |
    self population >= minimum ifTrue: [^self].
    nation merger isNil ifFalse: [^self].
    m := CityMerger new setUp: nation neighbours taxBp: (budget rateOf: #business) deadline: week + 78
      minimum: minimum first: nextId.
    nextId := nextId + m neighbours size.
    nation merger: m.
    self openDossier: (CityEventCatalog all at: #mergerLaw) sim: nil
  ]
  mergerPartner: anId [
    | m |
    m := nation ifNotNil: [:n | n merger].
    (m isNil or: [m isOpen not or: [(m neighbour: anId) isNil]]) ifTrue: [^#refused].
    m toggle: anId.
    ^#ok
  ]
  mergerSeats: pm [
    | m |
    m := nation ifNotNil: [:n | n merger].
    (m isNil or: [m isOpen not or: [(pm between: 200 and: 900) not]]) ifTrue: [^#refused].
    m seatsPm: pm.
    ^#ok
  ]
  mergerCompetence: aKey [
    | m |
    m := nation ifNotNil: [:n | n merger].
    (m isNil or: [m isOpen not or: [(CityMerger competenceKeys includes: aKey) not]]) ifTrue: [^#refused].
    m competences: ((m competences includes: aKey)
      ifTrue: [(m competences reject: [:c | c == aKey]) asArray]
      ifFalse: [(CityMerger competenceKeys select: [:c | c == aKey or: [m competences includes: c]]) asArray]).
    ^#ok
  ]
  mergerTax: bp [
    | m |
    m := nation ifNotNil: [:n | n merger].
    (m isNil or: [m isOpen not or: [(bp between: 0 and: (country maxRate: #business)) not]]) ifTrue: [^#refused].
    m taxBp: bp.
    ^#ok
  ]
  "the mayor proposes the deal: enough people, and every partner agrees"
  mergerSign [
    | m refusing |
    m := nation ifNotNil: [:n | n merger].
    (m isNil or: [m isOpen not or: [m partners isEmpty]]) ifTrue: [^#refused].
    (m populationWith: self population) < m minimum ifTrue: [self note: #'city.note.mergerTooSmall' args: {#count. m minimum}. ^#rejected].
    refusing := m partnerTowns detect: [:n | (m acceptanceOf: n city: self population) < 0] ifNone: [nil].
    refusing isNil ifFalse: [
      refusing relation: refusing relation - 5.
      self note: #'city.note.mergerRefused' args: {#town. refusing name}.
      ^#rejected].
    m state: #signed.
    self formGrouping: m.
    ^#ok
  ]
  "after 18 months, the State imposes a grouping with the big neighbour, seats by population"
  mergerMonth: aSim [
    | m big |
    m := nation merger.
    (m isNil or: [m isOpen not or: [week < m deadline]]) ifTrue: [^self].
    big := m neighbours detect: [:n | n isBig] ifNone: [m neighbours first].
    [m partners isEmpty] whileFalse: [m partners removeFirst].
    m partners add: big id.
    m seatsPm: self population * 1000 // (m populationWith: self population).
    m competences: CityMerger competenceKeys.
    m taxBp: big taxBp.
    m state: #imposed.
    self note: #'city.note.mergerImposed' args: {#town. big name}.
    self formGrouping: m
  ]
  "the grouping takes its competences: part of the general spending goes to the intercommunal line;
   the harmonised business tax applies; a town that does not hold the majority of the seats loses its grip"
  formGrouping: m [
    | moved |
    moved := (budget spendingOf: #general) * (m competences size * 6) // 100.
    budget spending: #general put: (budget spendingOf: #general) - moved.
    budget spending: #intercommunal put: (budget spendingOf: #intercommunal) + (moved * 102 // 100).
    budget rate: #business put: m taxBp.
    self flag: #grouped.
    m seatsPm < 500 ifTrue: [
      self opinion: #living by: -5 for: #all.
      self opinion: #integrity by: -3 for: #all.
      self relation: #council by: -10].
    self note: #'city.note.grouped' args: {#seats. m seatsPm // 10. #count. m competences size}
  ]
]

City extend [
  "player-facing texts of the step: {key. English. French}"
  City class >> nationTexts [
  ^#(
    #(#'city.law.decentralisation' 'Decentralisation act' 'Loi de décentralisation')
    #(#'city.law.forcedMerger' 'Forced intercommunal grouping' 'Regroupement intercommunal obligatoire')
    #(#'city.law.earlyChildhood' 'Early childhood care for all' 'Accueil de la petite enfance pour tous')
    #(#'city.law.businessTaxAbolished' 'Business tax abolished (a share of VAT instead)' 'Suppression de l''impôt économique (compensé par la TVA)')
    #(#'city.law.staffStatute' 'Reform of the staff statute' 'Réforme du statut des agents')
    #(#'city.law.officeLimits' 'Limits on holding several offices' 'Loi sur le cumul des mandats')
    #(#'city.law.spendingCap' 'Cap on local spending (+1.2 % a year)' 'Plafonnement des dépenses locales (+1,2 % par an)')
    #(#'city.law.grantCut' 'Cut in State grants (-5 %)' 'Baisse des dotations de l''État (-5 %)')
    #(#'city.law.socialQuota' 'Social housing quota raised to 25 %' 'Quota de logements sociaux porté à 25 %')
    #(#'city.law.municipalPolice' 'Mandatory municipal police' 'Police municipale obligatoire')
    #(#'city.law.buildingRenovation' 'Renovation of public buildings' 'Rénovation énergétique des bâtiments publics')
    #(#'city.law.ruralRevival' 'Rural revival (grants +30 % below 3,500)' 'Revitalisation rurale (dotations +30 % sous 3 500 hab.)')
    #(#'city.law.participatoryBudget' 'Participatory budget' 'Budget participatif obligatoire')
    #(#'city.law.debtRule' 'Debt rule (15 years at most)' 'Règle d''endettement (15 ans au plus)')
    #(#'city.law.schoolRhythm' 'School week reform' 'Réforme des rythmes scolaires')
    #(#'city.law.ruralSchools' 'Rural schools pact (300 € a pupil below 3,500)' 'Pacte pour les écoles rurales (300 € par élève sous 3 500 hab.)')
    #(#'city.phase.expansion' 'expansion' 'expansion')
    #(#'city.phase.overheating' 'overheating' 'surchauffe')
    #(#'city.phase.recession' 'recession' 'récession')
    #(#'city.phase.recovery' 'recovery' 'reprise')
    #(#'city.party.left' 'the left' 'la gauche')
    #(#'city.party.centre' 'the centre' 'le centre')
    #(#'city.party.right' 'the right' 'la droite')
    #(#'city.lawStage.announced' 'announced' 'annoncée')
    #(#'city.lawStage.debate' 'in debate' 'en débat')
    #(#'city.lawStage.voted' 'voted' 'votée')
    #(#'city.lawStage.decrees' 'awaiting its decrees' 'en attente des décrets')
    #(#'city.lawStage.inForce' 'in force' 'en vigueur')
    #(#'city.lawStage.rejected' 'rejected' 'rejetée')
    #(#'city.mergerState.open' 'under negotiation' 'en négociation')
    #(#'city.mergerState.signed' 'signed' 'signé')
    #(#'city.mergerState.imposed' 'imposed by the State' 'imposé par l''État')
    #(#'city.competence.economy' 'economic development' 'développement économique')
    #(#'city.competence.waste' 'waste' 'déchets')
    #(#'city.competence.water' 'water' 'eau')
    #(#'city.competence.transport' 'transport' 'transports')
    #(#'city.competence.culture' 'culture' 'culture')
    #(#'city.note.cycle' 'The national economy enters a phase of {phase}.' 'L''économie nationale entre en {phase}.')
    #(#'city.note.minister' 'A former deputy of the town becomes minister.' 'Un ancien adjoint de la ville devient ministre.')
    #(#'city.note.rateShock' 'The central bank raises its rate to {rate} bp.' 'La banque centrale porte son taux à {rate} pb.')
    #(#'city.note.capFine' 'Spending above the national cap: a fine of {amount} €.' 'Dépenses au-delà du plafond national : une amende de {amount} €.')
    #(#'city.note.nationalElection' 'National elections: {party} governs.' 'Élections nationales : {party} gouverne.')
    #(#'city.note.lawAnnounced' 'The government announces a bill: {law}.' 'Le gouvernement annonce un projet de loi : {law}.')
    #(#'city.note.lawRejected' 'Parliament rejects the bill: {law}.' 'Le parlement rejette le projet : {law}.')
    #(#'city.note.lawVoted' 'Parliament votes the law: {law}.' 'Le parlement vote la loi : {law}.')
    #(#'city.note.lawInForce' 'The law comes into force: {law}.' 'La loi entre en vigueur : {law}.')
    #(#'city.note.lobbied' 'You lobby on the bill: {law}.' 'Vous faites pression sur le projet : {law}.')
    #(#'city.note.debtLimit' 'The national debt rule forbids a new loan.' 'La règle nationale d''endettement interdit un nouvel emprunt.')
    #(#'city.note.mergerTooSmall' 'The grouping does not reach {count} inhabitants.' 'Le regroupement n''atteint pas {count} habitants.')
    #(#'city.note.mergerRefused' '{town} refuses the agreement.' '{town} refuse l''accord.')
    #(#'city.note.mergerImposed' 'The prefect imposes a grouping with {town}.' 'Le préfet impose un regroupement avec {town}.')
    #(#'city.note.grouped' 'The grouping is formed: {seats} % of the seats, {count} competences transferred.' 'Le regroupement est formé : {seats} % des sièges, {count} compétences transférées.')
    #(#'city.screen.nation' 'Country and world' 'Pays et monde')
    #(#'city.ui.government' 'Government: {party} ({aligned}), national opinion {opinion}' 'Gouvernement : {party} ({aligned}), opinion nationale {opinion}')
    #(#'city.ui.aligned' 'your party' 'votre parti')
    #(#'city.ui.notAligned' 'opposition' 'opposition')
    #(#'city.ui.nationalElection' 'Next national elections: {year}' 'Prochaines élections nationales : {year}')
    #(#'city.ui.minister' 'A minister comes from the town.' 'Un ministre est issu de la ville.')
    #(#'city.ui.cycle' 'Economy: {phase}, growth {growth}, inflation {inflation}, unemployment {unemployment} %' 'Économie : {phase}, croissance {growth}, inflation {inflation}, chômage {unemployment} %')
    #(#'city.ui.nationRates' 'Policy rate {policy}, new loans {loans}, energy {energy}' 'Taux directeur {policy}, emprunts neufs {loans}, énergie {energy}')
    #(#'city.ui.countryVersion' 'Rules of the country: version {version}' 'Règles du pays : version {version}')
    #(#'city.ui.association' 'Mayors'' association: {state}' 'Association des maires : {state}')
    #(#'city.ui.member' 'member' 'membre')
    #(#'city.ui.notMember' 'not a member' 'non membre')
    #(#'city.ui.laws' 'Laws' 'Lois')
    #(#'city.ui.noLaw' 'no bill' 'aucun projet')
    #(#'city.ui.law' '{law}: {stage} (lobbying {lobbying})' '{law} : {stage} (pression {lobbying})')
    #(#'city.ui.merger' 'Grouping of at least {minimum} inhabitants: {state}, deadline week {deadline} of {year}' 'Regroupement d''au moins {minimum} habitants : {state}, échéance semaine {deadline} de {year}')
    #(#'city.ui.mergerDeal' '{population} inhabitants, your seats {seats} %, business tax {tax}' '{population} habitants, vos sièges {seats} %, impôt économique {tax}')
    #(#'city.ui.mergerCompetences' 'Competences: {list}' 'Compétences : {list}')
    #(#'city.ui.partnerIn' '[x] {name} ({population} inh.), agreement {acceptance}' '[x] {name} ({population} hab.), accord {acceptance}')
    #(#'city.ui.partnerOut' '[ ] {name} ({population} inh.), agreement {acceptance}' '[ ] {name} ({population} hab.), accord {acceptance}')
    #(#'city.ui.askLaw' 'Bill:' 'Projet de loi :')
    #(#'city.ui.askPartner' 'Partner:' 'Partenaire :')
    #(#'city.ui.askSeats' 'Your seats (per mille, 200 to 900):' 'Vos sièges (pour mille, 200 à 900) :')
    #(#'city.ui.askMergerTax' 'Harmonised business tax (basis points):' 'Impôt économique harmonisé (points de base) :')
    #(#'city.ui.askCompetence' 'Competence:' 'Compétence :')
    #(#'city.topic.earlyChildhood' 'early childhood' 'la petite enfance'))
  ]
]

"the events of the nation"
CityEventCatalog extend [
  CityEventCatalog class >> nationData [
    ^#(
      #(#mergerLaw 0 0 12 #taxes #noted #() #(
        #(#noted #())))
    )
  ]
  CityEventCatalog class >> nationTexts [
    ^#(
      #(#mergerLaw 'Le regroupement obligatoire' 'The forced grouping'
        'La loi impose un regroupement d''au moins 40 000 habitants. Dans 18 mois, l''État tranchera à votre place : choisissez vos partenaires, les sièges, les compétences et le taux (écran Pays et monde).'
        'The law requires a grouping of at least 40,000 inhabitants. In 18 months the State will decide for you: choose your partners, seats, competences and tax rate (Country and world screen).'
        #(#noted 'Pris note' 'Noted'))
    )
  ]
]

"requires: Array City CityConflict CityEffects CityEventCatalog CityObject CityRegime CityText
  OrderedCollection"
