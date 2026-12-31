"File operations as jobs (epic #573, step 4): copy, move, delete, trash, mkdir, rename and scan of
 trees; conflicts (each choice, apply to all, merge, colliding rename proposals), errors (skip, skip
 all, retry after the fault clears, disk full, a source removed under the job, EXDEV), cancel and
 pause at every checkpoint, power cuts in the middle of a move, big trees (MemFs test bed)"

TestCase subclass: IoJobsTestCase [
  setUp [
    Processor timeSlice: 0.
    MemFsControl reset.
    (Fs lexists: '/t') ifTrue: [self removeTree: '/t'].
    Fs mkdir: '/t'. Fs mkdir: '/t/src'. Fs mkdir: '/t/dst'
  ]
  tearDown [ MemFsControl reset. (Fs lexists: '/t') ifTrue: [self removeTree: '/t'] ]
  "removed for good (Rm tree: would put it in the trash)"
  removeTree: p [
    (Fs lkind: p) = 1 ifTrue: [(Fs names: p) do: [:n | self removeTree: (Fs join: p with: n)]. ^Fs rmdir: p].
    Fs unlink: p
  ]
  bytes: n seed: k [
    | s |
    s := String new: n.
    1 to: n do: [:i | s at: i put: (Character value: i * 7 + k \\ 251)].
    ^s
  ]
  "/t/src/a: f1 (100 bytes), f2 (5000), sub/f3 (10), l -> f1: 6 items, 5110 bytes"
  makeTree [
    Fs mkdir: '/t/src/a'. Fs mkdir: '/t/src/a/sub'.
    Fs write: '/t/src/a/f1' with: (self bytes: 100 seed: 1).
    Fs write: '/t/src/a/f2' with: (self bytes: 5000 seed: 2).
    Fs write: '/t/src/a/sub/f3' with: (self bytes: 10 seed: 3).
    Fs symlink: 'f1' at: '/t/src/a/l'
  ]
  "a tree as sorted lines: relative path, then / for a directory, -> target, or the contents' size and hash"
  describe: aPath [
    | r |
    r := OrderedCollection new.
    self describe: aPath as: '' into: r.
    ^r asArray
  ]
  describe: p as: rel into: r [
    | k |
    k := Fs lkind: p.
    k = 1 ifTrue: [
      r add: rel , '/'.
      (Fs names: p) asArray sort do: [:n | self describe: (Fs join: p with: n) as: rel , '/' , n into: r].
      ^self].
    k = 2 ifTrue: [^r add: rel , ' -> ' , (Fs readlink: p)].
    r add: rel , ' ' , (Fs size: p) printString , ' ' , (Fs read: p) hash printString
  ]
  partsIn: aDir [ ^IoManager new partialsIn: aDir ]
]

IoJobsTestCase subclass: IoTreeJobsTest [
  testCopyTree [
    | job |
    self makeTree.
    job := (IoCopyJob from: '/t/src/a' to: '/t/dst') runHere.
    (self expect: job state) to equal: #done.
    (self expect: (self describe: '/t/dst/a')) to equal: (self describe: '/t/src/a').
    (self expect: job progress itemsTotal) to equal: 6.
    (self expect: job progress itemsDone) to equal: 6.
    (self expect: job progress bytesTotal) to equal: 5110.
    (self expect: job progress bytesDone) to equal: 5110.
    (self expect: job title) to equal: 'Copy a'.
    (self expect: (self partsIn: '/t')) to beEmpty
  ]
  testCopyKeepsModes [
    self makeTree.
    Fs chmod: '/t/src/a/f1' to: 8r600.
    Fs chmod: '/t/src/a/sub' to: 8r700.
    (IoCopyJob from: '/t/src/a' to: '/t/dst') runHere.
    (self expect: (Fs mode: '/t/dst/a/f1')) to equal: 8r600.
    (self expect: (Fs mode: '/t/dst/a/sub')) to equal: 8r700
  ]
  testCopyOfSeveralSourcesInto [
    | job |
    self makeTree.
    job := (IoCopyJob sources: #('/t/src/a/f1' '/t/src/a/sub') into: '/t/dst') runHere.
    (self expect: job state) to equal: #done.
    (self expect: (Fs names: '/t/dst') asArray sort) to equal: #('f1' 'sub').
    (self expect: job title) to equal: 'Copy 2 items'
  ]
  testCopyToANewName [
    self makeTree.
    (IoCopyJob from: '/t/src/a/f2' to: '/t/dst/g') runHere.
    (self expect: (Fs read: '/t/dst/g')) to equal: (self bytes: 5000 seed: 2)
  ]
  testCopyIntoItselfIsRefused [
    | job |
    self makeTree.
    job := (IoCopyJob from: '/t/src/a' to: '/t/src/a/sub') runHere.
    (self expect: job state) to equal: #failed.
    (self expect: job errorCode) to equal: 22.
    (self expect: (Fs names: '/t/src/a/sub') asArray) to equal: #('f3')
  ]
  testCopyOntoItselfGetsAFreeName [
    self makeTree.
    Fs write: '/t/src/r.txt' with: 'x'.
    (IoCopyJob from: '/t/src/r.txt' to: '/t/src') runHere.
    (IoCopyJob from: '/t/src/r.txt' to: '/t/src') runHere.
    (self expect: (Fs names: '/t/src') asArray sort) to equal: #('a' 'r 2.txt' 'r 3.txt' 'r.txt')
  ]
  testLinksAreNotFollowed [
    | job |
    Fs mkdir: '/t/out'. Fs write: '/t/out/secret' with: 'x'.
    Fs mkdir: '/t/src/a'. Fs symlink: '/t/out' at: '/t/src/a/escape'.
    job := (IoCopyJob from: '/t/src/a' to: '/t/dst') runHere.
    (self expect: (Fs lkind: '/t/dst/a/escape')) to equal: 2.
    (self expect: job progress itemsTotal) to equal: 2.
    (IoDeleteJob sources: #('/t/dst/a')) runHere.
    (self expect: (Fs exists: '/t/out/secret')) to beTrue.
    (self expect: ((IoScanJob sources: #('/t/src/a')) runHere result) links) to equal: 1
  ]
  testScan [
    | r |
    self makeTree.
    r := (IoScanJob sources: #('/t/src/a')) runHere result.
    (self expect: r bytes) to equal: 5110.
    (self expect: r files) to equal: 3.
    (self expect: r directories) to equal: 2.
    (self expect: r links) to equal: 1.
    (self expect: (r largest collect: [:a | a value])) to equal: #(5000 100 10).
    (self expect: r largest first key) to equal: '/t/src/a/f2'
  ]
  testScanKeepsTheLargestOnly [
    | r |
    Fs mkdir: '/t/src/m'.
    1 to: 15 do: [:i | Fs write: '/t/src/m/f' , i printString with: (String new: i * 3 withAll: $x)].
    r := (IoScanJob sources: #('/t/src/m')) runHere result.
    (self expect: r largest size) to equal: 10.
    (self expect: (r largest collect: [:a | a value])) to equal: ((15 to: 6 by: -1) collect: [:i | i * 3]) asArray
  ]
  testScanOfAnUnreadableDirectory [
    | r |
    self makeTree.
    MemFsControl fault: #readdir under: '/t/src/a/sub' errno: 13.
    r := (IoScanJob sources: #('/t/src/a')) runHere result.
    (self expect: r unreadable) to equal: #('/t/src/a/sub').
    (self expect: r files) to equal: 2
  ]
  testDeleteTree [
    | job |
    self makeTree.
    job := (IoDeleteJob sources: #('/t/src/a')) runHere.
    (self expect: job state) to equal: #done.
    (self expect: (Fs lexists: '/t/src/a')) to beFalse.
    (self expect: job progress itemsDone) to equal: 6.
    (self expect: job undoRecord) to beNil
  ]
  testMkdir [
    | job |
    job := (IoMkdirJob path: '/t/dst/n') runHere.
    (self expect: job state) to equal: #done.
    (self expect: (Fs isDirectory: '/t/dst/n')) to beTrue.
    job := (IoMkdirJob path: '/t/dst/n') runHere.
    (self expect: job errorCode) to equal: 17.
    job := (IoMkdirJob path: '/t/dst/p/q/r') parents: true; yourself.
    job runHere.
    (self expect: (Fs isDirectory: '/t/dst/p/q/r')) to beTrue.
    (self expect: job undoRecord items size) to equal: 3
  ]
  testRename [
    | job |
    self makeTree.
    job := (IoRenameJob path: '/t/src/a/f1' to: 'g1') runHere.
    (self expect: job state) to equal: #done.
    (self expect: (Fs read: '/t/src/a/g1')) to equal: (self bytes: 100 seed: 1).
    (self expect: (Fs lexists: '/t/src/a/f1')) to beFalse.
    (self expect: [IoRenameJob path: '/t/src/a/g1' to: 'x/y'] ) to raise: IoError
  ]
  testRenameOntoAnExistingNameIsAConflict [
    | job |
    self makeTree.
    job := (IoRenameJob path: '/t/src/a/f1' to: 'f2') onConflict: #skip; yourself.
    job runHere.
    (self expect: (Fs size: '/t/src/a/f2')) to equal: 5000.
    (self expect: (Fs lexists: '/t/src/a/f1')) to beTrue
  ]
  testMoveOnTheSameVolume [
    | job before |
    self makeTree.
    before := self describe: '/t/src/a'.
    job := (IoMoveJob from: '/t/src/a' to: '/t/dst') runHere.
    (self expect: job state) to equal: #done.
    (self expect: (self describe: '/t/dst/a')) to equal: before.
    (self expect: (Fs lexists: '/t/src/a')) to beFalse.
    (self expect: job progress itemsDone) to equal: 6.
    (self expect: job progress bytesDone) to equal: 5110
  ]
  testMoveAcrossVolumes [
    | job before |
    self makeTree.
    MemFsControl volume: '/t/dst'.
    before := self describe: '/t/src/a'.
    job := (IoMoveJob from: '/t/src/a' to: '/t/dst') runHere.
    (self expect: job state) to equal: #done.
    (self expect: (self describe: '/t/dst/a')) to equal: before.
    (self expect: (Fs lexists: '/t/src/a')) to beFalse.
    (self expect: (self partsIn: '/t')) to beEmpty
  ]
  testMoveOntoItselfDoesNothing [
    | job |
    self makeTree.
    job := (IoMoveJob from: '/t/src/a/f1' to: '/t/src/a') runHere.
    (self expect: job state) to equal: #done.
    (self expect: (Fs read: '/t/src/a/f1')) to equal: (self bytes: 100 seed: 1)
  ]
  testMoveIntoItselfIsRefused [
    | job |
    self makeTree.
    job := (IoMoveJob from: '/t/src/a' to: '/t/src/a/sub') runHere.
    (self expect: job errorCode) to equal: 22.
    (self expect: (Fs isDirectory: '/t/src/a')) to beTrue
  ]
]

"A conflict case: the policy (or the observer's answer), what is left in the target"
Object subclass: IoConflictCase [
  | choice expected |
  IoConflictCase class >> choice: c expected: e [ ^self new setChoice: c expected: e ]
  setChoice: c expected: e [ choice := c. expected := e ]
  choice [ ^choice ]
  expected [ ^expected ]
  printOn: aStream [ aStream nextPutAll: choice ]
]

IoJobsTestCase subclass: IoConflictsTest [
  "/t/src/f = 'new', /t/dst/f = 'old'"
  conflictCases [
    ^{IoConflictCase choice: #replace expected: #('f new').
      IoConflictCase choice: #skip expected: #('f old').
      IoConflictCase choice: #rename expected: #('f old' 'f 2 new')}
  
  ]
  contentsOf: dir [ ^(Fs names: dir) asArray sort collect: [:n | n , ' ' , (Fs read: (Fs join: dir with: n))] ]
  testFileConflictByPolicy: aCase [
    <data: #conflictCases>
    | job |
    Fs write: '/t/src/f' with: 'new'. Fs write: '/t/dst/f' with: 'old'.
    job := (IoCopyJob from: '/t/src/f' to: '/t/dst') onConflict: aCase choice; yourself.
    job runHere.
    (self expect: job state) to equal: #done.
    (self expect: (self contentsOf: '/t/dst')) to equal: aCase expected
  ]
  testFileConflictByAnswer: aCase [
    <data: #conflictCases>
    | job seen |
    Fs write: '/t/src/f' with: 'new'. Fs write: '/t/dst/f' with: 'old'.
    job := IoCopyJob from: '/t/src/f' to: '/t/dst'.
    seen := OrderedCollection new.
    job observe: (IoBlockObserver answering: [:ev :j | ev == #question ifTrue: [
      seen add: j question.
      j question answer: aCase choice]]).
    job runHere.
    (self expect: job state) to equal: #done.
    (self expect: seen size) to equal: 1.
    (self expect: seen first kind) to equal: #conflict.
    (self expect: seen first subject sourceSize) to equal: 3.
    (self expect: seen first subject targetKind) to equal: #file.
    (self expect: seen first choices) to equal: #(#replace #skip #rename #cancel).
    (self expect: (self contentsOf: '/t/dst')) to equal: aCase expected
  ]
  testApplyToAll [
    | job n |
    Fs mkdir: '/t/src/d'. Fs mkdir: '/t/dst/d'.
    #('x' 'y' 'z') do: [:f | Fs write: '/t/src/d/' , f with: 'new'. Fs write: '/t/dst/d/' , f with: 'old'].
    job := (IoCopyJob from: '/t/src/d' to: '/t/dst') onConflict: #merge; yourself.
    n := 0.
    job observe: (IoBlockObserver answering: [:ev :j | ev == #question ifTrue: [n := n + 1. j question answer: #skip applyToAll: true]]).
    job runHere.
    (self expect: job state) to equal: #done.
    (self expect: n) to equal: 1.
    (self expect: (self contentsOf: '/t/dst/d')) to equal: #('x old' 'y old' 'z old')
  ]
  testMergeOfDirectories [
    | job |
    Fs mkdir: '/t/src/d'. Fs mkdir: '/t/dst/d'.
    Fs write: '/t/src/d/a' with: 'new a'. Fs write: '/t/src/d/b' with: 'new b'.
    Fs write: '/t/dst/d/b' with: 'old b'. Fs write: '/t/dst/d/c' with: 'old c'.
    job := (IoCopyJob from: '/t/src/d' to: '/t/dst') onConflict: #replace; yourself.
    job runHere.
    (self expect: job state) to equal: #done.
    (self expect: (self contentsOf: '/t/dst/d')) to equal: #('a new a' 'b new b' 'c old c').
    "undo would trash what the copy created only"
    (self expect: (job undoRecord items collect: [:i | i path])) to equal: #('/t/dst/d/a')
  ]
  testMoveMergesDirectories [
    | job |
    Fs mkdir: '/t/src/d'. Fs mkdir: '/t/dst/d'.
    Fs write: '/t/src/d/a' with: 'new a'. Fs write: '/t/src/d/b' with: 'new b'.
    Fs write: '/t/dst/d/b' with: 'old b'.
    job := (IoMoveJob from: '/t/src/d' to: '/t/dst') onConflict: #replace; yourself.
    job runHere.
    (self expect: (self contentsOf: '/t/dst/d')) to equal: #('a new a' 'b new b').
    (self expect: (Fs lexists: '/t/src/d')) to beFalse
  ]
  testMergeKeepsTheSourceDirectoryWhenSomethingWasSkipped [
    | job |
    Fs mkdir: '/t/src/d'. Fs mkdir: '/t/dst/d'.
    Fs write: '/t/src/d/a' with: 'new a'. Fs write: '/t/src/d/b' with: 'new b'.
    Fs write: '/t/dst/d/b' with: 'old b'.
    job := IoMoveJob from: '/t/src/d' to: '/t/dst'.
    job observe: (IoBlockObserver answering: [:ev :j | ev == #question ifTrue: [
      j question answer: (j question subject conflictClass == #directories ifTrue: [#merge] ifFalse: [#skip])]]).
    job runHere.
    (self expect: (self contentsOf: '/t/dst/d')) to equal: #('a new a' 'b old b').
    (self expect: (self contentsOf: '/t/src/d')) to equal: #('b new b')
  ]
  testRenameProposalsThatCollide [
    | job q |
    Fs write: '/t/src/r.txt' with: 'new'.
    #('r.txt' 'r 2.txt' 'r 3.txt') do: [:n | Fs write: '/t/dst/' , n with: 'old'].
    job := IoCopyJob from: '/t/src/r.txt' to: '/t/dst'.
    job observe: (IoBlockObserver answering: [:ev :j | ev == #question ifTrue: [q := j question. q answer: #rename]]).
    job runHere.
    (self expect: q subject newName) to equal: 'r 4.txt'.
    (self expect: (Fs read: '/t/dst/r 4.txt')) to equal: 'new'
  ]
  testRenameToAChosenName [
    | job |
    Fs write: '/t/src/f' with: 'new'. Fs write: '/t/dst/f' with: 'old'.
    job := IoCopyJob from: '/t/src/f' to: '/t/dst'.
    job observe: (IoBlockObserver answering: [:ev :j | ev == #question ifTrue: [j question subject newName: 'mine'. j question answer: #rename]]).
    job runHere.
    (self expect: (self contentsOf: '/t/dst')) to equal: #('f old' 'mine new')
  ]
  "a directory against a file: a #replace policy does not cover it"
  testKindConflictIsAskedExplicitly [
    | job |
    Fs write: '/t/src/x' with: 'file'. Fs mkdir: '/t/dst/x'. Fs write: '/t/dst/x/in' with: 'kept'.
    job := (IoCopyJob from: '/t/src/x' to: '/t/dst') onConflict: #replace; yourself.
    job runHere.
    (self expect: job state) to equal: #failed.
    (self expect: job errors first) to beKindOf: IoError.
    (self expect: (Fs read: '/t/dst/x/in')) to equal: 'kept'.
    job := IoCopyJob from: '/t/src/x' to: '/t/dst'.
    job observe: (IoBlockObserver answering: [:ev :j | ev == #question ifTrue: [j question answer: #replace]]).
    job runHere.
    (self expect: job state) to equal: #done.
    (self expect: (Fs read: '/t/dst/x')) to equal: 'file'
  ]
  testConflictCancel [
    | job |
    Fs write: '/t/src/f' with: 'new'. Fs write: '/t/dst/f' with: 'old'.
    job := IoCopyJob from: '/t/src/f' to: '/t/dst'.
    job observe: (IoBlockObserver answering: [:ev :j | ev == #question ifTrue: [j question answer: #cancel]]).
    job runHere.
    (self expect: job state) to equal: #cancelled.
    (self expect: (self contentsOf: '/t/dst')) to equal: #('f old')
  ]
]

IoJobsTestCase subclass: IoJobErrorsTest [
  "every read under sub fails"
  testSkipAnUnreadableSubdirectory [
    | job |
    self makeTree.
    MemFsControl fault: #read under: '/t/src/a/sub' errno: 13.
    job := (IoCopyJob from: '/t/src/a' to: '/t/dst') onError: #skip; yourself.
    job runHere.
    (self expect: job state) to equal: #done.
    (self expect: (job skipped collect: [:r | r code])) to equal: #(13).
    (self expect: (Fs lexists: '/t/dst/a/sub/f3')) to beFalse.
    (self expect: (Fs read: '/t/dst/a/f2')) to equal: (self bytes: 5000 seed: 2).
    (self expect: (self partsIn: '/t')) to beEmpty
  ]
  testSkipAllOfAKind [
    | job n |
    self makeTree.
    Fs write: '/t/src/a/sub/f4' with: 'four'.
    MemFsControl fault: #read under: '/t/src/a/sub' errno: 13.
    job := IoCopyJob from: '/t/src/a' to: '/t/dst'.
    n := 0.
    job observe: (IoBlockObserver answering: [:ev :j | ev == #question ifTrue: [
      n := n + 1.
      (self expect: j question subject code) to equal: 13.
      j question answer: #skipAll]]).
    job runHere.
    (self expect: job state) to equal: #done.
    (self expect: n) to equal: 1.
    (self expect: job skipped size) to equal: 2
  ]
  testRetryAfterTheFaultClears [
    | job n |
    self makeTree.
    MemFsControl fault: #read under: '/t/src/a/sub' errno: 13.
    job := IoCopyJob from: '/t/src/a' to: '/t/dst'.
    n := 0.
    job observe: (IoBlockObserver answering: [:ev :j | ev == #question ifTrue: [
      n := n + 1.
      n = 2 ifTrue: [MemFsControl clearFaults].
      j question answer: #retry]]).
    job runHere.
    (self expect: job state) to equal: #done.
    (self expect: n) to equal: 2.
    (self expect: (self describe: '/t/dst/a')) to equal: (self describe: '/t/src/a')
  ]
  testNobodyToAskFailsWithTheFileError [
    | job |
    self makeTree.
    MemFsControl fault: #read under: '/t/src/a/sub' errno: 13.
    job := (IoCopyJob from: '/t/src/a' to: '/t/dst') runHere.
    (self expect: job state) to equal: #failed.
    (self expect: job errorCode) to equal: 13.
    (self expect: (self partsIn: '/t')) to beEmpty
  ]
  testRetryPolicyIsBounded [
    | job |
    self makeTree.
    MemFsControl fault: #read under: '/t/src/a/sub' errno: 5.
    job := (IoCopyJob from: '/t/src/a' to: '/t/dst') onError: #retry; yourself.
    job runHere.
    (self expect: job state) to equal: #failed.
    (self expect: job errorCode) to equal: 5
  ]
  "the prescan sees that the target's volume is too small: nothing is copied"
  testNotEnoughSpaceFoundByThePrescan [
    | job free |
    self makeTree.
    free := (Fs disk: '/') value.
    MemFsControl quota: (1000000000 - free) + 3000.
    job := (IoCopyJob from: '/t/src/a' to: '/t/dst') runHere.
    (self expect: job state) to equal: #failed.
    (self expect: job errorCode) to equal: 28.
    (self expect: (Fs names: '/t/dst')) to beEmpty
  ]
  "going on anyway: a file that does not fit is skipped, no part is left"
  testDiskFullHalfWay [
    | job free |
    self makeTree.
    free := (Fs disk: '/') value.
    MemFsControl quota: (1000000000 - free) + 3000.
    job := (IoCopyJob from: '/t/src/a' to: '/t/dst') onError: #skip; yourself.
    job runHere.
    (self expect: job state) to equal: #done.
    "f2 (5000 bytes) does not fit and is removed; f3 (10) fits in what is left"
    (self expect: (job skipped collect: [:r | r code])) to equal: #(28).
    (self expect: (Fs read: '/t/dst/a/f1')) to equal: (self bytes: 100 seed: 1).
    (self expect: (Fs lexists: '/t/dst/a/f2')) to beFalse.
    (self expect: (Fs read: '/t/dst/a/sub/f3')) to equal: (self bytes: 10 seed: 3).
    (self expect: (self partsIn: '/t')) to beEmpty
  ]
  testSourceRemovedDuringTheJob [
    | job |
    self makeTree.
    job := (IoCopyJob from: '/t/src/a' to: '/t/dst') onError: #skip; yourself.
    "after the prescan, before the work reaches f2"
    job when: [:ev :j | (ev == #item and: [j progress currentItem = '/t/src/a/f1']) ifTrue: [Fs unlink: '/t/src/a/f2']].
    job runHere.
    (self expect: job state) to equal: #done.
    (self expect: (job skipped collect: [:r | r code])) to equal: #(2).
    (self expect: (Fs lexists: '/t/dst/a/f2')) to beFalse.
    (self expect: (Fs read: '/t/dst/a/sub/f3')) to equal: (self bytes: 10 seed: 3)
  ]
  testMoveAcrossVolumesWithAnUnreadableFile [
    | job |
    self makeTree.
    MemFsControl volume: '/t/dst'.
    MemFsControl fault: #read under: '/t/src/a/f2' errno: 5.
    job := (IoMoveJob from: '/t/src/a' to: '/t/dst') onError: #skip; yourself.
    job runHere.
    (self expect: job state) to equal: #done.
    "f2 stays where it was, so does its directory; everything else moved"
    (self expect: (Fs names: '/t/src/a') asArray) to equal: #('f2').
    (self expect: (Fs read: '/t/dst/a/f1')) to equal: (self bytes: 100 seed: 1).
    (self expect: (Fs lexists: '/t/dst/a/f2')) to beFalse.
    (self expect: (Fs read: '/t/dst/a/sub/f3')) to equal: (self bytes: 10 seed: 3)
  ]
]

"Cancel and pause at every checkpoint of a small tree; power cuts in the middle of a move"
IoJobsTestCase subclass: IoJobCheckpointsTest [
  "checkpoints of the copy of makeTree: 2 in the prescan (a, sub), then a 1, f1 3, f2 3, l 1, sub 1, f3 3"
  copyCheckpoints [ ^(1 to: 14) asArray ]
  testCopyCheckpointCount [
    | job |
    self makeTree.
    job := (IoCopyJob from: '/t/src/a' to: '/t/dst') runHere.
    (self expect: job checkpointCount) to equal: 14
  ]
  testCancelCopyAt: k [
    <data: #copyCheckpoints>
    | job before |
    self makeTree.
    before := self describe: '/t/src/a'.
    job := IoCopyJob from: '/t/src/a' to: '/t/dst'.
    job checkpointHook: [:j :n | n = k ifTrue: [j cancel]].
    job runHere.
    (self expect: job state) to equal: #cancelled.
    (self expect: (self describe: '/t/src/a')) to equal: before.
    (self expect: (self partsIn: '/t')) to beEmpty.
    "what was copied is complete"
    ((Fs lexists: '/t/dst/a/f2') and: [(Fs lkind: '/t/dst/a/f2') = 0]) ifTrue: [
      (self expect: (Fs read: '/t/dst/a/f2')) to equal: (self bytes: 5000 seed: 2)]
  ]
  "each file of makeTree in exactly one place, complete"
  checkMovedOnce [
    #('f1' 'f2' 'sub/f3') with: #(#(100 1) #(5000 2) #(10 3)) do: [:f :spec | | s d |
      s := Fs lexists: '/t/src/a/' , f.
      d := Fs lexists: '/t/dst/a/' , f.
      (self expect: (s xor: d)) to beTrue.
      (self expect: (Fs read: (s ifTrue: ['/t/src/a/'] ifFalse: ['/t/dst/a/']) , f)) to equal: (self bytes: spec first seed: spec last)].
    (self expect: (self partsIn: '/t')) to beEmpty
  ]
  testCancelMoveAcrossVolumesAt: k [
    <data: #copyCheckpoints>
    | job |
    self makeTree.
    MemFsControl volume: '/t/dst'.
    job := IoMoveJob from: '/t/src/a' to: '/t/dst'.
    job checkpointHook: [:j :n | n = k ifTrue: [j cancel]].
    job runHere.
    (self expect: job state) to equal: #cancelled.
    self checkMovedOnce
  ]
  pauses [ ^#(1 3 9 14) ]
  testPauseCopyAt: k [
    <data: #pauses>
    | job paused done before |
    self makeTree.
    job := IoCopyJob from: '/t/src/a' to: '/t/dst'.
    paused := Semaphore new. done := Semaphore new.
    job checkpointHook: [:j :n | n = k ifTrue: [j pause]].
    job when: [:ev :j | ev == #paused ifTrue: [paused signal]].
    [job runHere. done signal] fork.
    paused wait.
    before := job progress itemsDone.
    (Delay forMilliseconds: 50) wait.
    (self expect: job progress itemsDone) to equal: before.
    (self expect: job state) to equal: #paused.
    job resume.
    done wait.
    (self expect: job state) to equal: #done.
    (self expect: (self describe: '/t/dst/a')) to equal: (self describe: '/t/src/a')
  ]
  syncTree: p [
    (Fs lkind: p) = 1 ifTrue: [(Fs names: p) do: [:n | self syncTree: (Fs join: p with: n)]].
    (Fs lkind: p) = 2 ifFalse: [Fs fsync: p]
  ]
  crashPoints [ ^#(3 5 6 8 10 12 14) ]
  "power cut at checkpoint k of a move across volumes: no file lost (in the source or the target,
   complete), at most one part, which the cleanup finds and removes"
  testCrashDuringMoveAt: k [
    <data: #crashPoints>
    | job done parts dst |
    self makeTree.
    "a target never used before: names made durable by an earlier test would come back"
    dst := '/t/c' , k printString.
    Fs mkdir: dst.
    MemFsControl volume: dst.
    self syncTree: '/t'.
    job := IoMoveJob from: '/t/src/a' to: dst.
    done := Semaphore new.
    job checkpointHook: [:j :n | n = k ifTrue: [Fs simulateCrash: 100. done signal. Processor activeProcess primTerminate]].
    [job runHere. done signal] fork.
    done wait.
    #('f1' 'f2' 'sub/f3') with: #(#(100 1) #(5000 2) #(10 3)) do: [:f :spec | | s d |
      s := Fs lexists: '/t/src/a/' , f.
      d := Fs lexists: dst , '/a/' , f.
      (self expect: (s or: [d])) to beTrue.
      s ifTrue: [(self expect: (Fs read: '/t/src/a/' , f)) to equal: (self bytes: spec first seed: spec last)].
      d ifTrue: [(self expect: (Fs read: dst , '/a/' , f)) to equal: (self bytes: spec first seed: spec last)]].
    parts := self partsIn: '/t'.
    (self expect: parts size) to beAtMost: 1.
    (self expect: (IoManager new cleanupPartialsIn: '/t')) to equal: parts.
    (self expect: (self partsIn: '/t')) to beEmpty
  ]
]

"Big trees: 10 000 entries, depth 200; a huge virtual file in a tree copied into a sink"
IoJobsTestCase subclass: IoBigTreesTest [
  "/t/src/big: 40 directories of 245 empty files, and a chain of 200 nested directories ending in a file"
  makeBigTree [
    | d |
    Fs mkdir: '/t/src/big'.
    1 to: 40 do: [:i |
      d := '/t/src/big/d' , i printString.
      Fs mkdir: d.
      1 to: 245 do: [:j | Fs write: d , '/f' , j printString with: '']].
    d := '/t/src/big'.
    1 to: 200 do: [:i | d := d , '/n'. Fs mkdir: d].
    Fs write: d , '/deep' with: 'deep'
  ]
  testTenThousandEntriesAndDepth200 [
    <timeout: 600000>
    | scan copy del |
    self makeBigTree.
    scan := (IoScanJob sources: #('/t/src/big')) runHere result.
    (self expect: scan items) to equal: 1 + 40 + (40 * 245) + 200 + 1.
    copy := (IoCopyJob from: '/t/src/big' to: '/t/dst') runHere.
    (self expect: copy state) to equal: #done.
    (self expect: copy progress itemsDone) to equal: scan items.
    (self expect: (Fs read: '/t/dst/big' , (String new: 0) , ((1 to: 200) inject: '' into: [:a :i | a , '/n']) , '/deep')) to equal: 'deep'.
    (self expect: (Fs names: '/t/dst/big/d40') size) to equal: 245.
    del := (IoDeleteJob sources: #('/t/dst/big')) runHere.
    (self expect: del state) to equal: #done.
    (self expect: (Fs lexists: '/t/dst/big')) to beFalse
  ]
  "256 MiB (the 4 GiB + 1 copy of one file is in iojob.st)"
  testHugeFileInATreeIntoASink [
    <timeout: 120000>
    | job size |
    size := 256 * 1024 * 1024.
    Fs mkdir: '/t/src/h'.
    Fs write: '/t/src/h/small' with: 'small'.
    MemFsControl pattern: '/t/src/h/huge' size: size seed: 5.
    MemFsControl sink: '/t/dst'.
    job := (IoCopyJob from: '/t/src/h' to: '/t/dst') runHere.
    (self expect: job state) to equal: #done.
    (self expect: job progress bytesDone) to equal: size + 5.
    (self expect: (Fs size: '/t/dst/h/huge')) to equal: size.
    (self expect: (MemFsControl digestOf: '/t/dst/h/huge')) to equal: (MemFsControl digestOf: '/t/src/h/huge')
  ]
]

"The I/O manager runs the operations and keeps what they did for undo"
IoJobsTestCase subclass: IoJobsInTheManagerTest [
  testSubmitACopy [
    | m job |
    self makeTree.
    m := IoManager new.
    job := m run: (IoCopyJob from: '/t/src/a' to: '/t/dst').
    (self expect: job state) to equal: #done.
    (self expect: m undoManager canUndo) to beTrue.
    (self expect: m undoManager last kind) to equal: #copy
  ]
  testCleanupOfPartials [
    | m |
    Fs mkdir: '/t/dst/d'.
    Fs write: '/t/dst/.x.iopart' with: 'p'. Fs write: '/t/dst/d/.y.iopart' with: 'p'. Fs write: '/t/dst/.z' with: 'kept'.
    Fs symlink: '/t/dst' at: '/t/src/loop'.
    m := IoManager new.
    (self expect: (m partialsIn: '/t/src')) to beEmpty.
    (self expect: (m cleanupPartialsIn: '/t') asArray sort) to equal: #('/t/dst/.x.iopart' '/t/dst/d/.y.iopart').
    (self expect: (Fs names: '/t/dst') asArray sort) to equal: #('.z' 'd')
  ]
]
