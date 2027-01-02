"Apprendre (epic #753), step 12 (99-learnclass.st): consent, groups, assignments, the teacher's
 dashboard, content review and shared lessons. Done when: a teacher assigns a notion to a group and
 sees its frequent errors."

TestCase subclass: ClassroomTest [
  | store room |
  setUp [
    store := LearnerStore on: 'learn-class-' , self selector.
    #('ada' 'bob' 'cyd' 'dan') do: [:id | store add: (Learner id: id name: id asUppercase)].
    room := Classroom on: store
  ]
  tearDown [ store close ]
  "a learner answers the items of an assignment"
  learner: anId answers: aBlock on: anAssignment [
    | l |
    l := store at: anId.
    anAssignment items doWithIndex: [:it :i | | v |
      v := it correct: (aBlock value: it value: i).
      store update: l do: [:x | x record: (Attempt item: it response: (aBlock value: it value: i) verdict: v time: 30). x model observe: x attempts last day: 1]]
  ]
  wrongAnswerOf: it [ ^it distractors isEmpty ifTrue: ['0'] ifFalse: [it distractors first last] ]
  "the done-when: the teacher assigns a notion to a group and sees its frequent errors"
  testATeacherSeesTheFrequentErrorsOfAGroup [
    <timeout: 60000>
    | a d |
    room createGroup: '4e-b' name: 'Quatrième B' teacher: 'mme-martin'.
    #('ada' 'bob' 'cyd' 'dan') do: [:id | room add: id to: '4e-b'].
    a := room assign: #'fraction-sum' to: '4e-b' count: 4 day: 3 by: 'mme-martin'.
    (self expect: (room assignmentsOf: 'ada') size) to equal: 1.
    #('ada' 'bob' 'cyd') do: [:id | Consent grant: #errors to: 'mme-martin' by: id in: store].
    Consent grant: #progress to: 'mme-martin' by: 'dan' in: store.
    self learner: 'ada' answers: [:it :i | it answer] on: a.
    self learner: 'bob' answers: [:it :i | self wrongAnswerOf: it] on: a.
    self learner: 'cyd' answers: [:it :i | i odd ifTrue: [self wrongAnswerOf: it] ifFalse: [it answer]] on: a.
    self learner: 'dan' answers: [:it :i | self wrongAnswerOf: it] on: a.
    d := room dashboard: a id by: 'mme-martin' graph: KnowledgeGraph maths.
    (self expect: d rows size) to equal: 4.
    (self expect: ((d rows detect: [:r | r first = 'ada']) at: 4)) to equal: 4.
    (self expect: d frequentErrors first key) to equal: #'add-denominators'.
    (self expect: d frequentErrors first value) to equal: 2.
    (self expect: (d lines anySatisfy: [:l | l includesSubstring: 'Additionner les numérateurs'])) to beTrue.
    (self expect: ((Sha256 hexDigestOf: (d lines inject: '' into: [:x :y | x , y])) copyFrom: 1 to: 12)) to equal: self class dashboardChecksum
  ]
  ClassroomTest class >> dashboardChecksum [ ^'9b926907d5e1' ]
  "nothing is seen without the learner's consent, and it can be taken back"
  testConsentIsTheLearners [
    | a d |
    room createGroup: 'g' name: 'G' teacher: 't'.
    room add: 'ada' to: 'g'; add: 'bob' to: 'g'.
    a := room assign: #'fraction-sum' to: 'g' count: 2 day: 0 by: 't'.
    self learner: 'ada' answers: [:it :i | self wrongAnswerOf: it] on: a.
    d := room dashboard: a id by: 't' graph: KnowledgeGraph maths.
    (self expect: d rows) to equal: #().
    (self expect: d hidden) to equal: 2.
    (self expect: d frequentErrors) to equal: #().
    Consent grant: #errors to: 't' by: 'ada' in: store.
    (self expect: (room dashboard: a id by: 't' graph: KnowledgeGraph maths) frequentErrors size) to equal: 1.
    Consent revoke: 't' by: 'ada' in: store.
    (self expect: (room dashboard: a id by: 't' graph: KnowledgeGraph maths) rows) to equal: #().
    (self expect: (Consent levelOf: 'someone' for: 'ada' in: store)) to equal: #none.
    (self expect: [Consent grant: #everything to: 't' by: 'ada' in: store]) to raise: LearnError
  ]
  testOnlyTheTeacherAssignsAndSees [
    | a |
    room createGroup: 'g' name: 'G' teacher: 't'.
    (self expect: [room assign: #'fraction-sum' to: 'g' count: 2 day: 0 by: 'intrus']) to raise: LearnError.
    a := room assign: #'fraction-sum' to: 'g' count: 2 day: 0 by: 't'.
    (self expect: [room dashboard: a id by: 'intrus' graph: KnowledgeGraph maths]) to raise: LearnError.
    (self expect: [room assign: #atlantis to: 'g' count: 2 day: 0 by: 't']) to raise: LearnError.
    (self expect: [room assign: #'fraction-sum' to: 'g' count: 0 day: 0 by: 't']) to raise: LearnError.
    (self expect: [room add: 'nobody' to: 'g']) to raise: LearnError.
    (self expect: [room createGroup: 'g' name: 'G' teacher: 't']) to raise: LearnError
  ]
  testEveryMemberGetsTheSameItems [
    | a |
    room createGroup: 'g' name: 'G' teacher: 't'.
    a := room assign: #'free-fall' to: 'g' count: 3 day: 0 by: 't'.
    (self expect: (a items collect: [:i | i statement])) to equal: ((room assignment: a id) items collect: [:i | i statement]).
    (self expect: (room assign: #'molar-mass' to: 'g' count: 2 day: 0 by: 't') items size) to equal: 2
  ]
  testTheParentalHookAllowsTheModel [
    | p |
    p := GuardianPolicy for: (store at: 'ada').
    (self expect: p allowsModel) to beTrue.
    (self expect: p dailyMinutes) to beNil
  ]
  testTheReviewQueue [
    | box c q note ev d |
    box := ReportBox new.
    box add: (ContentReport item: ((ExerciseGenerator forKind: #'fraction-sum') itemFor: 1) text: 'énoncé ambigu' learner: 'ada' day: 1).
    c := SourceCorpus builtIn.
    ev := Dictionary new. ev at: 'id' put: 'valmy'; at: 'label' put: 'Bataille de Valmy'; at: 'year' put: 1792; at: 'keywords' put: #('valmy'); at: 'source' put: 'Bataille de Valmy'.
    d := Dictionary new. d at: 'title' put: 'Valmy'; at: 'text' put: 'Valmy.'; at: 'events' put: {ev}.
    note := c acceptNote: d topic: 'Valmy'.
    q := ReviewQueue box: box corpus: c.
    "the report, the model's note, and the built-in notes that nobody reviewed"
    (self expect: (q entries count: [:e | e first == #report])) to equal: 1.
    (self expect: (q entries count: [:e | e first == #note])) to equal: 8.
    q entries do: [:e | q resolve: e].
    (self expect: q entries) to equal: #().
    (self expect: (c dateTextOf: #valmy)) to equal: '1792'
  ]
]

"the shared lesson's model alone (without a replica): its publications kept"
SharedLessonModel subclass: TestLessonModel [
  | events |
  events [ ^events ifNil: [events := OrderedCollection new] ]
  publish: e [ self events add: e ]
  as: p do: sel with: args [ self replicaInput: {#do. sel. args. p} ]
]

TestCase subclass: SharedLessonTest [
  play: m [
    m as: 1 do: #open: with: #('Fractions').
    m as: 2 do: #open: with: #('Prise de pouvoir').
    m as: 1 do: #show: with: #('Calculer 1/2 + 1/3').
    m as: 2 do: #answer: with: #('5/6').
    m as: 3 do: #answer: with: #('2/5').
    m as: 3 do: #show: with: #('autre').
    m as: 1 do: #mark:as: with: #(2 #correct).
    m as: 1 do: #mark:as: with: #(3 #wrong).
    m as: 2 do: #mark:as: with: #(2 #wrong).
    m as: 1 do: #reveal: with: #('5/6').
    m as: 3 do: #answer: with: #('trop tard').
    ^m
  ]
  testTheTeacherLeadsAndEveryReplicaAgrees [
    | a b |
    a := self play: TestLessonModel new.
    b := self play: TestLessonModel new.
    (self expect: a teacher) to equal: 1.
    (self expect: a question) to equal: 'Calculer 1/2 + 1/3'.
    (self expect: (a marks at: 2)) to equal: #correct.
    (self expect: (a marks at: 3)) to equal: #wrong.
    (self expect: (a answers at: 3)) to equal: '2/5'.
    (self expect: a solution) to equal: '5/6'.
    (self expect: a events asArray) to equal: b events asArray.
    (self expect: (a events collect: [:e | e first]) asArray) to equal: #(#opened #question #answered #answered #marked #marked #solution)
  ]
  testBadInputsAreIgnored [
    | m |
    m := TestLessonModel new.
    m as: 1 do: #open: with: #('T').
    m as: 1 do: #show: with: {String new: 3000}.
    m as: 1 do: #show: with: #(42).
    m as: 1 do: #publish: with: #(#forged).
    m as: 1 do: #mark:as: with: #(9 #correct).
    (self expect: m question) to beNil.
    (self expect: (m events collect: [:e | e first]) asArray) to equal: #(#opened)
  ]
]

"requires: Attempt Classroom Consent ContentReport Dictionary ExerciseGenerator GuardianPolicy KnowledgeGraph LearnError Learner LearnerStore
  OrderedCollection ReportBox ReviewQueue Sha256 SharedLessonModel SourceCorpus String TestCase"
