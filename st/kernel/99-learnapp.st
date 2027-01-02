"Apprendre (epic #753), step 3: the console application.
 - LearnSession: a session being played: its plan (SessionPlanner), the current item, the answers;
   each answer is judged, recorded as an Attempt and fed to the learner's model (through the
   LearnerStore when the learner is stored). A session ends when its plan is done or on demand.
 - LearnScreens: the home, the session, the notion map with the reason of each state, and the
   session summary, rendered as lines of text (LearnLine: text and an optional action), the same at
   the terminal and in the native GUI; a screen's checksum is the SHA-256 of its text.
 - Grades (user decision): a notion's grade out of 20 is shown next to its mastery bar; the summary
   gives the session's grade out of 20.
 - LearnTool: an Application, the list of screens on the left and the lines of the chosen screen on
   the right. Ctrl-S starts a session; each item opens a prompt for the answer; Enter after the
   feedback goes on; Escape on the prompt ends the session (the summary is shown).
 - Learner-facing words are I18n keys (French first)."

Object subclass: LearnLine [
  | text action |
  LearnLine class >> text: aString [ ^self new setText: aString action: nil ]
  LearnLine class >> text: aString action: anArray [ ^self new setText: aString action: anArray ]
  setText: aString action: anArray [ text := aString. action := anArray ]
  text [ ^text ]
  action [ ^action ]
  displayString [ ^text ]
  printOn: aStream [ aStream nextPutAll: text ]
]

Object subclass: LearnSession [
  | learner store graph plan index item results day feedback |
  LearnSession class >> learner: aLearner store: aStoreOrNil graph: aGraph day: anInteger [
    ^self new setLearner: aLearner store: aStoreOrNil graph: aGraph day: anInteger
  ]
  setLearner: aLearner store: aStoreOrNil graph: aGraph day: anInteger [
    learner := aLearner. store := aStoreOrNil. graph := aGraph. day := anInteger.
    plan := (SessionPlanner graph: graph model: learner model day: day minutes: learner minutesPerSession learner: learner id) plan.
    index := 0. results := OrderedCollection new.
    self next
  ]
  learner [ ^learner ]
  graph [ ^graph ]
  plan [ ^plan ]
  day [ ^day ]
  "the current activity and item (nil when over)"
  activity [ ^(index between: 1 and: plan size) ifTrue: [plan at: index] ifFalse: [nil] ]
  item [ ^item ]
  position [ ^index ]
  results [ ^results ]
  "the verdict of the last answer, until next"
  feedback [ ^feedback ]
  isOver [ ^index > plan size ]
  next [
    feedback := nil.
    index := index + 1.
    item := self isOver ifTrue: [nil] ifFalse: [(plan at: index) item]
  ]
  answer: aString [
    | v a |
    (self isOver or: [feedback notNil]) ifTrue: [^LearnError signal: 'learn: no question waiting'].
    v := item correct: aString.
    a := Attempt item: item response: aString verdict: v time: day.
    store isNil
      ifTrue: [learner record: a. learner model observe: a day: day]
      ifFalse: [store update: learner do: [:l | l record: a. l model observe: a day: day]].
    results add: {self activity. v}.
    feedback := v.
    ^v
  ]
  stop [ index := plan size + 1. item := nil. feedback := nil ]
  correctCount [ ^results count: [:r | (r at: 2) isCorrect] ]
  "grade of the session out of 20 (right answers only)"
  grade [ results isEmpty ifTrue: [^0]. ^(self correctCount * 20 / results size) rounded ]
  misconceptionsSeen [ ^(results collect: [:r | (r at: 2) misconception]) asSet reject: [:m | m isNil] ]
]

Object subclass: LearnScreens [
  | learner graph session lines |
  LearnScreens class >> names [ ^#(#home #session #map #summary) ]
  LearnScreens class >> learner: aLearner graph: aGraph session: aSession [ ^self new setLearner: aLearner graph: aGraph session: aSession ]
  LearnScreens class >> text: lines [
    | s |
    s := WriteStream on: String new.
    lines do: [:l | s nextPutAll: l text; nl].
    ^s contents
  ]
  LearnScreens class >> checksumOf: lines [ ^Sha256 hexDigestOf: (self text: lines) ]
  setLearner: aLearner graph: aGraph session: aSession [ learner := aLearner. graph := aGraph. session := aSession ]
  t: aKey [ ^I18n text: aKey ]
  t: aKey with: assocs [ ^I18n text: aKey arguments: assocs ]
  add: aString [ lines add: (LearnLine text: aString) ]
  add: aString action: anArray [ lines add: (LearnLine text: aString action: anArray) ]
  render: aScreen [
    lines := OrderedCollection new.
    (LearnScreens names includes: aScreen) ifFalse: [^LearnError signal: 'learn: no screen ' , aScreen printString].
    self perform: (aScreen , 'Screen') asSymbol.
    ^lines asArray
  ]
  "a bar of 10 cells and the grade out of 20"
  bar: known [
    | n |
    n := (known * 10) rounded.
    ^(String new: n withAll: $#) , (String new: 10 - n withAll: $.)
  ]
  homeScreen [
    | started |
    self add: (self t: #'learn.ui.hello' with: {#name -> learner name}).
    self add: (self t: #'learn.ui.profile' with: {#level -> learner level. #minutes -> learner minutesPerSession}).
    self add: ''.
    self add: (self t: #'learn.ui.start') action: #(#start).
    self add: (self t: #'learn.ui.openMap') action: #(#map).
    self add: ''.
    started := learner model startedNotions.
    self add: (self t: #'learn.ui.progress' with: {#mastered -> (started count: [:id | learner model isMastered: id]). #started -> started size. #total -> graph size})
  ]
  sessionScreen [
    | a |
    (session isNil or: [session isOver]) ifTrue: [^self add: (self t: #'learn.ui.noSession') action: #(#start)].
    a := session activity.
    self add: (self t: #'learn.ui.question' with: {#n -> session position. #total -> session plan size.
      #kind -> (self t: ('learn.activity.' , a kind) asSymbol). #notion -> (graph at: a notion) name}).
    self add: '  ' , (self t: a reason).
    self add: ''.
    self add: session item statement.
    self add: ''.
    session feedback isNil
      ifTrue: [self add: (self t: #'learn.ui.answerHere') action: #(#answer). self add: (self t: #'learn.ui.askTutor') action: #(#tutor)]
      ifFalse: [self feedbackLines: session feedback. self add: ''. self add: (self t: #'learn.ui.continue') action: #(#next).
        self add: (self t: #'learn.ui.report') action: #(#report)]
  ]
  feedbackLines: v [
    | n |
    self add: v message.
    v verdict == #wrongForm ifTrue: [self add: '  ' , (self t: #'learn.ui.expectedForm' with: {#form -> (self t: v detail)})].
    v isCorrect ifFalse: [self add: '  ' , (self t: #'learn.ui.expected' with: {#answer -> session item answer})].
    v misconception isNil ifFalse: [
      n := graph notionOfMisconception: v misconception.
      self add: '  ' , (self t: #'learn.ui.misconception' with: {#text -> (n describeMisconception: v misconception)})]
  ]
  "each notion: bar, grade, state and its reason"
  mapScreen [
    self add: (self t: #'learn.ui.mapTitle').
    (Notion levels select: [:l | (graph atLevel: l) notEmpty]) do: [:lv |
      self add: ''.
      self add: lv asString.
      (graph atLevel: lv) do: [:n | | m known |
        m := learner model masteryOf: n id.
        known := m isNil ifTrue: [0] ifFalse: [m known].
        self add: '  ' , (self bar: known) , ' ' , (self gradeText: m) , '  ' , n name , ' — ' , (self reasonOf: n) action: {#notion. n id}]]
  ]
  gradeText: aMastery [
    aMastery isNil ifTrue: [^' --/20'].
    ^(aMastery grade printPaddedWith: $  to: 3) , '/20'
  ]
  "why a notion is in its state"
  reasonOf: n [
    | model missing fragile |
    model := learner model.
    (model isMastered: n id) ifTrue: [
      ^((model memoryOf: n id) notNil and: [(model memoryOf: n id) isDue: (session ifNil: [0] ifNotNil: [:s | s day])])
        ifTrue: [self t: #'learn.state.review'] ifFalse: [self t: #'learn.state.mastered']].
    fragile := (graph prerequisitesOf: n id) select: [:p | model isFragile: p id].
    fragile isEmpty ifFalse: [^self t: #'learn.state.fragile' with: {#notions -> (self names: fragile)}].
    (model masteryOf: n id) notNil ifTrue: [^self t: #'learn.state.inProgress'].
    missing := (graph prerequisitesOf: n id) reject: [:p | model isMastered: p id].
    missing isEmpty ifTrue: [^self t: #'learn.state.ready'].
    ^self t: #'learn.state.locked' with: {#notions -> (self names: missing)}
  ]
  names: notions [ ^notions inject: '' into: [:acc :n | acc isEmpty ifTrue: [n name] ifFalse: [acc , ', ' , n name]] ]
  summaryScreen [
    | ms |
    session isNil ifTrue: [^self add: (self t: #'learn.ui.noSummary')].
    self add: (self t: #'learn.ui.summaryTitle').
    self add: (self t: #'learn.ui.summaryScore' with: {#right -> session correctCount. #total -> session results size. #grade -> session grade}).
    self add: ''.
    (session results collect: [:r | (r at: 1) notion]) asSet asArray sort do: [:id | | m |
      m := learner model masteryOf: id.
      self add: '  ' , (self bar: m known) , ' ' , (self gradeText: m) , '  ' , (graph at: id) name].
    ms := session misconceptionsSeen.
    ms isEmpty ifFalse: [
      self add: ''.
      self add: (self t: #'learn.ui.toWorkOn').
      ms asArray sort do: [:m | self add: '  ' , ((graph notionOfMisconception: m) describeMisconception: m)]]
  ]
]

Application subclass: LearnTool [
  | store learner graph session screens view figure status screen day dialogue client reports |
  LearnTool class >> appName [ ^'Apprendre' ]
  LearnTool class >> appInitial [ ^$K ]
  LearnTool class >> appDescription [ ^'apprentissage adaptatif : maths, séances, carte des notions' ]
  LearnTool class >> appCategory [ ^'Apprendre' ]
  LearnTool class >> defineActions: a [
    | act |
    super defineActions: a.
    act := [:name :label :blk | (a name: name label: label do: blk) category: 'Séance'; yourself].
    act value: #startSession value: 'Commencer une séance' value: [:t | t startSession].
    act value: #stopSession value: 'Terminer la séance' value: [:t | t stopSession].
    act value: #showMap value: 'Carte des notions' value: [:t | t showScreen: #map]
  ]
  LearnTool class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'Ctrl-S' to: #startSession.
    k bind: 'Ctrl-T' to: #stopSession.
    k bind: 'Ctrl-M' to: #showMap
  ]
  "the default learner: a local one, kept in memory until a store is given"
  start [ self openOn: (Learner id: 'local' name: 'Élève') store: nil day: 0 ]
  "the window is made once; openOn:store:day: again changes the learner"
  openOn: aLearner store: aStoreOrNil day: anInteger [
    | h v right |
    learner := aLearner. store := aStoreOrNil. day := anInteger. session := nil.
    graph isNil ifTrue: [graph := KnowledgeGraph maths].
    view isNil ifTrue: [
      screens := ListView new.
      screens displayBlock: [:s | I18n text: ('learn.screen.' , s) asSymbol].
      screens items: LearnScreens names.
      screens onSelect: [:s | self show: s].
      view := ListView new.
      view onOpen: [:line | self act: line].
      figure := VecView new.
      status := StatusBar new.
      right := Vertical new.
      right add: view size: (Constraint fr: 1).
      right add: figure size: (Constraint fixed: 0).
      h := Horizontal new.
      h add: screens size: (Constraint fixed: 18).
      h add: right size: (Constraint fr: 1).
      v := Vertical new.
      v add: h size: (Constraint fr: 1).
      v add: status size: (Constraint fixed: 1).
      self open: v title: (I18n ui: self class appName).
      self mainWindow focusView: view].
    self showScreen: #home.
    ^self
  ]
  learner [ ^learner ]
  session [ ^session ]
  "the teacher's dialogue while it is open, else nil"
  dialogue [ ^dialogue ]
  "reports of errors (ReportBox): in the store's database when there is a store"
  reports [ ^reports ifNil: [reports := store isNil ifTrue: [ReportBox new] ifFalse: [ReportBox on: store db]] ]
  "the language model of the teacher (an LlmClient), or nil for the built-in teacher"
  client: anLlmClientOrNil [ client := anLlmClientOrNil ]
  screen [ ^screen ]
  view [ ^view ]
  "the figure pane: the scene of the current item on the session screen; no room taken without one"
  figure [ ^figure ]
  showFigure: aSceneOrNil [
    | h |
    figure scene: aSceneOrNil.
    h := aSceneOrNil isNil ifTrue: [0] ifFalse: [12].
    figure layoutSize value = h ifTrue: [^self].
    figure layoutSize: (Constraint fixed: h).
    figure parent isNil ifFalse: [figure parent layout. figure parent invalidate]
  ]
  day [ ^day ]
  day: anInteger [ day := anInteger ]
  lines: aScreen [ ^(LearnScreens learner: learner graph: graph session: session) render: aScreen ]
  show: aScreen [
    screen := aScreen.
    view items: (self lines: aScreen).
    self showFigure: ((aScreen == #session and: [session notNil and: [session isOver not and: [session item notNil]]])
      ifTrue: [session item figure] ifFalse: [nil]).
    view selectSilently: (((1 to: view items size) detect: [:i | (view items at: i) action notNil] ifNone: [1]) max: 1).
    status left: (I18n text: #'learn.ui.status' arguments: {#name -> learner name. #day -> day})
  ]
  showScreen: aScreen [ screens selectSilently: (LearnScreens names indexOf: aScreen). self show: aScreen ]
  act: aLine [
    | a |
    a := aLine action.
    a isNil ifTrue: [^self].
    a first == #start ifTrue: [^self startSession].
    a first == #map ifTrue: [^self showScreen: #map].
    a first == #answer ifTrue: [^self askAnswer].
    a first == #next ifTrue: [^self nextItem].
    a first == #tutor ifTrue: [^self openTutor].
    a first == #say ifTrue: [^self askTutor].
    a first == #report ifTrue: [^self askReport]
  ]
  startSession [
    session := LearnSession learner: learner store: store graph: graph day: day.
    self showScreen: #session.
    self askAnswer
  ]
  askAnswer [
    (session isNil or: [session isOver or: [session feedback notNil]]) ifTrue: [^self].
    desktop prompt: (I18n text: #'learn.ui.yourAnswer') initial: '' then: [:s | self answer: s] else: [self stopSession]
  ]
  answer: aString [
    aString = '?' ifTrue: [^self openTutor].
    session answer: aString.
    self showScreen: #session
  ]
  nextItem [
    session next.
    session isOver ifTrue: [^self finish].
    self showScreen: #session.
    self askAnswer
  ]
  "one-click report of an error in the current exercise: the text is optional"
  askReport [
    | it |
    (session isNil or: [session item isNil]) ifTrue: [^self].
    it := session item.
    desktop prompt: (I18n text: #'learn.ui.reportWhat') initial: ''
      then: [:s | self reports add: (ContentReport item: it text: (s size > 500 ifTrue: [s copyFrom: 1 to: 500] ifFalse: [s]) learner: learner id day: day).
        status left: (I18n text: #'learn.ui.reported')]
      else: [nil]
  ]
  "the teacher on the current question; typing ? as an answer opens it"
  openTutor [
    (session isNil or: [session isOver or: [session feedback notNil]]) ifTrue: [^self].
    dialogue := (Tutor forLearner: learner client: client graph: graph) dialogueOn: session item.
    dialogue open.
    self showTutor.
    self askTutor
  ]
  "the transcript, the portrait in the figure pane"
  showTutor [
    | me |
    screen := #tutor.
    me := I18n text: #'learn.ui.you'.
    view items: ((dialogue transcript collect: [:t |
      LearnLine text: (t isTutor ifTrue: [dialogue tutor persona name] ifFalse: [me]) , ' : ' , t text]) asArray
      , {LearnLine text: ''. LearnLine text: (I18n text: #'learn.ui.writeTutor') action: #(#say)}).
    self showFigure: dialogue portrait.
    view selectSilently: view items size
  ]
  "the learner writes to the teacher; Escape goes back to the question"
  askTutor [
    dialogue isNil ifTrue: [^self].
    desktop prompt: (I18n text: #'learn.ui.toTutor') initial: ''
      then: [:s | s isEmpty ifFalse: [dialogue say: (s size > 1000 ifTrue: [s copyFrom: 1 to: 1000] ifFalse: [s])]. self showTutor. self askTutor]
      else: [self closeTutor]
  ]
  closeTutor [
    dialogue := nil.
    self showScreen: #session.
    self askAnswer
  ]
  stopSession [ session isNil ifFalse: [session stop. self finish] ]
  finish [ day := day + 1. self showScreen: #summary ]
]

"learner-facing words of the application"
LearnTexts class extend [
  appEntries [
    ^#(#(#'learn.screen.home' 'Home' 'Accueil') #(#'learn.screen.session' 'Session' 'Séance')
       #(#'learn.screen.map' 'Notion map' 'Carte des notions') #(#'learn.screen.summary' 'Summary' 'Bilan')
       #(#'learn.ui.hello' 'Hello {name}!' 'Bonjour {name} !')
       #(#'learn.ui.profile' 'Level {level}, sessions of {minutes} minutes' 'Niveau {level}, séances de {minutes} minutes')
       #(#'learn.ui.start' '▶ Start a session (Ctrl-S)' '▶ Commencer une séance (Ctrl-S)')
       #(#'learn.ui.openMap' '▶ Notion map (Ctrl-M)' '▶ Carte des notions (Ctrl-M)')
       #(#'learn.ui.progress' '{mastered} notions mastered, {started} started, out of {total}' '{mastered} notions maîtrisées, {started} commencées, sur {total}')
       #(#'learn.ui.noSession' 'No session in progress. ▶ Start one' 'Pas de séance en cours. ▶ En commencer une')
       #(#'learn.ui.question' 'Question {n}/{total} — {kind} — {notion}' 'Question {n}/{total} — {kind} — {notion}')
       #(#'learn.ui.answerHere' '▶ Answer' '▶ Répondre')
       #(#'learn.ui.yourAnswer' 'Your answer (? for the teacher):' 'Ta réponse (? pour le professeur) :')
       #(#'learn.ui.askTutor' '▶ Ask the teacher (type ?)' '▶ Demander au professeur (tape ?)')
       #(#'learn.ui.you' 'You' 'Toi')
       #(#'learn.ui.report' '▶ Report an error in this exercise' '▶ Signaler une erreur dans cet exercice')
       #(#'learn.ui.reportWhat' 'What is wrong? (optional)' 'Qu''est-ce qui ne va pas ? (facultatif)')
       #(#'learn.ui.reported' 'Thank you: the report will be reviewed.' 'Merci : le signalement sera relu.')
       #(#'learn.ui.writeTutor' '▶ Write to the teacher' '▶ Écrire au professeur')
       #(#'learn.ui.toTutor' 'To the teacher (Escape: back to the question):' 'Au professeur (Échap : retour à la question) :')
       #(#'learn.ui.continue' '▶ Continue (Enter)' '▶ Continuer (Entrée)')
       #(#'learn.ui.expected' 'Expected answer: {answer}' 'Réponse attendue : {answer}')
       #(#'learn.ui.expectedForm' 'Expected form: {form}' 'Forme attendue : {form}')
       #(#'learn.ui.misconception' 'Possible confusion: {text}' 'Confusion possible : {text}')
       #(#'learn.ui.mapTitle' 'Notion map: mastery, grade out of 20, state' 'Carte des notions : maîtrise, note sur 20, état')
       #(#'learn.ui.noSummary' 'No session played yet.' 'Aucune séance jouée pour l''instant.')
       #(#'learn.ui.summaryTitle' 'Session summary' 'Bilan de la séance')
       #(#'learn.ui.summaryScore' '{right} right answers out of {total}: {grade}/20' '{right} bonnes réponses sur {total} : {grade}/20')
       #(#'learn.ui.toWorkOn' 'To work on:' 'À travailler :')
       #(#'learn.ui.status' '{name} — day {day}' '{name} — jour {day}')
       #(#'learn.state.mastered' 'mastered' 'maîtrisée')
       #(#'learn.state.review' 'mastered, due for review' 'maîtrisée, à revoir')
       #(#'learn.state.fragile' 'fragile prerequisite: {notions}' 'prérequis fragile : {notions}')
       #(#'learn.state.inProgress' 'in progress' 'en cours')
       #(#'learn.state.ready' 'ready to start' 'prête à commencer')
       #(#'learn.state.locked' 'first: {notions}' 'd''abord : {notions}'))
  ]
  installApp [
    self appEntries do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)].
    I18n register: #'app.apprendre' english: 'Learn' french: 'Apprendre'
  ]
]

Eval [
  LearnTexts installApp.
  Application register: LearnTool
]

"requires: Application Array Attempt Constraint Horizontal I18n KnowledgeGraph LearnError LearnTexts ContentReport Learner ListView ReportBox Tutor
  Notion Object OrderedCollection SessionPlanner Sha256 StatusBar String VecView Vertical WriteStream"
