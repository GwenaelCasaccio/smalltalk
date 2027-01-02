"City Hall (epic #734), step 11: events as data and mods.
 A mod is a JSON text, never code: nothing of it runs. It brings events, adviser lines and drawings,
 read by CityMod with a bound on every size and count, and any fault raises CityModError only.
 - Events: a weight, a cooldown, a deadline, a topic, conditions and up to four options. Conditions
   read only what the mayor perceives: the latest reading of an indicator (never the truth), the
   weeks played, and the mod's own flags. Effects come from a closed vocabulary (fx): cash, opinion,
   relation, service, the mod's own flags, a chain to another event of the same mod, scandal risk;
   each with bounded amounts. Keys and flags are prefixed with the mod's name, so a mod can neither
   replace an event of the game nor touch its flags.
 - Advisers: lines on a topic under the same perceived conditions.
 - Drawings: scenes of lines, polylines, circles, rectangles and texts, with bounded size, point
   count and group depth (99-cityhalldraw.st turns them into VecScenes).
 A game's mods are part of its options, so a saved game and its replay carry them.
 CityAdviser gives the scripted lines (the game's and the mods'); the dialogue with a language model
 is in the tool (99-cityhallui.st), only when the player enables it."

CityError subclass: CityModError [ ]

"an event from a mod: perceived conditions, fx effects"
CityEventDef subclass: CityModEventDef [
  validate [
    (conditions isArray and: [conditions allSatisfy: [:c | CityEffects check: c against: CityMod conditionKinds]])
      ifFalse: [^CityModError signal: 'mod: bad condition in ' , key].
    (options isArray and: [options notEmpty and: [options size <= 4]]) ifFalse: [^CityModError signal: 'mod: bad options in ' , key].
    options do: [:o | ((o at: 2) allSatisfy: [:e | CityEffects check: e against: CityMod fxKinds]) ifFalse: [^CityModError signal: 'mod: bad effect in ' , key]]
  ]
  conditionsHold: aCity [ ^conditions allSatisfy: [:c | CityMod holds: c in: aCity] ]
]

Object subclass: CityMod [
  | name events advisers drawings texts |
  CityMod class >> maxChars [ ^65536 ]
  CityMod class >> maxEvents [ ^30 ]
  CityMod class >> maxAdvisers [ ^30 ]
  CityMod class >> maxDrawings [ ^10 ]
  CityMod class >> maxShapes [ ^200 ]
  CityMod class >> maxPoints [ ^500 ]
  CityMod class >> maxDepth [ ^3 ]
  CityMod class >> maxText [ ^300 ]
  "perceived conditions only"
  CityMod class >> conditionKinds [ ^#(#(#seenBelow #sym #int) #(#seenAbove #sym #int) #(#after #int) #(#flag #sym) #(#noFlag #sym)) ]
  "the closed fx vocabulary"
  CityMod class >> fxKinds [
    ^#(#(#cash #int) #(#opinion #sym #int #segs) #(#relation #sym #int) #(#service #sym #int) #(#flag #sym) #(#unflag #sym)
       #(#chain #sym #int) #(#risk #int))
  ]
  CityMod class >> holds: c in: city [
    | k r |
    k := c first.
    (k == #seenBelow or: [k == #seenAbove]) ifTrue: [
      r := city info latest: (c at: 2).
      r isNil ifTrue: [^false].
      ^k == #seenBelow ifTrue: [r value < (c at: 3)] ifFalse: [r value > (c at: 3)]].
    k == #after ifTrue: [^city week >= (c at: 2)].
    k == #flag ifTrue: [^city hasFlag: (c at: 2)].
    k == #noFlag ifTrue: [^(city hasFlag: (c at: 2)) not].
    ^false
  ]
  "--- reading a mod (untrusted text)"
  CityMod class >> fromJson: aString [
    | d |
    (aString isString and: [aString size <= self maxChars]) ifFalse: [^CityModError signal: 'mod: text too long'].
    d := [Json parse: aString] on: Error do: [:e | ^CityModError signal: 'mod: not JSON'].
    ^self new setFrom: d
  ]
  setFrom: d [
    (d isKindOf: Dictionary) ifFalse: [^CityModError signal: 'mod: an object expected'].
    name := self word: (d at: 'name' ifAbsent: [nil]) max: 20.
    texts := OrderedCollection new.
    events := (self list: (d at: 'events' ifAbsent: [#()]) max: CityMod maxEvents) collect: [:e | self event: e].
    advisers := (self list: (d at: 'advisers' ifAbsent: [#()]) max: CityMod maxAdvisers) collect: [:a | self adviser: a].
    drawings := (self list: (d at: 'drawings' ifAbsent: [#()]) max: CityMod maxDrawings) collect: [:x | self drawing: x].
    "a chain reaches only an event of this mod"
    events do: [:e | e options do: [:o | (o at: 2) do: [:fx |
      (fx first == #chain and: [(events anySatisfy: [:x | x key == (fx at: 2)]) not]) ifTrue: [^CityModError signal: 'mod: chain outside the mod']]]].
    ^self
  ]
  name [ ^name ]
  events [ ^events ]
  advisers [ ^advisers ]
  drawings [ ^drawings ]
  "{key. english. french}"
  texts [ ^texts ]
  registerTexts [ CityText register: texts ]
  prefixed: aString [ ^('mod_' , name , '_' , aString) asSymbol ]
  "--- checked pieces"
  word: x max: n [
    (x isString and: [x notEmpty and: [x size <= n and: [x allSatisfy: [:ch | ch isLetter or: [ch isDigit]]]]]) ifFalse: [^CityModError signal: 'mod: bad name'].
    ^x
  ]
  list: x max: n [
    (x isArray or: [x isKindOf: OrderedCollection]) ifFalse: [^CityModError signal: 'mod: a list expected'].
    x size > n ifTrue: [^CityModError signal: 'mod: too many entries'].
    ^x asArray
  ]
  int: x min: lo max: hi [
    (x isInteger and: [x between: lo and: hi]) ifFalse: [^CityModError signal: 'mod: number out of range'].
    ^x
  ]
  text: x [
    (x isString and: [x size <= CityMod maxText]) ifFalse: [^CityModError signal: 'mod: bad text'].
    ^x
  ]
  "{fr. en} texts under aKey"
  texts: x key: aKey [
    (x isKindOf: Dictionary) ifFalse: [^CityModError signal: 'mod: texts expected'].
    texts add: {aKey. self text: (x at: 'en' ifAbsent: [nil]). self text: (x at: 'fr' ifAbsent: [nil])}
  ]
  member: x of: aCollection [
    | s |
    x isString ifFalse: [^CityModError signal: 'mod: a word expected'].
    s := aCollection detect: [:k | k asString = x] ifNone: [^CityModError signal: 'mod: unknown word ' , (x copyFrom: 1 to: (x size min: 20))].
    ^s asSymbol
  ]
  conditions: x [
    ^(self list: x max: 6) collect: [:c | | l k |
      l := self list: c max: 4.
      l isEmpty ifTrue: [^CityModError signal: 'mod: empty condition'].
      k := self member: l first of: #('seenBelow' 'seenAbove' 'after' 'flag' 'noFlag').
      (k == #seenBelow or: [k == #seenAbove])
        ifTrue: [l size = 3 ifFalse: [^CityModError signal: 'mod: bad condition'].
          {k. self member: (l at: 2) of: CityInfo indicators. self int: (l at: 3) min: -1000000000 max: 1000000000}]
        ifFalse: [k == #after
          ifTrue: [l size = 2 ifFalse: [^CityModError signal: 'mod: bad condition']. {k. self int: (l at: 2) min: 0 max: 2000}]
          ifFalse: [l size = 2 ifFalse: [^CityModError signal: 'mod: bad condition']. {k. self prefixed: (self word: (l at: 2) max: 20)}]]]
  ]
  effect: x [
    | l k |
    l := self list: x max: 5.
    l isEmpty ifTrue: [^CityModError signal: 'mod: empty effect'].
    k := self member: l first of: #('cash' 'opinion' 'relation' 'service' 'flag' 'unflag' 'chain' 'risk').
    k == #cash ifTrue: [l size = 2 ifFalse: [^CityModError signal: 'mod: bad effect']. ^{k. self int: (l at: 2) min: -1000000 max: 1000000}].
    k == #opinion ifTrue: [l size = 3 ifFalse: [^CityModError signal: 'mod: bad effect'].
      ^{k. self member: (l at: 2) of: City topics. self int: (l at: 3) min: -20 max: 20. #all}].
    k == #relation ifTrue: [l size = 3 ifFalse: [^CityModError signal: 'mod: bad effect'].
      ^{k. self member: (l at: 2) of: #('council' 'opposition' 'all'). self int: (l at: 3) min: -20 max: 20}].
    k == #service ifTrue: [l size = 3 ifFalse: [^CityModError signal: 'mod: bad effect'].
      ^{k. self member: (l at: 2) of: #('school' 'roads' 'buildings' 'health' 'commerce' 'leisure' 'cleanliness'). self int: (l at: 3) min: -20 max: 20}].
    (k == #flag or: [k == #unflag]) ifTrue: [l size = 2 ifFalse: [^CityModError signal: 'mod: bad effect']. ^{k. self prefixed: (self word: (l at: 2) max: 20)}].
    k == #chain ifTrue: [l size = 3 ifFalse: [^CityModError signal: 'mod: bad effect'].
      ^{k. self prefixed: (self word: (l at: 2) max: 20). self int: (l at: 3) min: 1 max: 52}].
    l size = 2 ifFalse: [^CityModError signal: 'mod: bad effect'].
    ^{k. self int: (l at: 2) min: 0 max: 50}
  ]
  event: x [
    | key opts options default |
    (x isKindOf: Dictionary) ifFalse: [^CityModError signal: 'mod: an event object expected'].
    key := self prefixed: (self word: (x at: 'key' ifAbsent: [nil]) max: 20).
    (events notNil and: [events anySatisfy: [:e | e key == key]]) ifTrue: [^CityModError signal: 'mod: duplicate event'].
    self texts: (x at: 'title' ifAbsent: [nil]) key: ('city.ev.' , key , '.title') asSymbol.
    self texts: (x at: 'brief' ifAbsent: [nil]) key: ('city.ev.' , key , '.brief') asSymbol.
    opts := self list: (x at: 'options' ifAbsent: [nil]) max: 4.
    opts isEmpty ifTrue: [^CityModError signal: 'mod: an event needs options'].
    options := opts collect: [:o | | ok |
      (o isKindOf: Dictionary) ifFalse: [^CityModError signal: 'mod: an option object expected'].
      ok := (self word: (o at: 'key' ifAbsent: [nil]) max: 20) asSymbol.
      self texts: (o at: 'label' ifAbsent: [nil]) key: ('city.ev.' , key , '.' , ok) asSymbol.
      {ok. ((self list: (o at: 'fx' ifAbsent: [#()]) max: 6) collect: [:e | self effect: e])}].
    (options collect: [:o | o first]) asSet size = options size ifFalse: [^CityModError signal: 'mod: duplicate option'].
    default := options first first.
    ^CityModEventDef new
      setKey: key weight: (self int: (x at: 'weight' ifAbsent: [10]) min: 0 max: 1000) cooldown: (self int: (x at: 'cooldown' ifAbsent: [52]) min: 0 max: 10000)
      deadline: (self int: (x at: 'deadline' ifAbsent: [4]) min: 1 max: 52) topic: (self member: (x at: 'topic' ifAbsent: [nil]) of: City topics)
      default: default conditions: (self conditions: (x at: 'when' ifAbsent: [#()])) options: options asArray
  ]
  "{topic. conditions. key}"
  adviser: x [
    | key |
    (x isKindOf: Dictionary) ifFalse: [^CityModError signal: 'mod: an adviser object expected'].
    key := ('city.adviser.' , name , '.' , (advisers isNil ifTrue: [0] ifFalse: [advisers size]) printString , '.' , texts size printString) asSymbol.
    self texts: (x at: 'line' ifAbsent: [nil]) key: key.
    ^{self member: (x at: 'topic' ifAbsent: [nil]) of: City topics. self conditions: (x at: 'when' ifAbsent: [#()]). key}
  ]
  "a drawing as checked data: {width. height. shapes}, a shape {kind. numbers... } or {#group. shapes}"
  drawing: x [
    | w h count |
    (x isKindOf: Dictionary) ifFalse: [^CityModError signal: 'mod: a drawing object expected'].
    w := self int: (x at: 'width' ifAbsent: [nil]) min: 1 max: 1000.
    h := self int: (x at: 'height' ifAbsent: [nil]) min: 1 max: 1000.
    count := Array with: 0 with: 0.
    ^{w. h. self shapes: (x at: 'shapes' ifAbsent: [nil]) depth: 1 count: count}
  ]
  shapes: x depth: d count: count [
    d > CityMod maxDepth ifTrue: [^CityModError signal: 'mod: groups too deep'].
    ^(self list: x max: CityMod maxShapes) collect: [:s | | l k n colour |
      l := self list: s max: CityMod maxPoints * 2 + 4.
      l isEmpty ifTrue: [^CityModError signal: 'mod: empty shape'].
      count at: 1 put: (count at: 1) + 1.
      (count at: 1) > CityMod maxShapes ifTrue: [^CityModError signal: 'mod: too many shapes'].
      k := self member: l first of: #('line' 'polyline' 'polygon' 'circle' 'rect' 'text' 'group').
      colour := [:v | self int: v min: 0 max: 16rFFFFFF].
      k == #group
        ifTrue: [l size = 2 ifFalse: [^CityModError signal: 'mod: bad group']. {k. self shapes: (l at: 2) depth: d + 1 count: count}]
        ifFalse: [k == #text
          ifTrue: [l size = 5 ifFalse: [^CityModError signal: 'mod: bad text shape'].
            {k. self int: (l at: 2) min: 0 max: 1000. self int: (l at: 3) min: 0 max: 1000. self text: (l at: 4). self int: (l at: 5) min: 1 max: 100}]
          ifFalse: [(k == #polyline or: [k == #polygon])
            ifTrue: [| pts |
              l size = 4 ifFalse: [^CityModError signal: 'mod: bad polyline'].
              pts := self list: (l at: 2) max: CityMod maxPoints * 2.
              (pts size >= 4 and: [pts size even]) ifFalse: [^CityModError signal: 'mod: bad points'].
              count at: 2 put: (count at: 2) + (pts size // 2).
              (count at: 2) > CityMod maxPoints ifTrue: [^CityModError signal: 'mod: too many points'].
              {k. pts collect: [:v | self int: v min: 0 max: 1000]. colour value: (l at: 3). (l at: 4) isNil ifTrue: [nil] ifFalse: [colour value: (l at: 4)]}]
            ifFalse: [
              n := k == #circle ifTrue: [3] ifFalse: [4].
              l size = (n + 3) ifFalse: [^CityModError signal: 'mod: bad shape'].
              {k} , ((2 to: n + 1) collect: [:i | self int: (l at: i) min: 0 max: 1000]) , {colour value: (l at: n + 2). (l at: n + 3) isNil ifTrue: [nil] ifFalse: [colour value: (l at: n + 3)]}]]]]
  ]
]

"the advisers' scripted lines: the game's (data) and the mods'"
Object subclass: CityAdviser [
  "{topic. conditions. key english french}"
  CityAdviser class >> lines [
    ^#(
      #(#school #(#(#seenBelow #pupils 12)) #'city.adviser.schoolLow' 'Below twelve pupils the academy closes a class. Families first.' 'Sous douze élèves, l''académie ferme une classe. Les familles d''abord.')
      #(#living #(#(#seenBelow #approval -10)) #'city.adviser.approvalLow' 'People are unhappy. Meet them before you decide anything big.' 'Les gens sont mécontents. Rencontrez-les avant toute grande décision.')
      #(#living #(#(#seenAbove #approval 20)) #'city.adviser.approvalHigh' 'You have credit with the town. It is the time for the hard reforms.' 'Vous avez du crédit en ville : c''est le moment des réformes difficiles.')
      #(#roads #(#(#seenBelow #roads 40)) #'city.adviser.roadsLow' 'The roads are failing. A repair now costs less than a rebuild later.' 'La voirie lâche. Réparer maintenant coûte moins que refaire plus tard.')
      #(#living #(#(#seenBelow #cash 0)) #'city.adviser.cashLow' 'The treasury is empty. Watch the golden rule.' 'La trésorerie est vide. Attention à la règle d''or.'))
  ]
  CityAdviser class >> registerTexts [ CityText register: (self lines collect: [:l | l copyFrom: 3 to: 5]) ]
  "the lines whose perceived conditions hold, the game's then the mods'"
  CityAdviser class >> linesFor: aCity mods: someMods [
    | out |
    out := OrderedCollection new.
    self lines do: [:l | ((l at: 2) allSatisfy: [:c | CityMod holds: c in: aCity]) ifTrue: [out add: (CityText at: (l at: 3))]].
    someMods do: [:m | m advisers do: [:a | ((a at: 2) allSatisfy: [:c | CityMod holds: c in: aCity]) ifTrue: [out add: (CityText at: (a at: 3))]]].
    ^out
  ]
  "what the adviser knows: the perceived readings only (value, range, week measured); never the truth"
  CityAdviser class >> factsOf: aCity [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: aCity name; nextPutAll: ', '; print: aCity year; nextPutAll: ', week '; print: aCity weekOfYear; nl.
    CityInfo indicators do: [:k | | r |
      r := aCity info latest: k.
      r isNil ifFalse: [s nextPutAll: k; nextPutAll: ': '; print: r value; nextPutAll: ' (between '; print: r low; nextPutAll: ' and '; print: r high;
        nextPutAll: ', measured week '; print: r measured \\ 52 + 1; nextPutAll: ')'; nl]].
    ^s contents
  ]
]

"requires: Array City CityEffects CityError CityEventDef CityInfo CityText Dictionary Error Json Object
  OrderedCollection String WriteStream"
