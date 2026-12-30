"Test bed of MemFs for long file operations (epic #573, step 1): MemFsControl drives quotas,
 injected faults, read-only places, volumes, virtual patterns and sinks (src/fs/testbed.rs)"
TestCase subclass: MemFsFaultsTest [
  setUp [
    MemFsControl reset.
    (Fs exists: '/tb') ifTrue: [self removeTree: '/tb'].
    Fs mkdir: '/tb'. Fs mkdir: '/tb/a'. Fs mkdir: '/tb/b'
  ]
  tearDown [ MemFsControl reset. (Fs exists: '/tb') ifTrue: [self removeTree: '/tb'] ]
  "removed for good (Rm tree: would put it in the trash)"
  removeTree: p [
    (Fs lkind: p) = 1 ifTrue: [(Fs names: p) do: [:n | self removeTree: (Fs join: p with: n)]. ^Fs rmdir: p].
    Fs unlink: p
  ]
  errnoOf: aBlock [ ^[aBlock value. 0] on: FileError do: [:e | e return: e code] ]
  testAvailable [ (self expect: MemFsControl isAvailable) to beTrue ]
  testQuotaWritesWhatFitsThenDiskFull [
    | free |
    free := (Fs disk: '/') value.
    MemFsControl quota: (1000000000 - free) + 10.
    (self expect: (Fs disk: '/') value) to equal: 10.
    Fs write: '/tb/a/x' with: '123456'.
    (self expect: (self errnoOf: [Fs append: '/tb/a/x' with: '789abc'])) to equal: 28.
    (self expect: (Fs read: '/tb/a/x')) to equal: '123456789a'.
    (self expect: (Fs disk: '/') value) to equal: 0.
    (self expect: [Fs append: '/tb/a/x' with: 'z'] ) to raise: FileError.
    MemFsControl noQuota.
    Fs append: '/tb/a/x' with: 'z'.
    (self expect: (Fs size: '/tb/a/x')) to equal: 11
  ]
  testFaultOnTheThirdRead [
    | results |
    Fs write: '/tb/a/f' with: (String new: 100 withAll: $x).
    MemFsControl fault: #read under: '/tb/a' errno: 5 after: nil skip: 2 times: 1.
    results := (1 to: 4) collect: [:i | self errnoOf: [Fs data: 44 a: '/tb/a/f' b: '0 10']].
    (self expect: results asArray) to equal: #(0 0 5 0)
  ]
  testFaultAfterBytesForever [
    Fs write: '/tb/a/f' with: (String new: 100 withAll: $x).
    MemFsControl fault: #read under: '/tb/a/f' errno: 5 after: 25 skip: nil times: nil.
    (self expect: (self errnoOf: [Fs data: 44 a: '/tb/a/f' b: '0 20'])) to equal: 0.
    (self expect: (self errnoOf: [Fs data: 44 a: '/tb/a/f' b: '20 10'])) to equal: 5.
    (self expect: (self errnoOf: [Fs data: 44 a: '/tb/a/f' b: '20 10'])) to equal: 5.
    MemFsControl clearFaults.
    (self expect: (self errnoOf: [Fs data: 44 a: '/tb/a/f' b: '20 10'])) to equal: 0
  ]
  testFaultIsLimitedToItsPrefixAndOp [
    MemFsControl fault: #mkdir under: '/tb/a' errno: 13.
    (self expect: (self errnoOf: [Fs mkdir: '/tb/a/d'])) to equal: 13.
    (self expect: (self errnoOf: [Fs mkdir: '/tb/b/d'])) to equal: 0.
    (self expect: (self errnoOf: [Fs write: '/tb/a/f' with: 'w'])) to equal: 0.
    (self expect: [Fs mkdir: '/tb/a/d'] ) to raise: FileError
  ]
  testReadOnlyPlace [
    Fs write: '/tb/a/f' with: 'x'.
    MemFsControl readOnly: '/tb/a'.
    (self expect: (self errnoOf: [Fs write: '/tb/a/g' with: 'x'])) to equal: 13.
    (self expect: (self errnoOf: [Fs unlink: '/tb/a/f'])) to equal: 13.
    (self expect: (self errnoOf: [Fs rename: '/tb/a/f' to: '/tb/b/f'])) to equal: 13.
    (self expect: (Fs mode: '/tb/a/f')) to equal: 8r444.
    (self expect: (Fs read: '/tb/a/f')) to equal: 'x'.
    (self expect: (self errnoOf: [Fs write: '/tb/b/g' with: 'x'])) to equal: 0
  ]
  testVolumes [
    Fs write: '/tb/a/f' with: 'x'.
    MemFsControl volume: '/tb/b'.
    (self expect: (self errnoOf: [Fs rename: '/tb/a/f' to: '/tb/b/f'])) to equal: 18.
    Fs mkdir: '/tb/c'.
    (self expect: (self errnoOf: [Fs rename: '/tb/a/f' to: '/tb/c/f'])) to equal: 0.
    (self expect: [Fs rename: '/tb/c/f' to: '/tb/b/f'] ) to raise: FileError
  ]
  "the largest size a Sys status gives to Smalltalk (the test bed itself goes up to 2^63 - 1)"
  "the largest size a Sys status gives to Smalltalk (the test bed itself goes up to 2^63 - 1)"
  testPatternOfMaximalSize [
    | max |
    max := SmallInteger maxVal.
    MemFsControl pattern: '/tb/a/huge' size: max seed: 7.
    (self expect: (Fs size: '/tb/a/huge')) to equal: max.
    (self expect: (Fs data: 44 a: '/tb/a/huge' b: (max - 1) printString , ' 10') size) to equal: 1.
    (self expect: (Fs data: 44 a: '/tb/a/huge' b: max printString , ' 10') size) to equal: 0.
    (self expect: (self errnoOf: [Fs read: '/tb/a/huge'])) to equal: 27.
    (self expect: (self errnoOf: [Fs append: '/tb/a/huge' with: 'x'])) to equal: 13
  ]
  testPatternCopiedIntoASinkKeepsItsDigest [
    | pos chunk |
    MemFsControl pattern: '/tb/a/p' size: 300000 seed: 3.
    MemFsControl sink: '/tb/b'.
    pos := 0.
    [pos < 300000] whileTrue: [
      chunk := Fs data: 44 a: '/tb/a/p' b: pos printString , ' 65536'.
      Fs append: '/tb/b/p.part' with: chunk.
      pos := pos + chunk size].
    Fs rename: '/tb/b/p.part' to: '/tb/b/p'.
    (self expect: (Fs size: '/tb/b/p')) to equal: 300000.
    (self expect: (MemFsControl digestOf: '/tb/b/p')) to equal: (MemFsControl digestOf: '/tb/a/p').
    (self expect: (MemFsControl digestOf: '/tb/b/p')) to startWith: '300000 '.
    "the same bytes, stored"
    Fs write: '/tb/a/small' with: (Fs data: 44 a: '/tb/a/p' b: '0 1000').
    MemFsControl pattern: '/tb/a/p1000' size: 1000 seed: 3.
    (self expect: (MemFsControl digestOf: '/tb/a/small')) to equal: (MemFsControl digestOf: '/tb/a/p1000')
  ]
  testMalformedArgumentsAreRefused [
    (self expect: [MemFsControl quota: -1]) to raise: FileError.
    (self expect: [MemFsControl fault: #nope under: '/tb' errno: 5]) to raise: FileError.
    (self expect: [MemFsControl fault: #read under: '/tb' errno: 0]) to raise: FileError.
    (self expect: [MemFsControl pattern: '/tb/a/x' size: 9223372036854775808 seed: 1]) to raise: FileError.
    (self expect: [MemFsControl digestOf: '/tb/nothing']) to raise: FileError
  ]
  testCrashKeepsWorking [
    MemFsControl pattern: '/tb/a/p' size: 50 seed: 1.
    Fs fsync: '/tb/a'.
    Fs simulateCrash: 0.
    (self expect: (Fs size: '/tb/a/p')) to equal: 50
  ]
]
