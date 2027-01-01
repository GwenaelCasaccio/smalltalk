"Kernel: file system events (epic #573, step 12). FileWatcher tells a block what changes in a folder:
 created, deleted, changed, renamed (path and new path), attributes. Its source depends on the OS
 and costs no primitive and no Sys op:
   GioFileEvents   a GFileMonitor (Gio, inotify on Linux, FSEvents/kqueue elsewhere) in the remote
                   FFI helper (ffi/st-ffi, 88-ffi.st): its 'changed' signals come over the helper's
                   channel; the watcher's process asks the paths of the files. One helper process
                   is shared by the watchers of a domain (GioFileEvents shared) and closed with the
                   last of them.
   PollFileEvents  the fallback (no helper, a light vat that may not run programs, the web page):
                   the folder's modification time every pollMs, and the names compared when it moves.
   w := FileWatcher on: '/home/u/Documents' do: [:ev | Transcript showCr: ev printString].
   w isPolling.  w stop.
 Events run in the watcher's process (priority 4, made by the caller: its vat and FileAccess);
 an application posts them to its own. Helper events are untrusted: an unknown code, a path that is
 not an absolute string of at most 4096 bytes, are dropped. When the helper dies, its watchers go on
 by polling (their fallback source) and tell one #changed of their folder, since events may have
 been lost. Docs: journal docs/journal/fichiers.md."

"An event: kind (#created #deleted #changed #renamed #attributes), the path, the new path of a rename"
Object subclass: FileWatchEvent [
  | kind path other |
  FileWatchEvent class >> kind: k path: p other: o [ ^self new setKind: k path: p other: o ]
  setKind: k path: p other: o [ kind := k. path := p. other := o ]
  kind [ ^kind ]
  path [ ^path ]
  other [ ^other ]
  = e [ ^(e isKindOf: FileWatchEvent) and: [kind = e kind and: [path = e path and: [other = e other]]] ]
  hash [ ^path hash bitXor: kind hash ]
  printOn: s [ s nextPutAll: kind; space; nextPutAll: path. other isNil ifFalse: [s nextPutAll: ' -> '; nextPutAll: other] ]
]

"A watch on one folder: a process that delivers the events of its source to the block"
Object subclass: FileWatcher [
  | dir block source queue process stopped handle fallback |
  "the source of the platform: the domain's shared helper (its GFileMonitor) when it starts, else
   polling"
  FileWatcher class >> defaultSource [
    self mayStartHelper ifFalse: [^PollFileEvents new].
    ^GioFileEvents shared ifNil: [PollFileEvents new]
  ]
  "a process of a light vat starts no program unless its access allows it (nothing is even tried:
   no refusal is logged)"
  FileWatcher class >> mayStartHelper [
    | acc |
    Processor activeProcess vat isNil ifTrue: [^true].
    acc := Processor activeProcess environment at: #fileAccess ifAbsent: [nil].
    ^acc notNil and: [acc allowsExec]
  ]
  FileWatcher class >> on: aPath do: aBlock [ ^self on: aPath do: aBlock source: self defaultSource ]
  FileWatcher class >> on: aPath do: aBlock source: aSource [ ^self new setDir: aPath block: aBlock source: aSource ]
  "most events queued between two deliveries (a burst beyond is one #changed of the folder)"
  FileWatcher class >> maxQueued [ ^1000 ]
  setDir: aPath block: aBlock source: aSource [
    dir := (Fs absolute: aPath) primNormalizePath. block := aBlock. source := aSource. stopped := false.
    queue := SharedQueue new.
    process := [self run] newProcess.
    process priority: Processor userSchedulingPriority.
    process name: 'file watcher'.
    "a source that cannot watch (a dead helper) is replaced by the fallback at once"
    handle := [source watch: dir for: self] on: Error do: [:e |
      source := self fallback.
      source watch: dir for: self].
    process resume
  ]
  dir [ ^dir ]
  source [ ^source ]
  isPolling [ ^source isPolling ]
  isStopped [ ^stopped ]
  "the source used when the helper dies (polling every 2 s by default)"
  fallback [ ^fallback ifNil: [fallback := PollFileEvents new] ]
  fallback: aSource [ fallback := aSource ]
  "called by a source whose helper died, from any process: the watcher's own process switches to
   the fallback (its polling process is then made with the watcher's vat and FileAccess)"
  sourceDied [
    stopped ifTrue: [^self].
    queue nextPut: #sourceDied
  ]
  switchToFallback [
    | old |
    old := source.
    old isPolling ifTrue: [^self].
    source := self fallback.
    handle := [source watch: dir for: self] on: Error do: [:e | nil].
    "events may have been lost: the folder is said to have changed"
    [block value: (FileWatchEvent kind: #changed path: dir other: nil)] on: Error do: [:x | nil]
  ]
  "called by the source, from any process: never waits"
  note: anEvent [
    stopped ifTrue: [^self].
    queue size >= FileWatcher maxQueued ifTrue: [^self].
    queue nextPut: anEvent
  ]
  run [
    [stopped] whileFalse: [| e |
      e := queue next.
      (stopped not and: [e == #sourceDied]) ifTrue: [self switchToFallback. e := nil].
      (stopped or: [e isNil]) ifFalse: [
        e := source resolve: e.
        (e notNil and: [stopped not]) ifTrue: [[block value: e] on: Error do: [:x | nil]]]]
  ]
  stop [
    stopped ifTrue: [^self].
    stopped := true.
    handle isNil ifFalse: [[source unwatch: handle] on: Error do: [:x | nil]].
    queue nextPut: nil
  ]
]

"Polling: every pollMs, the folder's modification time; when it moves, the names are compared and
 the differences are created / deleted events, or one #changed of the folder when no name differs
 (a file changed in place) or when names are not compared (diffNames: false: a view that lists the
 folder again anyway does not pay a second listing). The time is taken when the watch starts, the
 names by the polling process (a huge folder costs the caller nothing). Changes within one second
 of the last look, on a file system that stamps in seconds, wait for the next one."
Object subclass: PollFileEvents [
  | pollMs diffNames |
  PollFileEvents class >> new [ ^self every: 2000 ]
  PollFileEvents class >> every: ms [ ^self basicNew setPollMs: ms ]
  setPollMs: ms [ pollMs := ms max: 10. diffNames := true ]
  isPolling [ ^true ]
  isAlive [ ^true ]
  pollMs [ ^pollMs ]
  diffNames: aBoolean [ diffNames := aBoolean ]
  stampOf: aPath [
    | f |
    f := [Fs statAll: aPath] on: FileError do: [:e | e return: nil].
    ^f isNil ifTrue: [nil] ifFalse: [f at: 6]
  ]
  namesOf: aPath [ ^diffNames ifTrue: [Set withAll: ([Fs names: aPath] on: FileError do: [:e | e return: #()])] ifFalse: [nil] ]
  "the handle is the polling process; it ends with the watcher. The stamp and the names are read
   together, here: read by the polling process when it first runs, the names missed the files made
   in between, which came as one #changed of the folder instead of #created"
  watch: aPath for: aWatcher [
    | p stamp names |
    stamp := self stampOf: aPath.
    names := self namesOf: aPath.
    p := [self poll: aPath for: aWatcher from: stamp names: names] newProcess.
    p priority: Processor userSchedulingPriority.
    p name: 'file poll'.
    p resume.
    ^p
  ]
  poll: aPath for: aWatcher from: firstStamp names: firstNames [
    | stamp names |
    stamp := firstStamp.
    names := firstNames.
    [(Delay forMilliseconds: pollMs) wait.
     aWatcher isStopped] whileFalse: [| s |
      s := self stampOf: aPath.
      s = stamp ifFalse: [| now any |
        stamp := s.
        now := self namesOf: aPath.
        any := false.
        (names notNil and: [now notNil]) ifTrue: [
          (now reject: [:n | names includes: n]) asSortedCollection do: [:n |
            any := true. aWatcher note: (FileWatchEvent kind: #created path: (Fs join: aPath with: n) other: nil)].
          (names reject: [:n | now includes: n]) asSortedCollection do: [:n |
            any := true. aWatcher note: (FileWatchEvent kind: #deleted path: (Fs join: aPath with: n) other: nil)]].
        any ifFalse: [aWatcher note: (FileWatchEvent kind: (s isNil ifTrue: [#deleted] ifFalse: [#changed]) path: aPath other: nil)].
        names := now]]
  ]
  unwatch: aProcess [ aProcess terminate ]
  "what a dead helper left in the queue is dropped"
  resolve: anEvent [ ^(anEvent isKindOf: FileWatchEvent) ifTrue: [anEvent] ifFalse: [nil] ]
]

"GFileMonitor in the remote FFI helper. A 'changed' signal arrives in the channel's reader process:
 the handler only queues {file. other file. code} and answers at once; the watcher's process asks
 the helper for the paths (resolve:), so no call is made from the reader."
Object subclass: GioFileEvents [
  | session watchers shared closing |
  "the shared source of the domain (one helper process for all its watchers), opened when first
   asked or when the previous one died or was closed with its last watcher; nil without a helper"
  SharedSource := DomainLocal new.
  GioFileEvents class >> shared [ ^self sharedOpening: [self open] ]
  "the same with another opener (tests: a simulated helper)"
  GioFileEvents class >> sharedOpening: aBlock [
    | g |
    g := SharedSource value.
    (g notNil and: [g isAlive]) ifTrue: [^g].
    g := aBlock value.
    g isNil ifFalse: [g beShared].
    SharedSource value: g.
    ^g
  ]
  "the session of a started helper with Gio, or nil (no helper, a vat that may not start it…)"
  GioFileEvents class >> open [
    | t s |
    t := [Platform current ffiTransport] on: Error do: [:e | e return: nil].
    t isNil ifTrue: [^nil].
    s := FfiSession on: t.
    ^[self on: s] on: Error do: [:e | [s close] on: Error do: [:x | nil]. nil]
  ]
  GioFileEvents class >> on: anFfiSession [ ^self basicNew setSession: anFfiSession ]
  "GFileMonitorEvent -> kind (nil: ignored); MOVED (7) is not sent with WATCH_MOVES"
  GioFileEvents class >> kinds [
    ^#(#changed nil #deleted #created #attributes nil #deleted nil #renamed #created #deleted)
  ]
  "G_FILE_MONITOR_WATCH_MOVES (1 << 3; 4 is WATCH_HARD_LINKS, which a folder monitor refuses):
   renames as one event, moves in and out of the folder"
  GioFileEvents class >> watchMoves [ ^8 ]
  GioFileEvents class >> rateLimitMs [ ^500 ]
  setSession: anFfiSession [
    session := anFfiSession.
    watchers := IdentitySet new. shared := false. closing := false.
    session hello.
    session require: 'Gio' version: '2.0'.
    session whenClosed: [self sessionClosed]
  ]
  session [ ^session ]
  isPolling [ ^false ]
  isAlive [ ^closing not and: [session isClosed not] ]
  isShared [ ^shared ]
  "a shared source closes its helper with its last watcher"
  beShared [ shared := true ]
  watchers [ ^watchers ]
  close [ closing := true. session close ]
  "the helper is gone: its watchers go on with their fallback (not when it was closed on purpose)"
  sessionClosed [
    | ws |
    closing ifTrue: [^self].
    closing := true.
    ws := watchers asArray.
    watchers := IdentitySet new.
    ws do: [:w | w sourceDied]
  ]
  "the handle: {monitor. connection. watcher}"
  watch: aPath for: aWatcher [
    | f m n |
    self isAlive ifFalse: [^FfiError new signal: 'the file events helper is closed'].
    f := (session type: 'Gio.File') call: 'new_for_path' with: aPath.
    m := f call: 'monitor_directory' with: GioFileEvents watchMoves with: nil.
    [m call: 'set_rate_limit' with: GioFileEvents rateLimitMs] on: FfiError do: [:e | nil].
    n := session connect: m signal: 'changed' do: [:mon :file :other :code |
      aWatcher note: {file. other. code}.
      nil].
    watchers add: aWatcher.
    ^{m. n. aWatcher}
  ]
  unwatch: aHandle [
    watchers remove: (aHandle at: 3) ifAbsent: [nil].
    self isAlive ifTrue: [
      [aHandle first call: 'cancel'] on: Error do: [:e | nil].
      [session disconnect: aHandle first connection: (aHandle at: 2)] on: Error do: [:e | nil].
      [session release: aHandle first] on: Error do: [:e | nil]].
    (shared and: [watchers isEmpty and: [self isAlive]]) ifTrue: [self close]
  ]
  "{file. other. code} -> a FileWatchEvent, or nil for what is not one (untrusted values); the
   files received are always released"
  resolve: raw [
    | k p o code |
    ((raw isKindOf: Array) and: [raw size = 3]) ifFalse: [^nil].
    p := self pathOf: (raw at: 1).
    o := self pathOf: (raw at: 2).
    code := raw at: 3.
    (code isInteger and: [code between: 0 and: GioFileEvents kinds size - 1]) ifFalse: [^nil].
    k := GioFileEvents kinds at: code + 1.
    (k isNil or: [p isNil]) ifTrue: [^nil].
    (k == #renamed and: [o isNil]) ifTrue: [k := #deleted].
    k == #renamed ifFalse: [o := nil].
    ^FileWatchEvent kind: k path: p other: o
  ]
  pathOf: aFile [
    | p |
    (aFile isKindOf: FfiObject) ifFalse: [^nil].
    p := [aFile call: 'get_path'] on: Error do: [:e | e return: nil].
    [session release: aFile] on: Error do: [:e | nil].
    (p isString and: [p notEmpty and: [p size <= 4096 and: [p first = $/ and: [(p includes: (Character value: 0)) not]]]]) ifFalse: [^nil].
    ^p
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Delay DomainLocal Error FfiError FfiObject FfiSession FileError Fs IdentitySet Object
  Platform Processor Set SharedQueue"
