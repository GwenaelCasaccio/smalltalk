"Apprendre (epic #753), step 2: mastery, memory, sessions and diagnosis.
 - Mastery: Bayesian knowledge tracing of one notion (probability that it is known, updated after
   each answer with slip, guess and learning rates). Floats: only + - * /, the same on every machine.
 - MemoryModel: spaced repetition of one notion (SM-2: interval, ease, due day), days are integers.
 - LearnerModel: the masteries, memories and diagnosed misconceptions of a learner (kept in the
   Learner, so in its ObjectDB); observe:day: takes an attempt.
 - SessionPlanner: a session of a given length: reviews that are due, remediation of fragile
   prerequisites and diagnosed misconceptions, material in progress chosen in the 70-85 % success
   zone, new notions whose prerequisites are mastered, and a challenge when the learner is at ease.
   Seeds come from the learner, the day and the position: a plan is replayable.
 - Diagnoser: finds the misconception behind closed answers. Hypotheses are the misconceptions of a
   notion and of its prerequisites (those an exercise can reveal), #none (no misconception) and
   #other (errors no known wrong answer explains); each answer updates them (Bayes), and the next
   exercise is the one whose answer is expected to leave the least uncertainty. When #other wins it walks back
   up the prerequisites.
 - SimulatedLearner: answers as a learner with a given misconception and skill (tests, step 13)."

Object subclass: Mastery [
  | notion known attempts successes |
  "rates of the model (the same for every notion until item statistics exist, step 7)"
  Mastery class >> initial [ ^0.2 ]
  Mastery class >> learnRate [ ^0.15 ]
  Mastery class >> slip [ ^0.1 ]
  Mastery class >> guess [ ^0.2 ]
  Mastery class >> masteredAt [ ^0.95 ]
  Mastery class >> fragileBelow [ ^0.6 ]
  Mastery class >> notion: anId [ ^self new setNotion: anId ]
  setNotion: anId [ notion := anId. known := Mastery initial. attempts := 0. successes := 0 ]
  notion [ ^notion ]
  known [ ^known ]
  attempts [ ^attempts ]
  successes [ ^successes ]
  observe: aBoolean [
    | s g post |
    s := Mastery slip. g := Mastery guess.
    post := aBoolean
      ifTrue: [known * (1 - s) / ((known * (1 - s)) + ((1 - known) * g))]
      ifFalse: [known * s / ((known * s) + ((1 - known) * (1 - g)))].
    known := post + ((1 - post) * Mastery learnRate).
    attempts := attempts + 1.
    aBoolean ifTrue: [successes := successes + 1]
  ]
  "probability that the next answer is right"
  predictedSuccess [ ^(known * (1 - Mastery slip)) + ((1 - known) * Mastery guess) ]
  isMastered [ ^known >= Mastery masteredAt ]
  isFragile [ ^attempts > 0 and: [known < Mastery fragileBelow] ]
  isStarted [ ^attempts > 0 ]
  "grade out of 20 (user decision: grades are shown, alongside the mastery map)"
  grade [ ^(known * 20) rounded ]
]

Object subclass: MemoryModel [
  | notion interval ease repetitions due last |
  MemoryModel class >> notion: anId [ ^self new setNotion: anId ]
  setNotion: anId [ notion := anId. interval := 0. ease := 2.5. repetitions := 0. due := nil. last := nil ]
  notion [ ^notion ]
  interval [ ^interval ]
  ease [ ^ease ]
  due [ ^due ]
  last [ ^last ]
  repetitions [ ^repetitions ]
  "quality 0-5 (SM-2), on a day number"
  review: quality on: day [
    (quality isInteger and: [quality between: 0 and: 5]) ifFalse: [^LearnError signal: 'learn: bad quality'].
    quality < 3
      ifTrue: [repetitions := 0. interval := 1]
      ifFalse: [
        repetitions := repetitions + 1.
        interval := repetitions = 1 ifTrue: [1] ifFalse: [repetitions = 2 ifTrue: [6] ifFalse: [(interval * ease) rounded]]].
    ease := (ease + (0.1 - ((5 - quality) * (0.08 + ((5 - quality) * 0.02))))) max: 1.3.
    last := day.
    due := day + interval
  ]
  isDue: day [ ^due notNil and: [due <= day] ]
  "days late (0 when not due)"
  overdue: day [ ^due isNil ifTrue: [0] ifFalse: [day - due max: 0] ]
  MemoryModel class >> qualityOf: aVerdict [
    aVerdict == #correct ifTrue: [^5].
    aVerdict == #wrongForm ifTrue: [^3].
    aVerdict == #unreadable ifTrue: [^2].
    ^1
  ]
]

Object subclass: LearnerModel [
  | masteries memories misconceptions |
  LearnerModel class >> new [ ^self basicNew setUp ]
  setUp [ masteries := Dictionary new. memories := Dictionary new. misconceptions := Dictionary new ]
  masteryOf: anId [ ^masteries at: anId ifAbsent: [nil] ]
  mastery: anId [ ^masteries at: anId ifAbsent: [masteries at: anId put: (Mastery notion: anId)] ]
  memory: anId [ ^memories at: anId ifAbsent: [memories at: anId put: (MemoryModel notion: anId)] ]
  memoryOf: anId [ ^memories at: anId ifAbsent: [nil] ]
  known: anId [ ^(masteries at: anId ifAbsent: [nil]) ifNil: [Mastery initial] ifNotNil: [:m | m known] ]
  isMastered: anId [ ^(masteries at: anId ifAbsent: [nil]) ifNil: [false] ifNotNil: [:m | m isMastered] ]
  isFragile: anId [ ^(masteries at: anId ifAbsent: [nil]) ifNil: [false] ifNotNil: [:m | m isFragile] ]
  "misconception -> day it was last seen"
  misconceptions [ ^misconceptions ]
  noteMisconception: aSymbol day: day [ misconceptions at: aSymbol put: day ]
  clearMisconception: aSymbol [ misconceptions removeKey: aSymbol ifAbsent: [nil] ]
  observe: anAttempt day: day [
    | ok |
    anAttempt verdict == #unreadable ifTrue: [^self].
    ok := anAttempt verdict == #correct or: [anAttempt verdict == #wrongForm].
    (self mastery: anAttempt notion) observe: ok.
    (self memory: anAttempt notion) review: (MemoryModel qualityOf: anAttempt verdict) on: day.
    anAttempt misconception isNil ifFalse: [self noteMisconception: anAttempt misconception day: day]
  ]
  startedNotions [ ^masteries keys asArray sort ]
]

"one activity of a session: #review #remediation #practice #new #challenge"
Object subclass: SessionActivity [
  | kind notion generator seed reason |
  SessionActivity class >> kinds [ ^#(#review #remediation #practice #new #challenge) ]
  SessionActivity class >> kind: k notion: n generator: g seed: s reason: r [ ^self new setKind: k notion: n generator: g seed: s reason: r ]
  setKind: k notion: n generator: g seed: s reason: r [ kind := k. notion := n. generator := g. seed := s. reason := r ]
  kind [ ^kind ]
  notion [ ^notion ]
  generator [ ^generator ]
  seed [ ^seed ]
  "why it is there (I18n key)"
  reason [ ^reason ]
  item [ ^(ExerciseGenerator forKind: generator) itemFor: seed ]
  printOn: aStream [ aStream nextPutAll: kind; space; nextPutAll: notion ]
]

"an activity whose item is given (an assignment, the exercises of a chapter)"
SessionActivity subclass: FixedActivity [
  | item |
  FixedActivity class >> item: anItem kind: k reason: r [ ^(self kind: k notion: anItem notion generator: anItem kind seed: anItem seed reason: r) setItem: anItem ]
  setItem: anItem [ item := anItem ]
  item [ ^item ]
]

Object subclass: SessionPlanner [
  | graph model day minutes learnerId random kinds practicable |
  "seconds an exercise takes on average"
  SessionPlanner class >> secondsPerItem [ ^90 ]
  SessionPlanner class >> zone [ ^{0.7. 0.85} ]
  SessionPlanner class >> graph: g model: m day: d minutes: n learner: anId [ ^self graph: g model: m day: d minutes: n learner: anId generators: ExerciseGenerator all ]
  "generators: ExerciseGenerator all, kept by a caller that makes many plans"
  SessionPlanner class >> graph: g model: m day: d minutes: n learner: anId generators: gens [ ^self new setGraph: g model: m day: d minutes: n learner: anId generators: gens ]
  setGraph: g model: m day: d minutes: n learner: anId generators: gens [
    graph := g. model := m. day := d. minutes := n. learnerId := anId.
    random := LearnRandom seed: d stream: ('session-' , anId) asSymbol.
    kinds := Dictionary new.
    gens do: [:gen | (kinds at: gen notion ifAbsent: [kinds at: gen notion put: OrderedCollection new]) add: gen kind].
    practicable := graph notions select: [:n | kinds includesKey: n id]
  ]
  size [ ^(minutes * 60 // SessionPlanner secondsPerItem) max: 3 ]
  "notions that have exercises"
  practicable [ ^practicable ]
  generatorFor: aNotion [ ^random pick: (kinds at: aNotion id) ]
  activity: kind notion: n reason: r [
    ^SessionActivity kind: kind notion: n id generator: (self generatorFor: n) seed: (random between: 0 and: 4294967295) reason: r
  ]
  prerequisitesMastered: n [ ^n prerequisites allSatisfy: [:p | (model isMastered: p) or: [(kinds includesKey: p) not]] ]
  "reviews due, most overdue first"
  reviews [
    ^(self practicable select: [:n | (model memoryOf: n id) notNil and: [((model memoryOf: n id) isDue: day) and: [model isMastered: n id]]])
      asArray sort: [:p :q | ((model memoryOf: p id) overdue: day) >= ((model memoryOf: q id) overdue: day)]
  ]
  "notions of recent misconceptions, and their fragile prerequisites first"
  remediations [
    | out |
    out := OrderedCollection new.
    model misconceptions keysAndValuesDo: [:m :d | | n |
      n := graph notionOfMisconception: m.
      (n isNil or: [model isMastered: n id]) ifFalse: [
        (graph allPrerequisitesOf: n id) reverseDo: [:p |
          ((model isFragile: p id) and: [(self practicable includes: p) and: [(out includes: p) not]]) ifTrue: [out add: p]].
        ((self practicable includes: n) and: [(out includes: n) not]) ifTrue: [out add: n]]].
    ^out asArray
  ]
  "started, not mastered, closest to the middle of the success zone"
  inProgress [
    | target |
    target := (SessionPlanner zone first + SessionPlanner zone last) / 2.
    ^(self practicable select: [:n | | m | m := model masteryOf: n id. m notNil and: [m isStarted and: [m isMastered not]]])
      asArray sort: [:p :q | ((model mastery: p id) predictedSuccess - target) abs <= ((model mastery: q id) predictedSuccess - target) abs]
  ]
  "not started, prerequisites mastered, in programme order"
  frontier [
    ^(self practicable select: [:n | (model masteryOf: n id) isNil and: [self prerequisitesMastered: n]]) asArray
  ]
  plan [
    | out n reviews rem prog fresh budget |
    out := OrderedCollection new.
    n := self size.
    reviews := self reviews. rem := self remediations. prog := self inProgress. fresh := self frontier.
    "at most a third of reviews"
    (reviews first: (reviews size min: n // 3)) do: [:x | out add: (self activity: #review notion: x reason: #'learn.reason.review')].
    (rem first: (rem size min: n - out size // 2)) do: [:x | out add: (self activity: #remediation notion: x reason: #'learn.reason.remediation')].
    budget := n - out size - 1.
    "material in progress, each notion twice, in the success zone first"
    prog do: [:x |
      out size < budget ifTrue: [out add: (self activity: #practice notion: x reason: #'learn.reason.practice')].
      out size < budget ifTrue: [out add: (self activity: #practice notion: x reason: #'learn.reason.practice')]].
    "one or two new notions"
    (fresh first: (fresh size min: 2)) do: [:x |
      [out size < (n - 1) and: [(out count: [:a | a notion == x id]) < 3]] whileTrue: [
        out add: (self activity: #new notion: x reason: #'learn.reason.new')]].
    "a challenge: a mastered notion's dependent, or a mastered notion"
    (self challenge) ifNotNil: [:x | out add: (self activity: #challenge notion: x reason: #'learn.reason.challenge')].
    "fill with practice of what is in progress or mastered"
    fresh := prog , (fresh first: (fresh size min: 2)).
    [out size < n and: [fresh notEmpty]] whileTrue: [
      out add: (self activity: #practice notion: (random pick: fresh) reason: #'learn.reason.practice')].
    ^out asArray
  ]
  challenge [
    | mastered |
    mastered := self practicable select: [:n | model isMastered: n id].
    mastered isEmpty ifTrue: [^nil].
    ^random pick: mastered
  ]
]

"--- diagnosis of closed answers"
Object subclass: Diagnoser [
  | graph notion hypotheses posterior asked random model |
  Diagnoser class >> maxQuestions [ ^12 ]
  Diagnoser class >> confident [ ^0.9 ]
  Diagnoser class >> minQuestions [ ^3 ]
  Diagnoser class >> seedsPerGenerator [ ^4 ]
  Diagnoser class >> graph: g notion: anId [ ^self graph: g notion: anId model: nil ]
  Diagnoser class >> graph: g notion: anId model: aModel [ ^self new setGraph: g notion: anId model: aModel ]
  setGraph: g notion: anId model: aModel [
    | own inherited |
    graph := g. notion := g at: anId. model := aModel.
    own := self revealableIn: {notion}.
    inherited := self revealableIn: (g allPrerequisitesOf: anId).
    hypotheses := (Array with: #none with: #other) , own , inherited.
    "priors: the notion's own misconceptions are likelier than those of its prerequisites"
    posterior := Dictionary new.
    posterior at: #none put: 0.4; at: #other put: 0.1.
    own do: [:m | posterior at: m put: (inherited isEmpty ifTrue: [0.5] ifFalse: [0.35]) / own size].
    inherited do: [:m | posterior at: m put: (own isEmpty ifTrue: [0.5] ifFalse: [0.15]) / inherited size].
    (own isEmpty and: [inherited isEmpty]) ifTrue: [posterior at: #none put: 0.8; at: #other put: 0.2].
    asked := OrderedCollection new.
    random := LearnRandom seed: 0 stream: ('diagnose-' , anId) asSymbol
  ]
  revealableIn: notions [
    | out |
    out := OrderedCollection new.
    notions do: [:n |
      (ExerciseGenerator forNotion: n id) isEmpty ifFalse: [
        n misconceptionIds do: [:m | (self revealable: m in: n) ifTrue: [out add: m]]]].
    ^out asArray
  ]
  "an exercise of the notion can show it"
  revealable: m in: n [
    (ExerciseGenerator forNotion: n id) do: [:g |
      1 to: 8 do: [:s | ((g itemFor: s) distractors anySatisfy: [:d | d first == m]) ifTrue: [^true]]].
    ^false
  ]
  hypotheses [ ^hypotheses ]
  probabilityOf: h [ ^posterior at: h ifAbsent: [0] ]
  asked [ ^asked ]
  questions [ ^asked size ]
  ranked [ ^hypotheses asArray sort: [:p :q | (self probabilityOf: p) >= (self probabilityOf: q)] ]
  best [ ^self ranked first ]
  isDone [ ^(asked size >= Diagnoser minQuestions and: [(self probabilityOf: self best) >= Diagnoser confident]) or: [asked size >= Diagnoser maxQuestions] ]
  "the misconception found, #none, #other, or nil when not sure"
  result [ ^(asked size >= Diagnoser minQuestions and: [(self probabilityOf: self best) >= Diagnoser confident]) ifTrue: [self best] ifFalse: [nil] ]
  "P(observation | h) for an item: observation is #correct, #other or a misconception"
  likelihood: obs given: h item: anItem [
    | shown nd |
    shown := anItem distractors collect: [:d | d first].
    nd := shown asSet size.
    h == #none ifTrue: [obs == #correct ifTrue: [^0.9]. obs == #other ifTrue: [^0.1 - (0.02 * nd)]. ^0.02].
    h == #other ifTrue: [obs == #correct ifTrue: [^0.3]. obs == #other ifTrue: [^0.7 - (0.05 * nd)]. ^0.05].
    (shown includes: h) ifTrue: [obs == h ifTrue: [^0.75]. obs == #correct ifTrue: [^0.15]. obs == #other ifTrue: [^0.1 - (0.01 * (nd - 1))]. ^0.01].
    "an item that does not test h: like a learner without it, a little less sure"
    obs == #correct ifTrue: [^0.75]. obs == #other ifTrue: [^0.25 - (0.03 * nd)]. ^0.03
  ]
  observationOf: aVerdict [
    (aVerdict verdict == #correct or: [aVerdict verdict == #wrongForm]) ifTrue: [^#correct].
    aVerdict misconception isNil ifFalse: [^aVerdict misconception].
    ^#other
  ]
  "update after an answer; unreadable answers tell nothing"
  observe: aVerdict on: anItem [
    | obs total |
    aVerdict verdict == #unreadable ifTrue: [^self].
    asked add: anItem.
    obs := self observationOf: aVerdict.
    total := 0.
    hypotheses do: [:h | | p |
      p := (self probabilityOf: h) * (self likelihood: obs given: h item: anItem).
      posterior at: h put: p. total := total + p].
    total > 0 ifTrue: [hypotheses do: [:h | posterior at: h put: (posterior at: h) / total]]
  ]
  "candidate items: a few seeds of every generator of the notion and its prerequisites"
  candidates [
    | out |
    out := OrderedCollection new.
    ({notion} , (graph allPrerequisitesOf: notion id)) do: [:n |
      (ExerciseGenerator forNotion: n id) do: [:g |
        Diagnoser seedsPerGenerator timesRepeat: [out add: (g itemFor: (random between: 0 and: 4294967295))]]].
    ^out
  ]
  "the item whose answer leaves the least uncertainty on average (expected Gini impurity of the
   hypotheses: arithmetic only, the same on every machine)"
  nextItem [
    | best bestScore |
    best := nil. bestScore := nil.
    self candidates do: [:it | | score |
      score := 0.
      ((Array with: #correct with: #other) , (it distractors collect: [:d | d first])) asSet do: [:obs | | ps total |
        ps := hypotheses collect: [:h | (self probabilityOf: h) * (self likelihood: obs given: h item: it)].
        total := ps inject: 0 into: [:a :x | a + x].
        total > 0 ifTrue: [score := score + (total * (1 - (ps inject: 0 into: [:a :x | a + (x / total * (x / total))])))]].
      (bestScore isNil or: [score < bestScore]) ifTrue: [best := it. bestScore := score]].
    ^best
  ]
  "when #other wins: the prerequisites to check, nearest first (fragile ones first with a model)"
  prerequisitesToCheck [
    | all |
    all := graph allPrerequisitesOf: notion id.
    model isNil ifTrue: [^all].
    ^(all select: [:n | model isFragile: n id]) , (all reject: [:n | model isFragile: n id])
  ]
  "ask until sure; aBlock answers an item with a string"
  runWith: aBlock [
    [self isDone] whileFalse: [| it |
      it := self nextItem.
      it isNil ifTrue: [^self result].
      self observe: (it correct: (aBlock value: it)) on: it].
    ^self result
  ]
]

"answers like a learner with one misconception (or none) and a skill on other items"
Object subclass: SimulatedLearner [
  | misconception skill random |
  SimulatedLearner class >> misconception: m skill: p seed: s [ ^self new setMisconception: m skill: p seed: s ]
  setMisconception: m skill: p seed: s [
    misconception := m. skill := p.
    random := LearnRandom seed: s stream: ('simulated-' , (m ifNil: ['none'])) asSymbol
  ]
  misconception [ ^misconception ]
  chance: p [ ^(random between: 0 and: 9999) < (p * 10000) ]
  answer: anItem [
    (misconception notNil and: [(anItem distractors anySatisfy: [:d | d first == misconception]) and: [self chance: 0.9]])
      ifTrue: [^(anItem distractors detect: [:d | d first == misconception]) last].
    (self chance: skill) ifTrue: [^anItem answer].
    ^'(' , anItem answer , ') + 1'
  ]
]

"requires: Array Dictionary ExerciseGenerator LearnError LearnRandom Object OrderedCollection"
