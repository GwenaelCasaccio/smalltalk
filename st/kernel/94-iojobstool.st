"Kernel: the jobs panel of the I/O manager and its question dialogs (epic #573, step 5). IoJobsTool
 is an application that observes the I/O manager of its domain like any other observer (events
 through its post:, never blocking a job): one row per job (title, state, percent, items, speed,
 time left), the history of finished jobs, pause, resume, cancel and undo; it answers the jobs'
 questions with an IoQuestionDialog in its window and notifies the end of each job. Docs:
 docs/files.md, journal docs/journal/fichiers.md."

"The dialog of an IoQuestion: a conflict (Replace or Merge, Skip, Keep both, Cancel) or an error
 (Retry, Skip, Ignore all, Cancel), with an Apply to all checkbox; closing it answers the question.
 Escape (or closing it) skips a conflict and cancels the job on an error."
Dialog subclass: IoQuestionDialog [
  | question applyBox |
  IoQuestionDialog class >> on: aQuestion [
    | box body d |
    box := Checkbox label: 'Apply to all'.
    body := Vertical new.
    (self linesFor: aQuestion) do: [:l | body add: (Label text: l) size: (Constraint fixed: 1)].
    body add: box size: (Constraint fixed: 1).
    d := self title: (aQuestion kind == #conflict ifTrue: ['File exists'] ifFalse: ['Error']) body: body.
    d setQuestion: aQuestion box: box.
    aQuestion choices do: [:c | d addButton: (self labelOf: c) value: c].
    d severity: (aQuestion kind == #conflict ifTrue: [#warning] ifFalse: [#error]).
    ^d
  ]
  "button labels, distinct first letters"
  IoQuestionDialog class >> labelOf: aChoice [
    #(#(#replace 'Replace') #(#merge 'Merge') #(#skip 'Skip') #(#rename 'Keep both') #(#cancel 'Cancel')
      #(#retry 'Retry') #(#skipAll 'Ignore all')) do: [:e | e first == aChoice ifTrue: [^e last]].
    ^aChoice asString
  ]
  IoQuestionDialog class >> linesFor: aQuestion [
    | s |
    s := aQuestion subject.
    aQuestion kind == #conflict ifFalse: [^{aQuestion job title. s description}].
    ^{(s targetKind == #directory ifTrue: ['A folder named '] ifFalse: ['A file named ']) , (Fs basename: s target) , ' exists in ' , (Fs dirname: s target) , '.'.
      'Existing: ' , (self describe: s targetKind size: s targetSize date: s targetModified).
      'New:      ' , (self describe: s sourceKind size: s sourceSize date: s sourceModified).
      'Keep both names the new one ' , s newName}
  ]
  IoQuestionDialog class >> describe: aKind size: n date: seconds [
    | d t two |
    two := [:x | x < 10 ifTrue: ['0' , x printString] ifFalse: [x printString]].
    d := (Date fromDays: seconds // 86400) isoString.
    t := seconds \\ 86400.
    ^(aKind == #directory ifTrue: ['folder'] ifFalse: [IoJob sizeString: n]) , ', modified ' , d , ' ' , (two value: t // 3600) , ':' , (two value: t \\ 3600 // 60)
  ]
  setQuestion: aQuestion box: aCheckbox [
    question := aQuestion.
    applyBox := aCheckbox.
  ]
  "the answer goes to the question; closed without a choice (Escape): skip a conflict, cancel the
   job on an error (openDialog:then: takes onClose: for itself)"
  close: aValue [
    self isDone ifFalse: [question answer: (aValue ifNil: [self escapeChoice]) applyToAll: applyBox value].
    ^super close: aValue
  ]
  question [ ^question ]
  applyBox [ ^applyBox ]
  "the first choice has the focus (Enter answers it; Tab reaches the others and the checkbox)"
  dialogOpened: aWindow [
    super dialogOpened: aWindow.
    self buttons isEmpty ifFalse: [self focusView: self buttons first]
  ]
  escapeChoice [ ^question kind == #conflict ifTrue: [#skip] ifFalse: [#cancel] ]
]

"The jobs panel: running and queued jobs, then the history; actions on the selected job"
Application subclass: IoJobsTool [
  | manager jobsTable historyTable undoLabel asking |
  IoJobsTool class >> appName [ ^'Jobs (files)' ]
  IoJobsTool class >> appInitial [ ^$Y ]
  IoJobsTool class >> appDescription [ ^'file jobs: progress, pause, cancel, undo' ]
  IoJobsTool class >> appCategory [ ^'Outils' ]
  IoJobsTool class >> isSingleInstance [ ^true ]
  IoJobsTool class >> defineActions: a [
    super defineActions: a.
    ((a name: #pauseJob label: 'Pause' do: [:app | app pauseSelected]) category: 'Job'; yourself)
      enabled: [:app | app selectedJob notNil and: [app selectedJob isFinished not and: [app selectedJob isPauseRequested not]]].
    ((a name: #resumeJob label: 'Resume' do: [:app | app resumeSelected]) category: 'Job'; yourself)
      enabled: [:app | app selectedJob notNil and: [app selectedJob isPauseRequested]].
    ((a name: #cancelJob label: 'Cancel' do: [:app | app cancelSelected]) category: 'Job'; yourself)
      enabled: [:app | app selectedJob notNil and: [app selectedJob isFinished not]].
    ((a name: #undoJob label: 'Undo last' do: [:app | app undoLast]) category: 'Job'; yourself)
      enabled: [:app | app manager undoManager canUndo]
  ]
  IoJobsTool class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'p' to: #pauseJob.
    k bind: 'r' to: #resumeJob.
    k bind: 'Delete' to: #cancelJob.
    k bind: 'Ctrl-Z' to: #undoJob
  ]
  manager [ ^manager ifNil: [manager := IoManager default] ]
  "observes aManager instead of the default one (tests, another domain's manager)"
  watch: aManager [
    manager isNil ifFalse: [manager unobserve: self].
    manager := aManager.
    manager observe: self in: self.
    self refresh.
    self askPending
  ]
  start [
    super start.
    jobsTable := DataTable columns: #('Job' 'State' '%' 'Items' 'Speed' 'Left').
    historyTable := DataTable columns: #('Finished' 'State' 'Items' 'Error').
    undoLabel := Label text: ''.
    self open: (self layoutWith: jobsTable history: historyTable) title: 'Jobs'.
    asking := Set new.
    self watch: self manager
  ]
  layoutWith: aTable history: anotherTable [
    | v |
    v := Vertical new.
    v add: aTable size: (Constraint fr: 2).
    v add: (Label text: 'History') size: (Constraint fixed: 1).
    v add: anotherTable size: (Constraint fr: 1).
    v add: undoLabel size: (Constraint fixed: 1).
    ^v
  ]
  stopped [ manager isNil ifFalse: [manager unobserve: self] ]
  jobsTable [ ^jobsTable ]
  historyTable [ ^historyTable ]

  "--- rows"
  refresh [
    jobsTable isNil ifTrue: [^self].
    jobsTable rows: (self manager jobs collect: [:j | self rowFor: j]).
    historyTable rows: (self manager history collect: [:j | self historyRowFor: j]).
    undoLabel text: (self manager undoManager last ifNil: [''] ifNotNil: [:r | 'Ctrl-Z: ' , r label])
  ]
  rowFor: j [
    | p s r |
    p := j progress.
    s := p speed.
    r := p remainingMs.
    ^{j title. j stateLabel. p percent printString , ' %'.
      p itemsTotal = 0 ifTrue: [''] ifFalse: [p itemsDone printString , '/' , p itemsTotal printString].
      s isNil ifTrue: [''] ifFalse: [(IoJob sizeString: s) , '/s'].
      r isNil ifTrue: [''] ifFalse: [(r + 999 // 1000) printString , ' s'].
      j}
  ]
  historyRowFor: j [
    | p |
    p := j progress.
    ^{j title. j stateLabel. p itemsDone printString , '/' , p itemsTotal printString.
      j errors isEmpty ifTrue: [''] ifFalse: [j errors first messageText ifNil: ['']]. j}
  ]
  selectedJob [ ^jobsTable isNil ifTrue: [nil] ifFalse: [jobsTable selectedRow ifNotNil: [:r | r last]] ]

  "--- actions"
  pauseSelected [ self selectedJob ifNotNil: [:j | self manager pause: j]. self refresh ]
  resumeSelected [ self selectedJob ifNotNil: [:j | self manager resume: j]. self refresh ]
  cancelSelected [ self selectedJob ifNotNil: [:j | self manager cancel: j]. self refresh ]
  undoLast [
    self manager undoManager canUndo ifFalse: [^self].
    self manager undo.
    self refresh
  ]

  "--- observer of the manager (events come through post:, in this application's process)"
  answersIoQuestions [ ^true ]
  jobStarted: aJob [ self refresh ]
  jobProgress: aJob [ self refresh ]
  jobItem: aJob [ self refresh ]
  jobState: aJob [ self refresh ]
  jobQuestion: aJob [ self ask: aJob. self refresh ]
  jobFinished: aJob [ self refresh ]
  "in the history and the undo stack now: the end is told"
  jobEnded: aJob [
    self refresh.
    desktop isNil ifTrue: [^self].
    desktop notify: aJob title , ': ' , (self endText: aJob)
      severity: (aJob state == #done ifTrue: [#success] ifFalse: [aJob state == #failed ifTrue: [#error] ifFalse: [#warning]])
      ms: 4000
  ]
  endText: aJob [
    aJob state == #done ifTrue: [^'done'].
    aJob state == #cancelled ifTrue: [^'cancelled'].
    ^'failed (' , (aJob errors isEmpty ifTrue: ['?'] ifFalse: [aJob errors first messageText ifNil: ['?']]) , ')'
  ]
  "the question of aJob in a dialog of the panel's window (one at a time per question)"
  ask: aJob [
    | q |
    q := aJob question.
    (q isNil or: [q isAnswered or: [asking includes: q]]) ifTrue: [^self].
    self mainWindow isNil ifTrue: [^self].
    asking add: q.
    self mainWindow openDialog: (IoQuestionDialog on: q) then: [:a | asking remove: q ifAbsent: [nil]. self refresh]
  ]
  "questions already waiting when the panel opens"
  askPending [ self manager jobs do: [:j | j question isNil ifFalse: [self ask: j]] ]
]

Eval [ Application register: IoJobsTool ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Checkbox Constraint DataTable Date Dialog Fs IoJob IoManager Label Set Vertical"
