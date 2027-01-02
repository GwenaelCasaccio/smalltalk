"City Hall (epic #734), step 9: the large city.
 - A fourth tier from 50 000 inhabitants (back under 45 000): attention 18, the hall's directions
   grouped in poles, and satellites.
 - Satellites (CitySatellite): a development company, a housing office, a water board, a transport
   company, a tourist office. Each has a director (a professional or a loyal friend), a quality the
   town sees through the satellite's own reports (a loyal director flatters them), a subsidy and a
   debt of its own, off the town's balance sheet; the rating reads the town's debt plus the quarter
   of the satellites' debt that it guarantees.
 - Neighbourhood councils are mandatory: each district has one, with a mood; consulting them costs
   attention and is what the prefect checks before a large project.
 - Legality control: a deliberation taken without the required consultation may be referred to the
   administrative court, which suspends it for six months.
 - Multi-term projects (CityBigProject): the tram line, 380 M€ over eight years in four phases
   (study, declaration of public utility, works, service), carried by the transport company. Each
   month of study or works may slip (a delay and an overrun), less when the councils were consulted
   and a contingency was provided; a project 15 % over budget or nine months late is drifting; the mayor
   can abandon it (the money spent is lost, the contractors are compensated).
 - The industrial-city scenario: 60 000 inhabitants, a factory closing, a heavy debt, a protest
   vote, and the tram on the table."

CityTier subclass: LargeCityTier [
  key [ ^#largeCity ]
  attention [ ^18 ]
  infoStyle [ ^#notes ]
  downAt [ ^45000 ]
  previous [ ^#midTown ]
  upAt [ ^250000 ]
  next [ ^#metropolis ]
  enter: aCity sim: aSim [
    aCity buildTownHall.
    aCity buildDirections.
    aCity hasEconomy ifFalse: [aCity startEconomyFromPopulation].
    aCity buildSatellites
  ]
]

"a satellite of the town: a public company or office with its director, quality, subsidy and debt"
CityObject subclass: CitySatellite [
  | key director quality reported subsidy debt |
  CitySatellite class >> keys [ ^#(#development #housingOffice #waterBoard #transport #tourism) ]
  "{key. subsidy a year. debt}"
  CitySatellite class >> specs [
    ^#(#(#development 2000000 20000000) #(#housingOffice 3000000 60000000) #(#waterBoard 0 15000000)
       #(#transport 12000000 40000000) #(#tourism 1000000 0))
  ]
  CitySatellite class >> key: k subsidy: s debt: d [ ^self new setKey: k subsidy: s debt: d ]
  setKey: k subsidy: s debt: d [ key := k. director := #professional. quality := 55. reported := 55. subsidy := s. debt := d ]
  dataLoaded [
    self check: ((self class keys includes: key) and: [(#(#professional #loyal) includes: director) and: [quality isInteger and: [debt isInteger]]])
  ]
  key [ ^key ]
  director [ ^director ]
  director: aSymbol [ director := aSymbol ]
  quality [ ^quality ]
  quality: n [ quality := (n max: 0) min: 100 ]
  "what the satellite's own report says"
  reported [ ^reported ]
  reported: n [ reported := (n max: 0) min: 100 ]
  subsidy [ ^subsidy ]
  subsidy: n [ subsidy := n max: 0 ]
  debt [ ^debt ]
  debt: n [ debt := n max: 0 ]
  "a loyal director flatters the reports"
  bias [ ^director == #loyal ifTrue: [12] ifFalse: [2] ]
]

"a multi-term project: phases, spending, delays and overruns"
CityObject subclass: CityBigProject [
  | key budget spent phase phaseLeft delay consulted contingency state suspendedUntil service |
  CityBigProject class >> phases [ ^#(#study #declaration #works #service) ]
  "weeks of study, declaration, works"
  CityBigProject class >> phaseWeeks [ ^#(52 52 312) ]
  CityBigProject class >> key: k budget: b [ ^self new setKey: k budget: b ]
  setKey: k budget: b [
    key := k. budget := b. spent := 0. phase := #study. phaseLeft := self class phaseWeeks first. delay := 0.
    consulted := false. contingency := false. state := #running. suspendedUntil := 0
  ]
  dataLoaded [
    self check: ((self class phases includes: phase) and: [(#(#running #drifting #done #abandoned) includes: state)
      and: [budget isInteger and: [spent isInteger and: [phaseLeft isInteger]]]])
  ]
  key [ ^key ]
  budget [ ^budget ]
  budget: n [ budget := n ]
  spent [ ^spent ]
  addSpent: n [ spent := spent + n ]
  phase [ ^phase ]
  phase: aSymbol [ phase := aSymbol ]
  phaseLeft [ ^phaseLeft ]
  phaseLeft: n [ phaseLeft := n ]
  delay [ ^delay ]
  addDelay: n [ delay := delay + n. phaseLeft := phaseLeft + n ]
  consulted [ ^consulted == true ]
  consulted: aBoolean [ consulted := aBoolean ]
  contingency [ ^contingency == true ]
  contingency: aBoolean [ contingency := aBoolean ]
  state [ ^state ]
  state: aSymbol [ state := aSymbol ]
  suspendedUntil [ ^suspendedUntil ]
  suspendedUntil: w [ suspendedUntil := w ]
  isActive [ ^state == #running or: [state == #drifting] ]
  "the overrun in percent of the voted budget"
  overrun [ ^budget = 0 ifTrue: [0] ifFalse: [(self forecastCost - budget) * 100 // budget] ]
  "what the project will cost at this rate: the voted budget raised by every slip"
  forecastCost [ ^budget * (100 + (self slips * 4)) // 100 ]
  slips [ ^delay // 8 ]
  "the voted budget's share for one week of works"
  weeklyCost [ ^self forecastCost * 85 // 100 // (self class phaseWeeks at: 3) ]
]

City extend [
  isLargeCity [ ^tier == #largeCity ]
  satellites [ ^economy isNil ifTrue: [#()] ifFalse: [economy satellites] ]
  satellite: aKey [ ^self satellites detect: [:s | s key == aKey] ifNone: [nil] ]
  buildSatellites [
    economy isNil ifTrue: [^self].
    economy satellites isEmpty ifFalse: [^self].
    CitySatellite specs do: [:a |
      economy satellites add: (CitySatellite key: (a at: 1) subsidy: (a at: 2) debt: (a at: 3)).
      (a at: 2) > 0 ifTrue: [budget recurring add: {#expense. ((a at: 1) , 'Subsidy') asSymbol. a at: 2. 2099}]].
    economy councils: (districts collect: [:d | 0]) asArray
  ]
  consolidatedDebt [ ^self satellites inject: self debt into: [:s :x | s + x debt] ]
  "--- the month of the satellites, the councils and the big projects"
  satellitesMonth: r [
    | pr |
    (self satellites isEmpty and: [economy tram isNil]) ifTrue: [^self].
    pr := self random: #projects.
    self satellites do: [:s |
      s quality: s quality + (pr between: -2 and: 2).
      s reported: s quality + s bias + (pr between: -3 and: 3).
      s director == #loyal ifTrue: [scandalRisk := scandalRisk + 1]].
    (self satellite: #waterBoard) ifNotNil: [:w | self service: #health put: (self service: #health) + (w quality - 55 // 20)].
    economy councils isEmpty ifFalse: [
      economy councils: (economy councils collect: [:m | m > 0 ifTrue: [m - 1] ifFalse: [m < 0 ifTrue: [m + 1] ifFalse: [0]]])].
    economy tram ifNotNil: [:t | t isActive ifTrue: [self bigProjectMonth: t random: pr]]
  ]
  "--- neighbourhood councils: consulting one raises its mood"
  consult: aDistrictId [
    | i |
    (economy isNil or: [economy councils isEmpty]) ifTrue: [^#refused].
    i := (districts collect: [:d | d id]) asArray indexOf: aDistrictId.
    i = 0 ifTrue: [^#refused].
    economy councils at: i put: ((economy councils at: i) + 20 min: 100).
    "the consultation of every council counts for the big project under study"
    (economy tram notNil and: [economy tram isActive and: [economy councils allSatisfy: [:m | m > 0]]]) ifTrue: [economy tram consulted: true].
    self opinion: #living by: 1 for: #all.
    ^#ok
  ]
  councilMood [ | c | c := economy isNil ifTrue: [#()] ifFalse: [economy councils]. ^c isEmpty ifTrue: [0] ifFalse: [(c inject: 0 into: [:s :m | s + m]) // c size] ]
  "an audit: the reports are corrected and a loyal director's favours may come out"
  satelliteAudit [
    self satellites do: [:s |
      s reported: s quality.
      s director == #loyal ifTrue: [
        self note: #'city.note.satelliteAudit' args: {#name. CityText at: ('city.sat.' , s key) asSymbol}.
        self opinion: #integrity by: -4 for: #all.
        s director: #professional]].
    ^#ok
  ]
  "--- satellite directors"
  appointDirector: aKey as: aProfile [
    | s |
    s := self satellite: aKey.
    (s isNil or: [(#(#professional #loyal) includes: aProfile) not]) ifTrue: [^#refused].
    s director: aProfile.
    ^#ok
  ]
  "--- the tram and other big projects"
  tram: aChoice [
    | t |
    economy isNil ifTrue: [^#refused].
    t := economy tram.
    aChoice == #launch ifTrue: [
      (t notNil or: [self isLargeCity not]) ifTrue: [^#refused].
      (self vote: #transport stake: 10 about: (CityText at: #'city.project.tram')) ifFalse: [^#rejected].
      economy tram: (CityBigProject key: #tram budget: 380000000).
      "the prefect will check the consultation before the declaration of public utility"
      self note: #'city.note.tramLaunched'.
      ^#ok].
    (t isNil or: [t isActive not]) ifTrue: [^#refused].
    aChoice == #contingency ifTrue: [
      t contingency ifTrue: [^#refused].
      t contingency: true.
      t budget: t budget * 110 // 100.
      ^#ok].
    aChoice == #abandon ifTrue: [
      t state: #abandoned.
      "the contractors are compensated: a tenth of what remains"
      budget addCash: (t budget - t spent max: 0) // 10 negated.
      self opinion: #transport by: -10 for: #all.
      self opinion: #integrity by: -3 for: #all.
      self note: #'city.note.tramAbandoned' args: {#amount. t spent}.
      ^#ok].
    ^#refused
  ]
  bigProjectMonth: t random: pr [
    | risk weeks |
    (t isActive not or: [week < t suspendedUntil]) ifTrue: [^self].
    weeks := 4.
    "the prefect checks the consultation at the declaration of public utility"
    (t phase == #declaration and: [t consulted not and: [(self hasFlag: #tramReferred) not]]) ifTrue: [
      self flag: #tramReferred.
      t suspendedUntil: week + 26.
      t addDelay: 26.
      self note: #'city.note.tramSuspended'.
      ^self checkDrift: t].
    (t phase == #works) ifTrue: [| pay |
      pay := t weeklyCost * weeks.
      budget addCash: pay * 30 // 100 negated.
      (self satellite: #transport) ifNotNil: [:s | s debt: s debt + (pay * 70 // 100)].
      t addSpent: pay].
    (t phase == #study or: [t phase == #works]) ifTrue: [
      risk := 40 + (t consulted ifTrue: [0] ifFalse: [60]) - (t contingency ifTrue: [25] ifFalse: [0]).
      (pr below: 1000) < risk ifTrue: [t addDelay: 8]].
    t phaseLeft: t phaseLeft - weeks.
    t phaseLeft <= 0 ifTrue: [self nextPhase: t].
    self checkDrift: t
  ]
  nextPhase: t [
    | i |
    i := CityBigProject phases indexOf: t phase.
    t phase: (CityBigProject phases at: i + 1).
    t phase == #service ifTrue: [
      t state: #done.
      self service: #roads put: (self service: #roads) + 15.
      (economy sector: #centreRetail) ifNotNil: [:s | s health: s health + 10].
      self opinion: #transport by: 15 for: #all.
      ^self note: #'city.note.tramDone' args: {#overrun. t overrun}].
    t phaseLeft: (CityBigProject phaseWeeks at: i + 1)
  ]
  checkDrift: t [
    (t state == #running and: [t overrun > 15 or: [t delay > 39]]) ifTrue: [
      t state: #drifting.
      self opinion: #transport by: -5 for: #all.
      self note: #'city.note.tramDrifting' args: {#overrun. t overrun. #weeks. t delay}]
  ]
  "the large city is rated on its debt plus the quarter of the satellites' debt it guarantees"
  guaranteedDebt [ ^self satellites inject: self debt into: [:s :x | s + (x debt // 4)] ]
  consolidatedDebtYears [ | g | g := self grossSavings. ^g <= 0 ifTrue: [nil] ifFalse: [self guaranteedDebt * 10 // g] ]
  City class >> largeTexts [
    ^#(
      #(#'city.tier.largeCity' 'large city' 'grande ville')
      #(#'city.project.tram' 'tram line' 'ligne de tramway')
      #(#'city.note.tramLaunched' 'The council votes the tram: 380 M€, eight years.' 'Le conseil vote le tramway : 380 M€, huit ans.')
      #(#'city.note.tramSuspended' 'The prefect refers the tram to the court: the councils were not consulted. Six months of suspension.' 'Le préfet défère le tramway au tribunal : les conseils de quartier n''ont pas été consultés. Six mois de suspension.')
      #(#'city.note.tramDrifting' 'The tram drifts: {overrun} % over budget, {weeks} weeks late.' 'Le tramway dérape : {overrun} % de surcoût, {weeks} semaines de retard.')
      #(#'city.note.tramDone' 'The tram runs ({overrun} % over budget).' 'Le tramway roule ({overrun} % de surcoût).')
      #(#'city.note.tramAbandoned' 'The tram is abandoned after {amount} € spent.' 'Le tramway est abandonné après {amount} € dépensés.')
      #(#'city.note.satelliteAudit' 'The audit finds favours at the {name}: its director is replaced.' 'L''audit trouve des faveurs à la {name} : son directeur est remplacé.')
      #(#'city.sat.development' 'Development company' 'Société d''aménagement')
      #(#'city.sat.housingOffice' 'Housing office' 'Office HLM')
      #(#'city.sat.waterBoard' 'Water board' 'Régie des eaux')
      #(#'city.sat.transport' 'Transport company' 'Société de transport')
      #(#'city.sat.tourism' 'Tourist office' 'Office de tourisme')
      #(#'city.director.professional' 'a professional' 'un professionnel')
      #(#'city.director.loyal' 'a loyal friend' 'un fidèle')
      #(#'city.phaseOf.study' 'study' 'études')
      #(#'city.phaseOf.declaration' 'declaration of public utility' 'déclaration d''utilité publique')
      #(#'city.phaseOf.works' 'works' 'travaux')
      #(#'city.phaseOf.service' 'in service' 'en service')
      #(#'city.tramState.running' 'on track' 'dans les temps')
      #(#'city.tramState.drifting' 'drifting' 'en dérapage')
      #(#'city.tramState.done' 'done' 'terminé')
      #(#'city.tramState.abandoned' 'abandoned' 'abandonné')
      #(#'city.ui.satellites' 'Satellites (consolidated debt {debt})' 'Satellites (dette consolidée {debt})')
      #(#'city.ui.satellite' '{name}: director {director}, quality reported {reported}, subsidy {subsidy}, debt {debt}' '{name} : directeur {director}, qualité annoncée {reported}, subvention {subsidy}, dette {debt}')
      #(#'city.ui.councils' 'Neighbourhood councils: mood {mood}' 'Conseils de quartier : humeur {mood}')
      #(#'city.ui.councilLine' '{name}: {mood}' '{name} : {mood}')
      #(#'city.ui.tram' 'Tram: {phase}, {state}, {spent} spent of {budget}, {delay} weeks late, consultation {consulted}, contingency {contingency}' 'Tramway : {phase}, {state}, {spent} dépensés sur {budget}, {delay} semaines de retard, concertation {consulted}, provision {contingency}')
      #(#'city.ui.yes' 'yes' 'oui')
      #(#'city.ui.no' 'no' 'non')
      #(#'city.ui.askDistrict' 'District:' 'Quartier :')
      #(#'city.ui.askSatellite' 'Satellite:' 'Satellite :')
      #(#'city.ui.askTram' 'Tram:' 'Tramway :')
      #(#'city.tramChoice.launch' 'launch it (council vote)' 'le lancer (vote du conseil)')
      #(#'city.tramChoice.contingency' 'provide a 10 % contingency' 'provisionner 10 % d''aléas')
      #(#'city.tramChoice.abandon' 'abandon it' 'l''abandonner'))
  ]
]

CityEventCatalog extend [
  CityEventCatalog class >> largeData [
    ^#(
      #(#tramProject 0 0 8 #transport #later #() #(
        #(#launch #(#(#tram #launch)))
        #(#later #())))
      #(#satelliteReport 6 26 6 #integrity #accept #(#(#popAbove 45000)) #(
        #(#audit #(#(#cash -80000) #(#satelliteAudit)))
        #(#accept #()))))
  ]
  CityEventCatalog class >> largeTexts [
    ^#(
      #(#tramProject 'Le projet de tramway' 'The tram project'
        'L''agence d''urbanisme a tracé une ligne de 14 km : 380 M€, huit ans, deux mandats. Consultez les conseils de quartier avant la déclaration d''utilité publique.' 'The planning agency has drawn a 14 km line: 380 M€, eight years, two terms. Consult the neighbourhood councils before the declaration of public utility.'
        #(#launch 'Soumettre le tramway au conseil' 'Put the tram to the council') #(#later 'Plus tard (menu Mairie)' 'Later (Town hall menu)'))
      #(#satelliteReport 'Les rapports des satellites' 'The satellites'' reports'
        'Les rapports annuels des satellites sont arrivés, tous flatteurs. Un audit coûte 80 k€.' 'The satellites'' annual reports are in, all flattering. An audit costs 80 k€.'
        #(#audit 'Faire auditer les satellites (80 k€)' 'Have the satellites audited (80 k€)') #(#accept 'Les accepter' 'Accept them')))
  ]
]

"the industrial city: 60 000 inhabitants, a factory closing, a heavy debt, a protest vote"
MidTown subclass: IndustrialCity [
  cityName [ ^'Fonderange' ]
  key [ ^#industrialCity ]
  districtsSpec [
    ^#(#(1 'Centre' #centre 12000) #(2 'Les Forges' #estate 14000) #(3 'La Gare' #district 10000) #(4 'Le Plateau' #district 9000)
       #(5 'Les Cités' #estate 9000) #(6 'La Zone' #activity 6000))
  ]
  segmentShares [ ^#(24 6 14 8 8 18 6 16) ]
  fillBudget: b city: c [
    super fillBudget: b city: c.
    b base: #business perInhabitant: 480.
    b spending: #maintenance put: 6500000; spending: #general put: 11000000; spending: #subsidies put: 3000000; spending: #intercommunal put: 2000000.
    [b recurring isEmpty] whileFalse: [b recurring removeFirst].
    b rate: #property put: 2600.
    b recurring add: #(#revenue #serviceFees 31000000 2099).
    b cash: 4000000.
    [c loans isEmpty] whileFalse: [c loans removeFirst].
    c loans add: (CityLoan id: c newId principal: 120000000 remaining: 95000000 rateBp: 380 years: 25)
  ]
  deputies [ ^15 ]
  majorityDistricts [ ^#(1 1 2 2 3 3 4 4 5 5 6 1 2 3 4 5 6) ]
  mayorParty [ ^#left ]
  neighbours [ ^#(#('Haute-Forge' 30000 2400 0 false) #('Saint-Éloi' 8000 2000 5 false)) ]
  oppositionDistricts [ ^#(1 2 2 3 4 5 5 6 1 2 3 4 5 6 2 5) ]
  setUpStory: c [
    c tier: #largeCity.
    c media add: CityMedia paper.
    c buildTownHall.
    c buildDirections.
    c townPlan addSocialUnits: 5000.
    c startEconomyAgents: 1100 sectors: #(3000 2000 1800 7000 6500 700).
    "the factory is closing: industry at a low ebb"
    (c economy sector: #industry) health: 25.
    c buildSatellites.
    c scheduled add: #(1 #event #tramProject).
    "the week under way gets the large city's attention"
    c info newWeek: c attentionCapacity
  ]
]

"requires: Array City CityEventCatalog CityLoan CityMedia CityObject CityText CityTier MidTown"
