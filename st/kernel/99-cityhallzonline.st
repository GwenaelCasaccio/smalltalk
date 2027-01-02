"City Hall (epic #734), step 14: how a shared game travels, and its window.
 - CityTableView: what one seat sees, as bounded plain data (texts and the actions of their lines).
   read: checks data that came from another participant and raises only CityError.
 - CityTablePages: the screens of a seat. The mayor has his own; a group has the public ones and its
   own page. Nothing in a view tells what another seat knows: a view is made of texts chosen here,
   never of the model.
 - CityTableServer: a table and its rules of access: commands in, events out (#seat, #result, #view,
   #week, #error), each for one token or for all (nil).
 - Friends: CitySharedTable, the model of a replicated session (Croquet): every participant's replica
   plays the whole table. Arbiter: CityArbiter on a Node holds the table; a player gets a facet of his
   seat (CitySeatPort) through CapTP, which takes commands and answers with his views only.
 - CityTableLink (CityFriendsLink, CityArbiterLink): a player's end, the same for both modes.
 - CityTableTool: the window."

Object subclass: CityTableView [
  | week state seat screen screens lines players |
  CityTableView class >> version [ ^1 ]
  CityTableView class >> maxLines [ ^400 ]
  CityTableView class >> maxText [ ^600 ]
  CityTableView class >> week: w state: s seat: n screen: k screens: ks lines: ls players: ps [
    ^self new setWeek: w state: s seat: n screen: k screens: ks lines: ls players: ps
  ]
  setWeek: w state: s seat: n screen: k screens: ks lines: ls players: ps [
    week := w. state := s. seat := n. screen := k. screens := ks. lines := ls. players := ps
  ]
  week [ ^week ]
  state [ ^state ]
  seat [ ^seat ]
  screen [ ^screen ]
  screens [ ^screens ]
  "CityLines"
  lines [ ^lines ]
  "{number. role. name or nil. present. has validated}"
  players [ ^players ]
  text [ ^lines inject: '' into: [:s :l | s , l text , (String with: Character lf)] ]
  asData [
    ^{#cityView. self class version. week. state. seat. screen. screens.
      (lines size > self class maxLines ifTrue: [lines copyFrom: 1 to: self class maxLines] ifFalse: [lines]) collect: [:l | {CityTable cleanText: l text max: self class maxText. l action}].
      players}
  ]
  CityTableView class >> fail [ ^CityError signal: 'city: bad view' ]
  CityTableView class >> check: aBoolean [ aBoolean == true ifFalse: [^self fail] ]
  CityTableView class >> read: d [
    ^[self readChecked: d] on: Error do: [:e | (e isKindOf: CityError) ifTrue: [e pass] ifFalse: [self fail]]
  ]
  CityTableView class >> isSmallSymbol: x [ ^x isSymbol and: [x size <= 60] ]
  CityTableView class >> readChecked: d [
    self check: (d isArray and: [d size = 9 and: [d first == #cityView and: [(d at: 2) = self version]]]).
    self check: (((d at: 3) isInteger and: [(d at: 3) between: 0 and: 100000]) and: [#(#waiting #running #over) includes: (d at: 4)]).
    self check: ((d at: 5) isInteger and: [(d at: 5) between: 1 and: CityTable maxPlayers]).
    self check: ((self isSmallSymbol: (d at: 6)) and: [(d at: 7) isArray and: [(d at: 7) size <= 20 and: [(d at: 7) allSatisfy: [:k | self isSmallSymbol: k]]]]).
    self check: ((d at: 8) isArray and: [(d at: 8) size <= self maxLines and: [(d at: 8) allSatisfy: [:l | self isLine: l]]]).
    self check: ((d at: 9) isArray and: [(d at: 9) size <= CityTable maxPlayers and: [(d at: 9) allSatisfy: [:p | self isPlayer: p]]]).
    ^self week: (d at: 3) state: (d at: 4) seat: (d at: 5) screen: (d at: 6) screens: (d at: 7)
      lines: ((d at: 8) collect: [:l | CityLine text: l first action: (l at: 2)]) players: (d at: 9)
  ]
  CityTableView class >> isText: x max: n [ ^x isString and: [x isSymbol not and: [x size <= n and: [x allSatisfy: [:c | c value >= 32 and: [c value ~= 127]]]]] ]
  CityTableView class >> isLine: l [
    ^l isArray and: [l size = 2 and: [(self isText: l first max: self maxText) and: [(l at: 2) isNil or: [self isAction: (l at: 2)]]]]
  ]
  CityTableView class >> isAction: a [
    ^a isArray and: [(a size between: 1 and: 12) and: [(self isSmallSymbol: a first)
      and: [a allSatisfy: [:x | (self isSmallSymbol: x) or: [x isInteger and: [x abs < 1000000000000]]]]]]
  ]
  CityTableView class >> isPlayer: p [
    ^p isArray and: [p size = 5 and: [((p at: 1) isInteger and: [(p at: 1) between: 1 and: CityTable maxPlayers])
      and: [(#(#mayor #partner #opposition) includes: (p at: 2)) and: [((p at: 3) isNil or: [self isText: (p at: 3) max: 40])
        and: [((p at: 4) isKindOf: Boolean) and: [(p at: 5) isKindOf: Boolean]]]]]]
  ]
]

"the pages of a seat"
Object subclass: CityTablePages [
  | table seat lines |
  CityTablePages class >> of: aTable seat: aSeat [ ^self new setTable: aTable seat: aSeat ]
  setTable: aTable seat: aSeat [ table := aTable. seat := aSeat ]
  city [ ^table cityOf: seat ]
  "the map is left out: its drawings cost too much for every participant"
  screens [
    | own |
    own := seat isMayor
      ifTrue: [#(#table #desk #book #budget #council #dashboard #org #town #economy #nation #politics)]
      ifFalse: [self city darkTimes ifTrue: [#(#table #group #budget #town)] ifFalse: [#(#table #group #budget #town #nation)]].
    "what really happened is shown once the whole table is over"
    ^table state == #over ifTrue: [own , #(#replay)] ifFalse: [own]
  ]
  view: aScreen [
    | k |
    k := (self screens includes: aScreen) ifTrue: [aScreen] ifFalse: [#table].
    lines := OrderedCollection new.
    k == #table ifTrue: [self tablePage] ifFalse: [
      k == #group ifTrue: [self groupPage] ifFalse: [(CityScreens lines: k of: self city) do: [:l | lines add: (self shared: l)]]].
    ^CityTableView week: table week state: table state seat: seat number screen: k screens: self screens lines: lines asArray players: self players
  ]
  "a line of a single-player screen: only a mayor acts on his town; a dossier's line carries its choices"
  shared: aLine [
    | a d |
    a := aLine action.
    (a isNil or: [seat isMayor not]) ifTrue: [^CityLine text: aLine text].
    a first == #dossier ifTrue: [
      d := self city dossier: (a at: 2).
      d isNil ifFalse: [^CityLine text: aLine text action: a , d options asArray]].
    ^aLine
  ]
  players [
    ^(table seats collect: [:s | {s number. s role. s name. s isPresent. s ahead > 0}]) asArray
  ]
  t: aKey [ ^CityText at: aKey ]
  t: aKey with: assocs [ ^CityText at: aKey with: assocs ]
  add: aString [ lines add: (CityLine text: aString) ]
  add: aString action: anArray [ lines add: (CityLine text: aString action: anArray) ]
  nameOf: aSeat [
    | n |
    n := aSeat isTaken ifTrue: [aSeat name] ifFalse: [self t: #'city.ui.freeSeat'].
    ^table isCouncil ifTrue: [n] ifFalse: [n , ' — ' , (table cityOf: aSeat) name]
  ]
  tablePage [
    | c |
    c := self city.
    self add: (self t: #'city.ui.tableHead' with: {#mode -> (self t: ('city.table.' , table mode) asSymbol).
      #secrets -> (self t: ('city.table.' , table secrets) asSymbol). #week -> c weekOfYear. #year -> c year}).
    self add: (self t: ('city.table.' , table state) asSymbol)
      action: (table state == #waiting & (seat number = 1) ifTrue: [#(#start)] ifFalse: [nil]).
    self add: ''.
    table seats do: [:s | | line |
      line := '  ' , s number printString , '. ' , (CityFormat pad: (self t: ('city.seat.' , s role) asSymbol) to: 20) , (self nameOf: s).
      s == seat ifTrue: [line := line , ' ' , (self t: #'city.ui.you')].
      s isTaken ifTrue: [line := line , ' · ' , (self t: (s isPresent not ifTrue: [#'city.ui.absent']
        ifFalse: [s ahead > 0 ifTrue: [#'city.ui.ready'] ifFalse: [#'city.ui.thinking']]))].
      table state == #over ifTrue: [line := line , ' · ' , (self t: #'city.ui.score' with: {#score -> (table scoreOf: s)})].
      self add: line].
    self add: ''.
    table joint isNil ifFalse: [self jointLines].
    self add: (self t: #'city.ui.motions').
    table motions reverse do: [:m | self motionLine: m].
    table motions isEmpty ifTrue: [self add: '  —'].
    self add: ''.
    self add: (self t: #'city.ui.talk') action: #(#say).
    table talk reverse do: [:m | self add: '  ' , (table seat: (m at: 2)) name , ' : ' , (m at: 3)]
  ]
  motionLine: m [
    | text may |
    text := m kind == #project
      ifTrue: [self t: #'city.ui.motionProject' with: {#project -> (self t: ('city.joint.' , m args first) asSymbol)}]
      ifFalse: [self t: #'city.ui.motionBudget' with: {#line -> (self t: ('city.line.' , m args first) asSymbol).
        #value -> (m kind == #rate ifTrue: [CityFormat percent: (m args at: 2)] ifFalse: [CityFormat money: (m args at: 2)])}].
    may := m isOpen and: [seat isMayor and: [table isCouncil or: [(m voteOf: seat number) isNil]]].
    self add: '  ' , (table seat: m seat) name , ' : ' , text , ' · ' , (self t: ('city.motion.' , m state) asSymbol)
      action: (may ifTrue: [{#answer. m id}] ifFalse: [nil])
  ]
  jointLines [
    self add: (self t: #'city.ui.joint' with: {#fund -> (CityFormat money: table joint fund). #cost -> (CityFormat money: table projectCost)}) action: #(#project).
    table seats do: [:s | self add: '  ' , (self t: #'city.ui.contribution' with: {#town -> (table cityOf: s) name.
      #euros -> (table joint rateOf: s town)}) action: (s == seat ifTrue: [#(#contribution)] ifFalse: [nil])].
    table joint done do: [:k | self add: '  ✓ ' , (self t: ('city.joint.' , k) asSymbol)].
    self add: ''
  ]
  "what only this group knows: its members, its lines, its objective, what it found"
  groupPage [
    | ms |
    ms := table membersOf: seat.
    self add: (self t: #'city.ui.groupHead' with: {#role -> (self t: ('city.seat.' , seat role) asSymbol). #count -> ms size. #actions -> seat actions}).
    self add: (self t: #'city.ui.objective' with: {#topic -> (self t: ('city.topic.' , seat objective) asSymbol)}).
    self add: ''.
    ms do: [:p | self add: '  ' , (CityFormat pad: p name to: 24) , (self t: ('city.topic.' , p topic) asSymbol)].
    self add: ''.
    self add: (self t: #'city.ui.lines').
    City topics do: [:k |
      self add: '  ' , (CityFormat pad: (self t: ('city.topic.' , k) asSymbol) to: 24) , (self t: ('city.vote.' , ((seat lineOn: k) ifNil: [#free])) asSymbol)
        action: {#line. k}].
    self add: ''.
    self add: (self t: #'city.ui.found') action: #(#investigate).
    seat secrets doWithIndex: [:s :i | self add: '  ' , (self secretText: s) action: {#publish. i}].
    seat secrets isEmpty ifTrue: [self add: '  —'].
    self add: ''.
    self add: (self t: #'city.ui.proposeHelp') action: #(#propose)
  ]
  secretText: s [
    | c a f |
    c := self city.
    s first == #affair ifTrue: [
      a := c affair: (s at: 2).
      a isNil ifTrue: [^'?'].
      ^self t: #'city.ui.secretAffair' with: {#kind -> (self t: ('city.affair.' , a kind) asSymbol). #who -> (c targetName: a)}].
    f := c facts detect: [:x | x id = (s at: 2)] ifNone: [^'?'].
    ^self t: #'city.ui.secretFact' with: {#indicator -> (self t: ('city.indicatorOf.' , f indicator) asSymbol). #role -> (self t: ('city.role.' , f role) asSymbol)}
  ]
]

"a table behind its rules of access, whatever the transport"
Object subclass: CityTableServer [
  | table emit shown began |
  "aBlock value: token (nil: everyone) value: event"
  CityTableServer class >> table: aTable emit: aBlock [ ^self new setTable: aTable emit: aBlock ]
  setTable: aTable emit: aBlock [ table := aTable. emit := aBlock. shown := Dictionary new. began := 0 ]
  table [ ^table ]
  send: anEvent to: aToken [ emit value: aToken value: anEvent ]
  "now: milliseconds of the transport's clock"
  join: aToken name: aString at: now [
    | s was |
    was := table state.
    s := table join: aToken name: aString.
    s isNil ifTrue: [self send: #(#error #full) to: aToken. ^nil].
    self seated: s at: now from: was.
    ^s
  ]
  resume: aNumber as: aToken at: now [
    | s |
    s := table resume: aNumber as: aToken.
    s isNil ifTrue: [self send: #(#error #refused) to: aToken. ^nil].
    self seated: s at: now from: table state.
    ^s
  ]
  seated: aSeat at: now from: aState [
    (aState == #waiting and: [table state == #running]) ifTrue: [began := now].
    self send: {#seat. aSeat number. table timer} to: aSeat token.
    self showAll
  ]
  leave: aToken at: now [
    table leave: aToken.
    self playIfReady: now.
    self showAll
  ]
  command: aKind args: anArray from: aToken at: now [
    | s r was |
    s := table seatOf: aToken.
    s isNil ifTrue: [^self send: #(#error #noSeat) to: aToken].
    was := table state.
    r := table command: aKind args: anArray seat: s.
    (was == #waiting and: [table state == #running]) ifTrue: [began := now].
    self send: {#result. r} to: aToken.
    (self playIfReady: now) ifTrue: [^self showAll].
    "a secret move shows nothing to the others; a public one is shown to all"
    (#(#line #investigate) includes: aKind) ifTrue: [^self show: s].
    (#(#say #propose #answer #validate #contribution #project #leaveMajority #publish #start) includes: aKind) ifTrue: [^self showAll].
    self show: s
  ]
  look: aScreen from: aToken [
    | s |
    s := table seatOf: aToken.
    (s isNil or: [aScreen isSymbol not]) ifTrue: [^self send: #(#error #noSeat) to: aToken].
    shown at: s number put: aScreen.
    self show: s
  ]
  show: aSeat [
    (aSeat isTaken and: [aSeat isPresent]) ifFalse: [^self].
    self send: {#view. ((CityTablePages of: table seat: aSeat) view: (shown at: aSeat number ifAbsent: [#table])) asData} to: aSeat token
  ]
  showAll [ table seats do: [:s | self show: s] ]
  "every week that is ready is played (players may have validated several); each one is announced with
   its mark, so that participants compare"
  playIfReady: now [
    | played |
    played := false.
    [table stepIfReady] whileTrue: [played := true. self played: now].
    ^played
  ]
  played: now [
    began := now.
    "the mark tells something of the whole state: only where everyone may read it"
    self send: {#week. table week. (table secrets == #friends ifTrue: [table mark] ifFalse: [nil])} to: nil
  ]
  "the clock: a week older than the timer is played without those who did not validate"
  time: now [
    (table timer > 0 and: [table state == #running and: [now - began >= (table timer * 1000)]]) ifFalse: [^false].
    (table forceWeek: table week) ifFalse: [^false].
    self played: now.
    self playIfReady: now.
    self showAll.
    ^true
  ]
]

"--- friends: in every participant's replica"
SharedModel subclass: CitySharedTable [
  | server |
  CitySharedTable class >> inputs [ ^#(#create: #join: #resume: #leave #command:args: #look: #time) ]
  "settings: {mode. scenario. seed. players. timer. language}; the first ones count"
  create: s [
    | t |
    server isNil ifFalse: [^self].
    t := [
      (s isArray and: [s size = 6 and: [I18n languages includes: (s at: 6)]]) ifFalse: [CityError signal: 'city: bad settings'].
      "texts are part of the state (the chronicle): one language for every replica"
      I18n locale: (s at: 6).
      (CityTable mode: s first secrets: #friends scenario: (s at: 2) seed: (s at: 3) players: (s at: 4)) timer: (s at: 5); yourself]
        on: Error do: [:e | nil].
    t isNil ifTrue: [^self publish: #(nil #(#error #settings))].
    server := CityTableServer table: t emit: [:token :event | self publish: {token. event}]
  ]
  now [ ^Replica now // 1000 ]
  ifServer: aBlock [ server isNil ifTrue: [self publish: {participant. #(#error #noTable)}] ifFalse: [aBlock value] ]
  join: aName [ self ifServer: [server join: participant name: aName at: self now] ]
  resume: n [ self ifServer: [server resume: n as: participant at: self now] ]
  leave [ self ifServer: [server leave: participant at: self now] ]
  command: aKind args: anArray [ self ifServer: [server command: aKind args: anArray from: participant at: self now] ]
  look: aScreen [ self ifServer: [server look: aScreen from: participant] ]
  time [ server isNil ifFalse: [server time: self now] ]
]

"--- arbiter: on the node that holds the table"
Object subclass: CityArbiter [
  | server listeners clock |
  "the only messages a player may send: to the arbiter, and to his seat"
  CityArbiter class >> serviceType [ ^'{ enter: any name: any key: any -> any }' ]
  CityArbiter class >> portType [ ^'{ command: any args: any -> any; look: any -> any; leave -> any }' ]
  CityArbiter class >> table: aTable [ ^self new setTable: aTable ]
  setTable: aTable [
    listeners := Dictionary new.
    server := CityTableServer table: aTable emit: [:token :event | self deliver: event to: token]
  ]
  table [ ^server table ]
  server [ ^server ]
  now [ ^Delay millisecondClock ]
  "what a peer of the node gets"
  service [ ^self restrictedTo: self class serviceType ]
  offerOn: aNode [
    "a block: the node would ask the facet itself whether it is one"
    aNode service: [:peer | self service].
    self table timer > 0 ifTrue: [self startClock]
  ]
  "the turns of the vat serve the commands one by one; the clock goes through them too"
  startClock [
    clock isNil ifFalse: [^self].
    clock := [[true] whileTrue: [(Delay forMilliseconds: 1000) wait. Vat local enqueue: [server time: self now]]] newProcess.
    clock name: 'city hall arbiter'.
    clock resume
  ]
  stop [ clock isNil ifFalse: [clock terminate. clock := nil] ]
  "a seat for a player who listens (event:): {number. key. port}, nil when the table is full. The key,
   drawn here, is the only way back to a seat."
  enter: aListener name: aString key: aKey [
    | token s port |
    token := (aKey isString and: [aKey isSymbol not and: [(self table seatOf: aKey) notNil]]) ifTrue: [aKey] ifFalse: [Crypto randomHex: 16].
    listeners at: token put: aListener.
    s := server join: token name: aString at: self now.
    s isNil ifTrue: [listeners removeKey: token. ^nil].
    port := (CitySeatPort server: server token: token) restrictedTo: self class portType.
    ^{s number. token. port}
  ]
  deliver: anEvent to: aToken [
    aToken isNil ifTrue: [^listeners values do: [:l | l event: anEvent]].
    (listeners at: aToken ifAbsent: [nil]) ifNotNil: [:l | l event: anEvent]
  ]
]

Object subclass: CitySeatPort [
  | server token |
  CitySeatPort class >> server: aServer token: aToken [ ^self new setServer: aServer token: aToken ]
  setServer: aServer token: aToken [ server := aServer. token := aToken ]
  now [ ^Delay millisecondClock ]
  command: aKind args: anArray [ server command: aKind args: anArray from: token at: self now. ^nil ]
  look: aScreen [ server look: aScreen from: token. ^nil ]
  leave [ server leave: token at: self now. ^nil ]
]

"--- a player's end"
Object subclass: CityTableLink [
  | number view weeks onChange lastResult lastError timer weekSince |
  "my seat, nil before it is given"
  number [ ^number ]
  "the last view received, checked"
  view [ ^view ]
  "the marks of the weeks: {week. mark}"
  weeks [ ^weeks ifNil: [weeks := OrderedCollection new] ]
  lastResult [ ^lastResult ]
  lastError [ ^lastError ]
  "aBlock value: #seat, #view, #week, #result or #error"
  onChange: aBlock [ onChange := aBlock ]
  "an event from the other side: anything malformed is an error, never a failure here"
  event: e [
    | k |
    (e isArray and: [e size between: 2 and: 3]) ifFalse: [^self failed: #malformed].
    k := e first.
    (k == #seat and: [e size = 3 and: [(e at: 2) isInteger and: [(e at: 3) isInteger]]]) ifTrue: [number := e at: 2. timer := e at: 3. weekSince := Delay millisecondClock. ^self changed: k].
    (k == #result and: [(e at: 2) isSymbol]) ifTrue: [lastResult := e at: 2. ^self changed: k].
    (k == #error and: [(e at: 2) isSymbol]) ifTrue: [^self failed: (e at: 2)].
    (k == #week and: [e size = 3 and: [(e at: 2) isInteger]]) ifTrue: [
      weekSince := Delay millisecondClock.
      self weeks add: {e at: 2. e at: 3}.
      weeks size > 1000 ifTrue: [weeks removeFirst].
      ^self changed: k].
    k == #view ifTrue: [
      view := [CityTableView read: (e at: 2)] on: CityError do: [:x | ^self failed: #malformed].
      ^self changed: k].
    self failed: #malformed
  ]
  "called about every second: asks for the week to be played when its time is up (the table checks)"
  clockTick [
    (timer notNil and: [timer > 0 and: [weekSince notNil and: [Delay millisecondClock - weekSince >= (timer * 1000 + 500)]]]) ifFalse: [^self].
    weekSince := Delay millisecondClock.
    self time
  ]
  "an arbiter has its own clock"
  time [ ]
  failed: aSymbol [ lastError := aSymbol. self changed: #error ]
  changed: aSymbol [ onChange isNil ifFalse: [onChange value: aSymbol] ]
  command: aKind args: anArray [ self subclassResponsibility ]
  command: aKind [ ^self command: aKind args: #() ]
  look: aScreen [ self subclassResponsibility ]
  close [ self subclassResponsibility ]
]

CityTableLink subclass: CityFriendsLink [
  | link name settings |
  "joins (or creates, with the settings {mode. scenario. seed. players. timer. language}) the room"
  CityFriendsLink class >> join: aRoom at: anAddress name: aString settings: anArray onChange: aBlock [
    ^self new setName: aString settings: anArray onChange: aBlock; openRoom: aRoom at: anAddress
  ]
  setName: aString settings: anArray onChange: aBlock [ name := aString. settings := anArray. onChange := aBlock ]
  openRoom: aRoom at: anAddress [
    link := SharedModelView join: aRoom at: anAddress model: #CitySharedTable onEvent: [:e | self modelEvent: e]
  ]
  link [ ^link ]
  session [ ^link isNil ifTrue: [nil] ifFalse: [link session] ]
  modelEvent: e [
    e = #(#failed) ifTrue: [^self failed: #unreachable].
    e = #(#joined) ifTrue: [
      "a table exists already unless this participant is the first: its settings are then ignored"
      self input: #create: with: {settings}.
      ^self input: #join: with: {name}].
    (e isArray and: [e size = 2 and: [e first isNil or: [e first = link me]]]) ifTrue: [self event: (e at: 2)]
  ]
  input: aSelector with: args [ link do: aSelector with: args ]
  command: aKind args: anArray [ self input: #command:args: with: {aKind. anArray} ]
  look: aScreen [ self input: #look: with: {aScreen} ]
  resume: aNumber [ self input: #resume: with: {aNumber} ]
  time [ self input: #time with: #() ]
  close [ link isNil ifFalse: [self input: #leave with: #(). link close. link := nil] ]
]

CityTableLink subclass: CityArbiterLink [
  | node peer port key local |
  "a seat of the arbiter at anAddress ('host:port'); aKey: the key of a seat already held, or nil"
  CityArbiterLink class >> join: anAddress secret: aSecret name: aString key: aKey onChange: aBlock [
    ^(self new onChange: aBlock; yourself) connect: anAddress secret: aSecret name: aString key: aKey
  ]
  connect: anAddress secret: aSecret name: aString key: aKey [
    node := Node named: 'city-hall-player'.
    aSecret isNil ifFalse: [node secret: aSecret].
    self on: (node connect: anAddress) name: aString key: aKey
  ]
  "the seat of the player whose machine holds the table"
  onArbiter: anArbiter name: aString [
    local := true.
    (anArbiter eventual enter: self name: aString key: nil) then: [:r | self entered: r] catch: [:x | self failed: #refused]
  ]
  on: aPeer name: aString key: aKey [
    peer := aPeer.
    peer whenDown: [:r | self failed: #closed].
    (peer root enter: (self restrictedTo: '{ event: any -> any }') name: aString key: aKey)
      then: [:r | self entered: r] catch: [:e | self failed: #refused]
  ]
  entered: r [
    (r isArray and: [r size = 3 and: [r first isInteger and: [(r at: 2) isString]]]) ifFalse: [^self failed: #full].
    number := r first. key := r at: 2. port := r at: 3.
    self changed: #seat.
    self look: #table
  ]
  "to keep: it gives the seat back after a lost connection"
  key [ ^key ]
  port [ ^port ]
  "a local player's messages go through the turns of the vat too: the table serves one at a time"
  deliver: aBlock [ port isNil ifTrue: [^nil]. local == true ifTrue: [Vat local enqueue: aBlock] ifFalse: [aBlock value] ]
  command: aKind args: anArray [ | p | p := port. self deliver: [p command: aKind args: anArray] ]
  look: aScreen [ | p | p := port. self deliver: [p look: aScreen] ]
  close [
    | p |
    p := port.
    self deliver: [p leave].
    port := nil.
    peer isNil ifFalse: [peer close. peer := nil].
    node isNil ifFalse: [node close. node := nil]
  ]
]

"--- the window"
Application subclass: CityTableTool [
  | link arbiter node screens view status screen setup ticker |
  CityTableTool class >> appName [ ^'Hôtel de Ville à plusieurs' ]
  CityTableTool class >> appDescription [ ^'un conseil ou une intercommunalité à plusieurs joueurs, entre amis ou avec un arbitre' ]
  CityTableTool class >> appCategory [ ^'Jeux' ]
  CityTableTool class >> defineActions: a [
    | act |
    super defineActions: a.
    act := [:name :label :blk | (a name: name label: label do: blk) category: 'Partie'; yourself].
    act value: #validate value: 'Valider la semaine' value: [:t | t validate: 1].
    act value: #validateMonth value: 'Quatre semaines d''avance' value: [:t | t validate: 4].
    act value: #command value: 'Commande…' value: [:t | t askCommand].
    act value: #say value: 'Parler à la table…' value: [:t | t askSay].
    act value: #leaveMajority value: 'Rompre avec la majorité' value: [:t | t command: #leaveMajority args: #()]
  ]
  CityTableTool class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'Ctrl-N' to: #validate.
    k bind: 'Ctrl-M' to: #validateMonth.
    k bind: 'Ctrl-K' to: #command
  ]
  "name, mode, scenario, players, timer (seconds), room, address and port; then how to start"
  CityTableTool class >> defaultSetup [
    | d |
    d := Dictionary new.
    d at: #name put: 'Joueur'; at: #mode put: #council; at: #scenario put: #dyingVillage; at: #players put: 3; at: #timer put: 0;
      at: #room put: 'mairie'; at: #address put: 'localhost:7400'; at: #port put: 7420; at: #secret put: ''; at: #key put: ''.
    ^d
  ]
  start [
    | h v |
    setup := self class defaultSetup.
    screens := ListView new.
    screens displayBlock: [:s | CityText at: ('city.screen.' , s) asSymbol].
    screens onSelect: [:s | self look: s].
    view := ListView new.
    view onOpen: [:line | self act: line action].
    status := StatusBar new.
    h := Horizontal new.
    h add: screens size: (Constraint fixed: 18).
    h add: view size: (Constraint fr: 1).
    v := Vertical new.
    v add: h size: (Constraint fr: 1).
    v add: status size: (Constraint fixed: 1).
    self open: v title: self class appName.
    self showSetup
  ]
  link [ ^link ]
  arbiter [ ^arbiter ]
  setup [ ^setup ]
  lines [ ^view items ]
  screen [ ^screen ]
  "--- before the game"
  showSetup [
    | line |
    line := [:k :v | CityLine text: (CityFormat pad: (CityText at: ('city.setup.' , k) asSymbol) to: 34) , v displayString action: {#setup. k}].
    view items: {line value: #name value: (setup at: #name).
      line value: #mode value: (CityText at: ('city.table.' , (setup at: #mode)) asSymbol).
      line value: #scenario value: (CityText at: ('city.scenario.' , (setup at: #scenario)) asSymbol).
      line value: #players value: (setup at: #players). line value: #timer value: (setup at: #timer).
      line value: #room value: (SharedModelView labelOf: (setup at: #room)). line value: #address value: (setup at: #address).
      line value: #port value: (setup at: #port). line value: #secret value: ((setup at: #secret) isEmpty ifTrue: ['—'] ifFalse: ['•••']).
      line value: #key value: ((setup at: #key) isEmpty ifTrue: ['—'] ifFalse: ['•••']).
      CityLine text: ''.
      CityLine text: (CityText at: #'city.setup.friends') action: #(#open #friends).
      CityLine text: (CityText at: #'city.setup.host') action: #(#open #host).
      CityLine text: (CityText at: #'city.setup.arbiter') action: #(#open #arbiter)}
  ]
  editSetup: k [
    | i choices |
    choices := k == #mode ifTrue: [CityTable modes] ifFalse: [k == #scenario ifTrue: [CityScenario names reject: [:x | x == #homeFront]] ifFalse: [nil]].
    choices isNil ifFalse: [
      i := choices indexOf: (setup at: k).
      setup at: k put: (choices at: i \\ choices size + 1).
      ^self showSetup].
    desktop prompt: (CityText at: ('city.setup.' , k) asSymbol) initial: (setup at: k) displayString then: [:s | self setSetup: k to: s]
  ]
  setSetup: k to: aString [
    (setup at: k) isInteger
      ifTrue: [| n bounds |
        n := (aString notEmpty and: [aString size <= 6 and: [aString allSatisfy: [:c | c isDigit]]]) ifTrue: [aString asNumber] ifFalse: [nil].
        bounds := k == #players ifTrue: [#(2 8)] ifFalse: [k == #timer ifTrue: [#(0 86400)] ifFalse: [#(1 65535)]].
        (n notNil and: [n between: bounds first and: (bounds at: 2)]) ifFalse: [^status left: (CityText at: #'city.result.refused')].
        setup at: k put: n]
      ifFalse: [setup at: k put: aString trimSeparators].
    self showSetup
  ]
  seed [ ^Delay millisecondClock \\ 1000000 + 1 ]
  begin: how [
    link isNil ifFalse: [^self].
    status left: (CityText at: #'city.ui.joining').
    how == #friends ifTrue: [self useLink: [:changed |
      CityFriendsLink join: (setup at: #room) at: (setup at: #address) name: (setup at: #name)
        settings: {setup at: #mode. setup at: #scenario. self seed. setup at: #players. setup at: #timer. I18n locale} onChange: changed]].
    how == #host ifTrue: [self useLink: [:changed | self hostTable: changed]].
    how == #arbiter ifTrue: [self useLink: [:changed |
      CityArbiterLink join: (setup at: #address) secret: self secret name: (setup at: #name)
        key: ((setup at: #key) isEmpty ifTrue: [nil] ifFalse: [setup at: #key]) onChange: changed]]
  ]
  secret [ ^(setup at: #secret) isEmpty ifTrue: [nil] ifFalse: [setup at: #secret] ]
  "this machine holds the table, and plays too"
  hostTable: changed [
    | l |
    arbiter := CityArbiter table: ((CityTable mode: (setup at: #mode) secrets: #arbiter scenario: (setup at: #scenario) seed: self seed
      players: (setup at: #players)) timer: (setup at: #timer); yourself).
    node := Node named: 'city-hall-arbiter'.
    self secret isNil ifFalse: [node secret: self secret].
    arbiter offerOn: node.
    node listenOn: (setup at: #port).
    l := CityArbiterLink new.
    l onChange: changed.
    l onArbiter: arbiter name: (setup at: #name).
    ^l
  ]
  useLink: aBlock [
    link := [aBlock value: [:k | self post: [self changed: k]]] on: Error do: [:e | self closeTable. link := nil. ^status left: e messageText].
    ticker := [[true] whileTrue: [(Delay forMilliseconds: 1000) wait. link isNil ifFalse: [link clockTick]]] newProcess.
    ticker name: 'city hall clock'.
    ticker resume
  ]
  "--- during the game"
  changed: aSymbol [
    link isNil ifTrue: [^self].
    aSymbol == #view ifTrue: [^self showView: link view].
    aSymbol == #result ifTrue: [^status left: (CityText at: ('city.result.' , link lastResult) asSymbol)].
    aSymbol == #error ifTrue: [status left: (CityText at: #'city.ui.linkError' with: {#what -> link lastError})].
    (aSymbol == #seat and: [(link isKindOf: CityArbiterLink) and: [link key notNil]]) ifTrue: [setup at: #key put: link key]
  ]
  showView: v [
    v isNil ifTrue: [^self].
    screens items = v screens ifFalse: [screens items: v screens].
    screen := v screen.
    screens selectSilently: (v screens indexOf: v screen).
    view items: v lines.
    view selection = 0 ifTrue: [view selectSilently: 1].
    status right: (CityText at: #'city.ui.tableStatus' with: {#seat -> v seat. #waiting -> (v players select: [:p | (p at: 4) and: [(p at: 5) not]]) size})
  ]
  look: aScreen [ link isNil ifFalse: [link look: aScreen] ]
  command: aKind args: anArray [ link isNil ifFalse: [link command: aKind args: anArray] ]
  validate: n [ self command: #validate args: {n} ]
  "Enter on a line: the actions of the single-player screens whose argument is enough are sent, the
   others are typed"
  act: a [
    | k |
    a isNil ifTrue: [^self].
    k := a first.
    k == #setup ifTrue: [^self editSetup: (a at: 2)].
    k == #open ifTrue: [^self begin: (a at: 2)].
    k == #start ifTrue: [^self command: #start args: #()].
    k == #investigate ifTrue: [^self command: k args: #()].
    (#(#audit #lobby #merge #bargain #mergerPartner #consult #baronDeal #publish) includes: k) ifTrue: [^self command: k args: {a at: 2}].
    k == #dossier ifTrue: [^self choose: (a copyFrom: 3 to: a size) then: [:o | self command: #decide args: {a at: 2. o}]].
    k == #answer ifTrue: [^self choose: #(#yes #no) then: [:o | self command: #answer args: {a at: 2. o}]].
    k == #line ifTrue: [^self choose: #(#yes #no #free) then: [:o | self command: #line args: {a at: 2. o}]].
    k == #project ifTrue: [^self choose: (CityJoint projects collect: [:p | p first]) then: [:o | self command: #project args: {o}]].
    k == #say ifTrue: [^self askSay].
    k == #contribution ifTrue: [^self askCommand: 'contribution 20'].
    k == #propose ifTrue: [^self askCommand: 'propose spending maintenance 60000'].
    k == #rate ifTrue: [^self askCommand: 'setRate ' , (a at: 2) , ' 2200'].
    k == #spending ifTrue: [^self askCommand: 'setSpending ' , (a at: 2) , ' 50000'].
    self askCommand: k , (a size > 1 ifTrue: [' ' , (a at: 2) displayString] ifFalse: [''])
  ]
  choose: symbols then: aBlock [
    | keys |
    symbols isEmpty ifTrue: [^self].
    keys := 'abcdefghijkl' copyFrom: 1 to: symbols size.
    desktop choose: ((1 to: symbols size) inject: '' into: [:acc :i | acc , '(' , (String with: (keys at: i)) , ') ' , (self labelOf: (symbols at: i)) , ' '])
      keys: keys then: [:ch | (keys includes: ch) ifTrue: [aBlock value: (symbols at: (keys indexOf: ch))]]
  ]
  labelOf: aSymbol [
    #('city.vote.' 'city.joint.') do: [:p | (I18n keys includes: (p , aSymbol) asSymbol) ifTrue: [^CityText at: (p , aSymbol) asSymbol]].
    ^aSymbol asString
  ]
  askSay [ desktop prompt: (CityText at: #'city.ui.talk') initial: '' then: [:s | self command: #say args: {s}] ]
  askCommand [ self askCommand: '' ]
  "any command as words: its kind, then its arguments (numbers or names)"
  askCommand: aString [
    desktop prompt: (CityText at: #'city.ui.askCommand') initial: aString then: [:s | | c |
      c := CityTableTool parse: s.
      c isNil ifTrue: [status left: (CityText at: #'city.result.refused')] ifFalse: [self command: c first args: (c at: 2)]]
  ]
  CityTableTool class >> parse: aString [
    | words |
    words := aString substrings asArray reject: [:w | w isEmpty].
    (words isEmpty or: [words size > 6]) ifTrue: [^nil].
    ^{words first asSymbol. ((words copyFrom: 2 to: words size) collect: [:w | | d |
      d := w first = $- ifTrue: [w copyFrom: 2 to: w size] ifFalse: [w].
      (d notEmpty and: [d size <= 12 and: [d allSatisfy: [:c | c isDigit]]]) ifTrue: [w first = $- ifTrue: [0 - (d asNumber ifNil: [0])] ifFalse: [d asNumber]] ifFalse: [w asSymbol]]) asArray}
  ]
  "the replicated session (session monitor)"
  sharedSession [ ^(link isKindOf: CityFriendsLink) ifTrue: [link session] ifFalse: [nil] ]
  closeTable [
    ticker isNil ifFalse: [ticker terminate. ticker := nil].
    link isNil ifFalse: [link close. link := nil].
    arbiter isNil ifFalse: [arbiter stop. arbiter := nil].
    node isNil ifFalse: [node close. node := nil]
  ]
  stopProcess [ self closeTable. super stopProcess ]
]

Object subclass: CityTableTexts [
  CityTableTexts class >> texts [
    ^#(
      #(#'city.screen.table' 'Table' 'Table') #(#'city.screen.group' 'My group' 'Mon groupe')
      #(#'city.table.council' 'one council' 'un conseil') #(#'city.table.intercommunal' 'towns of one country' 'des communes d''un même pays')
      #(#'city.table.friends' 'among friends' 'entre amis') #(#'city.table.arbiter' 'with an arbiter' 'avec arbitre')
      #(#'city.table.waiting' 'Waiting for players (Enter on the first seat starts now)' 'En attente de joueurs (Entrée, au siège 1, commence tout de suite)')
      #(#'city.table.running' 'In play' 'Partie en cours') #(#'city.table.over' 'The game is over' 'La partie est finie')
      #(#'city.ui.tableHead' 'Game for several players: {mode}, {secrets} — week {week}, {year}' 'Partie à plusieurs : {mode}, {secrets} — semaine {week}, {year}')
      #(#'city.seat.mayor' 'mayor' 'maire') #(#'city.seat.partner' 'coalition partner' 'partenaire') #(#'city.seat.opposition' 'opposition' 'opposition')
      #(#'city.ui.freeSeat' '(free seat)' '(siège libre)') #(#'city.ui.you' '(you)' '(vous)') #(#'city.ui.absent' 'away' 'absent')
      #(#'city.ui.ready' 'week validated' 'semaine validée') #(#'city.ui.thinking' 'is thinking' 'réfléchit') #(#'city.ui.score' '{score} points' '{score} points')
      #(#'city.ui.motions' 'Proposals:' 'Propositions :') #(#'city.ui.talk' 'Around the table (Enter to speak):' 'Autour de la table (Entrée pour parler) :')
      #(#'city.ui.motionProject' 'joint project: {project}' 'projet commun : {project}') #(#'city.ui.motionBudget' '{line} at {value}' '{line} à {value}')
      #(#'city.motion.open' 'open' 'en attente') #(#'city.motion.accepted' 'accepted' 'acceptée') #(#'city.motion.refused' 'refused' 'refusée')
      #(#'city.motion.expired' 'expired' 'expirée') #(#'city.motion.done' 'built' 'réalisée')
      #(#'city.ui.joint' 'Joint fund: {fund} (a project costs {cost}; Enter to propose one)' 'Caisse commune : {fund} (un projet coûte {cost} ; Entrée pour en proposer un)')
      #(#'city.ui.contribution' '{town}: {euros} euros per inhabitant and year' '{town} : {euros} euros par habitant et par an')
      #(#'city.joint.sharedPool' 'shared swimming pool' 'piscine commune') #(#'city.joint.buses' 'bus lines' 'lignes de bus')
      #(#'city.joint.healthCentre' 'health centre' 'maison de santé') #(#'city.joint.waste' 'waste collection' 'collecte des déchets')
      #(#'city.ui.groupHead' 'Your group ({role}): {count} councillors, {actions} actions left this week' 'Votre groupe ({role}) : {count} élus, {actions} actions cette semaine')
      #(#'city.ui.objective' 'Your private objective: {topic}' 'Votre objectif secret : {topic}')
      #(#'city.ui.lines' 'How your councillors vote, by topic (Enter to change):' 'Consignes de vote par sujet (Entrée pour changer) :')
      #(#'city.vote.yes' 'for' 'pour') #(#'city.vote.no' 'against' 'contre') #(#'city.vote.free' 'free vote' 'vote libre')
      #(#'city.ui.found' 'What you found out (Enter to investigate, 2 actions; on a line, to publish it):' 'Ce que vous avez découvert (Entrée pour enquêter, 2 actions ; sur une ligne, pour publier) :')
      #(#'city.ui.secretAffair' 'affair: {kind}, {who}' 'affaire : {kind}, {who}') #(#'city.ui.secretFact' 'hidden drift of {indicator} ({role})' 'dérive cachée : {indicator} ({role})')
      #(#'city.ui.proposeHelp' 'Propose an amendment to the budget…' 'Proposer un amendement au budget…')
      #(#'city.ui.askCommand' 'Command (kind and arguments):' 'Commande (nom et arguments) :')
      #(#'city.ui.joining' 'Joining…' 'Arrivée…') #(#'city.ui.linkError' 'Link: {what}' 'Liaison : {what}')
      #(#'city.ui.tableStatus' 'seat {seat} · waiting for {waiting}' 'siège {seat} · {waiting} à attendre')
      #(#'city.result.notFound' 'Nothing found.' 'Rien trouvé.')
      #(#'city.setup.name' 'Your name' 'Votre nom') #(#'city.setup.mode' 'Mode' 'Mode') #(#'city.setup.scenario' 'Scenario' 'Scénario')
      #(#'city.setup.players' 'Players (2 to 8)' 'Joueurs (2 à 8)') #(#'city.setup.timer' 'Seconds per week (0: no limit)' 'Secondes par semaine (0 : sans limite)')
      #(#'city.setup.room' 'Room (friends)' 'Salle (entre amis)') #(#'city.setup.address' 'Address (reflector or arbiter)' 'Adresse (réflecteur ou arbitre)')
      #(#'city.setup.port' 'Port to listen on (arbiter)' 'Port d''écoute (arbitre)') #(#'city.setup.secret' 'Shared secret (arbiter)' 'Secret partagé (arbitre)')
      #(#'city.setup.key' 'Key of your seat (to come back)' 'Clé de votre siège (pour revenir)')
      #(#'city.setup.friends' '▶ Create or join the room, among friends' '▶ Créer ou rejoindre la salle, entre amis')
      #(#'city.setup.host' '▶ Hold the table here, as the arbiter' '▶ Tenir la table ici, comme arbitre')
      #(#'city.setup.arbiter' '▶ Join an arbiter''s table' '▶ Rejoindre la table d''un arbitre')
      #(#'city.scenario.dyingVillage' 'the dying village' 'le village qui se meurt') #(#'city.scenario.commuterTown' 'the commuter town' 'la ville-dortoir')
      #(#'city.scenario.midTown' 'the mid-size town' 'la ville moyenne') #(#'city.scenario.industrialCity' 'the industrial city' 'la cité industrielle')
      #(#'city.scenario.mineTown' 'the mine town' 'la ville de la mine') #(#'city.scenario.baronsMetropolis' 'the barons'' metropolis' 'la métropole des barons'))
  ]
]

Eval [
  CityText register: CityTableTexts texts.
  Application register: CityTableTool
]

"requires: Application Array Boolean Character City CityError CityFormat CityJoint CityLine CityScenario
  CityScreens CityTable CityText Constraint Crypto Delay Dictionary Error Horizontal I18n ListView Node Object
  OrderedCollection Replica SharedModel SharedModelView StatusBar String Vat Vertical"
