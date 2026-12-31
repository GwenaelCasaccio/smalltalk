"The file manager (st/kernel/94-filemanager.st, epic #573 step 6): places, location, the three view
 modes, navigation by keys and clicks, history, sort, hidden files, type-ahead, a huge folder listed
 in the background, refresh after jobs, the places file parser, a light vat's places, native paint."

TestCase subclass: FileManagerTest [
  | screen desktop app |
  setUp [
    Processor timeSlice: 0.
    MemFsControl reset.
    (Fs lexists: '/fm') ifTrue: [self removeTree: '/fm'].
    Fs mkdir: '/fm'. Fs mkdir: '/fm/alpha'. Fs mkdir: '/fm/beta'. Fs mkdir: '/fm/alpha/inner'.
    Fs write: '/fm/notes.txt' with: 'hello'.
    Fs write: '/fm/big.bin' with: (String new: 5000 withAll: $x).
    Fs write: '/fm/.hidden' with: 'h'.
    Fs write: '/fm/alpha/a.st' with: 'a'.
    screen := Screen width: 160 height: 30.
    desktop := Desktop on: screen.
    app := desktop launch: FileManager.
    self go: '/fm'
  ]
  tearDown [
    app isNil ifFalse: [
      app listing isNil ifFalse: [app listing cancel].
      app watcher isNil ifFalse: [app watcher stop]].
    MemFsControl reset.
    (Fs lexists: '/fm') ifTrue: [self removeTree: '/fm']
  ]
  removeTree: p [
    (Fs lkind: p) = 1 ifTrue: [(Fs names: p) do: [:n | self removeTree: (Fs join: p with: n)]. ^Fs rmdir: p].
    Fs unlink: p
  ]
  "the listing of the shown folder is over"
  settle [
    | t |
    t := Delay clock.
    [app isLoaded or: [Delay clock - t > 3000000]] whileFalse: [(Delay forMilliseconds: 1) wait].
    (self expect: app isLoaded) to beTrue
  ]
  go: aPath [ app go: aPath. self settle ]
  shows: aString [
    desktop draw.
    ^screen lines anySatisfy: [:l | (l indexOfSubstring: aString) > 0]
  ]
  names [ ^app content entries collect: [:e | e label] ]
  key: ev [ desktop handleEvent: ev ]
  type: aString [ aString do: [:c | self key: c value] ]

  testDetailsShowsFoldersFirst [
    (self expect: self names asArray) to equal: #('alpha' 'beta' 'big.bin' 'notes.txt').
    (self expect: (self shows: 'Name')) to beTrue.
    (self expect: (self shows: 'Permissions')) to beTrue.
    (self expect: (self shows: '▸ alpha')) to beTrue.
    (self expect: (self shows: 'plain text')) to beTrue.
    (self expect: (self shows: '4 items')) to beTrue.
    (self expect: (self shows: '.hidden')) to beFalse
  ]
  testBreadcrumbShowsThePath [
    (self expect: app crumb path asArray) to equal: #('/' 'fm').
    self go: '/fm/alpha/inner'.
    (self expect: app crumb path asArray) to equal: #('/' 'fm' 'alpha' 'inner').
    (self expect: (self shows: 'fm › alpha › inner')) to beTrue.
    "a segment goes there"
    app crumb select: 2.
    self settle.
    (self expect: app dir) to equal: '/fm'
  ]
  testEnterOpensAFolderAndBackspaceGoesUp [
    (self expect: app content selectedEntry label) to equal: 'alpha'.
    self key: Key enter.
    self settle.
    (self expect: app dir) to equal: '/fm/alpha'.
    (self expect: self names asArray) to equal: #('inner' 'a.st').
    self key: Key backspace.
    self settle.
    (self expect: app dir) to equal: '/fm'.
    "the cursor is back on the folder we came from"
    (self expect: app content selectedEntry label) to equal: 'alpha'
  ]
  testBackAndForward [
    self go: '/fm/alpha'.
    self go: '/fm/alpha/inner'.
    self key: (Key withCtrl: Key left).
    self settle.
    (self expect: app dir) to equal: '/fm/alpha'.
    self key: (Key withCtrl: Key left).
    self settle.
    (self expect: app dir) to equal: '/fm'.
    (self expect: app canGoBack) to beFalse.
    self key: (Key withCtrl: Key right).
    self settle.
    (self expect: app dir) to equal: '/fm/alpha'.
    "going somewhere new drops the forward history"
    self go: '/fm/beta'.
    (self expect: app canGoForward) to beFalse.
    (self expect: app history asArray) to equal: #('/fm' '/fm/alpha' '/fm/beta')
  ]
  testClickSelectsThenOpens [
    | click |
    "local rows: the header, then alpha, then beta"
    click := [:y | app content handleMouse: (MouseEvent button: 0 action: 0 x: 5 y: y).
      app content handleMouse: (MouseEvent button: 0 action: 1 x: 5 y: y)].
    click value: 2.
    (self expect: app content selectedEntry label) to equal: 'beta'.
    click value: 2.
    self settle.
    (self expect: app dir) to equal: '/fm/beta'
  ]
  testSortBySizeAndBack [
    app sortBy: #size.
    self settle.
    (self expect: self names asArray) to equal: #('alpha' 'beta' 'notes.txt' 'big.bin').
    (self expect: (self shows: 'Size ▲')) to beTrue.
    app sortBy: #size.
    self settle.
    "folders of the same size keep the name order"
    (self expect: self names asArray) to equal: #('alpha' 'beta' 'big.bin' 'notes.txt').
    (self expect: (self shows: 'Size ▼')) to beTrue.
    app sortBy: #name.
    self settle.
    (self expect: self names asArray) to equal: #('alpha' 'beta' 'big.bin' 'notes.txt')
  ]
  testHiddenFilesToggle [
    self key: (Key withAlt: $h value).
    self settle.
    (self expect: (self names includes: '.hidden')) to beTrue.
    (self expect: (self shows: '5 items')) to beTrue.
    self key: (Key withAlt: $h value).
    self settle.
    (self expect: (self names includes: '.hidden')) to beFalse
  ]
  testTypeAhead [
    self type: 'no'.
    (self expect: app content selectedEntry label) to equal: 'notes.txt'.
    "a second later the typed prefix starts again"
    (Delay forMilliseconds: 1100) wait.
    self type: 'b'.
    (self expect: app content selectedEntry label) to equal: 'beta'
  ]
  testMarksAndStatus [
    self key: Key end.
    self key: Key up.
    self key: 32.
    self key: 32.
    (self expect: (app content selection collect: [:e | e label]) asArray) to equal: #('big.bin' 'notes.txt').
    (self expect: (self shows: '2 selected (5.0 kB)')) to beTrue
  ]
  testViewModes [
    self key: (Key withAlt: $2 value).
    (self expect: app mode) to equal: #list.
    (self expect: (self shows: 'Permissions')) to beFalse.
    (self expect: (self shows: '▸ alpha')) to beTrue.
    self key: (Key withAlt: $3 value).
    (self expect: app mode) to equal: #icons.
    (self expect: (self shows: '[▸]')) to beTrue.
    (self expect: (self shows: 'notes.txt')) to beTrue.
    "right moves along a row of icons"
    self key: Key home.
    self key: Key right.
    (self expect: app content selectedEntry label) to equal: 'beta'.
    self key: (Key withAlt: $1 value).
    (self expect: (self shows: 'Permissions')) to beTrue
  ]
  testLocationWithCompletion [
    self key: (Key withCtrl: $l value).
    (self expect: app location text) to equal: '/fm/'.
    self type: 'al'.
    self key: Key tab.
    (self expect: app location text) to equal: '/fm/alpha/'.
    self type: 'i'.
    self key: Key tab.
    (self expect: app location text) to equal: '/fm/alpha/inner/'.
    self key: Key enter.
    self settle.
    (self expect: app dir) to equal: '/fm/alpha/inner'.
    (self expect: app location layoutSize value) to equal: 0
  ]
  testNotAFolder [
    app go: '/fm/notes.txt'.
    (self expect: app dir) to equal: '/fm'.
    (self expect: (self shows: 'not a folder')) to beTrue
  ]
  testRefreshAfterAJob [
    | m job |
    m := IoManager new.
    app watchJobs: m.
    job := m submit: (IoMkdirJob path: '/fm/gamma').
    m waitFor: job.
    [m isIdle] whileFalse: [(Delay forMilliseconds: 1) wait].
    self settle.
    (self expect: (self names includes: 'gamma')) to beTrue
  ]
  "a change made outside, seen by the folder's watcher (polling here: no helper in the harness)"
  testRefreshAfterAnOutsideChange [
    | t |
    app watchSource: (PollFileEvents every: 50).
    Fs mkdir: '/fm/delta'.
    "as a real file system does when an entry is added (MemFs only stamps the new entry)"
    Fs touch: '/fm'.
    t := Delay clock.
    [(self names includes: 'delta') or: [Delay clock - t > 2000000]] whileFalse: [(Delay forMilliseconds: 5) wait].
    self settle.
    (self expect: (self names includes: 'delta')) to beTrue
  ]
  testDropDirectoryIsTheShownFolder [ (self expect: app dropDirectory) to equal: '/fm' ]
  "a huge folder: the listing comes in chunks from a process at a lower priority, so the application
   answers keys while it fills; leaving the folder cancels it"
  testHugeFolderStaysResponsive [
    "measured: 0.5 s of virtual time (the listing is left after its first chunk); under the variant
     ST_GC_VERIFY=1 ST_GC_YOUNG=65536 more than 5 s, already before step 7. What is checked is that
     the view answers before the end of the listing (its size), not a duration"
    <timeout: 30000>
    | old |
    Fs mkdir: '/fm/huge'.
    MemFsControl populate: '/fm/huge' count: 100000.
    "the test plays the application's process (priority 5, above the listing's 4)"
    old := Processor activeProcess priority.
    Processor activeProcess priority: 5.
    [self hugeFolder] ensure: [Processor activeProcess priority: old. MemFsControl unpopulate: '/fm/huge' count: 100000]
  ]
  hugeFolder [
    | l |
    app go: '/fm/huge'.
    l := app listing.
    [app content entries size > 0] whileFalse: [(Delay forMilliseconds: 1) wait].
    (self expect: app isLoaded) to beFalse.
    (self expect: app content entries size < 100000) to beTrue.
    self key: Key down.
    (self expect: app content cursor) to equal: 2.
    (self expect: (self shows: '(listing…)')) to beTrue.
    self go: '/fm'.
    (self expect: l isCancelled) to beTrue.
    (self expect: self names size) to equal: 5
  ]
  testTenThousandEntries [
    <timeout: 20000>
    "measured: 7.1 s of virtual time (listing, sort and the drawings)"
    Fs mkdir: '/fm/many'.
    MemFsControl populate: '/fm/many' count: 10000.
    self go: '/fm/many'.
    (self expect: app content entries size) to equal: 10000.
    (self expect: app content entries first label) to equal: 'f0000001'.
    (self expect: app content entries last label) to equal: 'f0010000'.
    self key: Key end.
    (self expect: (self shows: 'f0010000')) to beTrue.
    (self expect: (self shows: '10000 items')) to beTrue.
    MemFsControl unpopulate: '/fm/many' count: 10000
  ]
  testBookmarkThisFolder [
    | home |
    home := Platform current preferencesDirectory.
    home isNil ifTrue: [^self].
    (Fs exists: (Fs dirname: home)) ifFalse: [Fs mkdir: (Fs dirname: home)].
    self go: '/fm/alpha'.
    app bookmarkFolder.
    (self expect: (app places anySatisfy: [:p | p first = '/fm/alpha'])) to beTrue.
    (self expect: (Fs read: app settingsPath)) to equal: '# file manager settings
bookmark file:///fm/alpha alpha
'.
    Fs unlink: app settingsPath
  ]
]

"The places files: bounds, escapes, errors"
TestCase subclass: FilePlacesFileTest [
  nl [ ^String with: (Character value: 10) ]
  testGtkBookmarks [
    | r |
    r := FilePlacesFile parseBookmarks: 'file:///home/u/Mes%20Docs Docs' , self nl , 'sftp://host/x' , self nl , 'file:///tmp' , self nl.
    (self expect: r size) to equal: 2.
    (self expect: r first) to equal: #('/home/u/Mes Docs' 'Docs').
    (self expect: r last) to equal: #('/tmp' 'tmp')
  ]
  testUriRoundTrip [
    | p |
    p := '/a b/é%#'.
    (self expect: (FilePlacesFile uriOfPath: p)) to equal: 'file:///a%20b/%C3%A9%25%23'.
    (self expect: (FilePlacesFile pathOfUri: (FilePlacesFile uriOfPath: p))) to equal: p
  ]
  testSettingsRoundTrip [
    | text r |
    text := '# file manager settings' , self nl , 'bookmark file:///p/q%20r Q R' , self nl , 'view icons -size file:///p' , self nl.
    r := FilePlacesFile parseSettings: text.
    (self expect: r first first) to equal: #('/p/q r' 'Q R').
    (self expect: (r last at: '/p')) to equal: #(#icons #size true).
    (self expect: (FilePlacesFile printBookmarks: r first views: r last)) to equal: text
  ]
  "each malformed input raises FilePlacesError, and nothing else"
  malformed [
    ^{'file:///a%2' . 'file:///a%zz' . 'file://relative' . 'file:///a%00b' .
      'bookmark sftp://h/x' . 'view tree name file:///a' . 'view icons colour file:///a' . 'what file:///a'.
      String new: 70000 withAll: $a.
      String new: 5000 withAll: $a.
      (String new: 600 withAll: (Character value: 10))}
  ]
  testMalformedSettings [
    (self malformed copyFrom: 5 to: self malformed size) do: [:t |
      (self expect: [FilePlacesFile parseSettings: t]) to raise: FilePlacesError].
    (self malformed copyFrom: 1 to: 4) do: [:t |
      (self expect: [FilePlacesFile parseSettings: 'bookmark ' , t]) to raise: FilePlacesError.
      (self expect: [FilePlacesFile parseBookmarks: t]) to raise: FilePlacesError].
    (self expect: [FilePlacesFile parseSettings: 42]) to raise: FilePlacesError
  ]
]

"In a light vat (its placement), the places are only what its FileAccess covers, and listing a
 granted folder needs nothing it was not given"
TestCase subclass: FileManagerVatTest [
  testPlacesOfALightVat [
    "measured: 0.1 s of virtual time"
    | v done places refusals dir home polling |
    Processor timeSlice: 0.
    MemFsControl reset.
    home := Fs expand: '~'.
    (home notEmpty and: [home first = $/]) ifFalse: [^self].
    (Fs exists: home) ifFalse: [Fs mkdir: home].
    (Fs exists: home , '/fmv') ifFalse: [Fs mkdir: home , '/fmv'].
    Fs write: home , '/fmv/x' with: 'x'.
    v := Vat forHostCode: 'Files'.
    done := Semaphore new.
    refusals := FileAccess refusalsDuring: [| p |
      p := v newProcess: [| desktop app |
        [desktop := Desktop on: (Screen width: 90 height: 20).
         app := FileManager new.
         app attachTo: desktop.
         app start.
         app go: home , '/fmv'.
         [app isLoaded] whileFalse: [(Delay forMilliseconds: 1) wait].
         places := app places collect: [:x | x first].
         dir := app content entries collect: [:e | e label].
         app go: '/'.
         app listing isNil ifFalse: [app listing cancel].
         polling := app watcher isPolling.
         app watcher stop] ensure: [done signal]].
      p environment at: #fileAccess put: FileManager newAppAccess.
      p resume.
      done wait].
    (self expect: dir asArray) to equal: #('x').
    (self expect: places asArray) to equal: {home}.
    "a light vat that may not run programs polls (the helper is not even looked for)"
    (self expect: polling) to beTrue.
    "'/' is not granted: refused by the application itself, before any system call"
    (self expect: refusals) to beEmpty.
    Fs unlink: home , '/fmv/x'. Fs rmdir: home , '/fmv'
  ]
]

"Native paint of each view mode and of the places pane, in both themes: an incremental paint
 equals a full repaint"
TestCase subclass: FileManagerNativeTest [
  | device desktop app |
  variants [ ^#(#platine #nuit) ]
  setUpFor: variant [
    Processor timeSlice: 0.
    MemFsControl reset.
    (Fs lexists: '/fn') ifFalse: [Fs mkdir: '/fn'. Fs mkdir: '/fn/dir'. Fs write: '/fn/a.txt' with: 'abc'].
    device := NativeCellDevice on: DisplaySession simulated settings: (UiSettings new variant: variant; yourself).
    device openTitle: 'files' columns: 70 rows: 16.
    desktop := Desktop on: (Screen width: 70 height: 16).
    desktop device: device.
    app := desktop launch: FileManager.
    app go: '/fn'.
    [app isLoaded] whileFalse: [(Delay forMilliseconds: 1) wait].
    "the first frame lays the window out: the oracle starts from a painted desktop"
    self fullRepaintChecksum
  ]
  tearDown [
    (app notNil and: [app watcher notNil]) ifTrue: [app watcher stop].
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
  testModesPaint: variant [
    <data: #variants>
    <timeout: 90000>
    "measured: 35 s (platine) and 27 s (nuit) of virtual time after the set-up, mostly checksums of the
     form in Smalltalk"
    | sums |
    self setUpFor: variant.
    sums := #(#details #list #icons) collect: [:m | app mode: m. self checkPaint].
    (self expect: sums asSet size) to equal: 3.
    "the places pane focused"
    app mainWindow focusView: app placesView.
    self checkPaint.
    (self expect: device session remoteChecksum) to equal: (DisplaySimulator checksumOf: device painter form)
  ]
]
