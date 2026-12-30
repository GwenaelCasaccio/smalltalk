"Kernel: the I/O manager (epic #573, step 3). A kernel service, one per domain (the host and each
 light vat), independent of any application: it queues jobs, runs them with bounded concurrency in
 their own processes at priority 4, reports to any number of observers without ever waiting for
 them, and turns conflicts and errors into questions answered asynchronously by a UI, or by the
 job's policy when nobody answers. Docs: docs/files.md, journal docs/journal/fichiers.md."

"A question of a job: kind #conflict or #error, a subject (paths, the error), the possible choices.
 answer: (from any process, once) wakes the job, which waits on the question's own semaphore and on
 nothing else; applyToAll asks the job to give the same answer to the next questions of this kind."
Object subclass: IoQuestion [
  | job kind subject choices answer applyToAll sem |
  IoQuestion class >> job: aJob kind: aKind subject: aSubject choices: anArray [ ^self new setJob: aJob kind: aKind subject: aSubject choices: anArray ]
  setJob: aJob kind: aKind subject: aSubject choices: anArray [ job := aJob. kind := aKind. subject := aSubject. choices := anArray. applyToAll := false. sem := Semaphore new ]
  job [ ^job ]
  kind [ ^kind ]
  subject [ ^subject ]
  choices [ ^choices ]
  answer [ ^answer ]
  applyToAll [ ^applyToAll ]
  isAnswered [ ^answer notNil ]
  answer: aChoice [ ^self answer: aChoice applyToAll: false ]
  "the first answer wins; a choice that is not offered is an error"
  answer: aChoice applyToAll: aBoolean [
    answer notNil ifTrue: [^self].
    (choices includes: aChoice) ifFalse: [^IoError new signal: 'not a choice: ' , aChoice printString].
    answer := aChoice.
    applyToAll := aBoolean == true.
    sem signal
  ]
  "the job gives up waiting (cancelled): #cancel"
  withdraw [ answer isNil ifTrue: [answer := #cancel. sem signal] ]
  "(the job's worker only) waits for the answer"
  waitAnswer [ sem wait. ^answer ]
  printOn: aStream [ aStream nextPutAll: 'an IoQuestion('; print: kind; space; print: subject; nextPut: $) ]
]

"How events reach one observer. With a poster (an Application, or anything that answers post:),
 events are run later in the poster's process, never in the job's: the job never waits for them.
 Progress and item events are coalesced: at most one is waiting in the poster at a time (it reads
 the latest progress when it runs) and at most one is posted per 100 ms of virtual time; the other
 events (#started #paused #resumed #question #finished #ended) are always delivered. Without a poster the
 observer runs in the job's process. An observer's error never reaches the job."
Object subclass: IoObserverLink [
  | observer poster pending lastPost |
  IoObserverLink class >> observer: anObserver poster: aPoster [ ^self new setObserver: anObserver poster: aPoster ]
  "shortest interval between two progress deliveries (µs of virtual time)"
  IoObserverLink class >> progressInterval [ ^100000 ]
  setObserver: anObserver poster: aPoster [ observer := anObserver. poster := aPoster. pending := false ]
  observer [ ^observer ]
  poster [ ^poster ]
  answersQuestions [ ^[observer answersIoQuestions == true] on: Error do: [:e | e return: false] ]
  event: anEvent job: aJob [
    | now |
    (anEvent == #progress or: [anEvent == #item]) ifTrue: [
      pending ifTrue: [^self].
      now := Delay clock.
      (lastPost notNil and: [now - lastPost < IoObserverLink progressInterval]) ifTrue: [^self].
      lastPost := now.
      poster isNil ifTrue: [^self run: anEvent job: aJob].
      pending := true.
      ^poster post: [pending := false. self run: anEvent job: aJob]].
    poster isNil ifTrue: [^self run: anEvent job: aJob].
    poster post: [self run: anEvent job: aJob]
  ]
  run: anEvent job: aJob [
    [anEvent == #progress ifTrue: [^observer jobProgress: aJob].
     anEvent == #item ifTrue: [^observer jobItem: aJob].
     anEvent == #started ifTrue: [^observer jobStarted: aJob].
     anEvent == #question ifTrue: [^observer jobQuestion: aJob].
     anEvent == #finished ifTrue: [^observer jobFinished: aJob].
     anEvent == #ended ifTrue: [^observer jobEnded: aJob].
     observer jobState: aJob]
      on: Error do: [:e | e return: nil]
  ]
]

"Protocol of observers (a subclass is convenient, not required): every event of the jobs it
 observes. answersIoQuestions true: it shows questions to someone who answers them (the job then
 waits for an answer instead of applying its #ask policy)."
Object subclass: IoJobObserver [
  answersIoQuestions [ ^false ]
  jobStarted: aJob [ ]
  jobProgress: aJob [ ]
  jobItem: aJob [ ]
  "paused or resumed"
  jobState: aJob [ ]
  "aJob question is waiting for an answer"
  jobQuestion: aJob [ ]
  jobFinished: aJob [ ]
  "(observers of the manager) aJob left the running jobs: it is in the history, and what it did in
   the undo stack"
  jobEnded: aJob [ ]
]

"An observer made of a block [:event :job] (scripts, tests)"
IoJobObserver subclass: IoBlockObserver [
  | block answers |
  IoBlockObserver class >> on: aBlock [ ^self new setBlock: aBlock answers: false ]
  IoBlockObserver class >> answering: aBlock [ ^self new setBlock: aBlock answers: true ]
  setBlock: aBlock answers: aBoolean [ block := aBlock. answers := aBoolean ]
  answersIoQuestions [ ^answers ]
  jobStarted: aJob [ block value: #started value: aJob ]
  jobProgress: aJob [ block value: #progress value: aJob ]
  jobItem: aJob [ block value: #item value: aJob ]
  jobState: aJob [ block value: aJob state value: aJob ]
  jobQuestion: aJob [ block value: #question value: aJob ]
  jobFinished: aJob [ block value: #finished value: aJob ]
  jobEnded: aJob [ block value: #ended value: aJob ]
]

"The I/O manager of a domain (IoManager default). submit: queues a job and returns it; at most
 `concurrency` jobs run at once (2 by default), each in its own worker process at priority 4. The
 worker is created by the submitter's process (newProcess): it inherits its vat and environment
 (#fileAccess, #capability, #cwd), so a job never has more authority than whoever submitted it.
 Queued jobs can be reordered (moveToFront:), paused (they wait in the queue), cancelled (they end
 at once). Finished jobs go to a bounded history, most recent first."
Object subclass: IoManager [
  | queue running concurrency mutex history historyLimit observers nextId undo inPlace |
  Default := DomainLocal new.
  IoManager class >> default [ ^Default ifAbsentPut: [self new] ]
  IoManager class >> new [ ^self basicNew initManager ]
  "priority of the workers: computations (below the applications and the compositor)"
  IoManager class >> workerPriority [ ^4 ]
  initManager [
    queue := OrderedCollection new. running := OrderedCollection new. concurrency := 2.
    mutex := Semaphore forMutualExclusion. history := OrderedCollection new. historyLimit := 50.
    observers := OrderedCollection new. nextId := 0. inPlace := OrderedCollection new
  ]
  concurrency [ ^concurrency ]
  concurrency: n [
    (n isInteger and: [n >= 1]) ifFalse: [^IoError new signal: 'concurrency must be at least 1'].
    concurrency := n.
    self schedule
  ]
  historyLimit: n [ historyLimit := n max: 0. mutex critical: [self trimHistory] ]
  "running jobs, then queued ones, in order"
  jobs [ ^mutex critical: [(running , inPlace , queue) asArray] ]
  "running jobs, those run in place (shell) included"
  running [ ^mutex critical: [(running , inPlace) asArray] ]
  queued [ ^mutex critical: [queue asArray] ]
  history [ ^mutex critical: [history asArray] ]
  isIdle [ ^mutex critical: [running isEmpty and: [inPlace isEmpty and: [queue isEmpty]]] ]

  "--- observers of every job of this manager"
  observe: anObserver [ ^self observe: anObserver in: nil ]
  "events delivered through aPoster's post: (an Application): never in the job's process"
  observe: anObserver in: aPoster [ | l | l := IoObserverLink observer: anObserver poster: aPoster. mutex critical: [observers add: l]. ^l ]
  unobserve: anObserver [ mutex critical: [observers := observers reject: [:l | l observer == anObserver]] ]
  links [ ^mutex critical: [observers asArray] ]
  job: aJob event: anEvent [ self links do: [:l | l event: anEvent job: aJob] ]
  "true if an observer of aJob (its own or the manager's) answers questions"
  hasAnswererFor: aJob [ ^(aJob links , self links) anySatisfy: [:l | l answersQuestions] ]

  "--- submitting and controlling"
  submit: aJob [
    | worker |
    aJob state == #queued ifFalse: [^IoError new signal: 'this job was already submitted or run'].
    aJob manager isNil ifFalse: [^IoError new signal: 'this job was already submitted'].
    "made here, by the submitter's process: the worker has its vat and environment"
    worker := [self runWorker: aJob] newProcess.
    worker priority: IoManager workerPriority.
    worker name: 'io job'.
    mutex critical: [
      nextId := nextId + 1.
      aJob id: nextId; manager: self; worker: worker.
      queue addLast: aJob].
    self schedule.
    ^aJob
  ]
  "runs aJob in the calling process (shell commands): among the running jobs while it runs, outside
   the concurrency bound, then in the history and the undo stack; an interrupt (Ctrl-C) that unwinds
   it leaves it cancelled. Answers the job, finished."
  runInPlace: aJob [
    aJob state == #queued ifFalse: [^IoError new signal: 'this job was already submitted or run'].
    aJob manager isNil ifFalse: [^IoError new signal: 'this job was already submitted'].
    mutex critical: [
      nextId := nextId + 1.
      aJob id: nextId; manager: self; worker: Processor activeProcess.
      inPlace addLast: aJob].
    [[aJob runHere] ifCurtailed: [aJob isFinished ifFalse: [aJob markCancelled]]] ensure: [self ended: aJob].
    ^aJob
  ]
  runWorker: aJob [ [aJob runHere] ensure: [self ended: aJob] ]
  ended: aJob [
    "what a job did is recorded for undo, even when it was cancelled or failed half way"
    ((aJob respondsTo: #undoRecord) and: [aJob isFinished]) ifTrue: [
      [aJob undoRecord ifNotNil: [:r | self undoManager record: r]] on: Error do: [:e | e return: nil]].
    mutex critical: [
      running remove: aJob ifAbsent: [nil].
      inPlace remove: aJob ifAbsent: [nil].
      queue remove: aJob ifAbsent: [nil].
      (history includes: aJob) ifFalse: [history addFirst: aJob].
      self trimHistory].
    self job: aJob event: #ended.
    self schedule
  ]
  trimHistory [ [history size > historyLimit] whileTrue: [history removeLast] ]
  "starts queued jobs (not paused ones) while there is room"
  schedule [
    | start |
    start := OrderedCollection new.
    mutex critical: [| i j |
      i := 1.
      [running size < concurrency and: [i <= queue size]] whileTrue: [
        j := queue at: i.
        j isPauseRequested
          ifTrue: [i := i + 1]
          ifFalse: [queue removeIndex: i. running addLast: j. start add: j]]].
    start do: [:j | j worker resume]
  ]
  isQueued: aJob [ ^mutex critical: [queue includes: aJob] ]
  "a queued job ends at once; a running one at its next checkpoint"
  cancel: aJob [
    | wasQueued |
    aJob cancel.
    wasQueued := mutex critical: [(queue includes: aJob) and: [queue remove: aJob. true]].
    "its worker runs outside the concurrency bound: it only records the cancellation"
    wasQueued == true ifTrue: [aJob worker resume]
  ]
  pause: aJob [ aJob pause ]
  resume: aJob [ aJob resume. self schedule ]
  moveToFront: aJob [
    mutex critical: [(queue includes: aJob) ifTrue: [queue remove: aJob. queue addFirst: aJob]].
    self schedule
  ]
  pauseAll [ self jobs do: [:j | j pause] ]
  resumeAll [ self jobs do: [:j | j resume]. self schedule ]
  cancelAll [ self jobs do: [:j | self cancel: j] ]
  "waits (on a semaphore) until aJob has finished; not in a vat's turn nor in an application's process"
  waitFor: aJob [
    | s l |
    aJob isFinished ifTrue: [^aJob].
    s := Semaphore new.
    l := aJob observe: (IoBlockObserver on: [:ev :j | ev == #finished ifTrue: [s signal]]).
    aJob isFinished ifFalse: [s wait].
    aJob unobserveLink: l.
    ^aJob
  ]
  "the undo stack of the jobs of this manager"
  undoManager [ ^undo ifNil: [undo := IoUndoManager new] ]
  "submits the undo job of the last undoable job (answers it)"
  undo [ ^self submit: self undoManager undoJob ]
  "hidden partial files (.NAME.iopart) left in a tree by copies cut short (power cut, killed
   process); links are not followed"
  partialsIn: aDirectory [
    | r |
    r := OrderedCollection new.
    self partialsIn: (Fs absolute: aDirectory) into: r.
    ^r asArray
  ]
  partialsIn: dir into: r [
    | raw i f |
    raw := [Fs namesAndStats: dir] on: FileError do: [:e | e return: nil].
    raw isNil ifTrue: [^self].
    i := 1.
    [(f := Fs statFieldsIn: raw at: i named: true) notNil] whileTrue: [| p |
      i := f at: 10.
      p := Fs join: dir with: (f at: 1).
      (f at: 2) = 1
        ifTrue: [self partialsIn: p into: r]
        ifFalse: [((f at: 2) = 0 and: [IoJob isPartName: (f at: 1)]) ifTrue: [r add: p]]]
  ]
  "removes them; answers their paths"
  cleanupPartialsIn: aDirectory [
    | parts |
    parts := self partialsIn: aDirectory.
    parts do: [:p | [Fs unlink: p] on: FileError do: [:e | e return: nil]].
    ^parts
  ]
  "submit, then wait for the end (shell, scripts): the job, finished"
  run: aJob [ self submit: aJob. ^self waitFor: aJob ]
  printOn: aStream [ aStream nextPutAll: 'an IoManager('; print: running size; nextPutAll: ' running, '; print: queue size; nextPutAll: ' queued)' ]
]

"Answers the questions of a job run in place by an interactive shell (step 5): prints the question
 and its choices, then reads a line through a reader block (the shell's line editor; a script in
 tests). A choice is the first letter of its label (Replace, Merge, Skip, Keep both, Cancel; Retry,
 Skip, Ignore all, Cancel); an upper-case letter answers it for all the following questions of the
 same kind. An empty or unknown answer asks again (5 times at most); the end of input, Ctrl-C or a
 reader error cancels the job. The shell's process holds the reader under #ioPrompt."
IoJobObserver subclass: IoPromptAnswerer [
  | reader output |
  IoPromptAnswerer class >> reader: aBlock output: aStream [ ^self new setReader: aBlock output: aStream ]
  "the answerer of the calling process's interactive shell (#ioPrompt: a block [:prompt | line or
   nil]), nil when there is none"
  IoPromptAnswerer class >> current [
    | b |
    b := Processor activeProcess environment at: #ioPrompt ifAbsent: [nil].
    ^b isNil ifTrue: [nil] ifFalse: [self reader: b output: Transcript]
  ]
  "choice -> label; the first letters are distinct within a question's choices"
  IoPromptAnswerer class >> labels [
    ^#(#(#replace 'Replace') #(#merge 'Merge') #(#skip 'Skip') #(#rename 'Keep both') #(#cancel 'Cancel')
      #(#retry 'Retry') #(#skipAll 'Ignore all'))
  ]
  IoPromptAnswerer class >> labelOf: aChoice [
    self labels do: [:e | e first == aChoice ifTrue: [^e last]].
    ^aChoice asString
  ]
  setReader: aBlock output: aStream [ reader := aBlock. output := aStream ]
  answersIoQuestions [ ^true ]
  "(the job's process, the shell's) answered before the job waits for it"
  jobQuestion: aJob [ aJob question ifNotNil: [:q | self ask: q of: aJob] ]
  describe: q of: aJob [
    | s |
    s := q subject.
    q kind == #conflict ifFalse: [^aJob title , ': ' , s description , ' (' , s path , ')'].
    ^(Fs basename: s target) , ' exists in ' , (Fs dirname: s target) , ' (existing '
      , (s targetKind == #directory ifTrue: ['folder'] ifFalse: [IoJob sizeString: s targetSize]) , ', new '
      , (s sourceKind == #directory ifTrue: ['folder'] ifFalse: [IoJob sizeString: s sourceSize]) , ')'
  ]
  promptFor: q [
    | w |
    w := WriteStream on: String new.
    q choices do: [:c | | l | l := self class labelOf: c. w nextPut: $[; nextPut: l first; nextPut: $]; nextPutAll: (l copyFrom: 2 to: l size); nextPutAll: ', '].
    w nextPutAll: 'upper case for all? '.
    ^w contents
  ]
  choiceFor: aChar in: q [
    | c |
    c := aChar asLowercase.
    ^q choices detect: [:k | (self class labelOf: k) first asLowercase = c] ifNone: [nil]
  ]
  ask: q of: aJob [
    | line c |
    output show: (self describe: q of: aJob); nl.
    5 timesRepeat: [
      line := [reader value: (self promptFor: q)] on: Error do: [:e | e return: nil].
      line isString ifFalse: [^q answer: #cancel applyToAll: false].
      line := line trimSeparators.
      line isEmpty ifFalse: [
        c := self choiceFor: line first in: q.
        c notNil ifTrue: [^q answer: c applyToAll: line first isUppercase]]].
    ^q answer: #cancel applyToAll: false
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Delay DomainLocal Error FileError Fs IoError IoJob IoUndoManager Object OrderedCollection Processor
  Semaphore String Transcript WriteStream"
