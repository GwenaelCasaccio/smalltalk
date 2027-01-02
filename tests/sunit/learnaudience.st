"Apprendre (epic #753), step 11 (99-learnaudience.st): profiles, paths, accessibility. Done when:
 the same chapter yields 4 distinct paths depending on the profile."

TestCase subclass: AudienceTest [
  learner: audience goal: goal [
    | l |
    l := Learner id: 'ada-42' name: 'Ada Lovelace'.
    l audience: audience. goal isNil ifFalse: [l goal: goal].
    ^l
  ]
  profiles [ ^{#child -> nil. #teen -> nil. #student -> nil. #adult -> nil} ]
  "the done-when: four profiles, four different paths through the same chapter"
  testTheSameChapterYieldsFourDistinctPaths [
    | ch paths |
    ch := Chapter fractions.
    paths := AudienceProfile kinds collect: [:k | ChapterPath chapter: ch profile: (AudienceProfile kind: k access: nil)].
    (self expect: (paths collect: [:p | p signature]) asSet size) to equal: 4.
    (self expect: (paths collect: [:p | p lines]) asSet size) to equal: 4.
    (self expect: (paths collect: [:p | p steps first register]) asArray) to equal: #(#concrete #standard #formal #standard).
    (self expect: paths last steps first kind) to equal: #placement.
    (self expect: (paths first signature includes: #figure)) to beTrue.
    (self expect: ((paths at: 3) signature includes: #reading)) to beTrue.
    (self expect: ((paths at: 2) signature includes: #quiz)) to beTrue.
    (self expect: ((paths collect: [:p | (Sha256 hexDigestOf: (p lines inject: '' into: [:a :b | a , b])) copyFrom: 1 to: 4]) inject: '' into: [:a :b | a , b]))
      to equal: self class pathsChecksum
  ]
  AudienceTest class >> pathsChecksum [ ^'2245933e9b0d89a9' ]
  testLearnersGetTheirProfile [
    (self expect: (AudienceProfile for: (self learner: #child goal: nil) access: nil) kind) to equal: #child.
    (self expect: (AudienceProfile for: (self learner: #teen goal: #university) access: nil) kind) to equal: #student.
    (self expect: (AudienceProfile for: (self learner: #teacher goal: nil) access: nil) kind) to equal: #adult.
    (self expect: (AudienceProfile for: (self learner: #adult goal: #university) access: nil) showsUniversity) to beTrue.
    (self expect: [AudienceProfile kind: #robot access: nil]) to raise: LearnError
  ]
  "the model gets the profile in words: never the name, the id or the answers"
  testTheSummaryHasNoNameNorHistory [
    | l s |
    l := self learner: #teen goal: nil.
    l addTaste: 'football'.
    l record: (Attempt item: ((ExerciseGenerator forKind: #'fraction-sum') itemFor: 1) response: 'réponse-secrète-7/12' verdict: (Verdict verdict: #wrong misconception: nil detail: nil) time: 30).
    s := (AudienceProfile for: l access: (Accessibility new dyscalculia: true; yourself)) summary.
    #('Ada' 'Lovelace' 'ada-42' 'secrète' '7/12') do: [:w | (self expect: (s includesSubstring: w)) to beFalse].
    (self expect: (s includesSubstring: 'football')) to beTrue.
    (self expect: (s includesSubstring: 'dyscalculie')) to beTrue.
    (self expect: (s includesSubstring: 'Registre : courant')) to beTrue
  ]
  testNoTimerIsImposed [
    | p a |
    p := AudienceProfile kind: #teen access: nil.
    (self expect: (p timeLimitFor: 60)) to beNil.
    a := Accessibility new noTimer: false; yourself.
    (self expect: ((AudienceProfile kind: #teen access: a) timeLimitFor: 60)) to equal: 60.
    a dyslexia: true.
    (self expect: ((AudienceProfile kind: #teen access: a) timeLimitFor: 60)) to equal: 80.
    (self expect: ((ChapterPath chapter: Chapter fractions profile: p) lines last)) to equal: 'Aucun chronomètre imposé.'
  ]
  testAccessibilityIsKeptInTheStore [
    | store a |
    store := LearnerStore on: 'learn-access'.
    [a := Accessibility new fontScale: 3/2; highContrast: true; dyslexia: true; yourself.
     a save: 'ada' in: store.
     (self expect: (Accessibility of: 'ada' in: store) fontScale) to equal: 3/2.
     (self expect: (Accessibility of: 'ada' in: store) dyslexia) to beTrue.
     (self expect: (Accessibility of: 'bob' in: store) dyslexia) to beFalse.
     (self expect: (Accessibility of: 'ada' in: nil) highContrast) to beFalse]
      ensure: [store close].
    (self expect: [Accessibility new fontScale: 7]) to raise: LearnError
  ]
  testABadChapter [
    (self expect: [Chapter name: 'x' graph: KnowledgeGraph maths notions: #(#atlantis)]) to raise: LearnError.
    (self expect: [Chapter name: 'x' graph: KnowledgeGraph maths notions: #()]) to raise: LearnError
  ]
]

TestCase subclass: PresenterTest [
  spelled [ ^{0 -> 'zéro'. 1 -> 'un'. 17 -> 'dix-sept'. 21 -> 'vingt et un'. 71 -> 'soixante et onze'. 77 -> 'soixante-dix-sept'. 80 -> 'quatre-vingts'.
    81 -> 'quatre-vingt-un'. 91 -> 'quatre-vingt-onze'. 100 -> 'cent'. 200 -> 'deux cents'. 201 -> 'deux cent un'. 1000 -> 'mille'.
    80000 -> 'quatre-vingt mille'. 200000 -> 'deux cent mille'. 1789 -> 'mille sept cent quatre-vingt-neuf'. 999999 -> 'neuf cent quatre-vingt-dix-neuf mille neuf cent quatre-vingt-dix-neuf'} ]
  testNumbersInWords: d [
    <data: #spelled>
    (self expect: (FrenchNumbers spell: d key)) to equal: d value
  ]
  testDyscalculia [
    | p |
    p := Presenter access: (Accessibility new dyscalculia: true; yourself).
    (self expect: (p present: 'Un billet de 12345 places, 2,5 € et 7 chats.') first)
      to equal: 'Un billet de 12 345 (douze mille trois cent quarante-cinq) places, 2,5 € et 7 chats.'
  ]
  testDyslexia [
    | lines |
    lines := (Presenter access: (Accessibility new dyslexia: true; yourself)) present: 'Pour additionner deux fractions, on les réduit au même dénominateur puis on additionne les numérateurs. On simplifie ensuite.'.
    (self expect: lines size) to equal: 4.
    lines do: [:l | (self expect: l size <= 60) to beTrue].
    (self expect: lines last) to equal: 'On simplifie ensuite.'
  ]
  testNothingChangesByDefault [
    (self expect: ((Presenter access: Accessibility new) present: '12345 élèves.')) to equal: #('12345 élèves.')
  ]
  testLargeTextsAndContrast [
    | sc out |
    sc := MathsFigures percentBar: 75.
    out := (Presenter access: (Accessibility new fontScale: 2; highContrast: true; yourself)) scene: sc.
    (self expect: out shapes size) to equal: sc shapes size.
    (self expect: ((out shapes select: [:s | s isText]) collect: [:t | t size]) asArray)
      to equal: ((sc shapes select: [:s | s isText]) collect: [:t | t size * 2]) asArray.
    (self expect: (out shapes allSatisfy: [:s | s style stroke isNil or: [s style stroke = 0]])) to beTrue.
    (self expect: (out fingerprint copyFrom: 1 to: 8)) to equal: self class contrastChecksum
  ]
  PresenterTest class >> contrastChecksum [ ^'be7f86f3' ]
]

"requires: Accessibility Array Attempt AudienceProfile Chapter ChapterPath ExerciseGenerator FrenchNumbers KnowledgeGraph LearnError Learner
  LearnerStore MathsFigures Presenter Sha256 TestCase Verdict"
