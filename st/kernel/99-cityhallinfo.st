"City Hall (epic #734), step 2: information and attention.
 The mayor never sees the true state: every indicator comes from a source, with a delay, a range
 and a bias. Sources are measured by the engine (informationPhase) and their readings arrive
 later; readings keep the truth of their measuring week for the replay only. Attention is a
 number of slots a week: every decision costs some (Decision class >> costs). Screens read only
 CityInfo; CityReplay compares what was seen with what was true once the game is over."

"what a source said about an indicator: the value seen, its range, when measured and received;
 truth is the real value of the measuring week (kept for the replay, never shown in play)"
CityObject subclass: CityReading [
  | indicator source measured received value low high truth |
  CityReading class >> indicator: i source: s measured: m received: r value: v width: w truth: t [
    ^self new setIndicator: i source: s measured: m received: r value: v width: w truth: t
  ]
  setIndicator: i source: s measured: m received: r value: v width: w truth: t [
    indicator := i. source := s. measured := m. received := r. value := v. low := v - w. high := v + w. truth := t
  ]
  indicator [ ^indicator ]
  source [ ^source ]
  measured [ ^measured ]
  received [ ^received ]
  value [ ^value ]
  low [ ^low ]
  high [ ^high ]
  truth [ ^truth ]
  error [ ^value - truth ]
  "the truth outside the range by at least the indicator's notable gap"
  isNotableGap [ ^(truth < low or: [truth > high]) and: [self error abs >= (CityInfo notableGapOf: indicator)] ]
  dataLoaded [ self check: (indicator isSymbol and: [source isSymbol and: [measured isInteger and: [value isInteger]]]) ]
]

"a source: which indicator it measures, how often, how late, how precisely, who reports it;
 bias is hidden (in the indicator's unit); errors are what the player found out about it"
CityObject subclass: CitySource [
  | key indicator period delay width bias post errors checks |
  "{key. indicator. period (weeks, 0: on demand). delay. width. bias. post of the reporter or nil}"
  CitySource class >> fromLiteral: a [ ^self new setLiteral: a ]
  setLiteral: a [
    key := a at: 1. indicator := a at: 2. period := a at: 3. delay := a at: 4. width := a at: 5. bias := a at: 6. post := a at: 7.
    errors := 0. checks := 0
  ]
  key [ ^key ]
  indicator [ ^indicator ]
  period [ ^period ]
  delay [ ^delay ]
  width [ ^width ]
  bias [ ^bias ]
  bias: n [ bias := n ]
  post [ ^post ]
  "exact sources: their readings are the truth (audit, census, visit)"
  isExact [ ^width = 0 and: [bias = 0 and: [post isNil]] ]
  errors [ ^errors ]
  checks [ ^checks ]
  "the player caught this source off by anError"
  checked: anError [ errors := errors + anError. checks := checks + 1 ]
  "mean error found so far (nil: never checked)"
  knownBias [ ^checks = 0 ifTrue: [nil] ifFalse: [errors // checks] ]
]

"something heard: a topic said to go badly, true or not"
CityObject subclass: CityRumour [
  | week topic isTrue |
  CityRumour class >> week: w topic: t true: aBoolean [ ^self new setWeek: w topic: t true: aBoolean ]
  setWeek: w topic: t true: aBoolean [ week := w. topic := t. isTrue := aBoolean ]
  week [ ^week ]
  topic [ ^topic ]
  isTrue [ ^isTrue == true ]
]

"what the mayor knows: sources, readings on their way, the latest of each indicator, the history,
 rumours, and the attention of the week"
CityObject subclass: CityInfo [
  | sources pending latest history rumours attention capacity notes |
  CityInfo class >> indicators [ ^#(#population #pupils #cash #approval #roads) ]
  "an error this large is worth showing in the replay (unit of the indicator)"
  CityInfo class >> notableGapOf: anIndicator [
    ^#(#(#population 30) #(#pupils 2) #(#cash 10000) #(#approval 10) #(#roads 10))
      inject: 10 into: [:n :p | p first == anIndicator ifTrue: [p at: 2] ifFalse: [n]]
  ]
  "below this, the indicator is bad news (a disloyal reporter hides it)"
  CityInfo class >> badBelowOf: anIndicator [
    ^#(#(#population 0) #(#pupils 24) #(#cash 0) #(#approval -20) #(#roads 30))
      inject: 0 into: [:n :p | p first == anIndicator ifTrue: [p at: 2] ifFalse: [n]]
  ]
  CityInfo class >> maxHistory [ ^260 ]
  CityInfo class >> maxRumours [ ^60 ]
  "sources of the village: the clerk keeps the register and the accounts, the teacher counts the
   pupils, the café has an opinion on everything, the technician reports on the roads"
  CityInfo class >> villageSources [
    ^#(#(#registry #population 13 4 20 0 #clerk) #(#teacher #pupils 4 1 1 1 nil) #(#accounts #cash 4 2 0 0 #clerk)
       #(#cafe #approval 1 0 12 0 nil) #(#works #roads 4 2 5 0 #technician)
       #(#census #population 0 8 0 0 nil) #(#meeting #approval 0 0 5 0 nil) #(#visit #roads 0 0 0 0 nil)
       #(#audit #population 0 6 0 0 nil) #(#press #roads 0 0 0 0 nil))
  ]
  setUp [
    sources := OrderedCollection new. pending := OrderedCollection new. latest := Dictionary new. history := Dictionary new.
    rumours := OrderedCollection new. attention := 0. capacity := 6. notes := OrderedCollection new
  ]
  setUpVillage [ self class villageSources do: [:a | sources add: (CitySource fromLiteral: a)] ]
  sources [ ^sources ]
  source: aKey [ ^sources detect: [:s | s key == aKey] ifNone: [nil] ]
  pending [ ^pending ]
  rumours [ ^rumours ]
  latest: anIndicator [ ^latest at: anIndicator ifAbsent: [nil] ]
  history: anIndicator [ ^history at: anIndicator ifAbsent: [#()] ]
  "--- attention"
  attention [ ^attention ]
  capacity [ ^capacity ]
  left [ ^capacity - attention ]
  spend: n [ attention := attention + n ]
  newWeek: aCapacity [ attention := 0. capacity := aCapacity ]
  "--- readings"
  expect: aReading [ pending add: aReading ]
  "readings whose week has come reach the mayor"
  deliverAt: aWeek [
    | due |
    due := pending select: [:r | r received <= aWeek].
    due isEmpty ifTrue: [^#()].
    pending := pending reject: [:r | r received <= aWeek].
    due do: [:r | self receive: r].
    ^due
  ]
  receive: aReading [
    | h src |
    latest at: aReading indicator put: aReading.
    h := history at: aReading indicator ifAbsent: [history at: aReading indicator put: OrderedCollection new].
    h add: aReading.
    h size > self class maxHistory ifTrue: [h removeFirst].
    src := self source: aReading source.
    "an exact reading checks the last word of every other source on the indicator"
    (src notNil and: [src isExact]) ifTrue: [
      sources do: [:s | | last |
        (s ~~ src and: [s isExact not and: [s indicator == aReading indicator]]) ifTrue: [
          last := self lastOf: s key about: aReading indicator before: aReading measured.
          last isNil ifFalse: [s checked: last value - aReading value]]]]
  ]
  lastOf: aSourceKey about: anIndicator before: aWeek [
    ^(self history: anIndicator) inject: nil into: [:m :r |
      (r source == aSourceKey and: [r measured <= aWeek]) ifTrue: [r] ifFalse: [m]]
  ]
  "the general manager's monthly notes (small town and above): each an Array of {key. args}"
  notes [ ^notes ]
  addNote: anArray [ notes add: anArray. notes size > 24 ifTrue: [notes removeFirst] ]
  hear: aRumour [ rumours add: aRumour. rumours size > self class maxRumours ifTrue: [rumours removeFirst] ]
  dataLoaded [
    self check: ((sources isKindOf: OrderedCollection) and: [(pending isKindOf: OrderedCollection) and: [latest isKindOf: Dictionary]]).
    self check: (attention isInteger and: [capacity isInteger])
  ]
]

"--- the information week"
City extend [
  info [ ^info ]
  facts [ ^facts ]
  attentionLeft [ ^info left ]
  canAfford: n [ ^n <= info left ]
  "slots a week: the tier's, plus what a cabinet collaborator prepares (step 3)"
  attentionCapacity [ ^self tierObject attention + self cabinetBonus ]
  "the true value of an indicator (engine, tests and replay only)"
  truthOf: anIndicator [
    anIndicator == #population ifTrue: [^self population].
    anIndicator == #pupils ifTrue: [^self pupils].
    anIndicator == #cash ifTrue: [^budget cash].
    anIndicator == #approval ifTrue: [^self approval].
    anIndicator == #roads ifTrue: [^self service: #roads].
    ^CityError signal: 'city: no indicator ' , anIndicator printString
  ]
  informationWeek [
    | r |
    r := self random: #information.
    info sources do: [:s | (s period > 0 and: [week \\ s period = 0]) ifTrue: [self measure: s random: r]].
    "the census, once a year"
    self isYearStart ifTrue: [self measure: (info source: #census) random: r].
    "the café changes its mind"
    self isMonthStart ifTrue: [| cafe |
      cafe := info source: #cafe.
      cafe isNil ifFalse: [cafe bias: (City clamp: cafe bias + (r between: -3 and: 3) low: -10 high: 10)].
      "the village hears the café; a small town reads its manager's notes instead"
      self tierObject infoStyle == #conversations ifTrue: [self hearsay: r]].
    info deliverAt: week
  ]
  "a source measures now; its reading arrives after its delay"
  measure: aSource random: r [ ^self measure: aSource value: (self truthOf: aSource indicator) random: r ]
  measure: aSource value: seen random: r [
    | truth w v chain masker reading last |
    aSource isNil ifTrue: [^nil].
    truth := self truthOf: aSource indicator.
    chain := self reportersOf: aSource.
    chain isNil ifTrue: [^nil].
    w := aSource width.
    chain isEmpty ifFalse: [w := w * (150 - chain first competence) // 100 max: aSource width // 2].
    "under censorship every reading widens (step 13)"
    (self hasFlag: #censorship) ifTrue: [w := w * 2 + 4].
    v := seen + aSource bias + (w = 0 ifTrue: [0] ifFalse: [r between: w // -2 and: w // 2]).
    "a disloyal link on the way up hides bad news: it repeats the last good word"
    masker := chain detect: [:p | p isDisloyal and: [p isExposed not]] ifNone: [nil].
    "under censorship what comes up is what protects the one who speaks"
    (masker isNil and: [(self hasFlag: #censorship) and: [chain notEmpty]]) ifTrue: [masker := chain first].
    (masker notNil and: [truth < (CityInfo badBelowOf: aSource indicator)]) ifTrue: [
      last := info lastOf: aSource key about: aSource indicator before: week.
      v := (last isNil or: [last value < (CityInfo badBelowOf: aSource indicator)])
        ifTrue: [CityInfo badBelowOf: aSource indicator]
        ifFalse: [last value].
      self hide: aSource indicator by: (self roleOf: masker)].
    (#(#population #pupils #roads) includes: aSource indicator) ifTrue: [v := v max: 0].
    reading := CityReading indicator: aSource indicator source: aSource key measured: week
      received: week + (options delay: aSource delay) value: v width: w truth: truth.
    info expect: reading.
    ^reading
  ]
  "the people a source's report goes through, from the reporter up to the mayor (nil: nobody
   holds the reporting post, so no report)"
  reportersOf: aSource [
    | chain role post guard |
    chain := OrderedCollection new.
    role := aSource post.
    guard := 0.
    [role notNil and: [role ~~ #mayor and: [guard < 10]]] whileTrue: [
      post := self post: role.
      post isNil ifTrue: [^chain isEmpty ifTrue: [nil] ifFalse: [chain]].
      post isVacant
        ifTrue: [chain isEmpty ifTrue: [^nil]]
        ifFalse: [chain add: (self person: post holder)].
      role := post reportsTo.
      guard := guard + 1].
    ^chain
  ]
  roleOf: aPerson [ ^(posts detect: [:p | p holder = aPerson id] ifNone: [nil]) ifNil: [#none] ifNotNil: [:p | p role] ]
  "at the café: a topic said to go badly; about a third of it is wrong"
  hearsay: r [
    | worst topic isTrue |
    (r chance: 500) ifFalse: [^self].
    worst := City topics first.
    City topics do: [:t | (self opinionOn: t) < (self opinionOn: worst) ifTrue: [worst := t]].
    isTrue := r chance: 650.
    topic := isTrue ifTrue: [worst] ifFalse: [r pick: (City topics reject: [:t | t == worst])].
    info hear: (CityRumour week: week topic: topic true: isTrue).
    self note: #'city.note.hearsay' args: {#topic. CityText at: ('city.topic.' , topic) asSymbol}
  ]
  "--- the player looks for himself"
  "meeting a group: what it thinks, at once, as if it were the whole village"
  meet: aSegment [
    (City segments includes: aSegment) ifFalse: [^#refused].
    self measure: (info source: #meeting) value: (self approvalOf: aSegment) random: (self random: #information).
    self opinion: #living by: 2 for: {aSegment}.
    self note: #'city.note.met' args: {#group. CityText at: ('city.segment.' , aSegment) asSymbol}.
    ^#ok
  ]
  approvalOf: aSegment [
    | n sum |
    n := 0. sum := 0.
    cohorts do: [:c | (c segment == aSegment and: [c band ~~ #young]) ifTrue: [n := n + c size. sum := sum + (c size * c approval)]].
    ^n = 0 ifTrue: [0] ifFalse: [sum // n]
  ]
  "a field visit: the roads as they are, and what was hidden about them"
  visit: aDistrict [
    (districts anySatisfy: [:d | d id = aDistrict]) ifFalse: [^#refused].
    self measure: (info source: #visit) random: (self random: #information).
    info deliverAt: week.
    self note: #'city.note.visited' args: {#district. (districts detect: [:d | d id = aDistrict]) name}.
    self reveal: #roads how: #visit.
    ^#ok
  ]
  "an audit costs money and time, tells the truth, and humiliates the audited service"
  audit: anIndicator [
    | src reading p |
    (CityInfo indicators includes: anIndicator) ifFalse: [^#refused].
    budget cash < self class auditCost ifTrue: [^#refused].
    budget addCash: self class auditCost negated.
    budget addYtd: #expenses amount: self class auditCost.
    src := info source: #audit.
    reading := CityReading indicator: anIndicator source: #audit measured: week received: week + (options delay: src delay)
      value: (self truthOf: anIndicator) width: 0 truth: (self truthOf: anIndicator).
    info expect: reading.
    (info sources select: [:s | s indicator == anIndicator and: [s post notNil]]) do: [:s |
      p := self holderOf: s post.
      p isNil ifFalse: [p loyalty: p loyalty - 10]].
    scheduled add: {reading received. #reveal. anIndicator}.
    self note: #'city.note.audit' args: {#indicator. CityText at: ('city.indicatorOf.' , anIndicator) asSymbol. #weeks. reading received - week}.
    ^#ok
  ]
]

City extend [ City class >> auditCost [ ^3000 ] ]

"--- after the game: what was seen beside what was true"
Object subclass: CityReplay [
  | city |
  CityReplay class >> of: aCity [ ^self new setCity: aCity ]
  setCity: aCity [ city := aCity ]
  "readings whose value was notably off the truth, in the order they arrived"
  gaps [
    | all |
    all := OrderedCollection new.
    CityInfo indicators do: [:i | (city info history: i) do: [:r | r isNotableGap ifTrue: [all add: r]]].
    ^(all asArray sort: [:a :b | a received < b received or: [a received = b received and: [a indicator <= b indicator]]])
  ]
  falseRumours [ ^city info rumours reject: [:r | r isTrue] ]
  hiddenFacts [ ^city facts ]
  "{readings. notable gaps. largest error} per indicator"
  summary [
    ^CityInfo indicators collect: [:i | | h |
      h := city info history: i.
      {i. h size. (h select: [:r | r isNotableGap]) size. h inject: 0 into: [:m :r | m max: r error abs]}]
  ]
]

"requires: Array City CityError CityObject CityText Dictionary Object OrderedCollection"
