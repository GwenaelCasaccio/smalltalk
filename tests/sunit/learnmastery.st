"Apprendre (epic #753), step 2 (99-learnmastery.st): knowledge tracing, spaced repetition, session
 plans and the diagnosis of misconceptions from closed answers."

TestCase subclass: MasteryTest [
  testKnowledgeTracingMovesWithAnswers [
    | m before |
    m := Mastery notion: #reduce.
    (self expect: m known) to equal: Mastery initial.
    before := m known.
    m observe: true.
    (self expect: m known > before) to beTrue.
    before := m known.
    m observe: false.
    (self expect: m known < before) to beTrue.
    (self expect: m attempts) to equal: 2.
    (self expect: m successes) to equal: 1
  ]
  testMasteryAfterAStreak [
    | m n |
    m := Mastery notion: #reduce.
    n := 0.
    [m isMastered] whileFalse: [m observe: true. n := n + 1].
    (self expect: (n between: 2 and: 6)) to beTrue.
    (self expect: m grade) to equal: 20.
    (self expect: m predictedSuccess > 0.85) to beTrue
  ]
  testFragile [
    | m |
    m := Mastery notion: #reduce.
    (self expect: m isFragile) to beFalse.
    m observe: false.
    (self expect: m isFragile) to beTrue.
    (self expect: (m grade between: 0 and: 20)) to beTrue
  ]
  testSpacedRepetitionIntervalsGrow [
    | r |
    r := MemoryModel notion: #reduce.
    (self expect: (r isDue: 0)) to beFalse.
    r review: 5 on: 10.
    (self expect: r due) to equal: 11.
    r review: 5 on: 11.
    (self expect: r due) to equal: 17.
    r review: 5 on: 17.
    (self expect: r interval > 6) to beTrue.
    (self expect: (r isDue: 17)) to beFalse.
    (self expect: (r isDue: r due)) to beTrue.
    r review: 1 on: 40.
    (self expect: r interval) to equal: 1.
    (self expect: r ease >= 1.3) to beTrue.
    (self expect: [r review: 6 on: 41]) to raise: LearnError
  ]
  testEaseHasAFloor [
    | r |
    r := MemoryModel notion: #reduce.
    1 to: 20 do: [:d | r review: 0 on: d].
    (self expect: r ease) to equal: 1.3
  ]
]

TestCase subclass: SessionPlannerTest [
  graph [ ^KnowledgeGraph maths ]
  plan: model day: d minutes: n [ ^(SessionPlanner graph: self graph model: model day: d minutes: n learner: 'ada') plan ]
  master: ids in: model [ ids do: [:id | 8 timesRepeat: [(model mastery: id) observe: true]. (model memory: id) review: 5 on: 0] ]

  testABeginnerStartsWithNotionsWithoutPrerequisites [
    | p g |
    g := self graph.
    p := self plan: LearnerModel new day: 1 minutes: 15.
    (self expect: p size) to equal: 10.
    "prerequisites are mastered, or have no exercises yet"
    (self expect: (p allSatisfy: [:a | (g at: a notion) prerequisites allSatisfy: [:q | (ExerciseGenerator forNotion: q) isEmpty]])) to beTrue.
    (self expect: (p collect: [:a | a notion]) asSet size <= 2) to beTrue.
    (self expect: (p anySatisfy: [:a | a kind == #new])) to beTrue
  ]
  testPlansAreReplayable [
    | a b |
    a := self plan: LearnerModel new day: 3 minutes: 20.
    b := self plan: LearnerModel new day: 3 minutes: 20.
    (self expect: (a collect: [:x | {x kind. x notion. x generator. x seed}])) to equal: (b collect: [:x | {x kind. x notion. x generator. x seed}]).
    (self expect: (a first item sameAs: b first item)) to beTrue
  ]
  testDueReviewsComeFirst [
    | m p |
    m := LearnerModel new.
    self master: #(#'signed-product' #'fraction-compare') in: m.
    p := self plan: m day: 30 minutes: 15.
    (self expect: p first kind) to equal: #review.
    (self expect: (p count: [:a | a kind == #review]) <= (p size // 3)) to beTrue
  ]
  testNewNotionsNeedMasteredPrerequisites [
    | m p |
    m := LearnerModel new.
    self master: #(#'signed-product') in: m.
    p := self plan: m day: 1 minutes: 30.
    (self expect: (p anySatisfy: [:a | a notion == #'fraction-product'])) to beTrue.
    (self expect: (p anySatisfy: [:a | a notion == #'fraction-quotient'])) to beFalse
  ]
  testMisconceptionsBringRemediationOfFragilePrerequisites [
    | m p rem |
    m := LearnerModel new.
    (m mastery: #'fraction-compare') observe: false.
    (m mastery: #'fraction-sum') observe: false.
    m noteMisconception: #'add-denominators' day: 1.
    p := self plan: m day: 2 minutes: 15.
    rem := p select: [:a | a kind == #remediation].
    (self expect: (rem collect: [:a | a notion]) asArray) to equal: #(#'fraction-sum').
    (self expect: p first kind) to equal: #remediation
  ]
  testAMasteredNotionIsNotRemediated [
    "a misconception seen once stays noted: it must not fill the sessions once its notion is mastered"
    | m p |
    m := LearnerModel new.
    m noteMisconception: #'add-denominators' day: 1.
    self master: #(#'fraction-sum') in: m.
    p := self plan: m day: 2 minutes: 15.
    (self expect: (p anySatisfy: [:a | a kind == #remediation])) to beFalse
  ]
  testPracticeIsInTheSuccessZone [
    | m p |
    m := LearnerModel new.
    "reduce: in the zone; percentages: far below"
    (m mastery: #reduce) observe: true.
    (m mastery: #'signed-product') observe: false.
    p := (self plan: m day: 1 minutes: 15) select: [:a | a kind == #practice].
    (self expect: p first notion) to equal: #reduce
  ]
  testModelFollowsAttempts [
    | m it |
    m := LearnerModel new.
    it := (ExerciseGenerator forKind: #'fraction-sum') itemFor: 3.
    m observe: (Attempt item: it response: '1/5' verdict: (it correct: (it distractors first last)) time: 0) day: 4.
    (self expect: (m misconceptions includesKey: it distractors first first)) to beTrue.
    (self expect: (m isFragile: #'fraction-sum')) to beTrue.
    (self expect: ((m memoryOf: #'fraction-sum') due)) to equal: 5.
    m observe: (Attempt item: it response: 'x' verdict: (it correct: '(') time: 0) day: 4.
    (self expect: (m mastery: #'fraction-sum') attempts) to equal: 1
  ]
  testTheModelIsStoredWithTheLearner [
    | store l |
    store := LearnerStore on: '/learn-model'.
    [l := store add: (Learner id: 'ada' name: 'Ada').
     store update: l do: [:x | (x model mastery: #reduce) observe: true]]
      ensure: [store close].
    store := LearnerStore on: '/learn-model'.
    [(self expect: ((store at: 'ada') model mastery: #reduce) attempts) to equal: 1] ensure: [store close]
  ]
]

"#(misconception notion) for the diagnosis tests"
Object subclass: DiagnosisCase [
  | misconception notion |
  DiagnosisCase class >> misconception: m notion: n [ ^self new setMisconception: m notion: n ]
  setMisconception: m notion: n [ misconception := m. notion := n ]
  misconception [ ^misconception ]
  notion [ ^notion ]
  printOn: aStream [ aStream nextPutAll: (misconception ifNil: ['none']); nextPutAll: ' in '; nextPutAll: notion ]
]

TestCase subclass: DiagnoserTest [
  graph [ ^KnowledgeGraph maths ]
  "every misconception an exercise can reveal, diagnosed from its own notion"
  cases [
    | g out |
    g := self graph.
    out := OrderedCollection new.
    ExerciseGenerator all do: [:gen |
      ((gen itemFor: 1) distractors collect: [:d | d first]) asSet asArray sort do: [:m |
        (out anySatisfy: [:c | c misconception == m]) ifFalse: [out add: (DiagnosisCase misconception: m notion: gen notion)]]].
    ^out asArray
  ]
  "done when: a simulated learner with a known misconception is diagnosed in fewer than 10 questions"
  testKnownMisconceptionIsDiagnosed: aCase [
    <data: #cases>
    <timeout: 60000>
    | d learner |
    d := Diagnoser graph: self graph notion: aCase notion.
    learner := SimulatedLearner misconception: aCase misconception skill: 0.9 seed: 7.
    (self expect: (d runWith: [:it | learner answer: it])) to equal: aCase misconception.
    (self expect: d questions < 10) to beTrue
  ]
  "a misconception of a prerequisite, found from a later notion"
  testPrerequisiteMisconceptionIsFound [
    <timeout: 60000>
    | d learner |
    d := Diagnoser graph: self graph notion: #'fraction-quotient'.
    (self expect: (d hypotheses includes: #'multiply-numerator-only')) to beTrue.
    learner := SimulatedLearner misconception: #'multiply-numerator-only' skill: 0.9 seed: 3.
    (self expect: (d runWith: [:it | learner answer: it])) to equal: #'multiply-numerator-only'.
    (self expect: d questions < 10) to beTrue
  ]
  testNoMisconception [
    <timeout: 60000>
    | d learner |
    d := Diagnoser graph: self graph notion: #'fraction-sum'.
    learner := SimulatedLearner misconception: nil skill: 1 seed: 5.
    (self expect: (d runWith: [:it | learner answer: it])) to equal: #none.
    (self expect: d questions < 10) to beTrue
  ]
  "errors no known wrong answer explains: walk back up the prerequisites"
  testUnexplainedErrorsLeadToPrerequisites [
    <timeout: 60000>
    | d learner model |
    model := LearnerModel new.
    (model mastery: #'fraction-compare') observe: false.
    d := Diagnoser graph: self graph notion: #'fraction-sum' model: model.
    learner := SimulatedLearner misconception: nil skill: 0 seed: 5.
    (self expect: (d runWith: [:it | learner answer: it])) to equal: #other.
    (self expect: d prerequisitesToCheck first id) to equal: #'fraction-compare'
  ]
  testUnreadableAnswersTellNothing [
    | d it before |
    d := Diagnoser graph: self graph notion: #reduce.
    it := d nextItem.
    before := d probabilityOf: #none.
    d observe: (it correct: '((') on: it.
    (self expect: (d probabilityOf: #none)) to equal: before.
    (self expect: d questions) to equal: 0
  ]
]

"requires: Array Attempt Diagnoser ExerciseGenerator KnowledgeGraph LearnError Learner LearnerModel
  LearnerStore Mastery MemoryModel Object OrderedCollection SessionPlanner SimulatedLearner TestCase"
