"File system events (st/kernel/94-filewatcher.st, epic #573 step 12): GFileMonitor in the remote FFI
 helper, against a helper simulated in Smalltalk that speaks its protocol (Gio.File, Gio.FileMonitor,
 'changed' signals by requests to the VM); polling on MemFs; the file manager's view refreshed by
 events. The real helper is checked by ffi/tests/filewatch.st (ffi/test.sh)."
Object subclass: GioMonitorSimulator [
  | channel objects counts nextId conns nextConn required cancelled flags rates |
  GioMonitorSimulator class >> on: aTransport [ ^self basicNew setTransport: aTransport ]
  setTransport: aTransport [
    objects := Dictionary new. counts := Dictionary new. conns := Dictionary new.
    nextId := 0. nextConn := 0. required := false. cancelled := OrderedCollection new.
    flags := OrderedCollection new. rates := OrderedCollection new.
    channel := RpcChannel on: aTransport handler: self
  ]
  close [ channel close ]
  cancelled [ ^cancelled ]
  flags [ ^flags ]
  rates [ ^rates ]
  connections [ ^conns size ]
  "files sent with events and not released yet"
  eventFiles [ ^(objects select: [:o | (o at: #event ifAbsent: [false]) == true]) size ]
  create: aType [
    | o |
    nextId := nextId + 1.
    o := Dictionary new.
    o at: #type put: aType; at: #id put: nextId.
    objects at: nextId put: o.
    counts at: nextId put: 0.
    ^o
  ]
  ref: o [
    o isNil ifTrue: [^nil].
    counts at: (o at: #id) put: (counts at: (o at: #id)) + 1.
    ^{#obj. o at: #id. o at: #type}
  ]
  objectOf: aRef [ ^objects at: (aRef at: 2) ifAbsent: [self error: 'unknown object ' , (aRef at: 2) printString] ]
  "a monitor of aPath reports an event: code (GFileMonitorEvent), the file's path and the other's
   (nil: none); a path that is not a string is sent as is (an untrusted value)"
  fire: code path: p other: o [
    | m f g |
    m := objects detect: [:x | (x at: #type) = 'Gio.FileMonitor' and: [(x at: #cancelled ifAbsent: [false]) not]] ifNone: [^nil].
    f := self create: 'Gio.File'. f at: #path put: p; at: #event put: true.
    g := o isNil ifTrue: [nil] ifFalse: [(self create: 'Gio.File') at: #path put: o; at: #event put: true; yourself].
    (conns keys asSortedCollection: [:a :b | a <= b]) do: [:n | | c |
      c := conns at: n.
      (c first == m and: [c last = 'changed']) ifTrue: [
        channel call: 'signal' arguments: {n. self ref: m. {self ref: f. self ref: g. code}}]]
  ]
  rpcRequest: aMethod arguments: a [
    | o t |
    aMethod = 'hello' ifTrue: [^#(1 'simulator')].
    aMethod = 'require' ifTrue: [
      ((a at: 1) = 'Gio' and: [(a at: 2) = '2.0']) ifFalse: [^self error: 'Typelib file not found'].
      required := true.
      ^true].
    aMethod = 'call' ifTrue: [
      required ifFalse: [^self error: 'namespace Gio not loaded'].
      (a at: 1) isString ifTrue: [
        ((a at: 1) = 'Gio.File' and: [(a at: 2) = 'new_for_path']) ifFalse: [^self error: 'no function ' , (a at: 2)].
        o := self create: 'Gio.File'.
        o at: #path put: (a at: 3) first.
        ^self ref: o].
      o := self objectOf: (a at: 1).
      t := o at: #type.
      (t = 'Gio.File' and: [(a at: 2) = 'get_path']) ifTrue: [^o at: #path].
      (t = 'Gio.File' and: [(a at: 2) = 'monitor_directory']) ifTrue: [| m |
        flags add: (a at: 3) first.
        m := self create: 'Gio.FileMonitor'.
        m at: #path put: (o at: #path).
        ^self ref: m].
      (t = 'Gio.FileMonitor' and: [(a at: 2) = 'set_rate_limit']) ifTrue: [rates add: (a at: 3) first. ^nil].
      (t = 'Gio.FileMonitor' and: [(a at: 2) = 'cancel']) ifTrue: [o at: #cancelled put: true. cancelled add: (o at: #path). ^true].
      ^self error: 'no method ' , (a at: 2)].
    aMethod = 'connect' ifTrue: [
      o := self objectOf: (a at: 1).
      ((o at: #type) = 'Gio.FileMonitor' and: [(a at: 2) = 'changed']) ifFalse: [^self error: 'no signal ' , (a at: 2)].
      nextConn := nextConn + 1.
      conns at: nextConn put: {o. a at: 2}.
      ^nextConn].
    aMethod = 'disconnect' ifTrue: [conns removeKey: (a at: 2) ifAbsent: [nil]. ^nil].
    ^self error: 'unknown request ' , aMethod
  ]
  rpcNotification: aMethod arguments: a [
    | id n |
    aMethod = 'release' ifFalse: [^self].
    id := a at: 1. n := a at: 2.
    (counts includesKey: id) ifFalse: [^self].
    counts at: id put: (counts at: id) - n.
    (counts at: id) <= 0 ifTrue: [counts removeKey: id. objects removeKey: id ifAbsent: [nil]]
  ]
]

TestCase subclass: FileWatcherGioTest [
  | sim ffi source events watcher |
  setUp [
    | pair |
    Processor timeSlice: 0.
    pair := RpcMemoryTransport pair.
    sim := GioMonitorSimulator on: pair last.
    ffi := FfiSession on: pair first.
    source := GioFileEvents on: ffi.
    events := OrderedCollection new.
    watcher := FileWatcher on: '/w' do: [:e | events add: e] source: source
  ]
  tearDown [ watcher stop. ffi close. sim close ]
  "the events of n fires delivered"
  waitFor: n [
    | t |
    t := Delay clock.
    [events size >= n or: [Delay clock - t > 2000000]] whileFalse: [(Delay forMilliseconds: 1) wait]
  ]
  testMonitorSetUp [
    (self expect: watcher isPolling) to beFalse.
    (self expect: sim flags asArray) to equal: #(8).
    (self expect: sim rates asArray) to equal: #(500).
    (self expect: sim connections) to equal: 1
  ]
  testKinds [
    sim fire: 3 path: '/w/a' other: nil.
    sim fire: 2 path: '/w/b' other: nil.
    sim fire: 0 path: '/w/c' other: nil.
    sim fire: 4 path: '/w/d' other: nil.
    sim fire: 8 path: '/w/e' other: '/w/f'.
    sim fire: 9 path: '/w/g' other: '/x/g'.
    sim fire: 10 path: '/w/h' other: '/x/h'.
    self waitFor: 7.
    (self expect: (events collect: [:e | e printString]) asArray) to equal: #(
      'created /w/a' 'deleted /w/b' 'changed /w/c' 'attributes /w/d' 'renamed /w/e -> /w/f' 'created /w/g' 'deleted /w/h')
  ]
  "what is not an event is dropped, and the event files are released"
  testUntrustedValuesAreDropped [
    | t |
    sim fire: 1 path: '/w/hint' other: nil.
    sim fire: 5 path: '/w/unmount' other: nil.
    sim fire: 99 path: '/w/x' other: nil.
    sim fire: -1 path: '/w/x' other: nil.
    sim fire: 'three' path: '/w/x' other: nil.
    sim fire: 3 path: 'relative' other: nil.
    sim fire: 3 path: nil other: nil.
    sim fire: 3 path: 42 other: nil.
    sim fire: 3 path: '/w/' , (String new: 5000 withAll: $a) other: nil.
    sim fire: 3 path: '/w/a' , (String with: (Character value: 0)) other: nil.
    sim fire: 8 path: '/w/r' other: nil.
    sim fire: 3 path: '/w/last' other: nil.
    self waitFor: 2.
    (self expect: (events collect: [:e | e printString]) asArray) to equal: #('deleted /w/r' 'created /w/last').
    "releases are notifications: the helper reads them a little later (at most 2 virtual seconds)"
    t := Delay clock.
    [sim eventFiles = 0 or: [Delay clock - t > 2000000]] whileFalse: [(Delay forMilliseconds: 2) wait].
    (self expect: sim eventFiles) to equal: 0
  ]
  testStopCancelsTheMonitor [
    watcher stop.
    (self expect: sim cancelled asArray) to equal: #('/w').
    (self expect: sim connections) to equal: 0.
    sim fire: 3 path: '/w/a' other: nil.
    (Delay forMilliseconds: 50) wait.
    (self expect: events) to beEmpty
  ]
  testAnErrorOfTheBlockDoesNotStopTheWatcher [
    | w seen |
    watcher stop.
    seen := OrderedCollection new.
    w := FileWatcher on: '/v' do: [:e | seen add: e. self error: 'boom'] source: source.
    sim fire: 3 path: '/v/a' other: nil.
    sim fire: 3 path: '/v/b' other: nil.
    [seen size >= 2] whileFalse: [(Delay forMilliseconds: 1) wait].
    (self expect: seen size) to equal: 2.
    w stop
  ]
]

"The helper dies after the watches started: every watcher goes on by polling; one helper is shared
 by the watchers of a domain and closed with the last of them"
TestCase subclass: FileWatcherSharedTest [
  | sim ffi opened |
  setUp [
    | pair |
    Processor timeSlice: 0.
    MemFsControl reset.
    #('/sa' '/sb') do: [:d | (Fs lexists: d) ifFalse: [Fs mkdir: d]].
    pair := RpcMemoryTransport pair.
    sim := GioMonitorSimulator on: pair last.
    ffi := FfiSession on: pair first.
    opened := 0
  ]
  tearDown [
    ffi close. sim close.
    #('/sa' '/sb') do: [:d | (Fs names: d) do: [:n | Fs unlink: d , '/' , n]]
  ]
  shared [ ^GioFileEvents sharedOpening: [opened := opened + 1. GioFileEvents on: ffi] ]
  eventually: aBlock [
    | t |
    t := Delay clock.
    [aBlock value or: [Delay clock - t > 2000000]] whileFalse: [(Delay forMilliseconds: 2) wait].
    ^aBlock value
  ]
  testOneHelperForTwoWatchers [
    | g w1 w2 |
    g := self shared.
    (self expect: self shared) to beIdenticalTo: g.
    (self expect: opened) to equal: 1.
    (self expect: g isShared) to beTrue.
    w1 := FileWatcher on: '/sa' do: [:e | nil] source: g.
    w2 := FileWatcher on: '/sb' do: [:e | nil] source: self shared.
    (self expect: sim connections) to equal: 2.
    (self expect: opened) to equal: 1.
    w1 stop.
    (self expect: ffi isClosed) to beFalse.
    (self expect: sim connections) to equal: 1.
    w2 stop.
    (self expect: ffi isClosed) to beTrue.
    (self expect: g isAlive) to beFalse
  ]
  "closed with its last watcher, the next shared source is a new helper"
  testANewHelperAfterTheLastWatcher [
    | g w pair |
    g := self shared.
    w := FileWatcher on: '/sa' do: [:e | nil] source: g.
    w stop.
    pair := RpcMemoryTransport pair.
    sim close.
    sim := GioMonitorSimulator on: pair last.
    ffi := FfiSession on: pair first.
    (self expect: self shared == g) to beFalse.
    (self expect: opened) to equal: 2
  ]
  testHelperDeathMovesEveryWatcherToPolling [
    | g a b w1 w2 |
    a := OrderedCollection new. b := OrderedCollection new.
    g := self shared.
    w1 := FileWatcher on: '/sa' do: [:e | a add: e printString] source: g.
    w1 fallback: (PollFileEvents every: 50).
    w2 := FileWatcher on: '/sb' do: [:e | b add: e printString] source: g.
    w2 fallback: (PollFileEvents every: 50).
    sim close.
    (self expect: (self eventually: [w1 isPolling and: [w2 isPolling]])) to beTrue.
    "events may have been lost: each folder is said to have changed"
    (self expect: (self eventually: [a notEmpty and: [b notEmpty]])) to beTrue.
    (self expect: a asArray) to equal: #('changed /sa').
    (self expect: b asArray) to equal: #('changed /sb').
    (self expect: g isAlive) to beFalse.
    "the polling goes on: a file created later is seen"
    Fs write: '/sa/n' with: 'n'.
    Fs touch: '/sa'.
    (self expect: (self eventually: [a size >= 2])) to beTrue.
    (self expect: a last) to equal: 'created /sa/n'.
    w1 stop. w2 stop
  ]
  "a dead helper cannot watch: the watcher polls from the start"
  testADeadHelperPollsAtOnce [
    | g w |
    g := GioFileEvents on: ffi.
    sim close.
    (self expect: (self eventually: [g isAlive not])) to beTrue.
    w := FileWatcher on: '/sa' do: [:e | nil] source: g.
    (self expect: w isPolling) to beTrue.
    w stop
  ]
  "a source closed on purpose does not move its watchers"
  testCloseIsNotADeath [
    | g w |
    g := GioFileEvents on: ffi.
    w := FileWatcher on: '/sa' do: [:e | nil] source: g.
    g close.
    (Delay forMilliseconds: 20) wait.
    (self expect: w isPolling) to beFalse.
    w stop
  ]
]

TestCase subclass: FileWatcherPollTest [
  | events watcher |
  setUp [
    Processor timeSlice: 0.
    MemFsControl reset.
    (Fs lexists: '/pw') ifTrue: [(Fs names: '/pw') do: [:n | Fs unlink: '/pw/' , n]. Fs rmdir: '/pw'].
    Fs mkdir: '/pw'.
    Fs write: '/pw/old' with: 'x'.
    events := OrderedCollection new.
    watcher := FileWatcher on: '/pw' do: [:e | events add: e printString] source: (PollFileEvents every: 50)
  ]
  tearDown [ watcher stop. (Fs lexists: '/pw') ifTrue: [(Fs names: '/pw') do: [:n | Fs unlink: '/pw/' , n]. Fs rmdir: '/pw'] ]
  waitFor: n [
    | t |
    t := Delay clock.
    [events size >= n or: [Delay clock - t > 2000000]] whileFalse: [(Delay forMilliseconds: 5) wait]
  ]
  testCreatedAndDeleted [
    (self expect: watcher isPolling) to beTrue.
    Fs write: '/pw/new' with: 'y'.
    Fs unlink: '/pw/old'.
    "MemFs stamps only the entry it changes: the folder is touched as a real file system does"
    Fs touch: '/pw'.
    self waitFor: 2.
    (self expect: events asArray) to equal: #('created /pw/new' 'deleted /pw/old')
  ]
  "a file made at once, before the polling process first runs, is created (its names were read
   by that process when it started: the file came as a change of the folder)"
  testAFileMadeRightAfterTheWatchIsCreated [
    Fs write: '/pw/at-once' with: 'y'.
    Fs touch: '/pw'.
    self waitFor: 1.
    (self expect: events asArray) to equal: #('created /pw/at-once')
  ]
  testChangeOfTheFolderItself [
    Fs touch: '/pw'.
    self waitFor: 1.
    (self expect: events asArray) to equal: #('changed /pw')
  ]
  testNothingWhileNothingMoves [
    (Delay forMilliseconds: 300) wait.
    (self expect: events) to beEmpty
  ]
  testStopEndsThePolling [
    watcher stop.
    Fs touch: '/pw'.
    (Delay forMilliseconds: 200) wait.
    (self expect: events) to beEmpty
  ]
  "in the harness (no helper in MemFs), the default source polls"
  testDefaultSourceWithoutAHelper [ (self expect: FileWatcher defaultSource isPolling) to beTrue ]
]

"The file manager's view follows the events of its folder"
TestCase subclass: FileManagerEventsTest [
  | sim ffi desktop app |
  setUp [
    | pair |
    Processor timeSlice: 0.
    MemFsControl reset.
    (Fs lexists: '/fe') ifFalse: [Fs mkdir: '/fe'. Fs mkdir: '/fe/sub'].
    pair := RpcMemoryTransport pair.
    sim := GioMonitorSimulator on: pair last.
    ffi := FfiSession on: pair first.
    desktop := Desktop on: (Screen width: 160 height: 30).
    app := desktop launch: FileManager.
    app go: '/fe'.
    app watchSource: (GioFileEvents on: ffi).
    self settle
  ]
  tearDown [
    app watcher isNil ifFalse: [app watcher stop].
    ffi close. sim close.
    #('/fe/new' '/fe/sub/x') do: [:p | (Fs lexists: p) ifTrue: [Fs unlink: p]]
  ]
  settle [
    | t |
    t := Delay clock.
    [app isLoaded or: [Delay clock - t > 2000000]] whileFalse: [(Delay forMilliseconds: 1) wait]
  ]
  names [ ^(app content entries collect: [:e | e label]) asArray ]
  eventually: aBlock [
    | t |
    t := Delay clock.
    [aBlock value or: [Delay clock - t > 2000000]] whileFalse: [(Delay forMilliseconds: 2) wait].
    ^aBlock value
  ]
  testAnEventRefreshesTheView [
    (self expect: self names) to equal: #('sub').
    Fs write: '/fe/new' with: 'n'.
    sim fire: 3 path: '/fe/new' other: nil.
    (self expect: (self eventually: [self names = #('sub' 'new')])) to beTrue
  ]
  testTheWatchMovesWithTheFolder [
    app go: '/fe/sub'.
    self settle.
    (self expect: sim cancelled asArray) to equal: #('/fe').
    Fs write: '/fe/sub/x' with: 'x'.
    sim fire: 3 path: '/fe/sub/x' other: nil.
    (self expect: (self eventually: [self names = #('x')])) to beTrue
  ]
  "the helper dies: the view lists its folder again and the window polls from then on"
  testHelperDeathFallsBackToPolling [
    Fs write: '/fe/new' with: 'n'.
    sim close.
    (self expect: (self eventually: [app watcher isPolling])) to beTrue.
    (self expect: (self eventually: [self names = #('sub' 'new')])) to beTrue.
    app go: '/fe/sub'.
    self settle.
    (self expect: app watcher isPolling) to beTrue
  ]
  "polling when there is no helper: a change made outside is seen"
  testPollingFallback [
    app watchSource: (PollFileEvents every: 50).
    (self expect: app watcher isPolling) to beTrue.
    Fs write: '/fe/new' with: 'n'.
    Fs touch: '/fe'.
    (self expect: (self eventually: [self names = #('sub' 'new')])) to beTrue
  ]
]
