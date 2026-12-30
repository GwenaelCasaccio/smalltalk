"Kernel: jobs of the I/O manager (epic #573, step 2). An IoJob is a long file operation that runs in
 bounded steps with checkpoints between them: pause and cancel take effect only at a checkpoint,
 progress (bytes, items, speed, remaining time) is kept in an IoProgress. IoCopyFile copies one file
 of any size in chunks through a hidden .NAME.iopart sibling renamed over the target at the end.
 Docs: docs/files.md, journal docs/journal/fichiers.md."

"Cancellation of a job, signalled at a checkpoint: it unwinds the job (its ensure: blocks clean up).
 An Exception, not an Error: `on: Error do:` inside a job does not stop a cancellation."
Exception subclass: IoCancelled [
  description [ ^'Cancelled' ]
  isResumable [ ^false ]
]

"An error of the I/O manager itself (no one to answer a question, a job started twice…)"
Error subclass: IoError [
  description [ ^'I/O job error' ]
]

"Progress of a job: bytes and items done and in total, the current item, and over a window of the
 last second of (virtual) time the speed (bytes per second) and the remaining time (ms), both nil
 until at least 100 ms have been measured. Times come from Delay clock (µs), or from a clock block
 given by a test."
Object subclass: IoProgress [
  | bytesDone bytesTotal itemsDone itemsTotal currentItem startTime samples clock |
  IoProgress class >> new [ ^self basicNew init ]
  "window of the speed (µs), shortest span measured before a speed is given, spacing of samples"
  IoProgress class >> window [ ^1000000 ]
  IoProgress class >> minimumSpan [ ^100000 ]
  IoProgress class >> sampleSpacing [ ^10000 ]
  init [ bytesDone := 0. bytesTotal := 0. itemsDone := 0. itemsTotal := 0. samples := OrderedCollection new ]
  "a block answering the time in µs (tests); nil = Delay clock"
  clock: aBlock [ clock := aBlock ]
  now [ ^clock isNil ifTrue: [Delay clock] ifFalse: [clock value] ]
  start [ startTime := self now. samples := OrderedCollection new. samples add: startTime -> bytesDone ]
  startTime [ ^startTime ]
  bytesDone [ ^bytesDone ]
  bytesTotal [ ^bytesTotal ]
  bytesTotal: n [ bytesTotal := n ]
  itemsDone [ ^itemsDone ]
  itemsDone: n [ itemsDone := n ]
  itemsTotal [ ^itemsTotal ]
  itemsTotal: n [ itemsTotal := n ]
  currentItem [ ^currentItem ]
  currentItem: aPath [ currentItem := aPath ]
  addItems: n [ itemsDone := itemsDone + n ]
  "n more bytes done; a sample is kept at most every sampleSpacing µs, over the window"
  addBytes: n [
    | t |
    bytesDone := bytesDone + n.
    t := self now.
    samples isEmpty ifTrue: [samples add: t -> 0].
    t - samples last key >= IoProgress sampleSpacing ifTrue: [samples addLast: t -> bytesDone].
    [samples size > 2 and: [t - (samples at: 2) key >= IoProgress window]] whileTrue: [samples removeFirst]
  ]
  "bytes per second over the window, nil until minimumSpan µs have been measured"
  speed [
    | first span |
    samples isEmpty ifTrue: [^nil].
    first := samples first.
    span := self now - first key.
    span < IoProgress minimumSpan ifTrue: [^nil].
    ^(bytesDone - first value) * 1000000 // span
  ]
  "ms left at the current speed, nil while the speed is unknown or zero"
  remainingMs [
    | s |
    s := self speed.
    (s isNil or: [s = 0]) ifTrue: [^nil].
    ^(bytesTotal - bytesDone max: 0) * 1000 // s
  ]
  "0-100, by bytes when there is a byte total, else by items"
  percent [
    bytesTotal > 0 ifTrue: [^bytesDone * 100 // bytesTotal min: 100].
    itemsTotal > 0 ifTrue: [^itemsDone * 100 // itemsTotal min: 100].
    ^0
  ]
  printOn: aStream [
    aStream nextPutAll: 'an IoProgress('; print: bytesDone; nextPut: $/; print: bytesTotal;
      nextPutAll: ' bytes, '; print: itemsDone; nextPut: $/; print: itemsTotal; nextPutAll: ' items)'
  ]
]

"A long file operation. States: #queued #running #paused #cancelling #cancelled #failed #done.
 Subclasses implement run, calling checkpoint between chunks and items: the only place where a
 pause (waits on the job's own semaphore) or a cancellation (IoCancelled, unwinding through the
 ensure: blocks that clean up) takes effect. runHere runs the job in the calling process; the
 IoManager (step 3) runs jobs in their own processes. Listeners (when:) receive [:event :job]:
 #started #item #progress #paused #resumed #finished; a listener's error never reaches the job."
Object subclass: IoJob [
  | id title state progress result errors listeners pauseRequested cancelRequested wakeup checkpoints checkpointHook cap |
  IoJob class >> new [ ^self basicNew initJob ]
  "suffix of the hidden partial files of copies: .NAME.iopart (cleanup recognizes it)"
  IoJob class >> partSuffix [ ^'.iopart' ]
  "the hidden partial file of a copy to aPath"
  IoJob class >> partFor: aPath [ ^Fs join: (Fs dirname: aPath) with: '.' , (Fs basename: aPath) , self partSuffix ]
  IoJob class >> isPartName: aName [
    | n |
    n := self partSuffix size.
    ^aName size > (n + 1) and: [aName first = $. and: [(aName copyFrom: aName size - n + 1 to: aName size) = self partSuffix]]
  ]
  initJob [
    state := #queued. progress := IoProgress new. errors := OrderedCollection new. listeners := OrderedCollection new.
    pauseRequested := false. cancelRequested := false. wakeup := Semaphore new. checkpoints := 0
  ]
  id [ ^id ]
  id: n [ id := n ]
  title [ ^title ifNil: [self defaultTitle] ]
  title: aString [ title := aString ]
  defaultTitle [ ^self class name asString ]
  state [ ^state ]
  progress [ ^progress ]
  result [ ^result ]
  result: anObject [ result := anObject ]
  errors [ ^errors ]
  isFinished [ ^state == #done or: [state == #failed or: [state == #cancelled]] ]
  isPaused [ ^state == #paused ]
  isCancelRequested [ ^cancelRequested ]
  isPauseRequested [ ^pauseRequested ]
  checkpointCount [ ^checkpoints ]
  "test hook: [:job :k] evaluated at the k-th checkpoint, before the pause and cancel checks"
  checkpointHook: aBlock [ checkpointHook := aBlock ]
  when: aBlock [ listeners add: aBlock ]
  removeListener: aBlock [ listeners remove: aBlock ifAbsent: [nil] ]
  notify: anEvent [
    listeners do: [:b | [b value: anEvent value: self] on: Error do: [:e | e return: nil]]
  ]

  "--- control (from any process)"
  "the job stops at its next checkpoint until resume"
  pause [ self isFinished ifFalse: [pauseRequested := true] ]
  resume [
    pauseRequested := false.
    state == #paused ifTrue: [wakeup signal]
  ]
  "the job stops at its next checkpoint, cleaning up (a paused job wakes up to do it)"
  cancel [
    self isFinished ifTrue: [^self].
    cancelRequested := true.
    state == #paused ifTrue: [wakeup signal]
  ]
  "state of a job that was cancelled before it started (IoManager)"
  markCancelled [ state := #cancelled. self notify: #finished ]

  "--- running"
  runHere [
    state == #queued ifFalse: [^IoError new signal: 'this job has already run'].
    cancelRequested ifTrue: [^self markCancelled].
    self primRun.
    ^self
  ]
  primRun [
    state := #running.
    cap := Fs capability.
    progress start.
    self notify: #started.
    [[self run. state := #done]
      on: IoCancelled do: [:e | state := #cancelled. e return: nil]]
      on: Error do: [:e | errors add: e. state := #failed. e return: nil].
    self notify: #finished
  ]
  run [ ^self subclassResponsibility ]
  "Sys calls of the job's loops, on absolute normalized paths, under the capability of the job's
   process read once when it starts (nil in a light vat: the process's FileAccess decides). Same
   result as Fs sys:a:b:, without its per-call path resolution and environment lookups (about
   25 000 VM instructions a call: journal fichiers.md, step 2)."
  sys: op a: a b: b [ ^cap isNil ifTrue: [Fs ambientSys: op a: a b: b] ifFalse: [Fs primSys: op a: a b: b cap: cap] ]
  call: op a: a b: b [
    | r |
    r := self sys: op a: a b: b.
    r < 0 ifTrue: [^FileError code: 0 - r path: a].
    ^r
  ]
  data: op a: a b: b [ self call: op a: a b: b. ^Fs primFetch ]
  "the only place where pause and cancel take effect"
  checkpoint [
    | paused |
    checkpoints := checkpoints + 1.
    checkpointHook isNil ifFalse: [checkpointHook value: self value: checkpoints].
    self notify: #progress.
    paused := false.
    [pauseRequested and: [cancelRequested not]] whileTrue: [
      paused ifFalse: [paused := true. state := #paused. self notify: #paused].
      wakeup wait].
    paused ifTrue: [state := #running. self notify: #resumed].
    cancelRequested ifTrue: [state := #cancelling. IoCancelled new signal]
  ]
  "the first error's FileError code, or nil"
  errorCode [
    errors isEmpty ifTrue: [^nil].
    ^(errors first respondsTo: #code) ifTrue: [errors first code] ifFalse: [nil]
  ]
  printOn: aStream [ aStream nextPutAll: 'an '; nextPutAll: self class name; nextPut: $(; nextPutAll: self title; space; print: state; nextPut: $) ]
]

"Copy of one file (or symbolic link, copied as a link) of any size: chunks read with READ_AT are
 appended to the hidden .NAME.iopart sibling of the target, with a checkpoint before the first and
 after each one; at the end the part gets the source's mode, is synced and renamed over the target
 (an existing file is replaced atomically), then the directory is synced. A cancellation or an error
 removes the part; the previous target, if any, stays intact. The modification time is not kept (as
 cp without -p; journal fichiers.md, step 0). A directory is an error (EISDIR)."
IoJob subclass: IoCopyFile [
  | source target chunkSize |
  "64 KiB: a chunk larger than the young-object limit of the GC (an eighth of the eden, 128 KiB in
   a 16 MiB heap) is allocated in the old space, and its collection then costs more than the copy
   itself (journal fichiers.md, step 2)"
  IoCopyFile class >> defaultChunkSize [ ^65536 ]
  IoCopyFile class >> from: aSource to: aTarget [ ^self new setSource: (Fs absolute: aSource) target: (Fs absolute: aTarget) ]
  setSource: s target: t [ source := s. target := t. chunkSize := IoCopyFile defaultChunkSize ]
  source [ ^source ]
  target [ ^target ]
  chunkSize [ ^chunkSize ]
  "bytes per chunk (1 to 16 MiB, the bound of READ_AT)"
  chunkSize: n [
    (n isInteger and: [n >= 1 and: [n <= 16777216]]) ifFalse: [^IoError new signal: 'chunk size out of range'].
    chunkSize := n
  ]
  defaultTitle [ ^'Copy ' , (Fs basename: source) ]
  run [
    | st |
    st := Fs statAll: source.
    progress itemsTotal: 1; currentItem: source.
    self notify: #item.
    (st at: 2) = 2 ifTrue: [^self copyLink: (st at: 9)].
    (st at: 2) = 1 ifTrue: [^FileError code: 21 path: source].
    self copyBytes: (st at: 5) mode: (st at: 7)
  ]
  copyLink: linkTarget [
    self checkpoint.
    (Fs sys: 16 a: target b: nil) >= 0 ifTrue: [^FileError code: 17 path: target].
    Fs symlink: linkTarget at: target.
    progress addItems: 1.
    result := target
  ]
  copyBytes: size mode: mode [
    | part pos chunk done |
    part := IoJob partFor: target.
    progress bytesTotal: size.
    done := false.
    [Fs write: part with: ''.
     pos := 0.
     self checkpoint.
     [pos < size] whileTrue: [
       chunk := self data: 44 a: source b: pos printString , ' ' , (chunkSize min: size - pos) printString.
       "the source shrank under the copy"
       chunk isEmpty ifTrue: [^FileError code: 5 path: source].
       self call: 13 a: part b: chunk.
       pos := pos + chunk size.
       progress addBytes: chunk size.
       chunk := nil.
       self checkpoint].
     Fs chmod: part to: (mode bitAnd: 8r7777).
     Fs fsync: part.
     Fs rename: part to: target.
     done := true.
     Fs fsync: (Fs dirname: target)]
      ensure: [done ifFalse: [self removePart: part]].
    progress addItems: 1.
    result := target
  ]
  removePart: part [ [(Fs sys: 16 a: part b: nil) >= 0 ifTrue: [Fs unlink: part]] on: FileError do: [:e | e return: nil] ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Delay Error Exception FileError Fs Object OrderedCollection Semaphore"
