"City Hall (epic #734), step 1: the events of the village, as data.
 An event is a literal array, read without evaluation and checked against the closed vocabularies
 of CityCondition and CityEffects (a bad entry raises CityError):
   #(key weight cooldown deadline topic default #(conditions…) #(#(option #(effects…)) …))
 weight 0: only scheduled (chains, scenario); cooldown 0: once per game; deadline in weeks (the
 default option applies after it); topic: the one councillors care about when an option needs the
 council (effect #(#council)). Texts (title, brief, one label per option, in French and English)
 are in CityEventCatalog class >> villageTexts and registered in the I18n catalog by
 99-cityhallui.st (keys city.ev.KEY.title, .brief, .OPTION)."

CityObject subclass: CityEventDef [
  | key weight cooldown deadline topic default conditions options |
  CityEventDef class >> fromLiteral: a [
    | d |
    (a isArray and: [a size = 8]) ifFalse: [^CityError signal: 'city: bad event entry'].
    d := self new.
    d setKey: (a at: 1) weight: (a at: 2) cooldown: (a at: 3) deadline: (a at: 4) topic: (a at: 5) default: (a at: 6)
      conditions: (a at: 7) options: (a at: 8).
    ^d
  ]
  setKey: k weight: w cooldown: c deadline: dl topic: t default: df conditions: cs options: os [
    key := k. weight := w. cooldown := c. deadline := dl. topic := t. default := df. conditions := cs. options := os.
    self validate
  ]
  validate [
    (key isSymbol and: [topic isSymbol and: [default isSymbol]]) ifFalse: [^CityError signal: 'city: bad event ' , key printString].
    ((weight isInteger and: [weight between: 0 and: 1000]) and: [(cooldown isInteger and: [cooldown between: 0 and: 10000])
      and: [deadline isInteger and: [deadline between: 1 and: 520]]]) ifFalse: [^CityError signal: 'city: bad event numbers ' , key].
    (conditions isArray and: [conditions allSatisfy: [:c | CityCondition check: c]]) ifFalse: [^CityError signal: 'city: bad condition in ' , key].
    (options isArray and: [options notEmpty and: [options size <= 6]]) ifFalse: [^CityError signal: 'city: bad options in ' , key].
    options do: [:o |
      (o isArray and: [o size = 2 and: [o first isSymbol and: [(o at: 2) isArray and: [(o at: 2) size <= 20]]]])
        ifFalse: [^CityError signal: 'city: bad option in ' , key].
      ((o at: 2) allSatisfy: [:e | CityEffects check: e]) ifFalse: [^CityError signal: 'city: bad effect in ' , key , ' ' , o first]].
    (self optionKeys includes: default) ifFalse: [^CityError signal: 'city: default is not an option of ' , key]
  ]
  key [ ^key ]
  weight [ ^weight ]
  cooldown [ ^cooldown ]
  deadline [ ^deadline ]
  topic [ ^topic ]
  default [ ^default ]
  conditions [ ^conditions ]
  options [ ^options ]
  optionKeys [ ^options collect: [:o | o first] ]
  option: aKey [ ^options detect: [:o | o first == aKey] ifNone: [^CityError signal: 'city: no option ' , aKey printString] ]
  conditionsHold: aCity [ ^conditions allSatisfy: [:c | CityCondition holds: c in: aCity] ]
  isEligibleIn: aCity [
    | last |
    weight = 0 ifTrue: [^false].
    last := aCity eventLog at: key ifAbsent: [nil].
    last isNil ifFalse: [(cooldown = 0 or: [aCity week - last < cooldown]) ifTrue: [^false]].
    ^self conditionsHold: aCity
  ]
]

Object subclass: CityEventCatalog [
  | events byTier extra |
  "every event of every tier (dossiers are looked up here whatever the tier)"
  CityEventCatalog class >> all [ ^self new setEvents: ((self villageData , self townData , self politicsData , self midData , self nationData , self largeData , self warData , self handoverData) collect: [:a | CityEventDef fromLiteral: a]) ]
  CityEventCatalog class >> village [ ^self all ]
  "keys of the events drawn at random in a tier: the small town has its own and some of the village's"
  CityEventCatalog class >> keysFor: aTier [
    aTier == #smallTown ifTrue: [^(self townData collect: [:a | a first]) , self sharedKeys , (self politicsData collect: [:a | a first])].
    (aTier == #largeCity or: [aTier == #metropolis]) ifTrue: [
      ^(self largeData collect: [:a | a first]) , (self midData collect: [:a | a first]) , (self townData collect: [:a | a first]) , self sharedKeys
        , (self politicsData collect: [:a | a first]) , #(#logoChange)].
    aTier == #midTown ifTrue: [
      ^(self midData collect: [:a | a first]) , (self townData collect: [:a | a first]) , self sharedKeys , (self politicsData collect: [:a | a first]) , #(#logoChange)].
    ^self villageData collect: [:a | a first]
  ]
  CityEventCatalog class >> sharedKeys [
    ^#(#churchRoof #landSale #stormBelltower #elderDies #potholes #floodRisk #postOffice #fibre #festival #clerkLeaves
       #technicianInjured #dumping #youthClub #housingRehab #cemeteryFull #heatwave #snowstorm #bankerOffer #nephewJob #waterTaste)
  ]
  CityEventCatalog class >> fromLiterals: anArray [
    (anArray isArray and: [anArray size <= 2000]) ifFalse: [^CityError signal: 'city: bad catalog'].
    ^self new setEvents: (anArray collect: [:a | CityEventDef fromLiteral: a])
  ]
  setEvents: anArray [
    events := anArray.
    (events collect: [:e | e key]) asSet size = events size ifFalse: [^CityError signal: 'city: duplicate event key']
  ]
  events [ ^events ]
  "a mod's events (step 11, 99-cityhallmod.st): drawn in every tier, after the game's own"
  addExtra: someDefs [
    extra isNil ifTrue: [extra := OrderedCollection new].
    someDefs do: [:d |
      ((events anySatisfy: [:e | e key == d key]) or: [extra anySatisfy: [:e | e key == d key]]) ifTrue: [^CityError signal: 'city: duplicate event key'].
      extra add: d].
    byTier := nil
  ]
  "the events of a tier, in catalog order, selected once per catalog"
  eventsFor: aTier [
    byTier isNil ifTrue: [byTier := IdentityDictionary new].
    ^byTier at: aTier ifAbsent: [| keys |
      keys := (self class keysFor: aTier) asSet.
      byTier at: aTier put: (events select: [:e | keys includes: e key]) , (extra ifNil: [#()]) asArray]
  ]
  at: aKey [
    ^events detect: [:e | e key == aKey] ifNone: [
      (extra ifNil: [#()]) detect: [:e | e key == aKey] ifNone: [CityError signal: 'city: no event ' , aKey printString]]
  ]
  size [ ^events size ]
  CityEventCatalog class >> villageData [
    ^#(
      #(#schoolThreat 0 0 8 #school #accept #() #(
        #(#fight #(#(#council) #(#relation #parents 15) #(#opinion #school 10 #(#modestFamilies #wealthyFamilies)) #(#chain #schoolSaved 30) #(#chain #schoolLost 30)))
        #(#renovate #(#(#project #schoolRenovation 80000 50 26 #school 20) #(#relation #teacher 10) #(#chain #schoolSaved 30) #(#chain #schoolLost 30)))
        #(#accept #(#(#flag #schoolClosed) #(#opinion #school -30 #all) #(#migrate #modestFamilies -8) #(#exodus -3)))))
      #(#schoolSaved 0 0 4 #school #quiet #(#(#pupilsAtLeast 24) #(#noFlag #schoolClosed)) #(
        #(#celebrate #(#(#cash -1500) #(#opinion #school 10 #all) #(#relation #parents 10)))
        #(#quiet #(#(#opinion #school 5 #(#modestFamilies #wealthyFamilies))))))
      #(#schoolLost 0 0 6 #school #accept #(#(#pupilsBelow 24) #(#noFlag #schoolClosed)) #(
        #(#accept #(#(#flag #schoolClosed) #(#opinion #school -25 #all) #(#migrate #modestFamilies -10) #(#exodus -3)))
        #(#regroup #(#(#yearly #expense #schoolRegroup 15000 6) #(#service #school -15) #(#opinion #school -5 #all)))))
      #(#doctorRetires 30 0 10 #health #ignore #(#(#popAbove 300)) #(
        #(#subsidize #(#(#council) #(#yearly #expense #doctor 15000 3) #(#service #health 20) #(#opinion #health 8 #(#modestRetirees #wealthyRetirees))))
        #(#nearby #(#(#service #health 8) #(#opinion #health 3 #all)))
        #(#ignore #(#(#service #health -10) #(#opinion #health -12 #(#modestRetirees #wealthyRetirees #modestFamilies))))))
      #(#bakeryCloses 30 0 8 #jobs #ignore #() #(
        #(#buyWalls #(#(#council) #(#project #bakery 120000 40 20 #commerce 20) #(#relation #baker 20)))
        #(#subsidize #(#(#yearly #expense #bakery 8000 3) #(#service #commerce 10)))
        #(#ignore #(#(#service #commerce -20) #(#opinion #jobs -10 #all) #(#opinion #living -6 #all)))))
      #(#windTurbine 25 0 12 #living #refuse #() #(
        #(#accept #(#(#council) #(#yearly #revenue #windRent 18000 20) #(#relation #farmer 15) #(#opinion #living -10 #all)))
        #(#consult #(#(#cash -3000) #(#chain #windTurbineVote 12)))
        #(#refuse #(#(#relation #farmer -10) #(#opinion #living 3 #all)))))
      #(#windTurbineVote 0 0 6 #living #refuse #() #(
        #(#accept #(#(#council) #(#yearly #revenue #windRent 18000 20) #(#relation #farmer 15) #(#opinion #living -4 #all)))
        #(#refuse #(#(#relation #farmer -10)))))
      #(#churchRoof 20 104 10 #living #wait #() #(
        #(#repair #(#(#council) #(#project #churchRoof 120000 60 30 #buildings 10) #(#opinion #living 4 #(#modestRetirees #wealthyRetirees))))
        #(#patch #(#(#cash -15000) #(#service #buildings 3)))
        #(#wait #(#(#service #buildings -5) #(#opinion #living -4 #(#modestRetirees #wealthyRetirees))))))
      #(#landSale 15 0 6 #integrity #keep #() #(
        #(#sell #(#(#cash 45000) #(#risk 60) #(#relation #council 10)))
        #(#auction #(#(#cash 60000) #(#relation #council -10) #(#opinion #integrity 4 #all)))
        #(#keep #())))
      #(#stormBelltower 10 156 4 #living #repair #(#(#months 10 12)) #(
        #(#repair #(#(#cash -30000) #(#service #buildings 5)))
        #(#secure #(#(#cash -8000) #(#service #buildings -8) #(#opinion #living -5 #all)))))
      #(#elderDies 10 0 3 #living #simple #() #(
        #(#tribute #(#(#cash -1500) #(#relation #council 5) #(#opinion #living 2 #(#modestRetirees #wealthyRetirees))))
        #(#simple #())))
      #(#gite 15 0 10 #jobs #refuse #() #(
        #(#lease #(#(#yearly #revenue #gite 4000 9) #(#migrate #youngWorkers 2) #(#service #leisure 5)))
        #(#sell #(#(#cash 70000) #(#migrate #youngWorkers 2)))
        #(#refuse #())))
      #(#huntersHall 20 104 6 #living #refuse #() #(
        #(#grant #(#(#cash -6000) #(#relation #hunters 20) #(#risk 10)))
        #(#refuse #(#(#relation #hunters -15)))))
      #(#newcomersComplain 25 78 6 #living #ignore #() #(
        #(#mediate #(#(#relation #newcomers 10) #(#relation #farmer -5)))
        #(#side #(#(#relation #farmer 10) #(#relation #newcomers -15) #(#opinion #living -4 #(#executives #youngWorkers))))
        #(#ignore #(#(#relation #newcomers -5)))))
      #(#potholes 30 52 8 #transport #wait #(#(#serviceBelow #roads 40)) #(
        #(#program #(#(#council) #(#project #roadsProgram 90000 20 16 #roads 20)))
        #(#patch #(#(#cash -12000) #(#service #roads 5)))
        #(#wait #(#(#opinion #transport -10 #all)))))
      #(#canteenPrice 20 104 6 #school #keep #() #(
        #(#lower #(#(#yearly #expense #canteenHelp 3000 6) #(#opinion #school 8 #(#modestFamilies #precarious))))
        #(#keep #(#(#relation #parents -10)))))
      #(#floodRisk 10 0 8 #safety #ignore #() #(
        #(#study #(#(#cash -8000) #(#flag #floodStudy) #(#opinion #safety 3 #all)))
        #(#ignore #(#(#risk 5)))))
      #(#postOffice 20 0 8 #jobs #accept #() #(
        #(#agency #(#(#yearly #expense #postAgency 6000 6) #(#service #commerce 5) #(#opinion #jobs 5 #all)))
        #(#protest #(#(#relation #subprefect -5) #(#opinion #jobs 3 #all) #(#service #commerce -4)))
        #(#accept #(#(#service #commerce -8)))))
      #(#fibre 15 0 10 #jobs #wait #(#(#after 30)) #(
        #(#cofund #(#(#council) #(#cash -25000) #(#opinion #jobs 8 #(#youngWorkers #executives)) #(#migrate #executives 3)))
        #(#wait #(#(#opinion #jobs -3 #(#youngWorkers #executives))))))
      #(#festival 30 52 6 #living #minimal #(#(#months 5 8)) #(
        #(#fund #(#(#cash -5000) #(#opinion #living 8 #all) #(#relation #cafe 10)))
        #(#minimal #(#(#cash -1500) #(#opinion #living 2 #all)))
        #(#cancel #(#(#opinion #living -6 #all) #(#relation #cafe -10)))))
      #(#clerkLeaves 15 0 6 #taxes #letGo #(#(#after 40) #(#filled #clerk)) #(
        #(#raise #(#(#yearly #expense #clerkBonus 4000 6) #(#skill #clerk 5)))
        #(#letGo #(#(#vacancy #clerk)))))
      #(#technicianInjured 15 104 4 #transport #wait #(#(#filled #technician)) #(
        #(#replace #(#(#cash -6000)))
        #(#wait #(#(#service #roads -5) #(#service #cleanliness -5)))))
      #(#dumping 20 52 6 #cleanliness #ignore #() #(
        #(#clean #(#(#cash -4000) #(#service #cleanliness 10)))
        #(#fine #(#(#relation #farmer -5) #(#service #cleanliness 5)))
        #(#ignore #(#(#service #cleanliness -10) #(#opinion #cleanliness -6 #all)))))
      #(#youthClub 15 0 8 #living #refuse #() #(
        #(#open #(#(#yearly #expense #youthClub 5000 6) #(#opinion #living 8 #(#youngWorkers #students #precarious)) #(#service #leisure 8)))
        #(#refuse #(#(#opinion #living -4 #(#youngWorkers #students))))))
      #(#pigFarm 15 0 10 #jobs #oppose #() #(
        #(#support #(#(#council) #(#relation #farmer 20) #(#opinion #living -10 #(#wealthyRetirees #executives)) #(#opinion #jobs 5 #all)))
        #(#oppose #(#(#relation #farmer -20) #(#opinion #living 4 #(#wealthyRetirees #executives))))))
      #(#housingRehab 15 0 12 #housing #skip #() #(
        #(#join #(#(#council) #(#project #housingRehab 150000 60 40 #buildings 15) #(#migrate #modestFamilies 6)))
        #(#skip #())))
      #(#busLine 15 0 10 #transport #decline #() #(
        #(#join #(#(#yearly #expense #busLine 7000 6) #(#opinion #transport 12 #(#modestRetirees #wealthyRetirees #students))))
        #(#decline #(#(#opinion #transport -3 #(#modestRetirees #students))))))
      #(#cemeteryFull 10 0 12 #living #neighbour #() #(
        #(#extend #(#(#project #cemetery 40000 0 20 #buildings 2)))
        #(#neighbour #(#(#yearly #expense #cemeteryDeal 2000 6) #(#opinion #living -3 #(#modestRetirees #wealthyRetirees))))))
      #(#teacherAsks 25 52 4 #school #no #(#(#noFlag #schoolClosed)) #(
        #(#supplies #(#(#cash -3000) #(#service #school 8) #(#relation #teacher 15)))
        #(#no #(#(#relation #teacher -10)))))
      #(#retireesClub 20 104 6 #living #no #() #(
        #(#room #(#(#cash -4000) #(#relation #retirees 15) #(#opinion #living 5 #(#modestRetirees #wealthyRetirees))))
        #(#no #(#(#relation #retirees -10)))))
      #(#heatwave 20 52 2 #health #nothing #(#(#months 6 8)) #(
        #(#plan #(#(#cash -2000) #(#opinion #health 5 #(#modestRetirees #wealthyRetirees))))
        #(#nothing #(#(#opinion #health -8 #(#modestRetirees #wealthyRetirees))))))
      #(#snowstorm 20 52 2 #transport #wait #(#(#months 1 2)) #(
        #(#clear #(#(#cash -6000) #(#opinion #transport 6 #all)))
        #(#wait #(#(#opinion #transport -10 #all)))))
      #(#multiShop 15 0 12 #jobs #no #(#(#serviceBelow #commerce 35)) #(
        #(#build #(#(#council) #(#project #shop 200000 50 30 #commerce 30)))
        #(#no #(#(#opinion #jobs -4 #all)))))
      #(#shareWorker 10 0 8 #taxes #no #() #(
        #(#share #(#(#yearly #revenue #sharedWorker 9000 6) #(#service #cleanliness -4)))
        #(#no #())))
      #(#bankerOffer 10 0 6 #taxes #decline #(#(#cashBelow 80000)) #(
        #(#accept #(#(#council) #(#cash 150000) #(#yearly #expense #structuredLoan 6000 3) #(#chain #bankerTrap 156)))
        #(#decline #())))
      #(#bankerTrap 0 0 6 #taxes #endure #() #(
        #(#renegotiate #(#(#cash -40000) #(#opinion #taxes -4 #all)))
        #(#endure #(#(#yearly #expense #structuredLoan 22000 8) #(#opinion #taxes -8 #all)))))
      #(#cafeTerrace 15 0 6 #living #refuse #() #(
        #(#allow #(#(#relation #cafe 10) #(#opinion #living 3 #all) #(#opinion #safety -2 #(#modestRetirees #wealthyRetirees))))
        #(#refuse #(#(#relation #cafe -10)))))
      #(#nephewJob 10 0 6 #integrity #refuse #() #(
        #(#hire #(#(#yearly #expense #nephew 12000 6) #(#relation #council 15) #(#risk 80)))
        #(#refuse #(#(#relation #council -10)))))
      #(#interview 20 52 3 #integrity #decline #() #(
        #(#accept #(#(#opinion #integrity 3 #all) #(#relation #correspondent 10)))
        #(#decline #(#(#relation #correspondent -10)))))
      #(#waterTaste 15 0 4 #health #ignore #() #(
        #(#test #(#(#cash -2500) #(#opinion #health 4 #all)))
        #(#ignore #(#(#chain #waterCrisis 8)))))
      #(#waterCrisis 0 0 4 #health #bottled #() #(
        #(#bottled #(#(#cash -12000) #(#opinion #health -5 #all)))
        #(#network #(#(#council) #(#project #waterNetwork 180000 50 30 #health 10) #(#opinion #health -2 #all)))))
    )
  ]
  "texts: #(key 'fr title' 'en title' 'fr brief' 'en brief' #(#option 'fr' 'en') …)"
  CityEventCatalog class >> villageTexts [
    ^#(
      #(#schoolThreat 'L''inspection menace la classe unique' 'The inspectorate threatens the one-class school'
        'Sous 24 élèves à la rentrée, la classe ferme. Les familles attendent un signe de la mairie.' 'Under 24 pupils at the start of the school year, the class closes. Families want a sign from the town hall.'
        #(#fight 'Se battre avec les parents (vote du conseil)' 'Fight alongside the parents (council vote)')
        #(#renovate 'Rénover l''école (80 k€, 50 % subventionnés)' 'Renovate the school (80 k€, 50% subsidised)')
        #(#accept 'Se résigner à la fermeture' 'Accept the closure'))
      #(#schoolSaved 'La classe est sauvée' 'The class is saved'
        'L''inspection maintient la classe : les effectifs suffisent.' 'The inspectorate keeps the class open: there are enough pupils.'
        #(#celebrate 'Fêter ça à la salle des fêtes' 'Celebrate in the village hall') #(#quiet 'Rester discret' 'Keep a low profile'))
      #(#schoolLost 'La classe va fermer' 'The class will close'
        'Les effectifs manquent : l''inspection confirme la fermeture.' 'Too few pupils: the inspectorate confirms the closure.'
        #(#accept 'Fermer l''école' 'Close the school') #(#regroup 'Regrouper avec le village voisin (15 k€ par an)' 'Merge with the neighbouring village (15 k€ a year)'))
      #(#doctorRetires 'Le docteur part à la retraite' 'The doctor retires'
        'Pas de successeur en vue. La maison de santé voisine propose un accord.' 'No successor in sight. The neighbouring health centre offers a deal.'
        #(#subsidize 'Financer un cabinet (15 k€ par an, 3 ans)' 'Fund a practice (15 k€ a year, 3 years)')
        #(#nearby 'S''allier avec la maison de santé voisine' 'Team up with the neighbouring health centre')
        #(#ignore 'Ce n''est pas de la compétence de la commune' 'It is not the town''s business'))
      #(#bakeryCloses 'La boulangerie ferme' 'The bakery closes'
        'Le boulanger prend sa retraite ; personne ne reprend le fonds.' 'The baker retires; nobody takes over the business.'
        #(#buyWalls 'Racheter les murs pour un repreneur (120 k€)' 'Buy the premises for a new baker (120 k€)')
        #(#subsidize 'Aider un dépôt de pain (8 k€ par an)' 'Support a bread counter (8 k€ a year)')
        #(#ignore 'Laisser faire' 'Let it go'))
      #(#windTurbine 'Une éolienne sur la crête' 'A wind turbine on the ridge'
        'Un développeur offre 18 k€ de loyer par an ; le hameau s''y oppose.' 'A developer offers 18 k€ of rent a year; the hamlet objects.'
        #(#accept 'Accepter (vote du conseil)' 'Accept (council vote)') #(#consult 'Consulter les habitants (3 k€)' 'Consult the residents (3 k€)')
        #(#refuse 'Refuser' 'Refuse'))
      #(#windTurbineVote 'Résultat de la consultation sur l''éolienne' 'Result of the wind turbine consultation'
        'Les avis sont partagés ; le conseil doit trancher.' 'Opinions are divided; the council must decide.'
        #(#accept 'Accepter l''éolienne' 'Accept the turbine') #(#refuse 'Renoncer' 'Give it up'))
      #(#churchRoof 'Le toit de l''église fuit' 'The church roof leaks'
        'Les ardoises tombent sur le parvis. Le diocèse ne paiera rien.' 'Slates fall on the square. The diocese will pay nothing.'
        #(#repair 'Refaire la toiture (120 k€, 60 % subventionnés)' 'Redo the roof (120 k€, 60% subsidised)')
        #(#patch 'Colmater (15 k€)' 'Patch it up (15 k€)') #(#wait 'Attendre' 'Wait'))
      #(#landSale 'Le terrain communal' 'The town land'
        'Le fils de l''ancien maire veut acheter le terrain du lavoir, à un prix d''ami.' 'The former mayor''s son wants to buy the wash-house plot, at a friendly price.'
        #(#sell 'Vendre de gré à gré (45 k€)' 'Sell by private agreement (45 k€)')
        #(#auction 'Mettre aux enchères' 'Put it up for auction') #(#keep 'Garder le terrain' 'Keep the land'))
      #(#stormBelltower 'La tempête abat le clocher' 'A storm brings down the bell tower'
        'La flèche est tombée dans la nuit. Personne n''est blessé.' 'The spire fell during the night. Nobody is hurt.'
        #(#repair 'Reconstruire (30 k€)' 'Rebuild (30 k€)') #(#secure 'Sécuriser seulement (8 k€)' 'Only make it safe (8 k€)'))
      #(#elderDies 'Le doyen du conseil est mort' 'The council''s eldest member has died'
        'Tout le village le connaissait. La famille attend un geste.' 'The whole village knew him. The family expects a gesture.'
        #(#tribute 'Un hommage public' 'A public tribute') #(#simple 'Des condoléances' 'Condolences'))
      #(#gite 'Un gîte dans l''ancienne école' 'A guest house in the old school'
        'Un jeune couple veut louer ou acheter le bâtiment pour ouvrir un gîte.' 'A young couple wants to rent or buy the building to open a guest house.'
        #(#lease 'Louer (4 k€ par an)' 'Lease it (4 k€ a year)') #(#sell 'Vendre (70 k€)' 'Sell it (70 k€)') #(#refuse 'Refuser' 'Refuse'))
      #(#huntersHall 'La chasse veut un local' 'The hunters want a hall'
        'Le président de l''association demande 6 k€ pour son local.' 'The association''s president asks for 6 k€ for its hall.'
        #(#grant 'Accorder la subvention' 'Grant the subsidy') #(#refuse 'Refuser' 'Refuse'))
      #(#newcomersComplain 'Le coq et les cloches' 'The rooster and the bells'
        'Des nouveaux arrivants se plaignent du bruit de la ferme voisine.' 'Newcomers complain about the noise of the farm next door.'
        #(#mediate 'Réunir les voisins' 'Bring the neighbours together') #(#side 'Défendre la vie rurale' 'Stand up for rural life')
        #(#ignore 'Ne rien faire' 'Do nothing'))
      #(#potholes 'Les nids-de-poule' 'Potholes'
        'La route des Combes est défoncée ; un tracteur y a cassé un essieu.' 'The Les Combes road is wrecked; a tractor broke an axle there.'
        #(#program 'Programme de voirie (90 k€)' 'Road programme (90 k€)') #(#patch 'Reboucher (12 k€)' 'Fill the holes (12 k€)')
        #(#wait 'Attendre' 'Wait'))
      #(#canteenPrice 'Le prix de la cantine' 'The price of school meals'
        'Les parents demandent un tarif selon le revenu.' 'Parents ask for an income-based price.'
        #(#lower 'Aider les familles modestes (3 k€ par an)' 'Help low-income families (3 k€ a year)') #(#keep 'Garder le tarif' 'Keep the price'))
      #(#floodRisk 'Le ruisseau monte' 'The stream is rising'
        'Les anciens disent qu''il déborde tous les trente ans.' 'The elders say it floods every thirty years.'
        #(#study 'Commander une étude (8 k€)' 'Order a study (8 k€)') #(#ignore 'Ne rien faire' 'Do nothing'))
      #(#postOffice 'La poste ferme' 'The post office closes'
        'La Poste propose une agence communale à la mairie.' 'The postal service offers a town-run counter at the town hall.'
        #(#agency 'Ouvrir une agence (6 k€ par an)' 'Open a counter (6 k€ a year)') #(#protest 'Protester' 'Protest')
        #(#accept 'Accepter' 'Accept'))
      #(#fibre 'La fibre optique' 'Fibre broadband'
        'Le département demande 25 k€ pour desservir le village avant 2030.' 'The county asks for 25 k€ to connect the village before 2030.'
        #(#cofund 'Cofinancer (25 k€)' 'Co-fund (25 k€)') #(#wait 'Attendre' 'Wait'))
      #(#festival 'La fête du village' 'The village fête'
        'Le comité des fêtes demande une aide pour l''été.' 'The fête committee asks for help this summer.'
        #(#fund 'Financer (5 k€)' 'Fund it (5 k€)') #(#minimal 'Le minimum (1,5 k€)' 'The bare minimum (1.5 k€)') #(#cancel 'Annuler' 'Cancel'))
      #(#clerkLeaves 'La secrétaire de mairie veut partir' 'The town clerk wants to leave'
        'Une commune voisine lui offre un meilleur poste. Elle seule sait faire le budget.' 'A neighbouring town offers her a better job. Only she can prepare the budget.'
        #(#raise 'Lui accorder une prime (4 k€ par an)' 'Give her a bonus (4 k€ a year)') #(#letGo 'La laisser partir' 'Let her go'))
      #(#technicianInjured 'L''agent technique blessé' 'The technician is injured'
        'Il est arrêté trois mois.' 'He is off work for three months.'
        #(#replace 'Un remplaçant (6 k€)' 'A replacement (6 k€)') #(#wait 'Attendre son retour' 'Wait for his return'))
      #(#dumping 'Un dépôt sauvage' 'Fly-tipping'
        'Des gravats ont été jetés près du lavoir.' 'Rubble was dumped near the wash-house.'
        #(#clean 'Nettoyer (4 k€)' 'Clean up (4 k€)') #(#fine 'Chercher l''auteur' 'Find who did it') #(#ignore 'Laisser' 'Leave it'))
      #(#youthClub 'Un local pour les jeunes' 'A room for the young'
        'Les jeunes demandent une salle le samedi soir.' 'The young ask for a room on Saturday nights.'
        #(#open 'Ouvrir un local (5 k€ par an)' 'Open a room (5 k€ a year)') #(#refuse 'Refuser' 'Refuse'))
      #(#pigFarm 'L''extension de la porcherie' 'The pig farm extension'
        'Le plus gros exploitant veut doubler son élevage.' 'The largest farmer wants to double his herd.'
        #(#support 'Soutenir (vote du conseil)' 'Support it (council vote)') #(#oppose 'S''y opposer' 'Oppose it'))
      #(#housingRehab 'Réhabiliter les maisons vides' 'Restore the empty houses'
        'La région finance 60 % d''un programme de logements.' 'The region funds 60% of a housing programme.'
        #(#join 'Lancer le programme (150 k€)' 'Start the programme (150 k€)') #(#skip 'Ne pas y aller' 'Stay out'))
      #(#busLine 'Un transport à la demande' 'On-demand transport'
        'La région propose un minibus deux jours par semaine.' 'The region offers a minibus two days a week.'
        #(#join 'Adhérer (7 k€ par an)' 'Join (7 k€ a year)') #(#decline 'Décliner' 'Decline'))
      #(#cemeteryFull 'Le cimetière est plein' 'The cemetery is full'
        'Il reste trois concessions.' 'Three plots are left.'
        #(#extend 'Agrandir (40 k€)' 'Extend it (40 k€)') #(#neighbour 'Un accord avec le voisin (2 k€ par an)' 'A deal with the neighbour (2 k€ a year)'))
      #(#teacherAsks 'L''institutrice demande du matériel' 'The teacher asks for supplies'
        'Les ordinateurs de la classe ont dix ans.' 'The classroom computers are ten years old.'
        #(#supplies 'Acheter (3 k€)' 'Buy them (3 k€)') #(#no 'Pas cette année' 'Not this year'))
      #(#retireesClub 'Le club des aînés' 'The senior citizens'' club'
        'Le club veut une salle chauffée l''hiver.' 'The club wants a heated room in winter.'
        #(#room 'Aménager une salle (4 k€)' 'Fit out a room (4 k€)') #(#no 'Refuser' 'Refuse'))
      #(#heatwave 'La canicule' 'Heatwave'
        'Quarante degrés annoncés ; des anciens vivent seuls.' 'Forty degrees forecast; some elderly people live alone.'
        #(#plan 'Visiter les personnes isolées' 'Visit the isolated') #(#nothing 'Rien de spécial' 'Nothing special'))
      #(#snowstorm 'La neige bloque les hameaux' 'Snow cuts off the hamlets'
        'Les Combes et La Fage sont isolés.' 'Les Combes and La Fage are cut off.'
        #(#clear 'Déneiger avec un agriculteur (6 k€)' 'Clear it with a farmer (6 k€)') #(#wait 'Attendre le dégel' 'Wait for the thaw'))
      #(#multiShop 'Un commerce multiservice' 'A village shop'
        'Une épicerie-café-relais pourrait ouvrir dans l''ancienne forge.' 'A grocery-café-parcel point could open in the old forge.'
        #(#build 'Aménager (200 k€, 50 % subventionnés)' 'Fit it out (200 k€, 50% subsidised)') #(#no 'Non' 'No'))
      #(#shareWorker 'Partager un agent' 'Share a worker'
        'Le village voisin propose de partager l''agent technique.' 'The neighbouring village offers to share the technician.'
        #(#share 'Partager (9 k€ par an)' 'Share (9 k€ a year)') #(#no 'Non' 'No'))
      #(#bankerOffer 'Un banquier sympathique' 'A friendly banker'
        'Un prêt de 150 k€ à taux presque nul pendant trois ans, indexé ensuite sur le franc suisse.' 'A 150 k€ loan at almost no interest for three years, then indexed on the Swiss franc.'
        #(#accept 'Signer' 'Sign') #(#decline 'Décliner' 'Decline'))
      #(#bankerTrap 'Le prêt structuré explose' 'The structured loan blows up'
        'Le taux passe à 11 %. La banque propose de sortir contre une indemnité.' 'The rate jumps to 11%. The bank offers an exit for a penalty.'
        #(#renegotiate 'Payer l''indemnité (40 k€)' 'Pay the penalty (40 k€)') #(#endure 'Subir le taux' 'Bear the rate'))
      #(#cafeTerrace 'La terrasse du café' 'The café terrace'
        'Le café veut une terrasse sur la place.' 'The café wants a terrace on the square.'
        #(#allow 'Autoriser' 'Allow it') #(#refuse 'Refuser' 'Refuse'))
      #(#nephewJob 'Un emploi pour le neveu' 'A job for the nephew'
        'Un adjoint demande un poste pour son neveu. Il votera le budget.' 'A deputy asks for a job for his nephew. He will vote for the budget.'
        #(#hire 'Embaucher le neveu' 'Hire the nephew') #(#refuse 'Refuser' 'Refuse'))
      #(#interview 'Le correspondant du journal' 'The newspaper correspondent'
        'Il veut un entretien sur l''avenir du village.' 'He wants an interview on the village''s future.'
        #(#accept 'Accepter' 'Accept') #(#decline 'Refuser' 'Decline'))
      #(#waterTaste 'L''eau a un drôle de goût' 'The water tastes odd'
        'Madame Peyrol dit que l''eau a un drôle de goût.' 'Madame Peyrol says the water tastes odd.'
        #(#test 'Faire analyser (2,5 k€)' 'Have it tested (2.5 k€)') #(#ignore 'Ne rien faire' 'Do nothing'))
      #(#waterCrisis 'L''eau est impropre' 'The water is unfit to drink'
        'L''analyse de l''agence de santé est mauvaise.' 'The health agency''s test is bad.'
        #(#bottled 'Distribuer de l''eau (12 k€)' 'Hand out bottled water (12 k€)') #(#network 'Refaire le réseau (180 k€)' 'Rebuild the network (180 k€)'))
    )
  ]
  "I18n keys and texts of the events: {key. english. french}"
  CityEventCatalog class >> textEntries [
    | r |
    r := OrderedCollection new.
    (self villageTexts , self townTexts , self politicsTexts , self midTexts , self nationTexts , self largeTexts , self warTexts , self handoverTexts) do: [:t | | k |
      k := 'city.ev.' , (t at: 1).
      r add: {(k , '.title') asSymbol. t at: 3. t at: 2}; add: {(k , '.brief') asSymbol. t at: 5. t at: 4}.
      6 to: t size do: [:i | | o | o := t at: i. r add: {(k , '.' , o first) asSymbol. o at: 3. o at: 2}]].
    ^r
  ]
]

"requires: Array CityCondition CityEffects CityError CityObject IdentityDictionary Object OrderedCollection"
