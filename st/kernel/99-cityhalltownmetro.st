"City Hall (epic #734), step 12: the metropolis.
 - A fifth tier from 250 000 inhabitants (back under 225 000): 22 slots of attention; the player
   presides over the metropolitan body (CityMetro), whose council seats the mayors of the member towns.
 - Member towns (CityMember) are actors: a population that sets their seats, a party, a relation to
   the president, a baron (a mayor whose vote weighs beyond his seats). A deliberation passes when the
   seats of the members who back the president (relation above zero) are a majority; two quarters in a
   row without a majority paralyse the body (no vote passes until the majority comes back).
 - Levers: the share of investment that goes to the central city (the periphery's grievance), rent
   control, international attractiveness or the neighbourhoods first, a deal with a baron (an
   equipment in his town).
 - General directives: the player sees about a tenth of the files; the machine handles the rest by
   topic with an instruction (cautious, balanced, bold), each with its cost and risk.
 - Agencies (attractiveness, planning, data): their quality feeds the economy, the housing supply and
   the reliability of the indicators.
 - Crisis mode: a flood, riots or a cyberattack grows every month until a crisis cell (3 slots,
   200 000 €) brings it down.
 - Performance: the metropolis keeps the town's cohort model (a few sectors, not its communes); the
   members are light objects. Events are selected once per tier, opinions move by topic index, and the
   census keeps sizes and opinions in separate caches.
 - Scenario: the barons' metropolis, 48 communes and a fragile coalition."

CityTier subclass: MetropolisTier [
  key [ ^#metropolis ]
  attention [ ^22 ]
  infoStyle [ ^#notes ]
  downAt [ ^225000 ]
  previous [ ^#largeCity ]
  enter: aCity sim: aSim [
    aCity buildTownHall.
    aCity buildDirections.
    aCity hasEconomy ifFalse: [aCity startEconomyFromPopulation].
    aCity buildSatellites.
    aCity hasMetro ifFalse: [aCity startMetroMembers: #()]
  ]
]

"a member town of the metropolis"
CityObject subclass: CityMember [
  | id name population party relation baron central |
  CityMember class >> id: n name: aString population: p party: aParty relation: r baron: aBoolean [
    ^self new setId: n name: aString population: p party: aParty relation: r baron: aBoolean
  ]
  setId: n name: aString population: p party: aParty relation: r baron: aBoolean [
    id := n. name := aString. population := p. party := aParty. relation := r. baron := aBoolean. central := false
  ]
  dataLoaded [ self check: (id isInteger and: [name isString and: [population isInteger and: [relation isInteger and: [(#(#left #centre #right) includes: party)]]]]) ]
  id [ ^id ]
  name [ ^name ]
  population [ ^population ]
  party [ ^party ]
  relation [ ^relation ]
  relation: n [ relation := (n max: -100) min: 100 ]
  isBaron [ ^baron == true ]
  isCentral [ ^central == true ]
  central: aBoolean [ central := aBoolean ]
  "seats in the metropolitan council: one per 10 000 inhabitants, at least one; a baron weighs double"
  seats [ ^(population // 10000 max: 1) * (self isBaron ifTrue: [2] ifFalse: [1]) ]
  backs [ ^relation > 0 ]
]

"the metropolitan body"
CityObject subclass: CityMetro [
  | members directives agencies centreShare rentControl strategy crisis crisisSeverity cell weakQuarters paralysed filesAuto filesSeen |
  CityMetro class >> topics [ ^#(#housing #transport #jobs #living #safety) ]
  CityMetro class >> instructions [ ^#(#cautious #balanced #bold) ]
  CityMetro class >> agencyKeys [ ^#(#attractiveness #planning #data) ]
  CityMetro class >> crisisKinds [ ^#(#flood #riots #cyberattack) ]
  setUp [
    members := OrderedCollection new.
    directives := (self class topics collect: [:t | {t. #balanced}]) asArray.
    agencies := (self class agencyKeys collect: [:k | {k. 55}]) asArray.
    centreShare := 50. rentControl := false. strategy := #balanced.
    crisisSeverity := 0. cell := false. weakQuarters := 0. paralysed := false. filesAuto := 0. filesSeen := 0
  ]
  dataLoaded [
    self check: ((centreShare isInteger and: [centreShare between: 0 and: 100]) and: [(#(#balanced #international #neighbourhoods) includes: strategy)
      and: [(crisis isNil or: [self class crisisKinds includes: crisis]) and: [directives isArray and: [agencies isArray]]]])
  ]
  members [ ^members ]
  member: anId [ ^members detect: [:m | m id = anId] ifNone: [nil] ]
  directives [ ^directives ]
  directiveFor: aTopic [ ^(directives detect: [:d | d first == aTopic] ifNone: [^#balanced]) at: 2 ]
  directive: aTopic put: anInstruction [ (directives detect: [:d | d first == aTopic]) at: 2 put: anInstruction ]
  agencies [ ^agencies ]
  agencyQuality: aKey [ ^(agencies detect: [:a | a first == aKey]) at: 2 ]
  agency: aKey quality: n [ (agencies detect: [:a | a first == aKey]) at: 2 put: ((n max: 0) min: 100) ]
  centreShare [ ^centreShare ]
  centreShare: n [ centreShare := (n max: 0) min: 100 ]
  rentControl [ ^rentControl == true ]
  rentControl: aBoolean [ rentControl := aBoolean ]
  strategy [ ^strategy ]
  strategy: aSymbol [ strategy := aSymbol ]
  crisis [ ^crisis ]
  crisis: aSymbol [ crisis := aSymbol ]
  crisisSeverity [ ^crisisSeverity ]
  crisisSeverity: n [ crisisSeverity := (n max: 0) min: 200 ]
  cell [ ^cell == true ]
  cell: aBoolean [ cell := aBoolean ]
  weakQuarters [ ^weakQuarters ]
  weakQuarters: n [ weakQuarters := n ]
  paralysed [ ^paralysed == true ]
  paralysed: aBoolean [ paralysed := aBoolean ]
  filesAuto [ ^filesAuto ]
  filesSeen [ ^filesSeen ]
  addFiles: auto seen: seen [ filesAuto := filesAuto + auto. filesSeen := filesSeen + seen ]
  seats [ ^members inject: 0 into: [:s :m | s + m seats] ]
  support [ ^members inject: 0 into: [:s :m | m backs ifTrue: [s + m seats] ifFalse: [s]] ]
  supportPct [ | t | t := self seats. ^t = 0 ifTrue: [0] ifFalse: [self support * 100 // t] ]
]

City extend [
  metro [ ^metro ]
  hasMetro [ ^metro notNil ]
  isMetropolis [ ^tier == #metropolis ]
  "anArray: {name. population. party. relation. baron}; the first member is the central city"
  startMetroMembers: anArray [
    metro := CityMetro new setUp.
    anArray doWithIndex: [:a :i |
      metro members add: (CityMember id: i name: (a at: 1) population: (a at: 2) party: (a at: 3) relation: (a at: 4) baron: (a at: 5))].
    metro members isEmpty ifFalse: [metro members first central: true]
  ]
  "a deliberation of the metropolitan council"
  metroVote [
    metro isNil ifTrue: [^true].
    metro paralysed ifTrue: [^false].
    ^metro support * 2 > metro seats
  ]
  "--- the month of the metropolis"
  metroMonth: r [
    | mr |
    metro isNil ifTrue: [^self].
    mr := self random: #metro.
    self membersMonth: mr.
    self directivesMonth: mr.
    self agenciesMonth.
    self crisisMonth: mr.
    (#(1 4 7 10) includes: self month) ifTrue: [self metroQuarter]
  ]
  "each member drifts toward what the metropolis does for it"
  membersMonth: r [
    metro members do: [:m | | target |
      target := m isCentral
        ifTrue: [metro centreShare - 40 + (metro strategy == #international ifTrue: [10] ifFalse: [0])]
        ifFalse: [60 - metro centreShare + (metro strategy == #neighbourhoods ifTrue: [10] ifFalse: [0]) - (metro strategy == #international ifTrue: [10] ifFalse: [0])].
      metro rentControl ifTrue: [target := target + (m party == #left ifTrue: [10] ifFalse: [m party == #right ifTrue: [-15] ifFalse: [0]])].
      m isBaron ifTrue: [target := target - 10].
      m relation: m relation + (target - m relation quo: 8) + (r between: -2 and: 2)]
  ]
  "the files the player never sees, handled by topic under his directives"
  directivesMonth: r [
    | files |
    files := self population // 5000.
    metro addFiles: files * 9 // 10 seen: files // 10.
    CityMetro topics do: [:t | | d |
      d := metro directiveFor: t.
      d == #cautious ifTrue: [(r between: 1 and: 3) = 1 ifTrue: [self opinion: t by: -1 for: #all]].
      d == #bold ifTrue: [
        budget addCash: -300000.
        self opinion: t by: 1 for: #all.
        "bold handling signs files too fast"
        scandalRisk := scandalRisk + 1].
      d == #balanced ifTrue: [budget addCash: -100000]]
  ]
  "agencies: attractiveness brings business, planning brings homes, data narrows the indicators"
  agenciesMonth [
    | a p |
    economy isNil ifTrue: [^self].
    a := metro agencyQuality: #attractiveness.
    (economy sector: #services) ifNotNil: [:s | s health: s health + (a - 55 // 25) + (metro strategy == #international ifTrue: [1] ifFalse: [0])].
    p := metro agencyQuality: #planning.
    economy housing do: [:h | h stock: h stock + (h stock * (p - 40) // 20000)].
    metro rentControl ifTrue: [economy housing do: [:h | h price: h price - ((h price - 100 max: 0) // 20)]]
  ]
  crisisMonth: r [
    | k |
    metro crisis isNil ifTrue: [
      (r between: 1 and: 48) = 1 ifFalse: [^self].
      k := CityMetro crisisKinds at: (r between: 1 and: 3).
      metro crisis: k; crisisSeverity: 40; cell: false.
      ^self note: #'city.note.crisis' args: {#crisis. CityText at: ('city.crisis.' , k) asSymbol}].
    metro crisisSeverity: metro crisisSeverity + (metro cell ifTrue: [-25] ifFalse: [15]).
    self opinion: (metro crisis == #riots ifTrue: [#safety] ifFalse: [#living]) by: (metro crisisSeverity // 20) negated for: #all.
    budget addCash: metro crisisSeverity * -20000.
    metro crisisSeverity >= 120 ifTrue: [
      self opinion: #integrity by: -8 for: #all.
      self note: #'city.note.crisisLost'.
      ^metro crisis: nil; crisisSeverity: 0; cell: false].
    metro crisisSeverity = 0 ifTrue: [
      self note: #'city.note.crisisOver'.
      metro crisis: nil; cell: false]
  ]
  "each quarter the council weighs the president: two weak quarters paralyse it"
  metroQuarter [
    metro supportPct * 2 > 100
      ifTrue: [
        metro weakQuarters: 0.
        metro paralysed ifTrue: [metro paralysed: false. self note: #'city.note.metroUnblocked']]
      ifFalse: [
        metro weakQuarters: metro weakQuarters + 1.
        (metro weakQuarters >= 2 and: [metro paralysed not]) ifTrue: [
          metro paralysed: true.
          self note: #'city.note.metroParalysed']]
  ]
  "--- decisions"
  setDirective: aTopic to: anInstruction [
    metro isNil ifTrue: [^#refused].
    ((CityMetro topics includes: aTopic) and: [CityMetro instructions includes: anInstruction]) ifFalse: [^#refused].
    metro directive: aTopic put: anInstruction.
    ^#ok
  ]
  setCentreShare: pct [
    metro isNil ifTrue: [^#refused].
    (pct between: 0 and: 100) ifFalse: [^#refused].
    self metroVote ifFalse: [self note: #'city.note.metroRejected'. ^#rejected].
    metro centreShare: pct.
    ^#ok
  ]
  rentControl: aChoice [
    metro isNil ifTrue: [^#refused].
    (#(#on #off) includes: aChoice) ifFalse: [^#refused].
    self metroVote ifFalse: [self note: #'city.note.metroRejected'. ^#rejected].
    metro rentControl: aChoice == #on.
    ^#ok
  ]
  metroStrategy: aSymbol [
    metro isNil ifTrue: [^#refused].
    (#(#balanced #international #neighbourhoods) includes: aSymbol) ifFalse: [^#refused].
    metro strategy: aSymbol.
    ^#ok
  ]
  "an equipment in a member's town: 2 M€ for a better relation"
  baronDeal: anId [
    | m |
    metro isNil ifTrue: [^#refused].
    m := metro member: anId.
    m isNil ifTrue: [^#refused].
    budget addCash: -2000000.
    budget addYtd: #investment amount: 2000000.
    m relation: m relation + 25.
    "the others notice"
    metro members do: [:o | (o ~~ m and: [o isBaron]) ifTrue: [o relation: o relation - 2]].
    ^#ok
  ]
  crisisCell [
    (metro isNil or: [metro crisis isNil or: [metro cell]]) ifTrue: [^#refused].
    metro cell: true.
    budget addCash: -200000.
    ^#ok
  ]
  City class >> metroTexts [
    ^#(
      #(#'city.tier.metropolis' 'metropolis' 'métropole')
      #(#'city.note.crisis' 'Crisis: {crisis}. Set up a crisis cell.' 'Crise : {crisis}. Montez une cellule de crise.')
      #(#'city.note.crisisOver' 'The crisis is over.' 'La crise est terminée.')
      #(#'city.note.crisisLost' 'The crisis was not managed: the metropolis pays for it.' 'La crise n''a pas été gérée : la métropole le paie.')
      #(#'city.note.metroParalysed' 'Two quarters without a majority: the metropolitan council is paralysed.' 'Deux trimestres sans majorité : le conseil métropolitain est paralysé.')
      #(#'city.note.metroUnblocked' 'The majority is back: the metropolitan council votes again.' 'La majorité revient : le conseil métropolitain vote de nouveau.')
      #(#'city.note.metroRejected' 'The metropolitan council rejects the deliberation.' 'Le conseil métropolitain rejette la délibération.')
      #(#'city.crisis.flood' 'a flood' 'une inondation')
      #(#'city.crisis.riots' 'riots' 'des émeutes')
      #(#'city.crisis.cyberattack' 'a cyberattack' 'une cyberattaque')
      #(#'city.directiveOf.cautious' 'cautious' 'prudence')
      #(#'city.directiveOf.balanced' 'balanced' 'équilibre')
      #(#'city.directiveOf.bold' 'bold' 'audace')
      #(#'city.agency.attractiveness' 'attractiveness agency' 'agence d''attractivité')
      #(#'city.agency.planning' 'planning agency' 'agence d''urbanisme')
      #(#'city.agency.data' 'data agency' 'agence des données')
      #(#'city.metroStrategy.balanced' 'balanced' 'équilibrée')
      #(#'city.metroStrategy.international' 'international attractiveness' 'attractivité internationale')
      #(#'city.metroStrategy.neighbourhoods' 'the neighbourhoods first' 'les quartiers d''abord')
      #(#'city.ui.metro' 'Metropolitan council: {support} % of the seats back you ({seats} seats){paralysed}' 'Conseil métropolitain : {support} % des sièges vous soutiennent ({seats} sièges){paralysed}')
      #(#'city.ui.paralysed' ', paralysed' ', paralysé')
      #(#'city.ui.metroPolicy' 'Investment to the central city {share} %, rent control {rent}, strategy {strategy}' 'Investissement vers la ville-centre {share} %, encadrement des loyers {rent}, stratégie {strategy}')
      #(#'city.ui.member' '{name}: {population} inhabitants, {seats} seats, relation {relation}{baron}' '{name} : {population} hab., {seats} sièges, relation {relation}{baron}')
      #(#'city.ui.baron' ', baron' ', baron')
      #(#'city.ui.members' '{count} member towns; the largest:' '{count} communes membres ; les plus grandes :')
      #(#'city.ui.directives' 'Directives ({auto} files handled for you, {seen} seen):' 'Directives ({auto} dossiers traités pour vous, {seen} vus) :')
      #(#'city.ui.directive' '{topic}: {instruction}' '{topic} : {instruction}')
      #(#'city.ui.agencies' 'Agencies: {list}' 'Agences : {list}')
      #(#'city.ui.crisis' 'Crisis: {crisis}, severity {severity}, crisis cell {cell}' 'Crise : {crisis}, gravité {severity}, cellule de crise {cell}')
      #(#'city.ui.askMember' 'Member town:' 'Commune membre :')
      #(#'city.ui.askShare' 'Investment to the central city (%):' 'Investissement vers la ville-centre (%) :')
      #(#'city.ui.askStrategy2' 'Strategy:' 'Stratégie :')
      #(#'city.ui.askInstruction2' 'Instruction:' 'Consigne :'))
  ]
]

"the barons' metropolis: the presidency of a metropolis of 48 communes with a fragile coalition"
IndustrialCity subclass: BaronsMetropolis [
  cityName [ ^'Métropole de Val-d''Orne' ]
  key [ ^#baronsMetropolis ]
  districtsSpec [
    ^#(#(1 'Ville-centre' #centre 280000) #(2 'Faubourgs' #district 110000) #(3 'Couronne nord' #district 100000)
       #(4 'Couronne sud' #estate 90000) #(5 'Seconde couronne' #hamlet 80000) #(6 'Zones d''activités' #activity 30000))
  ]
  mayorParty [ ^#centre ]
  neighbours [ ^#(#('Métropole voisine' 900000 2600 -20 true)) ]
  fillBudget: b city: c [
    super fillBudget: b city: c.
    b base: #business perInhabitant: 700.
    b spending: #maintenance put: 60000000; spending: #general put: 150000000; spending: #subsidies put: 30000000; spending: #intercommunal put: 0.
    "most of the budget is already committed: the margin is thin"
    [b recurring isEmpty] whileFalse: [b recurring removeFirst].
    b cash: 60000000.
    [c loans isEmpty] whileFalse: [c loans removeFirst].
    c loans add: (CityLoan id: c newId principal: 1400000000 remaining: 900000000 rateBp: 300 years: 30)
  ]
  "the 44 smaller communes"
  smallNames [
    ^#('Saint-Aubin' 'Montrouge-sur-Orne' 'Pont-Vieux' 'Rochefort' 'Villeneuve-la-Reine' 'Les Essarts' 'Bourg-Marché' 'Haut-Pré'
       'Neufchâtel-d''Orne' 'Val-Fleury' 'Saint-Loup' 'Mont-Saint-Jean' 'La Chapelle-aux-Prés' 'Bellerive' 'Cormeilles' 'Fontenelle'
       'Les Moulins' 'Sainte-Croix' 'Belleville-sur-Orne' 'Champfleury' 'Vaux-le-Bois' 'Saint-Rémi' 'Longpré' 'Beauregard'
       'Les Aulnes' 'Clairvaux-d''Orne' 'Saint-Privat' 'Montigny' 'La Garenne' 'Bois-Colombe' 'Pontarmé' 'Sainte-Anne'
       'Vieille-Église' 'Maisonneuve' 'Les Ormes' 'Saint-Vaast' 'Bonneval' 'Rivières' 'Haute-Ville' 'Le Plessis'
       'Saint-Éloi-d''Orne' 'Grandchamp' 'Valmont' 'Les Tilleuls')
  ]
  "48 communes: the central city, three other barons and the rest, sizes and moods drawn from the seed"
  membersSpec: c [
    | r out |
    r := c random: #setup.
    out := OrderedCollection new.
    out add: #('Val-d''Orne' 280000 #left 10 true).
    out add: #('Sainte-Marthe' 45000 #right -10 true).
    out add: #('Orville' 38000 #right 5 true).
    out add: #('Les Lilas-sur-Orne' 30000 #left 15 true).
    self smallNames do: [:n |
      out add: {n. (r between: 1500 and: 12000). #(#left #centre #right) at: (r between: 1 and: 3). (r between: -15 and: 25). false}].
    ^out asArray
  ]
  setUpStory: c [
    c tier: #metropolis.
    c media add: CityMedia paper.
    c buildTownHall.
    c buildDirections.
    c townPlan addSocialUnits: 60000.
    c startEconomyFromPopulation.
    c buildSatellites.
    c startMetroMembers: (self membersSpec: c).
    c info newWeek: c attentionCapacity
  ]
]

"requires: Array City CityLoan CityMedia CityObject CityText CityTier IndustrialCity OrderedCollection"
