"City Hall (epic #734), step 14: a game for several players, the deterministic part.
 - CityTable: the seats, the towns, one weekly clock, one journal. Two modes:
   #council: 2 to 8 players around one town: the mayor, a coalition partner, opposition groups. Each
   group leads its councillors (voting lines, secret until the vote), proposes amendments to the
   budget, looks for hidden facts (known to its seat only) and has a private objective.
   #intercommunal: 2 to 8 mayors, each with a town, in the same country and the same world (shared
   national and world draws, shared lobbying), with a joint fund and joint projects voted by the towns.
 - A week is played when every present player has validated it, or when the timer forces it.
 - The secrets setting, fixed at creation, says how the game travels: #friends (every participant
   simulates the whole table) or #arbiter (one holds it and sends each seat its own view). The table
   is the same in both; 99-cityhallzonline.st carries it.
 - command:args:seat: is the only input; a malformed or forbidden command answers a symbol and
   changes nothing. replay: rebuilds a table from its settings and journal."

"a player's place"
CityObject subclass: CitySeat [
  | number role name town token present ahead actions objective secrets lines accepted revealed |
  CitySeat class >> number: n role: r town: t [ ^self new setNumber: n role: r town: t ]
  setNumber: n role: r town: t [
    number := n. role := r. town := t. present := false. ahead := 0. actions := 3. secrets := OrderedCollection new.
    lines := OrderedCollection new. accepted := 0. revealed := 0
  ]
  dataLoaded [
    self check: ((number isInteger and: [town isInteger]) and: [#(#mayor #partner #opposition) includes: role]).
    self check: ((ahead isInteger and: [actions isInteger]) and: [(secrets isKindOf: OrderedCollection) and: [lines isKindOf: OrderedCollection]])
  ]
  number [ ^number ]
  role [ ^role ]
  role: aSymbol [ role := aSymbol ]
  isMayor [ ^role == #mayor ]
  name [ ^name ]
  "index of its town"
  town [ ^town ]
  "who holds the seat: a participant number or a key; nil while it is free"
  token [ ^token ]
  isTaken [ ^token notNil ]
  take: aToken name: aString [ token := aToken. name := aString. present := true ]
  isPresent [ ^present ]
  present: aBoolean [ present := aBoolean ]
  "weeks validated in advance"
  ahead [ ^ahead ]
  ahead: n [ ahead := n ]
  "a group's actions left this week (the mayor spends the town's attention instead)"
  actions [ ^actions ]
  spend: n [ actions := actions - n ]
  newWeek [ actions := 3. ahead := ahead - 1 max: 0 ]
  objective [ ^objective ]
  objective: aTopic [ objective := aTopic ]
  "hidden facts this seat alone knows: {#affair or #fact. id}"
  secrets [ ^secrets ]
  "voting lines: {topic. #yes or #no}"
  lines [ ^lines ]
  lineOn: aTopic [ ^(lines detect: [:l | l first == aTopic] ifNone: [nil]) ifNotNil: [:l | l at: 2] ]
  lineOn: aTopic put: aSymbol [
    lines := lines reject: [:l | l first == aTopic].
    aSymbol == #free ifFalse: [lines add: {aTopic. aSymbol}]
  ]
  accepted [ ^accepted ]
  addAccepted [ accepted := accepted + 1 ]
  revealed [ ^revealed ]
  addRevealed [ revealed := revealed + 1 ]
]

"something the table answers: a budget amendment (the mayor), a joint project (every town)"
CityObject subclass: CityMotion [
  | id seat kind args week votes state |
  CityMotion class >> id: n seat: s kind: k args: a week: w [ ^self new setId: n seat: s kind: k args: a week: w ]
  setId: n seat: s kind: k args: a week: w [ id := n. seat := s. kind := k. args := a. week := w. votes := OrderedCollection new. state := #open ]
  dataLoaded [ self check: ((id isInteger and: [seat isInteger]) and: [(args isArray and: [week isInteger]) and: [votes isKindOf: OrderedCollection]]) ]
  id [ ^id ]
  seat [ ^seat ]
  "#spending, #rate or #project"
  kind [ ^kind ]
  args [ ^args ]
  week [ ^week ]
  "#open #accepted #refused #expired #done"
  state [ ^state ]
  state: aSymbol [ state := aSymbol ]
  isOpen [ ^state == #open ]
  voteOf: aSeat [ ^(votes detect: [:v | v first = aSeat] ifNone: [nil]) ifNotNil: [:v | v at: 2] ]
  vote: aSeat as: aSymbol [ votes := votes reject: [:v | v first = aSeat]. votes add: {aSeat. aSymbol} ]
]

"the towns' joint fund and projects (#intercommunal)"
CityObject subclass: CityJoint [
  | fund rates done |
  "{project. service it raises. topic it pleases}"
  CityJoint class >> projects [ ^#(#(#sharedPool #leisure #living) #(#buses #roads #transport) #(#healthCentre #health #living) #(#waste #cleanliness #living)) ]
  CityJoint class >> maxRate [ ^60 ]
  "euros per inhabitant of all the towns"
  CityJoint class >> projectCost [ ^30 ]
  setTowns: n [ fund := 0. rates := Array new: n withAll: 0. done := OrderedCollection new ]
  dataLoaded [ self check: ((fund isInteger and: [rates isArray]) and: [done isKindOf: OrderedCollection]) ]
  fund [ ^fund ]
  addFund: n [ fund := fund + n ]
  "a town's contribution, in euros per inhabitant and year"
  rateOf: i [ ^rates at: i ]
  rateOf: i put: n [ rates at: i put: n ]
  done [ ^done ]
]

CityObject subclass: CityTable [
  | mode secrets scenario seed options seats cities motions joint week state journal random talk timer nextId sims |
  CityTable class >> transientFields [ ^#(#sims) ]
  CityTable class >> modes [ ^#(#council #intercommunal) ]
  CityTable class >> maxPlayers [ ^8 ]
  "kinds of the table's own commands; the mayor's are those of Decision"
  CityTable class >> signatures [
    ^#(#(#start) #(#validate #int) #(#say #str) #(#propose #sym #sym #int) #(#answer #int #sym)
      #(#line #sym #sym) #(#investigate) #(#publish #int) #(#leaveMajority) #(#contribution #int) #(#project #sym))
  ]
  CityTable class >> mode: m secrets: s scenario: k seed: n players: p [ ^self mode: m secrets: s scenario: k seed: n players: p options: CityOptions default ]
  CityTable class >> mode: m secrets: s scenario: k seed: n players: p options: o [ ^self new setMode: m secrets: s scenario: k seed: n players: p options: o ]
  setMode: m secrets: s scenario: k seed: n players: p options: o [
    (self class modes includes: m) ifFalse: [^CityError signal: 'city: unknown mode'].
    (#(#friends #arbiter) includes: s) ifFalse: [^CityError signal: 'city: secrets are #friends or #arbiter'].
    (p isInteger and: [p between: 2 and: self class maxPlayers]) ifFalse: [^CityError signal: 'city: 2 to 8 players'].
    (n isInteger and: [n abs < 1000000000000]) ifFalse: [^CityError signal: 'city: bad seed'].
    mode := m. secrets := s. scenario := k. seed := n. options := o.
    week := 0. state := #waiting. nextId := 1. timer := 0.
    motions := OrderedCollection new. journal := OrderedCollection new. talk := OrderedCollection new. seats := OrderedCollection new.
    random := CityRandom seed: n stream: #table.
    m == #council ifTrue: [self setUpCouncil: p] ifFalse: [self setUpTowns: p]
  ]
  setUpCouncil: p [
    sims := {CitySim scenario: scenario seed: seed options: options}.
    cities := {sims first city}.
    1 to: p do: [:i | | s |
      s := CitySeat number: i role: (i = 1 ifTrue: [#mayor] ifFalse: [i = 2 ifTrue: [#partner] ifFalse: [#opposition]]) town: 1.
      i > 1 ifTrue: [s objective: (random pick: City topics)].
      seats add: s]
  ]
  "each town has its own seed; the country and the world are those of the first"
  setUpTowns: p [
    sims := (1 to: p) asArray collect: [:i |
      CitySim scenario: scenario seed: seed + ((i - 1) * 7919) options: (CityOptions fromData: options asData)].
    cities := sims collect: [:s | s city].
    cities doWithIndex: [:c :i |
      c name: (self class townNames at: i).
      i > 1 ifTrue: [c joinCountryOf: cities first].
      seats add: (CitySeat number: i role: #mayor town: i)].
    joint := CityJoint new setTowns: p
  ]
  CityTable class >> townNames [ ^#('Saint-Aubrac' 'Val-de-Serre' 'Mornac' 'Pierrefonde' 'Les Ardilles' 'Courtival' 'Bréhans' 'Montlaur') ]
  dataLoaded [
    self check: ((self class modes includes: mode) and: [#(#friends #arbiter) includes: secrets]).
    self check: (((seats isKindOf: OrderedCollection) and: [cities isArray]) and: [(cities size between: 1 and: 8) and: [cities allSatisfy: [:c | c isKindOf: City]]]).
    self check: ((seats size between: 2 and: 8) and: [seats allSatisfy: [:s | (s isKindOf: CitySeat) and: [s town between: 1 and: cities size]]]).
    self check: ((motions isKindOf: OrderedCollection) and: [motions allSatisfy: [:x | x isKindOf: CityMotion]]).
    self check: ((joint isNil or: [joint isKindOf: CityJoint]) and: [(journal isKindOf: OrderedCollection) and: [random isKindOf: CityRandom]]).
    self check: ((week isInteger and: [nextId isInteger]) and: [(talk isKindOf: OrderedCollection) and: [timer isInteger]])
  ]
  mode [ ^mode ]
  isCouncil [ ^mode == #council ]
  secrets [ ^secrets ]
  scenario [ ^scenario ]
  seed [ ^seed ]
  week [ ^week ]
  "#waiting (for players), #running or #over"
  state [ ^state ]
  seats [ ^seats ]
  seat: n [ ^(n isInteger and: [n between: 1 and: seats size]) ifTrue: [seats at: n] ifFalse: [nil] ]
  seatOf: aToken [ ^aToken isNil ifTrue: [nil] ifFalse: [seats detect: [:s | s token = aToken] ifNone: [nil]] ]
  cities [ ^cities ]
  cityOf: aSeat [ ^cities at: aSeat town ]
  sims [ ^sims ifNil: [sims := cities collect: [:c | CitySim on: c]] ]
  simOf: aSeat [ ^self sims at: aSeat town ]
  motions [ ^motions ]
  openMotions [ ^motions select: [:x | x isOpen] ]
  motion: anId [ ^motions detect: [:x | x id = anId] ifNone: [nil] ]
  joint [ ^joint ]
  journal [ ^journal ]
  "the last messages: {week. seat. text}"
  talk [ ^talk ]
  "seconds a week waits for the players at most; 0: no timer"
  timer [ ^timer ]
  timer: n [ (n isInteger and: [n between: 0 and: 86400]) ifFalse: [^CityError signal: 'city: bad timer']. timer := n ]
  "--- players"
  "the seat given to aToken (the one it has already, or the first free one); nil when the table is full"
  join: aToken name: aString [
    | s |
    s := self seatOf: aToken.
    s isNil ifFalse: [s present: true. ^s].
    s := seats detect: [:x | x isTaken not] ifNone: [^nil].
    s take: aToken name: (self class cleanName: aString).
    journal add: {week. s number. #join. {s name}}.
    (seats allSatisfy: [:x | x isTaken]) ifTrue: [self start].
    ^s
  ]
  CityTable class >> cleanName: aString [
    | s |
    s := aString isString ifTrue: [self cleanText: aString max: 40] ifFalse: [''].
    ^s isEmpty ifTrue: ['?'] ifFalse: [s]
  ]
  "text from a player as one line of at most n bytes"
  CityTable class >> cleanText: aString max: n [
    | s k |
    s := aString asString copyFrom: 1 to: (aString size min: n * 4).
    1 to: s size do: [:i | ((s at: i) value < 32 or: [(s at: i) value = 127]) ifTrue: [s at: i put: $ ]].
    s := s trimSeparators.
    s size <= n ifTrue: [^s].
    k := n.
    [k > 0 and: [(s at: k + 1) value between: 128 and: 191]] whileTrue: [k := k - 1].
    ^s copyFrom: 1 to: k
  ]
  "an absent player does not hold the week; his seat stays his"
  leave: aToken [ (self seatOf: aToken) ifNotNil: [:s | s present: false. s ahead: 0] ]
  "the seat of an absent player taken back under another token (friends reconnecting)"
  resume: aNumber as: aToken [
    | s |
    s := self seat: aNumber.
    (s isNil or: [s isTaken not or: [s isPresent or: [(self seatOf: aToken) notNil]]]) ifTrue: [^nil].
    s take: aToken name: s name.
    ^s
  ]
  start [ state == #waiting ifTrue: [state := #running] ]
  "--- commands"
  "#ok, or why not: #refused, #rejected, #noTime, #notFound"
  command: aKind args: anArray seat: aSeat [
    | r |
    (aSeat isNil or: [aKind isSymbol not or: [anArray isArray not]]) ifTrue: [^#refused].
    r := [self perform: aKind args: anArray seat: aSeat] on: CityError do: [:e | #refused].
    (r == #refused or: [aKind == #validate]) ifFalse: [journal add: {week. aSeat number. aKind. anArray copy}].
    ^r
  ]
  perform: aKind args: anArray seat: aSeat [
    | sig |
    sig := self class signatures detect: [:s | s first == aKind] ifNone: [nil].
    sig isNil ifTrue: [^self decision: aKind args: anArray seat: aSeat].
    Decision check: anArray against: sig.
    aKind == #start ifTrue: [^aSeat number = 1 & (state == #waiting) ifTrue: [self start. #ok] ifFalse: [#refused]].
    aKind == #say ifTrue: [^self say: anArray first by: aSeat].
    state == #running ifFalse: [^#refused].
    aKind == #validate ifTrue: [^self validate: anArray first by: aSeat].
    aKind == #answer ifTrue: [^self answer: anArray first with: (anArray at: 2) by: aSeat].
    self isCouncil ifFalse: [
      aKind == #contribution ifTrue: [^self contribution: anArray first by: aSeat].
      aKind == #project ifTrue: [^self project: anArray first by: aSeat].
      ^#refused].
    aSeat isMayor ifTrue: [^#refused].
    aKind == #propose ifTrue: [^self propose: anArray by: aSeat].
    aKind == #line ifTrue: [^self line: anArray first as: (anArray at: 2) by: aSeat].
    aKind == #investigate ifTrue: [^self investigateBy: aSeat].
    aKind == #publish ifTrue: [^self publish: anArray first by: aSeat].
    aKind == #leaveMajority ifTrue: [^self leaveMajority: aSeat].
    ^#refused
  ]
  "a decision of a mayor about his own town"
  decision: aKind args: anArray seat: aSeat [
    | d r |
    (state == #running and: [aSeat isMayor and: [(self cityOf: aSeat) isRunning]]) ifFalse: [^#refused].
    d := Decision kind: aKind args: anArray.
    r := (self simOf: aSeat) submit: d.
    (r == #ok and: [aKind == #lobby and: [self isCouncil not]]) ifTrue: [self shareLobbying: anArray first from: (self cityOf: aSeat)].
    ^r
  ]
  say: aString by: aSeat [
    | t |
    t := self class cleanText: aString max: 300.
    t isEmpty ifTrue: [^#refused].
    talk add: {week. aSeat number. t}.
    talk size > 50 ifTrue: [talk removeFirst].
    ^#ok
  ]
  validate: n by: aSeat [
    (n between: 0 and: 26) ifFalse: [^#refused].
    aSeat ahead: n.
    ^#ok
  ]
  "who must still validate: present players whose town is still in the game"
  waitingFor [ ^seats select: [:s | s isPresent and: [s ahead = 0 and: [(self cityOf: s) isRunning]]] ]
  isReady [ ^state == #running and: [(seats anySatisfy: [:s | s isPresent]) and: [self waitingFor isEmpty]] ]
  "the timer ran out on week w (ignored when that week is already played)"
  forceWeek: w [ (state == #running and: [w = week]) ifFalse: [^false]. self step. ^true ]
  "--- council: groups"
  "the councillors led by a seat: the partner has every other member of the majority, the opposition
   groups share the rest"
  membersOf: aSeat [
    | c pool k n |
    c := self cityOf: aSeat.
    pool := (c councillors select: [:p | p notNil and: [p role ~~ #mayor and: [p isMajority == (aSeat role == #partner)]]]) asArray.
    aSeat isMayor ifTrue: [^#()].
    aSeat role == #partner ifTrue: [^((1 to: pool size) select: [:i | i odd]) asArray collect: [:i | pool at: i]].
    k := (seats select: [:s | s role == #opposition]) asArray.
    n := k indexOf: aSeat.
    ^((1 to: pool size) select: [:i | (i - 1) \\ k size + 1 = n]) asArray collect: [:i | pool at: i]
  ]
  "the lines the town's council votes by: {person. topic. #yes or #no}"
  refreshLines [
    | out |
    self isCouncil ifFalse: [^self].
    out := OrderedCollection new.
    seats do: [:s | (s isMayor or: [s lines isEmpty]) ifFalse: [
      (self membersOf: s) do: [:p | s lines do: [:l | out add: {p id. l first. l at: 2}]]]].
    cities first voteLines: (out isEmpty ifTrue: [nil] ifFalse: [out asArray])
  ]
  line: aTopic as: aSymbol by: aSeat [
    ((City topics includes: aTopic) and: [#(#yes #no #free) includes: aSymbol]) ifFalse: [^#refused].
    aSeat lineOn: aTopic put: aSymbol.
    self refreshLines.
    ^#ok
  ]
  spend: n by: aSeat do: aBlock [
    aSeat actions < n ifTrue: [^#noTime].
    aSeat spend: n.
    ^aBlock value
  ]
  "an amendment: {#spending. line. euros} or {#rate. tax. basis points}"
  propose: anArray by: aSeat [
    | k |
    k := anArray first.
    (k == #spending or: [k == #rate]) ifFalse: [^#refused].
    ((k == #spending ifTrue: [#(#maintenance #general #subsidies)] ifFalse: [City taxes]) includes: (anArray at: 2)) ifFalse: [^#refused].
    ((anArray at: 3) between: 0 and: 5000000) ifFalse: [^#refused].
    (self openMotions select: [:x | x seat = aSeat number]) size >= 3 ifTrue: [^#refused].
    ^self spend: 1 by: aSeat do: [
      self addMotion: k args: {anArray at: 2. anArray at: 3} by: aSeat.
      seats first ahead: 0.
      #ok]
  ]
  addMotion: aKind args: anArray by: aSeat [
    motions add: (CityMotion id: nextId seat: aSeat number kind: aKind args: anArray week: week).
    nextId := nextId + 1.
    [motions size > 60] whileTrue: [motions removeFirst]
  ]
  answer: anId with: aSymbol by: aSeat [
    | x |
    x := self motion: anId.
    (x notNil and: [x isOpen and: [aSymbol == #yes or: [aSymbol == #no]]]) ifFalse: [^#refused].
    self isCouncil ifFalse: [x vote: aSeat number as: aSymbol. self countTowns: x. ^#ok].
    aSeat isMayor ifFalse: [^#refused].
    aSymbol == #no ifTrue: [
      x state: #refused.
      (self membersOf: (seats at: x seat)) do: [:p | p relation: p relation - 5].
      ^#ok].
    (self sims first submit: (x kind == #rate ifTrue: [#setRate] ifFalse: [#setSpending]) args: x args) == #ok ifFalse: [^#rejected].
    x state: #accepted.
    (seats at: x seat) addAccepted.
    (self membersOf: (seats at: x seat)) do: [:p | p relation: p relation + 8].
    ^#ok
  ]
  "a group digs: it may learn one hidden affair or drift, which nobody else is told"
  investigateBy: aSeat [
    ^self spend: 2 by: aSeat do: [ | c found |
      c := cities first.
      found := OrderedCollection new.
      c affairs do: [:a | a isHidden ifTrue: [found add: {#affair. a id}]].
      c facts do: [:f | f isHidden ifTrue: [found add: {#fact. f id}]].
      found := found reject: [:x | aSeat secrets includes: x].
      "the draws are the same whether there is something to find or not"
      ((random chance: 400) and: [found notEmpty])
        ifTrue: [aSeat secrets add: (found at: (random below: found size) + 1). #ok]
        ifFalse: [random nextWord. #notFound]]
  ]
  publish: i by: aSeat [
    | s c |
    (i between: 1 and: aSeat secrets size) ifFalse: [^#refused].
    ^self spend: 1 by: aSeat do: [
      s := aSeat secrets removeIndex: i.
      c := cities first.
      s first == #affair
        ifTrue: [(c affair: (s at: 2)) ifNil: [#notFound] ifNotNil: [:a | a isHidden ifTrue: [c discover: a. aSeat addRevealed. #ok] ifFalse: [#notFound]]]
        ifFalse: [(c facts detect: [:f | f id = (s at: 2)] ifNone: [nil])
          ifNil: [#notFound] ifNotNil: [:f | f isHidden ifTrue: [c breakOut: f how: #press. aSeat addRevealed. #ok] ifFalse: [#notFound]]]]
  ]
  "the partner crosses the floor with its members: an opposition group from then on"
  leaveMajority: aSeat [
    aSeat role == #partner ifFalse: [^#refused].
    (self membersOf: aSeat) do: [:p | p majority: false. p relation: p relation - 20].
    aSeat role: #opposition.
    self refreshLines.
    ^#ok
  ]
  "--- the towns together"
  contribution: n by: aSeat [
    (n between: 0 and: CityJoint maxRate) ifFalse: [^#refused].
    joint rateOf: aSeat town put: n.
    ^#ok
  ]
  project: aKey by: aSeat [
    (CityJoint projects anySatisfy: [:p | p first == aKey]) ifFalse: [^#refused].
    ((joint done includes: aKey) or: [motions anySatisfy: [:x | (x isOpen or: [x state == #accepted]) and: [x args first == aKey]]]) ifTrue: [^#refused].
    self addMotion: #project args: {aKey} by: aSeat.
    motions last vote: aSeat number as: #yes.
    seats do: [:s | s == aSeat ifFalse: [s ahead: 0]].
    self countTowns: motions last.
    ^#ok
  ]
  population [ ^cities inject: 0 into: [:s :c | s + c population] ]
  "adopted by half of the towns with more than half of the inhabitants"
  countTowns: aMotion [
    | yes no popYes popNo total |
    yes := 0. no := 0. popYes := 0. popNo := 0.
    total := self population.
    seats do: [:s | | v p |
      v := aMotion voteOf: s number.
      p := (self cityOf: s) population.
      v == #yes ifTrue: [yes := yes + 1. popYes := popYes + p].
      v == #no ifTrue: [no := no + 1. popNo := popNo + p]].
    (yes * 2 >= seats size and: [popYes * 2 > total]) ifTrue: [^aMotion state: #accepted].
    (no * 2 > seats size or: [popNo * 2 >= total]) ifTrue: [aMotion state: #refused]
  ]
  projectCost [ ^self population * CityJoint projectCost ]
  jointMonth [
    cities doWithIndex: [:c :i | c isRunning ifTrue: [| n |
      n := c population * (joint rateOf: i) // 12.
      n > 0 ifTrue: [c budget addCash: n negated. joint addFund: n]]].
    motions do: [:x | (x kind == #project and: [x state == #accepted and: [joint fund >= self projectCost]]) ifTrue: [| p |
      joint addFund: self projectCost negated.
      x state: #done.
      joint done add: x args first.
      p := CityJoint projects detect: [:q | q first == x args first].
      cities do: [:c |
        c service: (p at: 2) put: (c service: (p at: 2)) + 12.
        c opinion: (p at: 3) by: 6 for: #all]]]
  ]
  "what a town's mayor obtained in the capital counts for all: one law, one vote"
  shareLobbying: aKey from: aCity [
    | l |
    aCity nation isNil ifTrue: [^self].
    l := aCity nation law: aKey.
    l isNil ifTrue: [^self].
    cities do: [:c | c == aCity ifFalse: [
      (c nation law: aKey) ifNotNil: [:x | x addLobbying: l lobbying - x lobbying]]]
  ]
  "--- time"
  step [
    | open lead |
    state == #running ifFalse: [^self].
    open := cities collect: [:c | c openDossiers size].
    self refreshLines.
    self sims do: [:s | s step].
    week := week + 1.
    joint isNil ifFalse: [
      lead := cities detect: [:c | c isRunning] ifNone: [nil].
      lead isNil ifFalse: [cities do: [:c | (c ~~ lead and: [c isRunning]) ifTrue: [c shareStreamsOf: lead]]].
      (lead notNil and: [lead isMonthStart]) ifTrue: [self jointMonth]].
    motions do: [:x | (x isOpen and: [week - x week >= 8]) ifTrue: [x state: #expired]].
    seats do: [:s | s newWeek].
    "a new dossier stops the weeks its mayor had validated in advance"
    seats do: [:s | (s isMayor and: [(self cityOf: s) openDossiers size > (open at: s town)]) ifTrue: [s ahead: 0]].
    (cities anySatisfy: [:c | c isRunning]) ifFalse: [state := #over]
  ]
  "plays the week when everyone has validated it; true when it was played"
  stepIfReady [ self isReady ifFalse: [^false]. self step. ^true ]
  "--- the end"
  "a mayor: the mean of the five notes of his legacy, and 20 points for being re-elected; a group: the
   town's opinion on its objective, its councillors, what it obtained and what it brought out"
  scoreOf: aSeat [
    | c l n |
    c := self cityOf: aSeat.
    aSeat isMayor ifTrue: [
      c elections isEmpty ifTrue: [^0].
      l := c elections last legacy.
      n := (l finance + l quality + l cohesion + l integrity + l equipment) // 5.
      ^c outcome == #completed ifTrue: [n + 20] ifFalse: [n]].
    ^(c opinionOn: aSeat objective) // 2 + (self membersOf: aSeat) size + (aSeat accepted * 5) + (aSeat revealed * 10)
  ]
  "--- identity"
  "the game without who sits where and what is validated: what two participants must agree on"
  gameData [ ^{week. state. cities. motions. joint. random} ]
  "cheap mark of a week, for the weekly comparison (a replica has no native SHA-256)"
  mark [ ^CityData markOf: self gameData ]
  fingerprint [ ^Sha256 hexDigestOf: (Wire encode: (CityData encode: self gameData)) ]
  "the same table played again from its settings and journal, up to its week"
  CityTable class >> replay: aTable [
    | t |
    t := self mode: aTable mode secrets: aTable secrets scenario: aTable scenario seed: aTable seed players: aTable seats size
      options: (CityOptions fromData: aTable options asData).
    aTable journal do: [:e |
      [t week < e first and: [t state == #running]] whileTrue: [t step].
      (e at: 3) == #join
        ifTrue: [(t seat: (e at: 2)) take: (e at: 2) name: (e at: 4) first. (t seats allSatisfy: [:x | x isTaken]) ifTrue: [t start]]
        ifFalse: [t command: (e at: 3) args: (e at: 4) seat: (t seat: (e at: 2))]].
    [t week < aTable week and: [t state == #running]] whileTrue: [t step].
    ^t
  ]
  options [ ^options ]
]

City extend [
  "how the groups of a shared council vote (nil: everyone votes his mind)"
  voteLines: anArray [ voteLines := anArray ]
  voteLines [ ^voteLines ]
  lineOf: aPerson on: aTopic [
    voteLines isNil ifTrue: [^nil].
    ^(voteLines detect: [:l | l first = aPerson id and: [(l at: 2) == aTopic]] ifNone: [nil]) ifNotNil: [:l | l at: 3]
  ]
  "the same country and world as aCity: same state, same draws from now on"
  joinCountryOf: aCity [
    nation := CityNation fromData: aCity nation asData.
    world := CityWorld fromData: aCity world asData.
    country := CountryModel fromData: aCity country asData.
    self setPolicyRate: nation policyRate.
    self shareStreamsOf: aCity
  ]
  "local events may have drawn from these streams: they are aligned every week"
  shareStreamsOf: aCity [
    #(#nation #world #regime) do: [:k | randoms at: k put: (CityRandom fromStreamOf: (aCity random: k))]
  ]
]

CityRandom extend [
  CityRandom class >> fromStreamOf: aRandom [ ^self new setWords: ((aRandom dataDepth: 0) copyFrom: 2 to: 5) ]
]

"requires: Array City CityData CityError CityNation CityObject CityOptions CityRandom CitySim CityWorld
  CountryModel Decision OrderedCollection Sha256 Wire"
