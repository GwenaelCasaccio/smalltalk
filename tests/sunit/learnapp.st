"Apprendre (epic #753), step 3 (99-learnapp.st): sessions, screens (checksums of their text) and the
 desktop application played with the keyboard."

TestCase subclass: LearnSessionTest [
  graph [ ^KnowledgeGraph maths ]
  learner [ ^(Learner id: 'ada' name: 'Ada') minutesPerSession: 20; yourself ]

  testASessionIsPlayedToTheEnd [
    | l s n |
    l := self learner.
    s := LearnSession learner: l store: nil graph: self graph day: 1.
    (self expect: s plan size) to equal: 13.
    n := 0.
    [s isOver] whileFalse: [
      s answer: (n odd ifTrue: [s item answer] ifFalse: ['0']).
      (self expect: s feedback notNil) to beTrue.
      (self expect: [s answer: '1']) to raise: LearnError.
      s next. n := n + 1].
    (self expect: n) to equal: 13.
    (self expect: l attempts size) to equal: 13.
    (self expect: s results size) to equal: 13.
    (self expect: (s grade between: 0 and: 20)) to beTrue.
    (self expect: l model startedNotions notEmpty) to beTrue
  ]
  testStoppingEndsTheSession [
    | s |
    s := LearnSession learner: self learner store: nil graph: self graph day: 1.
    s answer: s item answer.
    s stop.
    (self expect: s isOver) to beTrue.
    (self expect: s item) to beNil.
    (self expect: s grade) to equal: 20
  ]
  testAStoredLearnerKeepsItsSession [
    | store l s |
    store := LearnerStore on: '/learn-app'.
    [l := store add: self learner.
     s := LearnSession learner: l store: store graph: self graph day: 1.
     s answer: s item answer. s next.
     s answer: 'faux'.
     (self expect: (store at: 'ada') attempts size) to equal: 2]
      ensure: [store close]
  ]
]

TestCase subclass: LearnScreensTest [
  graph [ ^KnowledgeGraph maths ]
  played [
    | l s |
    l := (Learner id: 'ada' name: 'Ada') minutesPerSession: 15; yourself.
    s := LearnSession learner: l store: nil graph: self graph day: 1.
    [s isOver] whileFalse: [s answer: (s position \\ 3 = 0 ifTrue: ['0'] ifFalse: [s item answer]). s next].
    ^s
  ]
  testScreensShowTheirContent [
    | s text |
    s := self played.
    text := [:name | LearnScreens text: ((LearnScreens learner: s learner graph: self graph session: s) render: name)].
    (self expect: ((text value: #home) indexOfSubstring: 'Bonjour Ada')) to beGreaterThan: 0.
    (self expect: ((text value: #map) indexOfSubstring: '/20')) to beGreaterThan: 0.
    (self expect: ((text value: #map) indexOfSubstring: 'd''abord')) to beGreaterThan: 0.
    (self expect: ((text value: #summary) indexOfSubstring: 'bonnes réponses sur 10')) to beGreaterThan: 0.
    (self expect: ((text value: #session) indexOfSubstring: 'Pas de séance')) to beGreaterThan: 0.
    (self expect: [(LearnScreens learner: s learner graph: self graph session: s) render: #nope]) to raise: LearnError
  ]
  "the screens after a fixed session (French): checksums of their text"
  testScreenChecksums [
    | s |
    I18n locale: #fr.
    s := self played.
    (self expect: (LearnScreens names collect: [:n |
        (LearnScreens checksumOf: ((LearnScreens learner: s learner graph: self graph session: s) render: n)) copyFrom: 1 to: 12]))
      to equal: self class checksums
  ]
  LearnScreensTest class >> checksums [ ^#('da65f5d9add7' '7fe305ec6c75' 'c35436c3cc98' 'ba81f09b36ec') ]
  testScreensAreTranslated [
    | s |
    s := self played.
    [I18n locale: #en.
     (self expect: ((LearnScreens text: ((LearnScreens learner: s learner graph: self graph session: s) render: #home)) indexOfSubstring: 'Hello Ada')) to beGreaterThan: 0]
      ensure: [I18n locale: #fr]
  ]
]

TestCase subclass: LearnToolTest [
  | screen desktop app |
  setUp [
    screen := Screen width: 110 height: 34.
    desktop := Desktop on: screen.
    app := desktop launch: LearnTool.
    app openOn: ((Learner id: 'ada' name: 'Ada') minutesPerSession: 20; yourself) store: nil day: 1
  ]
  tearDown [ app quit ]
  ctrl: aCharacter [ ^aCharacter value + 67108864 ]
  screenText [ desktop draw. ^screen lines inject: '' into: [:a :l | a , l , (String new: 1 withAll: (Character value: 10))] ]
  shows: aString [ ^(self screenText indexOfSubstring: aString) > 0 ]
  type: aString [ aString do: [:ch | desktop handleEvent: ch value] ]

  testOpensOnHome [
    (self expect: (self shows: 'Bonjour Ada')) to beTrue.
    (self expect: app screen) to equal: #home
  ]
  "done when: a 20-minute session is played end to end with the keyboard"
  testATwentyMinuteSessionWithTheKeyboard [
    <timeout: 120000>
    | n |
    desktop handleEvent: (self ctrl: $s).
    (self expect: app session plan size) to equal: 13.
    (self expect: (self shows: 'Question 1/13')) to beTrue.
    (self expect: (self shows: 'Ta réponse')) to beTrue.
    n := 0.
    [app session isOver or: [n > 20]] whileFalse: [
      self type: app session item answer.
      desktop handleEvent: Key enter.
      (self expect: (self shows: 'Juste !')) to beTrue.
      desktop handleEvent: Key enter.
      n := n + 1].
    (self expect: n) to equal: 13.
    (self expect: app screen) to equal: #summary.
    (self expect: (self shows: '13 bonnes réponses sur 13 : 20/20')) to beTrue.
    (self expect: app learner attempts size) to equal: 13.
    (self expect: app day) to equal: 2
  ]
  testAWrongAnswerShowsTheExpectedOneAndTheConfusion [
    | it |
    desktop handleEvent: (self ctrl: $s).
    it := app session item.
    self type: (it distractors isEmpty ifTrue: ['0'] ifFalse: [it distractors first last]).
    desktop handleEvent: Key enter.
    (self expect: (self shows: 'Pas tout à fait')) to beTrue.
    (self expect: (self shows: 'Réponse attendue')) to beTrue.
    it distractors isEmpty ifFalse: [(self expect: (self shows: 'Confusion possible')) to beTrue]
  ]
  testEscapeEndsTheSession [
    desktop handleEvent: (self ctrl: $s).
    desktop handleEvent: Key escape.
    (self expect: app session isOver) to beTrue.
    (self expect: app screen) to equal: #summary
  ]
  "step 6: ? opens the teacher on the question, the portrait in the figure pane; Escape goes back"
  testTheTeacherIsReachableWithQuestionMark [
    | it |
    desktop handleEvent: (self ctrl: $s).
    it := app session item.
    self type: '?'.
    desktop handleEvent: Key enter.
    (self expect: app screen) to equal: #tutor.
    (self expect: (self shows: 'Bonjour Ada, je suis Claire')) to beTrue.
    (self expect: app figure scene notNil) to beTrue.
    self type: 'la solution'.
    desktop handleEvent: Key enter.
    (self expect: ((LearnScreens text: app view items) indexOfSubstring: 'après une tentative')) to beGreaterThan: 0.
    (self expect: ((LearnScreens text: app view items) indexOfSubstring: 'Premier indice')) to beGreaterThan: 0.
    (self expect: ((LearnScreens checksumOf: app view items) copyFrom: 1 to: 12)) to equal: self class tutorChecksum.
    desktop handleEvent: Key escape.
    (self expect: app screen) to equal: #session.
    (self expect: app dialogue) to beNil.
    (self expect: app session item == it) to beTrue.
    (self expect: app session results size) to equal: 0
  ]
  "step 7: one-click report of an error in the exercise, after the verdict"
  testReportAnErrorInOneClick [
    | it |
    desktop handleEvent: (self ctrl: $s).
    it := app session item.
    self type: it answer.
    desktop handleEvent: Key enter.
    (self expect: ((LearnScreens text: app view items) indexOfSubstring: 'Signaler une erreur')) to beGreaterThan: 0.
    app act: (app view items detect: [:l | l action = #(#report)]).
    self type: 'ambigu'.
    desktop handleEvent: Key enter.
    (self expect: app reports reports size) to equal: 1.
    (self expect: app reports reports first seed) to equal: it seed.
    (self expect: app reports reports first text) to equal: 'ambigu'
  ]
  "the language model is off by default, turned on from the settings, kept in the store"
  testTheLanguageModelIsOffByDefault [
    (self expect: app settings useModel) to beFalse.
    (self expect: app tutorClient) to beNil.
    desktop handleEvent: (self ctrl: $p).
    (self expect: app screen) to equal: #settings.
    (self expect: ((LearnScreens text: app view items) indexOfSubstring: 'Désactivé')) to beGreaterThan: 0.
    (self expect: ((LearnScreens checksumOf: app view items) copyFrom: 1 to: 12)) to equal: self class settingsChecksum
  ]
  testSettingsAreKeptInTheStore [
    | store l |
    store := LearnerStore on: 'learn-settings'.
    [l := store add: (Learner id: 'ada' name: 'Ada').
     app openOn: l store: store day: 1.
     app act: (LearnLine text: '' action: #(#toggleModel)).
     (self expect: app settings useModel) to beTrue.
     (self expect: app tutorClient notNil) to beTrue.
     app settings command: '/opt/claude/bin/claude'; model: 'claude-opus-5-5'; timeoutSeconds: 30.
     (self expect: app tutorClient command argv first) to equal: '/opt/claude/bin/claude'.
     (self expect: (LearnSettings for: store) useModel) to beTrue.
     (self expect: (LearnSettings for: store) model) to equal: 'claude-opus-5-5'.
     (self expect: (LearnSettings for: store) llmCommand timeoutMs) to equal: 30000.
     (self expect: ((LearnSettings for: store) llmCommand argv includes: '--model')) to beTrue]
      ensure: [store close]
  ]
  testBadSettingsAreRefused [
    | s |
    s := LearnSettings new.
    (self expect: [s command: '-rf']) to raise: LearnError.
    (self expect: [s command: 'a b']) to raise: LearnError.
    (self expect: [s model: '--help']) to raise: LearnError.
    (self expect: [s timeoutSeconds: 0]) to raise: LearnError.
    (self expect: s command) to equal: 'claude'.
    s model: ''.
    (self expect: s model) to beNil
  ]
  "on, with a command that is missing: the teacher falls back on its built-in lines"
  testAMissingCommandFallsBackOnTheBuiltInLines [
    | turns |
    app settings useModel: true; command: 'no-such-claude'.
    desktop handleEvent: (self ctrl: $s).
    self type: '?'.
    desktop handleEvent: Key enter.
    (self expect: app dialogue notNil) to beTrue.
    turns := app dialogue say: 'pourquoi ?'.
    (self expect: turns first kind) to equal: #reply.
    (self expect: (turns first text includesSubstring: 'indice')) to beTrue
  ]
  "the virtual titration is played from the application: drops, pH, indicator and curve"
  testTheVirtualTitrationIsPlayable [
    | before |
    desktop handleEvent: (self ctrl: $l).
    (self expect: app screen) to equal: #lab.
    (self expect: ((LearnScreens text: app view items) indexOfSubstring: 'virtuelle')) to beGreaterThan: 0.
    before := app lab pH.
    app act: (LearnLine text: '' action: {#pour. 5}).
    app act: (LearnLine text: '' action: {#pour. 5}).
    app act: (LearnLine text: '' action: {#pour. 5}).
    (self expect: app lab pH > before) to beTrue.
    (self expect: app lab colour first) to equal: 'jaune'.
    6 timesRepeat: [app act: (LearnLine text: '' action: {#pour. 1})].
    (self expect: app lab colour first) to equal: 'bleu'.
    (self expect: app figure scene notNil) to beTrue.
    (self expect: ((LearnScreens checksumOf: app view items) copyFrom: 1 to: 12)) to equal: self class labChecksum.
    app act: (LearnLine text: '' action: #(#refill)).
    (self expect: app lab added) to equal: 0
  ]
  LearnToolTest class >> labChecksum [ ^'f146d903ed4f' ]
  LearnToolTest class >> settingsChecksum [ ^'1ee09f61fe35' ]
  LearnToolTest class >> tutorChecksum [ ^'783a23ef1a27' ]
  testTheMapIsReachable [
    desktop handleEvent: (self ctrl: $m).
    (self expect: app screen) to equal: #map.
    (self expect: (self shows: 'Carte des notions')) to beTrue
  ]
]

"requires: Array Character Desktop I18n Key KnowledgeGraph LearnError LearnScreens LearnSession LearnTool
  Learner LearnerStore LearnLine LearnSettings Screen String TestCase"
