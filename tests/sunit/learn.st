"Apprendre (epic #753), steps 0 and 1 (99-learn*.st): the knowledge graph as verified data, learners in
 an ObjectDB, items replayed from their seeds, computer algebra (parsing, normal form, equivalence,
 forms, first-degree equations, bounds) and 1,000 generated exercises corrected without error."

"#(label 'notion data') for the damaged-data tests"
Object subclass: LearnCase [
  | label data |
  LearnCase class >> label: s data: d [ ^self new setLabel: s data: d ]
  setLabel: s data: d [ label := s. data := d ]
  label [ ^label ]
  data [ ^data ]
  printOn: aStream [ aStream nextPutAll: label ]
]

TestCase subclass: KnowledgeGraphTest [
  graph [ ^KnowledgeGraph maths ]
  notion: id prereqs: p level: l [ ^{id. 'Nom'. l. #algebra. p. #('objectif'). #(). #(#symbolic). 'lecture universitaire'} ]

  testFiftyCollegeNotionsAreLoaded [
    | g |
    g := self graph.
    (self expect: g size >= 50) to beTrue.
    (self expect: (g notions allSatisfy: [:n | #(#'4e' #'3e') includes: n level])) to beTrue.
    (self expect: (g atLevel: #'4e') size + (g atLevel: #'3e') size) to equal: g size.
    (self expect: g subject) to equal: #maths
  ]
  testPrerequisitesComeFirst [
    | g seen |
    g := self graph.
    seen := Set new.
    g notions do: [:n |
      (self expect: (n prerequisites allSatisfy: [:p | seen includes: p])) to beTrue.
      seen add: n id]
  ]
  testEveryNotionIsComplete [
    self graph notions do: [:n |
      (self expect: n objectives notEmpty) to beTrue.
      (self expect: n representations notEmpty) to beTrue.
      (self expect: n university notEmpty) to beTrue.
      (self expect: n misconceptions notEmpty) to beTrue]
  ]
  testClosureAndDependents [
    | g all |
    g := self graph.
    all := (g allPrerequisitesOf: #'zero-product') collect: [:n | n id].
    (self expect: (all includes: #factorisation)) to beTrue.
    (self expect: (all includes: #'literal-expression')) to beTrue.
    (self expect: (all includes: #'signed-product')) to beTrue.
    (self expect: (all includes: #'zero-product')) to beFalse.
    (self expect: ((g dependentsOf: #pythagoras) collect: [:n | n id]) asArray) to equal: #(#'pythagoras-converse' #cosine).
    (self expect: (g notionOfMisconception: #'add-denominators') id) to equal: #'fraction-sum'.
    (self expect: ((g at: #'fraction-sum') describeMisconception: #'add-denominators') notNil) to beTrue.
    (self expect: [g at: #nope]) to raise: LearnError
  ]
  testEveryGeneratorTrainsAKnownNotion [
    | g |
    g := self graph.
    (self expect: ExerciseGenerator all size >= 15) to beTrue.
    ExerciseGenerator all do: [:gen | | it |
      (self expect: (g includes: gen notion)) to beTrue.
      it := gen itemFor: 1.
      "each distractor names a misconception of its notion"
      it distractors do: [:d | (self expect: ((g at: gen notion) misconceptionIds includes: d first)) to beTrue]]
  ]
  badGraphs [
    | ok |
    ok := self notion: #a prereqs: #() level: #'4e'.
    ^{LearnCase label: 'cycle' data: {self notion: #a prereqs: #(#b) level: #'4e'. self notion: #b prereqs: #(#a) level: #'4e'}.
      LearnCase label: 'unknown prerequisite' data: {self notion: #a prereqs: #(#zz) level: #'4e'}.
      LearnCase label: 'self prerequisite' data: {self notion: #a prereqs: #(#a) level: #'4e'}.
      LearnCase label: 'later-level prerequisite' data: {self notion: #a prereqs: #() level: #'3e'. self notion: #b prereqs: #(#a) level: #'4e'}.
      LearnCase label: 'repeated notion' data: {ok. ok}.
      LearnCase label: 'unknown level' data: {self notion: #a prereqs: #() level: #'9e'}.
      LearnCase label: 'bad id' data: {self notion: #'Bad Id' prereqs: #() level: #'4e'}.
      LearnCase label: 'too few fields' data: #(#(#a 'Nom')).
      LearnCase label: 'unknown representation' data: {{#a. 'Nom'. #'4e'. #algebra. #(). #('o'). #(). #(#smell). 'u'}}.
      LearnCase label: 'no objective' data: {{#a. 'Nom'. #'4e'. #algebra. #(). #(). #(). #(#symbolic). 'u'}}.
      LearnCase label: 'long text' data: {{#a. String new: 500 withAll: $a. #'4e'. #algebra. #(). #('o'). #(). #(#symbolic). 'u'}}.
      LearnCase label: 'repeated misconception' data: {{#a. 'Nom'. #'4e'. #algebra. #(). #('o'). #(#(#m 'x') #(#m 'y')). #(#symbolic). 'u'}}.
      LearnCase label: 'misconception in two notions' data: {{#a. 'Nom'. #'4e'. #algebra. #(). #('o'). #(#(#m 'x')). #(#symbolic). 'u'}. {#b. 'Nom'. #'4e'. #algebra. #(). #('o'). #(#(#m 'y')). #(#symbolic). 'u'}}.
      LearnCase label: 'not a list' data: 42}
  ]
  "damaged data raises only KnowledgeError"
  testDamagedDataIsRefused: aCase [
    <data: #badGraphs>
    (self expect: [KnowledgeGraph fromData: aCase data subject: #maths]) to raise: KnowledgeError
  ]
  testUnknownSubjectIsRefused [
    (self expect: [KnowledgeGraph fromData: {self notion: #a prereqs: #() level: #'4e'} subject: #alchemy]) to raise: KnowledgeError
  ]
]

TestCase subclass: LearnerTest [
  dir [ ^'/learn-test-' , self selector ]

  testProfileIsChecked [
    | l |
    l := Learner id: 'ada' name: 'Ada'.
    l audience: #teen; level: #'3e'; goal: #university; minutesPerSession: 20; addTaste: 'astronomie'.
    (self expect: l level) to equal: #'3e'.
    (self expect: l tastes asArray) to equal: #('astronomie').
    (self expect: [l audience: #robot]) to raise: LearnError.
    (self expect: [l level: #'9e']) to raise: LearnError.
    (self expect: [l goal: #fame]) to raise: LearnError.
    (self expect: [l minutesPerSession: 0]) to raise: LearnError.
    (self expect: [l minutesPerSession: 121]) to raise: LearnError.
    (self expect: [Learner id: '' name: 'x']) to raise: LearnError.
    (self expect: [Learner id: 'x' name: (String new: 81 withAll: $a)]) to raise: LearnError
  ]
  testLearnersSurviveReopening [
    | store l it v |
    store := LearnerStore on: self dir.
    l := Learner id: 'ada' name: 'Ada'.
    store add: l.
    store update: l do: [:x | x level: #'3e'; addTaste: 'musique'].
    it := (ExerciseGenerator forKind: #'fraction-sum') itemFor: 5.
    v := it correct: it answer.
    store record: (Attempt item: it response: it answer verdict: v time: 100) for: l.
    store record: (Attempt item: it response: '0' verdict: (it correct: '0') time: 160) for: l.
    (self expect: [store add: (Learner id: 'ada' name: 'Other')]) to raise: LearnError.
    store close.
    store := LearnerStore on: self dir.
    [l := store at: 'ada'.
     (self expect: l name) to equal: 'Ada'.
     (self expect: l level) to equal: #'3e'.
     (self expect: l tastes asArray) to equal: #('musique').
     (self expect: l attempts size) to equal: 2.
     (self expect: l attempts first isCorrect) to beTrue.
     (self expect: l attempts last verdict) to equal: #wrong.
     (self expect: l attempts first seed) to equal: 5.
     (self expect: (l attemptsOn: #'fraction-sum') size) to equal: 2.
     (self expect: (store learners collect: [:x | x id])) to equal: #('ada').
     (self expect: [store at: 'bob']) to raise: LearnError]
      ensure: [store close]
  ]
  "a stored learner changes only in a transaction of its store"
  testStoredLearnerIsWrittenInTransactions [
    | store l |
    store := LearnerStore on: self dir.
    [l := store add: (Learner id: 'bob' name: 'Bob').
     (self expect: [l level: #'3e']) to raise: Error.
     store remove: 'bob'.
     (self expect: (store includes: 'bob')) to beFalse]
      ensure: [store close]
  ]
]

TestCase subclass: ItemTest [
  testAGeneratorReplaysItsExercise [
    ExerciseGenerator all do: [:g | | a b |
      a := g itemFor: 123456.
      b := (ExerciseGenerator forKind: g kind) itemFor: 123456.
      (self expect: (a sameAs: b)) to beTrue.
      (self expect: (a replay sameAs: a)) to beTrue.
      (self expect: a seed) to equal: 123456]
  ]
  testSeedsGiveDifferentExercises [
    | statements |
    statements := (1 to: 20) collect: [:s | ((ExerciseGenerator forKind: #'linear-equation') itemFor: s) statement].
    (self expect: statements asSet size > 15) to beTrue
  ]
  testBadSeedsAndKinds [
    (self expect: [(ExerciseGenerator forKind: #reduce) itemFor: -1]) to raise: LearnError.
    (self expect: [(ExerciseGenerator forKind: #reduce) itemFor: 'a']) to raise: LearnError.
    (self expect: [ExerciseGenerator forKind: #juggling]) to raise: LearnError
  ]
  item [ ^Item notion: #'fraction-sum' kind: #'fraction-sum' seed: 0 statement: 'Calculer 1/2 + 1/3' task: '1/2 + 1/3'
    answer: '5/6' form: #simplified distractors: #(#(#'add-denominators' '2/5')) ]
  verdicts [
    ^{'5/6' -> #correct. '10/12' -> #wrongForm. '2/5' -> #wrong. '1' -> #wrong. '5/' -> #unreadable. 'x = 5/6' -> #unreadable.
      '0,8333' -> #wrong. ' 5 / 6 ' -> #correct}
  ]
  testVerdicts: assoc [
    <data: #verdicts>
    (self expect: (self item correct: assoc key) verdict) to equal: assoc value
  ]
  testMisconceptionIsNamed [
    | v |
    v := self item correct: '2/5'.
    (self expect: v misconception) to equal: #'add-denominators'.
    (self expect: (self item correct: '1') misconception) to beNil.
    (self expect: (self item correct: '10/12') detail) to equal: #'learn.form.simplified'
  ]
  testSolutionsAcceptBothWritings [
    | it |
    it := Item notion: #'linear-equation' kind: #'linear-equation' seed: 0 statement: '' task: '2x + 1 = 0'
      answer: '-1/2' form: #solution distractors: #().
    (self expect: (it correct: 'x = -1/2') verdict) to equal: #correct.
    (self expect: (it correct: '-1/2') verdict) to equal: #correct.
    (self expect: (it correct: '-0,5') verdict) to equal: #correct.
    (self expect: (it correct: 'x = -2/4') verdict) to equal: #wrongForm.
    (self expect: (it correct: '2x = -1') verdict) to equal: #unreadable
  ]
  testVerdictMessagesAreTranslated [
    I18n locale: #fr.
    (self expect: (self item correct: '5/6') message) to equal: 'Juste !'.
    [I18n locale: #en. (self expect: (self item correct: '5/6') message) to equal: 'Correct!']
      ensure: [I18n locale: #fr]
  ]
]

TestCase subclass: CasTest [
  equivalent [
    ^#(#('2x + 2' '2(x + 1)') #('(x + 1)(x - 1)' 'x² - 1') #('(a + b)^2' 'a^2 + 2ab + b^2') #('1/2x' 'x/2')
       #('1/√2' '√2/2') #('√8' '2√2') #('√3 × √5' '√15') #('1,5' '3/2') #('0.25' '1/4') #('x^-1' '1/x')
       #('(x + 1)/(x - 1)' '(x² + 2x + 1)/(x² - 1)') #('6 ÷ 4' '3/2') #('−3 − x' '-(x + 3)') #('2 · 3x' '6x')
       #('x³' 'x·x·x') #('-x^2' '-(x^2)') #('(2x)^3' '8x^3') #('sqrt(12)' '2sqrt(3)') #('1/(1 + √2)' '√2 - 1')
       #('ab - ba' '0') #('[x + 1] × 2' '2x + 2'))
  ]
  testEquivalent: pair [
    <data: #equivalent>
    (self expect: (Cas equivalent: pair first to: pair last)) to beTrue
  ]
  different [ ^#(#('2x + 2' '2x + 1') #('(a + b)^2' 'a^2 + b^2') #('√2' '2/√2 + 1') #('x/2' '2/x') #('-x^2' '(-x)^2') #('2^3' '6')) ]
  testNotEquivalent: pair [
    <data: #different>
    (self expect: (Cas equivalent: pair first to: pair last)) to beFalse
  ]
  canonical [
    ^{'3x + 5 - 2x + 7' -> 'x + 12'. '(2x - 3)(x + 4)' -> '2x² + 5x - 12'. '(x + 1)^4' -> 'x^4 + 4x³ + 6x² + 4x + 1'.
      '-x/2 + 1/3' -> '-x/2 + 1/3'. 'x - x' -> '0'. '√50' -> '5√2'. '3/6' -> '1/2'. '(a - b)(a + b)' -> 'a² - b²'}
  ]
  "the canonical text is stable and parses back to an equivalent expression"
  testCanonical: assoc [
    <data: #canonical>
    | c |
    c := Cas canonical: assoc key.
    (self expect: c) to equal: assoc value.
    (self expect: (Cas canonical: c)) to equal: c.
    (self expect: (Cas equivalent: c to: assoc key)) to beTrue
  ]
  testForms [
    (self expect: (Cas isExpanded: '2x + 2')) to beTrue.
    (self expect: (Cas isExpanded: '2(x + 1)')) to beFalse.
    (self expect: (Cas isExpanded: '(x + 1)/2')) to beFalse.
    (self expect: (Cas isExpanded: '-(x + 1)')) to beFalse.
    (self expect: (Cas isReduced: 'x² - 3x + 2')) to beTrue.
    (self expect: (Cas isReduced: '3x/2 + 1')) to beTrue.
    (self expect: (Cas isReduced: 'x + 2x')) to beFalse.
    (self expect: (Cas isReduced: 'x·x + 1')) to beFalse.
    (self expect: (Cas isReduced: '2 × 3x')) to beFalse.
    (self expect: (Cas isReduced: '0x + 1')) to beFalse.
    (self expect: (Cas isFactored: '3(x + 2)')) to beTrue.
    (self expect: (Cas isFactored: '(x + 1)(x - 1)')) to beTrue.
    (self expect: (Cas isFactored: '(x + 1)²')) to beTrue.
    (self expect: (Cas isFactored: '-2(x + 1)')) to beTrue.
    (self expect: (Cas isFactored: '1(3x + 6)')) to beFalse.
    (self expect: (Cas isFactored: '3x + 6')) to beFalse.
    (self expect: (Cas isFactored: '3(2 + 1)')) to beFalse.
    (self expect: (Cas isSimplifiedNumber: '-5/6')) to beTrue.
    (self expect: (Cas isSimplifiedNumber: '2,5')) to beTrue.
    (self expect: (Cas isSimplifiedNumber: '10/12')) to beFalse.
    (self expect: (Cas isSimplifiedNumber: '5/1')) to beFalse.
    (self expect: (Cas isSimplifiedNumber: 'x = 1')) to beFalse
  ]
  equations [ ^{'3x + 2 = x - 5' -> (-7/2). '2(x - 1) = x' -> 2. 'x/3 + 1 = 0' -> -3. 'x + 1 = x + 1' -> #all. 'x = x + 1' -> #none. '0,5x = 2' -> 4} ]
  testSolve: assoc [
    <data: #equations>
    (self expect: (Cas solve: assoc key)) to equal: assoc value
  ]
  testSolveRefusesOtherEquations [
    (self expect: [Cas solve: 'x² = 4']) to raise: CasError.
    (self expect: [Cas solve: 'x + y = 1']) to raise: CasError.
    (self expect: [Cas solve: '2 = 2']) to raise: CasError.
    (self expect: [Cas solve: 'x + 1']) to raise: CasError.
    (self expect: (Cas equivalent: '2x = 4' to: 'x + 1 = 3')) to beTrue.
    (self expect: (Cas equivalent: '2x = 4' to: 'x = 3')) to beFalse
  ]
  testEvaluate [
    | b |
    b := Dictionary new. b at: 'x' put: 1/2; at: 'y' put: -3.
    (self expect: (Cas evaluate: '(x + 1)^2 - y' at: b)) to equal: 21/4.
    (self expect: (Cas evaluate: 'sqrt(9/4) + x' at: b)) to equal: 2.
    (self expect: [Cas evaluate: 'z' at: b]) to raise: CasError.
    (self expect: [Cas evaluate: '√2' at: b]) to raise: CasError.
    (self expect: [Cas evaluate: '1/(2x - 1)' at: b]) to raise: CasError
  ]
  unreadable [
    ^{'' . '2 3'. '(x'. 'x)'. 'x +'. '*x'. 'x^x'. '1/0'. 'x/(x - x)'. '0^-1'. '√x'. '√-4'. '#'. 'x == 1'. '2 = 3 = 4'.
      String new: 401 withAll: $1. String new: 31 withAll: $9. 'x^65'. '(x + y + z + 1)^64'. '((x^9)^9)^9'.
      (String new: 50 withAll: $() , 'x' , (String new: 50 withAll: $)). (String new: 45 withAll: $-) , 'x'}
  ]
  "malformed or excessive input raises only CasError"
  testUnreadable: aString [
    <data: #unreadable>
    (self expect: [Cas canonical: aString]) to raise: CasError
  ]
  testBoundsLeaveRoomForRealWork [
    (self expect: (Cas canonical: '(x + 1)^10') size > 20) to beTrue.
    (self expect: (Cas canonical: '99999999999999999999 × 99999999999999999999')) to equal: '9999999999999999999800000000000000000001'.
    (self expect: (Cas canonical: (String new: 30 withAll: $9)) size) to equal: 30.
    (self expect: (Cas equivalent: '(x+1)^64' to: '(x+1)^32 (x+1)^32')) to beTrue
  ]
]

TestCase subclass: GeneratedExercisesTest [
  "a correct answer written differently: the terms of the canonical form in reverse order"
  reversed: aString [
    | p terms |
    p := (Cas normalize: aString) num.
    terms := p sortedMonomials reverse collect: [:t | | q |
      q := CasPoly new. q addMono: (t at: 1) coefficient: (t at: 2). q printString].
    ^terms inject: '' into: [:acc :t | acc isEmpty ifTrue: [t] ifFalse: [acc , ' + (' , t , ')']]
  ]
  "done when: 1,000 generated exercises are corrected without error"
  testAThousandGeneratedExercises [
    <timeout: 600000>
    | gens n |
    gens := ExerciseGenerator all.
    n := 0.
    1 to: 1000 do: [:i | | g it |
      g := gens at: i - 1 \\ gens size + 1.
      it := g itemFor: i * 7919.
      "the answer has the value of the task, checked without the normal form"
      (self expect: (g verify: it)) to beTrue.
      (self expect: (it correct: it answer) verdict) to equal: #correct.
      it distractors do: [:d | | v |
        v := it correct: d last.
        (self expect: v verdict) to equal: #wrong.
        (self expect: v misconception) to equal: d first].
      (self expect: (it correct: '(' , it answer , ') + 1') isCorrect) to beFalse.
      (it form == #reduced) ifTrue: [
        (self expect: (it correct: (self reversed: it answer)) verdict) to equal: #correct.
        (self expect: (it correct: it task) isCorrect) to equal: (Cas isReduced: it task)].
      n := n + 1].
    (self expect: n) to equal: 1000
  ]
]

"requires: Array Attempt Cas CasError CasPoly Dictionary Error ExerciseGenerator I18n Item KnowledgeError
  KnowledgeGraph LearnError Learner LearnerStore Object Set String TestCase"
