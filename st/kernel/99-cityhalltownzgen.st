"City Hall (epic #734), step 15: generated towns, and the last two scenarios.
 - CityOrigin: where a town comes from, kept with the game: its relief, the eras it went through,
   its political culture, the profile of the country and the world, a site per district (the map and
   the drawings are laid out on them) and its named employers. Every scenario has one; it is drawn
   from its own stream, so it never moves the simulation.
 - CityBlueprint: a whole town drawn from a seed, in a fixed order: geography, history (eras that
   leave their marks: districts, economy, debt, culture), districts, economy, political culture,
   country and world, characters, and the files the previous mayor left.
 - SandboxTown (scenario #sandbox): the blueprint played with free aims. The options give the size
   (startTier, #any: drawn) and the profile (#calm, #troubled, #dark; nil: drawn; #dark needs the
   explicit option darkTimes).
 - AfterScandal (scenario #afterScandal): a mid-size town whose mayor was indicted; the staff is
   undermined, the accounts hide bills, and the trial of the predecessor goes on."

"--- where a town comes from"
CityObject subclass: CityOrigin [
  | relief river eras culture profile sites employers files inherited |
  CityOrigin class >> reliefs [ ^#(#coast #mountain #river #plain) ]
  CityOrigin class >> cultures [ ^#(#conservative #workers #swing #independent) ]
  CityOrigin class >> profiles [ ^#(#calm #troubled #dark) ]
  "{key. kind (#founding #industry #modern #recent). first year. last year. reliefs (nil: all)}"
  CityOrigin class >> eraSpecs [
    ^#(#(#market #founding 1050 1350 nil) #(#fortified #founding 1000 1300 nil) #(#abbey #founding 950 1250 nil)
       #(#port #founding 1100 1600 #(#coast #river)) #(#textile #industry 1780 1860 #(#river #mountain #plain))
       #(#mining #industry 1830 1890 #(#mountain #plain)) #(#steel #industry 1850 1910 #(#river #plain #coast))
       #(#railway #industry 1845 1890 nil) #(#spa #industry 1860 1910 #(#mountain #coast))
       #(#rebuilding #modern 1946 1955 nil) #(#estates #modern 1958 1972 nil) #(#university #modern 1965 1985 nil)
       #(#decline #recent 1976 1995 nil) #(#suburbs #recent 1985 2005 nil) #(#tourism #recent 1990 2010 nil) #(#renewal #recent 2003 2018 nil))
  ]
  CityOrigin class >> eraKeys [ ^self eraSpecs collect: [:a | a first] ]
  setRelief: a river: b eras: c culture: d profile: e [ relief := a. river := b. eras := c. culture := d. profile := e. sites := #(). employers := #(). files := #(). inherited := #() ]
  CityOrigin class >> relief: a river: b eras: c culture: d profile: e [ ^self new setRelief: a river: b eras: c culture: d profile: e ]
  relief [ ^relief ]
  "the name of the river, or of the sea side"
  river [ ^river ]
  "{key. year}, oldest first"
  eras [ ^eras ]
  hasEra: aKey [ ^eras anySatisfy: [:e | e first == aKey] ]
  isIndustrial [ ^#(#textile #mining #steel) anySatisfy: [:k | self hasEra: k] ]
  hasHeritage [ ^#(#fortified #abbey #port #spa) anySatisfy: [:k | self hasEra: k] ]
  culture [ ^culture ]
  profile [ ^profile ]
  "{district id. x. y}, in a square of 1000 units"
  sites [ ^sites ]
  siteOf: anId [ | s | s := sites detect: [:x | x first = anId] ifNone: [nil]. ^s isNil ifTrue: [#(500 500)] ifFalse: [{s at: 2. s at: 3}] ]
  "{name. sector. jobs}"
  employers [ ^employers ]
  employers: anArray [ employers := anArray ]
  "keys of the events the previous mayor left"
  files [ ^files ]
  files: anArray [ files := anArray ]
  "what the mayor received: {inhabitants. debt. savings. quality of services}, the money per
   inhabitant; the legacy review sets it against what he leaves"
  inherited [ ^inherited ]
  CityOrigin class >> stateOf: c [
    ^{c population. c debt // (c population max: 1). c netSavings // (c population max: 1). (City services inject: 0 into: [:s :k | s + (c service: k)]) // City services size}
  ]
  recordStart: c [ inherited := self class stateOf: c ]
  dataLoaded [
    self check: ((self class reliefs includes: relief) and: [(self class cultures includes: culture) and: [self class profiles includes: profile]]).
    self check: (river isString and: [river size <= 40]).
    self check: ((eras isArray and: [eras size <= 12]) and: [eras allSatisfy: [:e | (e isArray and: [e size = 2]) and: [(self class eraKeys includes: e first) and: [(e at: 2) isInteger and: [(e at: 2) between: 0 and: 2100]]]]]).
    self check: ((sites isArray and: [sites size <= 200]) and: [sites allSatisfy: [:s | (s isArray and: [s size = 3]) and: [s allSatisfy: [:n | n isInteger and: [n between: 0 and: 100000]]]]]).
    self check: ((employers isArray and: [employers size <= 20]) and: [employers allSatisfy: [:e | (e isArray and: [e size = 3]) and: [e first isString and: [(e at: 2) isSymbol and: [(e at: 3) isInteger]]]]]).
    self check: (files isArray and: [files allSatisfy: [:k | k isSymbol]]).
    self check: ((inherited isArray and: [#(0 4) includes: inherited size]) and: [inherited allSatisfy: [:n | n isInteger]])
  ]
  "a site per district: the centre in the middle, each next one the farthest of a few draws from
   those already there, so that no two districts are on top of each other"
  placeSites: ids random: r [
    | placed west |
    "the sea takes the west of a coastal town"
    west := relief == #coast ifTrue: [260] ifFalse: [80].
    placed := OrderedCollection new.
    ids doWithIndex: [:id :i | | best far |
      i = 1
        ifTrue: [placed add: {id. (r between: 430 and: 590). (r between: 420 and: 580)}]
        ifFalse: [
          far := -1.
          8 timesRepeat: [| x y near |
            x := r between: west and: 920. y := r between: 80 and: 920.
            near := placed inject: 4000000 into: [:m :p | m min: (x - (p at: 2)) * (x - (p at: 2)) + ((y - (p at: 3)) * (y - (p at: 3)))].
            near > far ifTrue: [far := near. best := {id. x. y}]].
          placed add: best]].
    sites := placed asArray
  ]
]

City extend [
  "where the town comes from (nil in a game saved before step 15)"
  origin [ ^origin ]
  origin: anOrigin [ origin := anOrigin ]
]

"--- names of places, each given once"
Object subclass: CityPlaceNames [
  | r used |
  CityPlaceNames class >> random: aRandom [ ^self new setRandom: aRandom ]
  setRandom: aRandom [ r := aRandom. used := OrderedCollection new ]
  CityPlaceNames class >> rivers [
    ^#('Aurette' 'Vaudre' 'Livenne' 'Sarbe' 'Ourcelle' 'Brune' 'Tardelle' 'Vère' 'Alzette' 'Moranche' 'Dourle' 'Cisse' 'Ardive' 'Lorande')
  ]
  CityPlaceNames class >> seas [ ^#('Côte d''Opaline' 'Côte des Genêts' 'Baie d''Armel' 'Grande Anse' 'Côte Sauve') ]
  CityPlaceNames class >> saints [
    ^#('Aubin' 'Cirq' 'Éloi' 'Jory' 'Loup' 'Maur' 'Privat' 'Rémi' 'Vaast' 'Viance' 'Gildas' 'Honorat' 'Sever' 'Flour' 'Amans' 'Brieuc')
  ]
  CityPlaceNames class >> heads [
    ^#('Mont' 'Roche' 'Val' 'Bel' 'Clair' 'Haute' 'Neu' 'Grand' 'Fontaine' 'Mar' 'Aigue' 'Beau' 'Chante' 'Ver' 'Cour' 'Ar')
  ]
  CityPlaceNames class >> tails [
    ^#('fort' 'mont' 'ville' 'bourg' 'pré' 'rive' 'combe' 'vigne' 'noy' 'lieu' 'court' 'gny' 'zac' 'val' 'loup' 'sac')
  ]
  once: aBlock [
    | n guard |
    guard := 0.
    [n := aBlock value. guard := guard + 1. (used includes: n) and: [guard < 200]] whileTrue.
    used add: n.
    ^n
  ]
  townOn: aRiver relief: aRelief [
    ^self once: [| base k |
      base := (r below: 4) = 0
        ifTrue: ['Saint-' , (r pick: self class saints)]
        ifFalse: [(r pick: self class heads) , (r pick: self class tails)].
      k := r below: 5.
      (k = 0 and: [aRelief ~~ #coast]) ifTrue: [base , '-sur-' , aRiver] ifFalse: [
        (k = 0 and: [aRelief == #coast]) ifTrue: [base , '-sur-Mer'] ifFalse: [
          k = 1 ifTrue: [base , (r pick: #('-le-Vieux' '-le-Haut' '-les-Bois' '-la-Chapelle'))] ifFalse: [base]]]]
  ]
  "a free name of the list; when all are taken, one of the quarters, hamlets or estates"
  from: aList [
    | free |
    free := aList reject: [:x | used includes: x].
    free isEmpty ifTrue: [free := CityBlueprint quarterNames , CityBlueprint hamletNames , CityBlueprint estateNames reject: [:x | used includes: x]].
    ^self once: [r pick: free]
  ]
]

"--- a town drawn from a seed"
Object subclass: CityBlueprint [
  | r tier population relief river eras culture profile name districts employers neighbours members party names debt savings origin files |
  CityBlueprint class >> tiers [ ^#(#village #smallTown #midTown #largeCity #metropolis) ]
  CityBlueprint class >> seed: anInteger options: anOptions [ ^(self new setRandom: (CityRandom seed: anInteger stream: #blueprint)) draw: anOptions ]
  setRandom: aRandom [ r := aRandom ]
  "per tier: inhabitants low and high, districts low and high"
  CityBlueprint class >> sizes [ ^#(#(250 1700 2 4) #(2300 8800 3 6) #(11500 44000 5 9) #(56000 210000 7 12) #(270000 800000 9 14)) ]
  tier [ ^tier ]
  population [ ^population ]
  relief [ ^relief ]
  eras [ ^eras ]
  culture [ ^culture ]
  profile [ ^profile ]
  name [ ^name ]
  "{id. name. kind. inhabitants}"
  districts [ ^districts ]
  neighbours [ ^neighbours ]
  members [ ^members ]
  party [ ^party ]
  origin [ ^origin ]
  files [ ^files ]
  "debt and yearly net savings the town starts with, in euros per inhabitant"
  debt [ ^debt ]
  savings [ ^savings ]
  isLarge [ ^#(#midTown #largeCity #metropolis) includes: tier ]
  has: anEra [ ^eras anySatisfy: [:e | e first == anEra] ]
  isIndustrial [ ^(self has: #textile) or: [(self has: #mining) or: [self has: #steel]] ]
  draw: anOptions [
    | size |
    tier := anOptions startTier == #any ifTrue: [self class tiers at: (r pickIndex: #(25 25 25 15 10))] ifFalse: [anOptions startTier].
    size := self class sizes at: (self class tiers indexOf: tier).
    "more small towns than large ones in a tier"
    population := (r between: size first and: (size at: 2)) min: (r between: size first and: (size at: 2)).
    self drawGeography.
    self drawHistory.
    self drawCulture.
    self drawProfile: anOptions.
    self drawDistricts: (r between: (size at: 3) and: (size at: 4)).
    self drawEconomy.
    self drawNeighbours.
    self drawFiles.
    origin := CityOrigin relief: relief river: river eras: eras culture: culture profile: profile.
    origin placeSites: (districts collect: [:d | d first]) random: r.
    origin employers: employers; files: files
  ]
  drawGeography [
    relief := CityOrigin reliefs at: (r pickIndex: #(20 20 35 25)).
    names := CityPlaceNames random: r.
    river := relief == #coast ifTrue: [r pick: CityPlaceNames seas] ifFalse: [r pick: CityPlaceNames rivers].
    name := names townOn: river relief: relief
  ]
  "one founding era, then the industrial, modern and recent ones the size allows"
  drawHistory [
    | pickEra |
    eras := OrderedCollection new.
    pickEra := [:kind | | cands e |
      cands := CityOrigin eraSpecs select: [:a | (a at: 2) == kind and: [((a at: 5) isNil or: [(a at: 5) includes: relief]) and: [(self has: a first) not]]].
      "a village has no university and no housing estates"
      self isLarge ifFalse: [cands := cands reject: [:a | #(#university #estates #steel) includes: a first]].
      cands isEmpty ifFalse: [
        e := r pick: cands.
        eras add: {e first. r between: (e at: 3) and: (e at: 4)}]].
    pickEra value: #founding.
    ((r chance: 600) or: [self isLarge]) ifTrue: [pickEra value: #industry].
    (self isLarge and: [r chance: 500]) ifTrue: [pickEra value: #industry].
    self isLarge ifTrue: [pickEra value: #modern].
    pickEra value: #recent.
    (r chance: 300) ifTrue: [pickEra value: #recent].
    eras := (eras asSortedCollection: [:a :b | (a at: 2) <= (b at: 2)]) asArray
  ]
  drawCulture [
    culture := CityOrigin cultures at: (r pickIndex: (self isIndustrial
      ifTrue: [#(10 55 25 10)]
      ifFalse: [self isLarge ifTrue: [#(30 10 45 15)] ifFalse: [#(40 10 20 30)]])).
    party := culture == #conservative ifTrue: [#right] ifFalse: [culture == #workers ifTrue: [#left]
      ifFalse: [culture == #independent ifTrue: [#centre] ifFalse: [r pick: #(#left #centre #right)]]]
  ]
  drawProfile: anOptions [
    profile := anOptions profile ifNil: [
      CityOrigin profiles at: (r pickIndex: (anOptions darkTimes ifTrue: [#(30 40 30)] ifFalse: [#(55 45 0)]))].
    (profile == #dark and: [anOptions darkTimes not]) ifTrue: [^CityError signal: 'city: a dark profile needs the option darkTimes']
  ]
  CityBlueprint class >> hamletNames [
    ^#('Les Combes' 'La Fage' 'Le Moulin' 'Les Vignes' 'La Borie' 'Font-Haute' 'Les Granges' 'Le Mas' 'La Croix' 'Les Chênes' 'Pech-Redon' 'La Lande')
  ]
  CityBlueprint class >> quarterNames [
    ^#('Les Coteaux' 'Saint-Roch' 'Le Faubourg' 'Les Jardins' 'La Colline' 'Les Remparts' 'Le Pont-Neuf' 'Bellevue' 'Les Halles' 'La Chartreuse'
       'Le Quai' 'Sainte-Barbe' 'La Pépinière' 'Les Capucins' 'Le Belvédère' 'La Madeleine')
  ]
  CityBlueprint class >> estateNames [ ^#('Les Tilleuls' 'Les Cités' 'La Plaine' 'Le Mirail' 'Les Peupliers' 'La Duchère' 'Le Grand Pré' 'Les Alouettes') ]
  CityBlueprint class >> zoneNames [ ^#('La Zone' 'Les Aulnes' 'Le Parc d''activités' 'La Rocade') ]
  "the districts the eras left first, then ordinary ones; inhabitants shared by weight"
  drawDistricts: n [
    | specs weights total left |
    specs := OrderedCollection new.
    specs add: {(tier == #village ifTrue: ['Le Bourg'] ifFalse: [(self has: #fortified) ifTrue: ['La Cité'] ifFalse: ['Centre']]). #centre. 30 + (r below: 16)}.
    self isLarge | (tier == #smallTown) ifTrue: [
      #(#(#railway 'La Gare' #district) #(#port 'Le Port' #district) #(#mining 'Les Corons' #estate) #(#textile 'La Filature' #estate)
        #(#steel 'Les Forges' #estate) #(#university 'Le Campus' #district) #(#estates 'Les Grands Ensembles' #estate) #(#suburbs 'Les Lotissements' #district)) do: [:a |
        ((self has: a first) and: [specs size < n]) ifTrue: [specs add: {a at: 2. a at: 3. 8 + (r below: 14)}]]].
    [specs size < n] whileTrue: [| k |
      tier == #village
        ifTrue: [specs add: {names from: self class hamletNames. #hamlet. 8 + (r below: 14)}]
        ifFalse: [
          k := r pickIndex: (self isLarge ifTrue: [#(50 25 15 10)] ifFalse: [#(50 5 5 40)]).
          specs add: (k = 1 ifTrue: [{names from: self class quarterNames. #district. 8 + (r below: 14)}] ifFalse: [
            k = 2 ifTrue: [{names from: self class estateNames. #estate. 10 + (r below: 14)}] ifFalse: [
            k = 3 ifTrue: [{names from: self class zoneNames. #activity. 3 + (r below: 5)}] ifFalse: [
            {names from: self class hamletNames. #hamlet. 4 + (r below: 6)}]]])]].
    total := specs inject: 0 into: [:s :x | s + (x at: 3)].
    left := population.
    weights := specs collect: [:x | | p | p := population * (x at: 3) // total. left := left - p. p].
    weights at: 1 put: (weights at: 1) + left.
    districts := (1 to: n) asArray collect: [:i | {i. (specs at: i) first. (specs at: i) at: 2. weights at: i}]
  ]
  CityBlueprint class >> firmNames [ ^#('Vernier' 'Castan' 'Lormeau' 'Destaing' 'Halbrun' 'Morvane' 'Piquemal' 'Saurel' 'Tessandier' 'Grandval' 'Ormont' 'Bellair') ]
  "percent of the jobs per sector (centreRetail bigRetail crafts industry services tourism), then the
   named employers; the debt and the savings the past left"
  sectorShares [
    | s add |
    s := #(17 10 8 21 36 8) copy.
    add := [:i :k | s at: i put: ((s at: i) + k max: 2)].
    self isIndustrial ifTrue: [add value: 4 value: 12. add value: 5 value: -8. add value: 6 value: -4].
    (self has: #decline) ifTrue: [add value: 4 value: -8. add value: 5 value: 8].
    ((self has: #tourism) or: [self has: #spa]) ifTrue: [add value: 6 value: 10. add value: 4 value: -10].
    (self has: #university) ifTrue: [add value: 5 value: 8. add value: 4 value: -8].
    (self has: #suburbs) ifTrue: [add value: 2 value: 6. add value: 1 value: -6].
    add value: 5 value: 100 - (s inject: 0 into: [:a :b | a + b]).
    ^s
  ]
  drawEconomy [
    | jobs kinds |
    "about 45 inhabitants in 100 have a job"
    jobs := population * 45 // 100.
    kinds := OrderedCollection new.
    self isIndustrial ifTrue: [kinds add: #(#industry 'Établissements ' 12)].
    (self has: #university) ifTrue: [kinds add: #(#services 'Université de ' 6)].
    ((self has: #tourism) or: [self has: #spa]) ifTrue: [kinds add: #(#tourism 'Thermes et hôtels ' 4)].
    kinds add: #(#services 'Centre hospitalier ' 8); add: #(#bigRetail 'Hypermarché ' 3); add: #(#crafts 'Entreprise ' 1).
    "a small town has no hospital"
    tier == #smallTown ifTrue: [kinds := kinds collect: [:k | (k at: 2) = 'Centre hospitalier ' ifTrue: [#(#services 'Maison de retraite ' 8)] ifFalse: [k]]].
    tier == #village ifTrue: [kinds := OrderedCollection with: #(#crafts 'Menuiserie ' 4)].
    employers := (kinds collect: [:k |
      {((k at: 2) = 'Université de ' ifTrue: [(k at: 2) , name] ifFalse: [(k at: 2) , (names from: self class firmNames)]).
        k first. (jobs * (k at: 3) // 100 max: 3)}]) asArray.
    debt := 150 + (r below: 350) + (self isLarge ifTrue: [400] ifFalse: [0]) + (self isIndustrial ifTrue: [200] ifFalse: [0]) + ((self has: #decline) ifTrue: [300] ifFalse: [0]).
    "from the small town on, the shocks of the first two years cost more than a village's (balance, step 16)"
    savings := 15 + (r below: 50) - ((self has: #decline) ifTrue: [10] ifFalse: [0]) + (tier == #village ifTrue: [0] ifFalse: [30])
  ]
  drawNeighbours [
    | n |
    n := 2 + (r below: 3).
    neighbours := (1 to: n) asArray collect: [:i |
      {names townOn: river relief: relief.
        (i = 1 ifTrue: [population * (150 + (r below: 150)) // 100 max: 3500] ifFalse: [population * (20 + (r below: 50)) // 100 max: 400]).
        1500 + ((r below: 11) * 100). (r between: -15 and: 15). i = 1}].
    members := #().
    tier == #metropolis ifTrue: [self drawMembers]
  ]
  "the communes of a metropolis: the central city, two to four barons and the others"
  drawMembers [
    | out barons left count parties |
    parties := #(#left #centre #right).
    out := OrderedCollection new.
    out add: {name. population * 42 // 100. party. 10. true}.
    barons := 2 + (r below: 3).
    left := population - (population * 42 // 100).
    barons timesRepeat: [| p |
      p := population * (r between: 4 and: 7) // 100.
      left := left - p.
      out add: {names townOn: river relief: relief. p. r pick: parties. r between: -15 and: 15. true}].
    count := 10 + (r below: 25).
    count to: 1 by: -1 do: [:i | | p |
      p := i = 1 ifTrue: [left] ifFalse: [left // i * (r between: 60 and: 140) // 100].
      left := left - p.
      out add: {names townOn: river relief: relief. p. r pick: parties. r between: -15 and: 25. false}].
    members := out asArray
  ]
  "three to ten files: what the eras left first, then the ordinary troubles of a handover"
  drawFiles [
    | pool n out suffix |
    pool := OrderedCollection new.
    pool add: #inheritedLawsuit; add: #inheritedSite; add: #inheritedContract; add: #inheritedPromise; add: #inheritedLeak; add: #inheritedArchives; add: #inheritedBills; add: #inheritedAsbestos.
    out := OrderedCollection new.
    (self isIndustrial or: [self has: #decline]) ifTrue: [out add: #inheritedWasteland].
    (self has: #fortified) | (self has: #abbey) ifTrue: [out add: #inheritedMonument].
    n := tier == #village ifTrue: [3 + (r below: 2)] ifFalse: [4 + (r below: (self isLarge ifTrue: [7] ifFalse: [3]))].
    [out size < n and: [pool notEmpty]] whileTrue: [out add: (pool removeIndex: (r below: pool size) + 1)].
    suffix := self isLarge ifTrue: ['Large'] ifFalse: [''].
    files := (out collect: [:k | (k , suffix) asSymbol]) asArray
  ]
]

"--- the past of the scenarios: {relief. river. culture. eras}"
DyingVillage extend [
  past [ ^#(#mountain 'Aubrette' #conservative #(#(#market 1210) #(#decline 1982))) ]
  originFor: c [
    | p o |
    p := self past.
    o := CityOrigin relief: p first river: (p at: 2) eras: (p at: 4) culture: (p at: 3) profile: (c options darkTimes ifTrue: [#dark] ifFalse: [#calm]).
    o placeSites: (c districts collect: [:d | d id]) random: (CityRandom seed: c seed stream: #sites).
    ^o
  ]
]
CommuterTown extend [ past [ ^#(#plain 'Serre' #swing #(#(#market 1180) #(#railway 1857) #(#suburbs 1994))) ] ]
MidTown extend [ past [ ^#(#river 'Clairette' #swing #(#(#port 1270) #(#textile 1824) #(#railway 1852) #(#suburbs 1988))) ] ]
IndustrialCity extend [ past [ ^#(#river 'Fonde' #workers #(#(#market 1130) #(#steel 1871) #(#estates 1962) #(#decline 1984))) ] ]
MineTown extend [ past [ ^#(#mountain 'Cuivre' #workers #(#(#market 1305) #(#mining 1851))) ] ]
BaronsMetropolis extend [ past [ ^#(#river 'Orne' #swing #(#(#fortified 1090) #(#textile 1810) #(#railway 1846) #(#estates 1965) #(#university 1971) #(#renewal 2008))) ] ]
HomeFrontTown extend [ past [ ^#(#river 'Loue' #conservative #(#(#fortified 1160) #(#steel 1889) #(#rebuilding 1947))) ] ]

"--- the sandbox: the blueprint as a scenario"
DyingVillage subclass: SandboxTown [
  | plan |
  key [ ^#sandbox ]
  plan [ ^plan ]
  cityName [ ^plan name ]
  districtsSpec [ ^plan districts ]
  mayorParty [ ^plan party ]
  neighbours [ ^plan neighbours ]
  tierIndex [ ^CityBlueprint tiers indexOf: plan tier ]
  isLarge [ ^plan isLarge ]
  exodus [ ^plan tier == #village ifTrue: [(plan has: #decline) ifTrue: [-1] ifFalse: [0]] ifFalse: [(plan has: #suburbs) & (plan tier == #smallTown) ifTrue: [2] ifFalse: [0]] ]
  segmentSharesOf: aDistrictSpec [
    | k |
    plan tier == #village ifTrue: [^super segmentSharesOf: aDistrictSpec].
    k := aDistrictSpec at: 3.
    (aDistrictSpec at: 2) = 'Le Campus' ifTrue: [^#(10 4 20 36 10 8 4 8)].
    k == #centre ifTrue: [^#(14 10 18 8 12 14 10 14)].
    k == #hamlet ifTrue: [^#(18 10 12 2 8 28 14 8)].
    k == #estate ifTrue: [^#(26 4 16 6 4 16 2 26)].
    k == #activity ifTrue: [^#(22 6 20 6 8 16 4 18)].
    ^#(20 12 18 5 13 15 9 8)
  ]
  bandShares [
    plan tier == #village ifTrue: [^super bandShares].
    ^#(#(40 8 30 22 0) #(36 6 34 24 0) #(10 60 30 0 0) #(0 100 0 0 0) #(15 20 40 25 0) #(0 0 0 30 70) #(0 0 0 30 70) #(22 20 24 24 10))
  ]
  servicesSpec [
    | r |
    r := CityRandom seed: plan population * 31 + plan debt stream: #services.
    ^City services collect: [:k | {k. (r between: 35 and: 62) - ((plan has: #decline) ifTrue: [5] ifFalse: [0])}]
  ]
  resourcesSpec [
    (plan has: #mining) ifTrue: [| jobs |
      jobs := plan population * 4 // 100.
      ^{{#mine. #copper. 1200 + (plan debt). 10. jobs. jobs * 100. 75}}].
    plan relief == #mountain ifTrue: [^#(#(#forest #timber nil 1 20 3000 0))].
    ^#()
  ]
  "the council by the country's seat table: two thirds to the mayor's list, spread over the districts"
  council [ ^CountryModel generic seatsFor: plan population ]
  deputies [ ^self council * 3 // 10 max: 2 ]
  majoritySize [ ^self council * (plan culture == #swing ifTrue: [60] ifFalse: [70]) // 100 - 1 - self deputies max: 1 ]
  spread: n from: k [ | ds | ds := plan districts. ^(1 to: n) asArray collect: [:i | (ds at: i + k \\ ds size + 1) first] ]
  majorityDistricts [ ^self spread: self majoritySize from: 0 ]
  oppositionDistricts [ ^self spread: self council - 1 - self deputies - self majoritySize from: 1 ]
  figures [
    self isLarge ifTrue: [^#(#teacher #developer #correspondent #subprefect #banker #shopkeeper #clubPresident #residents #landlord #editor #employer #environmentalists)].
    plan tier == #smallTown ifTrue: [^#(#teacher #farmer #developer #correspondent #subprefect #banker #shopkeeper #clubPresident #residents #landlord #editor)].
    ^super figures
  ]
  "amounts per inhabitant of the tier; what is missing or too much is settled once the staff is in"
  fillBudget: b city: c [
    | i p at |
    i := self tierIndex. p := plan population.
    at := [:row | row at: i].
    b rate: #property put: (at value: #(2200 2100 2400 2600 2600)); rate: #secondHomes put: 1200; rate: #business put: (at value: #(2000 2100 2200 2200 2200)).
    b base: #property perInhabitant: (at value: #(1500 1500 3000 3000 3000));
      base: #secondHomes perInhabitant: ((plan relief == #coast or: [plan relief == #mountain]) ifTrue: [300] ifFalse: [110]);
      base: #business perInhabitant: (at value: #(95 160 420 480 700)).
    b fees at: #canteen put: (at value: #(300 900 300 300 300)); at: #hall put: p * 2 + 2000.
    b spending: #maintenance put: p * (at value: #(78 77 105 108 87)); spending: #general put: p * (at value: #(195 185 178 183 217));
      spending: #subsidies put: p * (at value: #(19 20 53 50 43)); spending: #intercommunal put: p * (at value: #(62 56 35 33 0)).
    b cash: p * (40 + (plan savings * 2)).
    c loans add: (CityLoan id: c newId principal: p * plan debt * 13 // 10 remaining: p * plan debt rateBp: 350 years: 25)
  ]
  setUp: c [
    plan := CityBlueprint seed: c seed options: c options.
    super setUp: c
  ]
  originFor: c [ ^plan origin ]
  setUpStory: c [
    | tier r week |
    tier := plan tier.
    c tier: tier.
    tier == #village ifFalse: [c media add: CityMedia paper].
    tier == #village ifTrue: [
      c hints add: (CityHint key: #signBook condition: #(#decided)); add: (CityHint key: #budget condition: #(#budgetVoted))].
    self isLarge ifTrue: [
      c buildTownHall.
      c buildDirections.
      c townPlan addSocialUnits: plan population * 8 // 100.
      c startEconomyAgents: plan population * 17 // 1000 sectors: (self jobsIn: c).
      (plan has: #decline) ifTrue: [(c economy sector: #industry) health: 30]].
    (tier == #largeCity or: [tier == #metropolis]) ifTrue: [c buildSatellites].
    tier == #metropolis ifTrue: [c startMetroMembers: plan members].
    "the mood the past left"
    plan culture == #swing ifTrue: [c opinion: #integrity by: -4 for: #all].
    (plan has: #decline) ifTrue: [c opinion: #jobs by: -8 for: #all].
    self setUpCharacters: c.
    self setUpProfile: c.
    "the files of the handover, one after the other"
    r := CityRandom seed: c seed stream: #files.
    week := 0.
    plan files do: [:k | week := week + 1 + (r below: 4). c scheduled add: {week. #event. k}].
    self balance: c.
    c info newWeek: c attentionCapacity
  ]
  "jobs for nine working people in ten, shared by the town's past"
  jobsIn: c [ | jobs | jobs := c actives * 92 // 100 - c resourceJobs max: 1. ^(plan sectorShares collect: [:k | jobs * k // 100]) asArray ]
  "some of the staff were the previous mayor's: one in four holds it against the new one"
  setUpCharacters: c [
    | r |
    r := CityRandom seed: c seed stream: #handover.
    c posts do: [:p | | who |
      who := p holder isNil ifTrue: [nil] ifFalse: [c person: p holder].
      (who notNil and: [(r below: 4) = 0]) ifTrue: [who loyalty: (r between: -60 and: -15)]].
    (r chance: 400) ifTrue: [c createAffair: #conflictOfInterest gravity: (r between: 15 and: 40) target: #deputy]
  ]
  setUpProfile: c [
    plan profile == #calm ifTrue: [^self].
    c world climate: (c world climate max: 15).
    c nation opinion: -10.
    c proposeLaw: #grantCut.
    plan profile == #dark ifTrue: [
      c scheduled add: #(30 #regime #emergency); add: #(70 #regime #authoritarian); add: #(190 #regime #transition)]
  ]
  "the yearly net savings of the blueprint: the gap is a fee of the town's services, or a charge"
  balance: c [
    | gap |
    gap := plan population * plan savings - c netSavings.
    gap > 0 ifTrue: [c budget recurring add: {#revenue. #serviceFees. gap. 2099}].
    gap < 0 ifTrue: [c budget recurring add: {#expense. #inheritedCharges. gap negated. 2099}]
  ]
]

"--- the day after the scandal: the mayor was indicted, the town hall is undermined"
MidTown subclass: AfterScandal [
  cityName [ ^'Castelmaure' ]
  key [ ^#afterScandal ]
  districtsSpec [
    ^#(#(1 'Centre' #centre 6500) #(2 'Les Remparts' #district 4500) #(3 'La Filature' #estate 5500) #(4 'La Gare' #district 4000) #(5 'Les Aulnes' #activity 1500))
  ]
  past [ ^#(#river 'Maure' #conservative #(#(#fortified 1120) #(#textile 1831) #(#railway 1855) #(#decline 1979))) ]
  mayorParty [ ^#centre ]
  neighbours [ ^#(#('Vernoy' 31000 2300 -15 true) #('Saint-Amans' 5200 1800 5 false) #('Courlieu' 2600 1700 0 false)) ]
  "a divided majority: a good part of it owed its seats to the former mayor"
  majorityDistricts [ ^#(1 1 2 2 3 3 4 1 2 3 4) ]
  oppositionDistricts [ ^#(1 1 2 3 3 4 5 1 2 3 4) ]
  setUpStory: c [
    | r |
    super setUpStory: c.
    r := CityRandom seed: c seed stream: #handover.
    "trust is low, and half of the heads of service hide what they know"
    c opinion: #integrity by: -35 for: #all.
    c scandalRisk: 40.
    c posts do: [:p | | who |
      who := p holder isNil ifTrue: [nil] ifFalse: [c person: p holder].
      (who notNil and: [(r below: 2) = 0]) ifTrue: [who loyalty: (r between: -70 and: -25)]].
    c vacate: #finance.
    c createAffair: #riggedTender gravity: 45 target: #deputy.
    c budget cash: 900000.
    c scheduled add: #(1 #event #scandalHandover); add: #(4 #event #inheritedBillsLarge); add: #(7 #event #inheritedArchivesLarge);
      add: #(12 #event #inheritedLawsuitLarge); add: #(20 #event #scandalTrial).
    c info newWeek: c attentionCapacity
  ]
]

"--- the files of a handover, in two sizes (the same amounts times twelve from the mid-size town on)"
CityEventCatalog extend [
  CityEventCatalog class >> handoverTemplates [
    ^#(
      #(#inheritedLawsuit 0 0 8 #integrity #settle #() #(
        #(#settle #(#(#cash -12000) #(#opinion #integrity 1 #all)))
        #(#fight #(#(#cash -4000) #(#chain #inheritedRuling 40)))))
      #(#inheritedRuling 0 0 4 #integrity #pay #() #(
        #(#pay #(#(#cash -22000)))
        #(#deal #(#(#cash -15000) #(#opinion #integrity -3 #all)))))
      #(#inheritedSite 0 0 10 #living #finish #() #(
        #(#finish #(#(#project #inheritedSite 90000 40 40 #buildings 12) #(#opinion #living 3 #all)))
        #(#stop #(#(#cash -10000) #(#opinion #living -5 #all)))))
      #(#inheritedContract 0 0 8 #cleanliness #renew #() #(
        #(#renew #(#(#yearly #expense #wasteContract 6000 6) #(#service #cleanliness 4)))
        #(#tender #(#(#cash -3000) #(#yearly #expense #wasteContract 2000 6)))
        #(#leave #(#(#service #cleanliness -10)))))
      #(#inheritedPromise 0 0 8 #living #explain #() #(
        #(#keep #(#(#cash -15000) #(#opinion #living 4 #all)))
        #(#explain #(#(#opinion #living -2 #all) #(#opinion #integrity 1 #all)))))
      #(#inheritedLeak 0 0 10 #health #patch #() #(
        #(#replace #(#(#project #waterNetwork 80000 30 45 #health 10)))
        #(#patch #(#(#cash -6000) #(#service #health -2)))))
      #(#inheritedArchives 0 0 6 #integrity #search #() #(
        #(#search #(#(#cash -2000) #(#risk -5)))
        #(#report #(#(#opinion #integrity 3 #all) #(#relation #council -5)))
        #(#ignore #(#(#risk 10)))))
      #(#inheritedBills 0 0 4 #taxes #pay #() #(
        #(#pay #(#(#cash -14000)))
        #(#spread #(#(#yearly #expense #oldBills 6000 3)))))
      #(#inheritedAsbestos 0 0 6 #school #remove #() #(
        #(#remove #(#(#project #asbestos 60000 50 20 #school 8) #(#opinion #school 3 #(#modestFamilies #wealthyFamilies))))
        #(#seal #(#(#cash -4000) #(#opinion #school -6 #(#modestFamilies #wealthyFamilies))))))
      #(#inheritedWasteland 0 0 12 #living #fence #() #(
        #(#clean #(#(#project #wasteland 100000 50 60 #cleanliness 10) #(#opinion #living 4 #all)))
        #(#sell #(#(#cash 20000) #(#opinion #living -3 #all)))
        #(#fence #(#(#cash -2000)))))
      #(#inheritedMonument 0 0 12 #living #wait #() #(
        #(#restore #(#(#project #monument 120000 60 70 #leisure 12) #(#opinion #living 4 #(#modestRetirees #wealthyRetirees #executives))))
        #(#wait #(#(#opinion #living -2 #all))))))
  ]
  "an event at a size: keys get the suffix, amounts the factor"
  CityEventCatalog class >> event: a suffix: aString factor: k [
    ^{(a first , aString) asSymbol. a at: 2. a at: 3. a at: 4. a at: 5. a at: 6. a at: 7.
      (a at: 8) collect: [:o | {o first. (o at: 2) collect: [:e | | x |
        x := e copy.
        e first == #cash ifTrue: [x at: 2 put: (e at: 2) * k].
        e first == #project ifTrue: [x at: 3 put: (e at: 3) * k].
        e first == #yearly ifTrue: [x at: 4 put: (e at: 4) * k].
        e first == #chain ifTrue: [x at: 2 put: ((e at: 2) , aString) asSymbol].
        x]}]}
  ]
  CityEventCatalog class >> handoverData [
    ^(self handoverTemplates collect: [:a | self event: a suffix: '' factor: 1])
      , (self handoverTemplates collect: [:a | self event: a suffix: 'Large' factor: 12])
      , #(
      #(#scandalHandover 0 0 3 #integrity #continuity #() #(
        #(#audit #(#(#cash -60000) #(#opinion #integrity 8 #all) #(#relation #council -15) #(#risk -15)))
        #(#purge #(#(#opinion #integrity 5 #all) #(#vacancy #works) #(#vacancy #urbanism) #(#relation #council -5)))
        #(#continuity #(#(#opinion #integrity -6 #all) #(#relation #council 10) #(#risk 15)))))
      #(#scandalTrial 0 0 5 #integrity #silent #() #(
        #(#civilParty #(#(#cash -40000) #(#opinion #integrity 8 #all) #(#relation #council -10) #(#chain #scandalVerdict 45)))
        #(#silent #(#(#opinion #integrity -5 #all) #(#chain #scandalVerdict 45)))))
      #(#scandalVerdict 0 0 4 #integrity #note #() #(
        #(#reform #(#(#flag #ethics) #(#opinion #integrity 6 #all) #(#cash -30000)))
        #(#note #(#(#opinion #integrity -2 #all)))))
      #(#logoChange 6 0 12 #living #keep #(#(#after 30)) #(
        #(#change #(#(#cash -90000) #(#flag #newLogo) #(#opinion #taxes -3 #all) #(#opinion #living 2 #(#youngWorkers #executives))))
        #(#arms #(#(#cash -10000) #(#flag #armsOnly) #(#opinion #living 2 #(#modestRetirees #wealthyRetirees))))
        #(#keep #()))))
  ]
  CityEventCatalog class >> handoverTexts [
    | base |
    base := #(
      #(#inheritedLawsuit 'Un contentieux hérité' 'An inherited lawsuit'
        'Une entreprise évincée d''un marché attaque la commune. L''affaire date de votre prédécesseur.' 'A firm turned down for a contract is suing the town. The case dates back to your predecessor.'
        #(#settle 'Transiger' 'Settle') #(#fight 'Aller au tribunal' 'Go to court'))
      #(#inheritedRuling 'Le tribunal a tranché' 'The court has ruled'
        'La commune perd le procès de l''entreprise évincée.' 'The town loses the case brought by the firm.'
        #(#pay 'Payer' 'Pay') #(#deal 'Négocier un montant confidentiel' 'Negotiate a confidential amount'))
      #(#inheritedSite 'Un chantier à l''arrêt' 'A stopped building site'
        'Des murs sans toit : le chantier de votre prédécesseur attend une décision.' 'Walls without a roof: your predecessor''s site waits for a decision.'
        #(#finish 'Terminer le bâtiment' 'Finish the building') #(#stop 'Démonter' 'Take it down'))
      #(#inheritedContract 'Un contrat arrive à échéance' 'A contract is running out'
        'La collecte des déchets doit être renouvelée dans deux mois.' 'Waste collection must be renewed within two months.'
        #(#renew 'Reconduire le prestataire' 'Renew the contractor') #(#tender 'Relancer un appel d''offres' 'Call for tenders again') #(#leave 'Attendre' 'Wait'))
      #(#inheritedPromise 'Une promesse qui n''est pas la vôtre' 'A promise that is not yours'
        'Une association réclame la salle que l''ancien maire lui avait promise par écrit.' 'An association asks for the hall the former mayor had promised in writing.'
        #(#keep 'Tenir la promesse' 'Keep the promise') #(#explain 'Expliquer le refus' 'Explain the refusal'))
      #(#inheritedLeak 'Le réseau d''eau fuit' 'The water network leaks'
        'Un tiers de l''eau se perd dans des tuyaux d''avant-guerre.' 'A third of the water is lost in pre-war pipes.'
        #(#replace 'Remplacer le réseau' 'Replace the network') #(#patch 'Réparer au fil de l''eau' 'Patch it as it goes'))
      #(#inheritedArchives 'Des archives introuvables' 'Missing archives'
        'Trois années de délibérations manquent dans les armoires.' 'Three years of council decisions are missing from the cabinets.'
        #(#search 'Faire chercher' 'Have them searched') #(#report 'Le signaler au préfet' 'Report it to the prefect') #(#ignore 'Ne rien dire' 'Say nothing'))
      #(#inheritedBills 'Des factures dans un tiroir' 'Bills in a drawer'
        'Des fournisseurs attendent d''être payés depuis l''an dernier. Les comptes présentés n''en disaient rien.' 'Suppliers have been waiting for payment since last year. The accounts shown to you did not say so.'
        #(#pay 'Payer maintenant' 'Pay now') #(#spread 'Étaler sur trois ans' 'Spread over three years'))
      #(#inheritedAsbestos 'De l''amiante à l''école' 'Asbestos at the school'
        'Un diagnostic oublié signale de l''amiante dans un préau.' 'A forgotten survey reports asbestos in a covered playground.'
        #(#remove 'Désamianter' 'Remove it') #(#seal 'Condamner le préau' 'Seal the area'))
      #(#inheritedWasteland 'La friche' 'The wasteland'
        'L''ancienne usine tombe en ruine au bord de la ville.' 'The old factory is falling down at the edge of town.'
        #(#clean 'Dépolluer et reconvertir' 'Clean it up and reuse it') #(#sell 'Vendre en l''état' 'Sell it as it is') #(#fence 'Clôturer' 'Fence it off'))
      #(#inheritedMonument 'Le monument se fissure' 'The monument is cracking'
        'L''architecte des bâtiments anciens demande des travaux sur le plus vieux monument de la ville.' 'The heritage architect asks for works on the town''s oldest monument.'
        #(#restore 'Restaurer' 'Restore it') #(#wait 'Attendre' 'Wait'))).
    ^base , (base collect: [:t | | x | x := t copy. x at: 1 put: (t first , 'Large') asSymbol. x]) , #(
      #(#scandalHandover 'Votre premier jour' 'Your first day'
        'Votre prédécesseur a été mis en examen. Les bureaux chuchotent, des cartons ont disparu, et la presse attend en bas.' 'Your predecessor has been indicted. The offices whisper, boxes have gone and the press is waiting downstairs.'
        #(#audit 'Commander un audit complet' 'Order a full audit') #(#purge 'Écarter deux directeurs' 'Remove two directors') #(#continuity 'Rassurer les équipes' 'Reassure the staff'))
      #(#scandalTrial 'Le procès de l''ancien maire' 'The former mayor''s trial'
        'Le procès s''ouvre. La ville peut se porter partie civile.' 'The trial opens. The town can join the case as a plaintiff.'
        #(#civilParty 'Se porter partie civile' 'Join the case') #(#silent 'Garder le silence' 'Stay silent'))
      #(#scandalVerdict 'Le verdict' 'The verdict'
        'L''ancien maire est condamné. Les habitants attendent un geste.' 'The former mayor is convicted. People expect a gesture.'
        #(#reform 'Adopter une charte éthique' 'Adopt an ethics charter') #(#note 'Prendre acte' 'Take note'))
      #(#logoChange 'Un nouveau logo ?' 'A new logo?'
        'Une agence propose une identité visuelle « plus dynamique ».' 'An agency offers a "more dynamic" visual identity.'
        #(#change 'Changer de logo (90 k€)' 'Change the logo (90 k€)') #(#arms 'Revenir au blason (10 k€)' 'Return to the coat of arms (10 k€)') #(#keep 'Garder l''actuel' 'Keep the current one')))
  ]
]

City extend [
  "player-facing texts of the step: {key. English. French}"
  City class >> originTexts [
    ^#(
      #(#'city.line.inheritedCharges' 'Inherited charges' 'Charges héritées')
      #(#'city.line.wasteContract' 'Waste contract' 'Contrat de collecte')
      #(#'city.line.oldBills' 'Old bills' 'Anciennes factures')
      #(#'city.project.inheritedSite' 'the unfinished building' 'le bâtiment inachevé')
      #(#'city.project.waterNetwork' 'the water network' 'le réseau d''eau')
      #(#'city.project.asbestos' 'asbestos removal' 'le désamiantage')
      #(#'city.project.wasteland' 'the wasteland' 'la friche')
      #(#'city.project.monument' 'the monument' 'le monument')
      #(#'city.scenario.sandbox' 'Sandbox' 'Bac à sable')
      #(#'city.scenario.afterScandal' 'The day after the scandal' 'Le lendemain du scandale')
      #(#'city.relief.coast' 'by the sea ({river})' 'au bord de la mer ({river})')
      #(#'city.relief.mountain' 'in the mountains, on the {river}' 'à la montagne, sur la {river}')
      #(#'city.relief.river' 'in the valley of the {river}' 'dans la vallée de la {river}')
      #(#'city.relief.plain' 'in the plain of the {river}' 'dans la plaine de la {river}')
      #(#'city.culture.conservative' 'a conservative town of notables' 'une ville conservatrice, de notables')
      #(#'city.culture.workers' 'a workers'' stronghold' 'un bastion ouvrier')
      #(#'city.culture.swing' 'a town that changes sides' 'une ville d''alternance')
      #(#'city.culture.independent' 'a town that votes for people, not parties' 'une ville qui vote pour des personnes, pas pour des partis')
      #(#'city.profile.calm' 'calm times' 'des temps calmes')
      #(#'city.profile.troubled' 'troubled times' 'des temps agités')
      #(#'city.profile.dark' 'dark times' 'des temps sombres')
      #(#'city.era.market' 'market town' 'bourg de marché')
      #(#'city.era.fortified' 'walled town' 'ville fortifiée')
      #(#'city.era.abbey' 'abbey' 'abbaye')
      #(#'city.era.port' 'port' 'port')
      #(#'city.era.textile' 'spinning mills' 'filatures')
      #(#'city.era.mining' 'mines' 'mines')
      #(#'city.era.steel' 'steelworks' 'aciéries')
      #(#'city.era.railway' 'the railway' 'le chemin de fer')
      #(#'city.era.spa' 'the baths' 'les thermes')
      #(#'city.era.rebuilding' 'post-war rebuilding' 'la reconstruction')
      #(#'city.era.estates' 'the great estates' 'les grands ensembles')
      #(#'city.era.university' 'the university' 'l''université')
      #(#'city.era.decline' 'the closures' 'les fermetures')
      #(#'city.era.suburbs' 'the suburbs' 'les lotissements')
      #(#'city.era.tourism' 'tourism' 'le tourisme')
      #(#'city.era.renewal' 'urban renewal' 'le renouveau'))
  ]
]

"requires: Array BaronsMetropolis City CityError CityEventCatalog CityHint CityLoan CityMedia CityObject
  CityRandom CommuterTown CountryModel DyingVillage HomeFrontTown IndustrialCity MidTown MineTown Object
  OrderedCollection"
