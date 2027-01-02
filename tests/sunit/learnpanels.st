"Apprendre (epic #753), steps 10 to 12 (99-learnpanels.st): history, chapter path, accessibility and
 class screens of the application."

TestCase subclass: LearnPanelsTest [
  | desktop app store |
  setUp [
    I18n locale: #fr.
    store := LearnerStore on: 'learn-panels-' , self selector.
    desktop := Desktop on: (Screen width: 110 height: 34).
    app := desktop launch: LearnTool
  ]
  tearDown [ app quit. store close ]
  open: anId audience: aSymbol [
    | l |
    l := (store includes: anId) ifTrue: [store at: anId] ifFalse: [store add: ((Learner id: anId name: anId asUppercase) audience: aSymbol; yourself)].
    app openOn: l store: store day: 1
  ]
  text [ ^LearnScreens text: app view items ]
  shows: aString [ (self expect: (self text includesSubstring: aString) -> aString) to equal: true -> aString ]
  "chooses the first line that holds aString"
  choose: aString [ app act: (app view items detect: [:l | l action notNil and: [l text includesSubstring: aString]]) ]
  type: aString [ aString do: [:ch | desktop handleEvent: ch value]. desktop handleEvent: Key enter ]
  checksum [ ^(LearnScreens checksumOf: app view items) copyFrom: 1 to: 12 ]

  testHistoryShowsDatesAndSourcesOfTheCorpus [
    self open: 'ada' audience: #teen.
    self choose: 'Histoire'.
    self shows: 'Rome et la Gaule (texte à relire)'.
    (self expect: app figure scene notNil) to beTrue.
    self choose: 'La Révolution'.
    self shows: '14 juillet 1789 — Prise de la Bastille'.
    (self expect: self checksum) to equal: self class periodChecksum.
    self choose: 'Prise de la Bastille'.
    self shows: 'Source : Wikipédia (fr), « Prise de la Bastille »'.
    (self expect: app figure scene notNil) to beTrue.
    self choose: 'La Révolution'.
    self choose: 'Toutes les périodes'.
    self choose: 'Faire corriger'.
    self type: 'Waterloo date de 1814.'.
    self shows: '18 juin 1815'.
    self shows: 'Bataille de Waterloo »'.
    self choose: 'Retour'.
    (self expect: app screen) to equal: #home
  ]
  LearnPanelsTest class >> periodChecksum [ ^'adda5577f978' ]
  LearnPanelsTest class >> accessChecksum [ ^'06f45b22746a' ]
  testAChapterIsFollowed [
    self open: 'kid' audience: #child.
    self choose: 'Le chapitre'.
    self shows: 'parcours enfant'.
    self choose: 'Leçon avec des images'.
    self shows: 'Retour au chapitre'.
    self choose: 'Retour au chapitre'.
    self choose: '3 exercices'.
    (self expect: app screen) to equal: #session.
    (self expect: app session plan size) to equal: 3.
    3 timesRepeat: [self type: app session item answer. desktop handleEvent: Key enter].
    (self expect: app screen) to equal: #summary.
    self shows: '3 bonnes réponses sur 3'
  ]
  testAccessibilityIsAppliedAndKept [
    self open: 'ada' audience: #teen.
    self choose: 'Accessibilité'.
    (self expect: self checksum) to equal: self class accessChecksum.
    self choose: 'Lignes courtes'.
    self choose: 'Contraste'.
    self choose: 'Taille du texte'.
    self shows: '125 %'.
    (self expect: (app view items allSatisfy: [:l | l text codePoints size <= (Presenter lineWidth + 2)])) to beTrue.
    (self expect: (Accessibility of: 'ada' in: store) dyslexia) to beTrue.
    (self expect: (Accessibility of: 'ada' in: store) highContrast) to beTrue.
    "another learner has their own settings; the teacher's model is told of them"
    self open: 'bob' audience: #teen.
    (self expect: app access dyslexia) to beFalse.
    self open: 'ada' audience: #teen.
    (self expect: app access dyslexia) to beTrue.
    (self expect: (((Tutor forLearner: app learner client: nil graph: KnowledgeGraph maths) access: app access; yourself) profileSummary includesSubstring: 'dyslexie')) to beTrue
  ]
  "the teacher creates a group, adds a learner and gives an assignment; the learner does it and
   decides what is seen; the teacher reads the frequent errors"
  testATeacherAndALearner [
    <timeout: 60000>
    self open: 'ada' audience: #teen.
    self open: 'prof' audience: #teacher.
    self choose: 'Devoirs et classe'.
    self choose: 'Créer un groupe'. self type: '4e B'.
    self shows: 'Groupe 4e B : 0 élèves'.
    self choose: 'Ajouter un élève'. self type: 'ada'.
    self choose: 'Donner un devoir'. self type: 'fraction-sum 3'.
    self shows: 'Devoir 1'.
    self choose: 'Donner un devoir'. self type: 'atlantide 3'.
    (self expect: (app view items count: [:l | l text includesSubstring: 'Devoir '])) to equal: 1.
    self open: 'ada' audience: #teen.
    self choose: 'Devoirs et classe'.
    self shows: 'prof : rien'.
    self choose: 'prof : rien'. self choose: 'prof : mes progrès'.
    self shows: 'mes progrès et mes erreurs'.
    self choose: '3 exercices'.
    self type: (app session item distractors detect: [:d | d first == #'add-denominators']) last.
    self shows: 'Donné par ton professeur'.
    desktop handleEvent: Key enter.
    2 timesRepeat: [self type: app session item answer. desktop handleEvent: Key enter].
    self open: 'prof' audience: #teacher.
    self choose: 'Devoirs et classe'.
    self choose: 'Devoir 1'.
    self shows: 'ADA : 2/3 justes'.
    self shows: 'Additionner les numérateurs'
  ]
  testAssignmentsInOtherSubjects [
    <timeout: 120000>
    | room a |
    self open: 'ada' audience: #teen.
    room := Classroom on: store.
    room createGroup: 'g' name: 'G' teacher: 'prof'. room add: 'ada' to: 'g'.
    #(#chronology #'free-fall' #'molar-mass') do: [:n |
      a := room assign: n to: 'g' count: 2 day: 1 by: 'prof'.
      app doAssignment: a id.
      (self expect: app session graph subject) to equal: a graph subject.
      "the teacher of the subject gives a hint and a close exercise"
      self type: '?'.
      self type: 'indice'.
      self type: app session item answer.
      (self expect: app dialogue item ~~ app session item) to beTrue.
      desktop handleEvent: Key escape.
      2 timesRepeat: [self type: app session item answer. desktop handleEvent: Key enter].
      self shows: '2 bonnes réponses sur 2']
  ]
  testReviewsAreKept [
    | n |
    self open: 'prof' audience: #teacher.
    self choose: 'Devoirs et classe'. self choose: 'Contenus à relire'.
    n := app reviewQueue entries size.
    self choose: 'Relu : La Révolution'.
    (self expect: app reviewQueue entries size) to equal: n - 1.
    self open: 'prof' audience: #teacher.
    app showHistory.
    self shows: 'La Révolution et l''Empire'.
    (self expect: (self text includesSubstring: 'La Révolution et l''Empire (texte')) to beFalse
  ]
  testOnlyDeclaredActionsRun [
    self open: 'ada' audience: #teen.
    (self expect: [app act: (LearnLine text: '' action: #(#panel #quit))]) to raise: LearnError
  ]
]

"requires: Accessibility Classroom Desktop I18n Key KnowledgeGraph LearnError LearnLine LearnScreens LearnTool Learner LearnerStore
  Presenter Screen TestCase Tutor"
