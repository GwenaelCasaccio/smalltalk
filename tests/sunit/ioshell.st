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
  "io compress:to: and io extract: run archive jobs here, like cp; refusals are said"
  testIoArchives [
    | io out a d |
    io := Smalltalk at: 'io'.
    (self expect: (io helpText includesSubstring: 'io extract: a')) to beTrue.
    a := io compress: '/s/a' to: '/s/b/a.tgz'.
    (self expect: a) to equal: '/s/b/a.tgz'.
    d := io extract: a.
    (self expect: d) to equal: '/s/b/a'.
    (self expect: (Fs read: '/s/b/a/a/f')) to equal: 'eff'.
    d := io extract: a into: '/s'.
    (self expect: d) to equal: '/s/a 2'.
    (self expect: (Fs read: '/s/a 2/a/f')) to equal: 'eff'.
    (self expect: [io compress: '/s/a' to: '/s/b/a.rar']) to raise: Error.
    (self expect: [io extract: '/s/a/f']) to raise: Error.
    Fs write: '/s/bad.tar' with: (TarWriter headerFor: '../up' type: $0 size: 1 mode: 8r644 mtime: 0 link: nil) , (TarWriter padded: 'x') , TarWriter end.
    out := WriteStream on: String new.
    Transcript redirectTo: out during: [d := io extract: '/s/bad.tar'].
    (self expect: (out contents includesSubstring: 'refused ../up: unsafe name')) to beTrue.
    (self expect: (Fs names: d)) to beEmpty.
    (self expect: (Fs lexists: '/up')) to beFalse
  ]
  "an interactive shell answers the questions left to #ask at a prompt: the first letter of a
   choice, upper case for all; unknown answers ask again; the end of input cancels"
  prompted: lines during: aBlock [
    | out q env |
    q := lines readStream.
    out := WriteStream on: String new.
    env := Processor activeProcess environment.
    env at: #ioPrompt put: [:p | out nextPutAll: p; nl. q atEnd ifTrue: [nil] ifFalse: [q next]].
    [Transcript redirectTo: out during: aBlock] ensure: [env removeKey: #ioPrompt ifAbsent: [nil]].
    ^out contents
  ]
  testShellPromptKeepsBoth [
    | out |
    Fs write: '/s/b/f' with: 'old'.
    out := self prompted: #('x' '' 'k') during: [Cp new from: '/s/a/f' to: '/s/b' onConflict: #ask].
    (self expect: (out includesSubstring: 'f exists in /s/b (existing 3 B, new 3 B)')) to beTrue.
    (self expect: (out includesSubstring: '[R]eplace, [S]kip, [K]eep both, [C]ancel, upper case for all? ')) to beTrue.
    (self expect: (Fs read: '/s/b/f')) to equal: 'old'.
    (self expect: (Fs read: '/s/b/f 2')) to equal: 'eff'
  ]
  testShellPromptUpperCaseAnswersAll [
    | out |
    Fs mkdir: '/s/b/a'. Fs write: '/s/b/a/f' with: 'old'. Fs write: '/s/a/g' with: 'gee'. Fs write: '/s/b/a/g' with: 'old'.
    out := self prompted: #('M' 'R') during: [Cp new from: '/s/a' to: '/s/b' onConflict: #ask].
    "one question for the folder (merge), one for its files (replace all)"
    (self expect: (out occurrencesOfString: 'upper case for all?')) to equal: 2.
    (self expect: (Fs read: '/s/b/a/f')) to equal: 'eff'.
    (self expect: (Fs read: '/s/b/a/g')) to equal: 'gee'
  ]
  testShellPromptEndOfInputCancels [
    | job |
    Fs write: '/s/b/f' with: 'old'.
    self prompted: #() during: [Cp new from: '/s/a/f' to: '/s/b' onConflict: #ask].
    job := self manager history first.
    (self expect: job state) to equal: #cancelled.
    (self expect: (Fs read: '/s/b/f')) to equal: 'old'
  ]
  "without a prompt (not interactive) nobody answers: the job fails as in step 3"
  testAskWithoutAPromptFails [
    Fs write: '/s/b/f' with: 'old'.
    (self expect: [Cp new from: '/s/a/f' to: '/s/b' onConflict: #ask]) to raise: IoError.
    (self expect: (Fs read: '/s/b/f')) to equal: 'old'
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
  "aString shows within 2 s of virtual time (events delivered after the manager went idle)"
  eventuallyShows: aString [
    | t |
    t := Delay clock.
    [(self shows: aString) or: [Delay clock - t > 2000000]] whileFalse: [(Delay forMilliseconds: 5) wait].
    ^self shows: aString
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
  "the top-bar indicator: running jobs and their percent; a click opens the panel"
  testIndicatorInTheTopBar [
    | job s seg |
    app requestQuit. desktop draw.
    desktop watchJobs: m.
    (self expect: (self shows: ' Jobs ')) to beFalse.
    MemFsControl pattern: '/p/src/big' size: 300000 seed: 1.
    job := IoCopyJob from: '/p/src/big' to: '/p/dst'.
    job checkpointHook: [:j :k | k = 4 ifTrue: [j pause]].
    s := Semaphore new.
    job when: [:ev :j | ev == #paused ifTrue: [s signal]].
    m submit: job.
    s wait.
    (self expect: (self shows: ' Jobs 1 · ' , job progress percent printString , ' % ')) to beTrue.
    (self expect: job progress percent > 0) to beTrue.
    seg := desktop topBarSegments detect: [:x | (x at: 3) == #jobs].
    (self expect: (desktop applicationOfClass: IoJobsTool)) to beNil.
    desktop handleMouse: (MouseEvent from: (MouseEvent encode: 0 action: 0 x: (seg at: 1) + 1 y: 0 mods: 0)).
    (self expect: (desktop applicationOfClass: IoJobsTool) notNil) to beTrue.
    (self expect: (self shows: 'Copy big')) to beTrue.
    m resume: job.
    self settle: job.
    [desktop jobsWatcher text notNil] whileTrue: [(Delay forMilliseconds: 1) wait].
    (self expect: (self shows: ' Jobs 1 · ')) to beFalse.
    desktop unwatchJobs
  ]
  "a question while the panel is closed: a notification, and the panel opens on it"
  testQuestionOpensThePanel [
    | job |
    app requestQuit. desktop draw.
    (self expect: (desktop applicationOfClass: IoJobsTool)) to beNil.
    desktop watchJobs: m.
    Fs write: '/p/dst/f' with: 'old'.
    job := m submit: (IoCopyJob from: '/p/src/f' to: '/p/dst').
    [job question notNil and: [(desktop applicationOfClass: IoJobsTool) notNil]] whileFalse: [(Delay forMilliseconds: 1) wait].
    (self expect: (self shows: 'Copy f: a question is waiting')) to beTrue.
    (self expect: (self shows: 'A file named f exists in /p/dst.')) to beTrue.
    desktop handleEvent: Key enter.
    self settle: job.
    (self expect: (Fs read: '/p/dst/f')) to equal: 'new'.
    desktop unwatchJobs
  ]
  "the end of a long job while the panel is closed is notified; a short one is not"
  testEndNotifiedWhenThePanelIsClosed [
    | job |
    app requestQuit. desktop draw.
    desktop watchJobs: m.
    m run: (IoCopyJob from: '/p/src/f' to: '/p/dst').
    [m isIdle] whileFalse: [(Delay forMilliseconds: 1) wait].
    (self expect: (self shows: 'Copy f: done')) to beFalse.
    Fs unlink: '/p/dst/f'.
    job := IoCopyJob from: '/p/src/f' to: '/p/dst'.
    job checkpointHook: [:j :k | k = 1 ifTrue: [(Delay forMilliseconds: IoDesktopWatcher notifyAfterMs + 100) wait]].
    self settle: (m submit: job).
    (self expect: (self eventuallyShows: 'Copy f: done')) to beTrue.
    desktop unwatchJobs
  ]
  "files dropped on a window that shows a folder: a copy job into it, by the application"
  testDropStartsACopyJob [
    | target w before job |
    target := desktop launch: IoDropTargetApp.
    desktop draw.
    w := target mainWindow.
    before := IoManager default history size.
    desktop dropFiles: #('/p/src/f') atX: w bounds x + 2 y: w bounds y + 2.
    [IoManager default isIdle] whileFalse: [(Delay forMilliseconds: 1) wait].
    job := IoManager default history first.
    (self expect: job class) to equal: IoCopyJob.
    (self expect: IoManager default history size > before) to beTrue.
    (self expect: (Fs read: '/p/dst/f')) to equal: 'new'
  ]
]

"An application that shows a folder: files dropped on it are copied there"
Application subclass: IoDropTargetApp [
  dropDirectory [ ^'/p/dst' ]
  start [ super start. self open: (Label text: 'drop here') title: 'Drop' ]
]

"The jobs panel and its dialogs in the native GUI: what the helper shows is the form painted, and an
 incremental paint equals a full repaint, in both themes"
TestCase subclass: IoJobsToolNativeTest [
  | device desktop m app |
  variants [ ^#(#platine #nuit) ]
  setUpFor: variant [
    Processor timeSlice: 0.
    MemFsControl reset.
    (Fs lexists: '/q') ifTrue: [self removeTree: '/q'].
    Fs mkdir: '/q'. Fs mkdir: '/q/src'. Fs mkdir: '/q/dst'.
    Fs write: '/q/src/f' with: 'new'. Fs write: '/q/dst/f' with: 'old'.
    device := NativeCellDevice on: DisplaySession simulated settings: (UiSettings new variant: variant; yourself).
    device openTitle: 'jobs' columns: 64 rows: 18.
    desktop := Desktop on: (Screen width: 64 height: 18).
    desktop device: device.
    m := IoManager new.
    app := desktop launch: IoJobsTool.
    app watch: m
  ]
  tearDown [ device isNil ifFalse: [device close]. MemFsControl reset. (Fs lexists: '/q') ifTrue: [self removeTree: '/q'] ]
  removeTree: p [
    (Fs lkind: p) = 1 ifTrue: [(Fs names: p) do: [:n | self removeTree: (Fs join: p with: n)]. ^Fs rmdir: p].
    Fs unlink: p
  ]
  fullRepaintChecksum [
    desktop screen invalidate. desktop invalidate. desktop refresh.
    ^DisplaySimulator checksumOf: device painter form
  ]
  "an incremental paint (the desktop damaged as by an event: the cells repainted, the pixels only
   where cells changed) equals a full repaint"
  checkPaint [
    | incremental |
    desktop invalidate. desktop refresh.
    incremental := DisplaySimulator checksumOf: device painter form.
    (self expect: self fullRepaintChecksum) to equal: incremental.
    ^incremental
  ]
  testPanelAndDialogPaint: variant [
    <data: #variants>
    <timeout: 60000>
    "measured: 27 s (platine) and 36 s (nuit) of virtual time, mostly checksums of the form in Smalltalk"
    | job s rows dialog |
    self setUpFor: variant.
    desktop watchJobs: m.
    job := IoCopyJob from: '/q/src/f' to: '/q/dst'.
    job checkpointHook: [:j :k | k = 1 ifTrue: [j pause]].
    s := Semaphore new.
    job when: [:ev :j | ev == #paused ifTrue: [s signal]].
    m submit: job.
    s wait.
    rows := self checkPaint.
    (self expect: (desktop screen decorations anySatisfy: [:d | d first == #menubar])) to beTrue.
    m resume: job.
    [job question notNil] whileFalse: [(Delay forMilliseconds: 1) wait].
    dialog := self checkPaint.
    (self expect: dialog = rows) to beFalse.
    desktop handleEvent: Key escape.
    m waitFor: job.
    [m isIdle] whileFalse: [(Delay forMilliseconds: 1) wait].
    "past the end notification (its toast fades with time)"
    (Delay forMilliseconds: 5000) wait.
    self checkPaint.
    "what the helper shows is the form painted"
    (self expect: device session remoteChecksum) to equal: (DisplaySimulator checksumOf: device painter form).
    desktop unwatchJobs
  ]
  "the two themes paint the panel differently"
  testThemesDiffer [
    <timeout: 30000>
    "measured: 11 s of virtual time"
    | sums |
    sums := #(#platine #nuit) collect: [:v | | r |
      self setUpFor: v.
      r := self checkPaint.
      self tearDown.
      device := nil.
      r].
    (self expect: sums first = sums last) to beFalse
  ]
]
