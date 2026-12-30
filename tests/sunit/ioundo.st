"Undo of file operations (epic #573, step 4): IoUndoManager, IoUndoJob for copies, moves, renames,
 trash and new folders; refusals after an external change; trash and restore through jobs; the
 bounded stack; the I/O manager records what its jobs did (MemFs, HOME=/home)"

TestCase subclass: IoUndoTest [
  setUp [
    Processor timeSlice: 0.
    MemFsControl reset.
    Trash style: #freedesktop.
    (Fs exists: '/home') ifFalse: [Fs mkdir: '/home'].
    (Fs lexists: '/u') ifTrue: [self removeTree: '/u'].
    (Fs lexists: Trash home) ifTrue: [self removeTree: Trash home].
    Fs mkdir: '/u'. Fs mkdir: '/u/src'. Fs mkdir: '/u/dst'.
    Fs mkdir: '/u/src/a'. Fs write: '/u/src/a/f' with: 'eff'. Fs write: '/u/src/g.txt' with: 'gee'
  ]
  tearDown [
    MemFsControl reset. Trash style: nil.
    (Fs lexists: '/u') ifTrue: [self removeTree: '/u'].
    (Fs lexists: Trash home) ifTrue: [self removeTree: Trash home]
  ]
  removeTree: p [
    (Fs lkind: p) = 1 ifTrue: [(Fs names: p) do: [:n | self removeTree: (Fs join: p with: n)]. ^Fs rmdir: p].
    Fs unlink: p
  ]
  "the job's undo, run here"
  undo: aJob [ ^(IoUndoJob record: aJob undoRecord) runHere ]
  testUndoCopy [
    | job u |
    job := (IoCopyJob sources: #('/u/src/a' '/u/src/g.txt') into: '/u/dst') runHere.
    (self expect: job undoRecord kind) to equal: #copy.
    u := self undo: job.
    (self expect: u state) to equal: #done.
    (self expect: (Fs names: '/u/dst')) to beEmpty.
    (self expect: (Trash items collect: [:i | i path]) asArray sort) to equal: #('/u/dst/a' '/u/dst/g.txt').
    (self expect: (Fs read: '/u/src/a/f')) to equal: 'eff'
  ]
  testUndoMove [
    | job |
    job := (IoMoveJob from: '/u/src/a' to: '/u/dst') runHere.
    (self expect: (self undo: job) state) to equal: #done.
    (self expect: (Fs read: '/u/src/a/f')) to equal: 'eff'.
    (self expect: (Fs names: '/u/dst')) to beEmpty
  ]
  testUndoMoveAcrossVolumes [
    | job |
    MemFsControl volume: '/u/dst'.
    job := (IoMoveJob from: '/u/src/a' to: '/u/dst') runHere.
    (self expect: (Fs read: '/u/dst/a/f')) to equal: 'eff'.
    (self expect: (self undo: job) state) to equal: #done.
    (self expect: (Fs read: '/u/src/a/f')) to equal: 'eff'.
    (self expect: (Fs names: '/u/dst')) to beEmpty
  ]
  testUndoRename [
    | job |
    job := (IoRenameJob path: '/u/src/g.txt' to: 'h.txt') runHere.
    (self expect: job undoRecord kind) to equal: #rename.
    (self expect: job undoRecord label) to equal: 'Undo Rename g.txt'.
    self undo: job.
    (self expect: (Fs names: '/u/src') asArray sort) to equal: #('a' 'g.txt')
  ]
  testUndoTrash [
    | job |
    job := (IoTrashJob sources: #('/u/src/a' '/u/src/g.txt')) runHere.
    (self expect: job state) to equal: #done.
    (self expect: (Fs names: '/u/src')) to beEmpty.
    (self expect: (job result collect: [:i | i path]) asArray) to equal: #('/u/src/a' '/u/src/g.txt').
    (self expect: (self undo: job) state) to equal: #done.
    (self expect: (Fs read: '/u/src/a/f')) to equal: 'eff'.
    (self expect: (Fs read: '/u/src/g.txt')) to equal: 'gee'.
    (self expect: Trash items) to beEmpty
  ]
  "the same trash files and info as Trash put: (86-trash program), also across volumes"
  testTrashJobLikeTrashPut [
    | job info |
    Fs write: '/u/src/mon fichier é.txt' with: 'accent'.
    MemFsControl volume: '/u/src'.
    job := (IoTrashJob sources: #('/u/src/mon fichier é.txt')) runHere.
    (self expect: job state) to equal: #done.
    info := Fs read: (Trash infoPathOf: 'mon fichier é.txt').
    (self expect: (info includesSubstring: 'Path=/u/src/mon%20fichier%20%C3%A9.txt')) to beTrue.
    (self expect: (Fs read: (Fs join: Trash filesDir with: 'mon fichier é.txt'))) to equal: 'accent'.
    Trash restore: 'mon fichier é.txt'.
    (self expect: (Fs read: '/u/src/mon fichier é.txt')) to equal: 'accent'
  ]
  testTrashRefusesTheTrashItself [
    | job |
    Trash ensureDirs.
    job := (IoTrashJob sources: {Trash home}) runHere.
    (self expect: job state) to equal: #failed.
    (self expect: job errorCode) to equal: 22
  ]
  testUndoMkdir [
    | job |
    job := (IoMkdirJob path: '/u/dst/n') runHere.
    (self expect: (self undo: job) state) to equal: #done.
    (self expect: (Fs lexists: '/u/dst/n')) to beFalse
  ]
  testUndoMkdirRefusedWhenNotEmpty [
    | job u |
    job := (IoMkdirJob path: '/u/dst/n') runHere.
    Fs write: '/u/dst/n/x' with: 'x'.
    u := self undo: job.
    (self expect: u state) to equal: #failed.
    (self expect: u errors first messageText) to equal: 'cannot undo: /u/dst/n is not empty'.
    (self expect: (Fs read: '/u/dst/n/x')) to equal: 'x'
  ]
  testUndoRefusedAfterAChange [
    | job u |
    job := (IoCopyJob sources: #('/u/src/a' '/u/src/g.txt') into: '/u/dst') runHere.
    Fs write: '/u/dst/g.txt' with: 'changed'.
    u := self undo: job.
    (self expect: u state) to equal: #failed.
    (self expect: u errors first messageText) to equal: 'cannot undo: /u/dst/g.txt changed since'.
    "nothing was undone"
    (self expect: (Fs read: '/u/dst/a/f')) to equal: 'eff'.
    (self expect: Trash items) to beEmpty
  ]
  testUndoRefusedWhenGoneOrTaken [
    | job u |
    job := (IoMoveJob from: '/u/src/g.txt' to: '/u/dst') runHere.
    Fs write: '/u/src/g.txt' with: 'new one'.
    u := self undo: job.
    (self expect: u errors first messageText) to equal: 'cannot undo: /u/src/g.txt is taken'.
    Fs unlink: '/u/dst/g.txt'.
    u := self undo: job.
    (self expect: u errors first messageText) to equal: 'cannot undo: /u/dst/g.txt is gone'
  ]
  testDeleteIsNotUndoable [ (self expect: (IoDeleteJob sources: #('/u/src/a')) runHere undoRecord) to beNil ]
  testCancelledCopyUndoesWhatItDid [
    | job |
    job := IoCopyJob sources: #('/u/src/a' '/u/src/g.txt') into: '/u/dst'.
    job when: [:ev :j | (ev == #item and: [j progress currentItem = '/u/src/g.txt']) ifTrue: [j cancel]].
    job runHere.
    (self expect: job state) to equal: #cancelled.
    (self expect: (job undoRecord items collect: [:i | i path])) to equal: #('/u/dst/a').
    self undo: job.
    (self expect: (Fs names: '/u/dst')) to beEmpty
  ]
  testBoundedStack [
    | m |
    m := IoUndoManager new.
    m limit: 3.
    1 to: 5 do: [:i | m record: (IoUndoRecord kind: #copy title: 'c' , i printString items: #())].
    (self expect: (m records collect: [:r | r title])) to equal: #('c3' 'c4' 'c5').
    (self expect: m undoJob record title) to equal: 'c5'.
    (self expect: m records size) to equal: 2.
    m undoJob. m undoJob.
    (self expect: m canUndo) to beFalse.
    (self expect: [m undoJob]) to raise: IoError
  ]
  testTheManagerUndoes [
    | m |
    m := IoManager new.
    m run: (IoMoveJob from: '/u/src/g.txt' to: '/u/dst').
    m run: (IoCopyJob from: '/u/src/a' to: '/u/dst').
    (self expect: (m undoManager records collect: [:r | r kind])) to equal: #(#move #copy).
    (self expect: (m waitFor: m undo) state) to equal: #done.
    (self expect: (Fs names: '/u/dst') asArray) to equal: #('g.txt').
    (self expect: (m waitFor: m undo) state) to equal: #done.
    (self expect: (Fs read: '/u/src/g.txt')) to equal: 'gee'.
    "undo jobs are not recorded"
    (self expect: m undoManager canUndo) to beFalse
  ]
]
