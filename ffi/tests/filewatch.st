"File system events through the real helper (epic #573, step 12): st --test ffi/tests/filewatch.st
 (ffi/test.sh; the helper: $ST_FFI, else ffi/st-ffi). A GFileMonitor (inotify on Linux) on the
 folder $FW_DIR, a fresh temporary folder made and removed by ffi/test.sh: the only files touched."
TestCase subclass: FileWatchHelperTest [
  | ffi dir events watcher |
  FileWatchHelperTest class >> defaultTimeoutMs [ ^60000 ]
  setUp [
    dir := Fs getenv: 'FW_DIR'.
    ffi := FfiSession on: (RpcStreamTransport on: (JobByteStream on: (Job open: {(Fs getenv: 'ST_FFI') ifNil: ['ffi/st-ffi']}))).
    events := OrderedCollection new.
    watcher := FileWatcher on: dir do: [:e | events add: e] source: (GioFileEvents on: ffi)
  ]
  tearDown [ watcher stop. ffi close ]
  "the first event of kind k on path p, within 10 s"
  waitFor: k path: p [
    | t |
    t := Delay clock.
    [(events anySatisfy: [:e | e kind == k and: [e path = p]]) or: [Delay clock - t > 10000000]]
      whileFalse: [(Delay forMilliseconds: 20) wait].
    ^events detect: [:e | e kind == k and: [e path = p]] ifNone: [nil]
  ]
  testCreatedRenamedDeleted [
    | a b e |
    (self expect: dir notNil) to beTrue.
    a := Fs join: dir with: 'a.txt'.
    b := Fs join: dir with: 'b.txt'.
    Fs write: a with: 'hello'.
    (self expect: (self waitFor: #created path: a) notNil) to beTrue.
    Fs rename: a to: b.
    e := self waitFor: #renamed path: a.
    (self expect: e notNil) to beTrue.
    (self expect: e other) to equal: b.
    Fs unlink: b.
    (self expect: (self waitFor: #deleted path: b) notNil) to beTrue
  ]
  testStopCancels [
    | c |
    watcher stop.
    c := Fs join: dir with: 'c.txt'.
    Fs write: c with: 'x'.
    (Delay forMilliseconds: 1500) wait.
    (self expect: events) to beEmpty.
    Fs unlink: c
  ]
]
