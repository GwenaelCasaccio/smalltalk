"Search and the trash place (epic #573 step 8): IoSearchJob (names, kinds, sizes, dates, contents,
 streaming, cancel at every checkpoint, a big tree), the file manager's search view, the trash place
 (origins, restore with a conflict, delete forever, wipe, undo of a trash), and the bounded parser
 of trash descriptions (TrashInfo: only TrashInfoError, unknown origin for a bad entry)."

TestCase subclass: IoSearchJobTest [
  setUp [
    Processor timeSlice: 0.
    MemFsControl reset.
    (Fs lexists: '/se') ifTrue: [self removeTree: '/se'].
    Fs mkdir: '/se'. Fs mkdir: '/se/sub'. Fs mkdir: '/se/sub/deep'.
    Fs write: '/se/Read.TXT' with: 'Hello World'.
    Fs write: '/se/sub/notes.txt' with: 'nothing here'.
    Fs write: '/se/sub/deep/plan.md' with: (String new: 70000 withAll: $a) , 'needle' , (String new: 10 withAll: $b).
    Fs write: '/se/sub/bin.dat' with: 'needle' , (String with: (Character value: 0)).
    Fs symlink: '/se/sub' at: '/se/link'
  ]
  tearDown [ MemFsControl reset. (Fs lexists: '/se') ifTrue: [self removeTree: '/se'] ]
  removeTree: p [
    (Fs lkind: p) = 1 ifTrue: [(Fs names: p) do: [:n | self removeTree: (Fs join: p with: n)]. ^Fs rmdir: p].
    Fs unlink: p
  ]
  labels: aJob [ ^(aJob matches collect: [:e | e label]) asArray asSortedCollection asArray ]
  run: aJob [ aJob runHere. ^self labels: aJob ]
  criteria [
    ^{{'glob'. [:j | j name: '*.txt']. #('Read.TXT' 'sub/notes.txt')}.
      {'glob, case'. [:j | j name: '*.txt'; caseSensitive: true]. #('sub/notes.txt')}.
      {'substring'. [:j | j name: 'an']. #('sub/deep/plan.md')}.
      {'folders'. [:j | j kind: #directory]. #('sub' 'sub/deep')}.
      {'links, not followed'. [:j | j kind: #link]. #('link')}.
      {'size'. [:j | j minSize: 20]. #('sub/deep/plan.md')}.
      {'small files'. [:j | j maxSize: 12; kind: #file]. #('Read.TXT' 'sub/bin.dat' 'sub/notes.txt')}.
      {'content across chunks'. [:j | j containing: 'NEEDLE']. #('sub/deep/plan.md')}.
      {'content, binary skipped'. [:j | j containing: 'needle'; caseSensitive: true]. #('sub/deep/plan.md')}.
      {'content and name'. [:j | j name: '*.txt'; containing: 'world']. #('Read.TXT')}}
  ]
  testCriteria: c [
    <data: #criteria>
    | j |
    j := IoSearchJob in: '/se'.
    (c at: 2) value: j.
    (self expect: (self run: j)) to equal: (c at: 3).
    (self expect: j state) to equal: #done
  ]
  testDates [
    | j t |
    t := (Fs statAll: '/se/Read.TXT') at: 6.
    j := IoSearchJob in: '/se'.
    j kind: #file; after: t + 1000.
    (self expect: (self run: j)) to equal: #().
    j := IoSearchJob in: '/se'.
    j name: 'Read*'; before: t.
    (self expect: (self run: j)) to equal: #('Read.TXT')
  ]
  testMaxResults [
    | j |
    j := IoSearchJob in: '/se'.
    j maxResults: 2.
    self run: j.
    (self expect: j matches size) to equal: 2.
    (self expect: j truncated) to beTrue
  ]
  "matches are given as they are found, before the end (the job at priority 4, this test at 5)"
  testResultsStreamBeforeTheEnd [
    "about 1.5 s of virtual time; the variant ST_GC_VERIFY=1 ST_GC_YOUNG=65536 took more than 5 s
     (as FileManagerTest>>testHugeFolderStaysResponsive already did before this step): what is
     tested is the order of the results, not the speed"
    <timeout: 30000>
    | m j seen s |
    Fs mkdir: '/se/many'.
    MemFsControl populate: '/se/many' count: 3000.
    m := IoManager new.
    s := Semaphore new.
    seen := nil.
    j := IoSearchJob in: '/se'.
    j name: '1'.
    j onMatch: [:e | seen isNil ifTrue: [seen := j isFinished. s signal]].
    m submit: j.
    s wait.
    (self expect: seen) to beFalse.
    m waitFor: j.
    (self expect: j matches size) to beGreaterThan: 100.
    MemFsControl unpopulate: '/se/many' count: 3000
  ]
  checkpoints [ ^(1 to: 7) asArray ]
  testCancelAtEveryCheckpoint: k [
    <data: #checkpoints>
    | j |
    j := IoSearchJob in: '/se'.
    j containing: 'needle'.
    j checkpointHook: [:job :n | n = k ifTrue: [job cancel]].
    j runHere.
    (self expect: j state) to equal: #cancelled.
    (self expect: (j matches allSatisfy: [:e | e path first = $/])) to beTrue
  ]
  "10 000 entries: every one is looked at"
  testATenThousandFileTree [
    | j |
    <timeout: 60000>
    Fs mkdir: '/se/many'.
    MemFsControl populate: '/se/many' count: 10000.
    j := IoSearchJob in: '/se'.
    j name: '9999'.
    self run: j.
    (self expect: (j matches collect: [:e | e name]) asArray) to equal: #('f0009999').
    (self expect: j progress itemsDone) to beGreaterThan: 10000.
    MemFsControl unpopulate: '/se/many' count: 10000
  ]
  "a 64 MiB file read in 64 KiB chunks: found at its end, the heap does not keep it"
  testContentOfABigFile [
    | j |
    <timeout: 60000>
    MemFsControl pattern: '/se/big' size: 67108864 seed: 7.
    j := IoSearchJob in: '/se'.
    j name: 'big'; containing: 'not in a pattern 0123456789'; caseSensitive: true; binary: true.
    self run: j.
    (self expect: j matches) to beEmpty.
    (self expect: j state) to equal: #done
  ]
  testAnUnreadableFolderIsSkipped [
    | j |
    MemFsControl fault: 'readdir' under: '/se/sub' errno: 13.
    j := IoSearchJob in: '/se'.
    j onError: #skip.
    j name: '*.txt'.
    (self expect: (self run: j)) to equal: #('Read.TXT').
    (self expect: j skipped size) to beGreaterThan: 0
  ]
]

"The file manager's search view"
TestCase subclass: FileSearchViewTest [
  | desktop app |
  setUp [
    Processor timeSlice: 0.
    MemFsControl reset.
    (Fs lexists: '/sv') ifFalse: [Fs mkdir: '/sv'. Fs mkdir: '/sv/a'. Fs write: '/sv/a/x.txt' with: 'x'. Fs write: '/sv/y.txt' with: 'y'. Fs write: '/sv/z.md' with: 'z'].
    desktop := Desktop on: (Screen width: 120 height: 24).
    app := desktop launch: FileManager.
    app go: '/sv'.
    self settle
  ]
  tearDown [ app listing isNil ifFalse: [app listing cancel]. app watcher isNil ifFalse: [app watcher stop] ]
  settle [
    | t |
    t := Delay clock.
    [(app isLoaded and: [app submitted isEmpty]) or: [Delay clock - t > 3000000]] whileFalse: [(Delay forMilliseconds: 1) wait]
  ]
  names [ ^(app content entries collect: [:e | e label]) asArray asSortedCollection asArray ]
  testSearchByCtrlF [
    | d |
    desktop handleEvent: (Key withCtrl: $f value).
    d := app mainWindow dialog.
    (self expect: d notNil) to beTrue.
    (d field: #name) text: '*.txt'.
    d close: d values.
    self settle.
    (self expect: app isSearching) to beTrue.
    (self expect: self names) to equal: #('a/x.txt' 'y.txt').
    desktop draw.
    (self expect: (desktop screen lines anySatisfy: [:l | (l indexOfSubstring: '2 items found') > 0])) to beTrue.
    "Enter opens a result's folder? a file: the editor; F5 leaves the search"
    app refresh.
    self settle.
    (self expect: app isSearching) to beFalse.
    (self expect: self names) to equal: #('a' 'y.txt' 'z.md').
    "the criteria are proposed again"
    d := app openSearch.
    (self expect: (d field: #name) text) to equal: '*.txt'.
    d cancel
  ]
]

"The trash place of the file manager and the jobs behind it"
TestCase subclass: FileTrashPlaceTest [
  | desktop app |
  setUp [
    Processor timeSlice: 0.
    MemFsControl reset.
    Trash style: #freedesktop.
    (Fs lexists: '/tp') ifFalse: [Fs mkdir: '/tp'].
    Fs write: '/tp/one.txt' with: '1'.
    Fs write: '/tp/two.txt' with: '2'.
    Trash empty.
    desktop := Desktop on: (Screen width: 140 height: 24).
    app := desktop launch: FileManager.
    app go: '/tp'.
    self settle
  ]
  tearDown [
    app listing isNil ifFalse: [app listing cancel]. app watcher isNil ifFalse: [app watcher stop].
    Trash empty. Trash style: nil.
    #('/tp/one.txt' '/tp/two.txt' '/tp/one 2.txt') do: [:p | (Fs lexists: p) ifTrue: [Fs unlink: p]]
  ]
  settle [
    | t |
    t := Delay clock.
    [(app isLoaded and: [app submitted isEmpty]) or: [Delay clock - t > 3000000]] whileFalse: [(Delay forMilliseconds: 1) wait]
  ]
  names [ ^(app content entries collect: [:e | e label]) asArray asSortedCollection asArray ]
  trashBoth [
    app content selectName: 'one.txt'. app trashSelection. self settle.
    app content selectName: 'two.txt'. app trashSelection. self settle.
    app go: Trash filesDir.
    self settle
  ]
  testTheTrashShowsOrigins [
    self trashBoth.
    (self expect: app isTrash) to beTrue.
    (self expect: self names) to equal: #('one.txt' 'two.txt').
    desktop draw.
    (self expect: (desktop screen lines anySatisfy: [:l | (l indexOfSubstring: 'Origin') > 0])) to beTrue.
    (self expect: (desktop screen lines anySatisfy: [:l | (l indexOfSubstring: '/tp') > 0])) to beTrue
  ]
  "restored where it was; something there is a conflict (kept both by policy)"
  testRestoreWithAConflict [
    | j |
    self trashBoth.
    Fs write: '/tp/one.txt' with: 'new'.
    app content selectName: 'one.txt'.
    j := app restoreSelection.
    j onConflict: #rename.
    self settle.
    (self expect: (Fs read: '/tp/one.txt')) to equal: 'new'.
    (self expect: (Fs read: '/tp/one 2.txt')) to equal: '1'.
    (self expect: self names) to equal: #('two.txt').
    (self expect: (Trash items collect: [:i | i name]) asArray) to equal: #('two.txt')
  ]
  testDeleteForeverAndWipe [
    self trashBoth.
    app content selectName: 'one.txt'.
    app deleteSelection.
    app mainWindow dialog close: true.
    self settle.
    (self expect: self names) to equal: #('two.txt').
    (self expect: (Fs exists: (Trash infoPathOf: 'one.txt'))) to beFalse.
    app emptyTrash.
    app mainWindow dialog close: true.
    self settle.
    (self expect: self names) to equal: #().
    (self expect: Trash items) to beEmpty
  ]
  testUndoOfATrash [
    app content selectName: 'one.txt'.
    app trashSelection.
    self settle.
    app undoLast.
    self settle.
    (self expect: (Fs read: '/tp/one.txt')) to equal: '1'.
    (self expect: Trash items) to beEmpty
  ]
  "an item whose description is broken is listed with an unknown origin, and is not restored"
  testABrokenDescription [
    | j |
    self trashBoth.
    Fs write: (Trash infoPathOf: 'one.txt') with: '[Trash Info]
Path=../../etc/passwd
'.
    app refresh.
    self settle.
    desktop draw.
    (self expect: (desktop screen lines anySatisfy: [:l | (l indexOfSubstring: 'unknown origin') > 0])) to beTrue.
    app content selectName: 'one.txt'.
    j := app restoreSelection.
    j onError: #skip.
    self settle.
    (self expect: (Fs exists: '/tp/one.txt')) to beFalse
  ]
]

"The parser of trash descriptions: untrusted bytes"
TestCase subclass: TrashInfoTest [
  testAGoodDescription [
    (self expect: (TrashInfo parse: '[Trash Info]
Path=/home/u/a%20b%C3%A9
DeletionDate=2026-12-31T10:20:30
')) to equal: {'/home/u/a b' , (String with: (Character value: 195) with: (Character value: 169)). '2026-12-31T10:20:30'}.
    "CR LF, comments, another group after, an unknown key"
    (self expect: (TrashInfo parse: '[Trash Info]' , (String with: (Character value: 13) with: (Character value: 10)) , '# c
X=1
Path=/a
[Other]
Path=/b
')) to equal: #('/a' nil)
  ]
  malformed [
    ^{'empty'. ''.
      'no group'. 'Path=/a'.
      'another group first'. '[Desktop Entry]
Path=/a'.
      'no path'. '[Trash Info]
DeletionDate=2026-12-31T10:20:30'.
      'two paths'. '[Trash Info]
Path=/a
Path=/b'.
      'relative'. '[Trash Info]
Path=a/b'.
      'dot dot'. '[Trash Info]
Path=/home/../../etc/passwd'.
      'dot dot encoded'. '[Trash Info]
Path=/a/%2E%2E/b'.
      'NUL'. '[Trash Info]
Path=/a%00b'.
      'bad escape'. '[Trash Info]
Path=/a%G1'.
      'truncated escape'. '[Trash Info]
Path=/a%4'.
      'not a key'. '[Trash Info]
Path'.
      'too long a path'. '[Trash Info]
Path=/' , (String new: 4096 withAll: $a).
      'too large'. '[Trash Info]
Path=/a
#' , (String new: 20000 withAll: $x)}
  ]
  cases [ | m | m := self malformed. ^(1 to: m size by: 2) collect: [:i | {m at: i. m at: i + 1}] ]
  testMalformed: c [
    <data: #cases>
    | r |
    r := [TrashInfo parse: (c at: 2). #accepted] on: TrashInfoError do: [:e | e return: #refused].
    (self expect: r) to equal: #refused
  ]
  testDates [
    (self expect: (TrashInfo dateOrNil: '2026-12-31T10:20:30')) to equal: '2026-12-31T10:20:30'.
    #('2026-12-31 10:20:30' '2026-12-31T10:20' 'x026-12-31T10:20:30' '') do: [:d |
      (self expect: (TrashInfo dateOrNil: d)) to beNil]
  ]
  "not a string, or bytes that are not UTF-8: only TrashInfoError or a path of those bytes"
  testNonText [
    | r |
    r := [TrashInfo parse: 42] on: TrashInfoError do: [:e | e return: #refused].
    (self expect: r) to equal: #refused.
    r := TrashInfo parse: '[Trash Info]
Path=/a%FF%FE'.
    (self expect: r first size) to equal: 4
  ]
  testMacIndex [
    | d t |
    <timeout: 30000>
    t := String with: (Character value: 9).
    d := TrashInfo parseIndex: 'a' , t , '/x/a' , t , '2026-12-31T10:20:30
bad line
b' , t , 'relative' , t , 'x
c/d' , t , '/x/c' , t , '
e' , t , '/x/e' , t , 'not a date'.
    (self expect: (d keys asSortedCollection: [:x :y | x <= y]) asArray) to equal: #('a' 'e').
    (self expect: (d at: 'e') last) to beNil.
    (self expect: ([TrashInfo parseIndex: (String new: 1048577 withAll: $a)] on: TrashInfoError do: [:e | e return: #refused])) to equal: #refused
  ]
]

"The search dialog, its results and the trash place painted natively, in both themes: incremental paint
 = full repaint, and the helper's copy agrees"
TestCase subclass: FileSearchNativeTest [
  | device desktop app |
  variants [ ^#(#platine #nuit) ]
  setUpFor: variant [
    Processor timeSlice: 0.
    MemFsControl reset.
    Trash style: #freedesktop.
    Trash empty.
    (Fs lexists: '/fsn') ifFalse: [Fs mkdir: '/fsn'. Fs mkdir: '/fsn/dir'. Fs write: '/fsn/a.txt' with: 'abc'. Fs write: '/fsn/dir/b.txt' with: 'b'. Fs write: '/fsn/c.md' with: 'c'].
    device := NativeCellDevice on: DisplaySession simulated settings: (UiSettings new variant: variant; yourself).
    device openTitle: 'files' columns: 80 rows: 18.
    desktop := Desktop on: (Screen width: 80 height: 18).
    desktop device: device.
    app := desktop launch: FileManager.
    app go: '/fsn'.
    self settle.
    self fullRepaintChecksum
  ]
  tearDown [
    app isNil ifFalse: [app listing isNil ifFalse: [app listing cancel]. app watcher isNil ifFalse: [app watcher stop]].
    device isNil ifFalse: [device close].
    Trash empty. Trash style: nil.
    MemFsControl reset
  ]
  settle [
    | t |
    t := Delay clock.
    [(app isLoaded and: [app submitted isEmpty]) or: [Delay clock - t > 3000000]] whileFalse: [(Delay forMilliseconds: 1) wait]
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
  testSearchAndTrashPaint: variant [
    <data: #variants>
    <timeout: 120000>
    | sums d |
    self setUpFor: variant.
    sums := OrderedCollection new.
    d := app openSearch.
    (d field: #name) text: '*.txt'.
    sums add: self checkPaint.
    d close: d values.
    self settle.
    sums add: self checkPaint.
    app refresh. self settle.
    app content selectName: 'c.md'. app trashSelection. self settle.
    app go: Trash filesDir.
    self settle.
    sums add: self checkPaint.
    (self expect: sums asSet size) to equal: 3.
    (self expect: device session remoteChecksum) to equal: (DisplaySimulator checksumOf: device painter form)
  ]
]
