"City Hall (epic #734), step 5: full local politics.
 - From 1 000 inhabitants the election is a list vote in two rounds with a majority bonus (the winner
   takes half the seats plus its share of the rest). A campaign opens 26 weeks before the end of the
   term: the mayor makes promises (tracked objects), a citizens' list appears on the topic that goes
   worst, and between the rounds lists above 5 % can merge; a merged list joins the majority with a
   coalition topic it watches, and leaves after two bad quarters.
 - Councillors have a price (a delegation or an equipment in their district): paying it buys their
   relation, and can bring an opponent into the majority.
 - Interest groups have a relation, a power that grows with the town and a memory of broken promises;
   they weigh on the list vote. The local paper's line follows its editor and the scandals; a press
   conference sets its agenda.
 - Affairs (CityAffair) are hidden facts with witnesses: a bribe, a rigged tender, a conflict of
   interest, racketeering, infiltration of public contracts, collusion. A hidden affair may be found
   (witnesses' integrity and grudges, the press, controls, less so when people are afraid); then the
   mayor answers (deny, minimise, scapegoat, assume, counter-attack) and the judicial chain runs on its
   own clock: preliminary investigation (6 months to 4 years), indictment, trial, verdict, and for the
   mayor possibly ineligibility, which ends the game.
 - Organised crime is there, soberly: a racket on shopkeepers, a suspicious firm in a tender, threats
   against witnesses and the mayor, protection, and fear in the population, which lowers the opinion
   on safety and silences witnesses. Reporting and refusing are always possible and affordable."

"a list in a municipal election"
CityObject subclass: CityList [
  | id key leader members topic mergedInto votes1 votes2 |
  CityList class >> id: n key: k leader: p topic: t [ ^self new setId: n key: k leader: p topic: t ]
  setId: n key: k leader: p topic: t [ id := n. key := k. leader := p. members := OrderedCollection new. topic := t. votes1 := 0. votes2 := 0 ]
  id [ ^id ]
  "#mayor, #opposition or #citizens"
  key [ ^key ]
  leader [ ^leader ]
  members [ ^members ]
  topic [ ^topic ]
  mergedInto [ ^mergedInto ]
  mergedInto: n [ mergedInto := n ]
  isMerged [ ^mergedInto notNil ]
  votes1 [ ^votes1 ]
  votes1: n [ votes1 := n ]
  votes2 [ ^votes2 ]
  votes2: n [ votes2 := n ]
]

"the campaign of a list election: lists, rounds, merges"
CityObject subclass: CityCampaign [
  | opened lists round total1 total2 |
  setOpened: w [ opened := w. lists := OrderedCollection new. round := 0. total1 := 0. total2 := 0 ]
  opened [ ^opened ]
  lists [ ^lists ]
  "0: campaigning, 1: first round counted, 2: over"
  round [ ^round ]
  round: n [ round := n ]
  total1 [ ^total1 ]
  total1: n [ total1 := n ]
  total2 [ ^total2 ]
  total2: n [ total2 := n ]
  list: anId [ ^lists detect: [:l | l id = anId] ifNone: [nil] ]
  listKeyed: aKey [ ^lists detect: [:l | l key == aKey] ifNone: [nil] ]
  "percent of the first round"
  share1Of: aList [ ^total1 = 0 ifTrue: [0] ifFalse: [aList votes1 * 100 // total1] ]
  share2Of: aList [ ^total2 = 0 ifTrue: [0] ifFalse: [aList votes2 * 100 // total2] ]
]

"a campaign promise: a topic whose opinion must rise by a margin before its deadline"
CityObject subclass: CityPromise [
  | topic week baseline deadline state |
  CityPromise class >> topic: t week: w baseline: b deadline: d [ ^self new setTopic: t week: w baseline: b deadline: d ]
  setTopic: t week: w baseline: b deadline: d [ topic := t. week := w. baseline := b. deadline := d. state := #pending ]
  topic [ ^topic ]
  week [ ^week ]
  baseline [ ^baseline ]
  deadline [ ^deadline ]
  deadline: w [ deadline := w ]
  "#pending, #kept or #broken"
  state [ ^state ]
  state: aSymbol [ state := aSymbol ]
]

"an interest group: relation with the mayor, power (times the town's size), memory of broken promises"
CityObject subclass: CityGroup [
  | key topic relation base memory |
  CityGroup class >> key: k topic: t base: b [ ^self new setKey: k topic: t base: b ]
  setKey: k topic: t base: b [ key := k. topic := t. base := b. relation := 0. memory := 0 ]
  key [ ^key ]
  topic [ ^topic ]
  relation [ ^relation ]
  relation: n [ relation := (n max: -100) min: 100 ]
  memory [ ^memory ]
  remember [ memory := memory + 1 ]
  powerIn: aCity [ ^base * (aCity population // 1000 + 1) ]
]

"an affair: a hidden fact with witnesses, then the judicial chain"
CityObject subclass: CityAffair [
  | id kind gravity target witnesses since stage next response silenced outcome history |
  CityAffair class >> id: n kind: k gravity: g target: t witnesses: w since: s [ ^self new setId: n kind: k gravity: g target: t witnesses: w since: s ]
  setId: n kind: k gravity: g target: t witnesses: w since: s [
    id := n. kind := k. gravity := g. target := t. witnesses := w. since := s. stage := #hidden. silenced := false. history := OrderedCollection new
  ]
  id [ ^id ]
  kind [ ^kind ]
  gravity [ ^gravity ]
  gravity: n [ gravity := (n max: 0) min: 100 ]
  "#mayor, a person id, or #crime (people outside the town hall)"
  target [ ^target ]
  target: x [ target := x ]
  witnesses [ ^witnesses ]
  since [ ^since ]
  "#hidden #article #investigation #indictment #trial #closed"
  stage [ ^stage ]
  next [ ^next ]
  to: aStage at: w next: n [ stage := aStage. next := n. history add: {w. aStage} ]
  history [ ^history ]
  response [ ^response ]
  response: aSymbol [ response := aSymbol ]
  isSilenced [ ^silenced ]
  silence [ silenced := true ]
  protect [ silenced := false ]
  "#dropped #acquitted #convicted #ineligible"
  outcome [ ^outcome ]
  outcome: aSymbol [ outcome := aSymbol ]
  isHidden [ ^stage == #hidden ]
  isKnown [ ^stage ~~ #hidden ]
  isOpen [ ^stage ~~ #closed ]
  isJudicial [ ^#(#investigation #indictment #trial) includes: stage ]
]

City extend [
  City class >> groupSpecs [
    ^#(#(#shopkeeper #jobs 3) #(#developer #housing 3) #(#residents #living 2) #(#environmentalists #living 2) #(#landlord #housing 2)
       #(#employer #jobs 4) #(#clubPresident #living 2))
  ]
  City class >> responses [ ^#(#deny #minimise #scapegoat #assume #counterattack) ]
  "who knows what, per kind of affair: roles whose holders become witnesses"
  City class >> witnessRoles [
    ^#(#(#bribe #(#developer #clerk #manager)) #(#riggedTender #(#technician #worksHead #clerk)) #(#conflictOfInterest #(#deputy #clerk))
       #(#racket #(#shopkeeper #cafe #baker)) #(#infiltration #(#technician #worksHead #adminHead)) #(#collusion #(#shopkeeper #manager))
       #(#campaignAbuse #(#correspondent #editor #clerk)))
  ]
  groups [ ^groups ]
  group: aKey [ ^groups detect: [:g | g key == aKey] ifNone: [nil] ]
  campaign [ ^campaign ]
  promises [ ^promises ]
  affairs [ ^affairs ]
  affair: anId [ ^affairs detect: [:a | a id = anId] ifNone: [nil] ]
  fear [ ^fear ]
  fear: n [ fear := (n max: 0) min: 100 ]
  coalition [ ^coalition ]
  bargained [ ^bargained ]
  setUpPolitics [
    groups := (City groupSpecs collect: [:s | CityGroup key: (s at: 1) topic: (s at: 2) base: (s at: 3)]) asOrderedCollection.
    promises := OrderedCollection new.
    affairs := OrderedCollection new.
    fear := 0.
    bargained := OrderedCollection new
  ]
  politicsLoaded [
    self check: ((groups isKindOf: OrderedCollection) and: [(promises isKindOf: OrderedCollection) and: [affairs isKindOf: OrderedCollection]]).
    self check: ((fear isInteger and: [fear between: 0 and: 100]) and: [bargained isKindOf: OrderedCollection]).
    self check: (campaign isNil or: [campaign isKindOf: CityCampaign]).
    self check: (coalition isNil or: [coalition isArray and: [coalition size = 3]])
  ]
  usesListVote [ ^country usesListVote: self population ]
  "--- the weekly politics of step 5 (called from politicsPhase:)"
  localPoliticsWeek: aSim [
    | tw |
    tw := country termWeeks.
    (self usesListVote and: [campaign isNil and: [(week + 1 + 26) \\ tw = 0]]) ifTrue: [self openCampaign].
    (campaign notNil and: [campaign round = 0 and: [(week + 2) \\ tw = 0]]) ifTrue: [self firstRound].
    self isMonthStart ifTrue: [self monthlyPolitics: aSim].
    self checkPromises
  ]
  monthlyPolitics: aSim [
    | r |
    affairs isEmpty ifFalse: [
      r := self random: #justice.
      affairs do: [:a | a isHidden ifTrue: [(r chance: (self discoveryOf: a)) ifTrue: [self discover: a]]]].
    "fear: it grows while a racket goes on and fades otherwise; a frightened town thinks worse of its safety"
    (self hasFlag: #racketeering) ifTrue: [self fear: fear + 2] ifFalse: [fear > 0 ifTrue: [self fear: fear - 1]].
    fear >= 10 ifTrue: [self opinion: #safety by: fear // 10 negated for: #all].
    "the paper's line drifts toward its editor's mood"
    media do: [:m | | ed |
      ed := people detect: [:p | p role == #editor] ifNone: [nil].
      ed isNil ifFalse: [m line: m line + ((ed relation // 2 - m line) quo: 4)]]
  ]
  "--- the campaign"
  openCampaign [
    | mine theirs citizens worst leader |
    campaign := CityCampaign new setOpened: week.
    self flag: #campaign.
    mine := CityList id: self newId key: #mayor leader: self mayor id topic: #living.
    (self councillors select: [:p | p notNil and: [p isMajority and: [p role ~~ #mayor]]]) do: [:p | mine members add: p id].
    theirs := self councillors select: [:p | p notNil and: [p isMajority not]].
    leader := theirs isEmpty ifTrue: [(self newCandidate: #opposition) id] ifFalse: [theirs first id].
    theirs := CityList id: self newId key: #opposition leader: leader topic: #taxes.
    (self councillors select: [:p | p notNil and: [p isMajority not and: [p id ~= leader]]]) do: [:p | theirs members add: p id].
    worst := City topics inject: City topics first into: [:w :t | (self opinionOn: t) < (self opinionOn: w) ifTrue: [t] ifFalse: [w]].
    citizens := CityList id: self newId key: #citizens leader: (self newCandidate: #citizens) id topic: worst.
    3 timesRepeat: [citizens members add: (self newCandidate: #citizens) id].
    campaign lists add: mine; add: theirs; add: citizens.
    self note: #'city.note.campaign' args: {#topic. CityText at: ('city.topic.' , worst) asSymbol}
  ]
  newCandidate: aFaction [
    | p |
    p := CityNames newPerson: self role: #candidate faction: aFaction.
    p district: 1.
    people add: p.
    ^p
  ]
  promise: aTopic [
    (campaign notNil and: [campaign round = 0]) ifFalse: [^#refused].
    ((City topics includes: aTopic) and: [promises size < 30]) ifFalse: [^#refused].
    ((promises select: [:p | p week >= campaign opened]) size >= 8) ifTrue: [^#refused].
    (promises anySatisfy: [:p | p topic == aTopic and: [p state == #pending]]) ifTrue: [^#refused].
    promises add: (CityPromise topic: aTopic week: week baseline: (self opinionOn: aTopic) deadline: week + 26 + country termWeeks).
    self note: #'city.note.promise' args: {#topic. CityText at: ('city.topic.' , aTopic) asSymbol}.
    ^#ok
  ]
  "points a cohort gives the mayor's list: promises on topics it is unhappy with, groups"
  promiseBonusFor: aCohort [
    | n |
    n := 0.
    promises do: [:p | (p state == #pending and: [(aCohort opinionOn: p topic) < 0]) ifTrue: [n := n + 2]].
    ^n min: 8
  ]
  groupBonus [ ^City clamp: (groups inject: 0 into: [:s :g | s + (g relation * (g powerIn: self))]) // 1000 low: -6 high: 6 ]
  "the votes of a round: {mayor. opposition. citizens} shares per cohort, with the merges of round 2"
  countRound: aRound [
    | r noise gb mine theirs cit lists total |
    r := self random: #politics.
    noise := r between: -3 and: 3.
    gb := self groupBonus + self nationalWave.
    mine := 0. theirs := 0. cit := 0.
    cohorts do: [:c | | v m t citizensList |
      v := c size * (City turnoutOf: c band) // 100.
      v > 0 ifTrue: [
        citizensList := campaign listKeyed: #citizens.
        t := City clamp: 12 + (((c opinionOn: citizensList topic) negated max: 0) // 2) + ((c approval negated max: 0) // 4) low: 8 high: 35.
        m := City clamp: 50 + (c approval * 6 // 10) + (self promiseBonusFor: c) + gb + noise low: 5 high: 95.
        mine := mine + (v * m * (100 - t) // 10000).
        cit := cit + (v * t // 100).
        theirs := theirs + (v - (v * m * (100 - t) // 10000) - (v * t // 100))]].
    lists := {campaign listKeyed: #mayor. campaign listKeyed: #opposition. campaign listKeyed: #citizens}.
    aRound = 1 ifTrue: [
      (lists at: 1) votes1: mine. (lists at: 2) votes1: theirs. (lists at: 3) votes1: cit.
      ^campaign total1: mine + theirs + cit].
    "round 2: a merged list brings 70 % of its voters; a list under 10 % that did not merge is gone"
    {mine. theirs. cit} doWithIndex: [:v :i | (lists at: i) votes2: v].
    lists do: [:l | l isMerged ifTrue: [| into |
      into := campaign list: l mergedInto.
      into votes2: into votes2 + (l votes2 * 7 // 10).
      l votes2: 0]].
    lists do: [:l | (l isMerged not and: [(campaign share1Of: l) < 10]) ifTrue: [l votes2: 0]].
    total := lists inject: 0 into: [:s :l | s + l votes2].
    campaign total2: total
  ]
  firstRound [
    | mine |
    self countRound: 1.
    campaign round: 1.
    mine := campaign listKeyed: #mayor.
    self note: #'city.note.firstRound' args: {#mine. campaign share1Of: mine. #theirs. campaign share1Of: (campaign listKeyed: #opposition).
      #citizens. campaign share1Of: (campaign listKeyed: #citizens)}
  ]
  "between the rounds: the mayor's list absorbs another list above 5 %"
  merge: aListId [
    | l mine |
    (campaign notNil and: [campaign round = 1]) ifFalse: [^#refused].
    l := campaign list: aListId.
    mine := campaign listKeyed: #mayor.
    (l isNil or: [l == mine or: [l isMerged or: [(campaign share1Of: l) < 5]]]) ifTrue: [^#refused].
    "a list elected in the first round: there is no second"
    (campaign lists anySatisfy: [:x | (campaign share1Of: x) > 50]) ifTrue: [^#refused].
    l mergedInto: mine id.
    self note: #'city.note.merged' args: {#topic. CityText at: ('city.topic.' , l topic) asSymbol}.
    ^#ok
  ]
  "the list election: round 2 unless a list won the first, then the seats with a majority bonus"
  holdListElection [
    | mine winner lists seats bonus rest alloc elected r mayorIn e share opp citizens |
    r := self random: #politics.
    mine := campaign listKeyed: #mayor.
    opp := campaign listKeyed: #opposition.
    citizens := campaign listKeyed: #citizens.
    lists := {mine. opp. citizens}.
    (lists anySatisfy: [:l | (campaign share1Of: l) > 50])
      ifTrue: [lists do: [:l | l votes2: l votes1]. campaign total2: campaign total1]
      ifFalse: [
        "the opposition courts the citizens' list if the mayor did not"
        (citizens isMerged not and: [(campaign share1Of: citizens) >= 5 and: [r chance: 600]]) ifTrue: [citizens mergedInto: opp id].
        self countRound: 2].
    campaign round: 2.
    winner := lists inject: mine into: [:w :l | l votes2 > w votes2 ifTrue: [l] ifFalse: [w]].
    seats := country seatsFor: self population.
    bonus := seats + 1 // 2.
    rest := seats - bonus.
    alloc := self seats: rest among: lists.
    elected := OrderedCollection new.
    lists doWithIndex: [:l :i | | n |
      n := (alloc at: i) + (l == winner ifTrue: [bonus] ifFalse: [0]).
      elected addAll: (self candidatesOf: l count: n)].
    share := campaign share2Of: mine.
    mayorIn := winner == mine.
    e := CityElection new setWeek: week year: self year
      seats: (elected select: [:id | self isOnMayorsSide: id]) size
      opposition: (elected reject: [:id | self isOnMayorsSide: id]) size
      turnout: (self voters = 0 ifTrue: [0] ifFalse: [campaign total2 * 100 // self voters]) share: share mayor: mayorIn
      elected: elected asArray legacy: (CityLegacy of: self).
    elections add: e.
    self unflag: #campaign.
    self note: #'city.note.listElection' args: {#share. share. #seats. e seats. #opposition. e opposition}.
    mayorIn ifFalse: [campaign := nil. ^self endGame: #defeated].
    self installCouncil: elected.
    campaign := nil.
    (week + 1) // country termWeeks >= options terms ifTrue: [^self endGame: #completed].
    self note: #'city.note.reelected'
  ]
  isOnMayorsSide: anId [
    | mine |
    mine := campaign listKeyed: #mayor.
    ^(self listOf: anId) ifNil: [false] ifNotNil: [:l | l == mine or: [l mergedInto = mine id]]
  ]
  listOf: anId [ ^campaign lists detect: [:l | l leader = anId or: [l members includes: anId]] ifNone: [nil] ]
  "largest remainder among lists of 5 % and more (merged lists count with their partner)"
  seats: n among: lists [
    | votes total alloc rems given |
    votes := lists collect: [:l | ((campaign share2Of: l) >= 5) ifTrue: [l votes2] ifFalse: [0]].
    total := votes inject: 0 into: [:a :b | a + b].
    total = 0 ifTrue: [^lists collect: [:l | 0]].
    alloc := votes collect: [:v | v * n // total].
    given := alloc inject: 0 into: [:a :b | a + b].
    rems := (1 to: lists size) asArray sort: [:i :j | ((votes at: i) * n \\ total) > ((votes at: j) * n \\ total) or: [
      ((votes at: i) * n \\ total) = ((votes at: j) * n \\ total) and: [i < j]]].
    rems do: [:i | (given < n and: [(votes at: i) > 0]) ifTrue: [alloc at: i put: (alloc at: i) + 1. given := given + 1]].
    ^alloc
  ]
  "the n elected of a list: merged partners get places in proportion to their first-round votes
   (at least one); the list's own people fill the rest, then new candidates"
  candidatesOf: aList count: n [
    | own ids partners |
    own := OrderedCollection new.
    own add: aList leader; addAll: aList members.
    ids := OrderedCollection new.
    (campaign lists select: [:l | l mergedInto = aList id]) do: [:l | | k people |
      k := n * l votes1 // ((aList votes1 + l votes1) max: 1) max: 1.
      people := OrderedCollection new.
      people add: l leader; addAll: l members.
      [people size < k] whileTrue: [people add: (self newCandidate: l key) id].
      ids addAll: (people copyFrom: 1 to: k)].
    partners := ids.
    ids := OrderedCollection new.
    ids addAll: (own copyFrom: 1 to: (((n - partners size) max: 0) min: own size)).
    [ids size + partners size < n] whileTrue: [ids add: (self newCandidate: aList key) id].
    ids addAll: partners.
    ^(ids copyFrom: 1 to: (n min: ids size)) asArray
  ]
  installCouncil: elected [
    | mine partners |
    mine := campaign listKeyed: #mayor.
    partners := OrderedCollection new.
    self councillors do: [:p | (p notNil and: [(elected includes: p id) not]) ifTrue: [p role: #former]].
    elected do: [:id | | p l |
      p := self person: id.
      l := self listOf: id.
      p role == #mayor ifFalse: [(#(#deputy #councillor) includes: p role) ifFalse: [p role: #councillor]].
      p majority: (self isOnMayorsSide: id).
      (l notNil and: [l ~~ mine and: [l mergedInto = mine id]]) ifTrue: [partners add: id. p relation: (p relation max: 10)]].
    council members: elected.
    council seats: elected size.
    partners isEmpty ifFalse: [| l |
      l := campaign lists detect: [:x | x mergedInto = mine id].
      coalition := {l topic. partners asArray. 0}]
  ]
  "a coalition partner watches its topic each quarter: two bad quarters and it leaves"
  coalitionSession [
    | strikes |
    coalition isNil ifTrue: [^self].
    (self opinionOn: (coalition at: 1)) < -15
      ifTrue: [strikes := (coalition at: 3) + 1]
      ifFalse: [strikes := 0].
    coalition := {coalition at: 1. coalition at: 2. strikes}.
    strikes = 1 ifTrue: [self note: #'city.note.coalitionWarns' args: {#topic. CityText at: ('city.topic.' , (coalition at: 1)) asSymbol}].
    strikes >= 2 ifTrue: [
      (coalition at: 2) do: [:id | (self person: id) majority: false].
      self note: #'city.note.coalitionLeaves'.
      coalition := nil]
  ]
  "--- promises: kept when the opinion rose by 5 before the deadline"
  checkPromises [
    promises do: [:p | (p state == #pending and: [week >= p deadline]) ifTrue: [
      (self opinionOn: p topic) >= (p baseline + 5)
        ifTrue: [p state: #kept. self opinion: #integrity by: 2 for: #all]
        ifFalse: [
          p state: #broken.
          self opinion: #integrity by: -4 for: #all.
          groups do: [:g | g topic == p topic ifTrue: [g remember. g relation: g relation - 10]]].
      self note: (p state == #kept ifTrue: [#'city.note.promiseKept'] ifFalse: [#'city.note.promiseBroken'])
        args: {#topic. CityText at: ('city.topic.' , p topic) asSymbol}]]
  ]
  "--- a councillor's price: a delegation for the ambitious, an equipment in his district otherwise"
  priceOf: aPerson [ ^aPerson ambition >= 50 ifTrue: [#delegation] ifFalse: [#equipment] ]
  bargain: anId [
    | p |
    p := self person: anId.
    (p isNil or: [p isCouncillor not or: [p role == #mayor or: [bargained includes: anId]]]) ifTrue: [^#refused].
    (self priceOf: p) == #equipment
      ifTrue: [
        budget cash < 30000 ifTrue: [^#refused].
        budget addCash: -30000.
        budget addYtd: #investment amount: 30000.
        self service: #leisure put: (self service: #leisure) + 2.
        p relation: p relation + 40]
      ifFalse: [p relation: p relation + 30. p loyalty: p loyalty + 20].
    bargained add: anId.
    "a grey zone: each bargain is a little favouritism"
    scandalRisk := scandalRisk + 5.
    (p isMajority not and: [p relation >= 30]) ifTrue: [p majority: true. self note: #'city.note.rallied' args: {#name. p name}].
    self note: #'city.note.bargain' args: {#name. p name. #price. CityText at: ('city.price.' , (self priceOf: p)) asSymbol}.
    ^#ok
  ]
  "--- the press: a conference sets the paper's topic of the week"
  pressConference: aTopic [
    (City topics includes: aTopic) ifFalse: [^#refused].
    media isEmpty ifTrue: [^#refused].
    media do: [:m |
      m publish: {week. aTopic. #good}.
      m line: m line + 2.
      self opinion: aTopic by: 2 for: m readers asArray].
    self note: #'city.note.pressConference' args: {#topic. CityText at: ('city.topic.' , aTopic) asSymbol}.
    ^#ok
  ]
  "--- affairs"
  createAffair: aKind gravity: g target: aTarget [
    | roles ids t a |
    roles := (City witnessRoles detect: [:x | x first == aKind] ifNone: [#(#x #())]) at: 2.
    ids := OrderedCollection new.
    roles do: [:role | | p |
      p := role == #deputy
        ifTrue: [people detect: [:x | x role == #deputy] ifNone: [nil]]
        ifFalse: [(self holderOf: role) ifNil: [people detect: [:x | x role == role] ifNone: [nil]]].
      (p notNil and: [(ids includes: p id) not]) ifTrue: [ids add: p id]].
    t := aTarget == #mayor | (aTarget == #crime)
      ifTrue: [aTarget]
      ifFalse: [aTarget == #deputy
        ifTrue: [(people detect: [:x | x role == #deputy] ifNone: [nil]) ifNil: [#mayor] ifNotNil: [:p | p id]]
        ifFalse: [(self holderOf: aTarget) ifNil: [#mayor] ifNotNil: [:p | p id]]].
    a := CityAffair id: self newId kind: aKind gravity: g target: t witnesses: ids asArray since: week.
    affairs add: a.
    "organised crime is reported, not hidden: the investigation starts at once"
    t == #crime ifTrue: [self startInvestigation: a].
    ^a
  ]
  "per mille a month: witnesses who talk, the press, controls; fear keeps people quiet"
  discoveryOf: anAffair [
    | n |
    n := anAffair gravity.
    anAffair witnesses do: [:id | | p |
      p := self person: id.
      p isNil ifFalse: [n := n + ((100 - p integrity) // 5) + ((p relation negated max: 0) // 5)]].
    media isEmpty ifFalse: [n := n + 20].
    (self hasFlag: #ethics) ifTrue: [n := n + 20].
    ^City clamp: n - fear low: 5 high: 400
  ]
  discover: anAffair [
    anAffair to: #article at: week next: week + 4.
    self opinion: #integrity by: (anAffair gravity // 5) negated for: #all.
    media do: [:m | m publish: {week. #integrity. #bad}. m line: m line - 10].
    scheduled add: {week + 4. #affair. anAffair id}.
    self note: #'city.note.affairOut' args: {#kind. CityText at: ('city.affair.' , anAffair kind) asSymbol. #who. self targetName: anAffair}
  ]
  targetName: anAffair [
    anAffair target == #mayor ifTrue: [^CityText at: #'city.role.mayor'].
    anAffair target == #crime ifTrue: [^CityText at: #'city.ui.crime'].
    ^(self person: anAffair target) ifNil: ['?'] ifNotNil: [:p | p name]
  ]
  respond: anId with: aResponse [
    | a |
    a := self affair: anId.
    (a notNil and: [a stage == #article and: [a response isNil and: [City responses includes: aResponse]]]) ifFalse: [^#refused].
    aResponse == #scapegoat ifTrue: [(self scapegoatFor: a) ifFalse: [^#refused]].
    a response: aResponse.
    aResponse == #minimise ifTrue: [self opinion: #integrity by: -3 for: #all].
    aResponse == #assume ifTrue: [self opinion: #integrity by: (a gravity // 4) negated for: #all. a gravity: a gravity // 2].
    aResponse == #counterattack ifTrue: [
      media do: [:m | m line: m line - 10].
      self relation: #opposition by: -10.
      self opinion: #integrity by: -2 for: #all].
    self startInvestigation: a.
    self note: #'city.note.response' args: {#response. CityText at: ('city.response.' , aResponse) asSymbol}.
    ^#ok
  ]
  "a member of staff who knew carries the blame; he may talk"
  scapegoatFor: anAffair [
    | staff p post |
    staff := anAffair witnesses detect: [:id | (self postHeldBy: id) notNil] ifNone: [nil].
    staff isNil ifTrue: [^false].
    p := self person: staff.
    post := self postHeldBy: staff.
    self vacate: post role.
    union mood: union mood - 10.
    anAffair target: staff.
    p integrity > 60 ifTrue: [anAffair target: #mayor. anAffair gravity: anAffair gravity + 20].
    ^true
  ]
  postHeldBy: anId [ ^posts detect: [:p | p holder = anId] ifNone: [nil] ]
  startInvestigation: anAffair [
    | r |
    r := self random: #justice.
    anAffair to: #investigation at: week next: week + (options delay: 26 + (r below: 183)).
    scheduled add: {anAffair next. #affair. anAffair id}.
    "where organised crime is at work, a witness gets threatened"
    (((self hasFlag: #racketeering) or: [self hasFlag: #infiltrated]) and: [anAffair witnesses notEmpty])
      ifTrue: [scheduled add: {week + 4. #event. #threatWitness}]
  ]
  "the judicial clock: each scheduled step moves the affair on"
  affairStep: anId [
    | a r evidence guilt |
    a := self affair: anId.
    (a isNil or: [a isOpen not or: [a next notNil and: [a next > week]]]) ifTrue: [^self].
    a stage == #article ifTrue: [a response isNil ifTrue: [self respond: anId with: #minimise]. ^self].
    r := self random: #justice.
    a stage == #investigation ifTrue: [
      evidence := a gravity + (self talkingWitnesses: a) * 10 + (r between: -10 and: 10) - (fear // 5).
      evidence < 50 ifTrue: [a to: #closed at: week next: nil. a outcome: #dropped.
        ^self note: #'city.note.affairDropped' args: {#kind. CityText at: ('city.affair.' , a kind) asSymbol}].
      a to: #indictment at: week next: week + (options delay: 26 + (r below: 53)).
      scheduled add: {a next. #affair. a id}.
      a target == #mayor ifTrue: [
        self opinion: #integrity by: -8 for: #all.
        self relation: #council by: -10].
      ^self note: #'city.note.indicted' args: {#who. self targetName: a}].
    a stage == #indictment ifTrue: [
      a to: #trial at: week next: week + 1.
      scheduled add: {a next. #affair. a id}.
      ^self note: #'city.note.trial' args: {#who. self targetName: a}].
    a stage == #trial ifTrue: [
      guilt := a gravity + ((self talkingWitnesses: a) * 10) + (a response == #deny ifTrue: [20] ifFalse: [0])
        - (a response == #assume ifTrue: [20] ifFalse: [0]) + (r between: -10 and: 10).
      a to: #closed at: week next: nil.
      guilt < 50 ifTrue: [a outcome: #acquitted. a target == #mayor ifTrue: [self opinion: #integrity by: 2 for: #all].
        ^self note: #'city.note.acquitted' args: {#who. self targetName: a}].
      a outcome: ((a target == #mayor and: [guilt >= 70 and: [a gravity >= 50]]) ifTrue: [#ineligible] ifFalse: [#convicted]).
      a response == #deny ifTrue: [self opinion: #integrity by: (a gravity // 4) negated for: #all].
      self note: #'city.note.convicted' args: {#who. self targetName: a}.
      self sentence: a]
  ]
  talkingWitnesses: anAffair [
    anAffair isSilenced ifTrue: [^0].
    ^(anAffair witnesses select: [:id | (self person: id) ifNil: [false] ifNotNil: [:p | p integrity > 50 or: [p relation < -20]]]) size
  ]
  sentence: anAffair [
    | t |
    t := anAffair target.
    t == #crime ifTrue: [
      self fear: fear - 30.
      self unflag: #racketeering; unflag: #infiltrated.
      ^self opinion: #safety by: 5 for: #all].
    t == #mayor ifTrue: [
      anAffair outcome == #ineligible ifTrue: [^self endGame: #ineligible].
      ^self opinion: #integrity by: -10 for: #all].
    (self person: t) ifNotNil: [:p |
      (self postHeldBy: t) ifNotNil: [:post | self vacate: post role].
      p isCouncillor ifTrue: [p role: #former. council members: (council members reject: [:id | id = t])].
      self opinion: #integrity by: -3 for: #all]
  ]
  "the witnesses of the latest investigation are protected, or frightened into silence"
  latestInvestigation [ ^affairs reverse detect: [:a | a stage == #investigation] ifNone: [nil] ]
  protectWitnesses [ self latestInvestigation ifNotNil: [:a | a protect] ]
  intimidateWitnesses [ self latestInvestigation ifNotNil: [:a | a silence] ]
  "a person under police protection: costly, and his affair's witnesses talk again"
  protect: anId [
    | p |
    p := self person: anId.
    (p isNil or: [budget cash < 20000]) ifTrue: [^#refused].
    budget addCash: -20000.
    budget addYtd: #expenses amount: 20000.
    affairs do: [:a | (a isJudicial and: [a witnesses includes: anId]) ifTrue: [a protect]].
    self fear: fear - 5.
    self note: #'city.note.protected' args: {#name. p name}.
    ^#ok
  ]
  "--- how the town looks: a climate word rather than a number"
  climate [ fear >= 40 ifTrue: [^#afraid]. fear >= 15 ifTrue: [^#uneasy]. ^#calm ]
  "the average opinion of a segment on a topic (adults)"
  opinionOf: aSegment on: aTopic [
    | n sum |
    n := 0. sum := 0.
    cohorts do: [:c | (c segment == aSegment and: [c band ~~ #young]) ifTrue: [n := n + c size. sum := sum + (c size * (c opinionOn: aTopic))]].
    ^n = 0 ifTrue: [0] ifFalse: [sum // n]
  ]
]

"--- the events of step 5: corruption, organised crime, integrity (drawn in a small town)"
CityEventCatalog extend [
  CityEventCatalog class >> politicsData [
    ^#(
      #(#developerOffer 15 0 8 #integrity #refuse #(#(#popAbove 1500) #(#noFlag #ethics)) #(
        #(#accept #(#(#project #stadium 300000 100 40 #leisure 15) #(#relation #developer 30) #(#affair #bribe 60 #mayor)))
        #(#refuse #(#(#relation #developer -20)))
        #(#report #(#(#relation #developer -40) #(#opinion #integrity 3 #all)))))
      #(#riggedTender 15 0 6 #integrity #open #(#(#popAbove 1500)) #(
        #(#award #(#(#cash 20000) #(#affair #riggedTender 40 #worksHead)))
        #(#open #(#(#cash -15000)))))
      #(#deputyConflict 15 0 6 #integrity #recuse #() #(
        #(#allow #(#(#relation #council 10) #(#affair #conflictOfInterest 35 #deputy)))
        #(#recuse #(#(#relation #council -5)))))
      #(#racket 10 0 6 #safety #report #(#(#popAbove 1500) #(#noFlag #racketeering)) #(
        #(#report #(#(#affair #racket 50 #crime) #(#fear 10) #(#flag #reportedRacket) #(#relation #shopkeeper 10)))
        #(#ignore #(#(#flag #racketeering) #(#fear 15) #(#relation #shopkeeper -15)))))
      #(#lowBid 10 0 8 #integrity #reject #(#(#popAbove 1500)) #(
        #(#award #(#(#cash 40000) #(#affair #infiltration 45 #mayor) #(#flag #infiltrated)))
        #(#reject #(#(#cash -10000)))
        #(#committee #(#(#cash -25000) #(#flag #ethics)))))
      #(#threatWitness 0 0 3 #safety #ignore #() #(
        #(#protect #(#(#cash -20000) #(#protectWitnesses)))
        #(#ignore #(#(#intimidate) #(#fear 10)))))
      #(#threatMayor 20 0 4 #safety #complain #(#(#flag #reportedRacket)) #(
        #(#complain #(#(#cash -5000) #(#fear -5) #(#opinion #safety 3 #all) #(#unflag #reportedRacket)))
        #(#yield #(#(#affair #collusion 70 #mayor) #(#fear -10) #(#unflag #reportedRacket)))))
      #(#ethicsOfficer 10 0 8 #integrity #no #(#(#noFlag #ethics)) #(
        #(#appoint #(#(#yearly #expense #ethics 20000 6) #(#flag #ethics) #(#opinion #integrity 4 #all)))
        #(#no #())))
      #(#campaignBulletin 30 0 4 #integrity #refrain #(#(#flag #campaign)) #(
        #(#publish #(#(#opinion #living 4 #all) #(#affair #campaignAbuse 30 #mayor)))
        #(#refrain #())))
    )
  ]
  CityEventCatalog class >> politicsTexts [
    ^#(
      #(#developerOffer 'Le promoteur Varnier fait une offre' 'The developer Varnier makes an offer'
        'Il financerait la rénovation du stade si la modification du plan d''urbanisme passe avant l''été.' 'He would pay for the stadium renovation if the zoning change passes before the summer.'
        #(#accept 'Accepter l''arrangement' 'Accept the arrangement') #(#refuse 'Refuser' 'Refuse') #(#report 'Refuser et le faire savoir' 'Refuse and make it known'))
      #(#riggedTender 'L''entreprise habituelle' 'The usual firm'
        'Le responsable technique propose de confier la voirie à l''entreprise habituelle sans vraie mise en concurrence.' 'The head of technical services suggests giving the roads to the usual firm without real competition.'
        #(#award 'Laisser faire (20 k€ économisés)' 'Let it happen (20 k€ saved)') #(#open 'Un vrai appel d''offres (15 k€)' 'A real tender (15 k€)'))
      #(#deputyConflict 'Le beau-frère de l''adjoint' 'The deputy''s brother-in-law'
        'L''entreprise du beau-frère d''un adjoint répond au marché de la cantine.' 'The firm of a deputy''s brother-in-law bids for the canteen contract.'
        #(#allow 'Ne rien dire' 'Say nothing') #(#recuse 'Demander à l''adjoint de se déporter' 'Ask the deputy to stand aside'))
      #(#racket 'Les commerçants paient' 'The shopkeepers pay'
        'Plusieurs commerçants versent une « protection » à une bande. Ils ont peur de parler.' 'Several shopkeepers pay a gang for "protection". They are afraid to speak.'
        #(#report 'Saisir le procureur' 'Go to the prosecutor') #(#ignore 'Ne pas s''en mêler' 'Keep out of it'))
      #(#lowBid 'Une offre anormalement basse' 'An abnormally low bid'
        'Une entreprise inconnue propose la voirie 30 % moins cher. Ses dirigeants sont introuvables.' 'An unknown firm offers the roads 30% cheaper. Its managers cannot be found.'
        #(#award 'Retenir l''offre' 'Accept the bid') #(#reject 'L''écarter' 'Reject it') #(#committee 'Une commission d''appel d''offres indépendante' 'An independent tender committee'))
      #(#threatWitness 'Un témoin est menacé' 'A witness is threatened'
        'Un témoin de l''enquête en cours a reçu des menaces.' 'A witness in the current investigation has been threatened.'
        #(#protect 'Demander sa protection (20 k€)' 'Ask for his protection (20 k€)') #(#ignore 'Ne rien faire' 'Do nothing'))
      #(#threatMayor 'Des menaces contre le maire' 'Threats against the mayor'
        'Une lettre anonyme vous conseille d''oublier la plainte.' 'An anonymous letter advises you to forget the complaint.'
        #(#complain 'Porter plainte et le dire' 'File a complaint and say so') #(#yield 'Céder en silence' 'Give in quietly'))
      #(#ethicsOfficer 'Un déontologue ?' 'An ethics officer?'
        'Une association propose un déontologue et la publication des marchés.' 'An association proposes an ethics officer and publishing the contracts.'
        #(#appoint 'Nommer un déontologue (20 k€ par an)' 'Appoint one (20 k€ a year)') #(#no 'Non' 'No'))
      #(#campaignBulletin 'Le bulletin municipal en campagne' 'The town bulletin during the campaign'
        'Le cabinet propose un numéro spécial sur le bilan du maire.' 'The cabinet suggests a special issue on the mayor''s record.'
        #(#publish 'Publier' 'Publish') #(#refrain 'S''abstenir' 'Refrain'))
    )
  ]
]

"requires: Array City CityElection CityEventCatalog CityLegacy CityNames CityObject CityText OrderedCollection"
