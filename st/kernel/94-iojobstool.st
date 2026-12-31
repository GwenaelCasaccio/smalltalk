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
  IoQuestionDialog class >> labelOf: aChoice [ ^IoPromptAnswerer labelOf: aChoice ]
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
  IoJobsTool class >> appInitial [ ^$2 ]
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
    desktop notify: aJob title , ': ' , (IoJobsTool endTextOf: aJob) severity: (IoJobsTool severityOf: aJob) ms: 4000
  ]
  IoJobsTool class >> endTextOf: aJob [
    aJob state == #done ifTrue: [^'done'].
    aJob state == #cancelled ifTrue: [^'cancelled'].
    ^'failed (' , (aJob errors isEmpty ifTrue: ['?'] ifFalse: [aJob errors first messageText ifNil: ['?']]) , ')'
  ]
  IoJobsTool class >> severityOf: aJob [
    aJob state == #done ifTrue: [^#success].
    ^aJob state == #failed ifTrue: [#error] ifFalse: [#warning]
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

"The desktop's side of the I/O manager: the jobs indicator of the top bar (running jobs and their
 aggregate percent; a click opens the panel), and while the panel is closed, a notification and the
 panel opened when a question waits (the panel asks it), and a notification at the end of a job that
 ran at least notifyAfterMs. It observes the manager through the desktop (deferUI:): its events run
 in the compositor, never in a job's process, and never wait for anything."
IoJobObserver subclass: IoDesktopWatcher [
  | desktop manager text |
  IoDesktopWatcher class >> on: aDesktop manager: aManager [ ^self new setDesktop: aDesktop manager: aManager ]
  "virtual ms: a shorter job ends without a notification (a shell cp, a quick drop)"
  IoDesktopWatcher class >> notifyAfterMs [ ^2000 ]
  setDesktop: aDesktop manager: aManager [
    desktop := aDesktop.
    manager := aManager.
    manager observe: self in: self.
    self update
  ]
  manager [ ^manager ]
  stop [ manager unobserve: self ]
  "the poster of its observer link: the compositor"
  post: aBlock [ desktop deferUI: aBlock ]
  "the indicator, nil without a running job: ' Jobs 2 · 45 % '"
  text [ ^text ]
  computeText [
    | js done total pct |
    js := manager running.
    js isEmpty ifTrue: [^nil].
    done := 0. total := 0.
    js do: [:j | | p | p := j progress. total := total + p bytesTotal. done := done + (p bytesDone min: p bytesTotal)].
    pct := total > 0
      ifTrue: [done * 100 // total]
      ifFalse: [(js inject: 0 into: [:a :j | a + j progress percent]) // js size].
    ^' Jobs ' , js size printString , ' · ' , pct printString , ' % '
  ]
  update [
    | t |
    t := self computeText.
    t = text ifTrue: [^self].
    text := t.
    desktop invalidate
  ]
  panel [ ^desktop applicationOfClass: IoJobsTool ]
  answersIoQuestions [ ^true ]
  jobStarted: aJob [ self update ]
  jobProgress: aJob [ self update ]
  jobItem: aJob [ self update ]
  jobState: aJob [ self update ]
  jobFinished: aJob [ self update ]
  "the panel asks the question (it opens on it)"
  jobQuestion: aJob [
    self update.
    self panel isNil ifFalse: [^self].
    desktop notify: aJob title , ': a question is waiting' severity: #warning ms: 4000.
    desktop openJobsPanelOn: manager
  ]
  jobEnded: aJob [
    | t |
    self update.
    self panel isNil ifFalse: [^self].
    t := aJob progress startTime.
    (t isNil or: [Delay clock - t < (IoDesktopWatcher notifyAfterMs * 1000)]) ifTrue: [^self].
    desktop notify: aJob title , ': ' , (IoJobsTool endTextOf: aJob) severity: (IoJobsTool severityOf: aJob) ms: 4000
  ]
]

"The jobs watcher of a desktop (started by Desktop>>run on the manager of its domain), the top-bar
 indicator, the panel"
Desktop extend [
  jobsWatcher [ ^self propertyAt: #jobsWatcher ]
  watchJobs: aManager [
    self unwatchJobs.
    self propertyAt: #jobsWatcher put: (IoDesktopWatcher on: self manager: aManager)
  ]
  unwatchJobs [
    | w |
    w := self jobsWatcher.
    w isNil ifTrue: [^self].
    w stop.
    self propertyAt: #jobsWatcher put: nil
  ]
  startJobsWatcher [ self jobsWatcher isNil ifTrue: [self watchJobs: IoManager default] ]
  "opens the jobs panel (or brings it to the front) on aManager; the panel asks the waiting questions"
  openJobsPanelOn: aManager [
    | app |
    app := self launch: IoJobsTool.
    (app isNil or: [(app isKindOf: IoJobsTool) not]) ifTrue: [^app].
    app isAsync ifTrue: [app post: [app watch: aManager]] ifFalse: [app watch: aManager].
    ^app
  ]
  openJobsPanel [
    | w |
    w := self jobsWatcher.
    ^self openJobsPanelOn: (w isNil ifTrue: [IoManager default] ifFalse: [w manager])
  ]
]

"Files dropped from the host system on a window whose application shows a folder (dropDirectory):
 a copy job into it, submitted by the application's process (its authority), shown by the panel"
Application extend [
  dropDirectory [ ^nil ]
  copyDroppedFiles: paths [ ^IoManager default submit: (IoCopyJob sources: paths into: self dropDirectory) ]
]

Eval [ Application register: IoJobsTool ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Checkbox Constraint DataTable Date Delay Desktop Dialog Fs IoCopyJob IoJob IoJobObserver IoManager
  IoPromptAnswerer Label Set Vertical"
