"I/O jobs (epic #573, step 2): IoProgress, IoJob checkpoints, IoCopyFile of any size in chunks with
 pause, resume and cancel at every checkpoint, faults and crashes (MemFs test bed, MemFsControl)"

"A progress case: samples (µs -> bytes) fed with a fake clock, the expected speed and remaining ms"
Object subclass: IoProgressCase [
  | name total samples speed remaining |
  IoProgressCase class >> name: n total: t samples: s speed: v remaining: r [ ^self new setName: n total: t samples: s speed: v remaining: r ]
  setName: n total: t samples: s speed: v remaining: r [ name := n. total := t. samples := s. speed := v. remaining := r ]
  total [ ^total ]
  samples [ ^samples ]
  speed [ ^speed ]
  remaining [ ^remaining ]
  printOn: aStream [ aStream nextPutAll: name ]
]

TestCase subclass: IoProgressTest [
  progressCases [
    ^{IoProgressCase name: 'too short' total: 1000 samples: #(#(0 0) #(50000 100)) speed: nil remaining: nil.
      IoProgressCase name: 'steady' total: 10000000 samples: #(#(0 0) #(100000 1000000) #(200000 2000000)) speed: 10000000 remaining: 800.
      IoProgressCase name: 'window slides' total: 100000000 samples: #(#(0 0) #(1000000 50000000) #(2000000 60000000)) speed: 10000000 remaining: 4000.
      IoProgressCase name: 'stalled' total: 100 samples: #(#(0 0) #(200000 0)) speed: 0 remaining: nil.
      IoProgressCase name: 'done' total: 500 samples: #(#(0 0) #(500000 500)) speed: 1000 remaining: 0}
  ]
  testSpeedAndRemaining: aCase [
    <data: #progressCases>
    | t p last |
    t := 0.
    p := IoProgress new.
    p clock: [t].
    p bytesTotal: aCase total.
    p start.
    last := 0.
    (aCase samples copyFrom: 2 to: aCase samples size) do: [:s | t := s first. p addBytes: s last - last. last := s last].
    (self expect: p speed) to equal: aCase speed.
    (self expect: p remainingMs) to equal: aCase remaining
  ]
  testPercent [
    | p |
    p := IoProgress new.
    (self expect: p percent) to equal: 0.
    p itemsTotal: 4; addItems: 1.
    (self expect: p percent) to equal: 25.
    p bytesTotal: 200; addBytes: 150.
    (self expect: p percent) to equal: 75
  ]
]

TestCase subclass: IoCopyFileTest [
  setUp [
    Processor timeSlice: 0.
    MemFsControl reset.
    (Fs exists: '/cp') ifTrue: [self removeTree: '/cp'].
    Fs mkdir: '/cp'. Fs mkdir: '/cp/src'. Fs mkdir: '/cp/dst'
  ]
  tearDown [ MemFsControl reset. (Fs exists: '/cp') ifTrue: [self removeTree: '/cp'] ]
  bytes: n [
    | s |
    s := String new: n.
    1 to: n do: [:i | s at: i put: (Character value: i * 7 \\ 251)].
    ^s
  ]
  copy: n chunk: c [
    | job |
    Fs write: '/cp/src/f' with: (self bytes: n).
    job := (IoCopyFile from: '/cp/src/f' to: '/cp/dst/f') chunkSize: c; yourself.
    job runHere.
    ^job
  ]
  "removed for good (Rm tree: would put it in the trash)"
  removeTree: p [
    (Fs lkind: p) = 1 ifTrue: [(Fs names: p) do: [:n | self removeTree: (Fs join: p with: n)]. ^Fs rmdir: p].
    Fs unlink: p
  ]
  partsIn: dir [ ^(Fs names: dir) select: [:n | IoJob isPartName: n] ]
  sizes [ ^#(0 1 4096 4097 12289) ]
  testCopyOfSize: n [
    <data: #sizes>
    | job |
    job := self copy: n chunk: 4096.
    (self expect: job state) to equal: #done.
    (self expect: (Fs read: '/cp/dst/f')) to equal: (self bytes: n).
    (self expect: job progress bytesDone) to equal: n.
    (self expect: job progress itemsDone) to equal: 1.
    (self expect: job checkpointCount) to equal: (n + 4095) // 4096 + 1.
    (self expect: (self partsIn: '/cp/dst')) to beEmpty
  ]
  testModeIsKeptAndTargetReplaced [
    | job |
    Fs write: '/cp/src/f' with: 'new'.
    Fs chmod: '/cp/src/f' to: 8r600.
    Fs write: '/cp/dst/f' with: 'old contents'.
    job := (IoCopyFile from: '/cp/src/f' to: '/cp/dst/f') runHere.
    (self expect: job state) to equal: #done.
    (self expect: (Fs read: '/cp/dst/f')) to equal: 'new'.
    (self expect: (Fs mode: '/cp/dst/f')) to equal: 8r600
  ]
  testLinksAreCopiedAsLinks [
    | job |
    Fs symlink: 'elsewhere/x' at: '/cp/src/l'.
    job := (IoCopyFile from: '/cp/src/l' to: '/cp/dst/l') runHere.
    (self expect: job state) to equal: #done.
    (self expect: (Fs lkind: '/cp/dst/l')) to equal: 2.
    (self expect: (Fs readlink: '/cp/dst/l')) to equal: 'elsewhere/x'
  ]
  testDirectoryIsAnError [
    | job |
    job := (IoCopyFile from: '/cp/src' to: '/cp/dst/x') runHere.
    (self expect: job state) to equal: #failed.
    (self expect: job errorCode) to equal: 21
  ]
  testProgressIsMonotonic [
    | job seen |
    Fs write: '/cp/src/f' with: (self bytes: 20000).
    job := (IoCopyFile from: '/cp/src/f' to: '/cp/dst/f') chunkSize: 1000; yourself.
    seen := OrderedCollection new.
    job when: [:ev :j | ev == #progress ifTrue: [seen add: j progress bytesDone]].
    job runHere.
    (self expect: seen first) to equal: 0.
    (self expect: seen last) to equal: 20000.
    (self expect: ((2 to: seen size) allSatisfy: [:i | (seen at: i) >= (seen at: i - 1)])) to beTrue.
    (self expect: job progress bytesTotal) to equal: 20000
  ]
  testListenerErrorsDoNotReachTheJob [
    | job |
    Fs write: '/cp/src/f' with: 'abc'.
    job := IoCopyFile from: '/cp/src/f' to: '/cp/dst/f'.
    job when: [:ev :j | 1 / 0].
    job runHere.
    (self expect: job state) to equal: #done
  ]
  "a file of 3 chunks + 1 byte: checkpoints 1 (before the first chunk) to 5"
  checkpoints [ ^#(1 2 3 4 5) ]
  testCancelAtCheckpoint: k [
    <data: #checkpoints>
    | job |
    Fs write: '/cp/src/f' with: (self bytes: 3073).
    Fs write: '/cp/dst/f' with: 'previous'.
    job := (IoCopyFile from: '/cp/src/f' to: '/cp/dst/f') chunkSize: 1024; yourself.
    job checkpointHook: [:j :n | n = k ifTrue: [j cancel]].
    job runHere.
    (self expect: job state) to equal: #cancelled.
    (self expect: (Fs read: '/cp/src/f')) to equal: (self bytes: 3073).
    (self expect: (Fs read: '/cp/dst/f')) to equal: 'previous'.
    (self expect: (self partsIn: '/cp/dst')) to beEmpty
  ]
  testCancelAtCheckpointWithoutPreviousTarget: k [
    <data: #checkpoints>
    | job |
    Fs write: '/cp/src/f' with: (self bytes: 3073).
    job := (IoCopyFile from: '/cp/src/f' to: '/cp/dst/f') chunkSize: 1024; yourself.
    job checkpointHook: [:j :n | n = k ifTrue: [j cancel]].
    job runHere.
    (self expect: job state) to equal: #cancelled.
    (self expect: (Fs exists: '/cp/dst/f')) to beFalse.
    (self expect: (Fs names: '/cp/dst')) to beEmpty
  ]
  testPauseAtCheckpoint: k [
    <data: #checkpoints>
    | job paused done before |
    Fs write: '/cp/src/f' with: (self bytes: 3073).
    job := (IoCopyFile from: '/cp/src/f' to: '/cp/dst/f') chunkSize: 1024; yourself.
    paused := Semaphore new. done := Semaphore new.
    job checkpointHook: [:j :n | n = k ifTrue: [j pause]].
    job when: [:ev :j | ev == #paused ifTrue: [paused signal]].
    [job runHere. done signal] fork.
    paused wait.
    (self expect: job state) to equal: #paused.
    before := job progress bytesDone.
    (Delay forMilliseconds: 50) wait.
    (self expect: job progress bytesDone) to equal: before.
    (self expect: job state) to equal: #paused.
    job resume.
    done wait.
    (self expect: job state) to equal: #done.
    (self expect: (Fs read: '/cp/dst/f')) to equal: (self bytes: 3073)
  ]
  testCancelWhilePaused [
    | job paused done |
    Fs write: '/cp/src/f' with: (self bytes: 3073).
    job := (IoCopyFile from: '/cp/src/f' to: '/cp/dst/f') chunkSize: 1024; yourself.
    paused := Semaphore new. done := Semaphore new.
    job checkpointHook: [:j :n | n = 2 ifTrue: [j pause]].
    job when: [:ev :j | ev == #paused ifTrue: [paused signal]].
    [job runHere. done signal] fork.
    paused wait.
    job cancel.
    done wait.
    (self expect: job state) to equal: #cancelled.
    (self expect: (Fs names: '/cp/dst')) to beEmpty
  ]
  testFaultOnTheThirdRead [
    | job |
    Fs write: '/cp/src/f' with: (self bytes: 5000).
    MemFsControl fault: #read under: '/cp/src/f' errno: 5 after: nil skip: 2 times: 1.
    job := (IoCopyFile from: '/cp/src/f' to: '/cp/dst/f') chunkSize: 1024; yourself.
    job runHere.
    (self expect: job state) to equal: #failed.
    (self expect: job errorCode) to equal: 5.
    (self expect: job progress bytesDone) to equal: 2048.
    (self expect: (Fs names: '/cp/dst')) to beEmpty
  ]
  testDiskFullMidFile [
    | job free |
    Fs write: '/cp/src/f' with: (self bytes: 5000).
    free := (Fs disk: '/') value.
    MemFsControl quota: (1000000000 - free) + 2500.
    job := (IoCopyFile from: '/cp/src/f' to: '/cp/dst/f') chunkSize: 1024; yourself.
    job runHere.
    (self expect: job state) to equal: #failed.
    (self expect: job errorCode) to equal: 28.
    (self expect: (Fs names: '/cp/dst')) to beEmpty.
    (self expect: (Fs disk: '/') value) to equal: 2500
  ]
  testTargetDirectoryNotWritable [
    | job |
    Fs write: '/cp/src/f' with: 'abc'.
    MemFsControl readOnly: '/cp/dst'.
    job := (IoCopyFile from: '/cp/src/f' to: '/cp/dst/f') runHere.
    (self expect: job state) to equal: #failed.
    (self expect: job errorCode) to equal: 13.
    MemFsControl reset.
    (self expect: (Fs names: '/cp/dst')) to beEmpty
  ]
  "power cut at checkpoint k: only the previous (synced) target survives, plus at most a part"
  testCrashAtCheckpoint: k [
    <data: #checkpoints>
    | job done |
    Fs write: '/cp/src/f' with: (self bytes: 3073).
    Fs write: '/cp/dst/f' with: 'previous'.
    Fs fsync: '/cp/dst/f'. Fs fsync: '/cp/dst'. Fs fsync: '/cp/src/f'. Fs fsync: '/cp/src'.
    job := (IoCopyFile from: '/cp/src/f' to: '/cp/dst/f') chunkSize: 1024; yourself.
    done := Semaphore new.
    job checkpointHook: [:j :n | n = k ifTrue: [Fs simulateCrash: 100. done signal. Processor activeProcess primTerminate]].
    [job runHere. done signal] fork.
    done wait.
    (self expect: (Fs read: '/cp/dst/f')) to equal: 'previous'.
    (self expect: (Fs read: '/cp/src/f')) to equal: (self bytes: 3073).
    (self expect: ((Fs names: '/cp/dst') reject: [:n | n = 'f'])) to equal: ((self partsIn: '/cp/dst') reject: [:n | n = 'f']).
    (self expect: (self partsIn: '/cp/dst') size) to beAtMost: 1
  ]
  "4 GiB + 1 (past 2^32) from a virtual pattern into a sink, in 64 KiB chunks: digest equal, heap
   flat. 20 GB would take about 100 s of real time in the harness (journal fichiers.md, step 2). The
   GC variants (small incremental steps, a 64 KB young generation) push it past 120 s of virtual time."
  testHugeCopyIntoASink [
    <timeout: 600000>
    | job size before after |
    size := 4 * 1024 * 1024 * 1024 + 1.
    MemFsControl pattern: '/cp/src/huge' size: size seed: 11.
    MemFsControl sink: '/cp/dst'.
    Smalltalk gcAtOnce.
    "live bytes after a full collection, not the heap size: the heap grows toward four times the live
     bytes up to its maximum (128 MB in the harnesses), whatever is retained"
    before := Smalltalk memoryReport at: #liveBytes.
    job := IoCopyFile from: '/cp/src/huge' to: '/cp/dst/huge'.
    job runHere.
    Smalltalk gcAtOnce.
    after := Smalltalk memoryReport at: #liveBytes.
    (self expect: job state) to equal: #done.
    (self expect: (Fs size: '/cp/dst/huge')) to equal: size.
    (self expect: (MemFsControl digestOf: '/cp/dst/huge')) to equal: (MemFsControl digestOf: '/cp/src/huge').
    (self expect: after - before) to beAtMost: 8 * 1024 * 1024
  ]
]
