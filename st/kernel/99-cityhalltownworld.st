"City Hall (epic #734), step 10: resources and the world.
 - CityWorld, stepped every month on its own random stream (#world): commodity prices (CityCommodity:
   a bounded walk with a trend, noise, a slow pull back toward 100 and shocks), a climate trend that
   makes summer droughts more frequent year after year, and rare sanctions that cut freight and raise
   energy for a year. Every game has a world; its prices move whether or not the town has resources.
 - Resources (CityResource) come from the scenario's geography: a mine, a port, water, energy,
   farmland, a forest. Each pays the town a royalty that follows its commodity's price and gives
   jobs (counted with the local sectors). A mine has a reserve that falls with extraction and is
   announced with an uncertainty that narrows as it runs out; below its break-even price for six
   months the company closes it. Droughts hit water, farmland and forests.
 - Reconversion: when the mine closes or runs out, the mayor chooses a strategy: an industrial zone
   (dear, slow, then many jobs), heritage tourism (cheap, modest), or keeping the mine open with a
   subsidy while the price is low (jobs kept, cash drained; useless once the reserve is gone).
 - The mine town: 22 000 inhabitants, a copper mine fifteen years from exhaustion, a world price
   that falls the second year."

"a commodity: a price index (100 at the start) that walks with a trend and shocks"
CityObject subclass: CityCommodity [
  | key price trend vol |
  CityCommodity class >> keys [ ^#(#copper #energy #grain #timber #freight) ]
  "{key. trend (per mille a month). noise}"
  CityCommodity class >> specs [ ^#(#(#copper 0 6) #(#energy 1 4) #(#grain 0 3) #(#timber 0 2) #(#freight 0 3)) ]
  CityCommodity class >> key: k trend: t vol: v [ ^self new setKey: k trend: t vol: v ]
  setKey: k trend: t vol: v [ key := k. price := 100. trend := t. vol := v ]
  dataLoaded [ self check: ((self class keys includes: key) and: [price isInteger and: [price between: 15 and: 400]]) ]
  key [ ^key ]
  price [ ^price ]
  price: n [ price := (n max: 15) min: 400 ]
  trend [ ^trend ]
  month: r [ self price: price + (price * trend // 1000) + (r between: vol negated and: vol) + (100 - price // 24) ]
  shock: pct [ self price: price * (100 + pct) // 100 ]
]

"a resource of the town's geography"
CityObject subclass: CityResource [
  | key commodity reserve extraction jobs royalty breakEven state below subsidised |
  CityResource class >> keys [ ^#(#mine #port #water #energy #farmland #forest) ]
  "{key. commodity. reserve (kt, nil: renewable). extraction a month. jobs. royalty a month at price 100. break-even price}"
  CityResource class >> fromSpec: a [ ^self new setSpec: a ]
  setSpec: a [
    key := a at: 1. commodity := a at: 2. reserve := a at: 3. extraction := a at: 4. jobs := a at: 5. royalty := a at: 6.
    breakEven := a at: 7. state := #active. below := 0. subsidised := false
  ]
  dataLoaded [
    self check: ((self class keys includes: key) and: [(#(#active #closed #depleted) includes: state) and: [jobs isInteger and: [royalty isInteger]]])
  ]
  key [ ^key ]
  commodity [ ^commodity ]
  reserve [ ^reserve ]
  reserve: n [ reserve := n max: 0 ]
  extraction [ ^extraction ]
  jobs [ ^state == #active ifTrue: [jobs] ifFalse: [0] ]
  nominalJobs [ ^jobs ]
  royalty [ ^royalty ]
  breakEven [ ^breakEven ]
  state [ ^state ]
  state: aSymbol [ state := aSymbol ]
  isActive [ ^state == #active ]
  below [ ^below ]
  below: n [ below := n ]
  subsidised [ ^subsidised == true ]
  subsidised: aBoolean [ subsidised := aBoolean ]
  isFinite [ ^reserve notNil ]
  "months of extraction left"
  monthsLeft [ ^(reserve isNil or: [extraction = 0]) ifTrue: [nil] ifFalse: [reserve // extraction] ]
]

"the world: commodities, climate, sanctions; and the town's resources and reconversion"
CityObject subclass: CityWorld [
  | commodities climate sanctionsUntil drought resources reconversion reconversionSince |
  setUp [
    commodities := (CityCommodity specs collect: [:a | CityCommodity key: (a at: 1) trend: (a at: 2) vol: (a at: 3)]) asOrderedCollection.
    climate := 0. sanctionsUntil := 0. drought := false.
    resources := OrderedCollection new
  ]
  dataLoaded [ self check: (climate isInteger and: [(reconversion isNil or: [CityWorld strategies includes: reconversion])]) ]
  CityWorld class >> strategies [ ^#(#industrialZone #heritageTourism #keepMine) ]
  commodities [ ^commodities ]
  commodity: aKey [ ^commodities detect: [:c | c key == aKey] ifNone: [nil] ]
  price: aKey [ ^(self commodity: aKey) ifNil: [100] ifNotNil: [:c | c price] ]
  climate [ ^climate ]
  climate: n [ climate := n ]
  sanctionsUntil [ ^sanctionsUntil ]
  sanctionsUntil: w [ sanctionsUntil := w ]
  drought [ ^drought == true ]
  drought: aBoolean [ drought := aBoolean ]
  resources [ ^resources ]
  resource: aKey [ ^resources detect: [:r | r key == aKey] ifNone: [nil] ]
  reconversion [ ^reconversion ]
  reconversion: aSymbol [ reconversion := aSymbol ]
  reconversionSince [ ^reconversionSince ]
  reconversionSince: w [ reconversionSince := w ]
]

City extend [
  world [ ^world ]
  startWorld: resourceSpecs [
    world := CityWorld new setUp.
    resourceSpecs do: [:a | world resources add: (CityResource fromSpec: a)]
  ]
  resourceJobs [ ^world isNil ifTrue: [0] ifFalse: [world resources inject: 0 into: [:s :r | s + r jobs]] ]
  "the month of the world (every game) and of the town's resources"
  worldMonth [
    | r |
    world isNil ifTrue: [^self].
    r := self random: #world.
    world commodities do: [:c | c month: r].
    self isYearStart ifTrue: [world climate: world climate + 1].
    "sanctions: rare, a year long"
    (week >= world sanctionsUntil and: [(r between: 1 and: 240) = 1]) ifTrue: [
      world sanctionsUntil: week + 52.
      (world commodity: #freight) shock: -30.
      (world commodity: #energy) shock: 20.
      self note: #'city.note.sanctions'].
    "droughts: summer months, more frequent as the climate warms"
    world drought: ((#(6 7 8) includes: self month) and: [(r between: 1 and: 100) <= (4 + world climate)]).
    world resources isEmpty ifTrue: [^self].
    world drought ifTrue: [self droughtMonth].
    world resources do: [:res | self resourceMonth: res].
    self reconversionMonth
  ]
  droughtMonth [
    (world resource: #water) ifNotNil: [:w |
      self service: #health put: (self service: #health) - 3.
      self opinion: #living by: -2 for: #all].
    (world resource: #farmland) ifNotNil: [:f | budget addCash: f royalty negated].
    (world resource: #forest) ifNotNil: [:f | self service: #leisure put: (self service: #leisure) - 2].
    self note: #'city.note.drought'
  ]
  resourceMonth: res [
    | price out |
    res isActive ifFalse: [^self].
    price := world price: res commodity.
    "below break-even for six months, the company closes the mine, unless the town pays the difference"
    res breakEven > 0 ifTrue: [
      price < res breakEven
        ifTrue: [
          res subsidised
            ifTrue: [| aid | aid := res breakEven - price * res royalty // 20. budget addCash: aid negated. budget addYtd: #subsidies amount: aid]
            ifFalse: [res below: res below + 1]]
        ifFalse: [res below: 0].
      res below >= 6 ifTrue: [
        res state: #closed.
        self opinion: #jobs by: -15 for: #all.
        ^self note: #'city.note.resourceClosed' args: {#resource. CityText at: ('city.resource.' , res key) asSymbol. #jobs. res nominalJobs}]].
    out := res isFinite ifTrue: [res extraction min: res reserve] ifFalse: [res extraction].
    res isFinite ifTrue: [res reserve: res reserve - out].
    budget addCash: res royalty * price // 100 * out // (res extraction max: 1).
    (res isFinite and: [res reserve = 0]) ifTrue: [
      res state: #depleted.
      self opinion: #jobs by: -15 for: #all.
      self note: #'city.note.resourceDepleted' args: {#resource. CityText at: ('city.resource.' , res key) asSymbol. #jobs. res nominalJobs}]
  ]
  "the announced end of a finite resource: {low. high} in years, the uncertainty narrows as it runs out"
  depletionEstimate: res [
    | m err |
    m := res monthsLeft.
    m isNil ifTrue: [^nil].
    err := m // 5 + 6.
    ^{(m - err max: 0) // 12. m + err // 12}
  ]
  "--- reconversion: three strategies"
  reconvert: aStrategy [
    | mine |
    world isNil ifTrue: [^#refused].
    (CityWorld strategies includes: aStrategy) ifFalse: [^#refused].
    world reconversion isNil ifFalse: [^#refused].
    mine := world resource: #mine.
    aStrategy == #keepMine ifTrue: [
      (mine isNil or: [mine state == #depleted]) ifTrue: [^#refused].
      mine subsidised: true.
      mine state == #closed ifTrue: [mine state: #active. mine below: 0]].
    aStrategy == #industrialZone ifTrue: [
      budget addCash: -6000000.
      budget addYtd: #investment amount: 6000000].
    aStrategy == #heritageTourism ifTrue: [
      budget addCash: -2000000.
      budget addYtd: #investment amount: 2000000].
    world reconversion: aStrategy.
    world reconversionSince: week.
    self note: #'city.note.reconversion' args: {#strategy. CityText at: ('city.strategy.' , aStrategy) asSymbol}.
    ^#ok
  ]
  reconversionMonth [
    | s months sector |
    s := world reconversion.
    (s isNil or: [economy isNil]) ifTrue: [^self].
    months := week - world reconversionSince // 4.
    "an industrial zone: two years of works, then firms settle for two years"
    (s == #industrialZone and: [months between: 24 and: 47]) ifTrue: [sector := economy sector: #industry. sector base: sector base + 50].
    "heritage tourism: from the sixth month, slowly"
    (s == #heritageTourism and: [months between: 6 and: 41]) ifTrue: [
      sector := economy sector: #tourism. sector base: sector base + 12.
      self service: #leisure put: (self service: #leisure) + 1]
  ]
  City class >> worldTexts [
    ^#(
      #(#'city.commodity.copper' 'copper' 'cuivre')
      #(#'city.commodity.energy' 'energy' 'énergie')
      #(#'city.commodity.grain' 'grain' 'céréales')
      #(#'city.commodity.timber' 'timber' 'bois')
      #(#'city.commodity.freight' 'freight' 'fret')
      #(#'city.resource.mine' 'the copper mine' 'la mine de cuivre')
      #(#'city.resource.port' 'the port' 'le port')
      #(#'city.resource.water' 'the water table' 'la nappe phréatique')
      #(#'city.resource.energy' 'the wind farm' 'le parc éolien')
      #(#'city.resource.farmland' 'the farmland' 'les terres agricoles')
      #(#'city.resource.forest' 'the forest' 'la forêt')
      #(#'city.resourceState.active' 'active' 'en activité')
      #(#'city.resourceState.closed' 'closed' 'fermée')
      #(#'city.resourceState.depleted' 'exhausted' 'épuisée')
      #(#'city.strategy.industrialZone' 'an industrial zone (6 M€)' 'une zone industrielle (6 M€)')
      #(#'city.strategy.heritageTourism' 'heritage tourism (2 M€)' 'le tourisme patrimonial (2 M€)')
      #(#'city.strategy.keepMine' 'keeping the mine open (subsidy)' 'maintenir la mine (subvention)')
      #(#'city.note.sanctions' 'Sanctions: freight falls, energy rises for a year.' 'Sanctions : le fret chute, l''énergie monte pour un an.')
      #(#'city.note.drought' 'Drought: water restrictions, dry fields.' 'Sécheresse : restrictions d''eau, champs secs.')
      #(#'city.note.resourceClosed' 'The company closes {resource}: {jobs} jobs lost.' 'L''exploitant ferme {resource} : {jobs} emplois perdus.')
      #(#'city.note.resourceDepleted' '{resource} is exhausted: {jobs} jobs lost.' '{resource} est épuisée : {jobs} emplois perdus.')
      #(#'city.note.reconversion' 'Reconversion: {strategy}.' 'Reconversion : {strategy}.')
      #(#'city.ui.world' 'World: climate +{climate}, sanctions {sanctions}' 'Monde : climat +{climate}, sanctions {sanctions}')
      #(#'city.ui.prices' 'Prices: {list}' 'Cours : {list}')
      #(#'city.ui.resource' '{name}: {state}, {jobs} jobs, price {price}' '{name} : {state}, {jobs} emplois, cours {price}')
      #(#'city.ui.reserve' '  end announced in {low} to {high} years' '  fin annoncée dans {low} à {high} ans')
      #(#'city.ui.reconversion' 'Reconversion: {strategy}' 'Reconversion : {strategy}')
      #(#'city.ui.noReconversion' 'Reconversion: none chosen' 'Reconversion : aucune choisie')
      #(#'city.ui.askStrategy' 'Reconversion:' 'Reconversion :'))
  ]
]

"the mine town: 22 000 inhabitants, a copper mine fifteen years from exhaustion, a price that falls the second year"
MidTown subclass: MineTown [
  cityName [ ^'Cuivreville' ]
  key [ ^#mineTown ]
  districtsSpec [ ^#(#(1 'Centre' #centre 6000) #(2 'Les Corons' #estate 7000) #(3 'Le Carreau' #district 5000) #(4 'La Vallée' #district 4000)) ]
  mayorParty [ ^#left ]
  neighbours [ ^#(#('Saint-Aubin-les-Mines' 9000 2000 0 false) #('Rochebrune' 3000 1800 5 false)) ]
  majorityDistricts [ ^#(1 1 2 2 3 3 4 4 1 2 3 4 1 2 3 4 2 3 1 2 3 4 1 2 3 4 2) ]
  oppositionDistricts [ ^#(1 2 3 4 2 3 1 2) ]
  fillBudget: b city: c [
    super fillBudget: b city: c.
    b spending: #maintenance put: 2400000; spending: #general put: 4000000.
    b cash: 8000000.
    [c loans isEmpty] whileFalse: [c loans removeFirst].
    c loans add: (CityLoan id: c newId principal: 20000000 remaining: 12000000 rateBp: 350 years: 20)
  ]
  resourcesSpec [
    "a mine: 1 800 kt at 10 kt a month (15 years), 1 400 jobs, 150 k€ a month at price 100, break-even 75"
    ^#(#(#mine #copper 1800 10 1400 150000 75) #(#water #grain nil 0 0 0 0) #(#forest #timber nil 1 60 8000 0))
  ]
  setUpStory: c [
    c tier: #midTown.
    c media add: CityMedia paper.
    c buildTownHall.
    c buildDirections.
    c townPlan addSocialUnits: 1600.
    c startEconomyAgents: 380 sectors: #(1400 700 800 900 2600 300).
    "the copper price falls in the second year"
    c scheduled add: #(60 #priceShock #copper -45).
    c info newWeek: c attentionCapacity
  ]
]

"requires: Array City CityLoan CityMedia CityObject CityText MidTown OrderedCollection"
