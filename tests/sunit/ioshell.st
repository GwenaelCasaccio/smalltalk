"Shell commands on jobs (epic #573, step 5): cp, mv, rm and trash run as jobs of the I/O manager in
 the caller's process (same results and errors as before, now chunked, undoable and interrupted by
 Ctrl-C), the io command, the jobs panel and its question dialogs on a simulated screen"

TestCase subclass: IoShellTest [
  setUp [
    Processor timeSlice: 0.
    MemFsControl reset.
    Trash style: #freedesktop.
    (Fs exists: '/home') ifFalse: [Fs mkdir: '/home'].
    (Fs lexists: '/s') ifTrue: [self removeTree: '/s'].
    (Fs lexists: Trash home) ifTrue: [self removeTree: Trash home].
    Fs mkdir: '/s'. Fs mkdir: '/s/a'. Fs write: '/s/a/f' with: 'eff'. Fs mkdir: '/s/b'
  ]
  tearDown [
    MemFsControl reset. Trash style: nil.
    (Fs lexists: '/s') ifTrue: [self removeTree: '/s'].
    (Fs lexists: Trash home) ifTrue: [self removeTree: Trash home]
  ]
  removeTree: p [
    (Fs lkind: p) = 1 ifTrue: [(Fs names: p) do: [:n | self removeTree: (Fs join: p with: n)]. ^Fs rmdir: p].
    Fs unlink: p
  ]
  manager [ ^IoManager default ]
  testCpRunsAJobAndIsUndoable [
    | e n |
    n := self manager history size.
    e := Cp new from: '/s/a' to: '/s/b'.
    (self expect: e path) to equal: '/s/b/a'.
    (self expect: (Fs read: '/s/b/a/f')) to equal: 'eff'.
    (self expect: self manager history first class) to equal: IoCopyJob.
    (self expect: self manager history size) to equal: (n + 1 min: 50).
    (self expect: (Smalltalk at: 'io') undoable) to equal: 'Undo Copy a'.
    (Smalltalk at: 'io') undo.
    (self expect: (Fs names: '/s/b')) to beEmpty
  ]
  testCpReplacesFilesAndMergesDirectories [
    Fs mkdir: '/s/b/a'. Fs write: '/s/b/a/f' with: 'old'. Fs write: '/s/b/a/g' with: 'kept'.
    Cp new from: '/s/a' to: '/s/b'.
    (self expect: (Fs read: '/s/b/a/f')) to equal: 'eff'.
    (self expect: (Fs read: '/s/b/a/g')) to equal: 'kept'
  ]
  testCpOnConflict [
    Fs write: '/s/b/f' with: 'old'.
    Cp new from: '/s/a/f' to: '/s/b' onConflict: #skip.
    (self expect: (Fs read: '/s/b/f')) to equal: 'old'.
    Cp new from: '/s/a/f' to: '/s/b' onConflict: #rename.
    (self expect: (Fs read: '/s/b/f 2')) to equal: 'eff'
  ]
  testErrorsAreTheFileErrors [
    (self expect: [Cp new from: '/s/nothing' to: '/s/b'] ) to raise: FileError.
    (self expect: [Cp new from: '/s/a' to: '/s/a/x'] ) to raise: FileError.
    MemFsControl readOnly: '/s/b'.
    (self expect: [Mv new from: '/s/a' to: '/s/b'] ) to raise: FileError
  ]
  testMvAcrossVolumes [
    MemFsControl volume: '/s/b'.
    Mv new from: '/s/a' to: '/s/b'.
    (self expect: (Fs read: '/s/b/a/f')) to equal: 'eff'.
    (self expect: (Fs lexists: '/s/a')) to beFalse
  ]
  testRmGoesToTheTrashAndForeverDeletes [
    | before |
    Rm new path: '/s/a/f'.
    (self expect: (Trash items collect: [:i | i path]) asArray) to equal: #('/s/a/f').
    (Smalltalk at: 'io') undo.
    (self expect: (Fs read: '/s/a/f')) to equal: 'eff'.
    before := (Smalltalk at: 'io') undoable.
    Rm new forever: '/s/a'.
    (self expect: (Fs lexists: '/s/a')) to beFalse.
    "a delete is not undoable"
    (self expect: (Smalltalk at: 'io') undoable) to equal: before
  ]
  "Ctrl-C (a UserInterrupt in the shell's process) during a long cp: the job is cancelled, no part"
  testInterruptDuringALongCopy [
    <timeout: 60000>
    | p done job |
    MemFsControl pattern: '/s/a/big' size: 64 * 1024 * 1024 seed: 3.
    done := Semaphore new.
    p := [[Cp new from: '/s/a/big' to: '/s/b'] on: UserInterrupt do: [:e | e return: nil]. done signal] newProcess.
    "below this process: the polling below preempts the copy"
    p priority: Processor activeProcess priority - 1.
    p resume.
    [(job := self manager running detect: [:j | j class == IoCopyJob] ifNone: [nil]) notNil and: [job progress bytesDone > 0]]
      whileFalse: [(Delay forMilliseconds: 1) wait].
    p signal: UserInterrupt new.
    done wait.
    (self expect: job state) to equal: #cancelled.
    (self expect: (Fs lexists: '/s/b/big')) to beFalse.
    (self expect: (IoManager new partialsIn: '/s')) to beEmpty.
    (self expect: (self manager running includes: job)) to beFalse
  ]
  testIoCommand [
    | io m job s |
    io := Smalltalk at: 'io'.
    (self expect: (io helpText includesSubstring: 'io undo')) to beTrue.
    m := self manager.
    job := IoCopyJob from: '/s/a' to: '/s/b'.
    job checkpointHook: [:j :k | k = 1 ifTrue: [j pause]].
    s := Semaphore new.
    job when: [:ev :j | ev == #paused ifTrue: [s signal]].
    m submit: job.
    s wait.
    (self expect: (io value includes: job)) to beTrue.
    "paused at the first checkpoint, in the prescan: no totals yet"
    (self expect: job summary) to equal: '#' , job id printString , ' Copy a  paused  0 %'.
    io resume: job id.
    io wait: job id.
    (self expect: job state) to equal: #done.
    (self expect: (io history includes: job)) to beTrue.
    (self expect: [io cancel: 0]) to raise: IoError
  ]
  testSizeStrings [
    (self expect: (#(0 999 1000 1234567 1000000000 5500000000000) collect: [:n | IoJob sizeString: n]))
      to equal: #('0 B' '999 B' '1.0 kB' '1.2 MB' '1.0 GB' '5.5 TB')
  ]
]

"The jobs panel on a simulated screen (no desktop process: posted events run at once)"
TestCase subclass: IoJobsToolTest [
  | screen desktop m app |
  setUp [
    Processor timeSlice: 0.
    MemFsControl reset.
    Trash style: #freedesktop.
    (Fs exists: '/home') ifFalse: [Fs mkdir: '/home'].
    (Fs lexists: '/p') ifTrue: [self removeTree: '/p'].
    Fs mkdir: '/p'. Fs mkdir: '/p/src'. Fs mkdir: '/p/dst'.
    Fs write: '/p/src/f' with: 'new'.
    screen := Screen width: 100 height: 30.
    desktop := Desktop on: screen.
    m := IoManager new.
    app := desktop launch: IoJobsTool.
    app watch: m
  ]
  tearDown [ MemFsControl reset. Trash style: nil. (Fs lexists: '/p') ifTrue: [self removeTree: '/p'] ]
  removeTree: p [
    (Fs lkind: p) = 1 ifTrue: [(Fs names: p) do: [:n | self removeTree: (Fs join: p with: n)]. ^Fs rmdir: p].
    Fs unlink: p
  ]
  "the job's end, and the panel's (the manager's observers get #finished after the job's own)"
  settle: aJob [ m waitFor: aJob. [m isIdle] whileFalse: [(Delay forMilliseconds: 1) wait] ]
  shows: aString [
    desktop draw.
    ^screen lines anySatisfy: [:l | (l indexOfSubstring: aString) > 0]
  ]
  testRowsAndHistory [
    | job s |
    job := IoCopyJob from: '/p/src/f' to: '/p/dst'.
    job checkpointHook: [:j :k | k = 1 ifTrue: [j pause]].
    s := Semaphore new.
    job when: [:ev :j | ev == #paused ifTrue: [s signal]].
    m submit: job.
    s wait.
    (self expect: (self shows: 'Copy f')) to beTrue.
    (self expect: (self shows: 'paused')) to beTrue.
    (self expect: app selectedJob == job) to beTrue.
    desktop handleEvent: $r value.
    self settle: job.
    (self expect: (self shows: 'Undo Copy f')) to beTrue.
    (self expect: (app historyTable rowCount)) to equal: 1.
    (self expect: (self shows: 'Copy f: done')) to beTrue
  ]
  testPauseAndCancelByKeys [
    | job s |
    job := IoCopyJob from: '/p/src/f' to: '/p/dst'.
    job checkpointHook: [:j :k | k = 1 ifTrue: [j pause]].
    s := Semaphore new.
    job when: [:ev :j | ev == #paused ifTrue: [s signal]].
    m submit: job.
    s wait.
    desktop handleEvent: Key delete.
    self settle: job.
    (self expect: job state) to equal: #cancelled.
    (self expect: (self shows: 'Copy f: cancelled')) to beTrue.
    (self expect: (Fs names: '/p/dst')) to beEmpty
  ]
  testConflictDialog [
    | job |
    Fs write: '/p/dst/f' with: 'old'.
    job := m submit: (IoCopyJob from: '/p/src/f' to: '/p/dst').
    [job question notNil] whileFalse: [(Delay forMilliseconds: 1) wait].
    (self expect: (self shows: 'File exists')) to beTrue.
    (self expect: (self shows: 'A file named f exists in /p/dst.')) to beTrue.
    (self expect: (self shows: 'Keep both names the new one f 2')) to beTrue.
    (self expect: (self shows: 'Replace')) to beTrue.
    "Escape: skip"
    desktop handleEvent: Key escape.
    self settle: job.
    (self expect: job state) to equal: #done.
    (self expect: (Fs read: '/p/dst/f')) to equal: 'old'
  ]
  testConflictApplyToAll [
    | job n |
    Fs mkdir: '/p/src/d'. Fs mkdir: '/p/dst/d'.
    #('x' 'y') do: [:f | Fs write: '/p/src/d/' , f with: 'new'. Fs write: '/p/dst/d/' , f with: 'old'].
    job := (IoCopyJob from: '/p/src/d' to: '/p/dst') onConflict: #merge; yourself.
    m submit: job.
    [job question notNil] whileFalse: [(Delay forMilliseconds: 1) wait].
    app mainWindow dialog applyBox value: true.
    app mainWindow dialog buttons first press.
    self settle: job.
    (self expect: job state) to equal: #done.
    (self expect: (Fs read: '/p/dst/d/y')) to equal: 'new'
  ]
  testErrorDialogRetryAfterTheFaultClears [
    | job |
    MemFsControl fault: #read under: '/p/src/f' errno: 13.
    job := m submit: (IoCopyJob from: '/p/src/f' to: '/p/dst').
    [job question notNil] whileFalse: [(Delay forMilliseconds: 1) wait].
    (self expect: (self shows: 'Permission denied')) to beTrue.
    (self expect: (self shows: 'Ignore all')) to beTrue.
    MemFsControl clearFaults.
    desktop handleEvent: Key enter.
    self settle: job.
    (self expect: job state) to equal: #done.
    (self expect: (Fs read: '/p/dst/f')) to equal: 'new'
  ]
  testErrorDialogEscapeCancels [
    | job |
    MemFsControl fault: #read under: '/p/src/f' errno: 13.
    job := m submit: (IoCopyJob from: '/p/src/f' to: '/p/dst').
    [job question notNil] whileFalse: [(Delay forMilliseconds: 1) wait].
    desktop handleEvent: Key escape.
    self settle: job.
    (self expect: job state) to equal: #cancelled.
    (self expect: (self shows: 'Copy f: cancelled')) to beTrue
  ]
  testUndoFromThePanel [
    m run: (IoCopyJob from: '/p/src/f' to: '/p/dst').
    (self expect: (self shows: 'Ctrl-Z: Undo Copy f')) to beTrue.
    desktop handleEvent: (Key withCtrl: $z value).
    [m isIdle] whileFalse: [(Delay forMilliseconds: 1) wait].
    (self expect: (Fs names: '/p/dst')) to beEmpty
  ]
]
