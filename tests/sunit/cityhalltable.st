"City Hall (epic #734), step 14 (99-cityhalltowntable.st, 99-cityhallzonline.st): a game for several
 players. The table (council and intercommunal modes), what each seat sees, the arbiter through a
 simulated network, and the secrets: two games that differ only by what one seat knows send the
 others exactly the same bytes."
TestCase subclass: CityTableTest [
  | table |
  council [ ^self council: #friends ]
  council: s [
    table := CityTable mode: #council secrets: s scenario: #dyingVillage seed: 7 players: 3.
    table join: 1 name: 'Ana'; join: 2 name: 'Bob'; join: 3 name: 'Chloé'.
    ^table
  ]
  towns [
    table := CityTable mode: #intercommunal secrets: #friends scenario: #dyingVillage seed: 7 players: 3.
    table join: 1 name: 'Ana'; join: 2 name: 'Bob'; join: 3 name: 'Chloé'.
    ^table
  ]
  play: n [ n timesRepeat: [table seats do: [:s | table command: #validate args: #(1) seat: s]. table stepIfReady] ]
  hide: t [
    t cities first createAffair: #bribe gravity: 40 target: #mayor.
    ^t cities first affairs last
  ]
  "--- the clock"
  testTheGameStartsWhenTheTableIsFull [
    <timeout: 120000>
    | t |
    t := CityTable mode: #council secrets: #friends scenario: #dyingVillage seed: 7 players: 3.
    (self expect: t state) to equal: #waiting.
    t join: 1 name: 'Ana'; join: 2 name: 'Bob'.
    (self expect: (t command: #validate args: #(1) seat: (t seat: 1))) to equal: #refused.
    t join: 3 name: 'Chloé'.
    (self expect: t state) to equal: #running.
    (self expect: (t join: 4 name: 'Dan')) to equal: nil.
    (self expect: (t join: 2 name: 'Bob') number) to equal: 2
  ]
  testAWeekNeedsEveryPresentPlayer [
    <timeout: 120000>
    self council.
    table command: #validate args: #(1) seat: (table seat: 1).
    table command: #validate args: #(1) seat: (table seat: 2).
    (self expect: table stepIfReady) to beFalse.
    table leave: 3.
    (self expect: table stepIfReady) to beTrue.
    (self expect: table week) to equal: 1.
    (self expect: table stepIfReady) to beFalse.
    (self expect: (table forceWeek: 0)) to beFalse.
    (self expect: (table forceWeek: 1)) to beTrue.
    (self expect: table week) to equal: 2
  ]
  testAnAbsentSeatIsTakenBack [
    <timeout: 120000>
    self council.
    (self expect: (table resume: 3 as: 9)) to equal: nil.
    table leave: 3.
    (self expect: (table resume: 3 as: 2)) to equal: nil.
    (self expect: (table resume: 3 as: 9) number) to equal: 3.
    (self expect: (table seatOf: 3)) to equal: nil
  ]
  testMalformedCommandsAreRefused [
    <timeout: 120000>
    | before |
    self council.
    before := table fingerprint.
    #(#(#nothing #()) #(#borrow #(1)) #(#borrow #('x' 2)) #(#validate #(-1)) #(#validate #(99)) #(#contribution #(10)) #(#project #(#buses))
      #(#answer #(1 #yes)) #(#publish #(1)) #(#propose #(#spending #cash 3)) #(#propose #(#other #general 3)) #(#line #(#taxes #maybe)) #(#line #(#nothing #yes)))
      do: [:c | table seats do: [:s | (self expect: (table command: c first args: (c at: 2) seat: s)) to equal: #refused]].
    (self expect: (table command: 'borrow' args: #() seat: (table seat: 1))) to equal: #refused.
    (self expect: table fingerprint) to equal: before
  ]
  "--- the council"
  testOnlyTheMayorDecides [
    <timeout: 120000>
    self council.
    (self expect: (table command: #setSpending args: #(#maintenance 50000) seat: (table seat: 2))) to equal: #refused.
    (self expect: (table command: #setSpending args: #(#maintenance 50000) seat: (table seat: 1))) to equal: #ok.
    (self expect: (table cities first budget spendingOf: #maintenance)) to equal: 50000
  ]
  testAnAmendmentIsAnsweredByTheMayor [
    <timeout: 120000>
    self council.
    (self expect: (table command: #propose args: #(#spending #maintenance 61000) seat: (table seat: 3))) to equal: #ok.
    (self expect: (table command: #answer args: #(1 #yes) seat: (table seat: 2))) to equal: #refused.
    (self expect: (table command: #answer args: #(1 #yes) seat: (table seat: 1))) to equal: #ok.
    (self expect: (table cities first budget spendingOf: #maintenance)) to equal: 61000.
    (self expect: (table seat: 3) accepted) to equal: 1.
    (self expect: (table command: #answer args: #(1 #no) seat: (table seat: 1))) to equal: #refused
  ]
  testAGroupHasThreeActionsAWeek [
    <timeout: 120000>
    self council.
    3 timesRepeat: [table command: #propose args: #(#spending #maintenance 61000) seat: (table seat: 3)].
    (self expect: (table seat: 3) actions) to equal: 0.
    (self expect: (table command: #investigate args: #() seat: (table seat: 3))) to equal: #noTime.
    self play: 1.
    (self expect: (table seat: 3) actions) to equal: 3
  ]
  "the groups share the councillors, and a line decides their votes"
  testALineDecidesTheVotes [
    <timeout: 120000>
    | c all before |
    self council.
    c := table cities first.
    all := (table membersOf: (table seat: 2)) , (table membersOf: (table seat: 3)).
    (self expect: (all collect: [:p | p id]) asSet size) to equal: all size.
    before := c forecast: #taxes stake: 0.
    table command: #line args: #(#taxes #no) seat: (table seat: 2).
    table command: #line args: #(#taxes #no) seat: (table seat: 3).
    "the mayor's forecast does not know it"
    (self expect: (c forecast: #taxes stake: 0)) to equal: before.
    c vote: #taxes stake: 0 about: 'x'.
    (self expect: (c chronicle last args at: 6) >= all size) to beTrue.
    table command: #line args: #(#taxes #yes) seat: (table seat: 2).
    table command: #line args: #(#taxes #yes) seat: (table seat: 3).
    c vote: #taxes stake: 0 about: 'x'.
    (self expect: (c chronicle last args at: 4) > all size) to beTrue
  ]
  testThePartnerMayLeaveTheMajority [
    <timeout: 120000>
    | n |
    self council.
    n := (table cities first councillors select: [:p | p isMajority]) size.
    (self expect: (table command: #leaveMajority args: #() seat: (table seat: 3))) to equal: #refused.
    (self expect: (table command: #leaveMajority args: #() seat: (table seat: 2))) to equal: #ok.
    (self expect: (table cities first councillors select: [:p | p isMajority]) size < n) to beTrue.
    (self expect: (table seat: 2) role) to equal: #opposition
  ]
  testAGroupFindsAndPublishesAHiddenFact [
    <timeout: 120000>
    | a s n |
    self council.
    a := self hide: table.
    s := table seat: 3.
    n := 0.
    [s secrets isEmpty and: [n < 40]] whileTrue: [
      table command: #investigate args: #() seat: s.
      self play: 1.
      n := n + 1].
    (self expect: s secrets first) to equal: {#affair. a id}.
    (self expect: (table seat: 2) secrets isEmpty) to beTrue.
    (self expect: a isHidden) to beTrue.
    (self expect: (table command: #publish args: #(1) seat: s)) to equal: #ok.
    (self expect: a stage) to equal: #article.
    (self expect: s revealed) to equal: 1
  ]
  "--- the towns"
  testTheTownsShareTheirCountryAndWorld [
    <timeout: 120000>
    | a b |
    self towns.
    (self expect: (table cities collect: [:c | c name]) asSet size) to equal: 3.
    1 to: 104 do: [:i |
      i = 5 ifTrue: [table command: #setSpending args: #(#maintenance 90000) seat: (table seat: 2)].
      i \\ 9 = 0 ifTrue: [table cities first nation laws do: [:l | l canBeLobbied ifTrue: [table command: #lobby args: {l key} seat: (table seat: 3)]]].
      self play: 1].
    (self expect: table week) to equal: 104.
    a := table cities first. b := table cities last.
    table cities do: [:c |
      (self expect: c nation government) to equal: a nation government.
      (self expect: c nation policyRate) to equal: a nation policyRate.
      (self expect: c nation inflation) to equal: a nation inflation.
      (self expect: (c nation laws collect: [:l | {l key. l stage. l lobbying}]) asArray) to equal: (a nation laws collect: [:l | {l key. l stage. l lobbying}]) asArray.
      (self expect: (c world commodities collect: [:x | x price]) asArray) to equal: (a world commodities collect: [:x | x price]) asArray].
    (self expect: a population = b population) to beFalse
  ]
  testAJointProjectIsVotedPaidAndBuilt [
    <timeout: 120000>
    | c before cost |
    self towns.
    table seats do: [:s | (self expect: (table command: #contribution args: #(60) seat: s)) to equal: #ok].
    (self expect: (table command: #contribution args: #(61) seat: (table seat: 1))) to equal: #refused.
    table command: #project args: #(#buses) seat: (table seat: 1).
    (self expect: table motions last isOpen) to beTrue.
    (self expect: (table command: #project args: #(#buses) seat: (table seat: 2))) to equal: #refused.
    table command: #answer args: #(1 #yes) seat: (table seat: 2).
    (self expect: table motions last state) to equal: #accepted.
    c := table cities last.
    before := c service: #roads.
    self play: 30.
    (self expect: table motions last state) to equal: #done.
    (self expect: table joint done asArray) to equal: #(#buses).
    (self expect: (c service: #roads) > before) to beTrue.
    cost := table projectCost.
    (self expect: table joint fund < cost) to beTrue
  ]
  testAMajorityOfTownsRefuses [
    <timeout: 120000>
    self towns.
    table command: #project args: #(#waste) seat: (table seat: 1).
    table command: #answer args: #(1 #no) seat: (table seat: 2).
    table command: #answer args: #(1 #no) seat: (table seat: 3).
    (self expect: table motions last state) to equal: #refused
  ]
  "--- determinism"
  testAReplayGivesTheSameGame [
    <timeout: 120000>
    | t |
    self council.
    table command: #line args: #(#taxes #no) seat: (table seat: 3).
    self play: 3.
    table command: #propose args: #(#spending #general 70000) seat: (table seat: 2).
    table command: #answer args: #(1 #yes) seat: (table seat: 1).
    table command: #submitBudget args: #() seat: (table seat: 1).
    table command: #say args: #('Bonjour à tous') seat: (table seat: 3).
    self play: 20.
    t := CityTable replay: table.
    (self expect: t week) to equal: 23.
    (self expect: t mark) to equal: table mark.
    (self expect: t fingerprint) to equal: table fingerprint
  ]
  "the whole term, as three replicas would play it: the same commands, a table each"
  testAWholeTermOnThreeTablesNeverDiverges [
    <timeout: 600000>
    | tables all n bad |
    tables := (1 to: 3) asArray collect: [:k | CityTable mode: #council secrets: #friends scenario: #dyingVillage seed: 8 players: 3].
    all := [:kind :args :seat | tables do: [:t | t command: kind args: args seat: (t seat: seat)]].
    tables do: [:t | #('Ana' 'Bob' 'Chloé') do: [:x | t join: x name: x]].
    all value: #line value: #(#taxes #no) value: 3.
    all value: #propose value: #(#spending #maintenance 62000) value: 2.
    all value: #answer value: #(1 #yes) value: 1.
    all value: #submitBudget value: #() value: 1.
    n := 0. bad := 0.
    [n < 200 and: [tables first state == #running]] whileTrue: [
      1 to: 3 do: [:i | all value: #validate value: #(13) value: i].
      tables do: [:t | [t stepIfReady] whileTrue].
      (tables collect: [:t | t mark]) asSet size = 1 ifFalse: [bad := bad + 1].
      n := n + 1].
    (self expect: bad) to equal: 0.
    (self expect: tables first week) to equal: 312.
    (self expect: (tables collect: [:t | (t cityOf: (t seat: 1)) fingerprint]) asSet size) to equal: 1
  ]
  testTheStateIsPlainData [
    <timeout: 120000>
    | t |
    self towns.
    self play: 5.
    t := CityTable fromData: table asData.
    (self expect: t fingerprint) to equal: table fingerprint.
    t step. table step.
    (self expect: t fingerprint) to equal: table fingerprint
  ]
  "--- views"
  view: k of: n [ ^(CityTablePages of: table seat: (table seat: n)) view: k ]
  testEverySeatReadsItsPages [
    <timeout: 120000>
    self council.
    self play: 4.
    table seats do: [:s |
      (CityTablePages of: table seat: s) screens do: [:k | | v |
        v := CityTableView read: (self view: k of: s number) asData.
        (self expect: v screen) to equal: k.
        (self expect: v lines isEmpty) to beFalse]].
    "a group gets neither the mayor's desk nor the truth"
    #(#desk #book #politics #dashboard #replay) do: [:k | (self expect: (self view: k of: 3) screen) to equal: #table].
    (self expect: (self view: #replay of: 1) screen) to equal: #table.
    (self expect: ((self view: #budget of: 3) lines allSatisfy: [:l | l action isNil])) to beTrue
  ]
  "two games that differ only by what seat 3 knows, does in secret and aims at: the same bytes for
   the others, on every page"
  testASeatsSecretsNeverReachTheOthers [
    <timeout: 120000>
    | a b sent |
    sent := [:investigates | | out srv |
      out := OrderedCollection new.
      table := CityTable mode: #council secrets: #arbiter scenario: #dyingVillage seed: 7 players: 3.
      srv := CityTableServer table: table emit: [:token :event | token = 'k3' ifFalse: [out add: event]].
      srv join: 'k1' name: 'Ana' at: 0; join: 'k2' name: 'Bob' at: 0; join: 'k3' name: 'Chloé' at: 0.
      self hide: table.
      investigates ifTrue: [
        (table seat: 3) objective: #jobs.
        (table seat: 3) secrets add: {#affair. table cities first affairs last id}.
        srv command: #line args: #(#culture #no) from: 'k3' at: 0].
      srv look: #replay from: 'k2'.
      srv look: #group from: 'k2'.
      #(#table #desk #council #politics #nation #budget) do: [:k | srv look: k from: 'k1'].
      1 to: 3 do: [:i | #('k1' 'k2' 'k3') do: [:k | srv command: #validate args: #(1) from: k at: 0]].
      out asArray].
    a := sent value: false. b := sent value: true.
    (self expect: a size > 10) to beTrue.
    (self expect: (Wire encode: b)) to equal: (Wire encode: a)
  ]
  testAMalformedViewIsRefused [
    <timeout: 120000>
    | good |
    self council.
    good := (self view: #table of: 1) asData.
    (self expect: (CityTableView read: good) seat) to equal: 1.
    {nil. 3. #(). #(#cityView). (good , #(1)). (good copy at: 2 put: 9; yourself). (good copy at: 3 put: -1; yourself). (good copy at: 4 put: #other; yourself).
      (good copy at: 5 put: 99; yourself). (good copy at: 7 put: 'x'; yourself). (good copy at: 8 put: {{'a'. {3}}}; yourself).
      (good copy at: 8 put: {{(String with: (Character value: 27)) , '[2J'. nil}}; yourself). (good copy at: 8 put: {{'a'. {#x. 'text'}}}; yourself).
      (good copy at: 9 put: #(#(1 #king nil true true)); yourself)} do: [:d |
        (self expect: [CityTableView read: d]) to raise: CityError]
  ]
  "--- an arbiter and its players, through a simulated network"
  waitFor: aBlock [ | n | n := 0. [aBlock value or: [n >= 300]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. ^aBlock value ]
  testThreePlayersWithAnArbiter [
    <timeout: 60000>
    | host alice bob net p1 p2 arb me a b key |
    table := CityTable mode: #council secrets: #arbiter scenario: #dyingVillage seed: 7 players: 3.
    arb := CityArbiter table: table.
    host := Node named: 'host'. alice := Node named: 'alice'. bob := Node named: 'bob'.
    arb offerOn: host.
    net := SimNetwork new.
    p1 := net connect: alice to: host. p2 := net connect: bob to: host.
    me := CityArbiterLink new onArbiter: arb name: 'Maire'; yourself.
    (self expect: (self waitFor: [me number = 1])) to beTrue.
    a := CityArbiterLink new on: p1 name: 'Alice' key: nil; yourself.
    (self expect: (self waitFor: [a number = 2])) to beTrue.
    b := CityArbiterLink new on: p2 name: 'Bob' key: nil; yourself.
    (self expect: (self waitFor: [b number = 3 and: [table state == #running]])) to beTrue.
    "a player holds a facet: nothing but its three messages, no reflection"
    #(#server #table) do: [:sel |
      (self expect: ([(a port perform: sel) wait. #got] on: Error do: [:e | #refused])) to equal: #refused].
    (self expect: ([(a port instVarAt: 1) wait. #got] on: Error do: [:e | #refused])) to equal: #refused.
    (self expect: ([(p1 root table) wait. #got] on: Error do: [:e | #refused])) to equal: #refused.
    {me. a. b} do: [:l | l command: #validate args: #(1)].
    (self expect: (self waitFor: [table week = 1 and: [a weeks size = 1]])) to beTrue.
    "no mark of the whole state is sent"
    (self expect: a weeks last) to equal: #(1 nil).
    a look: #desk.
    b look: #group.
    (self expect: (self waitFor: [b view notNil and: [b view screen == #group]])) to beTrue.
    (self expect: a view screen) to equal: #table.
    "a lost connection: the seat waits, and its key gives it back"
    key := b key.
    p2 close.
    b := CityArbiterLink new.
    b on: (net connect: (Node named: 'bob2') to: host) name: 'Bob' key: key.
    (self expect: (self waitFor: [b number notNil])) to beTrue.
    (self expect: b number) to equal: 3.
    (self expect: (table seats collect: [:s | s name]) asArray) to equal: #('Maire' 'Alice' 'Bob').
    a close. b close
  ]
  "--- the window"
  testTheCommandLine [
    <timeout: 120000>
    (self expect: (CityTableTool parse: 'propose spending maintenance 60000')) to equal: #(#propose #(#spending #maintenance 60000)).
    (self expect: (CityTableTool parse: 'validate  -3')) to equal: #(#validate #(-3)).
    (self expect: (CityTableTool parse: '')) to equal: nil
  ]
]
