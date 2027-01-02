"Apprendre (epic #753), step 7 (99-learnlesson.st): lessons in registers, quizzes that measure,
 exams with a rubric and an answer key computed again, item statistics and reports. Done when: a
 generated 4e test has a fully recomputed answer key."

TestCase subclass: LessonCase [
  graph [ ^KnowledgeGraph maths ]
  notion [ ^self graph at: #'simple-distributivity' ]
  reply: sections calcs: calcs [
    | d |
    d := Dictionary new.
    d at: 'sections' put: (sections collect: [:p | | x | x := Dictionary new. x at: 'heading' put: p first; at: 'text' put: p last. x]).
    d at: 'calcs' put: calcs.
    ^Json print: d
  ]
  writerWith: answers [ ^LessonWriter client: (LlmClient command: (LlmReplay answers: answers)) graph: self graph ]
]

LessonCase subclass: LessonTest [
  registers [ ^Lesson registers ]
  testBuiltInLessonInEachRegister: aRegister [
    <data: #registers>
    | l |
    l := Lesson builtIn: self notion register: aRegister.
    (self expect: l register) to equal: aRegister.
    (self expect: l isPublished) to beTrue.
    (self expect: l sections first first) to equal: self notion name.
    (self expect: l examples notEmpty) to beTrue.
    (self expect: (l examples allSatisfy: [:it | (it correct: it answer) isCorrect])) to beTrue.
    (self expect: (l lines includes: 'Exemples')) to beTrue
  ]
  testTheFormalRegisterGoesFurther [
    (self expect: (Lesson builtIn: self notion register: #formal) sections size)
      to equal: (Lesson builtIn: self notion register: #standard) sections size + 1
  ]
  testTheRegisterSuitsTheLearner [
    | l |
    l := Learner id: 'a' name: 'A'.
    (self expect: (Lesson registerFor: l)) to equal: #standard.
    l audience: #child.
    (self expect: (Lesson registerFor: l)) to equal: #concrete.
    l audience: #adult; goal: #university.
    (self expect: (Lesson registerFor: l)) to equal: #formal
  ]
  testAReportMakesItProvisional [
    | l |
    l := Lesson builtIn: self notion register: #standard.
    l report: (ContentReport lesson: l text: 'coquille' learner: 'a' day: 1).
    (self expect: l isPublished) to beFalse.
    (self expect: l reports size) to equal: 1.
    l publish.
    (self expect: l status) to equal: #published
  ]
  testBadRegister [
    (self expect: [Lesson builtIn: self notion register: #poetic]) to raise: LearnError
  ]
]

LessonCase subclass: LessonWriterTest [
  testAModelLessonWithTrueCalculationsIsProvisional [
    | l |
    l := (self writerWith: {self reply: #(#('La règle' 'k(a + b) = ka + kb')) calcs: #('3*(x + 2) = 3*x + 6')}) write: self notion register: #concrete.
    (self expect: l source) to equal: #llm.
    (self expect: l status) to equal: #provisional.
    (self expect: l sections first first) to equal: 'La règle'
  ]
  testAWrongCalculationFallsBackToTheBuiltInLesson [
    | l |
    l := (self writerWith: {self reply: #(#('La règle' 'texte')) calcs: #('3*(x + 2) = 3*x + 2')}) write: self notion register: #standard.
    (self expect: l source) to equal: #builtIn
  ]
  testMalformedRepliesFallBack [
    | l |
    l := (self writerWith: #('pas du json')) write: self notion register: #standard.
    (self expect: l source) to equal: #builtIn.
    l := (self writerWith: #('{"sections": []}')) write: self notion register: #standard.
    (self expect: l source) to equal: #builtIn.
    l := (LessonWriter client: nil graph: self graph) write: self notion register: #standard.
    (self expect: l source) to equal: #builtIn
  ]
]

LessonCase subclass: QuizTest [
  testFiveItemsThatMeasure [
    <timeout: 30000>
    | l q |
    l := Learner id: 'a' name: 'A'.
    q := Quiz for: l graph: self graph seed: 7.
    (self expect: q items size) to equal: 5.
    (self expect: (q items collect: [:it | it notion]) asSet size) to equal: 5.
    "the same seed gives the same quiz"
    (self expect: ((Quiz for: l graph: self graph seed: 7) items collect: [:it | it printString]))
      to equal: (q items collect: [:it | it printString])
  ]
  testItemsClosestToOneHalfComeFirst [
    <timeout: 30000>
    | l q m |
    l := Learner id: 'a' name: 'A'.
    "a notion known at one half: its predicted success is the most informative"
    m := l model mastery: #'signed-product'.
    [m predictedSuccess < (1/2)] whileTrue: [m observe: true].
    q := Quiz for: l graph: self graph seed: 1.
    (self expect: (q items collect: [:it | it notion]) asArray first) to equal: #'signed-product'
  ]
  testGradeOutOf20 [
    <timeout: 30000>
    | q |
    q := Quiz for: (Learner id: 'a' name: 'A') graph: self graph seed: 3.
    (self expect: (q grade: (q items collect: [:it | it answer]))) to equal: 20.
    (self expect: (q grade: (q items collect: [:it | 'zzz']))) to equal: 0.
    (self expect: [q grade: #('1')]) to raise: LearnError
  ]
]

"done when (#746): a generated 4e test has a fully recomputed answer key"
LessonCase subclass: ExamTest [
  seeds [ ^#(1 2 3 17 42 2027) ]
  testA4eTestHasAFullyRecomputedAnswerKey: aSeed [
    <data: #seeds>
    <timeout: 30000>
    | e |
    e := Exam format: #brevet level: #'4e' graph: self graph seed: aSeed.
    (self expect: e questions notEmpty) to beTrue.
    (self expect: e answerKey size) to equal: e questions size.
    (self expect: (e recompute collect: [:i | | it | it := (e questions at: i) item. it kind , ' | ' , it task , ' | ' , it answer])) to equal: #()
  ]
  testAWrongKeyIsCaught [
    <timeout: 30000>
    | e q bad g |
    e := Exam format: #brevet level: #'4e' graph: self graph seed: 1.
    q := e questions first.
    g := ExerciseGenerator forKind: q item kind.
    bad := g item: q item seed statement: q item statement task: q item task answer: '12345' distractors: #().
    e exercises first last at: 1 put: (ExamQuestion item: bad points: q points).
    (self expect: e recompute) to equal: #(1)
  ]
  testFormatsDurationsAndTotal [
    <timeout: 30000>
    | b l |
    b := Exam format: #brevet level: #'4e' graph: self graph seed: 1.
    l := Exam format: #licence level: #'4e' graph: self graph seed: 1.
    (self expect: b duration) to equal: 60.
    (self expect: b total) to equal: b questions size * 2.
    (self expect: l total) to equal: l questions size * 4.
    (self expect: (b lines first includesSubstring: 'brevet')) to beTrue.
    (self expect: [Exam format: #oral level: #'4e' graph: self graph seed: 1]) to raise: LearnError
  ]
  testTheRubric [
    <timeout: 30000>
    | e qs answers |
    e := Exam format: #brevet level: #'4e' graph: self graph seed: 2.
    qs := e questions.
    (self expect: (e gradeOutOf20: (qs collect: [:q | q item answer]))) to equal: 20.
    answers := (qs collect: [:q | q item answer]) asArray.
    answers at: 1 put: 'zzz'.
    (self expect: (e grade: answers)) to equal: e total - 2.
    (self expect: [e grade: #()]) to raise: LearnError
  ]
  testHalfPointsForTheRightValueInTheWrongForm [
    | it q |
    it := (ExerciseGenerator forKind: #'simple-expand') itemFor: 1.
    q := ExamQuestion item: it points: 4.
    (self expect: (q pointsFor: it answer)) to equal: 4.
    (self expect: (q pointsFor: it task)) to equal: 2.
    (self expect: (q pointsFor: '((')) to equal: 0
  ]
  "a written answer graded by the model: bounded points, and a wrong final result keeps at most half"
  testWrittenAnswersGradedByTheModel [
    <timeout: 30000>
    | e q client d r |
    e := Exam format: #brevet level: #'4e' graph: self graph seed: 1.
    q := e questions first.
    d := Dictionary new. d at: 'points' put: 2; at: 'justification' put: #('méthode juste' 'résultat juste').
    client := LlmClient command: (LlmReplay answers: {Json print: d. Json print: d. '{"points": 99, "justification": ["trop"]}'}).
    r := e gradeWritten: 'On calcule et on trouve ' , q item answer question: 1 client: client.
    (self expect: r first) to equal: 2.
    r := e gradeWritten: 'On calcule et on trouve 123456' question: 1 client: client.
    (self expect: r first) to equal: 1.
    (self expect: (e gradeWritten: 'x' question: 1 client: client)) to beNil.
    (self expect: (e gradeWritten: 'x' question: 1 client: nil)) to beNil
  ]
]

LessonCase subclass: ItemStatsTest [
  "n learners: the first half answers everything right, the others everything wrong"
  learners: n kind: aKind [
    ^(1 to: n) collect: [:i | | l it |
      l := Learner id: 'l' , i printString name: 'L'.
      it := (ExerciseGenerator forKind: aKind) itemFor: i.
      3 timesRepeat: [| r | r := i <= (n // 2) ifTrue: [it answer] ifFalse: [it distractors isEmpty ifTrue: ['0'] ifFalse: [it distractors first last]].
        l record: (Attempt item: it response: r verdict: (it correct: r) time: 10)].
      l]
  ]
  testSuccessDiscriminationAndMisconceptions [
    | s |
    s := ItemStats of: (self learners: 10 kind: #'simple-expand').
    (self expect: s kinds) to equal: #(#'simple-expand').
    (self expect: (s attemptsOf: #'simple-expand')) to equal: 30.
    (self expect: (s successOf: #'simple-expand')) to equal: 1/2.
    (self expect: (s discriminationOf: #'simple-expand')) to equal: 1.
    (self expect: (s misconceptionsOf: #'simple-expand') isEmpty) to beFalse.
    (self expect: (s flagOf: #'simple-expand')) to beNil.
    (self expect: ((s successByLevelOf: #'simple-expand') at: #'4e')) to equal: #(30 15)
  ]
  testFlags [
    | s ls |
    ls := (self learners: 10 kind: #'simple-expand') select: [:l | l attempts first isCorrect].
    s := ItemStats of: ls , ls.
    (self expect: (s flagOf: #'simple-expand')) to equal: #tooEasy.
    s noteReport: #'simple-expand'.
    (self expect: (s flagOf: #'simple-expand')) to equal: #reported.
    (self expect: s flagged) to equal: #(#'simple-expand').
    s := ItemStats of: ((self learners: 4 kind: #'simple-expand') copyFrom: 1 to: 2).
    (self expect: (s flagOf: #'simple-expand')) to beNil.
    (self expect: [s entry: #nope]) to raise: LearnError
  ]
]

LessonCase subclass: ReportBoxTest [
  testOneClickReports [
    | b it |
    b := ReportBox new.
    it := (ExerciseGenerator forKind: #percentages) itemFor: 1.
    b add: (ContentReport item: it text: 'l''énoncé est ambigu' learner: 'a' day: 3).
    (self expect: (b reportsOf: #percentages) size) to equal: 1.
    (self expect: (b reportsOf: #percentages) first seed) to equal: 1.
    (self expect: [ContentReport item: it text: (String new: 600 withAll: $a) learner: 'a' day: 3]) to raise: LearnError
  ]
  testReportsAreKeptInADatabase [
    | db b it |
    db := ObjectDB openUnshared: 'learn-reports'.
    [b := ReportBox on: db.
     it := (ExerciseGenerator forKind: #percentages) itemFor: 1.
     b add: (ContentReport item: it text: 'faute' learner: 'a' day: 3).
     (self expect: (ReportBox on: db) reports size) to equal: 1] ensure: [db close]
  ]
]
