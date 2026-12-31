"Kernel: the file manager (epic #573, step 6), browsing only. FileManager (title Files) shows places
 (home, the roots it was granted, bookmarks, the trash, volumes), a location bar (a breadcrumb, or a
 path with Tab completion after Ctrl-L), the content of a folder in a virtual view (details, list or
 icons: only the visible rows are drawn) and a status line. A folder is listed by a background
 process at priority 4, made by the application's process (its vat and FileAccess), that sends the
 entries in chunks and sorts them at the end, so a huge folder never freezes the application. The
 view refreshes after the jobs that touch the folder, on F5 / Ctrl-R, and on the file system events of
 the folder (FileWatcher, 94-filewatcher.st: GFileMonitor in the remote FFI helper, or polling).
 Bookmarks and per-folder view settings are kept in a
 settings file parsed with bounds (FilePlacesFile). Docs: journal docs/journal/fichiers.md."

"An error of a places file (settings or GTK bookmarks): the only error the parsers raise"
Error subclass: FilePlacesError [
  description [ ^'malformed places file' ]
]

"The places files: GTK bookmarks (lines 'file:///path [label]') and the settings file of the file
 manager (lines 'bookmark URI [label]' and 'view MODE SORT URI'). Untrusted bytes: at most 64 KiB,
 512 lines, 4096 bytes a line, an absolute decoded path without NUL; a malformed percent escape, an
 unknown keyword, mode or sort raise FilePlacesError, and nothing else."
Object subclass: FilePlacesFile [
  FilePlacesFile class >> maxBytes [ ^65536 ]
  FilePlacesFile class >> maxLines [ ^512 ]
  FilePlacesFile class >> maxLineBytes [ ^4096 ]
  FilePlacesFile class >> modes [ ^#(#details #list #icons) ]
  FilePlacesFile class >> sorts [ ^#(#name #size #modified) ]
  FilePlacesFile class >> fail: aString [ ^FilePlacesError new signal: aString ]
  "the lines of aString, bounded"
  FilePlacesFile class >> linesOf: aString [
    | r start i n |
    aString isString ifFalse: [^self fail: 'not a text'].
    aString size > self maxBytes ifTrue: [^self fail: 'too large'].
    r := OrderedCollection new.
    start := 1. n := aString size.
    [start <= n] whileTrue: [
      i := start.
      [i <= n and: [(aString at: i) value ~= 10]] whileTrue: [i := i + 1].
      i - start > self maxLineBytes ifTrue: [^self fail: 'line too long'].
      r size >= self maxLines ifTrue: [^self fail: 'too many lines'].
      "a CR before the LF is dropped"
      r add: (aString copyFrom: start to: ((i > start and: [(aString at: i - 1) value = 13]) ifTrue: [i - 2] ifFalse: [i - 1])).
      start := i + 1].
    ^r
  ]
  FilePlacesFile class >> hexValue: aCharacter [
    | v |
    v := aCharacter value.
    (v between: 48 and: 57) ifTrue: [^v - 48].
    (v between: 65 and: 70) ifTrue: [^v - 55].
    (v between: 97 and: 102) ifTrue: [^v - 87].
    ^self fail: 'bad percent escape'
  ]
  "file:///a%20b -> '/a b'; nil for another scheme"
  FilePlacesFile class >> pathOfUri: aString [
    | s w i c p |
    (aString startsWith: 'file://') ifFalse: [^nil].
    s := aString copyFrom: 8 to: aString size.
    (s isEmpty or: [s first ~= $/]) ifTrue: [^self fail: 'not an absolute file URI'].
    w := WriteStream on: (String new: s size).
    i := 1.
    [i <= s size] whileTrue: [
      c := s at: i.
      c = $%
        ifTrue: [
          i + 2 > s size ifTrue: [^self fail: 'bad percent escape'].
          w nextPut: (Character value: (self hexValue: (s at: i + 1)) * 16 + (self hexValue: (s at: i + 2))).
          i := i + 3]
        ifFalse: [w nextPut: c. i := i + 1]].
    p := w contents.
    (p includes: (Character value: 0)) ifTrue: [^self fail: 'NUL in a path'].
    ^p
  ]
  "'/a b' -> 'file:///a%20b' (bytes outside A-Z a-z 0-9 / . _ ~ - escaped)"
  FilePlacesFile class >> uriOfPath: aPath [
    | w |
    w := WriteStream on: (String new: aPath size + 16).
    w nextPutAll: 'file://'.
    aPath do: [:c | | v |
      v := c value.
      ((v between: 48 and: 57) or: [(v between: 65 and: 90) or: [(v between: 97 and: 122) or: ['/._~-' includes: c]]])
        ifTrue: [w nextPut: c]
        ifFalse: [w nextPut: $%; nextPutAll: ((v printString: 16) asUppercase size = 1 ifTrue: ['0'] ifFalse: ['']); nextPutAll: (v printString: 16) asUppercase]].
    ^w contents
  ]
  "first word and the rest of a line"
  FilePlacesFile class >> split: aLine [
    | i |
    i := aLine indexOf: $ .
    i = 0 ifTrue: [^{aLine. ''}].
    ^{aLine copyFrom: 1 to: i - 1. aLine copyFrom: i + 1 to: aLine size}
  ]
  "GTK bookmarks: {path. label} for each file URI (label: the name when absent)"
  FilePlacesFile class >> parseBookmarks: aString [
    | r |
    r := OrderedCollection new.
    (self linesOf: aString) do: [:l | | parts p |
      l isEmpty ifFalse: [
        parts := self split: l.
        p := self pathOfUri: parts first.
        p isNil ifFalse: [r add: {p. parts last isEmpty ifTrue: [Fs basename: p] ifFalse: [parts last]}]]].
    ^r asArray
  ]
  "the settings file: {bookmarks ({path. label}…). views (Dictionary path -> {mode. sort. descending})}"
  FilePlacesFile class >> parseSettings: aString [
    | marks views |
    marks := OrderedCollection new.
    views := Dictionary new.
    (self linesOf: aString) do: [:l | | parts |
      (l isEmpty or: [l first = $#]) ifFalse: [
        parts := self split: l.
        parts first = 'bookmark'
          ifTrue: [| b p |
            b := self split: parts last.
            p := self pathOfUri: b first.
            p isNil ifTrue: [^self fail: 'not a file URI'].
            marks add: {p. b last isEmpty ifTrue: [Fs basename: p] ifFalse: [b last]}]
          ifFalse: [parts first = 'view'
            ifTrue: [| a b mode sort p desc |
              a := self split: parts last. b := self split: a last.
              mode := self modes detect: [:m | m asString = a first] ifNone: [^self fail: 'unknown view mode'].
              desc := b first notEmpty and: [b first first = $-].
              sort := desc ifTrue: [b first copyFrom: 2 to: b first size] ifFalse: [b first].
              sort := self sorts detect: [:x | x asString = sort] ifNone: [^self fail: 'unknown sort'].
              p := self pathOfUri: b last.
              p isNil ifTrue: [^self fail: 'not a file URI'].
              views at: p put: {mode. sort. desc}]
            ifFalse: [^self fail: 'unknown keyword']]]].
    ^{marks asArray. views}
  ]
  FilePlacesFile class >> printBookmarks: marks views: views [
    | w |
    w := WriteStream on: String new.
    w nextPutAll: '# file manager settings'; nl.
    marks do: [:b | w nextPutAll: 'bookmark '; nextPutAll: (self uriOfPath: b first); space; nextPutAll: b last; nl].
    (views keys asSortedCollection: [:a :b | a <= b]) do: [:p | | v |
      v := views at: p.
      w nextPutAll: 'view '; nextPutAll: (v at: 1); space.
      (v at: 3) ifTrue: [w nextPut: $-].
      w nextPutAll: (v at: 2); space; nextPutAll: (self uriOfPath: p); nl].
    ^w contents
  ]
]

"The listing of one folder by a background process (priority 4) made by the caller's process: it
 inherits its vat and FileAccess. Entries (FileEntry, path joined on demand) are given to onChunk:
 in chunks; at the end they are sorted (folders first, then by the key) and given to onDone:, or the
 error to onError:. cancel stops it at the next entry. The blocks run in the listing's process: an
 application posts them to its own."
Object subclass: FileListing [
  | dir hidden chunk sortKey descending onChunk onDone onError process cancelled |
  FileListing class >> dir: aPath hidden: aBoolean [ ^self new setDir: aPath hidden: aBoolean ]
  "entries per chunk"
  FileListing class >> chunkSize [ ^500 ]
  setDir: aPath hidden: aBoolean [
    dir := aPath. hidden := aBoolean. chunk := FileListing chunkSize. cancelled := false.
    sortKey := #name. descending := false
  ]
  dir [ ^dir ]
  chunk: n [ chunk := n max: 1 ]
  sortKey: aSymbol descending: aBoolean [ sortKey := aSymbol. descending := aBoolean ]
  onChunk: aBlock [ onChunk := aBlock ]
  onDone: aBlock [ onDone := aBlock ]
  onError: aBlock [ onError := aBlock ]
  isCancelled [ ^cancelled ]
  cancel [ cancelled := true ]
  process [ ^process ]
  start [
    process := [self run] newProcess.
    process priority: Processor userSchedulingPriority.
    process name: 'listing'.
    process resume
  ]
  run [
    | raw i f batch own all |
    raw := [Fs namesAndStats: dir] on: FileError do: [:e | onError isNil ifFalse: [onError value: e]. ^self].
    all := OrderedCollection new.
    batch := OrderedCollection new.
    i := 1.
    [cancelled not and: [(f := Fs statFieldsIn: raw at: i named: true) notNil]] whileTrue: [| n |
      n := f at: 1.
      (hidden or: [n first ~= $.]) ifTrue: [
        (own notNil and: [own = (f at: 8)]) ifTrue: [f at: 8 put: own] ifFalse: [own := f at: 8].
        batch add: (FileEntry dir: dir name: n fields: f)].
      i := f at: 10.
      batch size >= chunk ifTrue: [self deliver: batch into: all. batch := OrderedCollection new]].
    cancelled ifTrue: [^self].
    batch isEmpty ifFalse: [self deliver: batch into: all].
    raw := nil.
    all := FileListing sort: all asArray by: sortKey descending: descending.
    cancelled ifTrue: [^self].
    onDone isNil ifFalse: [onDone value: all]
  ]
  deliver: batch into: all [
    | a |
    a := batch asArray.
    all addAll: a.
    onChunk isNil ifFalse: [onChunk value: a]
  ]
  "folders first, then by name, size or modification time (ties by name)"
  FileListing class >> sort: entries by: key descending: desc [
    | r |
    r := entries copy.
    r sort: [:a :b | | da db |
      da := a isDirectory. db := b isDirectory.
      da = db
        ifTrue: [| x y |
          key == #name
            ifTrue: [x := a label. y := b label]
            ifFalse: [key == #size ifTrue: [x := a size. y := b size] ifFalse: [x := a modified. y := b modified]].
          x = y
            ifTrue: [a label <= b label]
            ifFalse: [desc ifTrue: [y < x] ifFalse: [x < y]]]
        ifFalse: [da]].
    ^r
  ]
]

FileEntry class extend [
  "an entry of the listing of directory d (its path is joined when first asked)"
  dir: d name: n fields: f [ ^self basicNew setDir: d name: n fields: f ]
]

"The content of a folder: details (name, size, kind, modified, permissions), list (names) or icons
 (a grid); virtual: only the visible rows are drawn. Keys: arrows, Page Up / Down, Home / End,
 Enter opens (onOpen:), Space marks (multi-selection), letters jump to the first name with the
 typed prefix (type-ahead, reset after a second), Backspace goes up (onUp:). A click selects, a
 click on the selected entry opens it."
Widget subclass: FileListView [
  | entries mode cursor top marks onOpen onUp typed typedAt sortKey descending |
  initView [
    super initView.
    entries := #(). mode := #details. cursor := 1. top := 0. marks := Set new. typed := ''.
    sortKey := #name. descending := false
  ]
  canFocus [ ^true ]
  entries [ ^entries ]
  "new entries; the cursor stays on the same name when it is still there"
  entries: anArray [
    | name i |
    name := self selectedEntry ifNotNil: [:e | e label].
    entries := anArray.
    marks := marks select: [:m | entries includes: m].
    i := name isNil ifTrue: [0] ifFalse: [self indexOfName: name].
    cursor := i = 0 ifTrue: [(cursor max: 1) min: (entries size max: 1)] ifFalse: [i].
    self clampTop.
    self invalidate
  ]
  "entries still arriving (the listing's collection, shared): the cursor keeps its index"
  growing: aCollection [
    entries := aCollection.
    entries size = 1 ifTrue: [cursor := 1].
    self invalidate
  ]
  indexOfName: aName [
    1 to: entries size do: [:i | (entries at: i) label = aName ifTrue: [^i]].
    ^0
  ]
  mode [ ^mode ]
  mode: aSymbol [ mode := aSymbol. self clampTop. self invalidate ]
  sortKey: aSymbol descending: aBoolean [ sortKey := aSymbol. descending := aBoolean. self invalidate ]
  onOpen: aBlock [ onOpen := aBlock ]
  onUp: aBlock [ onUp := aBlock ]
  cursor [ ^cursor ]
  top [ ^top ]
  selectedEntry [ ^(cursor between: 1 and: entries size) ifTrue: [entries at: cursor] ifFalse: [nil] ]
  "marked entries, or the one under the cursor"
  selection [
    marks isEmpty ifFalse: [^entries select: [:e | marks includes: e]].
    ^self selectedEntry isNil ifTrue: [#()] ifFalse: [{self selectedEntry}]
  ]
  marks [ ^marks ]
  selectName: aName [ | i | i := self indexOfName: aName. i > 0 ifTrue: [self moveTo: i] ]
  "--- geometry"
  headerRows [ ^mode == #details ifTrue: [1] ifFalse: [0] ]
  cellWidth [ ^16 ]
  cellHeight [ ^2 ]
  perRow [ ^mode == #icons ifTrue: [(bounds width // self cellWidth) max: 1] ifFalse: [1] ]
  rowHeight [ ^mode == #icons ifTrue: [self cellHeight] ifFalse: [1] ]
  visibleLines [ ^((bounds height - self headerRows) // self rowHeight) max: 1 ]
  lineOf: i [ ^(i - 1) // self perRow ]
  lineCount [ ^entries size + self perRow - 1 // self perRow ]
  clampTop [
    | line |
    top := (top min: (self lineCount - self visibleLines max: 0)) max: 0.
    entries isEmpty ifTrue: [^top := 0].
    line := self lineOf: cursor.
    line < top ifTrue: [top := line].
    line >= (top + self visibleLines) ifTrue: [top := line - self visibleLines + 1]
  ]
  moveTo: i [
    entries isEmpty ifTrue: [^self].
    cursor := (i max: 1) min: entries size.
    self clampTop.
    self invalidate.
    self emit: #moved with: self selectedEntry
  ]
  "--- text of an entry"
  kindOf: e [
    | n i |
    e isLink ifTrue: [^'link'].
    e isDirectory ifTrue: [^'folder'].
    n := e label.
    i := n size.
    [i > 1 and: [(n at: i) ~= $.]] whileTrue: [i := i - 1].
    ^i > 1 ifTrue: [(n copyFrom: i + 1 to: n size) , ' file'] ifFalse: ['file']
  ]
  dateOf: e [
    | s t two |
    s := e modified.
    two := [:x | x < 10 ifTrue: ['0' , x printString] ifFalse: [x printString]].
    t := s \\ 86400.
    ^(Date fromDays: s // 86400) isoString , ' ' , (two value: t // 3600) , ':' , (two value: t \\ 3600 // 60)
  ]
  sizeOf: e [ ^e isDirectory ifTrue: [''] ifFalse: [IoJob sizeString: e size] ]
  glyphOf: e [ e isDirectory ifTrue: [^'▸ ']. e isLink ifTrue: [^'↪ ']. ^'  ' ]
  "--- drawing"
  drawOn: c [
    | t |
    t := self theme.
    c fill: c bounds attr: t normal.
    self clampTop.
    mode == #icons ifTrue: [^self drawIconsOn: c].
    mode == #details ifTrue: [self drawHeaderOn: c].
    1 to: (self visibleLines min: entries size - top) do: [:k | self drawRow: top + k at: k - 1 + self headerRows on: c]
  ]
  "{column. width} shown on w cells: Name, Size, Kind, Modified, Permissions; the last ones are left out
   when the name would get fewer than 20 cells"
  columnsFor: w [
    | ws keep rest |
    ws := #(0 10 12 16 11).
    keep := 5.
    [rest := (2 to: keep) inject: 0 into: [:a :k | a + (ws at: k) + 1].
     keep > 1 and: [w - rest < 20]] whileTrue: [keep := keep - 1].
    ^((1 to: keep) collect: [:k | {k. k = 1 ifTrue: [w - rest max: 8] ifFalse: [ws at: k]}]) asArray
  ]
  drawHeaderOn: c [
    | x titles keys |
    titles := #('Name' 'Size' 'Kind' 'Modified' 'Permissions').
    keys := #(#name #size nil #modified nil).
    x := 0.
    (self columnsFor: c width) do: [:col | | s i |
      i := col first.
      s := titles at: i.
      (keys at: i) == sortKey ifTrue: [s := s , (descending ifTrue: [' ▼'] ifFalse: [' ▲'])].
      c text: s x: x y: 0 width: col last attr: self theme normal + Attr bold.
      x := x + col last + 1]
  ]
  attrFor: i [
    | t |
    t := self theme.
    i = cursor ifTrue: [^focused == true ifTrue: [t selectedFocus] ifFalse: [t selected]].
    (marks includes: (entries at: i)) ifTrue: [^t selected].
    ^t normal
  ]
  drawRow: i at: y on: c [
    | e a x cells |
    e := entries at: i.
    a := self attrFor: i.
    a = self theme normal ifFalse: [c fill: (Rect x: 0 y: y width: c width height: 1) attr: a].
    mode == #list ifTrue: [^c text: (self glyphOf: e) , e label x: 0 y: y width: c width attr: a].
    cells := {(self glyphOf: e) , e label. self sizeOf: e. self kindOf: e. self dateOf: e. e modeString}.
    x := 0.
    (self columnsFor: c width) do: [:col | | s w |
      s := cells at: col first. w := col last.
      col first = 2 ifTrue: [s := (String new: (w - (Utf8 columnsOf: s) max: 0) withAll: $ ) , s].
      c text: s x: x y: y width: w attr: a.
      x := x + w + 1]
  ]
  drawIconsOn: c [
    | per w |
    per := self perRow. w := self cellWidth.
    top * per + 1 to: ((top + self visibleLines) * per min: entries size) do: [:i | | e a k x y name |
      e := entries at: i.
      a := self attrFor: i.
      k := i - 1 - (top * per).
      x := k \\ per * w. y := k // per * self cellHeight.
      c fill: (Rect x: x y: y width: w - 1 height: self cellHeight) attr: a.
      c text: (e isDirectory ifTrue: ['[▸]'] ifFalse: [e isLink ifTrue: ['[↪]'] ifFalse: ['[ ]']]) x: x + (w - 4 // 2) y: y attr: a.
      name := e label.
      c text: name x: x + ((w - 1 - (Utf8 columnsOf: name)) // 2 max: 0) y: y + 1 width: (w - 1 min: (Utf8 columnsOf: name)) attr: a]
  ]
  "--- keys and mouse"
  typeAhead: aCharacter [
    | now s i |
    now := Delay clock.
    (typedAt isNil or: [now - typedAt > 1000000]) ifTrue: [typed := ''].
    typedAt := now.
    typed := typed , (String with: aCharacter).
    s := typed asLowercase.
    i := (1 to: entries size) detect: [:k | ((entries at: k) label asLowercase startsWith: s)] ifNone: [0].
    i > 0 ifTrue: [self moveTo: i].
    ^true
  ]
  typed [ ^typed ]
  handleKey: ev [
    | c per |
    c := Key code: ev.
    per := self perRow.
    (Key isPlain: ev) ifFalse: [^false].
    c = Key up ifTrue: [self moveTo: cursor - per. ^true].
    c = Key down ifTrue: [self moveTo: cursor + per. ^true].
    (c = Key left and: [mode == #icons]) ifTrue: [self moveTo: cursor - 1. ^true].
    (c = Key right and: [mode == #icons]) ifTrue: [self moveTo: cursor + 1. ^true].
    c = Key pageUp ifTrue: [self moveTo: cursor - (self visibleLines * per). ^true].
    c = Key pageDown ifTrue: [self moveTo: cursor + (self visibleLines * per). ^true].
    c = Key home ifTrue: [self moveTo: 1. ^true].
    c = Key end ifTrue: [self moveTo: entries size. ^true].
    c = Key enter ifTrue: [self open. ^true].
    c = Key backspace ifTrue: [onUp isNil ifFalse: [onUp value]. ^true].
    c = 32 ifTrue: [self toggleMark. ^true].
    ((Key isPrintable: c) and: [c > 32 and: [c < 127]]) ifTrue: [^self typeAhead: (Character value: c)].
    ^false
  ]
  toggleMark [
    | e |
    e := self selectedEntry.
    e isNil ifTrue: [^self].
    (marks includes: e) ifTrue: [marks remove: e] ifFalse: [marks add: e].
    self moveTo: cursor + 1.
    self invalidate.
    self emit: #marked with: e
  ]
  open [ self selectedEntry ifNotNil: [:e | onOpen isNil ifFalse: [onOpen value: e]] ]
  indexAtX: x y: y [
    | line |
    y < self headerRows ifTrue: [^0].
    line := top + (y - self headerRows // self rowHeight).
    mode == #icons ifFalse: [^line + 1].
    x // self cellWidth >= self perRow ifTrue: [^0].
    ^line * self perRow + (x // self cellWidth) + 1
  ]
  handleMouse: m [
    | i |
    m isWheelUp ifTrue: [top := top - 3 max: 0. self invalidate. ^true].
    m isWheelDown ifTrue: [top := top + 3 min: (self lineCount - self visibleLines max: 0). self invalidate. ^true].
    (self isClick: m) ifFalse: [^true].
    i := self indexAtX: m x y: m y.
    (i between: 1 and: entries size) ifFalse: [^true].
    i = cursor ifTrue: [self open] ifFalse: [self moveTo: i].
    ^true
  ]
]

"The location as an editable path: Tab completes the last name with the longest prefix shared by
 the folders that start with it"
Input subclass: FileLocationInput [
  handleKey: ev [
    (Key code: ev) = Key tab ifTrue: [self completePath. ^true].
    ^super handleKey: ev
  ]
  wantsTab [ ^true ]
  completions [
    | t d prefix names |
    t := self text.
    d := (t isEmpty or: [t last = $/]) ifTrue: [t] ifFalse: [Fs dirname: t].
    d isEmpty ifTrue: [^#()].
    prefix := (t isEmpty or: [t last = $/]) ifTrue: [''] ifFalse: [Fs basename: t].
    names := [Fs names: d] on: FileError do: [:e | e return: #()].
    ^(names select: [:n | (n startsWith: prefix) and: [Fs isDirectory: (Fs join: d with: n)]]) asArray
  ]
  completePath [
    | t d cs common |
    cs := self completions.
    cs isEmpty ifTrue: [^self].
    common := cs first.
    cs do: [:n | | k | k := 0. [k < common size and: [k < n size and: [(common at: k + 1) = (n at: k + 1)]]] whileTrue: [k := k + 1]. common := common copyFrom: 1 to: k].
    t := self text.
    d := (t isEmpty or: [t last = $/]) ifTrue: [t] ifFalse: [Fs dirname: t].
    self text: (Fs join: d with: common) , (cs size = 1 ifTrue: ['/'] ifFalse: ['']).
    self moveToEnd.
    self invalidate
  ]
]

"The file manager application (browsing)"
Application subclass: FileManager [
  | dir history historyIndex listing generation entries hidden mode sortKey descending placesView crumb location content status
    watcher watchSource refreshQueued views bookmarks loaded watched |
  FileManager class >> appName [ ^'Files' ]
  FileManager class >> appInitial [ ^$Z ]
  FileManager class >> appDescription [ ^'browse folders: places, location, details, list and icons' ]
  FileManager class >> appCategory [ ^'Outils' ]
  "in a light vat with the home folder writable (step 6): it reaches files only through its access"
  FileManager class >> defaultPlacement [ ^#vat ]
  FileManager class >> vatFiles [ ^#('~') ]
  "the name of its settings file (Platform preferencePath:)"
  FileManager class >> settingsName [ ^'files' ]
  FileManager class >> defineActions: a [
    super defineActions: a.
    ((a name: #newWindow label: 'New window' do: [:app | app openNewWindow]) category: 'Fichier'; yourself).
    ((a name: #bookmarkFolder label: 'Bookmark this folder' do: [:app | app bookmarkFolder]) category: 'Fichier'; yourself).
    ((a name: #goBack label: 'Back' do: [:app | app back]) category: 'Go'; yourself) enabled: [:app | app canGoBack].
    ((a name: #goForward label: 'Forward' do: [:app | app forward]) category: 'Go'; yourself) enabled: [:app | app canGoForward].
    ((a name: #goUp label: 'Up' do: [:app | app up]) category: 'Go'; yourself).
    ((a name: #goHome label: 'Home' do: [:app | app home]) category: 'Go'; yourself).
    ((a name: #editLocation label: 'Location…' do: [:app | app editLocation]) category: 'Go'; yourself).
    ((a name: #viewDetails label: 'Details' do: [:app | app mode: #details]) category: 'View'; yourself).
    ((a name: #viewList label: 'List' do: [:app | app mode: #list]) category: 'View'; yourself).
    ((a name: #viewIcons label: 'Icons' do: [:app | app mode: #icons]) category: 'View'; yourself).
    ((a name: #toggleHidden label: 'Hidden files' do: [:app | app toggleHidden]) category: 'View'; yourself).
    ((a name: #sortName label: 'Name order' do: [:app | app sortBy: #name]) category: 'View'; yourself).
    ((a name: #sortSize label: 'Size order' do: [:app | app sortBy: #size]) category: 'View'; yourself).
    ((a name: #sortTime label: 'Time order' do: [:app | app sortBy: #modified]) category: 'View'; yourself).
    ((a name: #refresh label: 'Refresh' do: [:app | app refresh]) category: 'View'; yourself)
  ]
  FileManager class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'Ctrl-Left' to: #goBack.
    k bind: 'Ctrl-Right' to: #goForward.
    k bind: 'Ctrl-Up' to: #goUp.
    k bind: 'Ctrl-Home' to: #goHome.
    k bind: 'Ctrl-L' to: #editLocation.
    k bind: 'Ctrl-N' to: #newWindow.
    k bind: 'Ctrl-D' to: #bookmarkFolder.
    k bind: 'Alt-1' to: #viewDetails.
    k bind: 'Alt-2' to: #viewList.
    k bind: 'Alt-3' to: #viewIcons.
    k bind: 'Alt-H' to: #toggleHidden.
    k bind: 'F5' to: #refresh.
    k bind: 'Ctrl-R' to: #refresh
  ]
  "--- start"
  start [
    super start.
    history := OrderedCollection new. historyIndex := 0. generation := 0. entries := #().
    hidden := false. mode := #details. sortKey := #name. descending := false.
    views := Dictionary new. bookmarks := #().
    self loadSettings.
    placesView := ListView new.
    placesView displayBlock: [:p | p last].
    placesView onOpen: [:p | self go: p first].
    placesView onSelect: [:p | (p notNil and: [p first ~= dir]) ifTrue: [self go: p first]].
    crumb := Breadcrumb new.
    crumb onSelect: [:i :name | self go: (self pathOfCrumb: i)].
    location := FileLocationInput new.
    location onAccept: [:t | self acceptLocation: t].
    content := FileListView new.
    content onOpen: [:e | self openEntry: e].
    content onUp: [self up].
    content on: #moved do: [:e | self updateStatus].
    content on: #marked do: [:e | self updateStatus].
    status := Label text: ''.
    self open: self layout title: 'Files'.
    self refreshPlaces.
    self go: self startFolder.
    self mainWindow focusView: content.
    self watchJobs
  ]
  layout [
    | v h |
    h := Horizontal new.
    h add: placesView size: (Constraint fixed: 18).
    h add: content size: (Constraint fr: 1).
    v := Vertical new.
    v add: crumb size: (Constraint fixed: 1).
    v add: location size: (Constraint fixed: 0).
    v add: h size: (Constraint fr: 1).
    v add: status size: (Constraint fixed: 1).
    ^v
  ]
  startFolder [
    | h |
    h := Fs expand: '~'.
    (h notEmpty and: [h first = $/ and: [self canSee: h]]) ifTrue: [^h].
    ^self places isEmpty ifTrue: ['/'] ifFalse: [self places first first]
  ]
  stopped [
    listing isNil ifFalse: [listing cancel].
    watcher isNil ifFalse: [watcher stop].
    watched isNil ifFalse: [watched unobserve: self]
  ]
  dir [ ^dir ]
  content [ ^content ]
  placesView [ ^placesView ]
  crumb [ ^crumb ]
  location [ ^location ]
  status [ ^status ]
  listing [ ^listing ]
  isLoaded [ ^loaded == true ]
  mode [ ^mode ]
  hidden [ ^hidden ]

  "--- authority: what the application may read (its FileAccess in a light vat; everything on the host)"
  access [ ^Processor activeProcess environment at: #fileAccess ifAbsent: [nil] ]
  canSee: aPath [
    | acc |
    acc := self access.
    ^acc isNil or: [acc covers: aPath write: false]
  ]

  "--- places: {path. label}, only those the application may see and that exist"
  places [
    | r add h trash |
    r := OrderedCollection new.
    add := [:p :l | (p notNil and: [(r anySatisfy: [:x | x first = p]) not and: [(self canSee: p) and: [[Fs isDirectory: p] on: FileError do: [:e | e return: false]]]])
      ifTrue: [r add: {p. l}]].
    h := Fs expand: '~'.
    add value: h value: 'Home'.
    self access isNil
      ifTrue: [add value: '/' value: 'Computer']
      ifFalse: [self access roots do: [:p | add value: p value: (p = '/' ifTrue: ['Computer'] ifFalse: [Fs basename: p])]].
    bookmarks do: [:b | add value: b first value: b last].
    "the trash and the volumes are probed on the host only (in a vat they are reached through a
     grant, as any other folder)"
    self access isNil ifTrue: [
      trash := [Trash filesDir] on: Error do: [:e | e return: nil].
      add value: trash value: 'Trash'.
      ([Platform current volumes] on: Error do: [:e | e return: #()]) do: [:v | add value: v value: (Fs basename: v)]].
    ^r asArray
  ]
  refreshPlaces [ placesView items: self places ]

  "--- navigation"
  go: aPath [ ^self go: aPath record: true ]
  go: aPath record: aBoolean [
    | p |
    p := (Fs absolute: aPath) primNormalizePath.
    (self canSee: p) ifFalse: [^self notify: p , ': not granted to Files' severity: #error].
    ([Fs isDirectory: p] on: FileError do: [:e | e return: false]) ifFalse: [^self notify: p , ': not a folder' severity: #error].
    aBoolean ifTrue: [
      [history size > historyIndex] whileTrue: [history removeLast].
      (history notEmpty and: [history last = p]) ifFalse: [history add: p].
      historyIndex := history size].
    dir := p.
    self watchDir.
    self applyViewSettings.
    crumb path: self crumbNames.
    self hideLocation.
    self list
  ]
  notify: aString severity: aSymbol [
    status isNil ifFalse: [status text: aString].
    desktop isNil ifFalse: [desktop notify: aString severity: aSymbol ms: 3000]
  ]
  crumbNames [
    | r start |
    r := OrderedCollection with: '/'.
    start := 2.
    [start <= dir size] whileTrue: [| i |
      i := start.
      [i <= dir size and: [(dir at: i) ~= $/]] whileTrue: [i := i + 1].
      i > start ifTrue: [r add: (dir copyFrom: start to: i - 1)].
      start := i + 1].
    ^r asArray
  ]
  pathOfCrumb: i [
    | names |
    i <= 1 ifTrue: [^'/'].
    names := self crumbNames.
    ^(names copyFrom: 2 to: i) inject: '' into: [:a :n | a , '/' , n]
  ]
  canGoBack [ ^historyIndex > 1 ]
  canGoForward [ ^historyIndex < history size ]
  back [ self canGoBack ifTrue: [historyIndex := historyIndex - 1. self go: (history at: historyIndex) record: false] ]
  forward [ self canGoForward ifTrue: [historyIndex := historyIndex + 1. self go: (history at: historyIndex) record: false] ]
  up [
    | from |
    dir = '/' ifTrue: [^self].
    from := Fs basename: dir.
    self go: (Fs dirname: dir).
    content selectName: from
  ]
  home [ self go: (Fs expand: '~') ]
  history [ ^history ]
  openEntry: e [
    e isDirectory ifTrue: [^self go: e path].
    ^self notify: e label , ': opening files comes with step 9' severity: #info
  ]
  "another window of the file manager on the selected folder (or this one)"
  openNewWindow [
    | e target app |
    e := content selectedEntry.
    target := (e notNil and: [e isDirectory]) ifTrue: [e path] ifFalse: [dir].
    desktop isNil ifTrue: [^nil].
    app := desktop launch: FileManager.
    (app isKindOf: FileManager) ifFalse: [^app].
    app isAsync ifTrue: [app post: [app go: target]] ifFalse: [app go: target].
    ^app
  ]

  "--- location: breadcrumb, or an editable path (Ctrl-L, Tab completes, Enter goes, Escape leaves)"
  editLocation [
    location text: dir , (dir = '/' ifTrue: [''] ifFalse: ['/']).
    location moveToEnd.
    crumb layoutSize: (Constraint fixed: 0).
    location layoutSize: (Constraint fixed: 1).
    crumb parent layout.
    self mainWindow focusView: location.
    self mainWindow invalidate
  ]
  hideLocation [
    location isNil ifTrue: [^self].
    (location layoutSize kind == #fixed and: [location layoutSize value = 0]) ifTrue: [^self].
    location layoutSize: (Constraint fixed: 0).
    crumb layoutSize: (Constraint fixed: 1).
    crumb parent layout.
    self mainWindow isNil ifFalse: [self mainWindow focusView: content. self mainWindow invalidate]
  ]
  acceptLocation: aString [
    | t |
    t := aString trimSeparators.
    t isEmpty ifTrue: [^self hideLocation].
    self go: (Fs expand: t)
  ]

  "--- listing: in chunks by a background process, sorted at its end"
  list [
    | g l me |
    listing isNil ifFalse: [listing cancel].
    generation := generation + 1.
    g := generation.
    loaded := false.
    entries := OrderedCollection new.
    content entries: #().
    content sortKey: sortKey descending: descending.
    me := self.
    l := FileListing dir: dir hidden: hidden.
    l sortKey: sortKey descending: descending.
    l onChunk: [:chunk | me post: [g = generation ifTrue: [me addChunk: chunk]]].
    l onDone: [:all | me post: [g = generation ifTrue: [me listed: all]]].
    l onError: [:e | me post: [g = generation ifTrue: [me listFailed: e]]].
    listing := l.
    self updateStatus.
    l start
  ]
  "the view shows the growing collection itself: a chunk costs its own size (no copy, no search)"
  addChunk: anArray [
    entries addAll: anArray.
    content growing: entries.
    self updateStatus
  ]
  listed: anArray [
    entries := anArray.
    loaded := true.
    content entries: anArray.
    self updateStatus
  ]
  listFailed: anError [
    loaded := true.
    self notify: dir , ': ' , (anError messageText ifNil: ['error']) severity: #error
  ]
  "sorting a large folder also runs in the background (a new listing of the folder)"
  sortBy: aSymbol [
    sortKey == aSymbol ifTrue: [descending := descending not] ifFalse: [sortKey := aSymbol. descending := false].
    self rememberView.
    self list
  ]
  mode: aSymbol [
    mode := aSymbol.
    content mode: aSymbol.
    self rememberView
  ]
  toggleHidden [ hidden := hidden not. self list ]
  refresh [ self refreshPlaces. self list ]
  "--- file system events of the shown folder (step 12): one watcher, moved with the folder; a burst
   of events is one listing (refreshQueued)"
  "(polling compares no names: any change lists the folder again). The helper is shared by the
   windows of the domain and closed with the last watch; once it died, the window polls"
  watchSource [
    (watchSource notNil and: [watchSource isAlive not]) ifTrue: [watchSource := self pollingSource].
    watchSource isNil ifTrue: [
      watchSource := FileWatcher defaultSource.
      watchSource isPolling ifTrue: [watchSource diffNames: false]].
    ^watchSource
  ]
  pollingSource [ ^PollFileEvents new diffNames: false; yourself ]
  "another source (tests: a simulated helper, a faster polling)"
  watchSource: aSource [ watchSource := aSource. dir isNil ifFalse: [self watchDir] ]
  watcher [ ^watcher ]
  "the new watch is made before the old one stops, so a shared helper is not closed and started
   again on each folder change"
  watchDir [
    | me old |
    old := watcher.
    watcher := nil.
    me := self.
    dir isNil ifFalse: [
      watcher := [(FileWatcher on: dir do: [:e | me diskChanged: e] source: self watchSource) fallback: self pollingSource; yourself]
        on: Error do: [:e | nil]].
    old isNil ifFalse: [old stop]
  ]
  "in the watcher's process"
  diskChanged: anEvent [
    refreshQueued == true ifTrue: [^self].
    refreshQueued := true.
    self post: [refreshQueued := false. self list]
  ]
  "jobs of the I/O manager that touch the shown folder refresh it when they end"
  watchJobs [
    watched := IoManager default.
    watched observe: self in: self
  ]
  watchJobs: aManager [
    watched isNil ifFalse: [watched unobserve: self].
    watched := aManager.
    watched observe: self in: self
  ]
  answersIoQuestions [ ^false ]
  jobStarted: aJob [ ]
  jobProgress: aJob [ ]
  jobItem: aJob [ ]
  jobState: aJob [ ]
  jobQuestion: aJob [ ]
  jobFinished: aJob [ ]
  jobEnded: aJob [ (dir notNil and: [aJob touchedDirectories includes: dir]) ifTrue: [self list] ]
  "files dropped on the window are copied into the shown folder (Desktop>>dropFiles:atX:y:)"
  dropDirectory [ ^dir ]

  "--- status line: items, selection, free space"
  updateStatus [
    | n sel w free |
    status isNil ifTrue: [^self].
    n := content entries size.
    sel := content selection.
    w := WriteStream on: String new.
    w print: n; nextPutAll: (n = 1 ifTrue: [' item'] ifFalse: [' items']).
    loaded == true ifFalse: [w nextPutAll: ' (listing…)'].
    sel isEmpty ifFalse: [
      w nextPutAll: ', '; print: sel size; nextPutAll: ' selected ('.
      w nextPutAll: (IoJob sizeString: (sel inject: 0 into: [:a :e | a + (e isDirectory ifTrue: [0] ifFalse: [e size])])); nextPut: $)].
    free := [(Fs disk: dir) value] on: Error do: [:e | e return: nil].
    free isNil ifFalse: [w nextPutAll: ', '; nextPutAll: (IoJob sizeString: free); nextPutAll: ' free'].
    status text: w contents
  ]

  "--- settings: bookmarks and per-folder view (mode, sort), in Platform preferencePath: 'files';
   GTK bookmarks read too"
  settingsPath [ ^Platform current preferencePath: FileManager settingsName ]
  loadSettings [
    | p text parsed gtk |
    p := self settingsPath.
    text := [(p notNil and: [Fs exists: p]) ifTrue: [Fs read: p] ifFalse: [nil]] on: FileError do: [:e | e return: nil].
    text isNil ifFalse: [
      parsed := [FilePlacesFile parseSettings: text] on: FilePlacesError do: [:e | e return: nil].
      parsed isNil ifFalse: [bookmarks := parsed first. views := parsed last]].
    gtk := [| g | g := Fs expand: '~/.config/gtk-3.0/bookmarks'. (g first = $/ and: [(self canSee: g) and: [Fs exists: g]]) ifTrue: [Fs read: g] ifFalse: [nil]]
      on: FileError do: [:e | e return: nil].
    gtk isNil ifFalse: [
      ([FilePlacesFile parseBookmarks: gtk] on: FilePlacesError do: [:e | e return: #()]) do: [:b |
        (bookmarks anySatisfy: [:x | x first = b first]) ifFalse: [bookmarks := bookmarks , {b}]]]
  ]
  saveSettings [
    | d |
    d := Platform current preferencesDirectory.
    d isNil ifTrue: [^self].
    [(Fs exists: d) ifFalse: [Fs mkdir: d].
     Fs write: self settingsPath with: (FilePlacesFile printBookmarks: (bookmarks reject: [:b | b last = #gtk]) views: views)]
      on: FileError do: [:e | self notify: 'settings: ' , e messageText severity: #error]
  ]
  bookmarks [ ^bookmarks ]
  views [ ^views ]
  bookmarkFolder [
    (bookmarks anySatisfy: [:b | b first = dir]) ifTrue: [^self].
    bookmarks := bookmarks , {{dir. Fs basename: dir}}.
    self saveSettings.
    self refreshPlaces
  ]
  rememberView [
    dir isNil ifTrue: [^self].
    views at: dir put: {mode. sortKey. descending}.
    self saveSettings
  ]
  applyViewSettings [
    | v |
    v := views at: dir ifAbsent: [nil].
    v isNil ifFalse: [mode := v at: 1. sortKey := v at: 2. descending := v at: 3].
    content mode: mode
  ]
]

"The folders a job touched (refresh of the views that show them)"
IoJob extend [ touchedDirectories [ ^#() ] ]
IoTreeJob extend [
  touchedDirectories [
    | r |
    r := Set new.
    self sources do: [:p | r add: (Fs dirname: p). r add: p].
    self pairs do: [:p |
      (p isKindOf: Association) ifTrue: [
        r add: (Fs dirname: p key).
        p value isString ifTrue: [r add: (Fs dirname: p value)]]].
    ^r
  ]
]

Eval [ Application register: FileManager ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Association Attr Breadcrumb FileWatcher Character Constraint Date Delay Dictionary Error FileEntry FileError Fs
  Horizontal Input IoJob IoManager IoTreeJob Key Label ListView Object OrderedCollection Platform PollFileEvents Processor Rect Set
  String Trash Utf8 Vertical Widget WriteStream"
