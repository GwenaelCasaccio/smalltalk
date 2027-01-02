"City Hall (epic #734), step 0: the deterministic engine of a political city-management game.
 - CityRandom: xorshift128 on 32-bit words; a City derives one named stream per subsystem from its
   seed (city random: #events), so a change in one module does not shift the draws of the others.
 - CityObject: base of every model object. Its state is plain data (integers, strings, symbols,
   arrays, ordered collections, dictionaries, other CityObjects): references between model objects
   are ids, never shared pointers, so the state is a tree. CityData turns that tree into literal
   data and back (fields matched by name: a field added later reads as nil, a removed one is
   skipped); reading is bounded and raises only CityError (saves are untrusted bytes).
 - CountryModel: the law in force, as data (term length, council size, thresholds, delays);
   CityOptions: the settings of a game (realism, length, tier, dark times).
 - Decision: the only way a player changes the state; dated in weeks, kept in the city's journal.
   A game is a scenario, a seed, options and its journal: CitySim replay: rebuilds it.
 - City: the state (with the village systems of 99-cityhallmodel.st); fingerprint = SHA-256 of
   the Wire bytes of its data. CitySim>>step advances one week, phases in a fixed order.
 - CitySave: one ObjectDB per game holding the state and its fingerprint."

Error subclass: CityError [ ]

Object subclass: CityRandom [
  | a b c d |
  CityRandom class >> seed: anInteger [ ^self new seed: anInteger ]
  "the stream named aSymbol of a game seeded with anInteger (name folded character by character:
   independent of identity hashes and of the order in which streams are first used)"
  CityRandom class >> seed: anInteger stream: aSymbol [
    | h |
    h := anInteger abs \\ 2147483647.
    aSymbol asString do: [:ch | h := (h * 31 + ch value) \\ 2147483647].
    ^self seed: h
  ]
  seed: anInteger [
    | x next |
    x := anInteger abs \\ 4294967296.
    next := [x := (x * 1103515245 + 12345) \\ 2147483648. x * 2 + (x bitShift: -30) bitAnd: 4294967295].
    a := next value. b := next value. c := next value. d := next value.
    (a bitOr: (b bitOr: (c bitOr: d))) = 0 ifTrue: [a := 1].
    1 to: 8 do: [:i | self nextWord]
  ]
  "32 bits"
  nextWord [
    | t |
    t := a bitXor: ((a bitShift: 11) bitAnd: 4294967295).
    a := b. b := c. c := d.
    d := (d bitXor: (d bitShift: -19)) bitXor: (t bitXor: (t bitShift: -8)).
    ^d
  ]
  "integer in [0, n - 1]"
  below: n [ n <= 1 ifTrue: [^0]. ^self nextWord \\ n ]
  "integer in [low, high]"
  between: low and: high [ ^low + (self below: high - low + 1) ]
  "true with a probability of permille / 1000"
  chance: permille [ ^(self below: 1000) < permille ]
  "n / den rounded up or down at random, so that the mean is exact (integers only)"
  round: n over: den [
    | q r |
    q := n // den. r := n \\ den.
    ^(self below: den) < r ifTrue: [q + 1] ifFalse: [q]
  ]
  pick: aCollection [ ^aCollection isEmpty ifTrue: [nil] ifFalse: [aCollection at: (self below: aCollection size) + 1] ]
  "index chosen in proportion to the (non-negative integer) weights, 0 when they are all zero"
  pickIndex: weights [
    | total r |
    total := weights inject: 0 into: [:s :w | s + (w max: 0)].
    total = 0 ifTrue: [^0].
    r := self below: total.
    1 to: weights size do: [:i |
      r := r - ((weights at: i) max: 0).
      r < 0 ifTrue: [^i]].
    ^weights size
  ]
  "--- data: the four words"
  dataDepth: n [ ^{#r. a. b. c. d} ]
  setWords: anArray [ a := anArray at: 1. b := anArray at: 2. c := anArray at: 3. d := anArray at: 4 ]
]

"data of the model: a tree of literals, the same bytes on every machine"
Object subclass: CityData [
  | items classes |
  CityData class >> maxDepth [ ^48 ]
  CityData class >> maxItems [ ^400000 ]
  CityData class >> encode: anObject [ ^self encode: anObject depth: 0 ]
  CityData class >> encode: x depth: n [
    | r |
    n > self maxDepth ifTrue: [^CityError signal: 'city: data too deep'].
    (x isNil or: [x == true or: [x == false or: [x isInteger]]]) ifTrue: [^x].
    x isSymbol ifTrue: [^x].
    x isString ifTrue: [^x copy].
    (x isKindOf: Fraction) ifTrue: [^{#f. x numerator. x denominator}].
    x isArray ifTrue: [^(Array with: #a) , (x collect: [:e | self encode: e depth: n + 1])].
    (x isKindOf: OrderedCollection) ifTrue: [^(Array with: #l) , (x asArray collect: [:e | self encode: e depth: n + 1])].
    (x isKindOf: Dictionary) ifTrue: [
      r := OrderedCollection with: #d.
      (x keys asArray sort: [:p :q | p printString <= q printString]) do: [:k |
        r add: (self encode: k depth: n + 1); add: (self encode: (x at: k) depth: n + 1)].
      ^r asArray].
    ((x isKindOf: CityObject) or: [x isKindOf: CityRandom]) ifTrue: [^x dataDepth: n].
    ^CityError signal: 'city: not model data: ' , x class name
  ]
  "a 30-bit mark of the same tree, without building its data: cheap enough for every week of a shared
   game (the fingerprint costs about thirty times more); h: the mark so far"
  CityData class >> markOf: anObject [ ^self new fold: anObject into: 1 ]
  fold: x into: h [
    | r |
    x isInteger ifTrue: [^h * 31 + x bitAnd: 1073741823].
    x isNil ifTrue: [^h * 31 + 7 bitAnd: 1073741823].
    x == true ifTrue: [^h * 31 + 11 bitAnd: 1073741823].
    x == false ifTrue: [^h * 31 + 13 bitAnd: 1073741823].
    x isString ifTrue: [^h * 31 + x hash bitAnd: 1073741823].
    (x isKindOf: CityObject) ifTrue: [
      r := h.
      (self stateFieldsOf: x class) do: [:i | r := self fold: (x instVarAt: i) into: r].
      ^r].
    (x isArray or: [x isKindOf: OrderedCollection]) ifTrue: [
      r := h * 31 + x size bitAnd: 1073741823.
      1 to: x size do: [:i | r := self fold: (x at: i) into: r].
      ^r].
    "no order among the keys"
    (x isKindOf: Dictionary) ifTrue: [
      r := x size.
      x keysAndValuesDo: [:k :v | r := r + (self fold: v into: (self fold: k into: 17)) bitAnd: 1073741823].
      ^h * 31 + r bitAnd: 1073741823].
    ^self fold: (CityData encode: x) into: h
  ]
  "indices of the fields that are state, kept by class for one walk"
  stateFieldsOf: aClass [
    classes isNil ifTrue: [classes := IdentityDictionary new].
    ^classes at: aClass ifAbsentPut: [| names |
      names := aClass allInstVarNames.
      ((1 to: names size) reject: [:i | aClass transientFields includes: (names at: i) asSymbol]) asArray]
  ]
  "--- reading (untrusted): a fresh reader per call counts the items"
  CityData class >> decode: anObject [ ^self new decode: anObject depth: 0 ]
  decode: x depth: n [
    | tag |
    items := (items ifNil: [0]) + 1.
    items > self class maxItems ifTrue: [^CityError signal: 'city: too much data'].
    n > self class maxDepth ifTrue: [^CityError signal: 'city: data too deep'].
    (x isNil or: [x == true or: [x == false or: [x isInteger]]]) ifTrue: [^x].
    x isSymbol ifTrue: [^x].
    x isString ifTrue: [^x copy].
    (x isArray and: [x notEmpty]) ifFalse: [^CityError signal: 'city: bad data'].
    tag := x first.
    tag == #a ifTrue: [^(2 to: x size) asArray collect: [:i | self decode: (x at: i) depth: n + 1]].
    tag == #l ifTrue: [| r | r := OrderedCollection new. 2 to: x size do: [:i | r add: (self decode: (x at: i) depth: n + 1)]. ^r].
    tag == #d ifTrue: [| r |
      x size odd ifFalse: [^CityError signal: 'city: bad dictionary data'].
      r := Dictionary new.
      2 to: x size by: 2 do: [:i | r at: (self decode: (x at: i) depth: n + 1) put: (self decode: (x at: i + 1) depth: n + 1)].
      ^r].
    tag == #f ifTrue: [
      (x size = 3 and: [(x at: 2) isInteger and: [(x at: 3) isInteger and: [(x at: 3) > 0]]]) ifFalse: [^CityError signal: 'city: bad fraction'].
      ^(x at: 2) / (x at: 3)].
    tag == #r ifTrue: [
      (x size = 5 and: [(2 to: 5) allSatisfy: [:i | (x at: i) isInteger and: [(x at: i) between: 0 and: 4294967295]]])
        ifFalse: [^CityError signal: 'city: bad random state'].
      ((2 to: 5) allSatisfy: [:i | (x at: i) = 0]) ifTrue: [^CityError signal: 'city: bad random state'].
      ^CityRandom new setWords: (x copyFrom: 2 to: 5)].
    tag == #o ifTrue: [^self decodeObject: x depth: n].
    ^CityError signal: 'city: bad data tag'
  ]
  classNamed: aString [
    | cls |
    aString isString ifFalse: [^CityError signal: 'city: bad class name'].
    classes isNil ifTrue: [
      classes := Dictionary new.
      CityObject allSubclasses do: [:k | classes at: k name asString put: k]].
    cls := classes at: aString asString ifAbsent: [nil].
    cls isNil ifTrue: [^CityError signal: 'city: unknown model class ' , (aString asString copyFrom: 1 to: (aString size min: 40))].
    ^cls
  ]
  decodeObject: x depth: n [
    | cls obj names |
    (x size >= 2 and: [x size even]) ifFalse: [^CityError signal: 'city: bad object data'].
    cls := self classNamed: (x at: 2).
    obj := cls basicNew.
    names := cls allInstVarNames.
    3 to: x size by: 2 do: [:i | | k |
      (x at: i) isString ifFalse: [^CityError signal: 'city: bad field name'].
      k := names indexOf: (x at: i) asString.
      k > 0 ifTrue: [obj instVarAt: k put: (self decode: (x at: i + 1) depth: n + 1)]].
    obj dataLoaded.
    ^obj
  ]
]

Object subclass: CityObject [
  "fields that are caches, not state"
  CityObject class >> transientFields [ ^#() ]
  CityObject class >> fromData: anArray [
    | o |
    o := [CityData decode: anArray] on: Error do: [:e |
      (e isKindOf: CityError) ifTrue: [e pass].
      ^CityError signal: 'city: bad data (' , e class name , ')'].
    (o isKindOf: self) ifFalse: [^CityError signal: 'city: data of another class'].
    ^o
  ]
  asData [ ^CityData encode: self ]
  dataDepth: n [
    | r names skip |
    r := OrderedCollection new.
    r add: #o; add: self class name asString.
    names := self class allInstVarNames.
    skip := self class transientFields.
    1 to: names size do: [:i |
      (skip includes: (names at: i) asSymbol) ifFalse: [
        r add: (names at: i) asString; add: (CityData encode: (self instVarAt: i) depth: n + 1)]].
    ^r asArray
  ]
  "after reading: fill what an older save lacks, check what the code relies on (CityError)"
  dataLoaded [ ]
  check: aBoolean [ aBoolean == true ifFalse: [^CityError signal: 'city: bad ' , self class name , ' data'] ]
]

"the law in force, as data: a generic fictional country by default (question 1 of the plan);
 other countries are other instances"
CityObject subclass: CountryModel [
  | name termYears seatTable listVoteFrom budgetDeadlineWeek goldenRule grantPerInhabitant grantBase
    maxRates loanRateBp cabinetStep socialHousingFrom socialHousingPct socialPenalty rules |
  CountryModel class >> generic [ ^self new setGeneric ]
  setGeneric [
    name := 'generic'.
    termYears := 6.
    "council size by population: {below. seats}"
    seatTable := #(#(100 7) #(500 11) #(1500 15) #(2500 19) #(3500 23) #(5000 27) #(10000 29) #(20000 33)
      #(30000 35) #(40000 39) #(50000 43) #(60000 45) #(80000 49) #(100000 53) #(150000 55) #(200000 59)).
    listVoteFrom := 1000.
    "the budget is voted by this week (mid-April), else the State settles it"
    budgetDeadlineWeek := 15.
    goldenRule := true.
    grantPerInhabitant := 190.
    grantBase := 40000.
    "ceilings of the tax rates, in basis points"
    maxRates := Dictionary new.
    maxRates at: #property put: 6000; at: #secondHomes put: 6000; at: #business put: 5000.
    loanRateBp := 400.
    "one cabinet collaborator per 20 000 inhabitants started (one below 20 000)"
    cabinetStep := 20000.
    "social housing: a share of the homes above a population, or a yearly penalty per missing home"
    socialHousingFrom := 3500.
    socialHousingPct := 20.
    socialPenalty := 400
  ]
  dataLoaded [ self check: (termYears isInteger and: [(termYears between: 1 and: 10) and: [seatTable isArray]]) ]
  name [ ^name ]
  termYears [ ^termYears ]
  termWeeks [ ^termYears * 52 ]
  seatsFor: population [
    seatTable do: [:p | population < (p at: 1) ifTrue: [^p at: 2]].
    ^69
  ]
  "list vote with a majority bonus from this population on; panachage below"
  usesListVote: population [ ^population >= listVoteFrom ]
  budgetDeadlineWeek [ ^budgetDeadlineWeek ]
  goldenRule [ ^goldenRule ]
  grantFor: population [
    | g |
    g := grantBase + (grantPerInhabitant * population).
    (self rule: #grantPct) ifNotNil: [:p | g := g * (100 + p) // 100].
    ((self rule: #ruralGrant) notNil and: [population < 3500]) ifTrue: [g := g * (100 + (self rule: #ruralGrant)) // 100].
    ^g
  ]
  "rules changed by national laws (step 7): nil until a law sets them"
  rule: aKey [ ^rules isNil ifTrue: [nil] ifFalse: [rules at: aKey ifAbsent: [nil]] ]
  rule: aKey put: aValue [ rules isNil ifTrue: [rules := Dictionary new]. rules at: aKey put: aValue ]
  "the version of the country's rules: one more for every law in force"
  version [ ^(self rule: #version) ifNil: [1] ]
  maxRate: aTax [ ^maxRates at: aTax ifAbsent: [0] ]
  loanRateBp [ ^loanRateBp ]
  loanRateBp: bp [ (bp isInteger and: [bp between: 0 and: 3000]) ifFalse: [^CityError signal: 'city: bad rate']. loanRateBp := bp ]
  cabinetFor: population [ ^population // cabinetStep + 1 ]
  termYears: n [ (n isInteger and: [n between: 1 and: 10]) ifFalse: [^CityError signal: 'city: 1 to 10 years']. termYears := n ]
  socialHousingFrom [ ^socialHousingFrom ]
  socialHousingFrom: n [ (n isInteger and: [n >= 0]) ifFalse: [^CityError signal: 'city: bad population']. socialHousingFrom := n ]
  socialHousingPct [ ^socialHousingPct ]
  socialHousingPct: n [ (n isInteger and: [n between: 0 and: 100]) ifFalse: [^CityError signal: 'city: bad share']. socialHousingPct := n ]
  socialPenalty [ ^socialPenalty ]
]

"settings of a game (the plan's open questions, as data)"
CityObject subclass: CityOptions [
  | realism terms startTier darkTimes mods profile |
  CityOptions class >> default [ ^self new setDefault ]
  setDefault [ realism := #faithful. terms := 2. startTier := #village. darkTimes := false ]
  dataLoaded [
    self check: ((#(#faithful #simplified) includes: realism) and: [terms isInteger and: [terms between: 1 and: 6]]).
    self check: ((CityOptions tiers includes: startTier) and: [profile isNil or: [CityOptions profiles includes: profile]]).
    self check: (mods isNil or: [mods isArray and: [mods size <= 8 and: [mods allSatisfy: [:m | m isString]]]])
  ]
  "the JSON texts of the game's mods (step 11): part of the options, so saves and replays carry them"
  mods [ ^mods ifNil: [#()] ]
  addMod: aString [
    CityMod fromJson: aString.
    self mods size >= 8 ifTrue: [^CityModError signal: 'mod: at most eight mods'].
    mods := self mods , {aString}
  ]
  realism [ ^realism ]
  "#faithful (real procedures and delays) or #simplified (delays halved)"
  realism: aSymbol [
    (#(#faithful #simplified) includes: aSymbol) ifFalse: [^CityError signal: 'city: realism is #faithful or #simplified'].
    realism := aSymbol
  ]
  terms [ ^terms ]
  terms: n [ (n isInteger and: [n between: 1 and: 6]) ifFalse: [^CityError signal: 'city: 1 to 6 terms']. terms := n ]
  "the generated town (scenario #sandbox): its size (#any: drawn) and the times it lives in (nil: drawn)"
  CityOptions class >> tiers [ ^#(#any #village #smallTown #midTown #largeCity #metropolis) ]
  CityOptions class >> profiles [ ^#(#calm #troubled #dark) ]
  startTier [ ^startTier ]
  startTier: aSymbol [
    (self class tiers includes: aSymbol) ifFalse: [^CityError signal: 'city: unknown size'].
    startTier := aSymbol
  ]
  profile [ ^profile ]
  profile: aSymbol [
    (aSymbol isNil or: [self class profiles includes: aSymbol]) ifFalse: [^CityError signal: 'city: unknown profile'].
    profile := aSymbol
  ]
  darkTimes [ ^darkTimes ]
  darkTimes: aBoolean [ darkTimes := aBoolean == true ]
  "a procedure delay in weeks under these settings"
  delay: weeks [ ^realism == #simplified ifTrue: [(weeks + 1) // 2 max: 1] ifFalse: [weeks] ]
]

"a player's command: kind, arguments (literals), the week it was given and its number"
CityObject subclass: Decision [
  | seq week kind args |
  "kinds and the classes of their arguments (#int, #sym, #str)"
  Decision class >> signatures [
    ^#(#(#decide #int #sym) #(#setRate #sym #int) #(#setSpending #sym #int) #(#submitBudget)
      #(#borrow #int #int) #(#hire #sym #sym) #(#note #str)
      #(#meet #sym) #(#visit #int) #(#audit #sym)
      #(#recruit #sym #sym #sym) #(#delegate #sym #sym #sym) #(#revoke #sym) #(#dismiss #sym) #(#negotiate #int)
      #(#zoning #sym) #(#socialHousing #int)
      #(#promise #sym) #(#merge #int) #(#bargain #int) #(#respond #int #sym) #(#protect #int) #(#pressConference #sym)
      #(#staffing #int) #(#survey)
      #(#lobby #sym) #(#association #sym) #(#mergerPartner #int) #(#mergerSeats #int) #(#mergerCompetence #sym) #(#mergerTax #int) #(#mergerSign)
      #(#consult #int) #(#director #sym #sym) #(#tram #sym) #(#reconvert #sym)
      #(#directive #sym #sym) #(#centreShare #int) #(#rentControl #sym) #(#metroStrategy #sym) #(#baronDeal #int) #(#crisisCell)
      #(#stance #sym) #(#advice #str #str) #(#refugees #int) #(#shelters) #(#rebuild #sym) #(#justice #sym) #(#oldDebts #sym))
  ]
  "attention slots a decision takes (step 2); setting a rate or a spending line is part of the budget work"
  Decision class >> costs [
    ^#(#(#decide 1) #(#submitBudget 2) #(#borrow 1) #(#hire 1) #(#meet 2) #(#visit 3) #(#audit 1)
      #(#recruit 1) #(#delegate 1) #(#revoke 1) #(#dismiss 1) #(#negotiate 2) #(#zoning 2) #(#socialHousing 1)
      #(#promise 1) #(#merge 1) #(#bargain 1) #(#respond 1) #(#protect 1) #(#pressConference 2)
      #(#staffing 1) #(#survey 1)
      #(#lobby 2) #(#association 1) #(#mergerPartner 1) #(#mergerSeats 1) #(#mergerCompetence 1) #(#mergerTax 1) #(#mergerSign 2)
      #(#consult 1) #(#director 1) #(#tram 2) #(#reconvert 2)
      #(#directive 1) #(#centreShare 2) #(#rentControl 2) #(#metroStrategy 2) #(#baronDeal 1) #(#crisisCell 3)
      #(#stance 2) #(#refugees 1) #(#shelters 1) #(#rebuild 2) #(#justice 2) #(#oldDebts 2))
  ]
  Decision class >> costOf: aKind [ ^(self costs detect: [:c | c first == aKind] ifNone: [#(#none 0)]) at: 2 ]
  cost [ ^self class costOf: kind ]
  Decision class >> kind: aSymbol args: anArray [ ^self new setKind: aSymbol args: anArray ]
  Decision class >> kind: aSymbol [ ^self kind: aSymbol args: #() ]
  "arguments (literals) against a signature {kind. #int, #sym or #str…}; CityError if they do not match"
  Decision class >> check: anArray against: sig [
    (anArray isArray and: [anArray size = (sig size - 1)]) ifFalse: [^CityError signal: 'city: bad arguments for ' , sig first].
    1 to: anArray size do: [:i | | v t |
      v := anArray at: i. t := sig at: i + 1.
      ((t == #int and: [v isInteger and: [v abs < 1000000000000]])
        or: [(t == #sym and: [v isSymbol]) or: [t == #str and: [v isString and: [v isSymbol not and: [v size <= 2000]]]]])
        ifFalse: [^CityError signal: 'city: bad argument ' , i printString , ' for ' , sig first]]
  ]
  setKind: aSymbol args: anArray [
    | sig |
    sig := self class signatures detect: [:s | s first == aSymbol] ifNone: [^CityError signal: 'city: unknown decision ' , aSymbol printString].
    self class check: anArray against: sig.
    kind := aSymbol. args := anArray copy
  ]
  dataLoaded [
    self check: (seq isInteger and: [week isInteger and: [kind isSymbol and: [args isArray]]]).
    self setKind: kind args: args
  ]
  seq [ ^seq ]
  week [ ^week ]
  kind [ ^kind ]
  args [ ^args ]
  arg: i [ ^args at: i ]
  stamp: n week: w [ seq := n. week := w ]
  printOn: aStream [ aStream nextPutAll: 'Decision('; print: week; space; print: kind; space; print: args; nextPut: $) ]
]

"a line of the city's chronicle: week, text key, arguments (name value pairs)"
CityObject subclass: CityNote [
  | week key args |
  CityNote class >> week: w key: aSymbol args: anArray [ ^self new setWeek: w key: aSymbol args: anArray ]
  setWeek: w key: aSymbol args: anArray [ week := w. key := aSymbol. args := anArray ]
  dataLoaded [ self check: (week isInteger and: [key isSymbol and: [args isArray and: [args size even]]]) ]
  week [ ^week ]
  key [ ^key ]
  args [ ^args ]
  associations [
    | r |
    r := OrderedCollection new.
    1 to: args size - 1 by: 2 do: [:i | r add: (args at: i) -> (args at: i + 1)].
    ^r asArray
  ]
  text [ ^CityText at: key with: self associations ]
]

"player-facing text: keys of the I18n catalog (registered by 99-cityhallui.st)"
Object subclass: CityText [
  CityText class >> at: aKey [ ^I18n text: aKey ]
  "texts from data: {key. english. french} triples"
  CityText class >> register: triples [ triples do: [:t | I18n registerMessage: (t at: 1) english: (t at: 2) french: (t at: 3)] ]
  CityText class >> at: aKey with: associations [
    ^[I18n text: aKey arguments: associations] on: TranslationError do: [:e | '[' , aKey , ']']
  ]
]

"the state of a game; the village systems and their methods are in 99-cityhallmodel.st"
CityObject subclass: City [
  | name seed week startYear scenario options country randoms journal applied chronicle status
    nextId districts cohorts people posts council budget loans projects dossiers services flags
    eventLog elections hints scandalRisk outcome scheduled census info facts union tier townPlan media groups campaign promises affairs fear coalition bargained economy nation world opinionCensus metro bySegment peopleIndex voteLines origin |
  "census: population figures computed once per change of the cohorts' sizes, opinionCensus: opinions
   and approval once per change of their opinions (caches, not state)"
  City class >> transientFields [ ^#(#census #opinionCensus #bySegment #peopleIndex) ]
  City class >> seed: anInteger [ ^self new setSeed: anInteger ]
  City class >> maxChronicle [ ^300 ]
  setSeed: anInteger [
    seed := anInteger.
    week := 0.
    startYear := 2026.
    name := 'Ville'.
    scenario := #empty.
    options := CityOptions default.
    country := CountryModel generic.
    randoms := Dictionary new.
    journal := OrderedCollection new.
    applied := 0.
    chronicle := OrderedCollection new.
    status := #running.
    nextId := 1.
    districts := OrderedCollection new. cohorts := OrderedCollection new. people := OrderedCollection new.
    posts := OrderedCollection new. loans := OrderedCollection new. projects := OrderedCollection new.
    dossiers := OrderedCollection new. elections := OrderedCollection new. hints := OrderedCollection new.
    services := Dictionary new. flags := Dictionary new. eventLog := Dictionary new.
    scheduled := OrderedCollection new.
    scandalRisk := 0.
    info := CityInfo new setUp.
    facts := OrderedCollection new.
    union := CityUnion new setUp.
    tier := #village.
    townPlan := CityTownPlan new setUp.
    media := OrderedCollection new.
    self setUpPolitics
  ]
  name [ ^name ]
  name: aString [ name := aString ]
  seed [ ^seed ]
  week [ ^week ]
  scenario [ ^scenario ]
  scenario: aSymbol [ scenario := aSymbol ]
  options [ ^options ]
  options: anOptions [ options := anOptions ]
  country [ ^country ]
  startYear [ ^startYear ]
  startYear: n [ startYear := n ]
  status [ ^status ]
  status: aSymbol [ status := aSymbol ]
  isRunning [ ^status == #running ]
  outcome [ ^outcome ]
  outcome: anObject [ outcome := anObject ]
  journal [ ^journal ]
  applied [ ^applied ]
  applied: n [ applied := n ]
  chronicle [ ^chronicle ]
  "the stream of the subsystem aSymbol (#events #economy #demography #characters #politics)"
  random: aSymbol [ ^randoms at: aSymbol ifAbsent: [randoms at: aSymbol put: (CityRandom seed: seed stream: aSymbol)] ]
  newId [ | n | n := nextId. nextId := nextId + 1. ^n ]
  "--- calendar: 52 weeks a year, week 0 = first week of January of startYear"
  year [ ^startYear + (week // 52) ]
  weekOfYear [ ^week \\ 52 + 1 ]
  monthOf: w [ ^(w \\ 52) * 12 // 52 + 1 ]
  month [ ^self monthOf: week ]
  isMonthStart [ ^week = 0 or: [(self monthOf: week) ~= (self monthOf: week - 1)] ]
  isYearStart [ ^week \\ 52 = 0 ]
  term [ ^week // country termWeeks + 1 ]
  termYear [ ^week \\ country termWeeks // 52 + 1 ]
  advanceWeek [ week := week + 1 ]
  "--- chronicle (bounded)"
  note: aKey [ ^self note: aKey args: #() ]
  note: aKey args: anArray [
    chronicle add: (CityNote week: week key: aKey args: anArray).
    [chronicle size > self class maxChronicle] whileTrue: [chronicle removeFirst].
    ^chronicle last
  ]
  "--- identity of a state"
  fingerprint [ ^Sha256 hexDigestOf: (Wire encode: self asData) ]
  dataLoaded [
    self check: (seed isInteger and: [week isInteger and: [week >= 0 and: [nextId isInteger]]]).
    self check: ((journal isKindOf: OrderedCollection) and: [journal allSatisfy: [:d | d isKindOf: Decision]]).
    self check: ((randoms isKindOf: Dictionary) and: [randoms keys allSatisfy: [:k | k isSymbol and: [(randoms at: k) isKindOf: CityRandom]]]).
    self check: ((options isKindOf: CityOptions) and: [country isKindOf: CountryModel]).
    self check: (applied isInteger and: [applied between: 0 and: journal size]).
    self check: ((info isKindOf: CityInfo) and: [(facts isKindOf: OrderedCollection) and: [union isKindOf: CityUnion]]).
    self check: ((#(#village #smallTown #midTown #largeCity #metropolis) includes: tier) and: [(townPlan isKindOf: CityTownPlan) and: [media isKindOf: OrderedCollection]]).
    self check: (economy isNil or: [economy isKindOf: CityEconomy]).
    self check: (nation isNil or: [nation isKindOf: CityNation]).
    self check: (world isNil or: [world isKindOf: CityWorld]).
    self check: (metro isNil or: [metro isKindOf: CityMetro]).
    self check: (origin isNil or: [origin isKindOf: CityOrigin]).
    self check: (voteLines isNil or: [voteLines isArray and: [voteLines allSatisfy: [:l | l isArray and: [l size = 3]]]]).
    self politicsLoaded
  ]
]

"the engine: a week in a fixed order of phases; the only inputs are Decisions"
Object subclass: CitySim [
  | city catalog mods |
  CitySim class >> on: aCity [ ^self new setCity: aCity ]
  CitySim class >> phases [
    ^#(#decisionsPhase #nationPhase #organizationPhase #economyPhase #demographyPhase #financesPhase
      #politicsPhase #mediaPhase #informationPhase #eventsPhase)
  ]
  "a new game: the scenario named aSymbol with this seed and these options"
  CitySim class >> scenario: aSymbol seed: anInteger options: anOptions [
    | c |
    c := City seed: anInteger.
    c options: anOptions.
    c scenario: aSymbol.
    (CityScenario named: aSymbol) setUp: c.
    c origin recordStart: c.
    ^self on: c
  ]
  CitySim class >> scenario: aSymbol seed: anInteger [ ^self scenario: aSymbol seed: anInteger options: CityOptions default ]
  "the game of aCity replayed from its scenario, seed, options and journal, up to its week"
  CitySim class >> replay: aCity [ ^self replay: aCity until: aCity week ]
  CitySim class >> replay: aCity until: aWeek [
    | sim |
    sim := self scenario: aCity scenario seed: aCity seed options: (CityOptions fromData: aCity options asData).
    sim replayJournal: aCity journal until: aWeek.
    ^sim
  ]
  setCity: aCity [ city := aCity ]
  city [ ^city ]
  "events of the tier (the catalog is content, not state)"
  catalog [
    catalog isNil ifTrue: [
      catalog := CityEventCatalog all.
      self mods do: [:m | m registerTexts. catalog addExtra: m events]].
    ^catalog
  ]
  "the game's mods, read from its options"
  mods [ ^mods ifNil: [mods := city options mods collect: [:t | CityMod fromJson: t]] ]
  "--- inputs: a decision is applied when given, and at the same point of a replay"
  submit: aDecision [
    city isRunning ifFalse: [^CityError signal: 'city: the game is over'].
    aDecision stamp: city journal size + 1 week: city week.
    city journal add: aDecision.
    ^self applyNext
  ]
  submit: aKind args: anArray [ ^self submit: (Decision kind: aKind args: anArray) ]
  applyNext [
    | d |
    d := city journal at: city applied + 1.
    city applied: city applied + 1.
    ^city apply: d sim: self
  ]
  replayJournal: aJournal until: aWeek [
    | i |
    i := 1.
    [i <= aJournal size and: [(aJournal at: i) week < city week]] whileTrue: [i := i + 1].
    [[i <= aJournal size and: [(aJournal at: i) week = city week]] whileTrue: [
       city journal add: (Decision fromData: (aJournal at: i) asData).
       self applyNext.
       i := i + 1].
     city week < aWeek and: [city isRunning]] whileTrue: [self step]
  ]
  "--- time"
  step [
    city isRunning ifFalse: [^self].
    self class phases do: [:p | self perform: p].
    city advanceWeek.
    city afterWeek: self
  ]
  run: n [ n timesRepeat: [self step] ]
  "n weeks played by aBot (it decides before every week)"
  run: n with: aBot [
    n timesRepeat: [
      city isRunning ifTrue: [(aBot decisionsFor: city sim: self) do: [:d | city isRunning ifTrue: [self submit: d]]].
      self step]
  ]
  decisionsPhase [ city scheduledPhase: self ]
  nationPhase [ city isMonthStart ifTrue: [city nationPhase: self] ]
  organizationPhase [ city organizationPhase: self ]
  economyPhase [ city isMonthStart ifTrue: [city economyPhase: self] ]
  demographyPhase [ city isMonthStart ifTrue: [city demographyPhase: self] ]
  financesPhase [ city financesPhase: self ]
  politicsPhase [ city politicsPhase: self ]
  mediaPhase [ city mediaPhase: self ]
  informationPhase [ city informationPhase: self ]
  eventsPhase [ city eventsPhase: self ]
]

"a saved game: one ObjectDB per game (a directory), key #cityhall"
Object subclass: CitySave [
  CitySave class >> formatVersion [ ^1 ]
  CitySave class >> write: aCity to: aDirectory [
    | db fp |
    fp := aCity fingerprint.
    self ensureParentOf: aDirectory.
    db := ObjectDB openUnshared: aDirectory.
    [db transaction: [db at: #cityhall put: {#cityhall. self formatVersion. aCity asData. fp}]]
      ensure: [db close].
    ^fp
  ]
  "creates the missing directories above aPath (the only use of the file system here)"
  CitySave class >> ensureParentOf: aPath [
    | p todo |
    p := Fs dirname: (Fs absolute: aPath).
    todo := OrderedCollection new.
    [p isEmpty or: [p = '/' or: [Fs exists: p]]] whileFalse: [todo addFirst: p. p := Fs dirname: p].
    todo do: [:d | Fs mkdir: d]
  ]
  "the city saved in aDirectory (CityError if the save is missing, damaged or was changed)"
  CitySave class >> read: aDirectory [
    | db rec city |
    db := [ObjectDB read: aDirectory] on: Error do: [:e | ^CityError signal: 'city: no save in ' , aDirectory].
    [rec := [(db includesKey: #cityhall) ifTrue: [db at: #cityhall] ifFalse: [nil]] on: Error do: [:e | nil]] ensure: [db close].
    (rec isArray and: [rec size = 4 and: [rec first == #cityhall and: [(rec at: 2) = self formatVersion]]])
      ifFalse: [^CityError signal: 'city: not a City Hall save'].
    city := City fromData: (rec at: 3).
    city fingerprint = (rec at: 4) ifFalse: [^CityError signal: 'city: save fingerprint mismatch'].
    ^city
  ]
]

"requires: Array CityEconomy CityEventCatalog CityInfo CityMetro CityMod CityModError CityNation CityOrigin
  CityScenario CityTownPlan CityUnion CityWorld Dictionary Error Fraction Fs I18n IdentityDictionary Object
  ObjectDB OrderedCollection Sha256 TranslationError Wire"
