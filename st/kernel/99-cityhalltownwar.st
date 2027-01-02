"City Hall (epic #734), step 13: dark times, regime and war.
 The hardest register of the game, treated with gravity. By default (option darkTimes false) it stays
 at a distance: a war abroad is news that raises energy prices, and the regime never changes. The
 full version is behind the explicit option darkTimes, which the home-front scenario requires.
 - CityRegime, on the nation: democracy, state of emergency (curfew, police requisitioned by the
   prefect), authoritarian drift (censored paper, a delegate beside the mayor, local elections
   postponed, associations branded foreign agents), coup (hostile mayors removed), democratic
   transition. Under censorship the indicators widen and every link of the chain hides bad news.
 - The mayor's stance: collaborate, resist from within, resign, go into exile, join an organised
   opposition. Each month under the regime leaves a hidden record with its witnesses; resisting and
   opposing risk arrest. The transition re-reads the records: collaboration costs reputation (and may
   end in a purge), resistance and opposition earn it; the new council chooses between purge and
   amnesty, and whether to honour the loans of the old regime.
 - CityConflict: mobilisation (men of 20 to 40 leave, agents with them), requisitions, refugees
   (solidarity, then tension when the school and housing saturate), blockade and black market, a near
   front (curfew, power cuts, shelters, flight), ceasefire, reconstruction with slow national aid and
   a choice between rebuilding as before or otherwise.
 - The home-front town: 35 000 inhabitants in a country at war."

"the national regime and the mayor's stance under it"
CityObject subclass: CityRegime [
  | state since stance records postponed mark |
  CityRegime class >> states [ ^#(#democracy #emergency #authoritarian #junta #transition) ]
  CityRegime class >> stances [ ^#(#none #collaborate #resistInside #resigned #exile #opposition) ]
  setUp [ state := #democracy. since := 0. stance := #none. records := OrderedCollection new. postponed := false ]
  dataLoaded [ self check: ((self class states includes: state) and: [(self class stances includes: stance) and: [records isKindOf: OrderedCollection]]) ]
  state [ ^state ]
  state: aSymbol [ state := aSymbol ]
  since [ ^since ]
  since: w [ since := w ]
  stance [ ^stance ]
  stance: aSymbol [ stance := aSymbol ]
  "{kind. week. witnesses. revealed}"
  records [ ^records ]
  postponed [ ^postponed == true ]
  postponed: aBoolean [ postponed := aBoolean ]
  "the first id given out under the dark regime: the loans from it on are the regime's"
  mark [ ^mark ]
  mark: n [ mark := n ]
  isDark [ ^state == #authoritarian or: [state == #junta] ]
  record: aKind week: w witnesses: n [ records add: {aKind. w. n. false} ]
  countOf: aKind [ ^records inject: 0 into: [:s :r | (r first == aKind and: [(r at: 4) not]) ifTrue: [s + 1] ifFalse: [s]] ]
]

"a war and its long aftermath"
CityObject subclass: CityConflict [
  | phase since mobilised refugees refugeesSince requisitioned blockadeUntil shelters aidLeft rebuild |
  CityConflict class >> phases [ ^#(#peace #distant #near #reconstruction) ]
  setUp [ phase := #peace. since := 0. mobilised := 0. refugees := 0. refugeesSince := 0. requisitioned := #(). blockadeUntil := 0. shelters := false. aidLeft := 0 ]
  dataLoaded [ self check: ((self class phases includes: phase) and: [mobilised isInteger and: [refugees isInteger and: [aidLeft isInteger]]]) ]
  phase [ ^phase ]
  phase: aSymbol [ phase := aSymbol ]
  since [ ^since ]
  since: w [ since := w ]
  mobilised [ ^mobilised ]
  mobilised: n [ mobilised := n max: 0 ]
  refugees [ ^refugees ]
  refugees: n [ refugees := n max: 0 ]
  refugeesSince [ ^refugeesSince ]
  refugeesSince: w [ refugeesSince := w ]
  requisitioned [ ^requisitioned ]
  requisitioned: anArray [ requisitioned := anArray ]
  blockadeUntil [ ^blockadeUntil ]
  blockadeUntil: w [ blockadeUntil := w ]
  shelters [ ^shelters == true ]
  shelters: aBoolean [ shelters := aBoolean ]
  aidLeft [ ^aidLeft ]
  aidLeft: n [ aidLeft := n max: 0 ]
  rebuild [ ^rebuild ]
  rebuild: aSymbol [ rebuild := aSymbol ]
  atWar [ ^phase == #distant or: [phase == #near] ]
]

City extend [
  darkTimes [ ^options darkTimes ]
  regime [ ^nation isNil ifTrue: [nil] ifFalse: [nation regime] ]
  conflict [ ^nation isNil ifTrue: [nil] ifFalse: [nation conflict] ]
  isExiled [ ^self regime notNil and: [self regime stance == #exile] ]
  "--- the month of the dark times, on its own stream"
  darkMonth [
    | r |
    r := self random: #regime.
    self darkTimes ifFalse: [
      "at a distance: a war abroad is news and a price"
      (r between: 1 and: 480) = 1 ifTrue: [nation energy: nation energy + 10. self note: #'city.note.warAbroad'].
      ^self].
    self regimeMonth: r.
    self conflictMonth: r
  ]
  regimeMonth: r [
    | g s |
    g := self regime.
    s := g state.
    "the trajectory of the regime when no scenario drives it"
    (s == #democracy and: [(r between: 1 and: 240) = 1]) ifTrue: [^self regimeTo: #emergency].
    (s == #emergency and: [week - g since >= 26]) ifTrue: [
      (r between: 1 and: 10) = 1 ifTrue: [^self regimeTo: #democracy].
      (r between: 1 and: 40) = 1 ifTrue: [^self regimeTo: #authoritarian]].
    (s == #authoritarian and: [(r between: 1 and: 80) = 1]) ifTrue: [^self regimeTo: #junta].
    (g isDark and: [(r between: 1 and: 100) <= (2 + (g stance == #opposition ifTrue: [2] ifFalse: [0]))]) ifTrue: [^self regimeTo: #transition].
    (s == #transition and: [week - g since >= 52]) ifTrue: [^self regimeTo: #democracy].
    g isDark ifTrue: [self stanceMonth: r]
  ]
  "what the mayor's stance leaves behind, month after month"
  stanceMonth: r [
    | g st risk |
    g := self regime.
    st := g stance.
    st == #collaborate ifTrue: [g record: #collaboration week: week witnesses: 3].
    st == #exile ifTrue: [g record: #exileNetwork week: week witnesses: 1].
    (st == #resistInside or: [st == #opposition]) ifTrue: [
      g record: (st == #opposition ifTrue: [#opposition] ifFalse: [#resistance]) week: week witnesses: 2.
      "disloyal agents denounce; a collaborating administration watches"
      "per mille a month: an organised opposition is more exposed than resistance from within"
      risk := (st == #opposition ifTrue: [12] ifFalse: [6]) + ((posts select: [:p | p isVacant not and: [(self person: p holder) notNil and: [(self person: p holder) loyalty < 40]]]) size) min: 25.
      (r between: 1 and: 1000) <= risk ifTrue: [
        self note: #'city.note.arrested'.
        ^self endGame: #arrested]].
    "the paper says what the regime allows"
    media do: [:m | m line: (st == #collaborate ifTrue: [30] ifFalse: [-30])]
  ]
  regimeTo: aState [
    | g |
    g := self regime.
    "a trajectory only moves forward: a second transition or a repeated state changes nothing"
    (g state == aState or: [aState == #transition and: [g state == #democracy]]) ifTrue: [^self].
    g state: aState.
    g since: week.
    self note: ('city.note.regime.' , aState) asSymbol.
    aState == #emergency ifTrue: [
      self flag: #curfew; flag: #policeRequisitioned.
      self opinion: #safety by: 5 for: #all.
      self opinion: #living by: -5 for: #all].
    aState == #authoritarian ifTrue: [
      g mark isNil ifTrue: [g mark: nextId].
      self flag: #censorship; flag: #delegate.
      g postponed: true.
      "associations branded foreign agents"
      self groups do: [:x | x relation: x relation - 10]].
    aState == #junta ifTrue: [
      "hostile mayors are removed: a mayor who does not collaborate leaves into exile"
      (#(#collaborate #exile) includes: g stance) ifFalse: [
        g stance: #exile.
        self note: #'city.note.removed']].
    aState == #transition ifTrue: [
      #(#curfew #policeRequisitioned #censorship #delegate) do: [:f | self unflag: f].
      g postponed: false.
      media do: [:m | m line: 0].
      g stance == #exile ifTrue: [g stance: #none. self note: #'city.note.returned'].
      self rereadRegime].
    aState == #democracy ifTrue: [#(#curfew #policeRequisitioned) do: [:f | self unflag: f]]
  ]
  "the transition re-reads what was hidden under the regime"
  rereadRegime [
    | g col res r |
    g := self regime.
    col := g countOf: #collaboration.
    res := (g countOf: #resistance) + (g countOf: #opposition) + ((g countOf: #exileNetwork) // 2).
    g records do: [:x | x at: 4 put: true].
    (col = 0 and: [res = 0]) ifTrue: [^self].
    self note: #'city.note.reread' args: {#collaboration. col. #resistance. res}.
    self opinion: #integrity by: (((res - col) max: -25) min: 25) for: #all.
    self relation: #all by: (((res - col) // 2 max: -20) min: 20).
    r := self random: #regime.
    "a long collaboration may end in a purge"
    (col >= 24 and: [(r between: 1 and: 2) = 1]) ifTrue: [self note: #'city.note.purged'. ^self endGame: #purged]
  ]
  "--- the war"
  conflictMonth: r [
    | c |
    c := self conflict.
    c atWar ifFalse: [
      c phase == #reconstruction ifTrue: [self reconstructionMonth].
      ^self].
    "allowances for the families of the mobilised"
    budget addCash: c mobilised * -40.
    nation energy: (nation energy max: 160).
    (c refugees > 0 and: [week - c refugeesSince > 26 and: [(self service: #school) < 45 or: [self hasFlag: #housingSaturated]]]) ifTrue: [
      self flag: #tension.
      self opinion: #living by: -2 for: #all].
    week < c blockadeUntil ifTrue: [scandalRisk := scandalRisk + 2].
    (c phase == #distant and: [week >= c blockadeUntil and: [(r between: 1 and: 48) = 1]]) ifTrue: [self blockade].
    c phase == #near ifTrue: [
      #(#roads #buildings #commerce) do: [:s | self service: s put: (self service: s) - 2].
      self flee: (c shelters ifTrue: [8] ifFalse: [15])]
  ]
  "the war starts: men of 20 to 40 leave, agents with them"
  startWar [
    | c n |
    c := self conflict.
    c atWar ifTrue: [^self].
    c phase: #distant; since: week.
    n := 0.
    self changed.
    cohorts do: [:k | | m |
      k band == #adult1 ifTrue: [m := k size * 10 // 100. k size: k size - m. n := n + m]].
    c mobilised: n.
    economy isNil ifFalse: [economy agents: economy agents * 97 // 100].
    self note: #'city.note.war' args: {#count. n}
  ]
  blockade [
    | w |
    self conflict blockadeUntil: week + 26.
    w := world.
    w isNil ifFalse: [(w commodity: #energy) shock: 50. (w commodity: #grain) shock: 40].
    self note: #'city.note.blockade'
  ]
  nearFront [ self conflict atWar ifFalse: [self startWar]. self conflict phase: #near. self flag: #curfew. self note: #'city.note.nearFront' ]
  "per mille of the population leaves this month"
  flee: perMille [
    self changed.
    cohorts do: [:k | k size: k size - (k size * perMille // 1000)]
  ]
  "the guns fall silent: the mobilised come back, reconstruction begins"
  ceasefire [
    | c back adults |
    c := self conflict.
    c atWar ifFalse: [^self].
    self changed.
    adults := cohorts select: [:k | k band == #adult1].
    back := c mobilised.
    adults isEmpty ifFalse: [adults do: [:k | k size: k size + (back // adults size)]].
    c mobilised: 0.
    c phase: #reconstruction; since: week.
    c aidLeft: self population * 300.
    self unflag: #curfew.
    self note: #'city.note.ceasefire'
  ]
  reconstructionMonth [
    | c tranche |
    c := self conflict.
    c rebuild isNil ifTrue: [^self].
    c aidLeft = 0 ifTrue: [^self].
    "national aid comes in slow tranches, over two years; the contracts tempt"
    tranche := (self population * 300 // 24) min: c aidLeft.
    c aidLeft: c aidLeft - tranche.
    budget addCash: (c rebuild == #otherwise ifTrue: [tranche * 80 // 100] ifFalse: [tranche]).
    scandalRisk := scandalRisk + 1.
    #(#roads #buildings) do: [:s | self service: s put: (self service: s) + (c rebuild == #otherwise ifTrue: [1] ifFalse: [2])].
    c aidLeft = 0 ifTrue: [
      c rebuild == #otherwise ifTrue: [
        self service: #leisure put: (self service: #leisure) + 10.
        self opinion: #living by: 8 for: #all].
      c phase: #peace.
      self note: #'city.note.rebuilt']
  ]
  "--- decisions"
  setStance: aStance [
    | g |
    g := self regime.
    (g isNil or: [self darkTimes not]) ifTrue: [^#refused].
    (#(#collaborate #resistInside #resign #exile #opposition #none) includes: aStance) ifFalse: [^#refused].
    aStance == #resign ifTrue: [g stance: #resigned. self note: #'city.note.resigned'. self endGame: #resigned. ^#ok].
    g stance: aStance.
    ^#ok
  ]
  acceptRefugees: n [
    | c ks |
    c := self conflict.
    (c isNil or: [self darkTimes not or: [n < 0 or: [n > 5000]]]) ifTrue: [^#refused].
    n = 0 ifTrue: [^#ok].
    self changed.
    ks := cohorts select: [:k | k segment == #modestFamilies and: [k band == #young or: [k band == #adult1]]].
    ks isEmpty ifFalse: [ks do: [:k | k size: k size + (n // ks size)]].
    c refugees: c refugees + n; refugeesSince: week.
    self opinion: #living by: 3 for: #all.
    ^#ok
  ]
  requisition: aChoice [
    | c |
    c := self conflict.
    (c isNil or: [c atWar not]) ifTrue: [^#refused].
    aChoice == #comply ifTrue: [
      c requisitioned: #(#gym #buses).
      self service: #leisure put: (self service: #leisure) - 10.
      self service: #roads put: (self service: #roads) - 5.
      ^#ok].
    aChoice == #negotiate ifTrue: [
      c requisitioned: #(#gym).
      self service: #leisure put: (self service: #leisure) - 5.
      ^#ok].
    ^#refused
  ]
  shelters [
    | c |
    c := self conflict.
    (c isNil or: [c atWar not or: [c shelters]]) ifTrue: [^#refused].
    c shelters: true.
    budget recurring add: {#expense. #shelters. 300000. 2099}.
    ^#ok
  ]
  rebuildAs: aChoice [
    | c |
    c := self conflict.
    (c isNil or: [c phase ~~ #reconstruction or: [c rebuild notNil]]) ifTrue: [^#refused].
    (#(#identical #otherwise) includes: aChoice) ifFalse: [^#refused].
    c rebuild: aChoice.
    ^#ok
  ]
  "the new council after the regime: purge or amnesty of the administration"
  transitionJustice: aChoice [
    (self regime isNil or: [self regime state ~~ #transition]) ifTrue: [^#refused].
    aChoice == #purge ifTrue: [
      posts do: [:p | (p isVacant not and: [(self person: p holder) notNil and: [(self person: p holder) loyalty < 40]]) ifTrue: [p holder: nil]].
      union mood: union mood - 15.
      self opinion: #integrity by: 5 for: #all.
      ^#ok].
    aChoice == #amnesty ifTrue: [self opinion: #integrity by: -3 for: #all. self opinion: #safety by: 3 for: #all. ^#ok].
    ^#refused
  ]
  "the loans taken under the regime: honour them, or repudiate them and pay for it in rates"
  oldDebts: aChoice [
    | g odious |
    g := self regime.
    (g isNil or: [g state ~~ #transition]) ifTrue: [^#refused].
    aChoice == #honour ifTrue: [^#ok].
    aChoice == #repudiate ifFalse: [^#refused].
    odious := g mark isNil ifTrue: [#()] ifFalse: [loans select: [:l | l id >= g mark]].
    odious do: [:l | loans remove: l].
    self flag: #repudiated.
    ^#ok
  ]
  City class >> warTexts [
    ^#(
      #(#'city.note.electionPostponed' 'The local elections are postponed by the regime.' 'Les élections locales sont reportées par le régime.')
      #(#'city.note.warAbroad' 'A war breaks out abroad: energy prices rise.' 'Une guerre éclate à l''étranger : les prix de l''énergie montent.')
      #(#'city.note.regime.democracy' 'The state of emergency is lifted.' 'L''état d''urgence est levé.')
      #(#'city.note.regime.emergency' 'State of emergency: curfew, gatherings banned, the prefect takes the municipal police.' 'État d''urgence : couvre-feu, rassemblements interdits, le préfet prend la police municipale.')
      #(#'city.note.regime.authoritarian' 'The government tightens its grip: the paper is censored, a delegate sits beside the mayor, local elections are postponed.' 'Le pouvoir se durcit : le journal est censuré, un délégué siège auprès du maire, les élections locales sont reportées.')
      #(#'city.note.regime.junta' 'Coup d''état: hostile councils are dissolved, mayors replaced by administrators.' 'Coup d''État : les conseils hostiles sont dissous, les maires remplacés par des administrateurs.')
      #(#'city.note.regime.transition' 'Democratic transition: the first free elections are announced; the archives open.' 'Transition démocratique : les premières élections libres sont annoncées ; les archives s''ouvrent.')
      #(#'city.note.removed' 'An administrator replaces you. You leave the country.' 'Un administrateur vous remplace. Vous quittez le pays.')
      #(#'city.note.returned' 'Back from exile, you take up your office again.' 'Revenu d''exil, vous reprenez vos fonctions.')
      #(#'city.note.arrested' 'You are arrested.' 'Vous êtes arrêté.')
      #(#'city.note.resigned' 'You resign.' 'Vous démissionnez.')
      #(#'city.note.purged' 'The purge commission bars you from office for your collaboration.' 'La commission d''épuration vous écarte pour collaboration.')
      #(#'city.note.reread' 'The archives of the regime are read: {collaboration} months of collaboration, {resistance} of resistance.' 'Les archives du régime sont lues : {collaboration} mois de collaboration, {resistance} de résistance.')
      #(#'city.note.war' 'Mobilisation: {count} people leave.' 'Mobilisation : {count} personnes partent.')
      #(#'city.note.blockade' 'Blockade: shortages, prices soar, a black market opens.' 'Blocus : pénuries, prix qui s''envolent, marché noir.')
      #(#'city.note.nearFront' 'The front comes near: curfew, power cuts, shelters.' 'Le front se rapproche : couvre-feu, coupures, abris.')
      #(#'city.note.ceasefire' 'Ceasefire. The mobilised come home; reconstruction begins.' 'Cessez-le-feu. Les mobilisés rentrent ; la reconstruction commence.')
      #(#'city.note.rebuilt' 'Reconstruction is over.' 'La reconstruction est achevée.')
      #(#'city.note.end.arrested' 'End of the game: arrested by the regime.' 'Fin de la partie : arrêté par le régime.')
      #(#'city.note.end.resigned' 'End of the game: you resigned.' 'Fin de la partie : vous avez démissionné.')
      #(#'city.note.end.purged' 'End of the game: barred for collaboration.' 'Fin de la partie : écarté pour collaboration.')
      #(#'city.regime.democracy' 'democracy' 'démocratie')
      #(#'city.regime.emergency' 'state of emergency' 'état d''urgence')
      #(#'city.regime.authoritarian' 'authoritarian regime' 'régime autoritaire')
      #(#'city.regime.junta' 'junta' 'junte')
      #(#'city.regime.transition' 'transition' 'transition')
      #(#'city.stance.none' 'no stance' 'aucune position')
      #(#'city.stance.collaborate' 'collaborate' 'collaborer')
      #(#'city.stance.resistInside' 'resist from within' 'résister de l''intérieur')
      #(#'city.stance.resigned' 'resigned' 'démission')
      #(#'city.stance.resign' 'resign' 'démissionner')
      #(#'city.stance.exile' 'exile' 'exil')
      #(#'city.stance.opposition' 'join the opposition' 'rejoindre l''opposition')
      #(#'city.warPhase.peace' 'peace' 'paix')
      #(#'city.warPhase.distant' 'war (distant front)' 'guerre (front lointain)')
      #(#'city.warPhase.near' 'war (near front)' 'guerre (front proche)')
      #(#'city.warPhase.reconstruction' 'reconstruction' 'reconstruction')
      #(#'city.rebuild.identical' 'rebuild as before' 'reconstruire à l''identique')
      #(#'city.rebuild.otherwise' 'rebuild otherwise' 'reconstruire autrement')
      #(#'city.justice.purge' 'purge' 'épuration')
      #(#'city.justice.amnesty' 'amnesty' 'amnistie')
      #(#'city.debts.honour' 'honour them' 'les honorer')
      #(#'city.debts.repudiate' 'repudiate them' 'les répudier')
      #(#'city.ui.regime' 'Regime: {state}; your stance: {stance}{postponed}' 'Régime : {state} ; votre position : {stance}{postponed}')
      #(#'city.ui.postponed' ', local elections postponed' ', élections locales reportées')
      #(#'city.ui.conflict' 'War: {phase}; mobilised {mobilised}, refugees {refugees}, shelters {shelters}' 'Guerre : {phase} ; mobilisés {mobilised}, réfugiés {refugees}, abris {shelters}')
      #(#'city.ui.askStance' 'Your stance:' 'Votre position :')
      #(#'city.ui.askRefugees' 'Refugees to take in:' 'Réfugiés à accueillir :')
      #(#'city.ui.askRebuild' 'Reconstruction:' 'Reconstruction :')
      #(#'city.ui.askJustice' 'The administration of the old regime:' 'L''administration de l''ancien régime :')
      #(#'city.ui.askDebts' 'The loans of the old regime:' 'Les emprunts de l''ancien régime :')
      #(#'city.ui.darkConfirm' 'This scenario plays war and an authoritarian regime in full (option darkTimes). Type yes to go on:' 'Ce scénario joue la guerre et un régime autoritaire en entier (option « temps sombres »). Tapez oui pour continuer :'))
  ]
]

CityEventCatalog extend [
  CityEventCatalog class >> warData [
    ^#(
      #(#refugeesArrive 0 0 4 #living #some #() #(
        #(#many #(#(#refugees 600)))
        #(#some #(#(#refugees 200)))
        #(#none #(#(#relation #council -5)))))
      #(#requisition 0 0 3 #safety #comply #() #(
        #(#comply #(#(#requisition #comply)))
        #(#negotiate #(#(#requisition #negotiate))))))
  ]
  CityEventCatalog class >> warTexts [
    ^#(
      #(#refugeesArrive 'Des réfugiés arrivent' 'Refugees arrive'
        'La préfecture demande combien de familles la ville peut loger. L''école et les logements sont déjà pleins.' 'The prefecture asks how many families the town can house. The school and homes are already full.'
        #(#many 'En accueillir 600' 'Take in 600') #(#some 'En accueillir 200' 'Take in 200') #(#none 'Refuser' 'Refuse'))
      #(#requisition 'Réquisitions' 'Requisitions'
        'L''armée réquisitionne le gymnase (centre de tri) et les bus municipaux.' 'The army requisitions the gymnasium (a sorting centre) and the town buses.'
        #(#comply 'Obtempérer' 'Comply') #(#negotiate 'Négocier de garder les bus' 'Negotiate to keep the buses')))
  ]
]

"the home-front town: 35 000 inhabitants in a country at war (requires the option darkTimes)"
MidTown subclass: HomeFrontTown [
  cityName [ ^'Bréval-sur-Loue' ]
  key [ ^#homeFront ]
  districtsSpec [
    ^#(#(1 'Centre' #centre 9000) #(2 'Les Casernes' #district 8000) #(3 'La Poudrerie' #estate 7000) #(4 'Le Port fluvial' #district 6000)
       #(5 'Les Coteaux' #district 5000))
  ]
  mayorParty [ ^#centre ]
  setUpStory: c [
    c options darkTimes ifFalse: [^CityError signal: 'city: the home-front town needs the option darkTimes'].
    super setUpStory: c.
    "an arms factory hires"
    (c economy sector: #industry) health: 80.
    c regimeTo: #emergency.
    c startWar.
    c scheduled add: #(6 #event #refugeesArrive); add: #(10 #event #requisition); add: #(40 #regime #authoritarian);
      add: #(120 #conflict #ceasefire); add: #(180 #regime #transition).
    c info newWeek: c attentionCapacity
  ]
]

"requires: Array City CityError CityEventCatalog CityObject MidTown OrderedCollection"
