"File manager operations (st/kernel/94-filemanager.st, epic #573 step 7): rename, new folder and
 file, trash and delete forever, properties, clipboard, drag and drop, the second pane, open and
 undo, every one a job of the I/O manager; errors (an existing name, a read-only folder, disk full),
 a light vat's limits, native paint of the properties dialog, dimmed cut items and the two panes."

TestCase subclass: FileOpsTest [
  | screen desktop app |
  setUp [
    Processor timeSlice: 0.
    MemFsControl reset.
    (Fs lexists: '/fo') ifTrue: [self removeTree: '/fo'].
    Fs mkdir: '/fo'. Fs mkdir: '/fo/alpha'. Fs mkdir: '/fo/beta'.
    Fs write: '/fo/notes.txt' with: 'hello'.
    Fs write: '/fo/b.txt' with: 'bee'.
    Fs write: '/fo/alpha/in.txt' with: 'in'.
    FileClipboard current clear.
    screen := Screen width: 160 height: 30.
    desktop := Desktop on: screen.
    app := desktop launch: FileManager.
    self go: '/fo'
  ]
  tearDown [
    app isNil ifFalse: [
      app listing isNil ifFalse: [app listing cancel].
      app pane stop.
      app watcher isNil ifFalse: [app watcher stop]].
    FileClipboard current clear.
    MemFsControl reset.
    (Fs lexists: '/fo') ifTrue: [self removeTree: '/fo']
  ]
  removeTree: p [
    (Fs lkind: p) = 1 ifTrue: [(Fs names: p) do: [:n | self removeTree: (Fs join: p with: n)]. ^Fs rmdir: p].
    Fs unlink: p
  ]
  settle [
    | t |
    t := Delay clock.
    [app isLoaded or: [Delay clock - t > 3000000]] whileFalse: [(Delay forMilliseconds: 1) wait].
    (self expect: app isLoaded) to beTrue
  ]
  go: aPath [ app go: aPath. self settle ]
  "the jobs this window submitted are over and the view listed again"
  waitJobs [
    | t |
    t := Delay clock.
    [app submitted isEmpty or: [Delay clock - t > 5000000]] whileFalse: [(Delay forMilliseconds: 2) wait].
    (self expect: app submitted) to beEmpty.
    self settle
  ]
  shows: aString [
    desktop draw.
    ^screen lines anySatisfy: [:l | (l indexOfSubstring: aString) > 0]
  ]
  names [ ^(app content entries collect: [:e | e label]) asArray ]
  key: ev [ desktop handleEvent: ev ]
  select: aName [ app content selectName: aName ]
  dialog [ ^app mainWindow dialog ]
  "answers the one-line dialog with aString"
  answer: aString [
    (self expect: self dialog notNil) to beTrue.
    self dialog input text: aString.
    self dialog submit
  ]

  testRenameByF2 [
    self select: 'notes.txt'.
    self key: (Key function: 2).
    (self expect: self dialog input text) to equal: 'notes.txt'.
    self answer: 'memo.txt'.
    self waitJobs.
    (self expect: self names) to equal: #('alpha' 'beta' 'b.txt' 'memo.txt').
    (self expect: app content selectedEntry label) to equal: 'memo.txt'.
    (self expect: (Fs read: '/fo/memo.txt')) to equal: 'hello'
  ]
  "a name with a slash is not accepted by the dialog"
  testRenameRefusesAPath [
    self select: 'notes.txt'.
    self key: (Key function: 2).
    self dialog input text: 'a/b'.
    self dialog submit.
    (self expect: self dialog notNil) to beTrue.
    self key: Key escape.
    (self expect: self dialog) to beNil.
    (self expect: app submitted) to beEmpty
  ]
  "onto an existing name: a conflict nobody answers here (no desktop watcher), the job fails and
   says so"
  testRenameOntoAnExistingName [
    self select: 'notes.txt'.
    app renameSelection.
    self answer: 'b.txt'.
    self waitJobs.
    (self expect: (Fs read: '/fo/b.txt')) to equal: 'bee'.
    (self expect: (Fs read: '/fo/notes.txt')) to equal: 'hello'.
    (self expect: (app lastMessage indexOfSubstring: 'Rename notes.txt')) to beGreaterThan: 0
  ]
  testNewFolderByF7 [
    self key: (Key function: 7).
    (self expect: self dialog input text) to equal: 'New folder'.
    self answer: 'New folder'.
    self waitJobs.
    (self expect: (Fs isDirectory: '/fo/New folder')) to beTrue.
    (self expect: app content selectedEntry label) to equal: 'New folder'.
    "the next proposal is free"
    app newFolder.
    (self expect: self dialog input text) to equal: 'New folder 2'.
    self key: Key escape
  ]
  testNewEmptyFile [
    self key: (Key withShift: (Key function: 7)).
    (self expect: self dialog input text) to equal: 'Empty file'.
    self answer: 'e.txt'.
    self waitJobs.
    (self expect: (Fs read: '/fo/e.txt')) to equal: ''.
    "never over an existing file"
    app newFile.
    self answer: 'b.txt'.
    self waitJobs.
    (self expect: (Fs read: '/fo/b.txt')) to equal: 'bee'
  ]
  testTrashByDeleteThenUndo [
    self select: 'b.txt'.
    self key: Key delete.
    self waitJobs.
    (self expect: (Fs exists: '/fo/b.txt')) to beFalse.
    (self expect: (self names includes: 'b.txt')) to beFalse.
    self key: (Key withCtrl: $z value).
    self waitJobs.
    (self expect: (Fs read: '/fo/b.txt')) to equal: 'bee'.
    (self expect: (self names includes: 'b.txt')) to beTrue
  ]
  testDeleteForeverIsConfirmed [
    self select: 'b.txt'.
    self key: (Key withShift: Key delete).
    (self expect: (self shows: 'Delete b.txt forever?')) to beTrue.
    self key: Key escape.
    (self expect: (Fs exists: '/fo/b.txt')) to beTrue.
    self key: (Key withShift: Key delete).
    self key: Key enter.
    self waitJobs.
    (self expect: (Fs exists: '/fo/b.txt')) to beFalse
  ]
  testCopyPasteIntoAFolder [
    | n |
    self key: Key end.
    self key: 32.
    self key: Key up.
    self key: 32.
    n := app selectionPaths size.
    (self expect: n) to equal: 2.
    self key: (Key withCtrl: $c value).
    self go: '/fo/beta'.
    self key: (Key withCtrl: $v value).
    self waitJobs.
    (self expect: self names) to equal: #('b.txt' 'notes.txt').
    (self expect: (Fs exists: '/fo/notes.txt')) to beTrue
  ]
  "pasting where the files are gives them free names"
  testPasteInTheSameFolder [
    self select: 'b.txt'.
    app copySelection.
    app paste.
    self waitJobs.
    (self expect: (self names includes: 'b 2.txt')) to beTrue
  ]
  testCutIsDimmedThenMoved [
    self select: 'b.txt'.
    self key: (Key withCtrl: $x value).
    (self expect: app content cutPaths asArray) to equal: #('/fo/b.txt').
    self go: '/fo/alpha'.
    app paste.
    self waitJobs.
    (self expect: (Fs exists: '/fo/b.txt')) to beFalse.
    (self expect: (Fs read: '/fo/alpha/b.txt')) to equal: 'bee'.
    (self expect: app content cutPaths) to beEmpty.
    "the clipboard is empty after a cut was pasted"
    (self expect: FileClipboard current isEmpty) to beTrue
  ]
  "the system's text clipboard holds the paths; a list of paths copied by another program is
   pasted as a copy"
  testPathsAsText [
    self select: 'b.txt'.
    app copySelection.
    (self expect: TextView internalClipboard) to equal: '/fo/b.txt'.
    TextView clipboard: '/fo/notes.txt
file:///fo/alpha'.
    self go: '/fo/beta'.
    app paste.
    self waitJobs.
    (self expect: self names) to equal: #('alpha' 'notes.txt').
    (self expect: (FileClipboard pathsIn: 'not a path')) to beNil.
    (self expect: (FileClipboard pathsIn: '/a' , (String with: (Character value: 0)))) to beNil.
    (self expect: (FileClipboard pathsIn: 'file:///a%2')) to beNil
  ]
  "Ctrl-V with a conflict answered by policy: the copy keeps both"
  testPasteConflictKeepsBoth [
    | j |
    Fs write: '/fo/beta/b.txt' with: 'old'.
    FileClipboard current put: #('/fo/b.txt') cut: false.
    self go: '/fo/beta'.
    j := app paste.
    j onConflict: #rename.
    self waitJobs.
    (self expect: (Fs read: '/fo/beta/b.txt')) to equal: 'old'.
    (self expect: (Fs read: '/fo/beta/b 2.txt')) to equal: 'bee'
  ]
  "disk full during a paste: the job fails, nothing partial is left, and after the fault clears the
   paste works"
  testDiskFullDuringPaste [
    Fs write: '/fo/big' with: (String new: 50000 withAll: $x).
    FileClipboard current put: #('/fo/big') cut: false.
    self go: '/fo/beta'.
    MemFsControl quota: (Fs disk: '/') key - (Fs disk: '/') value + 1000.
    app paste.
    self waitJobs.
    (self expect: (Fs exists: '/fo/beta/big')) to beFalse.
    (self expect: (app lastMessage indexOfSubstring: 'Copy big')) to beGreaterThan: 0.
    MemFsControl noQuota.
    app paste.
    self waitJobs.
    (self expect: (Fs size: '/fo/beta/big')) to equal: 50000
  ]
  testReadOnlyFolder [
    MemFsControl readOnly: '/fo/beta'.
    FileClipboard current put: #('/fo/b.txt') cut: false.
    self go: '/fo/beta'.
    app paste.
    self waitJobs.
    (self expect: (Fs exists: '/fo/beta/b.txt')) to beFalse.
    (self expect: (app lastMessage indexOfSubstring: 'denied')) to beGreaterThan: 0
  ]
  "dragged inside the view onto a folder: a move; from elsewhere (another view): a copy"
  testDragAndDrop [
    | s other |
    self select: 'b.txt'.
    s := DragSession source: app content object: (app content dragObjectAtX: 0 y: (app content indexOfName: 'b.txt')).
    (self expect: s object) to equal: #('/fo/b.txt').
    (self expect: (app content acceptsDrop: s)) to beTrue.
    (self expect: (app dropPaths: s object into: '/fo/alpha' onto: app content from: s)) to beTrue.
    self waitJobs.
    (self expect: (Fs exists: '/fo/b.txt')) to beFalse.
    (self expect: (Fs exists: '/fo/alpha/b.txt')) to beTrue.
    "dropped on its own folder: refused"
    (self expect: (app dropPaths: #('/fo/notes.txt') into: '/fo' onto: app content from: s)) to beFalse.
    other := DragSession source: ListBox new object: #('/fo/notes.txt').
    (self expect: (app dropPaths: other object into: '/fo/beta' onto: app content from: other)) to beTrue.
    self waitJobs.
    (self expect: (Fs exists: '/fo/notes.txt')) to beTrue.
    (self expect: (Fs exists: '/fo/beta/notes.txt')) to beTrue.
    "only paths are taken"
    (self expect: (app content acceptsDrop: (DragSession source: ListBox new object: #('relative')))) to beFalse.
    (self expect: (app content acceptsDrop: (DragSession source: ListBox new object: 'text'))) to beFalse
  ]
  "F3 opens the second pane on the same folder; F5 copies, F6 moves the focused pane's selection"
  testDualPane [
    self key: (Key function: 3).
    (self expect: app isDual) to beTrue.
    [app pane isLoaded] whileFalse: [(Delay forMilliseconds: 1) wait].
    (self expect: app pane dir) to equal: '/fo'.
    (self expect: app mainWindow focusView) to beIdenticalTo: app pane view.
    app pane go: '/fo/beta'.
    [app pane isLoaded] whileFalse: [(Delay forMilliseconds: 1) wait].
    app mainWindow focusView: app content.
    self select: 'b.txt'.
    self key: (Key function: 5).
    self waitJobs.
    (self expect: (Fs read: '/fo/beta/b.txt')) to equal: 'bee'.
    [app pane isLoaded] whileFalse: [(Delay forMilliseconds: 1) wait].
    (self expect: (app pane view entries collect: [:e | e label]) asArray) to equal: #('b.txt').
    self select: 'notes.txt'.
    self key: (Key function: 6).
    self waitJobs.
    (self expect: (Fs exists: '/fo/notes.txt')) to beFalse.
    (self expect: (Fs exists: '/fo/beta/notes.txt')) to beTrue.
    self key: (Key function: 3).
    (self expect: app isDual) to beFalse.
    "F5 refreshes again with one pane"
    app functionFive.
    (self expect: app submitted) to beEmpty
  ]
  testPropertiesOfAFile [
    | d |
    self select: 'notes.txt'.
    d := app showProperties.
    (self expect: d job) to beNil.
    (self expect: (self shows: 'Name: notes.txt')) to beTrue.
    (self expect: (self shows: '5 B (5 bytes), 1 file')) to beTrue.
    (self expect: d modeInput text) to equal: '644'.
    d modeInput text: '600'.
    d applyMode.
    (self expect: ((Fs statAll: '/fo/notes.txt') at: 7) \\ 512) to equal: 8r600.
    d modeInput text: '9x'.
    (self expect: d applyMode) to beNil.
    d cancel
  ]
  "a folder is counted by a scan job; closing the dialog cancels it"
  testPropertiesScanAFolder [
    | d t |
    self select: 'alpha'.
    d := app showProperties.
    (self expect: d job notNil) to beTrue.
    t := Delay clock.
    [d job isFinished or: [Delay clock - t > 3000000]] whileFalse: [(Delay forMilliseconds: 5) wait].
    d showScan.
    (self expect: d sizeLabel text) to equal: 'Size: 2 B (2 bytes), 1 file, 1 folder'.
    d cancel.
    MemFsControl populate: '/fo/beta' count: 3000.
    self settle.
    self select: 'beta'.
    d := app showProperties.
    d cancel.
    t := Delay clock.
    [d job isFinished or: [Delay clock - t > 3000000]] whileFalse: [(Delay forMilliseconds: 5) wait].
    (self expect: d job state) to equal: #cancelled.
    MemFsControl unpopulate: '/fo/beta' count: 3000
  ]
  "Enter on a text file opens the internal editor; another file goes to the system's opener, which
   the harness does not have: said in the status line"
  testOpen [
    | ed |
    (self expect: (FileManager toolFor: '/fo/notes.txt')) to beIdenticalTo: TextEditor.
    self select: 'notes.txt'.
    self key: Key enter.
    ed := desktop applications detect: [:a | a isKindOf: TextEditor] ifNone: [nil].
    (self expect: ed notNil) to beTrue.
    Fs write: '/fo/x.bin' with: (String with: (Character value: 0) with: (Character value: 255)).
    (self expect: (FileManager toolFor: '/fo/x.bin')) to beNil.
    app openFile: '/fo/x.bin'.
    (self expect: (app lastMessage startsWith: 'x.bin: ')) to beTrue.
    ed quit
  ]
  testUndoRefusedSaysWhy [
    self select: 'b.txt'.
    app trashSelection.
    self waitJobs.
    Fs write: '/fo/b.txt' with: 'new'.
    app undoLast.
    self waitJobs.
    (self expect: (app lastMessage indexOfSubstring: 'cannot undo')) to beGreaterThan: 0.
    (self expect: (Fs read: '/fo/b.txt')) to equal: 'new'
  ]
  "Delete in the location input edits the text, it does not trash"
  testKeysOfTheLocationInput [
    app editLocation.
    self key: Key delete.
    (self expect: app submitted) to beEmpty
  ]
]

"In a light vat the same operations succeed inside the granted roots and fail as job errors outside"
TestCase subclass: FileOpsVatTest [
  testOperationsOfALightVat [
    | v done home inside outside p |
    Processor timeSlice: 0.
    MemFsControl reset.
    home := Fs expand: '~'.
    (home notEmpty and: [home first = $/]) ifFalse: [^self].
    (Fs exists: home) ifFalse: [Fs mkdir: home].
    (Fs exists: home , '/fov') ifFalse: [Fs mkdir: home , '/fov'].
    Fs write: home , '/fov/x' with: 'x'.
    (Fs exists: home , '/fov/sub') ifFalse: [Fs mkdir: home , '/fov/sub'].
    (Fs exists: '/fovout') ifFalse: [Fs mkdir: '/fovout'].
    v := Vat forHostCode: 'Files'.
    done := Semaphore new.
    p := v newProcess: [| desktop app j k |
        [desktop := Desktop on: (Screen width: 90 height: 20).
         app := FileManager new.
         app attachTo: desktop.
         app start.
         app go: home , '/fov'.
         [app isLoaded] whileFalse: [(Delay forMilliseconds: 1) wait].
         j := app submit: (IoCopyJob sources: {home , '/fov/x'} into: home , '/fov/sub').
         IoManager default waitFor: j.
         inside := j state.
         k := app submit: (IoCopyJob sources: {home , '/fov/x'} into: '/fovout').
         IoManager default waitFor: k.
         outside := {k state. k errorCode}.
         app listing isNil ifFalse: [app listing cancel].
         app watcher stop] ensure: [done signal]].
    p environment at: #fileAccess put: FileManager newAppAccess.
    p resume.
    done wait.
    (self expect: inside) to equal: #done.
    (self expect: outside first) to equal: #failed.
    (self expect: (Fs exists: '/fovout/x')) to beFalse.
    (self expect: (Fs read: home , '/fov/sub/x')) to equal: 'x'.
    Fs unlink: home , '/fov/sub/x'. Fs rmdir: home , '/fov/sub'. Fs unlink: home , '/fov/x'. Fs rmdir: home , '/fov'. Fs rmdir: '/fovout'
  ]
]

"Native paint of the properties dialog, dimmed cut items and the two panes, in both themes"
TestCase subclass: FileOpsNativeTest [
  | device desktop app |
  variants [ ^#(#platine #nuit) ]
  setUpFor: variant [
    Processor timeSlice: 0.
    MemFsControl reset.
    (Fs lexists: '/fon') ifFalse: [Fs mkdir: '/fon'. Fs mkdir: '/fon/dir'. Fs write: '/fon/a.txt' with: 'abc'. Fs write: '/fon/b.txt' with: 'b'].
    FileClipboard current clear.
    device := NativeCellDevice on: DisplaySession simulated settings: (UiSettings new variant: variant; yourself).
    device openTitle: 'files' columns: 64 rows: 18.
    desktop := Desktop on: (Screen width: 64 height: 18).
    desktop device: device.
    app := desktop launch: FileManager.
    app go: '/fon'.
    [app isLoaded] whileFalse: [(Delay forMilliseconds: 1) wait].
    self fullRepaintChecksum
  ]
  tearDown [
    app isNil ifFalse: [app pane stop. app watcher isNil ifFalse: [app watcher stop]].
    FileClipboard current clear.
    device isNil ifFalse: [device close].
    MemFsControl reset
  ]
  fullRepaintChecksum [
    desktop screen invalidate. desktop invalidate. desktop refresh.
    ^DisplaySimulator checksumOf: device painter form
  ]
  checkPaint [
    | incremental |
    desktop invalidate. desktop refresh.
    incremental := DisplaySimulator checksumOf: device painter form.
    (self expect: self fullRepaintChecksum) to equal: incremental.
    ^incremental
  ]
  testOperationsPaint: variant [
    <data: #variants>
    <timeout: 120000>
    | sums d |
    self setUpFor: variant.
    sums := OrderedCollection new.
    app content selectName: 'b.txt'.
    app cutSelection.
    sums add: self checkPaint.
    app content selectName: 'a.txt'.
    d := app showProperties.
    sums add: self checkPaint.
    d cancel.
    app togglePanes.
    [app pane isLoaded] whileFalse: [(Delay forMilliseconds: 1) wait].
    sums add: self checkPaint.
    (self expect: sums asSet size) to equal: 3.
    (self expect: device session remoteChecksum) to equal: (DisplaySimulator checksumOf: device painter form)
  ]
]
