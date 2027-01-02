"Apprendre (epic #753), steps 10 to 12: the application's screens beyond the session.
 - History: the periods of the corpus, the timeline and the dated map of an event with its source,
   and the correction of a written answer.
 - Path: the chapter as the learner's profile goes through it, its lessons, and its exercises
   played as a session.
 - Accessibility: the learner's presentation settings, applied to the questions and the figures.
 - Class: assignments to do, what each teacher may see (the learner decides), and, for a teacher,
   groups, assignments, the dashboard of an assignment and the content to review. It needs a
   learner store.
 Every screen is a list of LearnLine; an action of these screens is #(#panel selector args...), its
 selector taken from panelSelectors."

LearnTool extend [
  LearnTool class >> panelSelectors [
    ^#(#showHistory #showPeriod: #showEvent: #askEssay #showPath #showLesson:register: #practise: #showAccess #toggleAccess: #nextFontScale
       #showClass #newGroup #addMember: #askAssign: #doAssignment: #cycleConsent: #showDashboard: #showReview #resolve:key:)
  ]
  panel: anAction [
    | sel args |
    sel := anAction at: 2.
    (LearnTool panelSelectors includes: sel) ifFalse: [^LearnError signal: 'learn: unknown action'].
    args := anAction copyFrom: 3 to: anAction size.
    ^self perform: sel withArguments: args
  ]
  t: aKey [ ^I18n text: aKey ]
  t: aKey with: assocs [ ^I18n text: aKey arguments: assocs ]
  "shows strings and LearnLines under a screen name, with a way back"
  panel: aScreen lines: list figure: aSceneOrNil [
    | out |
    screen := aScreen.
    out := (list collect: [:l | l isString ifTrue: [LearnLine text: l] ifFalse: [l]]) asOrderedCollection.
    out add: (LearnLine text: ''); add: (LearnLine text: (self t: #'learn.settings.back') action: #(#home)).
    view items: (self presented: out asArray).
    self showFigure: aSceneOrNil.
    view selectSilently: ((1 to: view items size) detect: [:i | (view items at: i) action notNil])
  ]
  link: aString do: anArray [ ^LearnLine text: '▶ ' , aString action: #(#panel) , anArray ]

  "--- history"
  corpus [ ^corpus ifNil: [corpus := SourceCorpus for: store] ]
  noteTitle: aNote [ ^aNote isReviewed ifTrue: [aNote title] ifFalse: [aNote title , ' ' , (self t: #'learn.history.unreviewed')] ]
  showHistory [
    | out |
    out := OrderedCollection new.
    out add: (self t: #'learn.history.title'); add: ''.
    ((self corpus notes collect: [:n | (Timeline corpus: self corpus note: n id) first -> n]) asArray sort: [:a :b | a key <= b key]) do: [:pair |
      out add: (self link: (self noteTitle: pair value) do: {#showPeriod:. pair value id})].
    out add: ''; add: (self link: (self t: #'learn.history.essay') do: #(#askEssay)).
    self panel: #history lines: out figure: (Timeline corpus: self corpus from: -3000 to: 2100) scene
  ]
  showPeriod: aNoteId [
    | n line out |
    n := self corpus noteAt: aNoteId.
    line := Timeline corpus: self corpus note: aNoteId.
    out := OrderedCollection new.
    out add: (self noteTitle: n); add: n text; add: ''.
    line events doWithIndex: [:e :i | out add: (self link: (line lines at: i) do: {#showEvent:. e id})].
    out add: ''; add: (self link: (self t: #'learn.history.periods') do: #(#showHistory)).
    self panel: #history lines: out figure: line scene
  ]
  showEvent: anId [
    | e |
    e := self corpus at: anId.
    self panel: #history
      lines: {e label. self corpus dateTextOf: anId. self t: #'learn.history.source' with: {#source -> (self corpus citationOf: anId)}. ''.
        self link: (self corpus noteAt: e note) title do: {#showPeriod:. e note}}
      figure: (e place isNil ifTrue: [nil] ifFalse: [(DatedMap corpus: self corpus at: anId span: 300) scene])
  ]
  askEssay [
    desktop prompt: (self t: #'learn.history.askEssay') initial: ''
      then: [:s | self showCorrectionOf: s] else: [self showHistory]
  ]
  showCorrectionOf: aString [
    | c |
    (aString size between: 1 and: EssayCorrector maxEssay) ifFalse: [^self showHistory].
    c := EssayCorrector corpus: self corpus client: self tutorClient.
    self panel: #history lines: (c linesOf: (c correct: aString question: '')) figure: nil
  ]

  "--- the path through a chapter"
  profile [ ^AudienceProfile for: learner access: self access ]
  showPath [
    | p lines out |
    p := ChapterPath chapter: Chapter fractions profile: self profile.
    lines := p lines.
    out := OrderedCollection new.
    out add: lines first; add: ''.
    p steps doWithIndex: [:s :i | | text |
      text := lines at: i + 1.
      out add: (s kind == #lesson
        ifTrue: [self link: text do: {#showLesson:register:. s notion. s register}]
        ifFalse: [(s kind == #exercises and: [(ExerciseGenerator forNotion: s notion) notEmpty]) ifTrue: [self link: text do: {#practise:. s notion}] ifFalse: [text]])].
    out add: ''; add: lines last.
    self panel: #path lines: out figure: nil
  ]
  showLesson: aNotionId register: r [
    | n out |
    n := graph at: aNotionId.
    out := (Lesson builtIn: n register: r) lines asOrderedCollection.
    out add: ''; add: (self link: (self t: #'learn.path.back') do: #(#showPath)).
    self panel: #path lines: out figure: nil
  ]
  "the profile's number of exercises on a notion, as a session"
  practise: aNotionId [
    | gens r |
    gens := ExerciseGenerator forNotion: aNotionId.
    gens isEmpty ifTrue: [^self].
    r := LearnRandom seed: day stream: ('path-' , learner id) asSymbol.
    self play: ((1 to: self profile exercisesPerNotion) collect: [:i |
      FixedActivity item: ((gens at: i - 1 \\ gens size + 1) itemFor: (r between: 0 and: 4294967295)) kind: #practice reason: #'learn.reason.practice'])
      graph: graph
  ]
  play: aPlan graph: aGraph [
    session := LearnSession learner: learner store: store graph: aGraph day: day plan: aPlan.
    self showScreen: #session.
    self askAnswer
  ]

  "--- accessibility"
  onOff: aBoolean [ ^self t: (aBoolean ifTrue: [#'learn.access.on'] ifFalse: [#'learn.access.off']) ]
  showAccess [
    | out |
    out := OrderedCollection new.
    out add: (self t: #'learn.access.title'); add: ''.
    out add: (self link: (self t: #'learn.access.fontScale' with: {#percent -> (self access fontScale * 100) printString}) do: #(#nextFontScale)).
    #(#highContrast #dyslexia #dyscalculia #noTimer) do: [:k |
      out add: (self link: (self t: ('learn.access.' , k) asSymbol with: {#state -> (self onOff: (self access perform: k))}) do: {#toggleAccess:. k})].
    self panel: #access lines: out figure: nil
  ]
  saveAccess [ store isNil ifFalse: [self access save: learner id in: store]. self showAccess ]
  nextFontScale [
    | all |
    all := Accessibility fontScales.
    self access fontScale: (all at: (all indexOf: self access fontScale) \\ all size + 1).
    self saveAccess
  ]
  toggleAccess: k [
    (#(#highContrast #dyslexia #dyscalculia #noTimer) includes: k) ifFalse: [^self].
    self access perform: (k , ':') asSymbol with: (self access perform: k) not.
    self saveAccess
  ]

  "--- class: assignments, consent, and the teacher's side"
  classroom [ ^Classroom on: store ]
  nameOfNotion: anAssignment [ ^(anAssignment graph at: anAssignment notion) name ]
  showClass [
    | room out todo mine teaches |
    out := OrderedCollection new.
    out add: (self t: #'learn.class.title'); add: ''.
    store isNil ifTrue: [out add: (self t: #'learn.class.noStore'). ^self panel: #class lines: out figure: nil].
    room := self classroom.
    mine := room groups select: [:g | g members includes: learner id].
    teaches := room groups select: [:g | g teacher = learner id].
    todo := room assignmentsOf: learner id.
    (mine isEmpty and: [teaches isEmpty]) ifTrue: [out add: (self t: #'learn.class.noGroup')].
    mine isEmpty ifFalse: [
      out add: (self t: #'learn.class.todo').
      todo do: [:a | out add: (self link: (self t: #'learn.class.assignment' with: {#notion -> (self nameOfNotion: a). #count -> a count. #day -> a day}) do: {#doAssignment:. a id})].
      todo isEmpty ifTrue: [out add: '  ' , (self t: #'learn.class.nothing')].
      out add: ''; add: (self t: #'learn.class.consent').
      (mine collect: [:g | g teacher]) asSet asArray sort do: [:v |
        out add: (self link: (self t: #'learn.class.sees' with: {#viewer -> v. #what -> (self t: ('learn.consent.' , (Consent levelOf: v for: learner id in: store)) asSymbol)}) do: {#cycleConsent:. v})]].
    teaches do: [:g |
      out add: ''; add: (self t: #'learn.class.group' with: {#name -> g name. #count -> g members size}).
      (room assignments select: [:a | a group = g id]) do: [:a |
        out add: (self link: (self t: #'learn.class.dashboard' with: {#id -> a id. #notion -> (self nameOfNotion: a)}) do: {#showDashboard:. a id})].
      out add: (self link: (self t: #'learn.class.assign') do: {#askAssign:. g id}).
      out add: (self link: (self t: #'learn.class.add') do: {#addMember:. g id})].
    learner audience == #teacher ifTrue: [
      out add: ''; add: (self link: (self t: #'learn.class.newGroup') do: #(#newGroup)).
      out add: (self link: (self t: #'learn.class.review') do: #(#showReview))].
    self panel: #class lines: out figure: nil
  ]
  "runs aBlock with a typed text, then shows the class; a refusal is said in the status bar"
  askClass: aKey do: aBlock [
    desktop prompt: (self t: aKey) initial: ''
      then: [:s | [aBlock value: s trimSeparators] on: LearnError do: [:e | status left: (self t: #'learn.settings.refused')]. self showClass]
      else: [self showClass]
  ]
  newGroup [
    learner audience == #teacher ifFalse: [^self].
    self askClass: #'learn.class.askGroup' do: [:s | self classroom createGroup: 'g' , (self classroom groups size + 1) printString name: s teacher: learner id]
  ]
  "only in one's own group"
  owns: aGroupId [ ^(self classroom group: aGroupId) teacher = learner id ]
  addMember: aGroupId [
    (self owns: aGroupId) ifFalse: [^self].
    self askClass: #'learn.class.askMember' do: [:s | self classroom add: s to: aGroupId]
  ]
  askAssign: aGroupId [
    self askClass: #'learn.class.askAssign' do: [:s | | w |
      w := s substrings.
      (w size = 2 and: [(w at: 2) allSatisfy: [:c | c isDigit]]) ifFalse: [LearnError signal: 'learn: notion and count'].
      self classroom assign: (w at: 1) asSymbol to: aGroupId count: (w at: 2) asNumber day: day by: learner id]
  ]
  doAssignment: anId [
    | a |
    a := self classroom assignment: anId.
    self play: (a items collect: [:it | FixedActivity item: it kind: #assigned reason: #'learn.reason.assigned']) graph: a graph
  ]
  "nothing, progress, progress and errors, nothing…"
  cycleConsent: aViewerId [
    | l |
    l := Consent levels.
    Consent grant: (l at: (l indexOf: (Consent levelOf: aViewerId for: learner id in: store)) \\ l size + 1) to: aViewerId by: learner id in: store.
    self showClass
  ]
  showDashboard: anId [
    | room out |
    room := self classroom.
    out := (room dashboard: anId by: learner id graph: (room assignment: anId) graph) lines asOrderedCollection.
    out add: ''; add: (self link: (self t: #'learn.class.title') do: #(#showClass)).
    self panel: #class lines: out figure: nil
  ]
  reviewQueue [ ^review ifNil: [review := ReviewQueue box: self reports corpus: self corpus store: store] ]
  showReview [
    | out es |
    out := OrderedCollection new.
    out add: (self t: #'learn.review.title'); add: ''.
    es := self reviewQueue entries.
    es do: [:e | out add: (self link: (self t: #'learn.review.entry' with: {#text -> e last}) do: {#resolve:key:. e first. e at: 2})].
    es isEmpty ifTrue: [out add: (self t: #'learn.class.nothing')].
    out add: ''; add: (self link: (self t: #'learn.class.title') do: #(#showClass)).
    self panel: #class lines: out figure: nil
  ]
  resolve: aKind key: aKey [
    learner audience == #teacher ifFalse: [^self].
    self reviewQueue resolve: {aKind. aKey}.
    self showReview
  ]
]

LearnTexts class extend [
  panelEntries [
    ^#(#(#'learn.ui.openHistory' '▶ History: timeline and map' '▶ Histoire : frise et carte')
       #(#'learn.ui.openPath' '▶ The chapter « Fractions », at my pace' '▶ Le chapitre « Fractions », à mon rythme')
       #(#'learn.ui.openClass' '▶ Assignments and class' '▶ Devoirs et classe')
       #(#'learn.ui.openAccess' '▶ Accessibility' '▶ Accessibilité')
       #(#'learn.activity.assigned' 'assignment' 'devoir')
       #(#'learn.reason.assigned' 'Given by your teacher.' 'Donné par ton professeur.')
       #(#'learn.history.title' 'History: choose a period' 'Histoire : choisis une période')
       #(#'learn.history.unreviewed' '(text to review)' '(texte à relire)')
       #(#'learn.history.periods' 'All periods' 'Toutes les périodes')
       #(#'learn.history.source' 'Source: {source}' 'Source : {source}')
       #(#'learn.history.essay' 'Have a written answer corrected' 'Faire corriger une réponse rédigée')
       #(#'learn.history.askEssay' 'Your text:' 'Ton texte :')
       #(#'learn.path.back' 'Back to the chapter' 'Retour au chapitre')
       #(#'learn.access.title' 'Accessibility: questions and figures' 'Accessibilité : questions et figures')
       #(#'learn.access.on' 'yes' 'oui') #(#'learn.access.off' 'no' 'non')
       #(#'learn.access.fontScale' 'Text size in figures: {percent} %' 'Taille du texte des figures : {percent} %')
       #(#'learn.access.highContrast' 'High contrast in figures: {state}' 'Contraste élevé des figures : {state}')
       #(#'learn.access.dyslexia' 'Short lines (dyslexia): {state}' 'Lignes courtes (dyslexie) : {state}')
       #(#'learn.access.dyscalculia' 'Numbers also in words (dyscalculia): {state}' 'Nombres aussi en lettres (dyscalculie) : {state}')
       #(#'learn.access.noTimer' 'No time limit: {state}' 'Aucune limite de temps : {state}')
       #(#'learn.class.title' 'Assignments and class' 'Devoirs et classe')
       #(#'learn.class.noStore' 'Assignments need a saved learner.' 'Les devoirs demandent un élève enregistré.')
       #(#'learn.class.noGroup' 'You are in no group.' 'Tu n''es dans aucun groupe.')
       #(#'learn.class.todo' 'To do' 'À faire')
       #(#'learn.class.assignment' '{notion}: {count} exercises (day {day})' '{notion} : {count} exercices (jour {day})')
       #(#'learn.class.nothing' 'Nothing here.' 'Rien ici.')
       #(#'learn.class.consent' 'What my teachers see (you decide)' 'Ce que voient mes professeurs (c''est toi qui décides)')
       #(#'learn.class.sees' '{viewer}: {what}' '{viewer} : {what}')
       #(#'learn.consent.none' 'nothing' 'rien') #(#'learn.consent.progress' 'my progress' 'mes progrès')
       #(#'learn.consent.errors' 'my progress and my errors' 'mes progrès et mes erreurs')
       #(#'learn.class.group' 'Group {name}: {count} learners' 'Groupe {name} : {count} élèves')
       #(#'learn.class.dashboard' 'Assignment {id}, {notion}: results' 'Devoir {id}, {notion} : résultats')
       #(#'learn.class.assign' 'Give an assignment' 'Donner un devoir')
       #(#'learn.class.add' 'Add a learner' 'Ajouter un élève')
       #(#'learn.class.newGroup' 'Create a group' 'Créer un groupe')
       #(#'learn.class.review' 'Content to review' 'Contenus à relire')
       #(#'learn.class.askGroup' 'Name of the group:' 'Nom du groupe :')
       #(#'learn.class.askMember' 'Identifier of the learner:' 'Identifiant de l''élève :')
       #(#'learn.class.askAssign' 'Notion and number of exercises (fraction-sum 5):' 'Notion et nombre d''exercices (fraction-sum 5) :')
       #(#'learn.review.title' 'Content to review (open an entry when it is dealt with)' 'Contenus à relire (ouvre une ligne une fois traitée)')
       #(#'learn.review.entry' 'Reviewed: {text}' 'Relu : {text}'))
  ]
  installPanels [ self panelEntries do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)] ]
]

Eval [ LearnTexts installPanels ]

"requires: Accessibility Array AudienceProfile Chapter ChapterPath Classroom Consent DatedMap EssayCorrector
  ExerciseGenerator FixedActivity I18n LearnError LearnLine LearnRandom LearnSession LearnTexts LearnTool
  Lesson OrderedCollection ReviewQueue SourceCorpus Timeline"
