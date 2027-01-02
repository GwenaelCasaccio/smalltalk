"City Hall (epic #734), step 6: the mid-size town and the local economy.
 - A third tier, the mid-size town (10 000 inhabitants, back under 9 000): a general manager with three
   deputies and ten directions, a cabinet director, quarterly direction reports, commissioned polls,
   the regional audit chamber every five years, a credit rating that sets the margin of new loans,
   public tenders that add three to nine months to works, concessions (the pool: run directly or
   delegated for twelve years, with a quality the town sees less well than it is).
 - The local economy (CityEconomy), active from the mid-size town on: six sectors whose health moves
   with taxes, roads, cleanliness, safety and leisure and whose jobs feed the business base; housing
   per district with a price index that drives the property base and pushes modest households out
   (or draws wealthier ones in); new homes from the zoning plan, which bring families and fill the
   schools; an aggregated staff whose level sets the load, absenteeism and the upkeep of services.
 - The loops of the plan (section 4.6) are built in: the town centre, the tax spiral, debt and
   rating, densification, organisation, and information (step 3's masked reports).
 - CityForecast runs the economic model alone (no politics, events or information) on a copy of the
   town: the finance director's projection, and the way tests watch the loops over twelve years."

"a sector of the local economy: jobs at a health of 50, and its health (0-100)"
CityObject subclass: CitySector [
  | key base health |
  CitySector class >> key: k base: b [ ^self new setKey: k base: b ]
  setKey: k base: b [ key := k. base := b. health := 50 ]
  key [ ^key ]
  base [ ^base ]
  health [ ^health ]
  health: n [ health := (n max: 0) min: 100 ]
  base: n [ base := (n max: 0) min: 10000000 ]
  dataLoaded [ self check: ((health isInteger and: [health between: 0 and: 100]) and: [base isInteger and: [base between: 0 and: 10000000]]) ]
  jobs [ ^base * health // 50 ]
]

"housing in a district: homes, a price index (100 at the start), vacancy in per mille"
CityObject subclass: CityHousing [
  | district stock price vacancy |
  CityHousing class >> district: d stock: n [ ^self new setDistrict: d stock: n ]
  setDistrict: d stock: n [ district := d. stock := n. price := 100. vacancy := 60 ]
  district [ ^district ]
  stock [ ^stock ]
  stock: n [ stock := n max: 0 ]
  price [ ^price ]
  price: n [ price := (n max: 40) min: 300 ]
  dataLoaded [ self check: ((stock isInteger and: [stock between: 0 and: 100000000]) and: [(price isInteger and: [price between: 40 and: 300]) and: [vacancy isInteger and: [vacancy between: 0 and: 300]]]) ]
  vacancy [ ^vacancy ]
  vacancy: n [ vacancy := (n max: 0) min: 300 ]
]

"a public service with a management mode; a concession's real quality is seen only by controls"
CityObject subclass: CityUtility [
  | key mode quality perceived cost until |
  CityUtility class >> key: k mode: m quality: q cost: c until: w [ ^self new setKey: k mode: m quality: q cost: c until: w ]
  setKey: k mode: m quality: q cost: c until: w [ key := k. mode := m. quality := q. perceived := q. cost := c. until := w ]
  key [ ^key ]
  "#direct or #concession"
  mode [ ^mode ]
  quality [ ^quality ]
  quality: n [ quality := (n max: 0) min: 100 ]
  perceived [ ^perceived ]
  perceived: n [ perceived := (n max: 0) min: 100 ]
  cost [ ^cost ]
  until [ ^until ]
]

"the mid-size town: more attention (a cabinet), notes and direction reports, margin down to 9 000"
CityTier subclass: MidTownTier [
  key [ ^#midTown ]
  attention [ ^14 ]
  infoStyle [ ^#notes ]
  downAt [ ^9000 ]
  previous [ ^#smallTown ]
  upAt [ ^50000 ]
  next [ ^#largeCity ]
  enter: aCity sim: aSim [
    aCity buildTownHall.
    aCity buildDirections.
    aCity hasEconomy ifFalse: [aCity startEconomyFromPopulation].
    aCity openDossier: (aSim catalog at: #midThreshold) sim: aSim
  ]
]

"the economy of a mid-size town and above"
CityObject subclass: CityEconomy [
  | sectors housing agents salary staffing absenteeism rating auditNext utilities refProperty refBusiness schoolSeats
    permits satellites tram councils |
  CityEconomy class >> sectorSpecs [ ^#(#centreRetail #bigRetail #crafts #industry #services #tourism) ]
  setUpFor: aCity agents: n sectors: anArray [
    sectors := (1 to: anArray size) asArray collect: [:i | CitySector key: (self class sectorSpecs at: i) base: (anArray at: i)].
    sectors := sectors asOrderedCollection.
    housing := OrderedCollection new.
    aCity districts do: [:d | housing add: (CityHousing district: d id stock: (aCity populationIn: d id) * 10 // 23)].
    agents := n. salary := 38000. staffing := 100. absenteeism := 50. rating := #A.
    auditNext := aCity week + 130.
    utilities := OrderedCollection new.
    refProperty := aCity budget basePerInhabitant: #property.
    refBusiness := aCity budget basePerInhabitant: #business.
    schoolSeats := aCity pupils * 105 // 100.
    permits := 0
  ]
  dataLoaded [
    self check: ((sectors isKindOf: OrderedCollection) and: [(housing isKindOf: OrderedCollection) and: [utilities isKindOf: OrderedCollection]]).
    self check: ((sectors allSatisfy: [:s | s isKindOf: CitySector]) and: [housing allSatisfy: [:h | h isKindOf: CityHousing]]).
    self check: ((staffing isInteger and: [staffing between: 70 and: 130]) and: [(City ratings includes: rating)
      and: [(agents isInteger and: [agents between: 0 and: 1000000]) and: [salary isInteger and: [salary between: 0 and: 1000000]]]])
  ]
  sectors [ ^sectors ]
  sector: aKey [ ^sectors detect: [:s | s key == aKey] ifNone: [nil] ]
  housing [ ^housing ]
  housingOf: aDistrictId [ ^housing detect: [:h | h district = aDistrictId] ifNone: [nil] ]
  agents [ ^agents ]
  agents: n [ agents := n max: 0 ]
  salary [ ^salary ]
  salary: n [ salary := n ]
  "staff level in percent of what the services need (70-130)"
  staffing [ ^staffing ]
  staffing: n [ staffing := n ]
  absenteeism [ ^absenteeism ]
  absenteeism: n [ absenteeism := (n max: 0) min: 400 ]
  rating [ ^rating ]
  rating: aSymbol [ rating := aSymbol ]
  auditNext [ ^auditNext ]
  auditNext: w [ auditNext := w ]
  utilities [ ^utilities ]
  utility: aKey [ ^utilities detect: [:u | u key == aKey] ifNone: [nil] ]
  refProperty [ ^refProperty ]
  refBusiness [ ^refBusiness ]
  schoolSeats [ ^schoolSeats ]
  addSchoolSeats: n [ schoolSeats := schoolSeats + n ]
  permits [ ^permits ]
  "the large city (99-cityhalltownlarge.st)"
  satellites [ ^satellites ifNil: [satellites := OrderedCollection new] ]
  tram [ ^tram ]
  tram: aProject [ tram := aProject ]
  councils [ ^councils ifNil: [#()] ]
  councils: anArray [ councils := anArray ]
  permits: n [ permits := n ]
  jobs [ ^sectors inject: 0 into: [:s :x | s + x jobs] ]
  homes [ ^housing inject: 0 into: [:s :h | s + h stock] ]
  "the average price index, weighted by homes"
  priceIndex [ | n | n := self homes. ^n = 0 ifTrue: [100] ifFalse: [(housing inject: 0 into: [:s :h | s + (h stock * h price)]) // n] ]
  staffCost [ ^agents * salary * staffing // 100 ]
  "load of the staff in percent: 100 when the level matches the need"
  load [ ^10000 // (staffing max: 1) ]
]

City extend [
  City class >> ratings [ ^#(#AAA #AA #A #BBB #BB #B) ]
  "margin over the national rate of new loans, in basis points, per rating"
  City class >> marginOf: aRating [ ^#(30 60 100 150 200 250) at: (City ratings indexOf: aRating) ]
  economy [ ^economy ]
  tier: aSymbol [ tier := aSymbol ]
  "a town that grows into the tier: staff and jobs in proportion to its size"
  startEconomyFromPopulation [
    | jobs |
    jobs := self actives.
    self startEconomyAgents: self population * 17 // 1000 sectors: (#(17 10 8 21 36 8) collect: [:k | jobs * k // 100])
  ]
  hasEconomy [ ^economy notNil ]
  startEconomyAgents: n sectors: anArray [
    economy := CityEconomy new setUpFor: self agents: n sectors: anArray
  ]
  "--- the month of the economy (after the services have drifted)"
  economyMonth: r [
    | pop actives jobs unemployment |
    pop := self population max: 1.
    self sectorsMonth: r.
    "the town centre's shops are the commerce people see"
    self service: #commerce put: (economy sector: #centreRetail) health.
    jobs := economy jobs + self resourceJobs.
    actives := self actives max: 1.
    unemployment := City clamp: (actives - jobs) * 100 // actives + 3 low: 2 high: 40.
    flags at: #unemployment put: unemployment.
    "the business base follows the jobs"
    budget base: #business perInhabitant: economy refBusiness * jobs // (self referenceJobs max: 1).
    self housingMonth: r.
    budget base: #property perInhabitant: economy refProperty * economy priceIndex // 100.
    self staffMonth: r.
    self schoolMonth.
    self utilitiesMonth.
    (week >= economy auditNext) ifTrue: [self auditChamber: r].
    self satellitesMonth: r.
    self metroMonth: r
  ]
  "the working population: four in five of the adults of working age"
  actives [ ^(cohorts inject: 0 into: [:s :c | (c band == #adult1 or: [c band == #adult2]) ifTrue: [s + c size] ifFalse: [s]]) * 80 // 100 ]
  "school seats: the start, plus 300 per finished school extension"
  schoolSeats [ ^economy schoolSeats + (300 * (projects count: [:p | p key == #schoolExtension and: [p state == #done]])) ]
  referenceJobs [ ^economy sectors inject: 0 into: [:s :x | s + x base] ]
  unemployment [ ^flags at: #unemployment ifAbsent: [8] ]
  sectorsMonth: r [
    | bt |
    bt := budget rateOf: #business.
    economy sectors do: [:s | | t |
      t := self targetHealthOf: s key business: bt.
      s health: s health + (t - s health quo: 6) + (r between: -2 and: 2)]
  ]
  targetHealthOf: aKey business: bt [
    | t tax |
    tax := (bt - 2000) // 100.
    aKey == #centreRetail ifTrue: [
      t := 50 + ((self service: #cleanliness) - 50 // 3) + ((self opinionOn: #safety) // 4) + ((self service: #roads) - 50 // 5) - tax
        - ((economy sector: #bigRetail) health - 50 // 3) + (economy priceIndex - 100 // 10)].
    aKey == #bigRetail ifTrue: [t := 50 + ((self service: #roads) - 50 // 4) - tax].
    aKey == #crafts ifTrue: [t := 50 + (economy permits // 10) - (tax // 2)].
    aKey == #industry ifTrue: [t := 50 - ((bt - 2000) // 80) + (self unemployment > 10 ifTrue: [5] ifFalse: [0])
      + (townPlan zoning == #dense ifTrue: [5] ifFalse: [0]) + self nationalDemand].
    aKey == #services ifTrue: [t := 50 + ((self populationOf: #executives) * 100 // (self population max: 1) - 10)].
    aKey == #tourism ifTrue: [t := 50 + ((self service: #leisure) - 50 // 3) + ((self service: #cleanliness) - 50 // 4)].
    ^City clamp: t low: 5 high: 95
  ]
  "what the national economy adds to the demand for local industry (the nation of step 7)"
  nationalDemand [ ^nation isNil ifTrue: [0] ifFalse: [nation growth // 5] ]
  "--- housing: demand from attractiveness and jobs, supply from building permits"
  housingMonth: r [
    | t attract pressure rate |
    t := self targets.
    attract := (City segments inject: 0 into: [:sum :g | sum + (self attractivenessFor: g targets: t)]) // City segments size.
    pressure := attract // 2 + ((economy jobs + self resourceJobs * 100 // (self actives max: 1)) - 100 // 2).
    "permits a year in per mille of the stock: 10, 30 with land open for building, 3 when it is protected"
    rate := townPlan zoning == #dense ifTrue: [30] ifFalse: [townPlan zoning == #green ifTrue: [3] ifFalse: [10]].
    economy permits: 0.
    economy housing do: [:h | | built target |
      built := r round: h stock * rate over: 12000.
      h stock: h stock + built.
      economy permits: economy permits + built.
      "vacancy follows what is built against the pressure of demand; prices follow vacancy"
      target := 60 - (pressure * 2) + (rate - 10).
      h vacancy: h vacancy + (target - h vacancy quo: 4).
      h price: h price + (r round: h price * (60 - h vacancy) over: 6000)]
  ]
  "monthly migration in per mille added to a segment by the economy (0 below the mid-size town)"
  economyPullFor: aSegment [
    | p rate pull |
    economy isNil ifTrue: [^0].
    p := economy priceIndex - 100.
    rate := budget rateOf: #property.
    pull := 0.
    "loop 1: dear housing pushes modest households out and draws the wealthy in"
    (#(#modestFamilies #precarious #students #youngWorkers) includes: aSegment) ifTrue: [pull := pull - (p // 10)].
    (#(#executives #wealthyFamilies #wealthyRetirees) includes: aSegment) ifTrue: [pull := pull + (p // 30)].
    "loop 2: the mobile leave when the property tax is heavy"
    (rate > 2500 and: [#(#executives #wealthyFamilies #youngWorkers) includes: aSegment]) ifTrue: [pull := pull - (rate - 2500 // 150)].
    "loop 4: new homes bring families"
    (#(#modestFamilies #wealthyFamilies #youngWorkers) includes: aSegment) ifTrue: [
      pull := pull + (economy permits * 1000 // (economy homes max: 1))].
    "jobs: the unemployed leave, work draws"
    pull := pull - (self unemployment - 8 // 3).
    ^pull
  ]
  "--- loop 5: fewer staff, more load, more absence, services that slip"
  staffMonth: r [
    | target |
    target := 40 + (((economy load - 100) max: 0) * 4).
    economy absenteeism: economy absenteeism + (target - economy absenteeism quo: 4).
    economy absenteeism > 80 ifTrue: [
      #(#cleanliness #roads #school #leisure) do: [:s |
        self service: s put: (self service: s) - (r round: economy absenteeism - 80 over: 40)]].
    (economy absenteeism > 150 and: [self month = 6]) ifTrue: [self note: #'city.note.absenteeism' args: {#rate. economy absenteeism // 10}]
  ]
  setStaffing: pct [
    economy isNil ifTrue: [^#refused].
    (pct between: 70 and: 130) ifFalse: [^#refused].
    economy staffing: pct.
    pct < 100 ifTrue: [union mood: union mood - (100 - pct)].
    self note: #'city.note.staffing' args: {#pct. pct}.
    ^#ok
  ]
  "--- loop 4: pupils beyond the school seats: prefabricated classrooms, unhappy neighbours"
  schoolMonth [
    | over |
    over := self pupils - self schoolSeats.
    over <= 0 ifTrue: [^self].
    self service: #school put: (self service: #school) - ((over * 10 // (self schoolSeats max: 1) + 1) min: 3).
    self opinion: #living by: -1 for: #(#wealthyRetirees #modestRetirees).
    (self hasFlag: #prefabs) ifFalse: [self flag: #prefabs. self note: #'city.note.prefabs' args: {#count. over}]
  ]
  "--- concessions: the real quality of a delegated service slips; what people see, much less"
  utilitiesMonth [
    economy utilities do: [:u | (u mode == #concession and: [self month = 1]) ifTrue: [u quality: u quality - 2. u perceived: u perceived - 1]]
  ]
  delegatePool: aMode [
    economy isNil ifTrue: [^self].
    (economy utility: #pool) isNil ifFalse: [^self].
    "a concession is cheaper and its quality slips unseen; a public company is in between and seen as it is"
    economy utilities add: (aMode == #concession
      ifTrue: [CityUtility key: #pool mode: #concession quality: 70 cost: 600000 until: week + 624]
      ifFalse: [aMode == #company
        ifTrue: [CityUtility key: #pool mode: #company quality: 65 cost: 750000 until: nil]
        ifFalse: [CityUtility key: #pool mode: #direct quality: 60 cost: 900000 until: nil]]).
    budget recurring add: {#expense. #pool. (economy utility: #pool) cost. self year + 11}
  ]
  "--- the regional audit chamber, about every five years: a public report on the management"
  auditChamber: r [
    | ys grade gaps |
    ys := self debtYears.
    grade := (ys isNil or: [ys > 150]) ifTrue: [#severe] ifFalse: [ys > 100 ifTrue: [#critical] ifFalse: [#fair]].
    gaps := economy utilities select: [:u | u perceived - u quality >= 10].
    gaps do: [:u | u perceived: u quality].
    gaps isEmpty ifFalse: [grade == #fair ifTrue: [grade := #critical]].
    "the chamber reads the files: hidden affairs are likelier to come out"
    affairs do: [:a | a isHidden ifTrue: [a gravity: a gravity + 10]].
    grade == #severe ifTrue: [self opinion: #integrity by: -8 for: #all. self opinion: #taxes by: -4 for: #all].
    grade == #critical ifTrue: [self opinion: #integrity by: -3 for: #all].
    media do: [:m | m publish: {week. #integrity. grade == #fair ifTrue: [#good] ifFalse: [#bad]}].
    economy auditNext: week + 234 + (r between: 0 and: 52).
    self note: ('city.note.audit.' , grade) asSymbol
  ]
  "--- the rating, once a year: debt capacity and savings"
  rateDebt [
    | ys i |
    economy isNil ifTrue: [^self].
    ys := self isLargeCity ifTrue: [self consolidatedDebtYears] ifFalse: [self debtYears].
    i := ys isNil ifTrue: [6] ifFalse: [ys <= 50 ifTrue: [1] ifFalse: [ys <= 80 ifTrue: [2] ifFalse: [ys <= 100 ifTrue: [3] ifFalse: [
      ys <= 120 ifTrue: [4] ifFalse: [ys <= 150 ifTrue: [5] ifFalse: [6]]]]]].
    (City ratings at: i) == economy rating ifFalse: [
      self note: #'city.note.rating' args: {#rating. City ratings at: i. #margin. City marginOf: (City ratings at: i)}].
    economy rating: (City ratings at: i)
  ]
  "the rate of a new loan: the national rate plus the rating's margin (or the village's rule)"
  newLoanRate [
    economy isNil ifTrue: [^country loanRateBp + ((self debtYears isNil or: [self debtYears > 120]) ifTrue: [150] ifFalse: [0])].
    ^country loanRateBp + (City marginOf: economy rating) + ((self hasFlag: #repudiated) ifTrue: [300] ifFalse: [0])
  ]
  "--- loans of every kind: a loan from an event (no council vote: the dossier was the decision)"
  takeLoan: amount years: y kind: aKind [
    | l |
    l := CityLoan id: self newId principal: amount remaining: amount rateBp: self newLoanRate years: y.
    aKind == #variable ifTrue: [l kind: #variable margin: l rateBp - country loanRateBp since: week].
    aKind == #structured ifTrue: [l kind: #structured margin: 0 since: week. l rateBp: 150].
    loans add: l.
    budget addCash: amount.
    self note: #'city.note.loan' args: {#amount. amount. #years. y. #rate. l rateBp}
  ]
  "at the year's close: variable loans follow the national rate; structured ones, after three years, a currency"
  repriceLoans [
    | r |
    (loans anySatisfy: [:l | l kind == #structured]) ifTrue: [
      r := self random: #economy.
      flags at: #currency put: (((flags at: #currency ifAbsent: [100]) + (r between: -6 and: 12)) max: 60)].
    loans do: [:l |
      l kind == #variable ifTrue: [l rateBp: country loanRateBp + l margin].
      (l kind == #structured and: [week - l since >= 156]) ifTrue: [
        l rateBp: 150 + (((flags at: #currency ifAbsent: [100]) - 100 max: 0) * 60)]]
  ]
  "the finance alert: #none, #watch (debt capacity over 10 years), #alert (12), #red (15 or no savings)"
  financeAlert [
    | ys |
    ys := self debtYears.
    ys isNil ifTrue: [^self debt > 0 ifTrue: [#red] ifFalse: [#none]].
    ys > 150 ifTrue: [^#red].
    ys > 120 ifTrue: [^#alert].
    ys > 100 ifTrue: [^#watch].
    ^#none
  ]
  "--- a commissioned poll: the approval within 2 points, in 3 weeks, for 15 000 euros"
  survey [
    (economy isNil or: [budget cash < 15000]) ifTrue: [^#refused].
    budget addCash: -15000.
    budget addYtd: #expenses amount: 15000.
    self measure: (info source: #poll) value: self approval random: (self random: #information).
    ^#ok
  ]
  "--- works go through a public tender (3 to 9 months) in a mid-size town"
  tenderWeeks [
    economy isNil ifTrue: [^0].
    ^(self random: #economy) between: 13 and: 39
  ]
  "--- the mid-size town's hall: deputies, directions, a cabinet, direction reports"
  buildDirections [
    | add |
    (self post: #dgaResources) isNil ifFalse: [^self].
    add := [:role :salary :above | | p |
      p := CityPost id: self newId role: role holder: nil salary: salary.
      p reportsTo: above.
      posts add: p.
      self fill: p status: #titular profile: #professional.
      p].
    (self post: #manager) isNil ifTrue: [add value: #manager value: 75000 value: #mayor].
    (self post: #manager) isVacant ifTrue: [self fill: (self post: #manager) status: #titular profile: #professional].
    #(#(#dgaResources #(#finance #hr #communication)) #(#dgaTechnical #(#urbanism #works #security))
      #(#dgaPopulation #(#education #culture #sport #social))) do: [:x |
      add value: (x at: 1) value: 65000 value: #manager.
      (x at: 2) do: [:d | add value: d value: 55000 value: (x at: 1)]].
    add value: #cabinetDirector value: 60000 value: #mayor.
    City directionSources do: [:a | (info source: a first) isNil ifTrue: [info sources add: (CitySource fromLiteral: a)]]
  ]
  City class >> directionSources [
    ^#(#(#financeReport #cash 13 6 0 0 #finance) #(#worksReport #roads 13 8 4 0 #works) #(#educationReport #pupils 13 6 2 0 #education)
       #(#poll #approval 0 3 2 0 nil))
  ]
  "--- prospective: the finance director's twelve-year projection"
  forecast: months [ ^CityForecast of: self months: months ]
]

"player-facing texts of the step: {key. English. French}"
City extend [
City class >> economyTexts [
  ^#(
    #(#'city.tier.midTown' 'mid-size town' 'ville moyenne')
    #(#'city.note.tierUpMid' 'The town has {population} inhabitants: it is now a {tier}.' 'La commune compte {population} habitants : c''est désormais une {tier}.')
    #(#'city.note.absenteeism' 'Absenteeism among the staff reaches {rate} %.' 'L''absentéisme des agents atteint {rate} %.')
    #(#'city.note.staffing' 'Staff levels set at {pct} % of the needs.' 'Effectifs fixés à {pct} % des besoins.')
    #(#'city.note.prefabs' '{count} pupils too many: prefabricated classrooms go up.' '{count} élèves de trop : des préfabriqués sont installés.')
    #(#'city.note.audit.fair' 'The regional audit chamber publishes a fair report.' 'La chambre régionale des comptes publie un rapport correct.')
    #(#'city.note.audit.critical' 'The regional audit chamber publishes a critical report.' 'La chambre régionale des comptes publie un rapport critique.')
    #(#'city.note.audit.severe' 'The regional audit chamber publishes a severe report.' 'La chambre régionale des comptes publie un rapport sévère.')
    #(#'city.note.rating' 'The town is now rated {rating}: loans cost {margin} bp over the rate.' 'La ville est désormais notée {rating} : les emprunts coûtent {margin} pb de marge.')
    #(#'city.project.pedestrianCentre' 'pedestrian town centre' 'centre-ville piéton')
    #(#'city.project.urbanRenewal' 'urban renewal' 'rénovation urbaine')
    #(#'city.project.schoolExtension' 'school extension' 'agrandissement du groupe scolaire')
    #(#'city.role.dgaResources' 'deputy manager, resources' 'DGA ressources')
    #(#'city.role.dgaTechnical' 'deputy manager, technical services' 'DGA services techniques')
    #(#'city.role.dgaPopulation' 'deputy manager, population' 'DGA population')
    #(#'city.role.finance' 'finance director' 'directrice des finances')
    #(#'city.role.hr' 'human resources director' 'directeur des ressources humaines')
    #(#'city.role.communication' 'communication director' 'directrice de la communication')
    #(#'city.role.urbanism' 'urban planning director' 'directeur de l''urbanisme')
    #(#'city.role.works' 'works director' 'directeur des travaux')
    #(#'city.role.security' 'municipal police chief' 'chef de la police municipale')
    #(#'city.role.education' 'education director' 'directrice de l''éducation')
    #(#'city.role.culture' 'culture director' 'directeur de la culture')
    #(#'city.role.sport' 'sports director' 'directeur des sports')
    #(#'city.role.social' 'social action director' 'directrice de l''action sociale')
    #(#'city.role.cabinetDirector' 'head of the mayor''s office' 'directeur de cabinet')
    #(#'city.source.financeReport' 'the finance report (quarterly)' 'le rapport des finances (trimestriel)')
    #(#'city.source.worksReport' 'the works report (quarterly)' 'le rapport des travaux (trimestriel)')
    #(#'city.source.educationReport' 'the education report (quarterly)' 'le rapport de l''éducation (trimestriel)')
    #(#'city.source.poll' 'a commissioned poll' 'un sondage commandé')
    #(#'city.screen.economy' 'Economy' 'Économie')
    #(#'city.ui.noEconomy' 'The local economy is followed from 10,000 inhabitants on.' 'L''économie locale est suivie à partir de 10 000 habitants.')
    #(#'city.ui.rating' 'Rating {rating} (margin {margin} bp), debt capacity {years} years, finances: {alert}' 'Note {rating} (marge {margin} pb), capacité de désendettement {years} ans, finances : {alert}')
    #(#'city.ui.jobs' 'Jobs: {jobs}, unemployment {unemployment} %' 'Emplois : {jobs}, chômage {unemployment} %')
    #(#'city.ui.sector' 'health {health}, {jobs} jobs' 'santé {health}, {jobs} emplois')
    #(#'city.ui.housing' 'Housing: price index {index}, {homes} homes' 'Logement : indice des prix {index}, {homes} logements')
    #(#'city.ui.housingLine' '{homes} homes, price {price}, vacancy {vacancy} %' '{homes} logements, prix {price}, vacance {vacancy} %')
    #(#'city.ui.staff' 'Staff: {agents} agents at {staffing} % of the needs, absenteeism {absence} %' 'Personnel : {agents} agents à {staffing} % des besoins, absentéisme {absence} %')
    #(#'city.ui.utility' '{name}: {mode}, quality seen {quality}' '{name} : {mode}, qualité perçue {quality}')
    #(#'city.ui.nextAudit' 'Next visit of the audit chamber: around {year}' 'Prochain contrôle de la chambre des comptes : vers {year}')
    #(#'city.ui.askStaffing' 'Staff level (70 to 130 % of the needs):' 'Effectifs (70 à 130 % des besoins) :')
    #(#'city.alert.none' 'sound' 'saines')
    #(#'city.alert.watch' 'watched' 'sous surveillance')
    #(#'city.alert.alert' 'alert' 'en alerte')
    #(#'city.alert.red' 'red alert' 'alerte rouge')
    #(#'city.utility.pool' 'Pool' 'Piscine')
    #(#'city.mode.direct' 'run directly' 'en régie')
    #(#'city.mode.concession' 'concession' 'délégation de service public')
    #(#'city.mode.company' 'local public company' 'société publique locale')
    #(#'city.sector.centreRetail' 'Town-centre shops' 'Commerce de centre-ville')
    #(#'city.sector.bigRetail' 'Out-of-town retail' 'Grande distribution')
    #(#'city.sector.crafts' 'Crafts and building' 'Artisanat et BTP')
    #(#'city.sector.industry' 'Industry' 'Industrie')
    #(#'city.sector.services' 'Services' 'Services')
    #(#'city.sector.tourism' 'Tourism' 'Tourisme'))
]
]

"the economic model alone on a copy of the town: no politics, events, media or information"
Object subclass: CityForecast [
  | series |
  CityForecast class >> of: aCity months: n [ ^self new run: aCity months: n ]
  CityForecast class >> fields [ ^#(#week #population #cash #debt #debtYears #rating #priceIndex #propertyBase #jobs #unemployment #absenteeism #school #commerce #pupils) ]
  "the economic model run on aCity itself (tests and tools that want the town at the end)"
  CityForecast class >> advance: aCity months: n [ ^self new advance: aCity months: n ]
  run: aCity months: n [ ^self advance: (City fromData: aCity asData) months: n ]
  advance: copy months: n [
    | sim months |
    sim := CitySim on: copy.
    series := OrderedCollection new.
    months := 0.
    self record: copy.
    [months < n and: [copy isRunning]] whileTrue: [
      copy budget voted: true.
      #(#decisionsPhase #nationPhase #organizationPhase #economyPhase #demographyPhase #financesPhase) do: [:p | sim perform: p].
      copy advanceWeek.
      copy isMonthStart ifTrue: [months := months + 1. self record: copy]].
    ^self
  ]
  record: c [
    series add: {c week. c population. c budget cash. c debt. c debtYears. c economy isNil ifTrue: [nil] ifFalse: [c economy rating].
      c economy isNil ifTrue: [100] ifFalse: [c economy priceIndex]. c budget basePerInhabitant: #property.
      c economy isNil ifTrue: [0] ifFalse: [c economy jobs]. c unemployment.
      c economy isNil ifTrue: [0] ifFalse: [c economy absenteeism]. c service: #school. c service: #commerce. c pupils}
  ]
  series [ ^series ]
  "the value of a field in the first and last months"
  first: aField [ ^series first at: (self class fields indexOf: aField) ]
  last: aField [ ^series last at: (self class fields indexOf: aField) ]
  at: aField month: n [ ^(series at: n + 1) at: (self class fields indexOf: aField) ]
  change: aField [ ^(self last: aField) - (self first: aField) ]
]

"the mid-size town of the economy step: Sainte-Claire, 28 000 inhabitants, six districts"
DyingVillage subclass: MidTown [
  cityName [ ^'Sainte-Claire' ]
  key [ ^#midTown ]
  districtsSpec [
    ^#(#(1 'Centre' #centre 6000) #(2 'La Gare' #district 5000) #(3 'Les Tilleuls' #estate 6000) #(4 'Les Coteaux' #district 5000)
       #(5 'Le Port' #district 4000) #(6 'La Zone' #activity 2000))
  ]
  segmentShares [ ^#(18 8 14 8 12 16 8 16) ]
  bandShares [
    ^#(#(40 8 30 22 0) #(36 6 34 24 0) #(10 60 30 0 0) #(0 100 0 0 0) #(15 20 40 25 0) #(0 0 0 30 70) #(0 0 0 30 70) #(22 20 24 24 10))
  ]
  exodus [ ^0 ]
  servicesSpec [ ^#(#(#school 55) #(#roads 50) #(#buildings 50) #(#health 50) #(#commerce 50) #(#leisure 50) #(#cleanliness 50)) ]
  fillBudget: b city: c [
    b rate: #property put: 2400; rate: #secondHomes put: 1500; rate: #business put: 2200.
    b base: #property perInhabitant: 3000; base: #secondHomes perInhabitant: 100; base: #business perInhabitant: 420.
    b fees at: #canteen put: 300; at: #hall put: 60000.
    b spending: #maintenance put: 3000000; spending: #general put: 5000000; spending: #subsidies put: 1500000; spending: #intercommunal put: 1000000.
    b recurring add: #(#revenue #serviceFees 6000000 2099).
    b cash: 3000000.
    c loans add: (CityLoan id: c newId principal: 40000000 remaining: 24000000 rateBp: 350 years: 25)
  ]
  deputies [ ^9 ]
  majorityDistricts [ ^#(1 1 2 2 3 3 4 4 5 5 6 1 2 3 4 5 6) ]
  oppositionDistricts [ ^#(1 1 2 3 3 4 5 6) ]
  figures [ ^#(#teacher #developer #correspondent #subprefect #banker #shopkeeper #clubPresident #residents #landlord #editor #employer #environmentalists) ]
  setUpStory: c [
    c tier: #midTown.
    c media add: CityMedia paper.
    c buildTownHall.
    c buildDirections.
    "social homes: 16 % of the households, a little under the quota"
    c townPlan addSocialUnits: 1950.
    c startEconomyAgents: 480 sectors: #(1700 1050 850 2150 3500 750)
  ]
  neighbours [
    ^#(#('Villeneuve-sur-Serre' 46000 2600 -10 true) #('Les Aubiers' 6000 1800 10 false) #('Montclar' 4500 2000 0 false)
       #('Saint-Jory' 3000 1500 5 false))
  ]
]

"--- the events of the mid-size town"
CityEventCatalog extend [
  CityEventCatalog class >> midData [
    ^#(
      #(#midThreshold 0 0 8 #living #later #() #(
        #(#cabinet #(#(#cash -60000) #(#relation #council 5)))
        #(#later #())))
      #(#poolManagement 20 0 10 #living #direct #() #(
        #(#direct #(#(#pool #direct) #(#flag #poolDecided) #(#relation #council 5)))
        #(#concession #(#(#pool #concession) #(#flag #poolDecided) #(#cash 200000)))
        #(#company #(#(#pool #company) #(#flag #poolDecided)))))
      #(#pedestrianCentre 15 0 12 #living #wait #() #(
        #(#pedestrianise #(#(#council) #(#project #pedestrianCentre 2000000 30 40 #cleanliness 10) #(#opinion #living 8 #(#youngWorkers #students)) #(#relation #shopkeeper -25) #(#opinion #transport -6 #(#modestRetirees #wealthyRetirees))))
        #(#wait #())))
      #(#stateCall 15 0 12 #jobs #skip #() #(
        #(#apply #(#(#cash -150000) #(#chain #stateCallResult 26)))
        #(#skip #())))
      #(#stateCallResult 0 0 6 #jobs #accept #() #(
        #(#accept #(#(#project #urbanRenewal 30000000 60 104 #buildings 15) #(#opinion #housing 6 #all)))
        #(#decline #())))
      #(#workingTime 15 0 10 #integrity #keep #() #(
        #(#reform #(#(#staffing -5) #(#opinion #integrity 2 #all) #(#relation #council 5)))
        #(#keep #())))
      #(#canteenStrike 10 0 4 #school #negotiate #() #(
        #(#negotiate #(#(#cash -120000) #(#opinion #school 2 #(#modestFamilies #wealthyFamilies))))
        #(#resist #(#(#opinion #school -10 #(#modestFamilies #wealthyFamilies)) #(#service #school -5)))))
      #(#neighbourMall 15 0 10 #jobs #ignore #() #(
        #(#counter #(#(#yearly #expense #centreSupport 300000 4) #(#relation #shopkeeper 20)))
        #(#ignore #(#(#sectorHealth #centreRetail -15)))))
      #(#factoryExpansion 15 0 10 #jobs #refuse #() #(
        #(#accept #(#(#council) #(#sectorHealth #industry 15) #(#opinion #living -4 #(#wealthyRetirees)) #(#relation #employer 20)))
        #(#refuse #(#(#relation #employer -20) #(#sectorHealth #industry -5)))))
      #(#structuredLoan 10 0 8 #taxes #decline #() #(
        #(#sign #(#(#loan #structured 2000000 15)))
        #(#decline #())))
      #(#schoolExtension 20 0 10 #school #later #(#(#pupilsAtLeast 1700)) #(
        #(#build #(#(#council) #(#project #schoolExtension 6000000 30 52 #school 10) #(#opinion #school 6 #(#modestFamilies #wealthyFamilies))))
        #(#later #(#(#opinion #school -4 #(#modestFamilies #wealthyFamilies))))))
      #(#cityDataPortal 10 0 8 #integrity #no #() #(
        #(#open #(#(#cash -80000) #(#flag #ethics) #(#opinion #integrity 3 #all)))
        #(#no #())))
    )
  ]
  CityEventCatalog class >> midTexts [
    ^#(
      #(#midThreshold 'Le cap des 10 000 habitants' 'Past 10,000 inhabitants'
        'La ville devient moyenne : directions, directeurs généraux adjoints, cabinet, chambre des comptes.' 'The town becomes mid-size: directions, deputy managers, a cabinet, the audit chamber.'
        #(#cabinet 'Installer le cabinet (60 k€)' 'Set up the cabinet (60 k€)') #(#later 'Plus tard' 'Later'))
      #(#poolManagement 'La gestion de la piscine' 'Running the pool'
        'Le contrat arrive à échéance : reprendre la piscine en régie ou la déléguer pour 12 ans ?' 'The contract ends: run the pool directly or delegate it for 12 years?'
        #(#direct 'En régie (900 k€ par an)' 'Directly (900 k€ a year)') #(#concession 'Délégation de service public (600 k€ par an)' 'A 12-year concession (600 k€ a year)')
        #(#company 'Une société publique locale (750 k€ par an)' 'A local public company (750 k€ a year)'))
      #(#pedestrianCentre 'Piétonniser le centre-ville' 'Pedestrianising the town centre'
        'Les jeunes actifs y sont favorables, les commerçants s''y opposent.' 'Young workers like it, shopkeepers oppose it.'
        #(#pedestrianise 'Piétonniser (vote du conseil)' 'Pedestrianise (council vote)') #(#wait 'Attendre' 'Wait'))
      #(#stateCall 'Un appel à projets de l''État' 'A State call for projects'
        '30 M€ sur 6 ans pour la rénovation urbaine, sous conditions. Le dossier coûte 150 k€.' '30 M€ over 6 years for urban renewal, with conditions. The bid costs 150 k€.'
        #(#apply 'Candidater' 'Apply') #(#skip 'Passer' 'Skip'))
      #(#stateCallResult 'L''État retient votre projet' 'The State selects your project'
        'La rénovation urbaine est financée à 60 % ; le reste est à votre charge.' 'Urban renewal is 60% funded; the rest is yours.'
        #(#accept 'Lancer la rénovation' 'Start the renewal') #(#decline 'Renoncer' 'Give up'))
      #(#workingTime 'Le temps de travail des agents' 'The staff''s working time'
        'La chambre des comptes relève des agents sous la durée légale.' 'The audit chamber notes staff working less than the legal hours.'
        #(#reform 'Réformer' 'Reform') #(#keep 'Ne rien changer' 'Change nothing'))
      #(#canteenStrike 'Grève à la cantine' 'Canteen strike'
        'Les agents de cantine font grève en pleine campagne.' 'The canteen staff strike in the middle of the campaign.'
        #(#negotiate 'Négocier (120 k€)' 'Negotiate (120 k€)') #(#resist 'Tenir bon' 'Hold firm'))
      #(#neighbourMall 'Un centre commercial chez le voisin' 'A mall next door'
        'La commune voisine ouvre un centre commercial à ses portes.' 'The neighbouring town opens a mall at its edge.'
        #(#counter 'Soutenir le commerce du centre (300 k€ par an)' 'Support town-centre shops (300 k€ a year)') #(#ignore 'Laisser faire' 'Let it be'))
      #(#factoryExpansion 'L''usine veut s''agrandir' 'The factory wants to expand'
        'Le principal employeur demande 20 ha et des permis rapides.' 'The main employer asks for 20 ha and quick permits.'
        #(#accept 'Accepter (vote du conseil)' 'Accept (council vote)') #(#refuse 'Refuser' 'Refuse'))
      #(#structuredLoan 'Un banquier très aimable' 'A very friendly banker'
        'Un prêt à taux très bas pendant trois ans, puis indexé sur une monnaie étrangère.' 'A loan at a very low rate for three years, then indexed on a foreign currency.'
        #(#sign 'Signer (2 M€)' 'Sign (2 M€)') #(#decline 'Décliner' 'Decline'))
      #(#schoolExtension 'Les écoles débordent' 'Schools overflowing'
        'Les nouveaux logements amènent des familles : il manque des classes.' 'New homes bring families: classrooms are missing.'
        #(#build 'Agrandir le groupe scolaire (6 M€, vote du conseil)' 'Extend the school (6 M€, council vote)') #(#later 'Plus tard' 'Later'))
      #(#cityDataPortal 'Publier les données de la ville' 'Publishing the town''s data'
        'Une association demande l''ouverture des données et des marchés.' 'An association asks for open data and contracts.'
        #(#open 'Ouvrir les données (80 k€)' 'Open the data (80 k€)') #(#no 'Non' 'No'))
    )
  ]
]

"requires: Array City CityEventCatalog CityLoan CityMedia CityObject CityPost CitySim CitySource CityTier DyingVillage Object
  OrderedCollection"
