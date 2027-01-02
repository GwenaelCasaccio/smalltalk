"Apprendre (epic #753), step 0: the foundation of an adaptive learning platform.
 - LearnRandom: xorshift128 on 32-bit words; an exercise is drawn from the stream named after its
   generator (LearnRandom seed: n stream: #kind), so its seed alone replays it.
 - Notion: one thing to learn, as verified data: subject, programme level, domain, prerequisites,
   objectives, named misconceptions, representations and a university reading (what the notion
   becomes at university). KnowledgeGraph reads notions from literal data and checks them (closed
   vocabularies, bounded texts, known prerequisites, no cycle, no prerequisite of a later level):
   the data may later come from a language model, so a failure is always a KnowledgeError.
 - Learner: the person (name, audience, level, goal, pace, tastes) and their attempts. LearnerStore
   keeps learners in an ObjectDB directory (the data stays local); a stored learner changes only in
   one of the store's transactions.
 - Item: one exercise (notion, generator kind, seed, statement, expected answer, required form,
   wrong answers that reveal a misconception). Item>>correct: checks an answer with the computer
   algebra of 99-learncas.st: value first, then form, then a known misconception.
 - ExerciseGenerator: makes the Item of a seed; each subclass is one kind of exercise
   (99-learnmaths.st). ExerciseGenerator forKind: finds it, Item>>replay remakes an item.
 - Learner-facing words are I18n keys (French first); the content (notion names, statements) is
   French."

Error subclass: LearnError [ ]
LearnError subclass: KnowledgeError [ ]

Object subclass: LearnRandom [
  | a b c d |
  LearnRandom class >> seed: anInteger [ ^self new seed: anInteger ]
  "the stream named aSymbol for a seed (folded character by character: independent of hashes)"
  LearnRandom class >> seed: anInteger stream: aSymbol [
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
  nextWord [
    | t |
    t := a bitXor: ((a bitShift: 11) bitAnd: 4294967295).
    a := b. b := c. c := d.
    d := (d bitXor: (d bitShift: -19)) bitXor: (t bitXor: (t bitShift: -8)).
    ^d
  ]
  "integer in [low, high]"
  between: low and: high [ high <= low ifTrue: [^low]. ^low + (self nextWord \\ (high - low + 1)) ]
  "integer in [low, high] other than 0"
  nonZeroBetween: low and: high [ | v | [v := self between: low and: high. v = 0] whileTrue. ^v ]
  "a sign: 1 or -1"
  sign [ ^(self nextWord bitAnd: 1) = 0 ifTrue: [1] ifFalse: [-1] ]
  pick: aCollection [ ^aCollection at: (self between: 1 and: aCollection size) ]
]

"--- notions and the knowledge graph"
Object subclass: Notion [
  | id subject level domain name prerequisites objectives misconceptions representations university |
  Notion class >> subjects [ ^#(#maths #physics #chemistry #history) ]
  "in teaching order"
  Notion class >> levels [ ^#(#cp #ce1 #ce2 #cm1 #cm2 #'6e' #'5e' #'4e' #'3e' #'2nde' #'1re' #terminale) ]
  Notion class >> domains [
    ^#(#numbers #algebra #functions #geometry #measures #data #algorithms
       #mechanics #electricity #energy #waves #matter #reactions #periods #sources)
  ]
  Notion class >> representations [ ^#(#symbolic #numeric #graphic #geometric #verbal #table #timeline #map) ]
  Notion class >> maxText [ ^400 ]
  Notion class >> levelRank: aSymbol [ ^self levels indexOf: aSymbol ]
  "#(id 'name' level domain #(prerequisites) #('objective'…) #(#(misconception 'description')…)
     #(representations) 'university reading')"
  Notion class >> fromData: anArray subject: aSubject [ ^self new setData: anArray subject: aSubject ]
  fail: aString [ ^KnowledgeError signal: 'knowledge: ' , (id isSymbol ifTrue: [id , ': '] ifFalse: ['']) , aString ]
  checkText: s max: n [ (s isString and: [s isSymbol not and: [s notEmpty and: [s size <= n]]]) ifFalse: [self fail: 'bad text'] ]
  checkId: s [
    (s isSymbol and: [s size between: 1 and: 48]) ifFalse: [^false].
    ^s allSatisfy: [:ch | ch isLowercase or: [ch isDigit or: [ch = $-]]]
  ]
  checkSymbols: anArray in: allowed [
    anArray isArray ifFalse: [^self fail: 'not a list'].
    anArray do: [:s | (allowed includes: s) ifFalse: [^self fail: 'unknown value ' , s printString]]
  ]
  setData: x subject: aSubject [
    (x isArray and: [x size = 9]) ifFalse: [^self fail: 'a notion has 9 fields'].
    (self checkId: (x at: 1)) ifFalse: [^self fail: 'bad id'].
    id := x at: 1.
    (Notion subjects includes: aSubject) ifFalse: [^self fail: 'unknown subject'].
    subject := aSubject.
    self checkText: (x at: 2) max: 120.
    name := x at: 2.
    (Notion levels includes: (x at: 3)) ifFalse: [^self fail: 'unknown level'].
    level := x at: 3.
    (Notion domains includes: (x at: 4)) ifFalse: [^self fail: 'unknown domain'].
    domain := x at: 4.
    ((x at: 5) isArray and: [(x at: 5) size <= 12 and: [(x at: 5) allSatisfy: [:p | self checkId: p]]]) ifFalse: [^self fail: 'bad prerequisites'].
    ((x at: 5) includes: id) ifTrue: [^self fail: 'its own prerequisite'].
    (x at: 5) asSet size = (x at: 5) size ifFalse: [^self fail: 'repeated prerequisite'].
    prerequisites := (x at: 5) copy.
    ((x at: 6) isArray and: [(x at: 6) size between: 1 and: 10]) ifFalse: [^self fail: 'needs 1 to 10 objectives'].
    (x at: 6) do: [:o | self checkText: o max: 200].
    objectives := (x at: 6) copy.
    ((x at: 7) isArray and: [(x at: 7) size <= 10]) ifFalse: [^self fail: 'bad misconceptions'].
    (x at: 7) do: [:m |
      (m isArray and: [m size = 2 and: [self checkId: m first]]) ifFalse: [^self fail: 'bad misconception'].
      self checkText: m last max: 200].
    ((x at: 7) collect: [:m | m first]) asSet size = (x at: 7) size ifFalse: [^self fail: 'repeated misconception'].
    misconceptions := (x at: 7) collect: [:m | m copy].
    ((x at: 8) isArray and: [(x at: 8) notEmpty]) ifFalse: [^self fail: 'needs a representation'].
    self checkSymbols: (x at: 8) in: Notion representations.
    representations := (x at: 8) copy.
    self checkText: (x at: 9) max: Notion maxText.
    university := x at: 9
  ]
  id [ ^id ]
  subject [ ^subject ]
  level [ ^level ]
  levelRank [ ^Notion levelRank: level ]
  domain [ ^domain ]
  name [ ^name ]
  prerequisites [ ^prerequisites ]
  objectives [ ^objectives ]
  "#(#(id 'description')…)"
  misconceptions [ ^misconceptions ]
  misconceptionIds [ ^misconceptions collect: [:m | m first] ]
  describeMisconception: aSymbol [ misconceptions do: [:m | m first == aSymbol ifTrue: [^m last]]. ^nil ]
  representations [ ^representations ]
  university [ ^university ]
  printOn: aStream [ aStream nextPutAll: 'Notion('; nextPutAll: id; nextPut: $) ]
]

Object subclass: KnowledgeGraph [
  | subject notions order byMisconception |
  KnowledgeGraph class >> maxNotions [ ^2000 ]
  KnowledgeGraph class >> fromData: anArray subject: aSubject [ ^self new setData: anArray subject: aSubject ]
  "the notions of the maths programme (99-learnmaths.st)"
  KnowledgeGraph class >> maths [ ^self fromData: MathsCatalog notions subject: #maths ]
  setData: anArray subject: aSubject [
    | list |
    (anArray isArray and: [anArray size <= KnowledgeGraph maxNotions]) ifFalse: [^KnowledgeError signal: 'knowledge: bad notion list'].
    subject := aSubject.
    notions := Dictionary new. byMisconception := Dictionary new.
    list := anArray collect: [:x | Notion fromData: x subject: aSubject].
    list do: [:n |
      (notions includesKey: n id) ifTrue: [^KnowledgeError signal: 'knowledge: ' , n id , ': repeated notion'].
      notions at: n id put: n].
    list inject: Set new into: [:seen :n |
      n misconceptionIds do: [:m |
        (seen includes: m) ifTrue: [^KnowledgeError signal: 'knowledge: ' , n id , ': misconception named twice in the graph ' , m].
        seen add: m. byMisconception at: m put: n].
      seen].
    list do: [:n |
      n prerequisites do: [:p | | q |
        q := notions at: p ifAbsent: [^KnowledgeError signal: 'knowledge: ' , n id , ': unknown prerequisite ' , p].
        q levelRank > n levelRank ifTrue: [^KnowledgeError signal: 'knowledge: ' , n id , ': prerequisite of a later level ' , p]]].
    order := self topologicalOrder: list
  ]
  "prerequisites before the notions that need them, otherwise in the order of the data; a cycle
   is a KnowledgeError"
  topologicalOrder: list [
    | state out visit |
    state := Dictionary new. out := OrderedCollection new.
    visit := nil.
    visit := [:n :depth |
      (state at: n id ifAbsent: [nil]) == #done ifFalse: [
        (state at: n id ifAbsent: [nil]) == #active ifTrue: [^KnowledgeError signal: 'knowledge: ' , n id , ': cycle of prerequisites'].
        depth > KnowledgeGraph maxNotions ifTrue: [^KnowledgeError signal: 'knowledge: too deep'].
        state at: n id put: #active.
        n prerequisites do: [:p | visit value: (notions at: p) value: depth + 1].
        state at: n id put: #done.
        out add: n]].
    list do: [:n | visit value: n value: 0].
    ^out asArray
  ]
  subject [ ^subject ]
  size [ ^notions size ]
  "notions, prerequisites first"
  notions [ ^order ]
  ids [ ^order collect: [:n | n id] ]
  includes: anId [ ^notions includesKey: anId ]
  at: anId [ ^notions at: anId ifAbsent: [LearnError signal: 'learn: unknown notion ' , anId printString] ]
  at: anId ifAbsent: aBlock [ ^notions at: anId ifAbsent: aBlock ]
  prerequisitesOf: anId [ ^(self at: anId) prerequisites collect: [:p | notions at: p] ]
  "every notion anId depends on, nearest first"
  allPrerequisitesOf: anId [
    | seen out queue |
    seen := Set new. out := OrderedCollection new.
    queue := OrderedCollection withAll: (self at: anId) prerequisites.
    [queue isEmpty] whileFalse: [| p |
      p := queue removeFirst.
      (seen includes: p) ifFalse: [
        seen add: p. out add: (notions at: p).
        queue addAll: (notions at: p) prerequisites]].
    ^out asArray
  ]
  dependentsOf: anId [ ^order select: [:n | n prerequisites includes: anId] ]
  atLevel: aLevel [ ^order select: [:n | n level == aLevel] ]
  inDomain: aDomain [ ^order select: [:n | n domain == aDomain] ]
  "the notion of a misconception, or nil"
  notionOfMisconception: aSymbol [ ^byMisconception at: aSymbol ifAbsent: [nil] ]
]

"--- learners, kept in an ObjectDB"
Object subclass: Attempt [
  | notion kind seed response verdict misconception time |
  Attempt class >> item: anItem response: aString verdict: aVerdict time: anInteger [
    ^self new setItem: anItem response: aString verdict: aVerdict time: anInteger
  ]
  setItem: anItem response: aString verdict: aVerdict time: anInteger [
    notion := anItem notion. kind := anItem kind. seed := anItem seed.
    response := aString copyFrom: 1 to: (aString size min: Cas maxInput).
    verdict := aVerdict verdict. misconception := aVerdict misconception.
    time := anInteger
  ]
  notion [ ^notion ]
  kind [ ^kind ]
  seed [ ^seed ]
  response [ ^response ]
  verdict [ ^verdict ]
  isCorrect [ ^verdict == #correct ]
  misconception [ ^misconception ]
  time [ ^time ]
]

Object subclass: Learner [
  | id name audience level goal minutesPerSession tastes attempts model |
  "who learns (question 1 of the plan: every audience, the language model adapts to the person)"
  Learner class >> audiences [ ^#(#child #teen #adult #student #teacher) ]
  "the programme, a university reading of it, or plain curiosity"
  Learner class >> goals [ ^#(#programme #university #curiosity #exam) ]
  Learner class >> id: anId name: aString [ ^self new setId: anId name: aString ]
  setId: anId name: aString [
    (anId isString and: [anId notEmpty and: [anId size <= 64]]) ifFalse: [^LearnError signal: 'learn: bad learner id'].
    (aString isString and: [aString size <= 80]) ifFalse: [^LearnError signal: 'learn: bad learner name'].
    id := anId asString. name := aString asString.
    audience := #adult. level := #'4e'. goal := #programme. minutesPerSession := 15.
    tastes := OrderedCollection new. attempts := OrderedCollection new.
    model := LearnerModel new
  ]
  id [ ^id ]
  name [ ^name ]
  audience [ ^audience ]
  audience: aSymbol [ (Learner audiences includes: aSymbol) ifFalse: [^LearnError signal: 'learn: unknown audience']. audience := aSymbol ]
  level [ ^level ]
  level: aSymbol [ (Notion levels includes: aSymbol) ifFalse: [^LearnError signal: 'learn: unknown level']. level := aSymbol ]
  goal [ ^goal ]
  goal: aSymbol [ (Learner goals includes: aSymbol) ifFalse: [^LearnError signal: 'learn: unknown goal']. goal := aSymbol ]
  minutesPerSession [ ^minutesPerSession ]
  minutesPerSession: n [ (n isInteger and: [n between: 3 and: 120]) ifFalse: [^LearnError signal: 'learn: bad session length']. minutesPerSession := n ]
  tastes [ ^tastes ]
  addTaste: aString [
    (aString isString and: [aString size between: 1 and: 60]) ifFalse: [^LearnError signal: 'learn: bad taste'].
    tastes size >= 20 ifTrue: [^LearnError signal: 'learn: too many tastes'].
    tastes add: aString copy
  ]
  attempts [ ^attempts ]
  record: anAttempt [ attempts add: anAttempt. ^anAttempt ]
  attemptsOn: aNotionId [ ^attempts select: [:a | a notion == aNotionId] ]
  "masteries, memories and misconceptions (99-learnmastery.st)"
  model [ ^model ]
  printOn: aStream [ aStream nextPutAll: 'Learner('; nextPutAll: id; nextPut: $) ]
]

"learners of one directory: ObjectDB key #learners, a Dictionary id -> Learner"
Object subclass: LearnerStore [
  | db |
  LearnerStore class >> on: aDirectory [ ^self new setDb: (ObjectDB openUnshared: aDirectory) ]
  setDb: anObjectDB [
    db := anObjectDB.
    db transaction: [(db includesKey: #learners) ifFalse: [db at: #learners put: Dictionary new]]
  ]
  db [ ^db ]
  close [ db close ]
  learners [ ^(db at: #learners) values asArray sort: [:p :q | p id <= q id] ]
  includes: anId [ ^(db at: #learners) includesKey: anId ]
  at: anId [ ^(db at: #learners) at: anId ifAbsent: [LearnError signal: 'learn: no learner ' , anId printString] ]
  add: aLearner [
    (self includes: aLearner id) ifTrue: [^LearnError signal: 'learn: learner already there ' , aLearner id].
    db transaction: [(db at: #learners) at: aLearner id put: aLearner].
    ^aLearner
  ]
  "a change of a stored learner: aBlock runs in a transaction"
  update: aLearner do: aBlock [ ^db transaction: [aBlock value: aLearner] ]
  record: anAttempt for: aLearner [ ^self update: aLearner do: [:l | l record: anAttempt] ]
  remove: anId [ db transaction: [(db at: #learners) removeKey: anId ifAbsent: [nil]] ]
]

"--- exercises"
"what Item>>correct: answers: #correct, #wrongForm (right value, not the asked form), #wrong
 (with the misconception a known wrong answer reveals, or nil), #unreadable"
Object subclass: Verdict [
  | verdict misconception detail |
  Verdict class >> verdict: aSymbol misconception: m detail: aString [ ^self new setVerdict: aSymbol misconception: m detail: aString ]
  setVerdict: aSymbol misconception: m detail: aString [ verdict := aSymbol. misconception := m. detail := aString ]
  verdict [ ^verdict ]
  misconception [ ^misconception ]
  "why an answer was unreadable, or which form was expected (I18n key)"
  detail [ ^detail ]
  isCorrect [ ^verdict == #correct ]
  "text for the learner"
  message [ ^I18n text: ('learn.verdict.' , verdict) asSymbol ]
  printOn: aStream [ aStream nextPutAll: 'Verdict('; nextPutAll: verdict. misconception isNil ifFalse: [aStream space; nextPutAll: misconception]. aStream nextPut: $) ]
]

Object subclass: Item [
  | notion kind seed statement task answer form distractors figure |
  "#any: the value only; #simplified: an integer, a decimal or an irreducible fraction;
   #reduced: expanded and reduced; #expanded; #factored; #solution: the value of the unknown
   (x = v or v), simplified"
  Item class >> forms [ ^#(#any #simplified #reduced #expanded #factored #solution) ]
  Item class >> notion: n kind: k seed: s statement: text task: t answer: a form: f distractors: d [
    ^self new setNotion: n kind: k seed: s statement: text task: t answer: a form: f distractors: d
  ]
  setNotion: n kind: k seed: s statement: text task: t answer: a form: f distractors: d [
    (Item forms includes: f) ifFalse: [^LearnError signal: 'learn: unknown form'].
    notion := n. kind := k. seed := s. statement := text. task := t. answer := a. form := f.
    distractors := d
  ]
  notion [ ^notion ]
  kind [ ^kind ]
  seed [ ^seed ]
  "what the learner reads (French)"
  statement [ ^statement ]
  "the computation asked, in Cas syntax (an expression, or an equation for #solution)"
  task [ ^task ]
  "the expected answer, in Cas syntax"
  answer [ ^answer ]
  form [ ^form ]
  "#(#(misconception 'wrong answer')…)"
  distractors [ ^distractors ]
  "a VecScene that illustrates the statement, or nil (MathsFigures)"
  figure [ ^figure ]
  figure: aScene [ figure := aScene ]
  generator [ ^ExerciseGenerator forKind: kind ]
  "the same exercise, made again from its seed"
  replay [ ^self generator itemFor: seed ]
  sameAs: other [
    ^notion == other notion and: [kind == other kind and: [seed = other seed and: [statement = other statement
      and: [task = other task and: [answer = other answer and: [form == other form and: [distractors = other distractors]]]]]]]
  ]
  "the value of an answer: for #solution, v of x = v"
  valueOf: anExpr [
    (form == #solution and: [anExpr isEquation]) ifTrue: [
      (anExpr left isVariable and: [anExpr right isEquation not]) ifFalse: [^CasError signal: 'cas: write x = value'].
      ^anExpr right].
    anExpr isEquation ifTrue: [^CasError signal: 'cas: an expression is expected'].
    ^anExpr
  ]
  hasForm: anExpr [
    form == #any ifTrue: [^true].
    (form == #simplified or: [form == #solution]) ifTrue: [^Cas isSimplifiedNumber: anExpr].
    form == #reduced ifTrue: [^Cas isReduced: anExpr].
    form == #expanded ifTrue: [^Cas isExpanded: anExpr].
    form == #factored ifTrue: [^Cas isFactored: anExpr].
    ^false
  ]
  correct: aString [
    | e v |
    e := [self valueOf: (Cas parse: aString)] on: CasError do: [:err |
      ^Verdict verdict: #unreadable misconception: nil detail: err messageText].
    v := [Cas equivalent: e to: answer] on: CasError do: [:err | ^Verdict verdict: #unreadable misconception: nil detail: err messageText].
    v ifTrue: [
      (self hasForm: e) ifFalse: [^Verdict verdict: #wrongForm misconception: nil detail: ('learn.form.' , form) asSymbol].
      ^Verdict verdict: #correct misconception: nil detail: nil].
    distractors do: [:d |
      ([Cas equivalent: e to: d last] on: CasError do: [:err | false])
        ifTrue: [^Verdict verdict: #wrong misconception: d first detail: nil]].
    ^Verdict verdict: #wrong misconception: nil detail: nil
  ]
  printOn: aStream [ aStream nextPutAll: 'Item('; nextPutAll: kind; space; print: seed; nextPut: $) ]
]

"makes the Item of a seed; one subclass per kind of exercise"
Object subclass: ExerciseGenerator [
  ExerciseGenerator class >> all [
    ^((self allSubclasses reject: [:c | c kind isNil]) asArray sort: [:p :q | p kind <= q kind]) collect: [:c | c new]
  ]
  ExerciseGenerator class >> forKind: aSymbol [
    self allSubclasses do: [:c | c kind == aSymbol ifTrue: [^c new]].
    ^LearnError signal: 'learn: no generator ' , aSymbol printString
  ]
  ExerciseGenerator class >> forNotion: anId [ ^self all select: [:g | g notion == anId] ]
  "the kind of exercise (a Symbol), nil for an abstract class"
  ExerciseGenerator class >> kind [ ^nil ]
  kind [ ^self class kind ]
  "the notion it trains"
  notion [ ^self subclassResponsibility ]
  form [ ^#any ]
  itemFor: aSeed [
    (aSeed isInteger and: [aSeed between: 0 and: 4294967295]) ifFalse: [^LearnError signal: 'learn: bad seed'].
    ^self build: (LearnRandom seed: aSeed stream: self kind) seed: aSeed
  ]
  "an Item from a random stream: statement, task, answer and distractors (subclasses)"
  build: random seed: aSeed [ ^self subclassResponsibility ]
  item: aSeed statement: text task: t answer: a distractors: d [
    ^Item notion: self notion kind: self kind seed: aSeed statement: text task: t answer: a form: self form
      distractors: (self keepDistractors: d answer: a)
  ]
  item: aSeed statement: text task: t answer: a distractors: d figure: aScene [
    ^(self item: aSeed statement: text task: t answer: a distractors: d) figure: aScene; yourself
  ]
  "distractors that are readable and really wrong, once each"
  keepDistractors: d answer: a [
    | out |
    out := OrderedCollection new.
    d do: [:x |
      ([(Cas equivalent: x last to: a) or: [out anySatisfy: [:y | Cas equivalent: y last to: x last]]] on: CasError do: [:e | true])
        ifFalse: [out add: x]].
    ^out asArray
  ]
  "an independent check of an item, for the tests: the answer and the task take the same exact
   value at a few points (Cas evaluate:at:, not the normal form); an equation holds at its answer"
  verify: anItem [
    | vars t |
    t := Cas parse: anItem task.
    t isEquation ifTrue: [| b v |
      v := Cas evaluate: anItem answer at: Dictionary new.
      b := Dictionary new. b at: (Cas unknownOf: t) put: v.
      ^(Cas evaluate: t left at: b) = (Cas evaluate: t right at: b)].
    vars := Set new. t variablesInto: vars.
    #(#(3 2) #(-5 7) #(11 -3)) do: [:pt | | b |
      b := Dictionary new.
      (vars asArray sort) doWithIndex: [:v :i | b at: v put: (pt at: 1) + (i * (pt at: 2)) / (i + 1)].
      (Cas evaluate: t at: b) = (Cas evaluate: anItem answer at: b) ifFalse: [^false]].
    ^true
  ]
]

"text helpers for statements: numbers and polynomials written as in a textbook"
Object subclass: LearnText [
  LearnText class >> number: q [
    q isFraction ifTrue: [^q numerator printString , '/' , q denominator printString].
    ^q printString
  ]
  "a number as a factor: (-3) or (3/4)"
  LearnText class >> factor: q [
    (q < 0 or: [q isFraction]) ifTrue: [^'(' , (self number: q) , ')'].
    ^self number: q
  ]
  "#(#(3 'x') #(5 '') #(-2 'x') #(7 '')) -> 3x + 5 - 2x + 7 (terms kept as given)"
  LearnText class >> terms: pairs [
    | s first |
    s := WriteStream on: String new.
    first := true.
    pairs do: [:p | | c m a |
      c := p first. m := p last.
      first
        ifTrue: [c < 0 ifTrue: [s nextPut: $-]]
        ifFalse: [s nextPutAll: (c < 0 ifTrue: [' - '] ifFalse: [' + '])].
      first := false.
      a := c abs.
      (m isEmpty or: [a ~= 1]) ifTrue: [s nextPutAll: (self number: a)].
      s nextPutAll: m].
    ^s contents
  ]
  "a x + b"
  LearnText class >> linear: a plus: b in: x [
    a = 0 ifTrue: [^self number: b].
    b = 0 ifTrue: [^self terms: {{a. x}}].
    ^self terms: {{a. x}. {b. ''}}
  ]
]

"learner-facing words"
Object subclass: LearnTexts [
  LearnTexts class >> entries [
    ^#(#(#'learn.verdict.correct' 'Correct!' 'Juste !')
       #(#'learn.verdict.wrongForm' 'Right value, but not in the expected form.' 'Bonne valeur, mais pas sous la forme attendue.')
       #(#'learn.verdict.wrong' 'Not quite.' 'Pas tout à fait.')
       #(#'learn.verdict.unreadable' 'I could not read this answer.' 'Je n''ai pas pu lire cette réponse.')
       #(#'learn.form.any' 'any form' 'toute forme')
       #(#'learn.form.simplified' 'a simplified number (irreducible fraction)' 'un nombre simplifié (fraction irréductible)')
       #(#'learn.form.reduced' 'an expanded and reduced expression' 'une expression développée et réduite')
       #(#'learn.form.expanded' 'an expanded expression' 'une expression développée')
       #(#'learn.form.factored' 'a product of factors' 'un produit de facteurs')
       #(#'learn.form.solution' 'the value of the unknown, simplified' 'la valeur de l''inconnue, simplifiée')
       #(#'learn.activity.review' 'review' 'révision') #(#'learn.activity.remediation' 'remediation' 'remédiation')
       #(#'learn.activity.practice' 'practice' 'entraînement') #(#'learn.activity.new' 'new notion' 'nouvelle notion')
       #(#'learn.activity.challenge' 'challenge' 'défi')
       #(#'learn.reason.review' 'Due for review, so as not to forget it.' 'À revoir pour ne pas l''oublier.')
       #(#'learn.reason.remediation' 'A confusion was seen here: let us go back to it.' 'Une confusion a été repérée : on y revient.')
       #(#'learn.reason.practice' 'In progress: practice makes it stick.' 'En cours : s''entraîner la fixe.')
       #(#'learn.reason.new' 'Its prerequisites are mastered.' 'Ses prérequis sont maîtrisés.')
       #(#'learn.reason.challenge' 'A challenge on a mastered notion.' 'Un défi sur une notion maîtrisée.'))
  ]
  LearnTexts class >> install [ self entries do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)] ]
]

Eval [ LearnTexts install ]

"requires: Array Cas CasError Dictionary Error I18n LearnerModel MathsCatalog ObjectDB Object OrderedCollection Set
  String WriteStream"
