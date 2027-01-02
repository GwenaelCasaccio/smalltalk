"City Hall (epic #734), step 16: the balance of the game, measured.
 - CityGame: one generated term played by a bot, as plain data: how it ended and in what state.
 - CityBalance: many games (the seed gives the size of the town and the bot), spread over child VMs
   on the multicore pool (Workers), then the bounds: no way of playing always wins or always loses,
   each bot keeps its character (the austere one leaves the best accounts, the one who spends the
   better services, the clientelist the worst integrity, the idle one the worst approval and never the
   best legacy), and figures stay
   plausible. problems: says which bounds do not hold.
 bench/cityhall.sh plays a thousand games; a test plays a sample."

Object subclass: CityGame [
  | seed bot tier outcome weeks population0 population debt savings quality approval notes |
  CityGame class >> bots [ ^#(#austere #spender #clientelist #idle) ]
  "the fields, in the order of asArray"
  CityGame class >> play: aSeed [ ^self play: aSeed tier: #any ]
  CityGame class >> play: aSeed tier: aTier [ ^self new play: aSeed tier: aTier bot: (self bots at: aSeed \\ 4 + 1) ]
  play: aSeed tier: aTier bot: aBot [
    | sim c s l |
    seed := aSeed. bot := aBot.
    sim := CitySim scenario: #sandbox seed: aSeed options: (CityOptions default startTier: aTier; terms: 1; yourself).
    c := sim city. tier := c tier. population0 := c population.
    sim run: 312 with: (CityBot named: aBot).
    outcome := c outcome. weeks := c week. population := c population.
    s := CityOrigin stateOf: c. debt := s at: 2. savings := s at: 3. quality := s at: 4. approval := c approval.
    l := CityLegacy of: c. notes := {l finance. l quality. l cohesion. l integrity. l equipment}
  ]
  asArray [ ^{seed. bot. tier. outcome. weeks. population0. population. debt. savings. quality. approval. notes} ]
  CityGame class >> from: anArray [ ^self new setArray: anArray ]
  setArray: a [
    seed := a at: 1. bot := a at: 2. tier := a at: 3. outcome := a at: 4. weeks := a at: 5. population0 := a at: 6. population := a at: 7.
    debt := a at: 8. savings := a at: 9. quality := a at: 10. approval := a at: 11. notes := a at: 12
  ]
  seed [ ^seed ]
  bot [ ^bot ]
  tier [ ^tier ]
  outcome [ ^outcome ]
  weeks [ ^weeks ]
  isWon [ ^outcome == #completed ]
  "inhabitants at the end, in percent of the start"
  growth [ ^population * 100 // (population0 max: 1) ]
  debt [ ^debt ]
  savings [ ^savings ]
  quality [ ^quality ]
  approval [ ^approval ]
  finance [ ^notes at: 1 ]
  cohesion [ ^notes at: 3 ]
  integrity [ ^notes at: 4 ]
  equipment [ ^notes at: 5 ]
  total [ ^notes inject: 0 into: [:a :b | a + b] ]
  printOn: aStream [ self asArray do: [:x | aStream nextPutAll: x displayString] separatedBy: [aStream space] ]
]

Object subclass: CityBalance [
  | games |
  CityBalance class >> of: someGames [ ^self new setGames: someGames ]
  setGames: someGames [ games := someGames asArray ]
  games [ ^games ]
  "the games of the seeds first to last, on n child VMs"
  CityBalance class >> from: first to: last workers: n [ ^self from: first to: last workers: n tier: #any ]
  CityBalance class >> from: first to: last workers: n tier: aTier [
    | w rows |
    w := Workers new: n.
    rows := [w collect: '[:x | (CityGame play: x first tier: (x at: 2)) asArray]' over: ((first to: last) asArray collect: [:i | {i. aTier}])] ensure: [w kill].
    ^self of: (rows asArray collect: [:a | CityGame from: a])
  ]
  select: aBlock [ ^CityBalance of: (games select: aBlock) ]
  bot: aBot [ ^self select: [:g | g bot == aBot] ]
  tier: aTier [ ^self select: [:g | g tier == aTier] ]
  size [ ^games size ]
  "percent of the games"
  rate: aBlock [ ^games isEmpty ifTrue: [0] ifFalse: [(games count: aBlock) * 100 // games size] ]
  won [ ^self rate: [:g | g isWon] ]
  outcome: aSymbol [ ^self rate: [:g | g outcome == aSymbol] ]
  mean: aSelector [ ^games isEmpty ifTrue: [0] ifFalse: [(games inject: 0 into: [:s :g | s + (g perform: aSelector)]) // games size] ]
  "the bounds that do not hold: {what. value}"
  problems [
    | out within a s c i |
    out := OrderedCollection new.
    within := [:what :v :low :high | (v between: low and: high) ifFalse: [out add: {what. v}]].
    within value: #won value: self won value: 25 value: 75.
    within value: #trusteeship value: (self outcome: #trusteeship) value: 0 value: 20.
    within value: #ineligible value: (self outcome: #ineligible) value: 0 value: 15.
    within value: #growth value: (self mean: #growth) value: 90 value: 115.
    within value: #extremeGrowth value: (self rate: [:g | (g growth between: 60 and: 160) not]) value: 0 value: 2.
    within value: #other value: (self rate: [:g | (#(#completed #defeated #trusteeship #ineligible) includes: g outcome) not]) value: 0 value: 0.
    "three ways of playing may win or lose; doing nothing seldom wins"
    #(#austere #spender #clientelist) do: [:b | within value: ('won.' , b) asSymbol value: (self bot: b) won value: 20 value: 80].
    within value: #'won.idle' value: (self bot: #idle) won value: 0 value: 20.
    (games collect: [:g | g tier]) asSet do: [:t |
      (self tier: t) size >= 40 ifTrue: [within value: ('won.' , t) asSymbol value: (self tier: t) won value: 10 value: 90]].
    a := self bot: #austere. s := self bot: #spender. c := self bot: #clientelist. i := self bot: #idle.
    "each way of playing keeps its character"
    (a mean: #finance) > (s mean: #finance) ifFalse: [out add: {#austereFinance. a mean: #finance}].
    (a mean: #debt) < (s mean: #debt) ifFalse: [out add: {#austereDebt. a mean: #debt}].
    (s mean: #quality) > (a mean: #quality) ifFalse: [out add: {#spenderQuality. s mean: #quality}].
    (c mean: #integrity) < ((a mean: #integrity) min: (s mean: #integrity)) ifFalse: [out add: {#clientelistIntegrity. c mean: #integrity}].
    (i mean: #approval) < (((a mean: #approval) min: (s mean: #approval)) min: (c mean: #approval)) ifFalse: [out add: {#idleApproval. i mean: #approval}].
    "and never leaves the best legacy"
    (i mean: #total) < (((a mean: #total) max: (s mean: #total)) max: (c mean: #total)) ifFalse: [out add: {#idleTotal. i mean: #total}].
    ^out asArray
  ]
  report [
    ^String streamContents: [:o | | row |
      row := [:name :b |
        o nextPutAll: (CityFormat pad: name to: 14).
        {b size. b won. b outcome: #defeated. b outcome: #trusteeship. b outcome: #ineligible. b mean: #growth. b mean: #debt. b mean: #savings. b mean: #quality.
          b mean: #approval. b mean: #finance. b mean: #cohesion. b mean: #integrity. b mean: #equipment. b mean: #total}
          do: [:n | o nextPutAll: (CityFormat padLeft: n printString to: 7)].
        o nextPut: Character lf].
      o nextPutAll: '                games    won defeat  trust inelig growth   debt saving servic approv financ cohesi integr equipm  total'; nextPut: Character lf.
      row value: 'all' value: self.
      CityGame bots do: [:b | row value: b asString value: (self bot: b)].
      CityBlueprint tiers do: [:t | row value: t asString value: (self tier: t)].
      CityBlueprint tiers do: [:t | CityGame bots do: [:b | row value: (t asString copyFrom: 1 to: 5) , ' ' , b value: ((self tier: t) bot: b)]]]
  ]
]

"requires: Array Character CityBlueprint CityBot CityFormat CityLegacy CityOptions CityOrigin CitySim Object
  OrderedCollection String Workers"
