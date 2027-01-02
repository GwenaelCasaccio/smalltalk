"City Hall (epic #734), step 1: the village systems.
 - Population in cohorts district x segment x age band (8 segments, 5 bands), each with a size and
   an opinion vector over 10 topics; opinions drift toward what the services and taxes justify,
   events move them at once; migration follows the attractiveness of the town per segment.
 - Services (levels 0-100), staff posts (town clerk and 4 agents), named characters (about 30).
 - CityBudget: two sections. Operating: 3 taxes (property, second homes, business), fees, the
   State grant, staff, maintenance, general charges, subsidies, interest; gross savings. Investment:
   projects, capital repayment, loans. Golden rule: gross savings cover the capital repaid. The
   budget is voted by the council before the deadline of the CountryModel, or the State settles it.
 - CityCouncil: members and their votes (relation, majority, pet topic, noise of #politics).
 - Dossiers: events of the catalog (99-cityhallevents.st) waiting for a choice in the signature
   book; past their deadline, the default option applies. Effects and conditions are a closed
   vocabulary of literal arrays (CityEffects).
 - The municipal election at the end of the term; a legacy report; tutorial hints; bots."

"--- small model objects"
CityObject subclass: CityDistrict [
  | id name kind |
  CityDistrict class >> id: n name: aString kind: aSymbol [ ^self new setId: n name: aString kind: aSymbol ]
  setId: n name: aString kind: aSymbol [ id := n. name := aString. kind := aSymbol ]
  id [ ^id ]
  name [ ^name ]
  kind [ ^kind ]
]

CityObject subclass: CityCohort [
  | district segment band size opinion |
  CityCohort class >> district: d segment: s band: b size: n [ ^self new setDistrict: d segment: s band: b size: n ]
  setDistrict: d segment: s band: b size: n [ district := d. segment := s. band := b. size := n. opinion := Array new: 10 withAll: 0 ]
  dataLoaded [ self check: (size isInteger and: [size >= 0 and: [opinion isArray and: [opinion size = 10]]]) ]
  district [ ^district ]
  segment [ ^segment ]
  band [ ^band ]
  size [ ^size ]
  size: n [ size := n max: 0 ]
  opinion [ ^opinion ]
  opinionOn: aTopic [ ^opinion at: (City topics indexOf: aTopic) ]
  add: delta on: aTopic [ self add: delta at: (City topics indexOf: aTopic) ]
  add: delta at: i [ | v | v := (opinion basicAt: i) + delta. opinion basicAt: i put: (v < -100 ifTrue: [-100] ifFalse: [v > 100 ifTrue: [100] ifFalse: [v]]) ]
  isVoter [ ^band ~~ #young ]
  "approval of the mayor: opinions weighted by what the segment cares about"
  approval [
    | w s |
    w := City weightsOf: segment.
    s := 0.
    1 to: 10 do: [:i | s := s + ((w at: i) * (opinion at: i))].
    ^s // 100
  ]
]

"a named character"
CityObject subclass: CityPerson [
  | id name role faction district competence loyalty ambition integrity relation topic majority exposed |
  id [ ^id ]
  name [ ^name ]
  role [ ^role ]
  role: aSymbol [ role := aSymbol ]
  faction [ ^faction ]
  district [ ^district ]
  district: n [ district := n ]
  competence [ ^competence ]
  competence: n [ competence := (n max: 0) min: 100 ]
  loyalty [ ^loyalty ]
  ambition [ ^ambition ]
  integrity [ ^integrity ]
  relation [ ^relation ]
  relation: n [ relation := (n max: -100) min: 100 ]
  topic [ ^topic ]
  isMajority [ ^majority == true ]
  majority: aBoolean [ majority := aBoolean ]
  setId: n name: aString role: r faction: f district: d [
    id := n. name := aString. role := r. faction := f. district := d.
    competence := 50. loyalty := 0. ambition := 30. integrity := 60. relation := 0. topic := #living. majority := false
  ]
  competence: c loyalty: l ambition: a integrity: i topic: t [ competence := c. loyalty := l. ambition := a. integrity := i. topic := t ]
  isCouncillor [ ^#(#mayor #deputy #councillor) includes: role ]
  loyalty: n [ loyalty := (n max: -100) min: 100 ]
  integrity: n [ integrity := (n max: 0) min: 100 ]
  ambition: n [ ambition := (n max: 0) min: 100 ]
  "disloyal: filters what goes up, buries instructions (step 3)"
  isDisloyal [ ^loyalty < -20 ]
  "the player found out that this person hid things from him"
  isExposed [ ^exposed == true ]
  expose [ exposed := true ]
]

"a post of the staff: role, holder (person id or nil), yearly cost"
CityObject subclass: CityPost [
  | id role holder salary status reportsTo topics impression until |
  CityPost class >> id: n role: r holder: p salary: s [ ^self new setId: n role: r holder: p salary: s ]
  setId: n role: r holder: p salary: s [
    id := n. role := r. holder := p. salary := s. status := #titular. reportsTo := #mayor. topics := Dictionary new. impression := 50
  ]
  "the post above (a role, or #mayor): reports go up this chain (step 3)"
  reportsTo [ ^reportsTo ]
  reportsTo: aRole [ reportsTo := aRole ]
  "delegations in force: topic (or #all) -> instruction (#cost, #calm, #election)"
  topics [ ^topics ]
  "the competence the mayor believes the holder has (what the hiring showed)"
  impression [ ^impression ]
  impression: n [ impression := (n max: 0) min: 100 ]
  "the week the post ends (cabinet: with the term; nil: no end)"
  until [ ^until ]
  until: w [ until := w ]
  isCabinet [ ^status == #cabinet ]
  clearTopics [ topics := Dictionary new ]
  instructionFor: aTopic [ ^topics at: aTopic ifAbsent: [topics at: #all ifAbsent: [nil]] ]
  id [ ^id ]
  role [ ^role ]
  holder [ ^holder ]
  holder: anId [ holder := anId ]
  salary [ ^salary ]
  salary: n [ salary := n ]
  status [ ^status ]
  status: aSymbol [ status := aSymbol ]
  isVacant [ ^holder isNil ]
]

CityObject subclass: CityLoan [
  | id principal remaining rateBp years kind margin since |
  CityLoan class >> id: n principal: p remaining: r rateBp: bp years: y [ ^self new setId: n principal: p remaining: r rateBp: bp years: y ]
  setId: n principal: p remaining: r rateBp: bp years: y [ id := n. principal := p. remaining := r. rateBp := bp. years := y ]
  id [ ^id ]
  remaining [ ^remaining ]
  rateBp [ ^rateBp ]
  principal [ ^principal ]
  years [ ^years ]
  annualCapital [ ^(principal // years) min: remaining ]
  annualInterest [ ^remaining * rateBp // 10000 ]
  repay [ remaining := remaining - self annualCapital ]
  "#fixed (the default), #variable (the national rate plus a margin, revised yearly) or #structured
   (a low rate for three years, then indexed on a currency)"
  kind [ ^kind ifNil: [#fixed] ]
  kind: aSymbol margin: bp since: aWeek [ kind := aSymbol. margin := bp. since := aWeek ]
  margin [ ^margin ifNil: [0] ]
  since [ ^since ifNil: [0] ]
  rateBp: bp [ rateBp := (bp max: 0) min: 3000 ]
]

"an investment: net cost paid week by week, a service raised when done"
CityObject subclass: CityProject [
  | id key cost subsidy weeks left service delta state stalled |
  CityProject class >> id: n key: k cost: c subsidy: s weeks: w service: sv delta: d [ ^self new setId: n key: k cost: c subsidy: s weeks: w service: sv delta: d ]
  setId: n key: k cost: c subsidy: s weeks: w service: sv delta: d [
    id := n. key := k. cost := c. subsidy := s. weeks := w. left := w. service := sv. delta := d. state := #running. stalled := false
  ]
  id [ ^id ]
  key [ ^key ]
  cost [ ^cost ]
  subsidy [ ^subsidy ]
  netCost [ ^cost - subsidy ]
  left [ ^left ]
  weeks [ ^weeks ]
  state [ ^state ]
  isRunning [ ^state == #running ]
  service [ ^service ]
  delta [ ^delta ]
  stalled [ ^stalled ]
  stalled: aBoolean [ stalled := aBoolean ]
  "payment of the coming week (the last week pays the rest)"
  weeklyPayment [ ^left = 1 ifTrue: [self netCost - (self netCost // weeks * (weeks - 1))] ifFalse: [self netCost // weeks] ]
  advance [ left := left - 1. left = 0 ifTrue: [state := #done] ]
  abandon [ state := #abandoned ]
]

"a dossier in the signature book"
CityObject subclass: CityDossier [
  | id event week deadline options default state choice delegate handleAt |
  CityDossier class >> id: n event: aDef week: w deadline: dl [ ^self new setId: n event: aDef week: w deadline: dl ]
  setId: n event: aDef week: w deadline: dl [
    id := n. event := aDef key. week := w. deadline := dl. options := aDef optionKeys. default := aDef default. state := #open
  ]
  id [ ^id ]
  event [ ^event ]
  week [ ^week ]
  deadline [ ^deadline ]
  options [ ^options ]
  default [ ^default ]
  state [ ^state ]
  choice [ ^choice ]
  isOpen [ ^state == #open ]
  close: aSymbol choice: anOption [ state := aSymbol. choice := anOption ]
  "the post the dossier is delegated to, and the week it will handle it (step 3)"
  delegate [ ^delegate ]
  handleAt [ ^handleAt ]
  delegate: aRole at: w [ delegate := aRole. handleAt := w ]
  title [ ^CityText at: ('city.ev.' , event , '.title') asSymbol ]
  brief [ ^CityText at: ('city.ev.' , event , '.brief') asSymbol ]
  labelOf: anOption [ ^CityText at: ('city.ev.' , event , '.' , anOption) asSymbol ]
]

"a closed year: the administrative account"
CityObject subclass: CityAccount [
  | year revenue expenses gross capital investment debt cash |
  CityAccount class >> year: y revenue: r expenses: e capital: c investment: i debt: d cash: k [ ^self new setYear: y revenue: r expenses: e capital: c investment: i debt: d cash: k ]
  setYear: y revenue: r expenses: e capital: c investment: i debt: d cash: k [
    year := y. revenue := r. expenses := e. gross := r - e. capital := c. investment := i. debt := d. cash := k
  ]
  year [ ^year ]
  revenue [ ^revenue ]
  expenses [ ^expenses ]
  gross [ ^gross ]
  capital [ ^capital ]
  investment [ ^investment ]
  debt [ ^debt ]
  cash [ ^cash ]
  keepsGoldenRule [ ^gross >= capital ]
]

"the budget: rates and spending lines the council votes, the cash, the year so far"
CityObject subclass: CityBudget [
  | rates bases fees spending recurring cash ytd accounts voted submitted breaches stateBudgets |
  init [
    rates := Dictionary new. bases := Dictionary new. fees := Dictionary new. spending := Dictionary new.
    recurring := OrderedCollection new. ytd := Dictionary new. accounts := OrderedCollection new.
    cash := 0. voted := false. submitted := false. breaches := 0. stateBudgets := 0
  ]
  CityBudget class >> new [ ^super new init ]
  rates [ ^rates ]
  rateOf: aTax [ ^rates at: aTax ifAbsent: [0] ]
  rate: aTax put: bp [ rates at: aTax put: bp ]
  bases [ ^bases ]
  "tax base per inhabitant (euros)"
  basePerInhabitant: aTax [ ^bases at: aTax ifAbsent: [0] ]
  base: aTax perInhabitant: n [ bases at: aTax put: n ]
  fees [ ^fees ]
  spending [ ^spending ]
  spendingOf: aLine [ ^spending at: aLine ifAbsent: [0] ]
  spending: aLine put: n [ spending at: aLine put: n ]
  "recurring lines from decisions: {#revenue|#expense. key. amount. last year}"
  recurring [ ^recurring ]
  cash [ ^cash ]
  cash: n [ cash := n ]
  addCash: n [ cash := cash + n ]
  ytd [ ^ytd ]
  addYtd: aKey amount: n [ ytd at: aKey put: (ytd at: aKey ifAbsent: [0]) + n ]
  ytdOf: aKey [ ^ytd at: aKey ifAbsent: [0] ]
  resetYtd [ ytd := Dictionary new ]
  accounts [ ^accounts ]
  isVoted [ ^voted == true ]
  voted: aBoolean [ voted := aBoolean ]
  isSubmitted [ ^submitted == true ]
  submitted: aBoolean [ submitted := aBoolean ]
  breaches [ ^breaches ]
  breaches: n [ breaches := n ]
  stateBudgets [ ^stateBudgets ]
  stateBudgets: n [ stateBudgets := n ]
]

CityObject subclass: CityCouncil [
  | members seats |
  members [ ^members ]
  members: anArray [ members := anArray ]
  seats [ ^seats ]
  seats: n [ seats := n ]
]

CityObject subclass: CityElection [
  | week year seats opposition turnout share mayorElected elected legacy |
  week [ ^week ]
  year [ ^year ]
  seats [ ^seats ]
  opposition [ ^opposition ]
  turnout [ ^turnout ]
  share [ ^share ]
  mayorElected [ ^mayorElected ]
  elected [ ^elected ]
  legacy [ ^legacy ]
  setWeek: w year: y seats: s opposition: o turnout: t share: sh mayor: m elected: e legacy: l [
    week := w. year := y. seats := s. opposition := o. turnout := t. share := sh. mayorElected := m. elected := e. legacy := l
  ]
  won [ ^mayorElected and: [seats * 2 > (seats + opposition)] ]
]

"a tutorial hint: done when its condition holds"
CityObject subclass: CityHint [
  | key condition done |
  CityHint class >> key: k condition: c [ ^self new setKey: k condition: c ]
  setKey: k condition: c [ key := k. condition := c. done := false ]
  key [ ^key ]
  condition [ ^condition ]
  isDone [ ^done ]
  done [ done := true ]
  text [ ^CityText at: ('city.hint.' , key) asSymbol ]
]

"--- the city's systems"
City extend [
  City class >> topics [ ^#(#cleanliness #safety #taxes #school #housing #transport #jobs #living #integrity #health) ]
  City class >> segments [ ^#(#modestFamilies #wealthyFamilies #youngWorkers #students #executives #modestRetirees #wealthyRetirees #precarious) ]
  City class >> bands [ ^#(#young #adult1 #adult2 #senior #elder) ]
  City class >> taxes [ ^#(#property #secondHomes #business) ]
  City class >> spendingLines [ ^#(#maintenance #general #subsidies #intercommunal) ]
  City class >> services [ ^#(#school #roads #buildings #health #commerce #leisure #cleanliness) ]
  City class >> staffRoles [ ^#(#clerk #technician #roadworker #schoolAssistant #cook) ]
  "how much each segment cares about each topic (rows: segments, columns: topics; sum 100)"
  City class >> weightsOf: aSegment [
    ^#(#(6 8 14 20 12 8 12 8 4 8) #(8 8 16 18 6 8 8 14 6 8) #(6 8 10 4 18 12 22 10 4 6) #(6 8 4 2 20 18 14 14 8 6)
       #(8 8 18 8 8 10 14 14 8 4) #(8 14 14 2 6 10 4 12 6 24) #(10 14 18 2 4 8 4 18 8 14) #(6 8 8 10 20 10 20 6 4 8))
      at: (self segments indexOf: aSegment)
  ]
  "share of voters who vote, by band (percent)"
  City class >> turnoutOf: aBand [ ^#(0 45 60 75 85) at: (self bands indexOf: aBand) ]
  City class >> clamp: n low: lo high: hi [ ^(n max: lo) min: hi ]
]

City extend [
  districts [ ^districts ]
  cohorts [ ^cohorts ]
  people [ ^people ]
  posts [ ^posts ]
  council [ ^council ]
  council: aCouncil [ council := aCouncil ]
  budget [ ^budget ]
  budget: aBudget [ budget := aBudget ]
  loans [ ^loans ]
  projects [ ^projects ]
  dossiers [ ^dossiers ]
  openDossiers [ ^dossiers select: [:d | d isOpen] ]
  services [ ^services ]
  flags [ ^flags ]
  eventLog [ ^eventLog ]
  elections [ ^elections ]
  hints [ ^hints ]
  scheduled [ ^scheduled ]
  scandalRisk [ ^scandalRisk ]
  scandalRisk: n [ scandalRisk := City clamp: n low: 0 high: 1000 ]
  hasFlag: aSymbol [ ^(flags at: aSymbol ifAbsent: [false]) == true ]
  flag: aSymbol [ flags at: aSymbol put: true ]
  unflag: aSymbol [ flags removeKey: aSymbol ifAbsent: [nil] ]
  service: aKey [ ^services at: aKey ifAbsent: [0] ]
  service: aKey put: n [ services at: aKey put: (City clamp: n low: 0 high: 100) ]
  "people only grow: the index takes the newcomers on the way (a cache, rebuilt after loading)"
  person: anId [
    | n |
    peopleIndex isNil ifTrue: [peopleIndex := {Dictionary new. 0}].
    n := peopleIndex at: 2.
    n < people size ifTrue: [
      n + 1 to: people size do: [:i | | p | p := people at: i. (peopleIndex first includesKey: p id) ifFalse: [peopleIndex first at: p id put: p]].
      peopleIndex at: 2 put: people size].
    ^peopleIndex first at: anId ifAbsent: [nil]
  ]
  mayor [ ^people detect: [:p | p role == #mayor] ifNone: [nil] ]
  personWithRole: aRole [ ^people detect: [:p | p role == aRole] ifNone: [nil] ]
  post: aRole [ ^posts detect: [:p | p role == aRole] ifNone: [nil] ]
  holderOf: aRole [ | p | p := self post: aRole. ^(p isNil or: [p isVacant]) ifTrue: [nil] ifFalse: [self person: p holder] ]
  dossier: anId [ ^dossiers detect: [:d | d id = anId] ifNone: [nil] ]
  councillors [ ^council members collect: [:i | self person: i] ]
  isOver [ ^status ~~ #running ]
  "--- population"
  "{population. children. voters. adult opinion per topic. approval} in one pass over the cohorts"
  "sizes: {population. under-18s. adults}"
  census [
    | pop kids voters |
    census isNil ifFalse: [^census].
    pop := 0. kids := 0. voters := 0.
    cohorts do: [:c | | n |
      n := c size.
      pop := pop + n.
      (c band == #young or: [n = 0]) ifTrue: [kids := kids + n] ifFalse: [voters := voters + n]].
    census := {pop. kids. voters}.
    ^census
  ]
  "opinions: {the adults' opinion on each topic. approval}"
  opinionCensus [
    | voters ops app ws segs |
    opinionCensus isNil ifFalse: [^opinionCensus].
    voters := 0. app := 0.
    ops := Array new: 10 withAll: 0.
    "the hot loop of a week: weights by segment found by identity, raw slot reads"
    segs := City segments.
    ws := segs collect: [:sg | City weightsOf: sg].
    cohorts do: [:c | | n o w a s si |
      n := c size.
      (c band == #young or: [n = 0]) ifFalse: [
        voters := voters + n.
        o := c opinion.
        s := c segment.
        si := 1.
        [(segs basicAt: si) == s] whileFalse: [si := si + 1].
        w := ws basicAt: si.
        a := 0.
        1 to: 10 do: [:i | | v | v := o basicAt: i. ops basicAt: i put: (ops basicAt: i) + (n * v). a := a + ((w basicAt: i) * v)].
        app := app + (n * (a // 100))]].
    voters > 0 ifTrue: [1 to: 10 do: [:i | ops at: i put: (ops at: i) // voters]. app := app // voters].
    opinionCensus := {ops. app}.
    ^opinionCensus
  ]
  changed [ census := nil. opinionCensus := nil ]
  opinionsChanged [ opinionCensus := nil ]
  population [ ^self census at: 1 ]
  populationOf: aSegment [ ^cohorts inject: 0 into: [:s :c | c segment == aSegment ifTrue: [s + c size] ifFalse: [s]] ]
  populationIn: aDistrictId [ ^cohorts inject: 0 into: [:s :c | c district = aDistrictId ifTrue: [s + c size] ifFalse: [s]] ]
  children [ ^self census at: 2 ]
  "primary pupils: a third of the under-18s"
  pupils [ ^self children // 3 ]
  voters [ ^self census at: 3 ]
  "approval of the mayor among the adults, -100 to 100"
  approval [ ^self opinionCensus at: 2 ]
  "opinion of the adults on aTopic"
  opinionOn: aTopic [ ^(self opinionCensus at: 1) at: (City topics indexOf: aTopic) ]
  "what the state of the town justifies on each topic (-100 to 100)"
  targetOn: aTopic [
    | t |
    aTopic == #cleanliness ifTrue: [^(self service: #cleanliness) - 50].
    aTopic == #safety ifTrue: [^(self hasFlag: #unrest) ifTrue: [-30] ifFalse: [15]].
    aTopic == #taxes ifTrue: [
      t := (2400 - (budget rateOf: #property)) // 15 + ((1800 - (budget rateOf: #secondHomes)) // 60).
      ^City clamp: t low: -80 high: 60].
    aTopic == #school ifTrue: [^(self hasFlag: #schoolClosed) ifTrue: [-70] ifFalse: [(self service: #school) - 50]].
    aTopic == #housing ifTrue: [^(self service: #buildings) - 50 // 2].
    aTopic == #transport ifTrue: [^(self service: #roads) - 50].
    aTopic == #jobs ifTrue: [^(self service: #commerce) - 55].
    aTopic == #living ifTrue: [^((self service: #leisure) + (self service: #buildings) + (self service: #cleanliness)) // 3 - 50].
    aTopic == #integrity ifTrue: [^City clamp: 25 - (scandalRisk // 4) low: -80 high: 40].
    aTopic == #health ifTrue: [^(self service: #health) - 50].
    ^0
  ]
  targets [ ^City topics collect: [:t | self targetOn: t] ]
  "how attractive the town is to a segment (the same weights as approval)"
  attractivenessFor: aSegment targets: anArray [
    | w s |
    w := City weightsOf: aSegment.
    s := 0.
    1 to: 10 do: [:i | s := s + ((w at: i) * (anArray at: i))].
    ^s // 100
  ]
  "--- effects on opinion"
  opinion: aTopic by: delta for: segs [
    | i |
    delta = 0 ifTrue: [^self].
    self opinionsChanged.
    i := City topics indexOf: aTopic.
    segs == #all ifTrue: [^cohorts do: [:c | c add: delta at: i]].
    "segment by segment: each cohort still gets the delta once (segs has no duplicates)"
    segs do: [:s | (self cohortsOf: s) do: [:c | c add: delta at: i]]
  ]
  "the cohorts of a segment (a cache: cohorts are created with the town and never added later)"
  cohortsOf: aSegment [
    bySegment isNil ifTrue: [
      bySegment := IdentityDictionary new.
      City segments do: [:s | bySegment at: s put: (cohorts select: [:c | c segment == s]) asArray]].
    ^bySegment at: aSegment ifAbsent: [#()]
  ]
  relation: aRole by: delta [
    | who |
    who := aRole == #council
      ifTrue: [people select: [:p | p isCouncillor and: [p isMajority and: [p role ~~ #mayor]]]]
      ifFalse: [aRole == #opposition
        ifTrue: [people select: [:p | p isCouncillor and: [p isMajority not]]]
        ifFalse: [aRole == #all ifTrue: [people reject: [:p | p role == #mayor]] ifFalse: [people select: [:p | p role == aRole]]]].
    who do: [:p | p relation: p relation + delta].
    "an interest group of that name moves with its figure (step 5)"
    (self group: aRole) ifNotNil: [:g | g relation: g relation + delta]
  ]
  "n people of a segment arrive (n > 0) or leave (n < 0)"
  migrate: aSegment count: n [
    | cs total left |
    self changed.
    cs := cohorts select: [:c | c segment == aSegment and: [c district = 1]].
    cs isEmpty ifTrue: [^self].
    n > 0
      ifTrue: [| target |
        target := (#(#modestFamilies #wealthyFamilies #precarious) includes: aSegment)
          ifTrue: [#(#adult2 #young)]
          ifFalse: [(#(#modestRetirees #wealthyRetirees) includes: aSegment) ifTrue: [#(#elder)] ifFalse: [#(#adult1)]].
        1 to: n do: [:i | | b c |
          b := target at: i - 1 \\ target size + 1.
          c := cs detect: [:x | x band == b] ifNone: [cs first].
          c size: c size + 1]]
      ifFalse: [
        total := cs inject: 0 into: [:s :c | s + c size].
        left := n negated min: total.
        [left > 0] whileTrue: [| c k |
          c := cs detect: [:x | x size > 0] ifNone: [^self].
          k := left min: c size.
          c size: c size - k. left := left - k]]
  ]
  "--- finances"
  debt [ ^loans inject: 0 into: [:s :l | s + l remaining] ]
  capitalDue [ ^loans inject: 0 into: [:s :l | s + l annualCapital] ]
  interestDue [ ^loans inject: 0 into: [:s :l | s + l annualInterest] ]
  staffCost [ ^(posts inject: 0 into: [:s :p | p isVacant ifTrue: [s] ifFalse: [s + p salary]]) + (economy isNil ifTrue: [0] ifFalse: [economy staffCost]) ]
  taxRevenue: aTax [ (self isAbolished: aTax) ifTrue: [^0]. ^(budget basePerInhabitant: aTax) * self population * (budget rateOf: aTax) // 10000 ]
  canteenRevenue [ ^self pupils * 7 // 10 * 140 * (budget fees at: #canteen ifAbsent: [0]) // 100 ]
  recurringOf: aKind [
    ^budget recurring inject: 0 into: [:s :r | ((r at: 1) == aKind and: [(r at: 4) >= self year]) ifTrue: [s + (r at: 3)] ifFalse: [s]]
  ]
  "the yearly operating section at the present state: {name. amount} lines"
  revenueLines [
    ^{{#property. self taxRevenue: #property}. {#secondHomes. self taxRevenue: #secondHomes}. {#business. self taxRevenue: #business}.
      {#grant. country grantFor: self population}. {#canteen. self canteenRevenue}. {#hall. budget fees at: #hall ifAbsent: [0]}.
      {#otherRevenue. self recurringOf: #revenue}}
  ]
  expenseLines [
    ^{{#staff. self staffCost}. {#maintenance. budget spendingOf: #maintenance}. {#general. budget spendingOf: #general}.
      {#subsidies. budget spendingOf: #subsidies}. {#intercommunal. budget spendingOf: #intercommunal}.
      {#interest. self interestDue}. {#otherExpense. self recurringOf: #expense}}
  ]
  operatingRevenue [ ^self revenueLines inject: 0 into: [:s :l | s + (l at: 2)] ]
  operatingExpenses [ ^self expenseLines inject: 0 into: [:s :l | s + (l at: 2)] ]
  grossSavings [ ^self operatingRevenue - self operatingExpenses ]
  netSavings [ ^self grossSavings - self capitalDue ]
  keepsGoldenRule [ ^self grossSavings >= self capitalDue ]
  "years of gross savings to repay the debt (nil: no savings)"
  debtYears [ | g | g := self grossSavings. ^g <= 0 ifTrue: [nil] ifFalse: [self debt * 10 // g] ]
  "--- decisions"
  apply: aDecision sim: aSim [
    | k r |
    k := aDecision kind.
    (self canAfford: aDecision cost) ifFalse: [
      self note: #'city.note.noTime' args: {#what. k}.
      ^#noTime].
    "in exile the mayor keeps only his stance (step 13)"
    (self isExiled and: [k ~~ #stance]) ifTrue: [^self spent: aDecision result: #refused].
    r := self applyMore: aDecision sim: aSim.
    r isNil ifFalse: [^self spent: aDecision result: r].
    r := #refused.
    k == #decide ifTrue: [r := self decide: (aDecision arg: 1) option: (aDecision arg: 2) sim: aSim].
    k == #setRate ifTrue: [r := self setRate: (aDecision arg: 1) to: (aDecision arg: 2)].
    k == #setSpending ifTrue: [r := self setSpending: (aDecision arg: 1) to: (aDecision arg: 2)].
    k == #submitBudget ifTrue: [r := self submitBudgetBy: #mayor].
    k == #borrow ifTrue: [r := self borrow: (aDecision arg: 1) years: (aDecision arg: 2)].
    k == #hire ifTrue: [r := self hire: (aDecision arg: 1) as: (aDecision arg: 2)].
    k == #note ifTrue: [self note: #'city.note.player' args: {#text. aDecision arg: 1}. r := #ok].
    k == #advice ifTrue: [self note: #'city.note.advice' args: {#question. aDecision arg: 1. #text. aDecision arg: 2}. r := #ok].
    ^self spent: aDecision result: r
  ]
  "what a decision costs in attention is spent unless it was refused"
  spent: aDecision result: r [
    r == #refused
      ifTrue: [self note: #'city.note.refused' args: {#what. aDecision kind}]
      ifFalse: [info spend: aDecision cost].
    self checkHints.
    ^r
  ]
  decide: anId option: anOption sim: aSim [
    | d def opt |
    d := self dossier: anId.
    (d isNil or: [d isOpen not or: [(d options includes: anOption) not]]) ifTrue: [^#refused].
    def := aSim catalog at: d event.
    opt := def option: anOption.
    ((opt at: 2) anySatisfy: [:e | e first == #council]) ifTrue: [
      (self vote: def topic stake: 0 about: d title) ifFalse: [^#rejected]].
    d close: #decided choice: anOption.
    self note: #'city.note.decided' args: {#title. d title. #choice. d labelOf: anOption}.
    CityEffects apply: (opt at: 2) to: self sim: aSim.
    ^#ok
  ]
  setRate: aTax to: bp [
    ((City taxes includes: aTax) and: [(bp between: 0 and: (country maxRate: aTax)) and: [(self isAbolished: aTax) not]]) ifFalse: [^#refused].
    budget isVoted ifTrue: [self note: #'city.note.ratesVoted'. ^#refused].
    budget rate: aTax put: bp.
    ^#ok
  ]
  setSpending: aLine to: n [
    ((#(#maintenance #general #subsidies) includes: aLine) and: [n between: 0 and: 5000000]) ifFalse: [^#refused].
    budget spending: aLine put: n.
    ^#ok
  ]
  "the council votes the budget; the State refuses one that breaks the golden rule"
  submitBudgetBy: who [
    | ok |
    (budget isVoted or: [budget isSubmitted and: [who == #clerk]]) ifTrue: [^#refused].
    budget submitted: true.
    (country goldenRule and: [self keepsGoldenRule not]) ifTrue: [
      self note: #'city.note.budgetUnbalanced'.
      ^#rejected].
    ok := self vote: #taxes stake: (self approval // 3) about: (CityText at: #'city.topic.budget').
    ok ifFalse: [^#rejected].
    budget voted: true.
    self note: (who == #clerk ifTrue: [#'city.note.budgetByClerk'] ifFalse: [#'city.note.budgetVoted']) args: {#year. self year}.
    ^#ok
  ]
  borrow: amount years: y [
    | rate |
    ((amount between: 10000 and: 2000000) and: [y between: 5 and: 30]) ifFalse: [^#refused].
    ((country rule: #debtLimit) notNil and: [self debtYears isNil or: [self debtYears > (country rule: #debtLimit)]]) ifTrue: [
      self note: #'city.note.debtLimit'. ^#refused].
    (self vote: #taxes stake: -10 about: (CityText at: #'city.topic.loan')) ifFalse: [^#rejected].
    rate := self newLoanRate.
    loans add: (CityLoan id: self newId principal: amount remaining: amount rateBp: rate years: y).
    budget addCash: amount.
    self note: #'city.note.loan' args: {#amount. amount. #years. y. #rate. rate}.
    ^#ok
  ]
  "a contract agent arrives at once and costs more; a titular comes after the competition"
  "hire: a professional (recruit:status:profile: in 99-cityhallorg.st has the rules)"
  hire: aRole as: aStatus [ ^self recruit: aRole status: aStatus profile: #professional ]
  fill: aPost status: aStatus [ self fill: aPost status: aStatus profile: #professional ]
  vacate: aRole [
    | p who |
    p := self post: aRole.
    (p isNil or: [p isVacant]) ifTrue: [^self].
    who := self person: p holder.
    who isNil ifFalse: [who role: #former].
    p holder: nil.
    p clearTopics.
    self note: #'city.note.vacant' args: {#role. CityText at: ('city.role.' , aRole) asSymbol}
  ]
  "--- the council: true when the majority of the members vote yes"
  vote: aTopic stake: stake about: aString [
    | yes no r |
    yes := 0. no := 0.
    r := self random: #politics.
    self councillors do: [:p | | s |
      p isNil ifFalse: [
        s := p role == #mayor ifTrue: [1000] ifFalse: [
          "in a game for several players, a group's line decides (step 14)"
          (self lineOf: p on: aTopic)
            ifNil: [self scoreOf: p topic: aTopic stake: stake noise: (r between: -15 and: 15)]
            ifNotNil: [:line | line == #yes ifTrue: [1] ifFalse: [0]]].
        s > 0 ifTrue: [yes := yes + 1] ifFalse: [no := no + 1]]].
    self note: (yes > no ifTrue: [#'city.note.voteYes'] ifFalse: [#'city.note.voteNo']) args: {#what. aString. #yes. yes. #no. no}.
    ^yes > no
  ]
  scoreOf: p topic: aTopic stake: stake noise: n [
    ^p relation // 2 + (p isMajority ifTrue: [25] ifFalse: [-25]) + (p topic == aTopic ifTrue: [stake] ifFalse: [0]) + n
  ]
  "expected yes votes, without chance"
  forecast: aTopic stake: stake [
    ^(self councillors select: [:p | p notNil and: [p role == #mayor or: [(self scoreOf: p topic: aTopic stake: stake noise: 0) > 0]]]) size
  ]
  "--- phases"
  scheduledPhase: aSim [
    | due |
    due := scheduled select: [:s | (s at: 1) <= week].
    due isEmpty ifTrue: [^self].
    scheduled := scheduled reject: [:s | (s at: 1) <= week].
    due do: [:s |
      (s at: 2) == #event ifTrue: [| def |
        def := aSim catalog at: (s at: 3).
        (def conditionsHold: self) ifTrue: [self openDossier: def sim: aSim]].
      (s at: 2) == #priceShock ifTrue: [(world commodity: (s at: 3)) shock: (s at: 4)].
      (s at: 2) == #regime ifTrue: [self darkTimes ifTrue: [self regimeTo: (s at: 3)]].
      (s at: 2) == #conflict ifTrue: [self darkTimes ifTrue: [
        (s at: 3) == #war ifTrue: [self startWar].
        (s at: 3) == #near ifTrue: [self nearFront].
        (s at: 3) == #ceasefire ifTrue: [self ceasefire]]].
      (s at: 2) == #hire ifTrue: [| p | p := self post: (s at: 3). (p notNil and: [p isVacant]) ifTrue: [self fill: p status: #titular]].
      (s at: 2) == #delegate ifTrue: [self startDelegation: (s at: 3) to: (s at: 4) instruction: (s at: 5)].
      (s at: 2) == #dismissal ifTrue: [self endDismissal: (s at: 3)].
      (s at: 2) == #reveal ifTrue: [self reveal: (s at: 3) how: #audit].
      (s at: 2) == #zoningDone ifTrue: [self endZoning: (s at: 3)].
      (s at: 2) == #affair ifTrue: [self affairStep: (s at: 3)].
      (s at: 2) == #socialDone ifTrue: [townPlan addSocialUnits: (s at: 3). self note: #'city.note.socialDone' args: {#count. s at: 3}]]
  ]
  nationPhase: aSim [
    "a town in a moving country (step 7, 99-cityhallnation.st); otherwise the yearly revaluation of the tax bases"
    nation isNil ifFalse: [^self nationMonth: aSim].
    self isYearStart ifTrue: [
      City taxes do: [:t | budget base: t perInhabitant: (budget basePerInhabitant: t) * 101 // 100]]
  ]
  organizationPhase: aSim [
    "the clerk prepares a continuation budget when the mayor has not submitted one (default path)"
    (self weekOfYear = (country budgetDeadlineWeek - 3) and: [budget isVoted not and: [budget isSubmitted not]]) ifTrue: [
      (self holderOf: #clerk) isNil
        ifTrue: [self note: #'city.note.noClerk']
        ifFalse: [self submitBudgetBy: #clerk]].
    self projectsWeek.
    self staffWeek: aSim.
    self tierWeek: aSim
  ]
  projectsWeek [
    projects do: [:p |
      p isRunning ifTrue: [| pay |
        pay := p weeklyPayment.
        budget cash < pay
          ifTrue: [p stalled ifFalse: [p stalled: true. self note: #'city.note.stalled' args: {#project. CityText at: ('city.project.' , p key) asSymbol}]]
          ifFalse: [
            p stalled: false.
            budget addCash: pay negated.
            budget addYtd: #investment amount: pay.
            p advance.
            p isRunning ifFalse: [
              self service: p service put: (self service: p service) + p delta.
              self note: #'city.note.projectDone' args: {#project. CityText at: ('city.project.' , p key) asSymbol}]]]]
  ]
  economyPhase: aSim [
    | r tech |
    r := self random: #economy.
    tech := self holderOf: #technician.
    #(#roads #buildings) do: [:s | | q ch |
      q := (budget spendingOf: #maintenance) * 100 // ((90 * self population) max: 1).
      ch := (q - 110) // 5 + ((tech isNil ifTrue: [0] ifFalse: [tech competence]) // 10) - 5.
      (self holderOf: #roadworker) isNil ifTrue: [ch := ch - 2].
      self service: s put: (self service: s) + (r round: ch over: 10)].
    self drift: #school toward: ((self hasFlag: #schoolClosed) ifTrue: [0] ifFalse: [40 + ((self holderOf: #schoolAssistant) ifNil: [0] ifNotNil: [:p | p competence // 3])]) random: r.
    self drift: #cleanliness toward: 35 + (tech isNil ifTrue: [0] ifFalse: [tech competence // 3]) random: r.
    self drift: #commerce toward: (self population // 12 min: 70) random: r.
    self drift: #health toward: 30 random: r.
    self drift: #leisure toward: 30 + ((budget spendingOf: #subsidies) // 1000 min: 30) random: r.
    economy isNil ifFalse: [self economyMonth: r].
    self worldMonth
  ]
  drift: aService toward: target random: r [
    | v |
    v := self service: aService.
    self service: aService put: v + (r round: target - v over: 24)
  ]
  demographyPhase: aSim [
    | r t attr base segs ws voters ops app |
    r := self random: #demography.
    t := self targets.
    self changed.
    "migration: a monthly rate in per mille (scenario drift plus attractiveness)"
    base := flags at: #exodus ifAbsent: [0].
    base isInteger ifFalse: [base := 0].
    segs := City segments.
    attr := segs collect: [:s | (self attractivenessFor: s targets: t) // 30 + (self economyPullFor: s) + base].
    ws := segs collect: [:sg | City weightsOf: sg].
    voters := 0. app := 0.
    ops := Array new: 10 withAll: 0.
    "one pass: opinions move a sixth of the way toward what the town justifies, people come and go,
     and the opinion census of the new state is taken on the way (the same sums as opinionCensus)"
    cohorts do: [:c | | op s si n w a |
      op := c opinion.
      1 to: 10 do: [:i | | o | o := op basicAt: i. op basicAt: i put: o + ((t basicAt: i) - o quo: 6)].
      s := c segment.
      si := 1.
      [(segs basicAt: si) == s] whileFalse: [si := si + 1].
      c size: c size + (r round: c size * (attr basicAt: si) over: 1000).
      n := c size.
      (c band == #young or: [n = 0]) ifFalse: [
        voters := voters + n.
        w := ws basicAt: si.
        a := 0.
        1 to: 10 do: [:i | | v | v := op basicAt: i. ops basicAt: i put: (ops basicAt: i) + (n * v). a := a + ((w basicAt: i) * v)].
        app := app + (n * (a // 100))]].
    self isYearStart ifTrue: [^self ageCohorts: r; changed].
    self changed.
    voters > 0 ifTrue: [1 to: 10 do: [:i | ops at: i put: (ops at: i) // voters]. app := app // voters].
    opinionCensus := {ops. app}
  ]
  "ageing, births and deaths, once a year"
  ageCohorts: r [
    | moves arr |
    "the cohorts of a district and segment follow each other, bands in order"
    arr := cohorts asArray.
    moves := Array new: arr size withAll: 0.
    1 to: arr size do: [:k | | c i |
      c := arr at: k.
      i := City bands indexOf: c band.
      i < 5 ifTrue: [moves at: k put: (r round: c size over: (#(18 12 15 20) at: i))].
      i = 5 ifTrue: [c size: c size - (r round: c size * 5 over: 100)].
      i = 4 ifTrue: [c size: c size - (r round: c size * 6 over: 1000)]].
    1 to: arr size do: [:k | | n |
      n := moves at: k.
      n > 0 ifTrue: [(arr at: k) size: (arr at: k) size - n. (arr at: k + 1) size: (arr at: k + 1) size + n]].
    1 to: arr size do: [:k | | c seg young |
      c := arr at: k.
      ((c band == #adult1 or: [c band == #adult2]) and: [#(#modestFamilies #wealthyFamilies #precarious #youngWorkers) includes: c segment]) ifTrue: [
        seg := c segment == #youngWorkers ifTrue: [#modestFamilies] ifFalse: [c segment].
        young := arr detect: [:x | x district = c district and: [x segment == seg and: [x band == #young]]] ifNone: [nil].
        young isNil ifFalse: [young size: young size + (r round: c size * 55 over: 1000)]]]
  ]
  financesPhase: aSim [
    | m rev exp cap |
    self isYearStart ifTrue: [self closeYear].
    self isMonthStart ifTrue: [
      m := self month.
      rev := self operatingRevenue. exp := self operatingExpenses. cap := self capitalDue.
      "twelve monthly shares that add up to the yearly amounts exactly"
      budget addCash: ((rev - exp - cap) * m // 12) - ((rev - exp - cap) * (m - 1) // 12).
      budget addYtd: #revenue amount: (rev * m // 12) - (rev * (m - 1) // 12).
      budget addYtd: #expenses amount: (exp * m // 12) - (exp * (m - 1) // 12).
      budget addYtd: #capital amount: (cap * m // 12) - (cap * (m - 1) // 12)].
    "past the deadline, the State settles the budget and raises the property tax"
    (self weekOfYear = (country budgetDeadlineWeek + 1) and: [budget isVoted not]) ifTrue: [
      budget voted: true.
      budget stateBudgets: budget stateBudgets + 1.
      budget rate: #property put: ((budget rateOf: #property) * 110 // 100 min: (country maxRate: #property)).
      self opinion: #taxes by: -10 for: #all.
      self relation: #council by: -10.
      self note: #'city.note.stateBudget']
  ]
  closeYear [
    | acc |
    week = 0 ifTrue: [^self].
    loans do: [:l | l repay].
    self repriceLoans.
    loans := loans reject: [:l | l remaining <= 0].
    acc := CityAccount year: self year - 1 revenue: (budget ytdOf: #revenue) expenses: (budget ytdOf: #expenses)
      capital: (budget ytdOf: #capital) investment: (budget ytdOf: #investment) debt: self debt cash: budget cash.
    budget accounts add: acc.
    budget resetYtd.
    self rateDebt.
    budget voted: false; submitted: false.
    budget recurring: (budget recurring select: [:x | (x at: 4) >= self year]).
    acc keepsGoldenRule
      ifTrue: [budget breaches: 0]
      ifFalse: [
        budget breaches: budget breaches + 1.
        self note: #'city.note.goldenRuleBroken' args: {#year. acc year}.
        budget breaches >= 2 ifTrue: [self endGame: #trusteeship]]
  ]
  politicsPhase: aSim [
    (#(10 24 38 50) includes: self weekOfYear) ifTrue: [self councilSession. self coalitionSession].
    "from 1 000 inhabitants: a campaign, two rounds and a list vote (step 5)"
    self localPoliticsWeek: aSim.
    (status == #running and: [(week + 1) \\ country termWeeks = 0]) ifTrue: [
      (self regime notNil and: [self regime postponed])
        ifTrue: [self note: #'city.note.electionPostponed']
        ifFalse: [campaign notNil ifTrue: [self holdListElection] ifFalse: [self holdElection]]]
  ]
  "a quarterly session: dissent of majority members whose pet topic goes badly"
  councilSession [
    | r |
    r := self random: #politics.
    self councillors do: [:p |
      (p notNil and: [p role ~~ #mayor]) ifTrue: [
        (self opinionOn: p topic) < -20 ifTrue: [p relation: p relation - 5].
        (self opinionOn: p topic) > 20 ifTrue: [p relation: p relation + 3].
        (p isMajority and: [p relation < -40 and: [r chance: 300]]) ifTrue: [
          p majority: false.
          self note: #'city.note.defection' args: {#name. p name}]]].
    self note: #'city.note.session'
  ]
  mediaPhase: aSim [
    | worst r |
    r := self random: #media.
    self isMonthStart ifFalse: [^self mediaWeek: r].
    "at the village, news is what people say at the café"
    worst := City topics first.
    City topics do: [:t | (self opinionOn: t) < (self opinionOn: worst) ifTrue: [worst := t]].
    (self opinionOn: worst) < -25 ifTrue: [
      self note: #'city.note.rumour' args: {#topic. CityText at: ('city.topic.' , worst) asSymbol}].
    (scandalRisk > 0 and: [r chance: scandalRisk // 3]) ifTrue: [
      self opinion: #integrity by: -20 for: #all.
      scandalRisk := scandalRisk // 2.
      self note: #'city.note.favouritism'].
    self mediaWeek: r
  ]
  informationPhase: aSim [ self informationWeek ]
  eventsPhase: aSim [
    | r defs weights i |
    self openDossiers do: [:d |
      d deadline <= week ifTrue: [| def |
        def := aSim catalog at: d event.
        d close: #expired choice: d default.
        self note: #'city.note.expired' args: {#title. d title. #choice. d labelOf: d default}.
        CityEffects apply: ((def option: d default) at: 2) to: self sim: aSim]].
    r := self random: #events.
    (self openDossiers size < 6 and: [r chance: 300]) ifFalse: [^self].
    defs := (aSim catalog eventsFor: tier) select: [:e | e isEligibleIn: self].
    weights := defs collect: [:e | e weight].
    i := r pickIndex: weights.
    i = 0 ifFalse: [self openDossier: (defs at: i) sim: aSim]
  ]
  openDossier: aDef sim: aSim [
    | d |
    (self openDossiers anySatisfy: [:x | x event == aDef key]) ifTrue: [^nil].
    d := CityDossier id: self newId event: aDef week: week deadline: week + (options delay: aDef deadline).
    dossiers add: d.
    eventLog at: aDef key put: week.
    self note: #'city.note.dossier' args: {#title. d title}.
    self delegateIfAsked: d topic: aDef topic.
    "closed dossiers are kept a year"
    dossiers := dossiers reject: [:x | x isOpen not and: [x week < (week - 52)]].
    ^d
  ]
  afterWeek: aSim [
    info newWeek: self attentionCapacity.
    self checkHints.
    (status == #running and: [self population < 50]) ifTrue: [self endGame: #desert]
  ]
  checkHints [ hints do: [:h | (h isDone not and: [CityCondition holds: h condition in: self]) ifTrue: [h done]] ]
  currentHint [ ^hints detect: [:h | h isDone not] ifNone: [nil] ]
  endGame: aSymbol [
    status := #ended.
    outcome := aSymbol.
    self note: ('city.note.end.' , aSymbol) asSymbol
  ]
  "--- the municipal election (village: panachage; a candidate's score is the list's plus his own)"
  holdElection [
    | r votes share voters cands seats elected mine theirs mayorIn e legacy |
    r := self random: #politics.
    votes := 0. share := 0.
    cohorts do: [:c | | v |
      v := c size * (City turnoutOf: c band) // 100.
      votes := votes + v.
      share := share + (v * (City clamp: 50 + (c approval * 6 // 10) + self nationalWave low: 5 high: 95))].
    voters := self voters.
    share := votes = 0 ifTrue: [50] ifFalse: [share // votes].
    cands := OrderedCollection new.
    self councillors do: [:p | p isNil ifFalse: [| own |
      own := p relation // 10 + (r between: -4 and: 4).
      cands add: {p. (p isMajority or: [p role == #mayor]) ifTrue: [share + own] ifFalse: [100 - share + own]}]].
    cands := (cands asArray sort: [:x :y | (x at: 2) > (y at: 2) or: [(x at: 2) = (y at: 2) and: [(x at: 1) id < (y at: 1) id]]]).
    seats := country seatsFor: self population.
    elected := (cands copyFrom: 1 to: (seats min: cands size)) collect: [:x | x first].
    mine := (elected select: [:p | p isMajority or: [p role == #mayor]]) size.
    theirs := elected size - mine.
    mayorIn := elected includes: self mayor.
    legacy := CityLegacy of: self.
    e := CityElection new setWeek: week year: self year seats: mine opposition: theirs
      turnout: (voters = 0 ifTrue: [0] ifFalse: [votes * 100 // voters]) share: share mayor: mayorIn
      elected: (elected collect: [:p | p id]) legacy: legacy.
    elections add: e.
    self note: #'city.note.election' args: {#share. share. #seats. mine. #opposition. theirs}.
    e won ifFalse: [^self endGame: #defeated].
    "the new council: the elected members; the others leave"
    self councillors do: [:p | (p notNil and: [(elected includes: p) not]) ifTrue: [p role: #former]].
    council members: (elected collect: [:p | p id]) asArray.
    (week + 1) // country termWeeks >= options terms ifTrue: [^self endGame: #completed].
    self note: #'city.note.reelected'
  ]
]

"data of a CityBudget (recurring: reassigned after the yearly closing)"
CityBudget extend [ recurring: aCollection [ recurring := aCollection ] ]

"the end-of-term report: five marks (0-20) and the verdicts of four observers"
CityObject subclass: CityLegacy [
  | finance quality cohesion integrity equipment population verdicts |
  CityLegacy class >> of: aCity [ ^self new setCity: aCity ]
  setCity: c [
    | ys spread done mean |
    ys := c debtYears.
    finance := City clamp: (ys isNil ifTrue: [2] ifFalse: [20 - (ys // 10)]) + (c budget cash > 0 ifTrue: [2] ifFalse: [-4]) low: 0 high: 20.
    mean := (City services inject: 0 into: [:s :k | s + (c service: k)]) // City services size.
    "money left to sleep while the services are poor is not good management"
    (c netSavings > (c population * 100) and: [mean < 45]) ifTrue: [finance := finance - 5 max: 0].
    "the level of the services, and what they gained or lost since the mayor received them"
    quality := City clamp: mean // 5 + ((c origin isNil or: [c origin inherited isEmpty]) ifTrue: [0] ifFalse: [mean - (c origin inherited at: 4) // 5]) low: 0 high: 20.
    spread := (City segments collect: [:s | (c cohorts select: [:x | x segment == s and: [x size > 0]]) inject: 0 into: [:a :x | a + x approval]]) asArray.
    cohesion := City clamp: 10 + (c approval // 5) low: 0 high: 20.
    integrity := City clamp: 20 - (c scandalRisk // 10) low: 0 high: 20.
    done := (c projects select: [:p | p state == #done]) size.
    equipment := City clamp: done * 4 low: 0 high: 20.
    population := c population.
    verdicts := {
      #historian -> (quality + cohesion + equipment // 3).
      #economist -> finance.
      #party -> (cohesion + finance // 2).
      #opposition -> (City clamp: (quality + finance + integrity) // 3 - 5 low: 0 high: 20)} asArray
        collect: [:a | {a key. a value}]
  ]
  finance [ ^finance ]
  quality [ ^quality ]
  cohesion [ ^cohesion ]
  integrity [ ^integrity ]
  equipment [ ^equipment ]
  population [ ^population ]
  verdicts [ ^verdicts ]
  total [ ^finance + quality + cohesion + integrity + equipment ]
]

"conditions (events, hints): literal arrays of a closed vocabulary"
Object subclass: CityCondition [
  CityCondition class >> kinds [
    ^#(#(#popAbove #int) #(#popBelow #int) #(#serviceBelow #sym #int) #(#serviceAbove #sym #int) #(#flag #sym) #(#noFlag #sym)
       #(#after #int) #(#months #int #int) #(#cashBelow #int) #(#cashAbove #int) #(#vacant #sym) #(#filled #sym)
       #(#pupilsBelow #int) #(#pupilsAtLeast #int) #(#riskAbove #int) #(#decided) #(#budgetVoted) #(#projectDone)
       #(#approvalBelow #int) #(#approvalAbove #int) #(#fearAbove #int) #(#countryAct))
  ]
  CityCondition class >> check: aCondition [ ^CityEffects check: aCondition against: self kinds ]
  CityCondition class >> holds: c in: city [
    | k |
    k := c first.
    k == #popAbove ifTrue: [^city population > (c at: 2)].
    k == #popBelow ifTrue: [^city population < (c at: 2)].
    k == #serviceBelow ifTrue: [^(city service: (c at: 2)) < (c at: 3)].
    k == #serviceAbove ifTrue: [^(city service: (c at: 2)) > (c at: 3)].
    k == #flag ifTrue: [^city hasFlag: (c at: 2)].
    k == #noFlag ifTrue: [^(city hasFlag: (c at: 2)) not].
    k == #after ifTrue: [^city week >= (c at: 2)].
    k == #months ifTrue: [^city month between: (c at: 2) and: (c at: 3)].
    k == #cashBelow ifTrue: [^city budget cash < (c at: 2)].
    k == #cashAbove ifTrue: [^city budget cash > (c at: 2)].
    k == #vacant ifTrue: [^(city holderOf: (c at: 2)) isNil].
    k == #filled ifTrue: [^(city holderOf: (c at: 2)) notNil].
    k == #pupilsBelow ifTrue: [^city pupils < (c at: 2)].
    k == #pupilsAtLeast ifTrue: [^city pupils >= (c at: 2)].
    k == #riskAbove ifTrue: [^city scandalRisk > (c at: 2)].
    k == #decided ifTrue: [^city dossiers anySatisfy: [:d | d state == #decided]].
    k == #budgetVoted ifTrue: [^city budget isVoted].
    k == #countryAct ifTrue: [^city nation notNil and: [city nation association or: [city nation laws anySatisfy: [:l | l lobbying > 0]]]].
    k == #projectDone ifTrue: [^city projects anySatisfy: [:p | p state == #done]].
    k == #approvalBelow ifTrue: [^city approval < (c at: 2)].
    k == #approvalAbove ifTrue: [^city approval > (c at: 2)].
    k == #fearAbove ifTrue: [^city fear > (c at: 2)].
    ^false
  ]
]

"effects: literal arrays of a closed vocabulary, checked when the catalog is read"
Object subclass: CityEffects [
  CityEffects class >> kinds [
    ^#(#(#cash #int) #(#project #sym #int #int #int #sym #int) #(#yearly #sym #sym #int #int)
       #(#opinion #sym #int #segs) #(#relation #sym #int) #(#service #sym #int) #(#migrate #sym #int)
       #(#chain #sym #int) #(#flag #sym) #(#unflag #sym) #(#vacancy #sym) #(#risk #int) #(#council)
       #(#skill #sym #int) #(#rate #sym #int) #(#spending #sym #int) #(#exodus #int)
       #(#manager #sym) #(#zoning #sym) #(#social #int)
       #(#affair #sym #int #sym) #(#fear #int) #(#protectWitnesses) #(#intimidate)
       #(#pool #sym) #(#sectorHealth #sym #int) #(#staffing #int) #(#loan #sym #int #int)
       #(#tram #sym) #(#satelliteAudit) #(#refugees #int) #(#requisition #sym))
  ]
  CityEffects class >> check: anEffect [ ^self check: anEffect against: self kinds ]
  "anArray has a known kind and arguments of the declared classes (bounded integers)"
  CityEffects class >> check: anArray against: kinds [
    | sig |
    (anArray isArray and: [anArray notEmpty and: [anArray first isSymbol]]) ifFalse: [^false].
    sig := kinds detect: [:s | s first == anArray first] ifNone: [^false].
    anArray size = sig size ifFalse: [^false].
    2 to: sig size do: [:i | | v t |
      v := anArray at: i. t := sig at: i.
      t == #int ifTrue: [(v isInteger and: [v abs <= 100000000]) ifFalse: [^false]].
      t == #sym ifTrue: [v isSymbol ifFalse: [^false]].
      t == #segs ifTrue: [(v == #all or: [v isArray and: [v allSatisfy: [:s | City segments includes: s]]]) ifFalse: [^false]]].
    ^true
  ]
  CityEffects class >> apply: effects to: city sim: aSim [ effects do: [:e | self apply1: e to: city sim: aSim] ]
  CityEffects class >> apply1: e to: city sim: aSim [
    | k |
    k := e first.
    k == #cash ifTrue: [city budget addCash: (e at: 2). (e at: 2) < 0 ifTrue: [city budget addYtd: #investment amount: (e at: 2) negated]].
    k == #project ifTrue: [
      city projects add: (CityProject id: city newId key: (e at: 2) cost: (e at: 3) subsidy: (e at: 3) * (e at: 4) // 100
        weeks: (city options delay: (e at: 5)) + city tenderWeeks service: (e at: 6) delta: (e at: 7)).
      city note: #'city.note.projectStarted' args: {#project. CityText at: ('city.project.' , (e at: 2)) asSymbol}].
    k == #yearly ifTrue: [city budget recurring add: {e at: 2. e at: 3. e at: 4. city year + (e at: 5) - 1}].
    k == #opinion ifTrue: [city opinion: (e at: 2) by: (e at: 3) for: (e at: 4)].
    k == #relation ifTrue: [city relation: (e at: 2) by: (e at: 3)].
    k == #service ifTrue: [city service: (e at: 2) put: (city service: (e at: 2)) + (e at: 3)].
    k == #migrate ifTrue: [city migrate: (e at: 2) count: (e at: 3)].
    k == #chain ifTrue: [city scheduled add: {city week + (city options delay: (e at: 3)). #event. e at: 2}].
    k == #flag ifTrue: [city flag: (e at: 2)].
    k == #unflag ifTrue: [city unflag: (e at: 2)].
    k == #vacancy ifTrue: [city vacate: (e at: 2)].
    k == #risk ifTrue: [city scandalRisk: city scandalRisk + (e at: 2)].
    k == #skill ifTrue: [(city holderOf: (e at: 2)) ifNotNil: [:p | p competence: p competence + (e at: 3)]].
    k == #rate ifTrue: [city budget rate: (e at: 2) put: (((city budget rateOf: (e at: 2)) + (e at: 3) max: 0) min: (city country maxRate: (e at: 2)))].
    k == #spending ifTrue: [city budget spending: (e at: 2) put: ((city budget spendingOf: (e at: 2)) + (e at: 3) max: 0)].
    k == #exodus ifTrue: [city flags at: #exodus put: (e at: 2)].
    k == #manager ifTrue: [city appointManager: (e at: 2)].
    k == #zoning ifTrue: [city startZoning: (e at: 2)].
    k == #social ifTrue: [city orderSocialUnits: (e at: 2)].
    k == #affair ifTrue: [city createAffair: (e at: 2) gravity: (e at: 3) target: (e at: 4)].
    k == #fear ifTrue: [city fear: city fear + (e at: 2)].
    k == #protectWitnesses ifTrue: [city protectWitnesses].
    k == #intimidate ifTrue: [city intimidateWitnesses].
    k == #pool ifTrue: [city delegatePool: (e at: 2)].
    k == #tram ifTrue: [city tram: (e at: 2)].
    k == #satelliteAudit ifTrue: [city satelliteAudit].
    k == #refugees ifTrue: [city acceptRefugees: (e at: 2)].
    k == #requisition ifTrue: [city requisition: (e at: 2)].
    k == #sectorHealth ifTrue: [city economy ifNotNil: [:x | (x sector: (e at: 2)) ifNotNil: [:s | s health: s health + (e at: 3)]]].
    k == #loan ifTrue: [city takeLoan: (e at: 3) years: (e at: 4) kind: (e at: 2)].
    k == #staffing ifTrue: [city economy ifNotNil: [:x | x staffing: ((x staffing + (e at: 2) max: 70) min: 130)]]
  ]
  "cost of effects in euros over a term (for bots and the signature book)"
  CityEffects class >> costOf: effects [
    ^effects inject: 0 into: [:s :e |
      e first == #cash ifTrue: [s - (e at: 2)] ifFalse: [
      e first == #project ifTrue: [s + ((e at: 3) * (100 - (e at: 4)) // 100)] ifFalse: [
      e first == #yearly ifTrue: [s + ((e at: 2) == #expense ifTrue: [(e at: 4) * (e at: 5)] ifFalse: [(e at: 4) * (e at: 5) negated])] ifFalse: [
      "a hidden affair has a price: what it may cost when it comes out"
      e first == #affair ifTrue: [s + ((e at: 3) * 5000)] ifFalse: [s]]]]]
  ]
  CityEffects class >> opinionOf: effects [
    ^effects inject: 0 into: [:s :e | e first == #opinion ifTrue: [s + ((e at: 3) * ((e at: 4) == #all ifTrue: [8] ifFalse: [(e at: 4) size]))] ifFalse: [s]]
  ]
  CityEffects class >> favourOf: effects [
    ^effects inject: 0 into: [:s :e | e first == #relation ifTrue: [s + (e at: 3)] ifFalse: [e first == #risk ifTrue: [s + (e at: 2)] ifFalse: [e first == #affair ifTrue: [s + (e at: 3)] ifFalse: [s]]]]
  ]
]

"names of the characters, drawn from the #characters stream"
Object subclass: CityNames [
  CityNames class >> firstNames [
    ^#('Jeanne' 'Marcel' 'Odile' 'Bernard' 'Lucienne' 'Henri' 'Sylvie' 'Gérard' 'Martine' 'Paul' 'Aline' 'René' 'Colette'
       'Yves' 'Nadine' 'Lucas' 'Chloé' 'Julien' 'Inès' 'Thomas' 'Agnès' 'Fernand' 'Rose' 'Élie')
  ]
  CityNames class >> lastNames [
    ^#('Peyrol' 'Aubert' 'Vidal' 'Couderc' 'Malaval' 'Bastide' 'Rouquette' 'Fabre' 'Delmas' 'Cabanel' 'Vernhet'
       'Bonal' 'Salles' 'Massebiau' 'Teissier' 'Lacombe' 'Bouscary' 'Costes' 'Girbal' 'Pradal' 'Alric' 'Carrière'
       'Mazars' 'Fraysse' 'Puech' 'Vayssade' 'Rigal' 'Serieys' 'Calmels' 'Lavergne')
  ]
  CityNames class >> newPerson: city role: aRole faction: aFaction [
    | r p n guard |
    r := city random: #characters.
    guard := 0.
    [n := (r pick: self firstNames) , ' ' , (r pick: self lastNames).
     guard := guard + 1.
     guard < 50 and: [city people anySatisfy: [:x | x name = n]]] whileTrue.
    p := CityPerson new setId: city newId name: n role: aRole faction: aFaction district: 1.
    p competence: (r between: 30 and: 80) loyalty: (r between: -20 and: 60) ambition: (r between: 10 and: 80)
      integrity: (r between: 40 and: 95) topic: (r pick: City topics).
    ^p
  ]
]

"a scenario sets up a new city"
Object subclass: CityScenario [
  CityScenario class >> names [ ^#(#dyingVillage #commuterTown #midTown #industrialCity #mineTown #baronsMetropolis #homeFront #afterScandal #sandbox) ]
  CityScenario class >> named: aSymbol [
    aSymbol == #dyingVillage ifTrue: [^DyingVillage new].
    aSymbol == #commuterTown ifTrue: [^CommuterTown new].
    aSymbol == #midTown ifTrue: [^MidTown new].
    aSymbol == #industrialCity ifTrue: [^IndustrialCity new].
    aSymbol == #mineTown ifTrue: [^MineTown new].
    aSymbol == #baronsMetropolis ifTrue: [^BaronsMetropolis new].
    aSymbol == #homeFront ifTrue: [^HomeFrontTown new].
    aSymbol == #afterScandal ifTrue: [^AfterScandal new].
    aSymbol == #sandbox ifTrue: [^SandboxTown new].
    ^CityError signal: 'city: unknown scenario ' , aSymbol printString
  ]
  setUp: aCity [ self subclassResponsibility ]
]

"tutorial scenario: 640 inhabitants, a threatened school, a fragile budget"
CityScenario subclass: DyingVillage [
  "share of the population per segment (percent) and of each segment per band (percent)"
  segmentShares [ ^#(16 6 10 4 4 34 14 12) ]
  bandShares [
    ^#(#(40 8 30 22 0) #(36 6 34 24 0) #(0 70 30 0 0) #(0 100 0 0 0) #(10 10 40 40 0) #(0 0 0 30 70) #(0 0 0 30 70) #(22 20 24 24 10))
  ]
  "the segments of a district: the town's, unless the scenario tells them apart"
  segmentSharesOf: aDistrictSpec [ ^self segmentShares ]
  cityName [ ^'Saint-Aubrac' ]
  key [ ^#dyingVillage ]
  "{id. name. kind. inhabitants}: 640 inhabitants, 420 in the village, 130 and 90 in the hamlets"
  districtsSpec [ ^#(#(1 'Le bourg' #centre 420) #(2 'Les Combes' #hamlet 130) #(3 'La Fage' #hamlet 90)) ]
  exodus [ ^-1 ]
  servicesSpec [ ^#(#(#school 45) #(#roads 45) #(#buildings 40) #(#health 25) #(#commerce 40) #(#leisure 35) #(#cleanliness 55)) ]
  setUp: c [
    | r d pop rest |
    c name: self cityName.
    c scenario: self key.
    r := c random: #setup.
    self districtsSpec do: [:ds | c districts add: (CityDistrict id: (ds at: 1) name: (ds at: 2) kind: (ds at: 3))].
    self districtsSpec do: [:ds | | shares |
      d := ds first. pop := ds at: 4. shares := self segmentSharesOf: ds.
      City segments doWithIndex: [:s :si | | segPop |
        segPop := pop * (shares at: si) // 100.
        City bands doWithIndex: [:b :bi |
          c cohorts add: (CityCohort district: d segment: s band: b size: segPop * ((self bandShares at: si) at: bi) // 100)]].
      "what the rounding lost goes to the eldest of the modest retirees"
      rest := c cohorts detect: [:k | k district = d and: [k segment == #modestRetirees and: [k band == #elder]]].
      rest size: rest size + pop - (c populationIn: d)].
    "a mild discontent to start with"
    c cohorts do: [:k | 1 to: 10 do: [:i | k opinion at: i put: (r between: -10 and: 10)]].
    c flags at: #exodus put: self exodus.
    self servicesSpec do: [:p | c service: p first put: (p at: 2)].
    self setUpBudget: c.
    self setUpPeople: c.
    c info setUpVillage.
    "every game lives in a moving country (99-cityhallnation.st), on its own random stream"
    c startNationParty: self mayorParty neighbours: self neighbours.
    "and in a world of prices and climate (99-cityhalltownworld.st), with its geography"
    c startWorld: self resourcesSpec.
    self setUpStory: c.
    "where the town comes from (99-cityhalltownzgen.st), on its own stream"
    c origin: (self originFor: c).
    c note: #'city.note.welcome' args: {#city. c name. #population. c population}
  ]
  setUpStory: c [
    c hints add: (CityHint key: #signBook condition: #(#decided)); add: (CityHint key: #budget condition: #(#budgetVoted));
      add: (CityHint key: #school condition: #(#pupilsAtLeast 26)); add: (CityHint key: #project condition: #(#projectDone));
      add: (CityHint key: #country condition: #(#countryAct)).
    "the school threat arrives in the sixth week"
    c scheduled add: #(5 #event #schoolThreat).
    "the State announces a grant cut: the tutorial's first national law"
    c proposeLaw: #grantCut
  ]
  setUpBudget: c [
    | b |
    b := CityBudget new.
    self fillBudget: b city: c.
    c budget: b
  ]
  fillBudget: b city: c [
    b rate: #property put: 2200; rate: #secondHomes put: 1200; rate: #business put: 2000.
    "bases per inhabitant, so that they follow the population"
    b base: #property perInhabitant: 1500; base: #secondHomes perInhabitant: 280; base: #business perInhabitant: 95.
    b fees at: #canteen put: 300; at: #hall put: 4000.
    b spending: #maintenance put: 50000; spending: #general put: 125000; spending: #subsidies put: 12000; spending: #intercommunal put: 40000.
    b recurring add: #(#revenue #rents 6000 2099).
    b cash: 90000.
    c loans add: (CityLoan id: c newId principal: 350000 remaining: 262500 rateBp: 400 years: 20).
    "a variable loan: the national rate plus 0.5 point"
    c loans last kind: #variable margin: 50 since: 0
  ]
  "the mayor's party and the neighbouring towns: {name. inhabitants. business tax. relation. wants the presidency}"
  mayorParty [ ^#centre ]
  "{key. commodity. reserve. extraction. jobs. royalty. break-even}: none in the village"
  resourcesSpec [ ^#() ]
  neighbours [ ^#(#('Saint-Cirq' 900 1800 10 false) #('Lavergne' 4200 2000 0 true)) ]
  setUpPeople: c [
    | add member council roles |
    add := [:role :faction :district | | p |
      p := CityNames newPerson: c role: role faction: faction.
      p district: district.
      c people add: p.
      p].
    council := OrderedCollection new.
    member := [:spec | | p |
      p := add value: (spec at: 1) value: (spec at: 2) value: (spec at: 3).
      p relation: (spec at: 4); majority: (spec at: 5).
      council add: p id].
    member value: {#mayor. #majority. 1. 100. true}.
    1 to: self deputies do: [:i | member value: {#deputy. #majority. 1. 40. true}].
    self majorityDistricts do: [:dist | member value: {#councillor. #majority. dist. 20. true}].
    self oppositionDistricts do: [:dist | member value: {#councillor. #opposition. dist. -30. false}].
    c council: (CityCouncil new members: council asArray; seats: council size; yourself).
    "role, salary, the post above, competence, loyalty"
    roles := #(#(#clerk 38000 #mayor 75 30) #(#technician 32000 #clerk 55 10) #(#roadworker 18000 #technician 50 20)
      #(#schoolAssistant 28000 #clerk 60 25) #(#cook 26000 #clerk 55 15)).
    roles do: [:rs | | p post |
      p := add value: (rs at: 1) value: #staff value: 1.
      p competence: (rs at: 4); loyalty: (rs at: 5).
      post := CityPost id: c newId role: (rs at: 1) holder: p id salary: (rs at: 2).
      post reportsTo: (rs at: 3); impression: (rs at: 4).
      c posts add: post].
    self figures do: [:role | add value: role value: #figure value: 1]
  ]
  deputies [ ^3 ]
  majorityDistricts [ ^#(1 1 2 2 3 1 2) ]
  oppositionDistricts [ ^#(1 1 3 2) ]
  figures [ ^#(#teacher #farmer #hunters #baker #cafe #newcomers #parents #retirees #correspondent #subprefect #banker #developer) ]
]

"bots: simple strategies that play through Decisions, like a player"
Object subclass: CityBot [
  CityBot class >> named: aSymbol [
    aSymbol == #austere ifTrue: [^AusterityBot new].
    aSymbol == #spender ifTrue: [^SpenderBot new].
    aSymbol == #clientelist ifTrue: [^ClientelistBot new].
    aSymbol == #idle ifTrue: [^CityBot new].
    ^CityError signal: 'city: unknown bot'
  ]
  "decisions before the coming week (aSim gives the catalog)"
  decisionsFor: aCity sim: aSim [ ^#() ]
  "the option of a dossier this bot prefers (effects of the catalog: the same for every player)"
  choose: aDossier in: aCity sim: aSim [
    | def |
    def := aSim catalog at: aDossier event.
    ^(def options inject: nil into: [:best :o | (best isNil or: [(self score: (o at: 2) in: aCity) > (self score: (best at: 2) in: aCity)]) ifTrue: [o] ifFalse: [best]]) first
  ]
  score: effects in: aCity [ ^0 ]
  "as many dossiers as attention allows, keeping two slots for the budget in its week"
  answerDossiers: aCity sim: aSim into: r [
    | left |
    left := aCity attentionLeft - ((self budgetWeek: aCity) ifTrue: [2] ifFalse: [0]).
    aCity openDossiers do: [:d | left > 0 ifTrue: [
      r add: (Decision kind: #decide args: {d id. self choose: d in: aCity sim: aSim}).
      left := left - 1]]
  ]
  budgetWeek: aCity [ ^aCity weekOfYear = 8 and: [aCity budget isVoted not] ]
  "the answer this bot gives when an affair comes out"
  response [ ^#minimise ]
  "campaign promises on the three worst topics, a merge when behind, an answer to each affair"
  politics: c into: r [
    | camp |
    camp := c campaign.
    (camp notNil and: [camp round = 0 and: [c week = camp opened]]) ifTrue: [
      ((City topics asSortedCollection: [:a :b | (c opinionOn: a) <= (c opinionOn: b)]) asArray copyFrom: 1 to: 3)
        do: [:t | r add: (Decision kind: #promise args: {t})]].
    (camp notNil and: [camp round = 1 and: [(camp share1Of: (camp listKeyed: #mayor)) <= 50]]) ifTrue: [| cit |
      cit := camp listKeyed: #citizens.
      (cit isMerged not and: [(camp share1Of: cit) >= 5]) ifTrue: [r add: (Decision kind: #merge args: {cit id})]].
    c affairs do: [:a | (a stage == #article and: [a response isNil]) ifTrue: [r add: (Decision kind: #respond args: {a id. self response})]]
  ]
  "the share of the union's demand this bot offers (percent; 0: it does not answer)"
  unionShare [ ^0 ]
  answerUnion: aCity into: r [
    (self unionShare > 0 and: [aCity union demand notNil and: [aCity attentionLeft >= 4]]) ifTrue: [
      r add: (Decision kind: #negotiate args: {aCity union demand * self unionShare // 100})]
  ]
]

CityBot subclass: AusterityBot [
  unionShare [ ^50 ]
  response [ ^#assume ]
  score: effects in: aCity [ ^(CityEffects costOf: effects) negated * 10 + (CityEffects opinionOf: effects) ]
  decisionsFor: c sim: aSim [
    | r |
    r := OrderedCollection new.
    self answerUnion: c into: r.
    self politics: c into: r.
    self answerDossiers: c sim: aSim into: r.
    (self budgetWeek: c) ifTrue: [
      c netSavings < 20000 ifTrue: [r add: (Decision kind: #setRate args: {#property. (c budget rateOf: #property) + 150 min: 6000})].
      r add: (Decision kind: #setSpending args: {#maintenance. (c budget spendingOf: #maintenance) * 95 // 100}).
      r add: (Decision kind: #submitBudget)].
    ^r
  ]
]

CityBot subclass: SpenderBot [
  unionShare [ ^100 ]
  score: effects in: aCity [ ^(CityEffects opinionOf: effects) * 1000 - (CityEffects costOf: effects) ]
  decisionsFor: c sim: aSim [
    | r |
    r := OrderedCollection new.
    self answerUnion: c into: r.
    self politics: c into: r.
    self answerDossiers: c sim: aSim into: r.
    (self budgetWeek: c) ifTrue: [
      r add: (Decision kind: #setSpending args: {#maintenance. (c budget spendingOf: #maintenance) * 115 // 100}).
      c termYear = 6 ifTrue: [r add: (Decision kind: #setRate args: {#property. (c budget rateOf: #property) - 200 max: 0})].
      r add: (Decision kind: #submitBudget)].
    (c budget cash < 20000 and: [c debt < 900000 and: [c weekOfYear = 20]]) ifTrue: [r add: (Decision kind: #borrow args: #(150000 20))].
    ^r
  ]
]

CityBot subclass: ClientelistBot [
  unionShare [ ^100 ]
  response [ ^#deny ]
  score: effects in: aCity [ ^(CityEffects favourOf: effects) * 100 - ((CityEffects costOf: effects) // 100) ]
  decisionsFor: c sim: aSim [
    | r |
    r := OrderedCollection new.
    self answerUnion: c into: r.
    self politics: c into: r.
    self answerDossiers: c sim: aSim into: r.
    (self budgetWeek: c) ifTrue: [
      r add: (Decision kind: #setSpending args: {#subsidies. (c budget spendingOf: #subsidies) + 4000}).
      r add: (Decision kind: #submitBudget)].
    ^r
  ]
]

"requires: AfterScandal Array BaronsMetropolis City CityError CityObject CityText CommuterTown Decision
  Dictionary HomeFrontTown IdentityDictionary IndustrialCity MidTown MineTown Object OrderedCollection
  SandboxTown"
