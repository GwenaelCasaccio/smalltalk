"Outils réseau 0 (#140) : notifications (abonnement faible, rien sans abonné), compteurs des pairs,
 inventaire, historique et actions des superviseurs, compteurs des salles du réflecteur"
Object subclass: NwProbe [
  | kinds |
  netEvent: e [ kinds isNil ifTrue: [kinds := OrderedCollection new]. kinds add: e kind ]
  kinds [ ^kinds ifNil: [#()] ]
  count: aSymbol [ ^(self kinds select: [:k | k == aSymbol]) size ]
]
"un enfant de superviseur minimal : il meurt quand on le tue"
Object subclass: NwWorker [
  | blocks dead |
  whenDead: aBlock [ blocks isNil ifTrue: [blocks := OrderedCollection new]. blocks add: aBlock ]
  kill [ dead := true. (blocks ifNil: [#()]) do: [:b | Vat local enqueue: [b value: 'tué']] ]
  isAlive [ ^dead ~~ true ]
]
Object subclass: NwService [ ping [ ^#pong ] ]
Eval [
  | probe net alpha beta p st sup w waitFor r c room actions |
  Processor timeSlice: 0.
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 300]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  actions := [(sup history collect: [:h | {h at: 2. h at: 3. h at: 4}]) asArray].
  '--- abonnement' displayNl.
  NetWatch hasSubscribers printNl.
  NetWatch notify: #rien source: nil detail: nil.
  probe := NetWatch subscribe: NwProbe new.
  NetWatch subscriberCount printNl.
  '--- pairs' displayNl.
  net := SimNetwork new.
  alpha := Node named: 'nw-alpha'.
  beta := Node named: 'nw-beta'.
  beta service: NwService new.
  p := net connect: alpha to: beta.
  (waitFor value: [(probe count: #peerUp) = 2]) printNl.
  (p root ping) wait printNl.
  st := p stats.
  {(st at: 1) > 0. (st at: 2) > (st at: 1). (st at: 3) > 0. (st at: 4) > (st at: 3). st at: 5} printNl.
  (#('nw-alpha' 'nw-beta') allSatisfy: [:x | (NetWatch nodes collect: [:n | n name]) includes: x]) printNl.
  (NetWatch simNetworks includes: net) printNl.
  (net links keys includes: #('nw-alpha' 'nw-beta')) printNl.
  net reset: alpha with: beta.
  (waitFor value: [(probe count: #peerDown) = 2]) printNl.
  '--- superviseur' displayNl.
  sup := Supervisor strategy: #oneForOne maxRestarts: 2 inMs: 100000.
  sup child: #w start: [NwWorker new].
  sup start.
  {sup strategy. sup maxRestarts. sup periodMs. (sup childSpecs collect: [:x | x restart]) asArray} printNl.
  w := sup childAt: #w.
  w kill.
  (waitFor value: [(sup childAt: #w) notNil and: [(sup childAt: #w) ~~ w]]) printNl.
  actions value printNl.
  (probe count: #childRestarted) printNl.
  "relancer à la main : hors de l'intensité"
  w := sup childAt: #w.
  sup restartChild: #w.
  ((sup childAt: #w) ~~ w and: [w isAlive not]) printNl.
  sup restartCount printNl.
  "arrêter sans relancer, puis ajouter un enfant temporaire"
  sup terminateChild: #w.
  (sup childAt: #w) printNl.
  sup addChild: #v start: [NwWorker new] restart: #temporary.
  (sup childAt: #v) notNil printNl.
  (sup childAt: #v) kill.
  (waitFor value: [(probe count: #childDied) = 1]) printNl.
  (sup childAt: #v) printNl.
  [sup addChild: #v start: [NwWorker new] restart: #permanent] on: NodeError do: [:e | e messageText displayNl].
  "intensité dépassée : le superviseur meurt"
  sup restartChild: #w.
  w := sup childAt: #w.
  w kill.
  (waitFor value: [(sup childAt: #w) notNil and: [(sup childAt: #w) ~~ w]]) printNl.
  (sup childAt: #w) kill.
  (waitFor value: [sup state == #stopped]) printNl.
  {sup deathReason. probe count: #supervisorDied} printNl.
  actions value printNl.
  [sup restartChild: #w] on: NodeError do: [:e | e messageText displayNl].
  (NetWatch supervisors includes: sup) printNl.
  '--- réflecteur' displayNl.
  r := Reflector new.
  r listenOn: 47661.
  c := ReflectorClient connect: 'localhost:47661' room: 'nw-salle'.
  c submit: 'abc'.
  c submit: 'de'.
  (waitFor value: [(r roomNamed: 'nw-salle') notNil and: [(r roomNamed: 'nw-salle') messageCount = 2]]) printNl.
  room := r roomNamed: 'nw-salle'.
  {room messageCount. room byteCount. room directCount. room members size} printNl.
  (NetWatch reflectors includes: r) printNl.
  c close.
  r close.
  '--- faible' displayNl.
  probe := nil.
  Smalltalk gc. Smalltalk gc.
  NetWatch notify: #rien source: nil detail: nil.
  {NetWatch subscriberCount. NetWatch hasSubscribers} printNl.
  Transcript showCr: 'fin'
]
