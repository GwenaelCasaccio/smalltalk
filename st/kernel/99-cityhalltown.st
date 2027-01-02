"City Hall (epic #734), step 4: the small-town tier and tier transitions.
 A tier is a strategy object (CityTier): attention, how information reaches the mayor, which events
 are drawn, what the town hall looks like. Crossing 2 000 inhabitants opens a transition dossier and
 builds a general manager's post (DGS) with three departments; the mayor then reads the manager's
 monthly notes instead of the village's conversations. The small town also has a zoning plan, a
 social-housing quota from 3 500 inhabitants, a weekly local paper, and 50 events (30 of its own,
 20 shared with the village)."

"a tier of towns: a strategy object, chosen by the city's tier key"
Object subclass: CityTier [
  CityTier class >> named: aSymbol [
    aSymbol == #smallTown ifTrue: [^SmallTownTier new].
    aSymbol == #midTown ifTrue: [^MidTownTier new].
    aSymbol == #largeCity ifTrue: [^LargeCityTier new].
    aSymbol == #metropolis ifTrue: [^MetropolisTier new].
    ^VillageTier new
  ]
  key [ ^self subclassResponsibility ]
  "attention slots a week"
  attention [ ^6 ]
  "how the mayor hears of the town: #conversations (village) or #notes (the manager's)"
  infoStyle [ ^#conversations ]
  "population at which the town grows into the next tier (nil: none), and falls back below"
  upAt [ ^nil ]
  downAt [ ^nil ]
  next [ ^nil ]
  previous [ ^nil ]
  "what the town hall becomes on entering the tier"
  enter: aCity sim: aSim [ ]
]

CityTier subclass: VillageTier [
  key [ ^#village ]
  upAt [ ^2000 ]
  next [ ^#smallTown ]
]

CityTier subclass: SmallTownTier [
  key [ ^#smallTown ]
  attention [ ^10 ]
  infoStyle [ ^#notes ]
  "a margin below 2 000, so that the town does not go back and forth"
  downAt [ ^1800 ]
  previous [ ^#village ]
  upAt [ ^10000 ]
  next [ ^#midTown ]
  enter: aCity sim: aSim [
    aCity buildTownHall.
    aCity openDossier: (aSim catalog at: #townThreshold) sim: aSim.
    (aCity media anySatisfy: [:m | m key == #paper]) ifFalse: [aCity media add: CityMedia paper]
  ]
]

"the zoning plan (revised in 3 years) and the social housing of the town"
CityObject subclass: CityTownPlan [
  | zoning socialUnits |
  setUp [ zoning := #none. socialUnits := 0 ]
  "#none, #revising, #dense or #green"
  zoning [ ^zoning ]
  zoning: aSymbol [ zoning := aSymbol ]
  socialUnits [ ^socialUnits ]
  addSocialUnits: n [ socialUnits := socialUnits + n ]
]

"a medium: its line toward the mayor (-50 to 50), its audience in percent per segment, its headlines"
CityObject subclass: CityMedia [
  | key line audience headlines |
  "the weekly local paper of the small town"
  CityMedia class >> paper [ ^self new setKey: #paper line: 0 audience: #(30 40 20 10 40 60 70 20) ]
  setKey: k line: l audience: a [ key := k. line := l. audience := a. headlines := OrderedCollection new ]
  key [ ^key ]
  line [ ^line ]
  line: n [ line := (n max: -50) min: 50 ]
  audience [ ^audience ]
  headlines [ ^headlines ]
  "{week. topic. tone (#good or #bad)}"
  publish: anArray [ headlines add: anArray. headlines size > 20 ifTrue: [headlines removeFirst] ]
  "segments that read it (30 % and more)"
  readers [ ^(1 to: City segments size) inject: OrderedCollection new into: [:r :i | (audience at: i) >= 30 ifTrue: [r add: (City segments at: i)]. r] ]
]

City extend [
  tier [ ^tier ]
  tierObject [ ^CityTier named: tier ]
  townPlan [ ^townPlan ]
  media [ ^media ]
  "--- moving between tiers (checked monthly)"
  tierWeek: aSim [
    | t |
    self isMonthStart ifFalse: [^self].
    t := self tierObject.
    (t upAt notNil and: [self population >= t upAt]) ifTrue: [
      tier := t next.
      self note: (tier == #midTown ifTrue: [#'city.note.tierUpMid'] ifFalse: [#'city.note.tierUp']) args: {#tier. CityText at: ('city.tier.' , tier) asSymbol. #population. self population}.
      ^self tierObject enter: self sim: aSim].
    (t downAt notNil and: [self population < t downAt]) ifTrue: [
      tier := t previous.
      self note: #'city.note.tierDown' args: {#tier. CityText at: ('city.tier.' , tier) asSymbol. #population. self population}].
    (tier ~~ #village and: [self isYearStart]) ifTrue: [self socialHousingYear].
    tier ~~ #village ifTrue: [self managerNote]
  ]
  "the general manager and three departments; the staff moves under them"
  buildTownHall [
    | add |
    (self post: #manager) isNil ifFalse: [^self].
    add := [:role :salary :above | | p |
      p := CityPost id: self newId role: role holder: nil salary: salary.
      p reportsTo: above.
      posts add: p.
      p].
    add value: #manager value: 55000 value: #mayor.
    "a head and his team"
    #(#(#adminHead 90000) #(#worksHead 120000) #(#childhoodHead 80000)) do: [:x |
      self fill: (add value: (x at: 1) value: (x at: 2) value: #manager) status: #titular profile: #professional].
    #(#(#clerk #adminHead) #(#technician #worksHead) #(#schoolAssistant #childhoodHead) #(#cook #childhoodHead)) do: [:x |
      (self post: (x at: 1)) ifNotNil: [:p | p reportsTo: (x at: 2)]]
  ]
  "the transition dossier: a professional, the clerk promoted, a friend, or nobody for now"
  appointManager: how [
    | m c who |
    m := self post: #manager.
    (m isNil or: [m isVacant not]) ifTrue: [^self].
    how == #hire ifTrue: [^self fill: m status: #titular profile: #professional].
    how == #friend ifTrue: [^self fill: m status: #contract profile: #loyal].
    how == #promote ifTrue: [
      c := self post: #clerk.
      (c isNil or: [c isVacant]) ifTrue: [^self].
      who := self person: c holder.
      c holder: nil.
      who role: #manager; loyalty: who loyalty + 15.
      m holder: who id; status: #titular; impression: who competence - 10.
      self note: #'city.note.hired' args: {#name. who name. #role. CityText at: #'city.role.manager'}]
  ]
  "--- the manager's note: a summary of the month, minus what he would rather not say"
  managerNote [
    | m lines frank |
    m := self holderOf: #manager.
    m isNil ifTrue: [^self].
    frank := m loyalty >= 0.
    lines := OrderedCollection new.
    "arguments stay raw (month number, indicator key): the screen translates them"
    lines add: {#'city.mnote.header'. {#month. self month. #name. m name}}.
    CityInfo indicators do: [:i | (info latest: i) ifNotNil: [:r |
      (frank or: [r value >= (CityInfo badBelowOf: i)]) ifTrue: [
        lines add: {#'city.mnote.indicator'. {#indicator. i. #value. r value}}]]].
    lines add: {#'city.mnote.dossiers'. {#count. self openDossiers size}}.
    (frank or: [union mood >= 35]) ifTrue: [lines add: {#'city.mnote.union'. {#mood. union mood}}].
    self socialMissing > 0 ifTrue: [lines add: {#'city.mnote.social'. {#missing. self socialMissing}}].
    townPlan zoning == #revising ifTrue: [lines add: {#'city.mnote.zoning'. #()}].
    info addNote: {week. lines asArray}
  ]
  "--- zoning: densify (homes, young households) or protect (land, quality of life); 3 years"
  zoning: aChoice [
    tier == #village ifTrue: [^#refused].
    ((#(#densify #protect) includes: aChoice) and: [townPlan zoning ~~ #revising]) ifFalse: [^#refused].
    (self vote: #housing stake: 0 about: (CityText at: #'city.topic.zoning')) ifFalse: [^#rejected].
    self startZoning: aChoice.
    ^#ok
  ]
  startZoning: aChoice [
    townPlan zoning == #revising ifTrue: [^self].
    townPlan zoning: #revising.
    scheduled add: {week + (options delay: 156). #zoningDone. aChoice}.
    self note: #'city.note.zoning' args: {#choice. CityText at: ('city.zoning.' , aChoice) asSymbol}
  ]
  endZoning: aChoice [
    aChoice == #densify
      ifTrue: [
        townPlan zoning: #dense.
        flags at: #exodus put: (flags at: #exodus ifAbsent: [0]) + 2.
        self opinion: #housing by: 8 for: #all.
        self opinion: #living by: -5 for: #(#wealthyRetirees #executives).
        budget base: #property perInhabitant: (budget basePerInhabitant: #property) * 105 // 100]
      ifFalse: [
        townPlan zoning: #green.
        flags at: #exodus put: (flags at: #exodus ifAbsent: [0]) - 1.
        self opinion: #living by: 8 for: #all.
        self opinion: #housing by: -6 for: #(#youngWorkers #modestFamilies #precarious)].
    self note: #'city.note.zoningDone' args: {#choice. CityText at: ('city.zoning.' , aChoice) asSymbol}
  ]
  "--- social housing: homes ordered now are built in two years; a quota above a population"
  socialHousing: n [
    (n between: 10 and: 300) ifFalse: [^#refused].
    (self vote: #housing stake: 0 about: (CityText at: #'city.topic.socialHousing')) ifFalse: [^#rejected].
    budget cash < (n * 1500) ifTrue: [^#refused].
    budget addCash: (n * 1500) negated.
    budget addYtd: #investment amount: n * 1500.
    self orderSocialUnits: n.
    ^#ok
  ]
  orderSocialUnits: n [
    scheduled add: {week + (options delay: 104). #socialDone. n}.
    self note: #'city.note.socialOrdered' args: {#count. n}
  ]
  households [ ^self population * 10 // 23 ]
  socialMissing [
    self population < country socialHousingFrom ifTrue: [^0].
    ^(self households * country socialHousingPct // 100 - townPlan socialUnits) max: 0
  ]
  socialHousingYear [
    | missing pay |
    missing := self socialMissing.
    missing = 0 ifTrue: [^self].
    pay := missing * country socialPenalty.
    budget addCash: pay negated.
    budget addYtd: #expenses amount: pay.
    self note: #'city.note.socialPenalty' args: {#missing. missing. #amount. pay}
  ]
  "--- the media of the week: each publishes on one of the topics that go worst (step 5 adds lines
   and press conferences); its readers think a little better or worse of it"
  mediaWeek: r [
    media do: [:m | | topic tone |
      topic := self headlineTopicFor: m random: r.
      tone := (m line + (self approval // 3) + (r between: -10 and: 10)) >= 0 ifTrue: [#good] ifFalse: [#bad].
      m publish: {week. topic. tone}.
      self opinion: topic by: (tone == #good ifTrue: [1] ifFalse: [-1]) for: m readers asArray]
  ]
  "one of the three topics that go worst (a paper does not write about the same thing every week)"
  headlineTopicFor: aMedium random: r [
    | sorted |
    sorted := City topics asSortedCollection: [:a :b | (self opinionOn: a) <= (self opinionOn: b)].
    ^sorted at: (r between: 1 and: 3)
  ]
]

"a commuter town: 1 950 inhabitants, a new station, families arriving; list vote and 19 seats"
DyingVillage subclass: CommuterTown [
  cityName [ ^'Val-de-Serre' ]
  key [ ^#commuterTown ]
  districtsSpec [ ^#(#(1 'Centre' #centre 1100) #(2 'La Gare' #district 550) #(3 'Les Vignes' #hamlet 300)) ]
  segmentShares [ ^#(22 10 18 4 10 18 8 10) ]
  bandShares [
    ^#(#(40 8 30 22 0) #(36 6 34 24 0) #(10 60 30 0 0) #(0 100 0 0 0) #(20 20 40 20 0) #(0 0 0 30 70) #(0 0 0 30 70) #(22 20 24 24 10))
  ]
  exodus [ ^2 ]
  servicesSpec [ ^#(#(#school 55) #(#roads 50) #(#buildings 50) #(#health 40) #(#commerce 50) #(#leisure 45) #(#cleanliness 55)) ]
  fillBudget: b city: c [
    b rate: #property put: 2100; rate: #secondHomes put: 1200; rate: #business put: 2100.
    b base: #property perInhabitant: 1500; base: #secondHomes perInhabitant: 120; base: #business perInhabitant: 160.
    b fees at: #canteen put: 900; at: #hall put: 9000.
    b spending: #maintenance put: 150000; spending: #general put: 360000; spending: #subsidies put: 40000; spending: #intercommunal put: 110000.
    b recurring add: #(#revenue #rents 15000 2099).
    b cash: 300000.
    c loans add: (CityLoan id: c newId principal: 900000 remaining: 700000 rateBp: 380 years: 20)
  ]
  deputies [ ^5 ]
  mayorParty [ ^#right ]
  neighbours [ ^#(#('Villeneuve-sur-Serre' 46000 2600 -10 true) #('Les Aubiers' 6000 1800 10 false)) ]
  majorityDistricts [ ^#(1 1 1 2 2 3 1 2) ]
  oppositionDistricts [ ^#(1 1 2 2 3) ]
  figures [ ^#(#teacher #farmer #developer #correspondent #subprefect #banker #shopkeeper #clubPresident #residents #landlord #editor) ]
  setUpStory: c [
    c hints add: (CityHint key: #signBook condition: #(#decided)); add: (CityHint key: #budget condition: #(#budgetVoted));
      add: (CityHint key: #country condition: #(#countryAct)).
    c media add: CityMedia paper
  ]
]

"--- the events of the small town"
CityEventCatalog extend [
  CityEventCatalog class >> townData [
    ^#(
      #(#townThreshold 0 0 8 #living #later #() #(
        #(#hire #(#(#manager #hire) #(#opinion #living 2 #all)))
        #(#promote #(#(#manager #promote) #(#relation #council 5)))
        #(#friend #(#(#manager #friend) #(#risk 30)))
        #(#later #())))
      #(#municipalPolice 25 0 10 #safety #refuse #() #(
        #(#create #(#(#council) #(#yearly #expense #police 180000 6) #(#opinion #safety 12 #(#modestRetirees #wealthyRetirees #executives)) #(#opinion #taxes -4 #all)))
        #(#cameras #(#(#cash -60000) #(#opinion #safety 5 #all) #(#opinion #living -3 #(#youngWorkers #students))))
        #(#refuse #(#(#opinion #safety -5 #(#modestRetirees #wealthyRetirees))))))
      #(#zoningReview 20 0 12 #housing #later #() #(
        #(#densify #(#(#council) #(#zoning #densify) #(#relation #developer 20) #(#relation #farmer -20)))
        #(#protect #(#(#council) #(#zoning #protect) #(#relation #farmer 15) #(#relation #developer -15)))
        #(#later #())))
      #(#canteenContract 15 0 8 #school #keep #() #(
        #(#outsource #(#(#council) #(#yearly #revenue #canteenSaving 40000 6) #(#service #school -5) #(#opinion #school -4 #(#modestFamilies #wealthyFamilies))))
        #(#keep #())))
      #(#waterSyndicate 15 0 10 #health #alone #() #(
        #(#join #(#(#council) #(#spending #intercommunal 30000) #(#service #health 5) #(#opinion #health 3 #all)))
        #(#alone #(#(#chain #waterTaste 30)))))
      #(#supermarket 20 0 8 #jobs #refuse #() #(
        #(#allow #(#(#council) #(#yearly #revenue #supermarketTax 30000 10) #(#service #commerce -15) #(#opinion #jobs 5 #(#youngWorkers #modestFamilies)) #(#relation #shopkeeper -25)))
        #(#refuse #(#(#relation #shopkeeper 15) #(#opinion #jobs -3 #(#youngWorkers))))))
      #(#healthCentre 20 0 12 #health #wait #() #(
        #(#build #(#(#council) #(#project #healthCentre 600000 50 52 #health 25)))
        #(#wait #(#(#opinion #health -4 #(#modestRetirees #wealthyRetirees #modestFamilies))))))
      #(#fairBrawl 15 52 3 #safety #communicate #(#(#months 6 9)) #(
        #(#communicate #(#(#opinion #safety -3 #all) #(#relation #editor 5)))
        #(#ban #(#(#opinion #living -6 #(#youngWorkers #students)) #(#opinion #safety 3 #(#modestRetirees #wealthyRetirees))))
        #(#silence #(#(#opinion #safety -6 #all) #(#relation #editor -10)))))
      #(#footballPitch 20 0 10 #living #refuse #() #(
        #(#synthetic #(#(#council) #(#project #pitch 400000 30 40 #leisure 20) #(#relation #clubPresident 25)))
        #(#subsidy #(#(#yearly #expense #club 15000 3) #(#relation #clubPresident 10)))
        #(#refuse #(#(#relation #clubPresident -20)))))
      #(#housingEstate 20 0 12 #housing #refuse #() #(
        #(#approve #(#(#council) #(#cash 150000) #(#migrate #youngWorkers 40) #(#migrate #modestFamilies 30) #(#relation #farmer -30) #(#opinion #living -5 #(#wealthyRetirees))))
        #(#smaller #(#(#cash 50000) #(#migrate #modestFamilies 15) #(#relation #developer -5)))
        #(#refuse #(#(#relation #developer -30) #(#opinion #living 2 #(#wealthyRetirees #modestRetirees))))))
      #(#barNoise 20 0 6 #living #ignore #() #(
        #(#curfew #(#(#relation #residents 15) #(#opinion #living -4 #(#youngWorkers #students))))
        #(#mediate #(#(#cash -2000) #(#relation #residents 5)))
        #(#ignore #(#(#relation #residents -15)))))
      #(#weeklyMarket 15 0 8 #jobs #no #() #(
        #(#create #(#(#yearly #revenue #marketFees 12000 10) #(#service #commerce 10) #(#opinion #living 4 #all) #(#relation #shopkeeper -5)))
        #(#no #())))
      #(#nursery 20 0 12 #school #refuse #() #(
        #(#open #(#(#council) #(#project #nursery 500000 60 52 #school 15) #(#yearly #expense #nurseryRun 60000 6) #(#opinion #school 10 #(#modestFamilies #wealthyFamilies #youngWorkers))))
        #(#private #(#(#cash -20000) #(#opinion #school 4 #(#wealthyFamilies #executives))))
        #(#refuse #(#(#opinion #school -6 #(#modestFamilies #youngWorkers))))))
      #(#socialOffer 15 0 10 #housing #refuse #(#(#popAbove 2500)) #(
        #(#accept #(#(#council) #(#cash -60000) #(#social 40) #(#opinion #housing 8 #(#modestFamilies #precarious #youngWorkers)) #(#opinion #living -3 #(#wealthyRetirees))))
        #(#refuse #(#(#relation #landlord -20)))))
      #(#budgetDebate 30 40 6 #taxes #hold #(#(#months 1 3)) #(
        #(#hold #(#(#opinion #taxes 2 #all) #(#relation #opposition 5)))
        #(#skip #(#(#chain #prefectLetter 6)))))
      #(#prefectLetter 0 0 4 #integrity #comply #() #(
        #(#comply #(#(#cash -5000)))
        #(#contest #(#(#cash -12000) #(#opinion #integrity -3 #all)))))
      #(#schoolBus 15 0 8 #transport #no #() #(
        #(#extend #(#(#yearly #expense #schoolBus 25000 6) #(#opinion #transport 8 #(#modestFamilies #wealthyFamilies))))
        #(#no #(#(#opinion #transport -3 #(#modestFamilies))))))
      #(#stationParking 20 0 10 #transport #wait #() #(
        #(#build #(#(#council) #(#project #parking 300000 40 30 #roads 10) #(#opinion #transport 8 #(#youngWorkers #executives))))
        #(#paid #(#(#yearly #revenue #parkingFees 20000 6) #(#opinion #transport -5 #(#youngWorkers #executives))))
        #(#wait #(#(#opinion #transport -4 #(#youngWorkers #executives))))))
      #(#bikeLanes 15 0 8 #transport #no #() #(
        #(#build #(#(#project #bikeLanes 200000 50 26 #roads 5) #(#opinion #living 6 #(#students #youngWorkers)) #(#opinion #transport -3 #(#modestRetirees #wealthyRetirees))))
        #(#no #())))
      #(#floodZone 10 0 8 #housing #comply #() #(
        #(#comply #(#(#opinion #housing -4 #all) #(#flag #floodPlan)))
        #(#contest #(#(#cash -8000) #(#relation #subprefect -15)))))
      #(#editorInterview 20 52 3 #integrity #decline #() #(
        #(#accept #(#(#opinion #integrity 3 #all) #(#relation #editor 10)))
        #(#decline #(#(#relation #editor -10)))))
      #(#emptyShops 15 0 8 #jobs #ignore #() #(
        #(#tax #(#(#yearly #revenue #vacancyTax 8000 5) #(#relation #shopkeeper -10) #(#service #commerce 5)))
        #(#manager #(#(#yearly #expense #centreManager 40000 3) #(#service #commerce 10)))
        #(#ignore #(#(#service #commerce -8)))))
      #(#planeTrees 15 0 6 #living #survey #() #(
        #(#fell #(#(#cash -20000) #(#opinion #living -6 #all) #(#opinion #safety 3 #all)))
        #(#survey #(#(#cash -5000)))
        #(#keep #(#(#opinion #safety -3 #all)))))
      #(#sportsHall 15 0 8 #living #close #() #(
        #(#repair #(#(#council) #(#project #sportsHall 250000 40 26 #leisure 10)))
        #(#close #(#(#service #leisure -15) #(#relation #clubPresident -20)))))
      #(#swimmingPool 10 0 10 #living #no #() #(
        #(#join #(#(#council) #(#spending #intercommunal 40000) #(#service #leisure 15)))
        #(#no #())))
      #(#graffiti 20 0 4 #cleanliness #ignore #() #(
        #(#clean #(#(#cash -12000) #(#service #cleanliness 8)))
        #(#wall #(#(#cash -3000) #(#opinion #living 3 #(#students #youngWorkers)) #(#relation #residents -5)))
        #(#ignore #(#(#service #cleanliness -6)))))
      #(#oldMill 10 0 12 #living #sell #() #(
        #(#restore #(#(#council) #(#project #mill 350000 70 52 #buildings 15)))
        #(#sell #(#(#cash 120000) #(#opinion #living -5 #(#modestRetirees #wealthyRetirees))))))
      #(#managerFeud 15 0 6 #integrity #mediate #(#(#filled #manager)) #(
        #(#backManager #(#(#relation #deputy -20)))
        #(#backDeputy #(#(#relation #deputy 15) #(#skill #manager -5)))
        #(#mediate #(#(#cash -4000)))))
      #(#cyclingRace 10 104 8 #living #decline #() #(
        #(#host #(#(#cash -60000) #(#opinion #living 8 #all) #(#service #commerce 5)))
        #(#decline #())))
      #(#nightEmergency 10 0 8 #health #accept #() #(
        #(#fight #(#(#relation #subprefect -10) #(#opinion #health 5 #all)))
        #(#accept #(#(#service #health -10) #(#opinion #health -8 #(#modestRetirees #wealthyRetirees))))))
    )
  ]
  CityEventCatalog class >> townTexts [
    ^#(
      #(#townThreshold 'Le cap des 2 000 habitants' 'Past 2,000 inhabitants'
        'La commune change de catégorie : il lui faut un directeur général des services et des pôles.' 'The town changes category: it needs a general manager and departments.'
        #(#hire 'Recruter un professionnel' 'Hire a professional') #(#promote 'Promouvoir la secrétaire de mairie' 'Promote the town clerk')
        #(#friend 'Nommer un proche' 'Appoint someone you trust') #(#later 'Attendre' 'Wait'))
      #(#municipalPolice 'Une police municipale ?' 'A municipal police?'
        'Les commerçants et les aînés réclament des agents ; trois postes coûtent 180 k€ par an.' 'Shopkeepers and the elderly want officers; three posts cost 180 k€ a year.'
        #(#create 'Créer la police (vote du conseil)' 'Create it (council vote)') #(#cameras 'Des caméras (60 k€)' 'Cameras (60 k€)') #(#refuse 'Refuser' 'Refuse'))
      #(#zoningReview 'Réviser le plan d''urbanisme' 'Revising the zoning plan'
        'Trois ans de procédure : ouvrir des terrains à bâtir, ou protéger les terres.' 'Three years of procedure: open land for building, or protect it.'
        #(#densify 'Ouvrir à l''urbanisation (vote du conseil)' 'Open land for building (council vote)') #(#protect 'Protéger les terres (vote du conseil)' 'Protect the land (council vote)') #(#later 'Plus tard' 'Later'))
      #(#canteenContract 'Confier la cantine à un prestataire' 'Contracting out the canteen'
        'Un prestataire promet 40 k€ d''économies par an ; les parents s''inquiètent de la qualité.' 'A contractor promises 40 k€ of savings a year; parents worry about quality.'
        #(#outsource 'Confier (vote du conseil)' 'Contract out (council vote)') #(#keep 'Garder la régie' 'Keep it in-house'))
      #(#waterSyndicate 'Le syndicat des eaux' 'The water syndicate'
        'Le syndicat intercommunal propose de reprendre le réseau d''eau.' 'The intercommunal syndicate offers to take over the water network.'
        #(#join 'Adhérer (vote du conseil)' 'Join (council vote)') #(#alone 'Rester seuls' 'Stay alone'))
      #(#supermarket 'Le supermarché veut s''agrandir' 'The supermarket wants to expand'
        'Une extension en périphérie : des emplois et des taxes, mais le centre souffrira.' 'An out-of-town extension: jobs and taxes, but the centre will suffer.'
        #(#allow 'Autoriser (vote du conseil)' 'Allow it (council vote)') #(#refuse 'Refuser' 'Refuse'))
      #(#healthCentre 'Une maison de santé' 'A health centre'
        'Trois médecins viendraient si la commune construit (600 k€, moitié subventionnée).' 'Three doctors would come if the town builds (600 k€, half subsidised).'
        #(#build 'Construire (vote du conseil)' 'Build (council vote)') #(#wait 'Attendre' 'Wait'))
      #(#fairBrawl 'Rixe à la fête locale' 'A brawl at the local fair'
        'La scène a été filmée et tourne sur les réseaux.' 'It was filmed and is going round the networks.'
        #(#communicate 'Communiquer' 'Speak out') #(#ban 'Annuler la prochaine fête' 'Cancel the next fair') #(#silence 'Se taire' 'Say nothing'))
      #(#footballPitch 'Le club de foot veut un terrain' 'The football club wants a pitch'
        'Un synthétique coûte 400 k€ ; le président du club a du poids.' 'An artificial pitch costs 400 k€; the club president carries weight.'
        #(#synthetic 'Construire (vote du conseil)' 'Build it (council vote)') #(#subsidy 'Une subvention (15 k€ par an)' 'A subsidy (15 k€ a year)') #(#refuse 'Refuser' 'Refuse'))
      #(#housingEstate 'Un lotissement de 120 maisons' 'A housing estate of 120 homes'
        'Un promoteur régional veut bâtir sur des terres agricoles.' 'A regional developer wants to build on farmland.'
        #(#approve 'Accepter (vote du conseil)' 'Approve (council vote)') #(#smaller 'Un projet plus petit' 'A smaller project') #(#refuse 'Refuser' 'Refuse'))
      #(#barNoise 'Le bruit du bar' 'The noisy bar'
        'L''association des riverains se plaint du bar de la place.' 'The residents'' association complains about the bar on the square.'
        #(#curfew 'Arrêté de fermeture à 23 h' 'Order closing at 11 pm') #(#mediate 'Une médiation' 'Mediation') #(#ignore 'Laisser faire' 'Let it be'))
      #(#weeklyMarket 'Un marché hebdomadaire' 'A weekly market'
        'Des producteurs proposent un marché le samedi sur la place.' 'Producers offer a Saturday market on the square.'
        #(#create 'Créer le marché' 'Create it') #(#no 'Non' 'No'))
      #(#nursery 'Une crèche' 'A nursery'
        'Les jeunes parents manquent de places ; 500 k€ de travaux et 60 k€ par an.' 'Young parents lack places; 500 k€ of works and 60 k€ a year.'
        #(#open 'Ouvrir une crèche (vote du conseil)' 'Open one (council vote)') #(#private 'Aider une crèche privée' 'Help a private one') #(#refuse 'Refuser' 'Refuse'))
      #(#socialOffer 'Un bailleur propose 40 logements sociaux' 'A landlord offers 40 social homes'
        'La commune garantit l''emprunt et cède le terrain.' 'The town guarantees the loan and gives the land.'
        #(#accept 'Accepter (vote du conseil)' 'Accept (council vote)') #(#refuse 'Refuser' 'Refuse'))
      #(#budgetDebate 'Le débat d''orientation budgétaire' 'The budget orientation debate'
        'La loi impose un débat avant le budget.' 'The law requires a debate before the budget.'
        #(#hold 'Tenir le débat' 'Hold the debate') #(#skip 'S''en passer' 'Skip it'))
      #(#prefectLetter 'Lettre de la préfecture' 'A letter from the prefecture'
        'Le contrôle de légalité relève une irrégularité.' 'The legality check found an irregularity.'
        #(#comply 'Régulariser' 'Put it right') #(#contest 'Contester' 'Contest it'))
      #(#schoolBus 'Le car scolaire' 'The school bus'
        'Les familles de La Gare demandent un arrêt de plus.' 'Families at La Gare want one more stop.'
        #(#extend 'Étendre la ligne (25 k€ par an)' 'Extend the line (25 k€ a year)') #(#no 'Non' 'No'))
      #(#stationParking 'Le parking de la gare est plein' 'The station car park is full'
        'Les voitures débordent dans les rues.' 'Cars spill over into the streets.'
        #(#build 'Agrandir (vote du conseil)' 'Enlarge it (council vote)') #(#paid 'Le rendre payant' 'Charge for it') #(#wait 'Attendre' 'Wait'))
      #(#bikeLanes 'Des pistes cyclables' 'Cycle lanes'
        'Une association propose un réseau jusqu''à la gare.' 'An association proposes a network to the station.'
        #(#build 'Construire (200 k€)' 'Build (200 k€)') #(#no 'Non' 'No'))
      #(#floodZone 'Zone inondable' 'Flood zone'
        'L''État classe une partie de La Gare en zone inondable.' 'The State classifies part of La Gare as a flood zone.'
        #(#comply 'Appliquer' 'Comply') #(#contest 'Contester' 'Contest'))
      #(#editorInterview 'L''Écho veut un entretien' 'The paper wants an interview'
        'Le rédacteur en chef de L''Écho veut vous interroger.' 'The editor of the local paper wants to interview you.'
        #(#accept 'Accepter' 'Accept') #(#decline 'Refuser' 'Decline'))
      #(#emptyShops 'Des vitrines vides' 'Empty shop windows'
        'Cinq boutiques du centre sont à louer.' 'Five shops in the centre are to let.'
        #(#tax 'Taxer les locaux vacants' 'Tax empty premises') #(#manager 'Un manager de centre-ville' 'A town-centre manager') #(#ignore 'Laisser faire' 'Let it be'))
      #(#planeTrees 'Les platanes de la place' 'The plane trees on the square'
        'Deux arbres seraient malades ; abattre ou expertiser ?' 'Two trees may be diseased; fell them or survey them?'
        #(#fell 'Abattre' 'Fell them') #(#survey 'Expertiser (5 k€)' 'Survey (5 k€)') #(#keep 'Garder' 'Keep them'))
      #(#sportsHall 'Le toit du gymnase fuit' 'The sports hall roof leaks'
        'Les clubs menacent de jouer ailleurs.' 'The clubs threaten to play elsewhere.'
        #(#repair 'Réparer (vote du conseil)' 'Repair (council vote)') #(#close 'Fermer le gymnase' 'Close the hall'))
      #(#swimmingPool 'La piscine intercommunale' 'The intercommunal pool'
        'Les voisins proposent de partager leur piscine.' 'The neighbours offer to share their pool.'
        #(#join 'Participer (vote du conseil)' 'Join (council vote)') #(#no 'Non' 'No'))
      #(#graffiti 'Des tags sur les murs' 'Graffiti on the walls'
        'Le centre se couvre de tags.' 'The centre is covered in graffiti.'
        #(#clean 'Nettoyer (12 k€)' 'Clean (12 k€)') #(#wall 'Un mur d''expression libre' 'A free wall') #(#ignore 'Laisser faire' 'Let it be'))
      #(#oldMill 'Le vieux moulin' 'The old mill'
        'Le moulin pourrait être classé ; un acheteur se présente.' 'The mill could be listed; a buyer comes forward.'
        #(#restore 'Restaurer (vote du conseil)' 'Restore (council vote)') #(#sell 'Vendre (120 k€)' 'Sell (120 k€)'))
      #(#managerFeud 'Le DGS et le premier adjoint s''opposent' 'The manager and the first deputy at odds'
        'Ils ne se parlent plus ; les services attendent.' 'They no longer speak; the departments wait.'
        #(#backManager 'Soutenir le DGS' 'Back the manager') #(#backDeputy 'Soutenir l''adjoint' 'Back the deputy') #(#mediate 'Une médiation' 'Mediation'))
      #(#cyclingRace 'Une arrivée d''étape' 'A stage finish'
        'Le tour régional cherche une ville d''arrivée (60 k€).' 'The regional race looks for a finish town (60 k€).'
        #(#host 'Accueillir' 'Host it') #(#decline 'Décliner' 'Decline'))
      #(#nightEmergency 'Les urgences de nuit ferment' 'The night emergency unit closes'
        'L''agence régionale de santé ferme l''antenne de nuit.' 'The regional health agency closes the night unit.'
        #(#fight 'Se battre' 'Fight') #(#accept 'Accepter' 'Accept'))
    )
  ]
]

"requires: Array City CityEventCatalog CityHint CityInfo CityLoan CityObject CityPost CityText DyingVillage LargeCityTier MetropolisTier MidTownTier Object
  OrderedCollection"
