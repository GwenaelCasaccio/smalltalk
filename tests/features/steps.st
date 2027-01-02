"Définitions d'étapes des scénarios de tests/features (lancés par tests/smalltalk.rs smalltalk_features)"
StepDefinitions subclass: DateSteps [
  | date |
  givenDate: s [ <given: 'the date {word}'> date := Date fromString: s. self assert: date notNil ]
  addDays: n [ <when: 'I add {int} day(s)'> date := date + n ]
  addMonths: n [ <when: 'I add {int} month(s)'> date := date addMonths: n ]
  checkDate: s [ <then: 'the date is {word}'> (self expect: date isoString) to equal: s ]
  checkDay: s [ <then: 'it is a {word}'> (self expect: date dayName) to equal: ((Dictionary new at: 'saturday' put: 'samedi'; yourself) at: s) ]
  readTable: table [
    <then: 'these texts are read as:'>
    table hashes do: [:row | | d |
      d := Date fromString: (row at: 'text').
      (self expect: (d isNil ifTrue: ['none'] ifFalse: [d isoString])) to equal: (row at: 'date')]
  ]
]

"Apprendre (tests/features/learn.feature)"
StepDefinitions subclass: LearnSteps [
  | graph item verdict figure explainer explanation answers dialogue turns exam titration correction paths store room assignment |
  mathsGraph [ <given: 'the maths knowledge graph'> graph := KnowledgeGraph maths ]
  atLeast: n [ <then: 'it has at least {int} notions'> (self expect: graph size >= n) to beTrue ]
  notion: a needs: b and: c [
    <then: '{string} needs {string} and {string}'>
    (self expect: ((graph at: a asSymbol) prerequisites includes: b asSymbol)) to beTrue.
    (self expect: ((graph at: a asSymbol) prerequisites includes: c asSymbol)) to beTrue
  ]
  draw: kind seed: n [ <when: 'I draw the {string} exercise with seed {int}'> item := (ExerciseGenerator forKind: kind asSymbol) itemFor: n ]
  again: n [ <then: 'drawing it again with seed {int} gives the same statement'> (self expect: (item generator itemFor: n) statement) to equal: item statement ]
  expand: t [
    <given: 'the exercise {string} to expand and reduce'>
    item := Item notion: #'simple-distributivity' kind: #'simple-expand' seed: 0 statement: 'Développer et réduire : ' , t task: t
      answer: (Cas canonical: t) form: #reduced distractors: #()
  ]
  compute: t [
    <given: 'the exercise {string} to compute'>
    item := Item notion: #'fraction-sum' kind: #'fraction-sum' seed: 0 statement: 'Calculer : ' , t task: t
      answer: (Cas canonical: t) form: #simplified distractors: #(#(#'add-denominators' '2/5'))
  ]
  answer: s [ <when: 'I answer {string}'> verdict := item correct: s ]
  verdictIs: s [ <then: 'the verdict is {word}'> (self expect: verdict verdict) to equal: s asSymbol ]
  misconception: s [ <then: 'the misconception is {string}'> (self expect: verdict misconception) to equal: s asSymbol ]
  triangle [
    <given: 'a triangle ABC with I the midpoint of [BC]'>
    figure := GeoFigure width: 120 height: 90.
    figure point: #A x: 10 y: 80; point: #B x: 110 y: 80; point: #C x: 40 y: 10; midpoint: #I of: #B and: #C.
    figure segment: #BC from: #B to: #C
  ]
  move: p x: x y: y [ <when: 'I move {string} to {int}, {int}'> figure move: p asSymbol x: x y: y ]
  point: p x: x y: y [ <then: '{string} is at {int}, {int}'> (self expect: (figure positionOf: p asSymbol)) to equal: {x. y} ]
  consistent [ <then: 'every constraint of the figure holds'> (self expect: figure violations) to equal: #() ]
  explanation: c1 then: c2 [
    <given: 'a model that first explains {string} then {string}'>
    answers := {c1. c2} collect: [:c | | d st |
      st := Dictionary new. st at: 'text' put: 'On développe.'; at: 'calc' put: c.
      d := Dictionary new. d at: 'steps' put: {st}; at: 'answer' put: item answer.
      Json print: d]
  ]
  askExplanation [
    <when: 'I ask for an explanation'>
    explainer := Explainer client: (LlmClient command: (LlmReplay answers: answers)) graph: KnowledgeGraph maths.
    explanation := explainer explain: item response: nil
  ]
  outcomes: s [ <then: 'the explanations are {string}'> (self expect: (explainer attempts collect: [:a | (a at: 3) asString]) asArray) to equal: s substrings asArray ]
  shown: c [ <then: 'the explanation shown computes {string}'> (self expect: explanation calculations) to equal: {c} ]
  leakyModel [
    <given: 'a model that gives the answer away'>
    answers := #(1 2 3) collect: [:i | | d | d := Dictionary new. d at: 'reply' put: 'La réponse est ' , item answer; at: 'confidence' put: 'high'. Json print: d]
  ]
  openTeacher [
    <when: 'I open the teacher'>
    dialogue := (Tutor forLearner: (Learner id: 'a' name: 'Ada') client: (answers isNil ifTrue: [nil] ifFalse: [LlmClient command: (LlmReplay answers: answers)]) graph: KnowledgeGraph maths) dialogueOn: item.
    dialogue open
  ]
  say: s [ <when: 'I say {string}'> turns := dialogue say: s ]
  teacherKinds: s [ <then: 'the teacher answers with {string}'> (self expect: (turns collect: [:t | t kind asString]) asArray) to equal: s substrings asArray ]
  noReveal [
    <then: 'no turn of the teacher gives the answer'>
    (self expect: (dialogue transcript anySatisfy: [:t | t isTutor and: [SolutionGuard text: t text reveals: item]])) to beFalse
  ]
  exam: f level: l seed: n [ <when: 'I generate a {word} test of level {string} with seed {int}'> exam := Exam format: f asSymbol level: l asSymbol graph: KnowledgeGraph maths seed: n ]
  recomputed [ <then: 'every answer of its key is recomputed'> (self expect: exam answerKey notEmpty) to beTrue. (self expect: exam recompute) to equal: #() ]
  drop: h [
    <given: 'a ball dropped from {int} m'>
    item := PhysicsItem notion: #'free-fall' kind: #'free-fall-time' seed: 0 statement: 'Chute de ' , h printString , ' m'
      expected: (FreeFallSim height: h speed: 0 g: PhysicsGenerator g) timeToGround unit: 's' sigFigs: 3 distractors: #()
  ]
  balance: e [ <given: 'the reaction {string} to balance'> item := BalanceItem seed: 0 text: e ]
  balanced: s [ <then: 'its balance is {string}'> (self expect: item equation balancedText) to equal: s ]
  titrate [ <given: 'a virtual titration of 20 mL of hydrochloric acid'> titration := Titration strongAcid: 1/10 volume: 20 base: 1/10 ]
  pour: v [ <when: 'I pour {int} mL of sodium hydroxide'> titration add: v ]
  colour: c [ <then: 'the indicator is {word}'> (self expect: titration colour first) to equal: c ]
  dateQuestion: id [ <given: 'the question of the date of {string}'> item := HistoryItem corpus: SourceCorpus builtIn event: id asSymbol seed: 0 ]
  essay: t [ <when: 'my essay says {string}'> correction := (EssayCorrector corpus: SourceCorpus builtIn client: nil) correct: t question: 'Sujet' ]
  cites: id [ <then: 'the correction cites the source of {string}'> (self expect: (correction sources includes: id asSymbol)) to beTrue ]
  contradictions: n [ <then: 'it finds {int} wrong date'> (self expect: correction contradictions size) to equal: n ]
  pathsFor: name [ <when: 'I build the paths of the chapter {string} for every profile'> paths := AudienceProfile kinds collect: [:k | ChapterPath chapter: Chapter fractions profile: (AudienceProfile kind: k access: nil)] ]
  distinctPaths: n [ <then: 'there are {int} distinct paths'> (self expect: (paths collect: [:p | p signature]) asSet size) to equal: n ]
  startsWith: k kind: s [ <then: 'the {word} path starts with a {word} step'> (self expect: (paths at: (AudienceProfile kinds indexOf: k asSymbol)) steps first kind) to equal: s asSymbol ]
  group: g teacher: t [
    <given: 'the group {string} of the teacher {string} with the learners ada and bob'>
    store := LearnerStore on: 'feature-class'.
    room := Classroom on: store.
    room createGroup: g name: g teacher: t.
    #('ada' 'bob') do: [:id | store add: (Learner id: id name: id). room add: id to: g. Consent grant: #errors to: t by: id in: store]
  ]
  teacher: t assigns: n to: g [ <when: 'the teacher {string} assigns {string} to the group {string}'> assignment := room assign: n asSymbol to: g count: 4 day: 1 by: t ]
  everyone: m [
    <when: 'every learner answers with the misconception {string}'>
    #('ada' 'bob') do: [:id | assignment items do: [:it | | l s v |
      l := store at: id.
      s := (it distractors detect: [:d | d first == m asSymbol]) last.
      v := it correct: s.
      store update: l do: [:x | x record: (Attempt item: it response: s verdict: v time: 1). x model observe: x attempts last day: 1]]]
  ]
  teacher: t sees: m for: n [
    <then: 'the teacher {string} sees the error {string} for {int} learners'>
    | d |
    d := room dashboard: assignment id by: t graph: assignment graph.
    store close.
    (self expect: d frequentErrors first key) to equal: m asSymbol.
    (self expect: d frequentErrors first value) to equal: n
  ]
  pHAbove: n [ <then: 'the pH is above {int}'> (self expect: titration pH > n) to beTrue ]
]
