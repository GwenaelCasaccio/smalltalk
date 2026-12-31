"Kernel: file operations as jobs of the I/O manager (epic #573, step 4): copy, move, delete, trash,
 make directory, rename and scan, on any number of sources and whole trees. A tree job prescans its
 sources (totals for the progress, one READDIR_STAT per directory, checkpointed), then works item by
 item with a checkpoint before each one. Symbolic links are never followed. Conflicts and errors
 become IoQuestions answered by an observer or by the job's policy; each finished job leaves an
 IoUndoRecord that the IoUndoManager turns back into a job. Docs: docs/files.md, journal
 docs/journal/fichiers.md."

"A job failed on a file error that nobody chose to skip or retry: the FileError's code, an IoError
 (a tree job's own error handlers catch only FileError, so the failure goes straight to the job)"
IoError subclass: IoFileFailure [
  | code path |
  IoFileFailure class >> code: c path: p text: aString [ ^self new setCode: c path: p; signal: aString ]
  setCode: c path: p [ code := c. path := p ]
  code [ ^code ]
  path [ ^path ]
]

"Subject of an #error question: the path, the FileError, its code"
Object subclass: IoErrorReport [
  | path error |
  IoErrorReport class >> path: aPath error: aFileError [ ^self new setPath: aPath error: aFileError ]
  setPath: aPath error: aFileError [ path := aPath. error := aFileError ]
  path [ ^path ]
  error [ ^error ]
  code [ ^error code ]
  description [ ^error messageText ifNil: [error description] ]
  printOn: aStream [ aStream nextPutAll: 'an IoErrorReport('; nextPutAll: path; nextPutAll: ' '; print: self code; nextPut: $) ]
]

"Subject of a #conflict question: the source item and the existing target item (kind, size, date),
 a free name proposed for #rename (the UI may change it with newName:) and the choice made"
Object subclass: IoConflict [
  | source sourceFields target targetFields newName choice |
  IoConflict class >> source: s fields: f target: t fields: g newName: aName [ ^self new setSource: s fields: f target: t fields: g newName: aName ]
  setSource: s fields: f target: t fields: g newName: aName [ source := s. sourceFields := f. target := t. targetFields := g. newName := aName ]
  kindOf: f [ (f at: 2) = 1 ifTrue: [^#directory]. (f at: 2) = 2 ifTrue: [^#link]. ^#file ]
  source [ ^source ]
  target [ ^target ]
  sourceKind [ ^self kindOf: sourceFields ]
  targetKind [ ^self kindOf: targetFields ]
  sourceSize [ ^sourceFields at: 5 ]
  targetSize [ ^targetFields at: 5 ]
  sourceModified [ ^sourceFields at: 6 ]
  targetModified [ ^targetFields at: 6 ]
  "#directories (merge possible), #files, or #kinds (a directory against something else)"
  conflictClass [
    | sd td |
    sd := (sourceFields at: 2) = 1. td := (targetFields at: 2) = 1.
    (sd and: [td]) ifTrue: [^#directories].
    (sd or: [td]) ifTrue: [^#kinds].
    ^#files
  ]
  choices [ ^self conflictClass == #directories ifTrue: [#(#merge #skip #rename #cancel)] ifFalse: [#(#replace #skip #rename #cancel)] ]
  "the name (in the target's directory) used by #rename"
  newName [ ^newName ]
  newName: aString [
    (aString isEmpty or: [(aString includes: $/) or: [aString = '.' or: [aString = '..']]]) ifTrue: [^IoError new signal: 'not a file name: ' , aString printString].
    newName := aString
  ]
  choice [ ^choice ]
  choice: aSymbol [ choice := aSymbol ]
  printOn: aStream [ aStream nextPutAll: 'an IoConflict('; nextPutAll: source; nextPutAll: ' -> '; nextPutAll: target; nextPut: $) ]
]

"Totals of a tree: bytes of the files, counts of files, directories and links, the largest files
 (at most `largestLimit`, biggest first) and the directories that could not be read"
Object subclass: IoScanResult [
  | bytes files directories links largest unreadable |
  IoScanResult class >> new [ ^self basicNew initScan ]
  IoScanResult class >> largestLimit [ ^10 ]
  initScan [ bytes := 0. files := 0. directories := 0. links := 0. largest := OrderedCollection new. unreadable := OrderedCollection new ]
  bytes [ ^bytes ]
  files [ ^files ]
  directories [ ^directories ]
  links [ ^links ]
  "files, directories and links"
  items [ ^files + directories + links ]
  "path -> size, biggest first"
  largest [ ^largest asArray ]
  unreadable [ ^unreadable asArray ]
  addUnreadable: aPath [ unreadable size < 100 ifTrue: [unreadable add: aPath] ]
  "one item of a tree, f its stat fields (Fs statFieldsIn:at:named:)"
  add: aPath fields: f [
    | k |
    k := f at: 2.
    k = 1 ifTrue: [^directories := directories + 1].
    k = 2 ifTrue: [^links := links + 1].
    files := files + 1.
    bytes := bytes + (f at: 5).
    self noteLarge: aPath size: (f at: 5)
  ]
  noteLarge: aPath size: n [
    | i |
    (largest size < IoScanResult largestLimit or: [n > largest last value]) ifFalse: [^self].
    i := largest size + 1.
    [i > 1 and: [(largest at: i - 1) value < n]] whileTrue: [i := i - 1].
    largest add: aPath -> n beforeIndex: i.
    largest size > IoScanResult largestLimit ifTrue: [largest removeLast]
  ]
  addAll: aScanResult [
    bytes := bytes + aScanResult bytes. files := files + aScanResult files.
    directories := directories + aScanResult directories. links := links + aScanResult links.
    aScanResult largest do: [:a | self noteLarge: a key size: a value].
    aScanResult unreadable do: [:p | self addUnreadable: p]
  ]
  printOn: aStream [
    aStream nextPutAll: 'an IoScanResult('; print: bytes; nextPutAll: ' bytes, '; print: files; nextPutAll: ' files, ';
      print: directories; nextPutAll: ' directories, '; print: links; nextPutAll: ' links)'
  ]
]

"A job on trees of files. run = prepare (the pairs source -> target), prescan (totals, streamed:
 only the listings of the directories on the current path are held), then work. Errors of a step go
 through attempt:path:ifSkipped:, conflicts through resolve:fields:target:fields:. Subclasses
 implement work (and prepare when they have targets)."
IoJob subclass: IoTreeJob [
  | sources pairs totals scan skipped skippedCodes conflictAnswers undoItems retries |
  IoTreeJob class >> new [ ^super new initTree ]
  IoTreeJob class >> sources: aCollection [ ^self new sources: aCollection ]
  "a failing step is retried at most this many times by the #retry policy (answers are not bounded)"
  IoTreeJob class >> retryLimit [ ^3 ]
  "a checkpoint every this many entries of a directory listing"
  IoTreeJob class >> entriesPerCheckpoint [ ^256 ]
  initTree [
    sources := #(). pairs := OrderedCollection new. totals := Dictionary new. scan := IoScanResult new.
    skipped := OrderedCollection new. skippedCodes := Set new. conflictAnswers := Dictionary new.
    undoItems := OrderedCollection new
  ]
  sources [ ^sources ]
  sources: aCollection [ sources := (aCollection collect: [:p | Fs absolute: p]) asArray ]
  "source -> target, made by prepare"
  pairs [ ^pairs asArray ]
  "IoScanResult of every source together (after the prescan)"
  scan [ ^scan ]
  "errors skipped by an answer or a policy (IoErrorReport)"
  skipped [ ^skipped asArray ]
  defaultTitle [
    | n |
    n := sources size = 1 ifTrue: [Fs basename: sources first] ifFalse: [sources size printString , ' items'].
    ^self verb , ' ' , n
  ]
  verb [ ^'Process' ]
  run [
    self prepare.
    self prescan.
    self work.
    result isNil ifTrue: [result := self pairs]
  ]
  prepare [ pairs := (sources collect: [:s | s -> nil]) asOrderedCollection ]
  work [ ^self subclassResponsibility ]

  "--- stat and listings (links never followed)"
  "stat fields of aPath itself (a link is a link), Fs statFieldsIn:at:named: layout"
  stat: aPath [ ^Fs statFieldsIn: (self data: 72 a: aPath b: nil) at: 1 named: false ]
  "stat fields, or nil when nothing is there (a dangling link is there)"
  lstatOrNil: aPath [ (self sys: 16 a: aPath b: nil) < 0 ifTrue: [^nil]. ^self stat: aPath ]
  exists: aPath [ ^(self sys: 16 a: aPath b: nil) >= 0 ]
  listing: aDir [ ^self data: 73 a: aDir b: nil ]
  "each entry of a listing: aBlock value: name value: fields; a checkpoint every few entries"
  entriesIn: raw do: aBlock [
    | i f n |
    i := 1. n := 0.
    [(f := Fs statFieldsIn: raw at: i named: true) notNil] whileTrue: [
      i := f at: 10.
      n := n + 1.
      n \\ IoTreeJob entriesPerCheckpoint = 0 ifTrue: [self checkpoint].
      aBlock value: (f at: 1) value: f]
  ]
  isDir: f [ ^(f at: 2) = 1 ]

  "--- prescan: totals per source and together, checkpointed per directory"
  prescan [
    progress currentItem: nil.
    pairs do: [:p | | r f |
      r := IoScanResult new.
      f := self attempt: [self stat: p key] path: p key ifSkipped: [nil].
      f isNil ifFalse: [self scanTree: p key fields: f into: r].
      totals at: p key put: r.
      scan addAll: r].
    progress itemsTotal: scan items; bytesTotal: scan bytes
  ]
  scanTree: aPath fields: f into: r [
    | raw |
    r add: aPath fields: f.
    (self isDir: f) ifFalse: [^self].
    self checkpoint.
    raw := [self listing: aPath] on: FileError do: [:e | r addUnreadable: aPath. e return: nil].
    raw isNil ifTrue: [^self].
    self entriesIn: raw do: [:n :g | self scanTree: (Fs join: aPath with: n) fields: g into: r]
  ]
  totalsOf: aSource [ ^totals at: aSource ifAbsent: [IoScanResult new] ]

  "--- errors"
  "evaluates aBlock; a FileError becomes a decision: retry (aBlock again), skip (answers skipBlock
   value, the error is kept in skipped), fail (IoFileFailure: the job fails), cancel"
  attempt: aBlock path: aPath ifSkipped: skipBlock [
    | tries |
    tries := 0.
    [| err r d |
     err := nil.
     r := aBlock on: FileError do: [:e | err := e. e return: nil].
     err isNil ifTrue: [^r].
     tries := tries + 1.
     d := self decide: err path: aPath tries: tries.
     d == #skip ifTrue: [skipped add: (IoErrorReport path: aPath error: err). ^skipBlock value].
     d == #retry ifFalse: [^IoFileFailure code: err code path: aPath text: err messageText]] repeat
  ]
  "#retry, #skip or #fail for err (the job's policy, a code skipped before, or an answer)"
  decide: err path: aPath tries: n [
    | q a |
    (skippedCodes includes: err code) ifTrue: [^#skip].
    onError == #skip ifTrue: [^#skip].
    onError == #retry ifTrue: [^n <= IoTreeJob retryLimit ifTrue: [#retry] ifFalse: [#fail]].
    (onError == #ask and: [self hasAnswerer]) ifFalse: [^#fail].
    q := IoQuestion job: self kind: #error subject: (IoErrorReport path: aPath error: err) choices: #(#retry #skip #skipAll #cancel).
    a := self waitForAnswer: q.
    a == #skipAll ifTrue: [skippedCodes add: err code. ^#skip].
    (q applyToAll and: [a == #skip]) ifTrue: [onError := #skip].
    ^a
  ]
  "the error of a step that is not a FileError of the system (target inside its source…)"
  fileError: code path: aPath [ ^[FileError code: code path: aPath] on: FileError do: [:e | e return: e] ]
  "checks a condition as a step: aBlock answers an errno (0 = fine)"
  check: aBlock path: aPath ifSkipped: skipBlock [
    ^self attempt: [| c | c := aBlock value. c = 0 ifFalse: [FileError code: c path: aPath]. true] path: aPath ifSkipped: skipBlock
  ]

  "--- conflicts"
  "an existing target: the IoConflict with its choice (#replace #merge #skip #rename); #rename
   leaves the new name in newName. The job's policy answers unless it is #ask; a directory against
   a file is always asked (a #replace policy does not cover it); an answer to all covers the
   conflicts of the same class (directories, files, kinds)."
  resolve: src fields: f target: dst fields: g [
    | c cls a q |
    c := IoConflict source: src fields: f target: dst fields: g newName: (self freeNameFor: dst).
    cls := c conflictClass.
    a := conflictAnswers at: cls ifAbsent: [nil].
    a isNil ifTrue: [
      onConflict == #ask ifFalse: [
        (onConflict == #replace and: [cls == #directories]) ifTrue: [a := #merge].
        (a isNil and: [(c choices includes: onConflict) and: [cls ~~ #kinds or: [onConflict ~~ #replace]]]) ifTrue: [a := onConflict]]].
    a isNil ifTrue: [
      q := IoQuestion job: self kind: #conflict subject: c choices: c choices.
      a := self waitForAnswer: q.
      q applyToAll ifTrue: [conflictAnswers at: cls put: a]].
    c choice: a.
    ^c
  ]
  "a free name next to aPath: name, then « name 2.ext », « name 3.ext »…"
  freeNameFor: aPath [
    | dir |
    dir := Fs dirname: aPath.
    ^IoJob freeName: (Fs basename: aPath) taken: [:n | self exists: (Fs join: dir with: n)]
  ]

  "--- steps shared by copy, move and trash"
  "copies the item src (fields f) to dst, a tree with its contents; conflicts with an existing dst
   are resolved; created items are recorded for undo (when record is true)"
  copyItem: src fields: f to: dst record: record [
    | target existing c |
    self startItem: src.
    target := dst.
    existing := self lstatOrNil: target.
    existing isNil ifFalse: [
      c := self resolve: src fields: f target: target fields: existing.
      c choice == #skip ifTrue: [^self skipItem: src fields: f].
      c choice == #rename ifTrue: [target := Fs join: (Fs dirname: target) with: c newName. existing := nil].
      c choice == #merge ifTrue: [^self copyChildrenOf: src fields: f into: target record: record].
      c choice == #replace ifTrue: [
        ((self isDir: existing) or: [(self isDir: f) or: [(f at: 2) = 2 or: [(existing at: 2) = 2]]])
          ifTrue: [(self removeTree: target fields: existing) ifFalse: [^self]. existing := nil]]].
    (self copyOne: src fields: f to: target) ifFalse: [^self].
    (record and: [existing isNil]) ifTrue: [self recordCreated: target].
    (self isDir: f) ifTrue: [
      self copyChildrenOf: src fields: f into: target record: false.
      self attempt: [self call: 24 a: target b: ((f at: 7) bitAnd: 8r7777) printString] path: target ifSkipped: [nil]]
  ]
  "one item without its contents (a directory is made): false if skipped"
  copyOne: src fields: f to: target [
    (f at: 2) = 1 ifTrue: [^self attempt: [self call: 7 a: target b: nil. progress addItems: 1. true] path: target ifSkipped: [false]].
    (f at: 2) = 2 ifTrue: [^self attempt: [self call: 26 a: (f at: 9) b: target. progress addItems: 1. true] path: target ifSkipped: [false]].
    ^self attempt: [self copyFile: src to: target size: (f at: 5) mode: (f at: 7). progress addItems: 1. true]
      path: src ifSkipped: [progress addItems: 1. false]
  ]
  copyChildrenOf: src fields: f into: dst record: record [
    | raw |
    raw := self attempt: [self listing: src] path: src ifSkipped: [nil].
    raw isNil ifTrue: [^self].
    self entriesIn: raw do: [:n :g | self copyItem: (Fs join: src with: n) fields: g to: (Fs join: dst with: n) record: record]
  ]
  "moves src to dst: RENAME, or across volumes (EXDEV) a copy then the removal of each source item
   once its copy is complete and synced. Conflicts resolved; moves recorded for undo."
  moveItem: src fields: f to: dst record: record [
    | target existing c r |
    self startItem: src.
    target := dst.
    target = src ifTrue: [^self skipItem: src fields: f].
    existing := self lstatOrNil: target.
    existing isNil ifFalse: [
      c := self resolve: src fields: f target: target fields: existing.
      c choice == #skip ifTrue: [^self skipItem: src fields: f].
      c choice == #rename ifTrue: [target := Fs join: (Fs dirname: target) with: c newName].
      c choice == #merge ifTrue: [^self moveChildrenOf: src fields: f into: target record: record].
      (c choice == #replace and: [(self isDir: existing) or: [self isDir: f]])
        ifTrue: [(self removeTree: target fields: existing) ifFalse: [^self]]].
    r := self attempt: [| s |
        s := self sys: 10 a: src b: target.
        (s < 0 and: [s ~= -18]) ifTrue: [FileError code: 0 - s path: src].
        s]
      path: src ifSkipped: [nil].
    r isNil ifTrue: [^self skipItem: src fields: f].
    r = -18
      ifTrue: [(self crossMove: src fields: f to: target) ifFalse: [^self]]
      ifFalse: [self addDone: src fields: f].
    record ifTrue: [self recordMoved: src to: target]
  ]
  moveChildrenOf: src fields: f into: dst record: record [
    | raw |
    raw := self attempt: [self listing: src] path: src ifSkipped: [nil].
    raw isNil ifTrue: [^self].
    self entriesIn: raw do: [:n :g | self moveItem: (Fs join: src with: n) fields: g to: (Fs join: dst with: n) record: record].
    "the source directory goes if everything left it"
    (self sys: 9 a: src b: nil) >= 0 ifTrue: [progress addItems: 1]
  ]
  "a move across volumes: copy, then remove each source item after its copy; true if all moved"
  crossMove: src fields: f to: dst [
    | raw all |
    (self copyOne: src fields: f to: dst) ifFalse: [^false].
    (self isDir: f) ifFalse: [^self attempt: [self call: 8 a: src b: nil. true] path: src ifSkipped: [false]].
    all := true.
    raw := self attempt: [self listing: src] path: src ifSkipped: [nil].
    raw isNil ifTrue: [^false].
    self entriesIn: raw do: [:n :g |
      self startItem: (Fs join: src with: n).
      (self crossMove: (Fs join: src with: n) fields: g to: (Fs join: dst with: n)) ifFalse: [all := false]].
    self attempt: [self call: 24 a: dst b: ((f at: 7) bitAnd: 8r7777) printString] path: dst ifSkipped: [nil].
    all ifFalse: [^false].
    ^self attempt: [self call: 9 a: src b: nil. true] path: src ifSkipped: [false]
  ]
  "removes a tree for good, depth first, a checkpoint per item; true if everything went"
  removeTree: aPath fields: f [
    | raw all |
    self startItem: aPath.
    (self isDir: f) ifFalse: [^self attempt: [self call: 8 a: aPath b: nil. true] path: aPath ifSkipped: [false]].
    raw := self attempt: [self listing: aPath] path: aPath ifSkipped: [nil].
    raw isNil ifTrue: [^false].
    all := true.
    self entriesIn: raw do: [:n :g | (self removeTree: (Fs join: aPath with: n) fields: g) ifFalse: [all := false]].
    all ifFalse: [^false].
    ^self attempt: [self call: 9 a: aPath b: nil. true] path: aPath ifSkipped: [false]
  ]
  "the next item: its event, then a checkpoint (pause and cancel take effect between items)"
  startItem: aPath [
    progress currentItem: aPath.
    self notify: #item.
    self checkpoint
  ]
  "an item skipped whole (a conflict): counted as done"
  skipItem: aPath fields: f [ self addDone: aPath fields: f ]
  "an item handled whole (renamed, skipped): its prescan totals when it is a source, else itself"
  addDone: aPath fields: f [
    | t |
    t := totals at: aPath ifAbsent: [nil].
    t isNil ifTrue: [progress addItems: 1. (f at: 2) = 0 ifTrue: [progress addBytes: (f at: 5)]. ^self].
    progress addItems: t items; addBytes: t bytes
  ]

  "--- undo"
  recordCreated: aPath [ undoItems add: (IoUndoItem action: #created path: aPath stamp: (self stampOf: aPath)) ]
  recordMoved: src to: dst [ undoItems add: (IoUndoItem action: #moved path: dst stamp: (self stampOf: dst) original: src) ]
  "what identifies an item for undo: {kind. size. mtime} (nil if it is not there)"
  stampOf: aPath [ | f | f := [self lstatOrNil: aPath] on: FileError do: [:e | e return: nil]. ^f isNil ifTrue: [nil] ifFalse: [IoUndoItem stampFrom: f] ]
  undoItems [ ^undoItems asArray ]
  "the record of what this job did that can be undone, or nil"
  undoRecord [
    | k |
    undoItems isEmpty ifTrue: [^nil].
    k := self undoKind.
    k isNil ifTrue: [^nil].
    ^IoUndoRecord kind: k title: self title items: undoItems asArray
  ]
  undoKind [ ^nil ]
]

"Copy of files and trees (IoCopyJob from: a to: b like cp: b may be a directory to copy into;
 sources: … into: dir). The free space of the target's volume is checked after the prescan."
IoTreeJob subclass: IoCopyJob [
  | target into |
  IoCopyJob class >> from: aSource to: aTarget [ ^(self sources: {aSource}) setTarget: aTarget into: nil ]
  IoCopyJob class >> sources: aCollection into: aDirectory [ ^(self sources: aCollection) setTarget: aDirectory into: true ]
  setTarget: aPath into: aBoolean [ target := Fs absolute: aPath. into := aBoolean ]
  verb [ ^'Copy' ]
  undoKind [ ^#copy ]
  "copying into: a directory, or onto: one path (from:to: decides by what is there)"
  prepare [
    | intoDir |
    intoDir := into ifNil: [(self sys: 3 a: target b: nil) = 1].
    pairs := (sources collect: [:s | | d |
      d := intoDir ifTrue: [Fs join: target with: (Fs basename: s)] ifFalse: [target].
      d = s ifTrue: [d := self targetOntoItself: d].
      s -> d]) asOrderedCollection
  ]
  "a copy onto itself gets a free name (as the file managers do)"
  targetOntoItself: aPath [ ^Fs join: (Fs dirname: aPath) with: (self freeNameFor: aPath) ]
  prescan [
    super prescan.
    self checkSpace
  ]
  "not enough free space for the bytes to copy: an error (retry checks again, skip goes on anyway)"
  checkSpace [
    | free probe d |
    probe := (self exists: target) ifTrue: [target] ifFalse: [Fs dirname: target].
    [| r |
     r := self sys: 29 a: probe b: nil.
     r < 0 ifTrue: [^self].
     free := Fs disk: probe.
     free value >= scan bytes ifTrue: [^self].
     d := self decide: (self fileError: 28 path: target) path: target tries: 1.
     d == #fail ifTrue: [^IoFileFailure code: 28 path: target text: (FileError describe: 28)].
     "skip: go on and meet ENOSPC if it comes"
     d == #retry] whileTrue
  ]
  work [
    pairs do: [:p | | f |
      "a directory copied into itself"
      ((p value startsWith: p key , '/') or: [p value = p key])
        ifTrue: [self check: [22] path: p key ifSkipped: [nil]]
        ifFalse: [
          f := self attempt: [self stat: p key] path: p key ifSkipped: [nil].
          f isNil ifFalse: [self copyItem: p key fields: f to: p value record: true]]]
  ]
]

"Move of files and trees: RENAME first; across volumes a copy then the removal of each source
 item after its copy is complete and synced (a source is never removed before)"
IoCopyJob subclass: IoMoveJob [
  verb [ ^'Move' ]
  undoKind [ ^#move ]
  "a move onto itself does nothing"
  targetOntoItself: aPath [ ^aPath ]
  checkSpace [ ]
  work [
    pairs do: [:p | | f |
      (p value startsWith: p key , '/')
        ifTrue: [self check: [22] path: p key ifSkipped: [nil]]
        ifFalse: [
          f := self attempt: [self stat: p key] path: p key ifSkipped: [nil].
          f isNil ifFalse: [self moveItem: p key fields: f to: p value record: true]]]
  ]
]

"Rename of one item in its directory"
IoMoveJob subclass: IoRenameJob [
  IoRenameJob class >> path: aPath to: aName [
    ((aName includes: $/) or: [aName isEmpty or: [aName = '.' or: [aName = '..']]]) ifTrue: [^IoError new signal: 'not a file name: ' , aName printString].
    ^self from: aPath to: (Fs join: (Fs dirname: (Fs absolute: aPath)) with: aName)
  ]
  verb [ ^'Rename' ]
  undoKind [ ^#rename ]
  prepare [ pairs := OrderedCollection with: sources first -> target ]
]

"Removal for good, depth first, a checkpoint per item; not undoable"
IoTreeJob subclass: IoDeleteJob [
  verb [ ^'Delete' ]
  work [
    pairs do: [:p | | f |
      f := self attempt: [self stat: p key] path: p key ifSkipped: [nil].
      f isNil ifFalse: [self deleteItem: p key fields: f]]
  ]
  deleteItem: aPath fields: f [
    | raw |
    self startItem: aPath.
    (self isDir: f) ifFalse: [^self attempt: [self call: 8 a: aPath b: nil. progress addItems: 1] path: aPath ifSkipped: [progress addItems: 1]].
    raw := self attempt: [self listing: aPath] path: aPath ifSkipped: [nil].
    raw isNil ifTrue: [^self].
    self entriesIn: raw do: [:n :g | self deleteItem: (Fs join: aPath with: n) fields: g].
    self attempt: [self call: 9 a: aPath b: nil. progress addItems: 1] path: aPath ifSkipped: [nil]
  ]
]

"Move to the trash, item by item through Trash (freedesktop or macOS), the move itself done by the
 job (across volumes: chunked and cancellable). Result: the TrashItems."
IoTreeJob subclass: IoTrashJob [
  | items |
  verb [ ^'Trash' ]
  undoKind [ ^#trash ]
  items [ ^items ]
  work [
    items := OrderedCollection new.
    pairs do: [:p | | f item |
      f := self attempt: [self stat: p key] path: p key ifSkipped: [nil].
      f isNil ifFalse: [
        self startItem: p key.
        item := self attempt: [Trash put: p key mover: [:from :to | self trashMove: from fields: f to: to]] path: p key ifSkipped: [nil].
        item isNil ifFalse: [
          items add: item.
          undoItems add: (IoUndoItem action: #trashed path: item trashPath stamp: (self stampOf: item trashPath) original: item)]]].
    result := items asArray
  ]
  trashMove: from fields: f to: to [
    | s |
    s := self sys: 10 a: from b: to.
    s >= 0 ifTrue: [^self addDone: from fields: f].
    s = -18 ifFalse: [^FileError code: 0 - s path: from].
    (self crossMove: from fields: f to: to) ifFalse: [FileError code: 5 path: from]
  ]
]

"Making a directory (its parents too with parents: true)"
IoTreeJob subclass: IoMkdirJob [
  | parents |
  IoMkdirJob class >> path: aPath [ ^self sources: {aPath} ]
  verb [ ^'New folder' ]
  undoKind [ ^#mkdir ]
  parents: aBoolean [ parents := aBoolean ]
  prescan [ progress itemsTotal: 1 ]
  work [
    | p made |
    p := sources first.
    self startItem: p.
    made := OrderedCollection new.
    parents == true ifTrue: [| q |
      q := Fs dirname: p.
      [q ~= '/' and: [(self exists: q) not]] whileTrue: [made addFirst: q. q := Fs dirname: q]].
    made add: p.
    made do: [:d | (self attempt: [self call: 7 a: d b: nil. true] path: d ifSkipped: [false]) ifTrue: [self recordCreated: d]].
    progress addItems: 1.
    result := p
  ]
]

"Making an empty file (never over an existing one: EEXIST); undone by removing it while it is
 still empty and unchanged"
IoTreeJob subclass: IoNewFileJob [
  IoNewFileJob class >> path: aPath [ ^self sources: {aPath} ]
  verb [ ^'New file' ]
  undoKind [ ^#newfile ]
  prescan [ progress itemsTotal: 1 ]
  work [
    | p |
    p := sources first.
    self startItem: p.
    (self attempt: [
        (self exists: p) ifTrue: [FileError code: 17 path: p].
        self call: 12 a: p b: ''.
        true] path: p ifSkipped: [false])
      ifTrue: [self recordCreated: p].
    progress addItems: 1.
    result := p
  ]
]

"Trashed items back where they were (the inverse of a trash job): a move from the trash, with the
 usual conflicts when something is there (replace, skip, keep both, merge folders); the folder is
 made when it is gone; the description is forgotten once the item left the trash. An item of
 unknown origin is an EINVAL error. Not undoable (trash it again)."
IoTreeJob subclass: IoRestoreJob [
  | items |
  IoRestoreJob class >> items: trashItems [ ^(self sources: (trashItems collect: [:i | i trashPath])) setItems: trashItems ]
  setItems: anArray [ items := anArray asArray ]
  items [ ^items ]
  verb [ ^'Restore' ]
  prescan [ progress itemsTotal: items size ]
  work [
    items do: [:i | | f |
      i path isNil
        ifTrue: [self check: [22] path: i trashPath ifSkipped: [nil]]
        ifFalse: [
          f := self attempt: [self stat: i trashPath] path: i trashPath ifSkipped: [nil].
          f isNil ifFalse: [
            self makeParentsOf: i path.
            self moveItem: i trashPath fields: f to: i path record: false.
            (self exists: i trashPath) ifFalse: [Trash forget: i]]]].
    result := items
  ]
  makeParentsOf: aPath [
    | made q |
    made := OrderedCollection new.
    q := Fs dirname: aPath.
    [q ~= '/' and: [(self exists: q) not]] whileTrue: [made addFirst: q. q := Fs dirname: q].
    made do: [:d | self attempt: [self call: 7 a: d b: nil] path: d ifSkipped: [nil]]
  ]
  touchedDirectories [
    | r |
    r := Set with: Trash filesDir.
    items do: [:i | i path isNil ifFalse: [r add: (Fs dirname: i path)]].
    ^r
  ]
]

"Trashed items removed for good, with their descriptions (all of them: emptying the trash)"
IoDeleteJob subclass: IoTrashDeleteJob [
  | items |
  IoTrashDeleteJob class >> items: trashItems [ ^(self sources: (trashItems collect: [:i | i trashPath])) setItems: trashItems ]
  IoTrashDeleteJob class >> emptyTrash [ ^self items: Trash items ]
  setItems: anArray [ items := anArray asArray ]
  verb [ ^'Delete from the trash' ]
  defaultTitle [ ^items size = 1 ifTrue: [self verb , ' ' , items first name] ifFalse: ['Empty the trash (' , items size printString , ' items)'] ]
  work [
    items do: [:i | | f |
      f := self attempt: [self lstatOrNil: i trashPath] path: i trashPath ifSkipped: [nil].
      f isNil ifFalse: [self deleteItem: i trashPath fields: f].
      (self exists: i trashPath) ifFalse: [Trash forget: i]]
  ]
  touchedDirectories [ ^Set with: Trash filesDir ]
]

"A search under a folder: by name (a glob when it has * ? or [, else a substring), case-insensitive
 unless caseSensitive: true, kind (#file #directory #link), size and modification time ranges, and
 the content (a substring read in chunks of 64 KiB with READ_AT, at most contentLimit bytes a file;
 a file with a NUL in its first chunk is binary and skipped). Links are not followed. Each match, a
 FileEntry, is kept and given to onMatch: as it is found (in the job's process); at most maxResults
 (then truncated is true). No index: the tree is walked, a checkpoint per folder and every 256
 entries, so a search is cancelled or paused like any job."
IoTreeJob subclass: IoSearchJob [
  | pattern caseSensitive kind minSize maxSize after before text matches onMatch maxResults truncated contentLimit binary |
  IoSearchJob class >> in: aDir [ ^(self sources: {aDir}) initSearch ]
  initSearch [
    caseSensitive := false. matches := OrderedCollection new. maxResults := 10000. truncated := false.
    contentLimit := 1073741824
  ]
  verb [ ^'Search' ]
  name: aString [ pattern := (aString isNil or: [aString isEmpty]) ifTrue: [nil] ifFalse: [aString] ]
  caseSensitive: aBoolean [ caseSensitive := aBoolean ]
  kind: aSymbol [ kind := aSymbol ]
  minSize: n [ minSize := n ]
  maxSize: n [ maxSize := n ]
  "modification time, seconds (the stat's unit)"
  after: t [ after := t ]
  before: t [ before := t ]
  containing: aString [ text := (aString isNil or: [aString isEmpty]) ifTrue: [nil] ifFalse: [aString] ]
  maxResults: n [ maxResults := n max: 1 ]
  contentLimit: n [ contentLimit := n ]
  "search binary files too (by default a NUL in the first chunk skips the file)"
  binary: aBoolean [ binary := aBoolean ]
  onMatch: aBlock [ onMatch := aBlock ]
  matches [ ^matches ]
  truncated [ ^truncated ]
  root [ ^sources first ]
  prescan [ progress itemsTotal: 0 ]
  work [
    | f |
    f := self attempt: [self stat: self root] path: self root ifSkipped: [nil].
    (f notNil and: [self isDir: f]) ifTrue: [self searchIn: self root].
    result := matches asArray
  ]
  searchIn: aDir [
    | raw |
    truncated ifTrue: [^self].
    self checkpoint.
    raw := self attempt: [self listing: aDir] path: aDir ifSkipped: [nil].
    raw isNil ifTrue: [^self].
    self entriesIn: raw do: [:n :g |
      truncated ifFalse: [
        progress addItems: 1.
        (self matches: n fields: g in: aDir) ifTrue: [self found: n fields: g in: aDir].
        (self isDir: g) ifTrue: [self searchIn: (Fs join: aDir with: n)]]]
  ]
  "a match, labelled by its path under the root"
  found: n fields: g in: aDir [
    | e p r |
    p := Fs join: aDir with: n.
    r := self root.
    e := FileEntry basicNew setPath: p label: (p copyFrom: (r = '/' ifTrue: [2] ifFalse: [r size + 2]) to: p size) fields: g.
    matches add: e.
    matches size >= maxResults ifTrue: [truncated := true].
    onMatch isNil ifFalse: [[onMatch value: e] on: Error do: [:x | nil]]
  ]
  "--- criteria, cheapest first"
  matches: n fields: g in: aDir [
    | k |
    (pattern isNil or: [self nameMatches: n]) ifFalse: [^false].
    k := (g at: 2) = 1 ifTrue: [#directory] ifFalse: [(g at: 2) = 2 ifTrue: [#link] ifFalse: [#file]].
    (kind isNil or: [kind == k]) ifFalse: [^false].
    (minSize notNil and: [k ~~ #file or: [(g at: 5) < minSize]]) ifTrue: [^false].
    (maxSize notNil and: [k ~~ #file or: [(g at: 5) > maxSize]]) ifTrue: [^false].
    (after notNil and: [(g at: 6) < after]) ifTrue: [^false].
    (before notNil and: [(g at: 6) > before]) ifTrue: [^false].
    text isNil ifTrue: [^true].
    k == #file ifFalse: [^false].
    ^self file: (Fs join: aDir with: n) size: (g at: 5) contains: text
  ]
  nameMatches: n [
    | p s |
    p := caseSensitive ifTrue: [pattern] ifFalse: [pattern asLowercase].
    s := caseSensitive ifTrue: [n] ifFalse: [n asLowercase].
    (p anySatisfy: [:c | '*?[' includes: c]) ifTrue: [^Glob match: p name: s].
    ^(s indexOfSubstring: p) > 0
  ]
  "chunks of 64 KiB, the end of the previous chunk kept so a match across two is found; memory
   bounded by the chunk whatever the file's size"
  file: aPath size: size contains: aString [
    | pos tail needle n |
    needle := caseSensitive ifTrue: [aString] ifFalse: [aString asLowercase].
    pos := 0. tail := ''.
    n := 65536.
    [pos < (size min: contentLimit)] whileTrue: [| chunk hay |
      self checkpoint.
      chunk := self attempt: [self data: 44 a: aPath b: pos printString , ' ' , (n min: size - pos) printString] path: aPath ifSkipped: [nil].
      (chunk isNil or: [chunk isEmpty]) ifTrue: [^false].
      (pos = 0 and: [binary ~~ true and: [chunk includes: (Character value: 0)]]) ifTrue: [^false].
      hay := tail , (caseSensitive ifTrue: [chunk] ifFalse: [chunk asLowercase]).
      (hay indexOfSubstring: needle) > 0 ifTrue: [^true].
      tail := hay size >= needle size ifTrue: [hay copyFrom: hay size - needle size + 2 to: hay size] ifFalse: [hay].
      pos := pos + chunk size].
    ^false
  ]
  touchedDirectories [ ^#() ]
]

"Totals of trees (size, counts, largest files): the prescan alone. Result: an IoScanResult."
IoTreeJob subclass: IoScanJob [
  | current |
  verb [ ^'Scan' ]
  work [ result := scan ]
  "the prescan, the source being scanned kept in current (liveScan)"
  prescan [
    progress currentItem: nil.
    pairs do: [:p | | r f |
      r := IoScanResult new.
      current := r.
      f := self attempt: [self stat: p key] path: p key ifSkipped: [nil].
      f isNil ifFalse: [self scanTree: p key fields: f into: r].
      totals at: p key put: r.
      scan addAll: r.
      current := nil].
    progress itemsTotal: scan items; bytesTotal: scan bytes
  ]
  "the counts so far, while it runs (a properties dialog shows them)"
  liveScan [
    | r c |
    r := IoScanResult new.
    r addAll: scan.
    c := current.
    c isNil ifFalse: [r addAll: c].
    ^r
  ]
]

"One thing a job did, with how to recognize it later: #created (a copy or a new folder at path),
 #moved (original -> path), #trashed (the TrashItem as original, its place in the trash at path).
 The stamp {kind. size. mtime} taken just after the operation tells whether it changed since."
Object subclass: IoUndoItem [
  | action path stamp original |
  IoUndoItem class >> action: a path: p stamp: s [ ^self action: a path: p stamp: s original: nil ]
  IoUndoItem class >> action: a path: p stamp: s original: o [ ^self new setAction: a path: p stamp: s original: o ]
  IoUndoItem class >> stampFrom: f [ ^{f at: 2. (f at: 2) = 1 ifTrue: [0] ifFalse: [f at: 5]. (f at: 2) = 1 ifTrue: [0] ifFalse: [f at: 6]} ]
  setAction: a path: p stamp: s original: o [ action := a. path := p. stamp := s. original := o ]
  action [ ^action ]
  path [ ^path ]
  stamp [ ^stamp ]
  original [ ^original ]
  printOn: aStream [ aStream nextPutAll: 'an IoUndoItem('; print: action; space; nextPutAll: path; nextPut: $) ]
]

"What a finished job did that can be undone: kind (#copy #move #rename #trash #mkdir #newfile), the job's
 title and its items"
Object subclass: IoUndoRecord [
  | kind title items |
  IoUndoRecord class >> kind: k title: t items: i [ ^self new setKind: k title: t items: i ]
  setKind: k title: t items: i [ kind := k. title := t. items := i ]
  kind [ ^kind ]
  title [ ^title ]
  items [ ^items ]
  "label of the undo action: Undo Copy x"
  label [ ^'Undo ' , title ]
  printOn: aStream [ aStream nextPutAll: 'an IoUndoRecord('; print: kind; space; nextPutAll: title; nextPut: $) ]
]

"The undo job of a record: every item is checked first (still there, unchanged, its original place
 free), and the whole undo is refused with the reason if one is not; then copies and new folders
 go to the trash (a new folder only if still empty: removed), moves go back, trashed items are
 restored. An undo is not itself undoable."
IoTreeJob subclass: IoUndoJob [
  | record |
  IoUndoJob class >> record: anUndoRecord [ ^self new setRecord: anUndoRecord ]
  setRecord: r [ record := r. sources := (r items collect: [:i | i path]) asArray ]
  record [ ^record ]
  defaultTitle [ ^record label ]
  prepare [ pairs := OrderedCollection new ]
  prescan [ progress itemsTotal: record items size ]
  "nil if anItem can be undone, else the reason"
  refusalFor: anItem [
    | now |
    now := self stampOf: anItem path.
    now isNil ifTrue: [^anItem path , ' is gone'].
    now = anItem stamp ifFalse: [^anItem path , ' changed since'].
    (anItem action == #created and: [record kind == #mkdir and: [(self listing: anItem path) notEmpty]]) ifTrue: [^anItem path , ' is not empty'].
    anItem action == #moved ifTrue: [(self exists: anItem original) ifTrue: [^anItem original , ' is taken']].
    anItem action == #trashed ifTrue: [(self exists: anItem original path) ifTrue: [^anItem original path , ' is taken']].
    ^nil
  ]
  work [
    | items |
    items := record items.
    items do: [:i | (self refusalFor: i) ifNotNil: [:why | ^IoError new signal: 'cannot undo: ' , why]].
    "the last things done are undone first (a new folder after what went into it)"
    items reverseDo: [:i |
      self startItem: i path.
      i action == #created ifTrue: [self undoCreated: i].
      i action == #moved ifTrue: [self moveItem: i path fields: (self stat: i path) to: i original record: false].
      i action == #trashed ifTrue: [self attempt: [Trash restore: i original name mover: [:from :to | self moveBack: from to: to]] path: i path ifSkipped: [nil]].
      progress addItems: 1].
    result := record
  ]
  undoCreated: anItem [
    record kind == #mkdir ifTrue: [^self attempt: [self call: 9 a: anItem path b: nil] path: anItem path ifSkipped: [nil]].
    record kind == #newfile ifTrue: [^self attempt: [self call: 8 a: anItem path b: nil] path: anItem path ifSkipped: [nil]].
    self attempt: [Trash put: anItem path mover: [:from :to | self moveBack: from to: to]] path: anItem path ifSkipped: [nil]
  ]
  moveBack: from to: to [
    | s |
    s := self sys: 10 a: from b: to.
    s >= 0 ifTrue: [^self].
    s = -18 ifFalse: [^FileError code: 0 - s path: from].
    (self crossMove: from fields: (self stat: from) to: to) ifFalse: [FileError code: 5 path: from]
  ]
]

"The last undoable operations of a domain's I/O manager (bounded stack, most recent last)"
Object subclass: IoUndoManager [
  | records limit |
  IoUndoManager class >> new [ ^self basicNew initUndo ]
  initUndo [ records := OrderedCollection new. limit := 20 ]
  limit: n [ limit := n max: 1. [records size > limit] whileTrue: [records removeFirst] ]
  records [ ^records asArray ]
  record: anUndoRecord [
    anUndoRecord isNil ifTrue: [^self].
    records addLast: anUndoRecord.
    [records size > limit] whileTrue: [records removeFirst]
  ]
  canUndo [ ^records notEmpty ]
  "the record undone next, or nil"
  last [ ^records isEmpty ifTrue: [nil] ifFalse: [records last] ]
  "the undo job of the last record, removed from the stack (submit it, or runHere)"
  undoJob [
    records isEmpty ifTrue: [^IoError new signal: 'nothing to undo'].
    ^IoUndoJob record: records removeLast
  ]
]

IoJob class extend [
  "aName if aBlock says it is free, else « stem 2.ext », « stem 3.ext »… (the trash's rule)"
  freeName: aName taken: aBlock [
    | stem ext i n |
    i := aName size.
    [i > 1 and: [(aName at: i) ~= $.]] whileTrue: [i := i - 1].
    i > 1 ifTrue: [stem := aName copyFrom: 1 to: i - 1. ext := aName copyFrom: i to: aName size]
      ifFalse: [stem := aName. ext := ''].
    n := aName.
    i := 1.
    [aBlock value: n] whileTrue: [i := i + 1. n := stem , ' ' , i printString , ext].
    ^n
  ]
]

"Shell command io: the jobs of the domain's I/O manager"
Command subclass: IoCommand [
  helpText [ ^'io                  running and queued file jobs (#id title state percent items speed)
  io history          finished jobs, most recent first
  io pause: id        pause a job at its next checkpoint (resume: id goes on)
  io cancel: id       cancel a job (a queued one at once)
  io pauseAll         pause every job (resumeAll, cancelAll likewise)
  io undo             undo the last copy, move, rename, trash or new folder (refused if it changed since)
  io undoable         what io undo would undo
  io cleanup: dir     remove the partial files (.NAME.iopart) left in a tree by a power cut
  io wait: id         wait for a job to finish; answers it
  cp, mv, rm and trash run as jobs (Ctrl-C cancels them)' ]
  manager [ ^IoManager default ]
  value [ ^self manager jobs asOrderedCollection ]
  history [ ^self manager history asOrderedCollection ]
  job: anId [ ^(self manager jobs , self manager history) detect: [:j | j id = anId] ifNone: [IoError new signal: 'no job #' , anId printString] ]
  pause: anId [ | j | j := self job: anId. self manager pause: j. ^j ]
  resume: anId [ | j | j := self job: anId. self manager resume: j. ^j ]
  cancel: anId [ | j | j := self job: anId. self manager cancel: j. ^j ]
  pauseAll [ self manager pauseAll. ^self value ]
  resumeAll [ self manager resumeAll. ^self value ]
  cancelAll [ self manager cancelAll. ^self value ]
  wait: anId [ ^self manager waitFor: (self job: anId) ]
  undoable [ ^self manager undoManager last ifNil: ['nothing to undo'] ifNotNil: [:r | r label] ]
  "the undo job, run here; its failure (changed since…) is raised"
  undo [ ^self manager undoManager undoJob runInShell ]
  cleanup: aDirectory [ ^(self manager cleanupPartialsIn: aDirectory) asOrderedCollection ]
]

Eval [ Smalltalk at: 'io' put: IoCommand new ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Command Dictionary Error FileEntry FileError Fs Glob IoError IoJob IoManager IoQuestion Object
  OrderedCollection Set Smalltalk Trash"
