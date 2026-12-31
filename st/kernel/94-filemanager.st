"Kernel: the file manager (epic #573, steps 6 and 7). FileManager (title Files) shows places
 (home, the roots it was granted, bookmarks, the trash, volumes), a location bar (a breadcrumb, or a
 path with Tab completion after Ctrl-L), the content of a folder in a virtual view (details, list or
 icons: only the visible rows are drawn) and a status line. A folder is listed by a background
 process at priority 4, made by the application's process (its vat and FileAccess), that sends the
 entries in chunks and sorts them at the end, so a huge folder never freezes the application. The
 view refreshes after the jobs that touch the folder, on F5 / Ctrl-R, and on the file system events of
 the folder (FileWatcher, 94-filewatcher.st: GFileMonitor in the remote FFI helper, or polling).
 Bookmarks and per-folder view settings are kept in a
 settings file parsed with bounds (FilePlacesFile).
 Operations (step 7) all go through jobs of the domain's I/O manager, so they show in the jobs panel,
 ask their questions there and can be undone: rename (F2), new folder (F7) and empty file (Shift-F7),
 trash (Delete), delete forever (Shift-Delete, confirmed), properties (Ctrl-I, sizes counted by a
 scan job while the dialog is open), cut / copy / paste (FileClipboard), drag and drop between panes
 and windows, a second pane (F3; F5 copies and F6 moves to it), open (internal tool or the system's
 application) and undo (Ctrl-Z). Docs: journal docs/journal/fichiers.md, guide docs/files.md."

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
  | entries mode cursor top marks onOpen onUp typed typedAt sortKey descending onCommand onDrop cutPaths origins |
  initView [
    super initView.
    entries := #(). mode := #details. cursor := 1. top := 0. marks := Set new. typed := ''.
    sortKey := #name. descending := false. cutPaths := Set new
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
  "commands of the keys the view handles (#trash #deleteForever #newFolder #newFile #properties #undo
   #copy #cut #paste): onCommand: [:aSymbol | …]"
  onCommand: aBlock [ onCommand := aBlock ]
  "files dropped on the view: [:paths :folderOrNil :aDragSession | …] (the folder under the pointer)"
  onDrop: aBlock [ onDrop := aBlock ]
  "the trash place: name -> TrashItem; the Kind and Modified columns become Origin and Deleted"
  origins: aDictionaryOrNil [ origins := aDictionaryOrNil. self invalidate ]
  origins [ ^origins ]
  originOf: e [
    | i |
    i := origins at: e label ifAbsent: [nil].
    ^(i isNil or: [i path isNil]) ifTrue: ['unknown origin'] ifFalse: [Fs dirname: i path]
  ]
  deletedOf: e [
    | i d |
    i := origins at: e label ifAbsent: [nil].
    (i isNil or: [i date isNil]) ifTrue: [^''].
    d := i date copy.
    d at: 11 put: $ .
    ^d copyFrom: 1 to: 16
  ]
  "paths cut to the clipboard: drawn dimmed"
  cutPaths: aSet [ cutPaths := aSet. self invalidate ]
  cutPaths [ ^cutPaths ]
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
  "the kind from the name (FileKind, shared-mime-info's globs): the listing never reads contents"
  kindOf: e [
    | n i t |
    e isLink ifTrue: [^'link'].
    e isDirectory ifTrue: [^'folder'].
    t := [FileKind current typeOfName: e name] on: Error do: [:x | x return: nil].
    t isNil ifFalse: [^FileKind describe: t].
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
  glyphOf: e [
    e isDirectory ifTrue: [^'▸ '].
    e isLink ifTrue: [^'↪ '].
    ^FileKind glyphOf: (FileKind categoryOf: ([FileKind current typeOfName: e name] on: Error do: [:x | x return: nil]))
  ]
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
    ws := origins isNil ifTrue: [#(0 10 12 16 11)] ifFalse: [#(0 10 24 16 11)].
    keep := 5.
    [rest := (2 to: keep) inject: 0 into: [:a :k | a + (ws at: k) + 1].
     keep > 1 and: [w - rest < 20]] whileTrue: [keep := keep - 1].
    ^((1 to: keep) collect: [:k | {k. k = 1 ifTrue: [w - rest max: 8] ifFalse: [ws at: k]}]) asArray
  ]
  drawHeaderOn: c [
    | x titles keys |
    titles := origins isNil ifTrue: [#('Name' 'Size' 'Kind' 'Modified' 'Permissions')] ifFalse: [#('Name' 'Size' 'Origin' 'Deleted' 'Permissions')].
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
    (cutPaths notEmpty and: [cutPaths includes: (entries at: i) path]) ifTrue: [^t normal + Attr dim].
    ^t normal
  ]
  drawRow: i at: y on: c [
    | e a x cells |
    e := entries at: i.
    a := self attrFor: i.
    (a = self theme normal or: [a = (self theme normal + Attr dim)]) ifFalse: [c fill: (Rect x: 0 y: y width: c width height: 1) attr: a].
    mode == #list ifTrue: [^c text: (self glyphOf: e) , e label x: 0 y: y width: c width attr: a].
    cells := origins isNil
      ifTrue: [{(self glyphOf: e) , e label. self sizeOf: e. self kindOf: e. self dateOf: e. e modeString}]
      ifFalse: [{(self glyphOf: e) , e label. self sizeOf: e. self originOf: e. self deletedOf: e. e modeString}].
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
  "the command of a key, or nil: Delete, Shift-Delete, F7, Shift-F7, Ctrl-I, Ctrl-Z, Ctrl-C, Ctrl-X,
   Ctrl-V (F2, F3, F5 and F6 are bound by the application: the desktop binds them too)"
  commandFor: ev [
    | c ctrl shift |
    c := Key code: ev.
    ctrl := Key ctrl: ev. shift := Key shift: ev.
    ((Key alt: ev) or: [Key super: ev]) ifTrue: [^nil].
    c = Key delete ifTrue: [ctrl ifTrue: [^nil]. ^shift ifTrue: [#deleteForever] ifFalse: [#trash]].
    c = (Key function: 7) ifTrue: [ctrl ifTrue: [^nil]. ^shift ifTrue: [#newFile] ifFalse: [#newFolder]].
    (ctrl and: [shift not]) ifFalse: [^nil].
    c = 105 ifTrue: [^#properties].
    c = 122 ifTrue: [^#undo].
    c = 99 ifTrue: [^#copy].
    c = 120 ifTrue: [^#cut].
    c = 118 ifTrue: [^#paste].
    ^nil
  ]
  handleKey: ev [
    | c per cmd |
    c := Key code: ev.
    per := self perRow.
    onCommand isNil ifFalse: [
      cmd := self commandFor: ev.
      cmd isNil ifFalse: [onCommand value: cmd. ^true]].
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
  "--- clipboard (Édition menu, Ctrl-C outside a text): the selection's paths, one a line"
  clipboardText [
    | sel w |
    sel := self selection.
    sel isEmpty ifTrue: [^nil].
    w := WriteStream on: String new.
    sel do: [:e | w nextPutAll: e path] separatedBy: [w nl].
    ^w contents
  ]
  canCutText [ ^onCommand notNil and: [self selection notEmpty] ]
  canPasteText [ ^onCommand notNil ]
  copyToClipboard [ onCommand isNil ifTrue: [^super copyToClipboard]. onCommand value: #copy. ^true ]
  cutToClipboard [ onCommand isNil ifTrue: [^false]. onCommand value: #cut. ^true ]
  pasteFromClipboard [ onCommand isNil ifTrue: [^false]. onCommand value: #paste. ^true ]
  "--- drag and drop: the paths of the selection (or of the entry under the pointer) as an array of
   strings, the simple data that may go to another application"
  entryAtX: px y: py [
    | i |
    i := self indexAtX: px y: py.
    ^(i between: 1 and: entries size) ifTrue: [entries at: i] ifFalse: [nil]
  ]
  dragObjectAtX: px y: py [
    | e sel |
    onDrop isNil ifTrue: [^nil].
    e := self entryAtX: px y: py.
    e isNil ifTrue: [^nil].
    sel := self selection.
    ^((sel includes: e) ifTrue: [sel] ifFalse: [{e}]) asArray collect: [:x | x path]
  ]
  dragLabelFor: anObject [
    anObject size = 1 ifTrue: [^Fs basename: anObject first].
    ^anObject size printString , ' items'
  ]
  "paths only: an array of absolute paths"
  acceptsDrop: aSession [
    | o |
    onDrop isNil ifTrue: [^false].
    o := aSession object.
    ^o class == Array and: [o notEmpty and: [o allSatisfy: [:x | x isString and: [x notEmpty and: [x first = $/]]]]]
  ]
  drop: aSession atX: px y: py [
    | e |
    e := self entryAtX: px y: py.
    (e notNil and: [e isDirectory not]) ifTrue: [e := nil].
    ^(onDrop value: aSession object value: (e isNil ifTrue: [nil] ifFalse: [e path]) value: aSession) ~~ false
  ]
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

"The file clipboard of a domain: paths and whether they were cut. The system's text clipboard gets
 the paths too, one a line, so another program or another domain can paste them (as text: a copy).
 Paste takes our paths while the text clipboard still holds what we put there; when something else
 was copied since, the paths are read from that text (absolute paths or file:// URIs, a copy)."
Object subclass: FileClipboard [
  | paths cut text |
  Current := DomainLocal new.
  FileClipboard class >> current [ ^Current ifAbsentPut: [self new] ]
  FileClipboard class >> new [ ^self basicNew put: #() cut: false text: nil ]
  "most paths taken from a text, and longest line"
  FileClipboard class >> maxPaths [ ^10000 ]
  FileClipboard class >> maxLineBytes [ ^4096 ]
  FileClipboard class >> textOf: anArray [
    | w |
    w := WriteStream on: String new.
    anArray do: [:p | w nextPutAll: p] separatedBy: [w nl].
    ^w contents
  ]
  "the absolute paths of a text, one a line (file:// URIs decoded); nil when a line is not one, or
   past the bounds: such a text is not a list of files"
  FileClipboard class >> pathsIn: aString [
    | r |
    aString isString ifFalse: [^nil].
    aString size > (self maxPaths * self maxLineBytes) ifTrue: [^nil].
    r := OrderedCollection new.
    aString splitLines do: [:l0 | | l |
      l := l0 trimSeparators.
      l isEmpty ifFalse: [
        r size >= self maxPaths ifTrue: [^nil].
        l size > self maxLineBytes ifTrue: [^nil].
        (l startsWith: 'file://') ifTrue: [l := [FilePlacesFile pathOfUri: l] on: FilePlacesError do: [:e | e return: nil]].
        (l notNil and: [l notEmpty and: [l first = $/ and: [(l includes: (Character value: 0)) not]]]) ifFalse: [^nil].
        r add: l]].
    ^r isEmpty ifTrue: [nil] ifFalse: [r asArray]
  ]
  put: anArray cut: aBoolean text: aString [ paths := anArray. cut := aBoolean. text := aString ]
  paths [ ^paths ]
  isCut [ ^cut ]
  isEmpty [ ^paths isEmpty ]
  "copy or cut: kept here, and the paths as text in the system's clipboard"
  put: anArray cut: aBoolean [
    | t |
    t := FileClipboard textOf: anArray.
    self put: anArray asArray cut: aBoolean text: t.
    [TextView clipboard: t] on: Error do: [:e | nil]
  ]
  clear [ self put: #() cut: false text: nil ]
  "{paths. cut} to paste, or nil"
  contents [
    | t ps |
    t := [TextView clipboard] on: Error do: [:e | e return: nil].
    (paths notEmpty and: [t isNil or: [t = text]]) ifTrue: [^{paths. cut}].
    ps := FileClipboard pathsIn: t.
    ^ps isNil ifTrue: [nil] ifFalse: [{ps. false}]
  ]
]

"The second pane of the split view (F3): another folder, listed like the main one, navigated with
 Enter and Backspace; F5 / F6 copy or move the selection of the focused pane into the other one"
Object subclass: FilePane [
  | app dir view listing generation loaded pendingName |
  FilePane class >> on: anApp [ ^self new setApp: anApp ]
  setApp: anApp [
    app := anApp. generation := 0. loaded := false.
    view := FileListView new.
    view onOpen: [:e | e isDirectory ifTrue: [self go: e path] ifFalse: [app openEntry: e]].
    view onUp: [self up]
  ]
  view [ ^view ]
  dir [ ^dir ]
  isLoaded [ ^loaded ]
  listing [ ^listing ]
  go: aPath [
    | p |
    p := (Fs absolute: aPath) primNormalizePath.
    (app canSee: p) ifFalse: [^app notify: p , ': not granted to Files' severity: #error].
    ([Fs isDirectory: p] on: FileError do: [:e | e return: false]) ifFalse: [^app notify: p , ': not a folder' severity: #error].
    dir := p.
    self list
  ]
  up [
    dir = '/' ifTrue: [^self].
    pendingName := Fs basename: dir.
    self go: (Fs dirname: dir)
  ]
  list [
    | g l me |
    listing isNil ifFalse: [listing cancel].
    generation := generation + 1.
    g := generation.
    loaded := false.
    me := self.
    l := FileListing dir: dir hidden: app hidden.
    l sortKey: app sortKey descending: app descending.
    l onDone: [:all | app post: [g = generation ifTrue: [me listed: all]]].
    l onError: [:e | app post: [g = generation ifTrue: [loaded := true. app notify: dir , ': ' , (e messageText ifNil: ['error']) severity: #error]]].
    listing := l.
    l start
  ]
  listed: anArray [
    loaded := true.
    view entries: anArray.
    pendingName isNil ifFalse: [view selectName: pendingName. pendingName := nil]
  ]
  stop [ listing isNil ifFalse: [listing cancel] ]
]

"The properties of the selection: name, kind, location, size and contents (counted by a scan job
 while the dialog is open; closing it cancels the scan), modified, owner, permissions (editable in
 octal for one item: Apply runs chmod), link target"
Dialog subclass: FilePropertiesDialog [
  | entries job sizeLabel modeInput app |
  FilePropertiesDialog class >> on: entries for: anApp [ ^self new setEntries: entries app: anApp ]
  setEntries: anArray app: anApp [
    | v one e |
    entries := anArray. app := anApp.
    one := entries size = 1.
    e := entries first.
    v := Vertical new.
    (self linesFor: e one: one) do: [:l | v add: (Label text: l) size: (Constraint fixed: 1)].
    sizeLabel := Label text: 'Size: ' , (self initialSize).
    v add: sizeLabel size: (Constraint fixed: 1).
    one ifTrue: [
      modeInput := Input new.
      modeInput text: ((e mode bitAnd: 8r7777) printString: 8).
      v add: (Label text: 'Permissions (octal), ' , e modeString , ':') size: (Constraint fixed: 1).
      v add: modeInput size: (Constraint fixed: 1)].
    self setTitle: (one ifTrue: [e label , ' properties'] ifFalse: [entries size printString , ' items properties']) body: v.
    one ifTrue: [self addButton: 'Apply' do: [self applyMode]].
    self addButton: 'Close' value: nil.
    ^self
  ]
  linesFor: e one: one [
    | r |
    r := OrderedCollection new.
    one
      ifTrue: [
        r add: 'Name: ' , e label.
        r add: 'Kind: ' , (FileManager kindTextOf: e).
        r add: 'Location: ' , (Fs dirname: e path).
        r add: 'Modified: ' , (FileListView new dateOf: e).
        r add: 'Owner: ' , e owner , ', group ' , e group.
        e isLink ifTrue: [r add: 'Link to: ' , e link]]
      ifFalse: [r add: 'Location: ' , (Fs dirname: e path)].
    ^r
  ]
  initialSize [
    (entries allSatisfy: [:e | e isDirectory not]) ifTrue: [^self sizeText: (entries inject: 0 into: [:a :e | a + e size]) files: entries size folders: 0 done: true].
    ^'counting…'
  ]
  sizeText: bytes files: f folders: d done: aBoolean [
    | w |
    w := WriteStream on: String new.
    w nextPutAll: (IoJob sizeString: bytes); nextPutAll: ' ('; print: bytes; nextPutAll: ' bytes), '.
    w print: f; nextPutAll: (f = 1 ifTrue: [' file'] ifFalse: [' files']).
    d > 0 ifTrue: [w nextPutAll: ', '; print: d; nextPutAll: (d = 1 ifTrue: [' folder'] ifFalse: [' folders'])].
    aBoolean ifFalse: [w nextPutAll: '…'].
    ^w contents
  ]
  job [ ^job ]
  sizeLabel [ ^sizeLabel ]
  modeInput [ ^modeInput ]
  "the scan job, when a folder is among the entries; its counts are shown while it runs"
  startScan [
    (entries anySatisfy: [:e | e isDirectory]) ifFalse: [^self].
    job := IoScanJob sources: (entries collect: [:e | e path]).
    job onError: #skip.
    IoManager default submit: job
  ]
  "called by the application every few hundred milliseconds while the dialog is open"
  showScan [
    | r |
    job isNil ifTrue: [^self].
    r := job isFinished ifTrue: [job result] ifFalse: [job liveScan].
    (r isKindOf: IoScanResult) ifFalse: [^self].
    sizeLabel text: 'Size: ' , (self sizeText: r bytes files: r files + r links folders: r directories done: job isFinished).
    self invalidate
  ]
  applyMode [
    | m |
    m := [Integer readFrom: modeInput text trimSeparators radix: 8] on: Error do: [:e | e return: nil].
    (m isInteger and: [m between: 0 and: 8r7777]) ifFalse: [app notify: 'permissions: an octal number up to 7777' severity: #error. ^nil].
    [Fs chmod: entries first path to: m] on: FileError do: [:e | app notify: 'permissions: ' , e messageText severity: #error].
    ^#applied
  ]
  close: aValue [
    (job notNil and: [job isFinished not]) ifTrue: [job cancel].
    super close: aValue
  ]
]

"The file manager application (browsing)"
Application subclass: FileManager [
  | dir history historyIndex listing generation entries hidden mode sortKey descending placesView crumb location content status
    watcher watchSource refreshQueued views bookmarks loaded watched pane dual panes submitted pendingSelect lastMessage search searchCriteria trashItems |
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
    "file operations (step 7): initials N B O A E R P T D C M, then the common F(ermer) and Q(uitter)"
    ((a name: #openSelection label: 'Open' do: [:app | app openSelection]) category: 'Fichier'; startsGroup: true; shortcutText: 'Enter'; yourself)
      enabled: [:app | app hasSelection].
    ((a name: #newFolder label: 'Add folder…' do: [:app | app newFolder]) category: 'Fichier'; shortcutText: 'F7'; yourself).
    ((a name: #newFile label: 'Empty file…' do: [:app | app newFile]) category: 'Fichier'; shortcutText: 'Shift-F7'; yourself).
    ((a name: #rename label: 'Rename…' do: [:app | app renameSelection]) category: 'Fichier'; shortcutText: 'F2'; yourself)
      enabled: [:app | app hasSelection].
    ((a name: #properties label: 'Properties' do: [:app | app showProperties]) category: 'Fichier'; shortcutText: 'Ctrl-I'; yourself)
      enabled: [:app | app hasSelection].
    ((a name: #trash label: 'Trash' do: [:app | app trashSelection]) category: 'Fichier'; shortcutText: 'Delete'; yourself)
      enabled: [:app | app hasSelection].
    ((a name: #deleteForever label: 'Delete forever…' do: [:app | app deleteSelection]) category: 'Fichier'; shortcutText: 'Shift-Delete'; yourself)
      enabled: [:app | app hasSelection].
    ((a name: #copyToOther label: 'Copy to other pane' do: [:app | app copyToOther]) category: 'Fichier'; startsGroup: true; shortcutText: 'F5'; yourself)
      enabled: [:app | app isDual and: [app hasSelection]].
    ((a name: #moveToOther label: 'Move to other pane' do: [:app | app moveToOther]) category: 'Fichier'; shortcutText: 'F6'; yourself)
      enabled: [:app | app isDual and: [app hasSelection]].
    ((a name: #undoLast label: 'Undo' do: [:app | app undoLast]) category: 'Édition'; shortcutText: 'Ctrl-Z'; yourself)
      enabled: [:app | IoManager default undoManager canUndo].
    ((a name: #togglePanes label: 'Panes side by side' do: [:app | app togglePanes]) category: 'View'; yourself).
    ((a name: #functionFive label: 'Refresh or copy' do: [:app | app functionFive]) category: #hidden; yourself).
    ((a name: #goBack label: 'Back' do: [:app | app back]) category: 'Go'; yourself) enabled: [:app | app canGoBack].
    ((a name: #goForward label: 'Forward' do: [:app | app forward]) category: 'Go'; yourself) enabled: [:app | app canGoForward].
    ((a name: #goUp label: 'Up' do: [:app | app up]) category: 'Go'; yourself).
    ((a name: #goHome label: 'Home' do: [:app | app home]) category: 'Go'; yourself).
    ((a name: #editLocation label: 'Location…' do: [:app | app editLocation]) category: 'Go'; yourself).
    "step 8: search (initial S in Go), the trash place (Undelete U, Wipe the trash W in Fichier)"
    ((a name: #search label: 'Search…' do: [:app | app openSearch]) category: 'Go'; shortcutText: 'Ctrl-F'; yourself).
    "step 10: archives, in their own menu (Extract E, Compress C)"
    ((a name: #extractHere label: 'Extract here' do: [:app | app extractSelection]) category: 'Archive'; yourself)
      enabled: [:app | app hasArchiveSelected].
    ((a name: #compress label: 'Compress…' do: [:app | app compressSelection]) category: 'Archive'; yourself)
      enabled: [:app | app hasSelection].
    "Launch with… (initial L in Fichier: Open has the O)"
    ((a name: #launchWith label: 'Launch with…' do: [:app | app launchWith]) category: 'Fichier'; yourself)
      enabled: [:app | app hasSelection].
    ((a name: #restoreSelection label: 'Undelete' do: [:app | app restoreSelection]) category: 'Fichier'; yourself)
      enabled: [:app | app isTrash and: [app hasSelection]].
    ((a name: #emptyTrash label: 'Wipe the trash…' do: [:app | app emptyTrash]) category: 'Fichier'; yourself)
      enabled: [:app | app isTrash].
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
    k bind: 'F5' to: #functionFive.
    k bind: 'Ctrl-R' to: #refresh.
    "the desktop binds F2 and F3 too: the application's binding comes first"
    k bind: 'F2' to: #rename.
    k bind: 'F3' to: #togglePanes.
    k bind: 'F6' to: #moveToOther.
    k bind: 'Shift-F7' to: #newFile.
    k bind: 'Ctrl-F' to: #search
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
    dual := false.
    submitted := IdentitySet new.
    pane := FilePane on: self.
    self setUpView: content dir: [dir].
    self setUpView: pane view dir: [pane dir].
    status := Label text: ''.
    self open: self layout title: 'Files'.
    self refreshPlaces.
    self go: self startFolder.
    self mainWindow focusView: content.
    self watchJobs
  ]
  "the commands and drops of a content view (the main one or the second pane's)"
  setUpView: aView dir: dirBlock [
    aView onCommand: [:c | self command: c].
    aView onDrop: [:paths :folder :session | self dropPaths: paths into: (folder ifNil: [dirBlock value]) onto: aView from: session].
    aView cutPaths: self cutSet
  ]
  layout [
    | v h |
    h := Horizontal new.
    h add: placesView size: (Constraint fixed: 18).
    h add: content size: (Constraint fr: 1).
    h add: pane view size: (Constraint fixed: 0).
    panes := h.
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
    pane isNil ifFalse: [pane stop].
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
  sortKey [ ^sortKey ]
  descending [ ^descending ]
  pane [ ^pane ]
  isDual [ ^dual == true ]
  "jobs submitted by this window and not ended yet"
  submitted [ ^submitted ]
  "the last message of the status line and notifications (the status line shows the counts again
   after the next listing)"
  lastMessage [ ^lastMessage ]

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
    self stopSearch.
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
    lastMessage := aString.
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
    ^self openFile: e path
  ]
  "--- open: an internal tool that claims the file (Application class >> opensDocument:), else the
   system's application through Platform (refused without a graphical session, in a vat that may
   not run programs, and on the web page)"
  "the kind of an entry from its name, else its first bytes (shared-mime-info's magic): words and type"
  FileManager class >> kindTextOf: e [
    | t |
    t := [FileKind current typeOf: e] on: Error do: [:x | x return: nil].
    ^t isNil ifTrue: [FileListView new kindOf: e] ifFalse: [(FileKind describe: t) , ' (' , t , ')']
  ]
  "the internal tools that claim a file"
  FileManager class >> toolsFor: aPath [
    ^(Application registry collect: [:d | d appClass]) select: [:c |
      c notNil and: [[c opensDocument: aPath] on: Error do: [:e | e return: false]]]
  ]
  FileManager class >> toolFor: aPath [
    Application registry do: [:d | | c |
      c := d appClass.
      (c notNil and: [[c opensDocument: aPath] on: Error do: [:e | e return: false]]) ifTrue: [^c]].
    ^nil
  ]
  openFile: aPath [
    | tool app |
    tool := FileManager toolFor: aPath.
    tool isNil ifTrue: [^self openNative: aPath].
    desktop isNil ifTrue: [^nil].
    app := desktop launch: tool.
    (app isKindOf: Application) ifFalse: [^app].
    app isAsync ifTrue: [app post: [app openDocument: aPath]] ifFalse: [app openDocument: aPath].
    ^app
  ]
  "--- archives (step 10): extraction and compression are jobs; an extraction lists the entries it
   refused in its end message"
  hasArchiveSelected [ ^self selectionPaths anySatisfy: [:p | (ArchiveFormat ofName: p) notNil] ]
  extractSelection [
    | js |
    js := (self selectionPaths select: [:p | (ArchiveFormat ofName: p) notNil]) collect: [:p | self submit: (IoExtractJob archive: p)].
    ^js isEmpty ifTrue: [nil] ifFalse: [js]
  ]
  compressSelection [
    | ps initial |
    ps := self selectionPaths.
    ps isEmpty ifTrue: [^nil].
    initial := (ps size = 1 ifTrue: [Fs basename: ps first] ifFalse: ['Archive']) , '.zip'.
    ^self ask: 'Archive name (.zip, .tar, .tar.gz, .tgz; .gz for one file)' initial: initial title: 'Compress' then: [:n |
      (ArchiveFormat ofName: n) isNil
        ifTrue: [self notify: n , ': not an archive name (.zip, .tar, .tar.gz, .tgz, .gz)' severity: #error]
        ifFalse: [self submit: (IoCompressJob sources: ps to: (Fs join: self activeDir with: n))]]
  ]
  "--- launch with (step 9): the internal tools that claim the file, then the host's applications
   for its kind (desktop entries, the default first); the choice opens it"
  choicesFor: aPath [
    | r e t |
    r := OrderedCollection new.
    (FileManager toolsFor: aPath) do: [:c | r add: c].
    e := [FileEntry path: aPath] on: Error do: [:x | x return: nil].
    t := e isNil ifTrue: [nil] ifFalse: [[FileKind current typeOf: e] on: Error do: [:x | x return: nil]].
    ([FileKind current applicationsFor: t] on: Error do: [:x | x return: #()]) do: [:a | r add: a].
    ^r asArray
  ]
  labelOfChoice: c [ ^(c isKindOf: DesktopEntry) ifTrue: [c name] ifFalse: [c appName , ' (internal)'] ]
  launchWith [
    | ps list d |
    ps := self selectionPaths.
    (ps isEmpty or: [self mainWindow isNil]) ifTrue: [^nil].
    list := ListView new.
    list items: (self choicesFor: ps first).
    list displayBlock: [:c | self labelOfChoice: c].
    list items isEmpty ifFalse: [list selection: 1].
    d := Dialog title: 'Launch ' , (Fs basename: ps first) , ' with' body: list.
    d addButton: 'Launch' do: [list selectedItem].
    d addButton: 'Annuler' do: [nil].
    list onOpen: [:x | d close: list selectedItem].
    self mainWindow openDialog: d then: [:c | c isNil ifFalse: [self open: ps with: c]].
    ^d
  ]
  open: paths with: aChoice [
    | app |
    (aChoice isKindOf: DesktopEntry) ifTrue: [
      ^[Platform current launch: aChoice files: paths] on: Error do: [:e |
        self notify: aChoice name , ': ' , (e messageText ifNil: ['cannot be launched']) severity: #error.
        e return: nil]].
    desktop isNil ifTrue: [^nil].
    app := desktop launch: aChoice.
    (app isKindOf: Application) ifFalse: [^app].
    paths do: [:p | app isAsync ifTrue: [app post: [app openDocument: p]] ifFalse: [app openDocument: p]].
    ^app
  ]
  openNative: aPath [
    ^[Platform current openNative: aPath] on: Error do: [:e |
      self notify: (Fs basename: aPath) , ': ' , (e messageText ifNil: ['cannot be opened']) severity: #error.
      e return: nil]
  ]
  openSelection [
    | sel |
    sel := self activeView selection.
    sel size = 1 ifTrue: [^self activeView open].
    sel do: [:e | e isDirectory ifFalse: [self openFile: e path]]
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
    self stopSearch.
    self isTrash ifTrue: [^self listTrash].
    trashItems := nil.
    content origins: nil.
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
    pendingSelect isNil ifFalse: [(content indexOfName: pendingSelect) > 0 ifTrue: [content selectName: pendingSelect. pendingSelect := nil]].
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
  toggleHidden [ hidden := hidden not. self list. (dual and: [pane dir notNil]) ifTrue: [pane list] ]
  refresh [ self refreshPlaces. self list. (dual and: [pane dir notNil]) ifTrue: [pane list] ]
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
  jobEnded: aJob [
    | touched |
    touched := aJob touchedDirectories.
    (dir notNil and: [touched includes: dir]) ifTrue: [self list].
    (dual == true and: [pane dir notNil and: [touched includes: pane dir]]) ifTrue: [pane list].
    (submitted includes: aJob) ifTrue: [submitted remove: aJob. self searchEnded: aJob. self reportEnd: aJob]
  ]
  "files dropped on the window are copied into the shown folder (Desktop>>dropFiles:atX:y:)"
  dropDirectory [ ^dir ]

  "--- search (step 8): an IoSearchJob from the shown folder; its matches stream into the view, named
   by their path under the folder; leaving (a navigation, F5) lists the folder again"
  search [ ^search ]
  isSearching [ ^search notNil ]
  searchCriteria [ ^searchCriteria ]
  stopSearch [
    search isNil ifTrue: [^self].
    search isFinished ifFalse: [search cancel].
    search := nil
  ]
  openSearch [
    | d c |
    self mainWindow isNil ifTrue: [^nil].
    c := searchCriteria ifNil: [Dictionary new].
    d := FormDialog title: 'Search in ' , (Fs basename: dir).
    d add: #name label: 'Name' field: (Input new text: (c at: #name ifAbsent: ['']); yourself).
    d add: #text label: 'Containing' field: (Input new text: (c at: #text ifAbsent: ['']); yourself).
    d add: #case label: 'Case' field: (Checkbox label: 'match case' value: (c at: #case ifAbsent: [false])).
    self mainWindow openDialog: d then: [:v | self searchFor: v].
    ^d
  ]
  "criteria: #name (a glob or a substring), #text (contents), #case"
  searchFor: aDictionary [
    | j g me root |
    self stopSearch.
    listing isNil ifFalse: [listing cancel].
    searchCriteria := aDictionary.
    root := dir.
    j := IoSearchJob in: root.
    j name: (aDictionary at: #name ifAbsent: [nil]).
    j containing: (aDictionary at: #text ifAbsent: [nil]).
    j caseSensitive: (aDictionary at: #case ifAbsent: [false]) == true.
    j onError: #skip.
    generation := generation + 1.
    g := generation.
    me := self.
    entries := OrderedCollection new.
    content entries: #().
    content origins: nil.
    loaded := false.
    j onMatch: [:e | me post: [g = generation ifTrue: [me addFound: e under: root]]].
    search := j.
    self updateStatus.
    ^self submit: j
  ]
  addFound: anEntry under: root [
    entries add: anEntry.
    content growing: entries.
    self updateStatus
  ]
  searchEnded: aJob [
    aJob == search ifFalse: [^self].
    loaded := true.
    self updateStatus
  ]

  "--- the trash place (step 8, on the host): its items with their origin and deletion date; Undelete
   restores (conflicts through the usual question), Delete forever and Wipe the trash remove for
   good, all as jobs"
  trashDir [ ^self access isNil ifTrue: [[Trash filesDir] on: Error do: [:e | e return: nil]] ifFalse: [nil] ]
  isTrash [ ^dir notNil and: [dir = self trashDir] ]
  trashItems [ ^trashItems ]
  listTrash [
    | g me p |
    generation := generation + 1.
    g := generation.
    loaded := false.
    entries := #().
    content entries: #().
    me := self.
    p := [| items es |
      items := [Trash items] on: Error do: [:e | e return: #()].
      es := OrderedCollection new.
      items do: [:i | | f |
        f := [Fs statAll: i trashPath] on: FileError do: [:e | e return: nil].
        f isNil ifFalse: [es add: (FileEntry basicNew setPath: i trashPath label: i name fields: f)]].
      me post: [g = generation ifTrue: [me trashListed: es asArray items: items]]] newProcess.
    p priority: Processor userSchedulingPriority; name: 'trash listing'.
    self updateStatus.
    p resume
  ]
  trashListed: anArray items: items [
    | d |
    d := Dictionary new.
    items do: [:i | d at: i name put: i].
    trashItems := d.
    entries := anArray.
    loaded := true.
    content origins: d.
    content entries: anArray.
    self updateStatus
  ]
  selectedTrashItems [ ^(self activeView selection collect: [:e | trashItems at: e label ifAbsent: [nil]]) reject: [:x | x isNil] ]
  restoreSelection [
    | items |
    self isTrash ifFalse: [^nil].
    items := self selectedTrashItems.
    items isEmpty ifTrue: [^nil].
    ^self submit: (IoRestoreJob items: items asArray)
  ]
  emptyTrash [
    | d |
    (self isTrash and: [self mainWindow notNil]) ifFalse: [^nil].
    d := ConfirmDialog text: 'Remove everything in the trash forever? This cannot be undone.' title: 'Wipe the trash'
      buttons: {'Wipe' -> true. 'Cancel' -> false}.
    d severity: #warning.
    self mainWindow openDialog: d then: [:ok | ok == true ifTrue: [self submit: IoTrashDeleteJob emptyTrash]].
    ^d
  ]

  "--- operations (step 7): every one is a job of the domain's I/O manager"
  "the focused content view (the second pane's when it has the focus) and its folder"
  activeView [
    (dual == true and: [self mainWindow notNil and: [self mainWindow focusView == pane view]]) ifTrue: [^pane view].
    ^content
  ]
  activeDir [ ^self activeView == content ifTrue: [dir] ifFalse: [pane dir] ]
  otherDir [ ^self activeView == content ifTrue: [pane dir] ifFalse: [dir] ]
  hasSelection [ ^self activeView selection notEmpty ]
  selectionPaths [ ^(self activeView selection collect: [:e | e path]) asArray ]
  command: aSymbol [
    aSymbol == #trash ifTrue: [^self trashSelection].
    aSymbol == #deleteForever ifTrue: [^self deleteSelection].
    aSymbol == #newFolder ifTrue: [^self newFolder].
    aSymbol == #newFile ifTrue: [^self newFile].
    aSymbol == #properties ifTrue: [^self showProperties].
    aSymbol == #undo ifTrue: [^self undoLast].
    aSymbol == #copy ifTrue: [^self copySelection].
    aSymbol == #cut ifTrue: [^self cutSelection].
    aSymbol == #paste ifTrue: [^self paste].
    ^nil
  ]
  "submitted from the application's process: the job has its authority (vat, FileAccess)"
  submit: aJob [
    submitted add: aJob.
    ^IoManager default submit: aJob
  ]
  "a failed job of this window is told in the status line and a notification (an undo refused says
   why)"
  reportEnd: aJob [
    aJob state == #failed ifFalse: [^self].
    self notify: aJob title , ': ' , (aJob errors isEmpty ifTrue: ['failed'] ifFalse: [aJob errors first messageText ifNil: ['failed']]) severity: #error
  ]
  "a one-line question in a dialog of the window; aBlock gets the text (not called on cancel)"
  ask: aLabel initial: aString title: aTitle then: aBlock [
    | d |
    self mainWindow isNil ifTrue: [^nil].
    d := InputDialog label: aLabel initial: aString title: aTitle.
    d validator: [:t | (FileManager isFileName: t) ifTrue: [nil] ifFalse: ['a name, without /']].
    self mainWindow openDialog: d then: [:t | t isNil ifFalse: [aBlock value: t]].
    ^d
  ]
  FileManager class >> isFileName: aString [
    | t |
    t := aString trimSeparators.
    ^t notEmpty and: [(t includes: $/) not and: [t ~= '.' and: [t ~= '..' and: [(t includes: (Character value: 0)) not]]]]
  ]
  freeName: aName in: aDir [ ^IoJob freeName: aName taken: [:n | Fs lexists: (Fs join: aDir with: n)] ]
  renameSelection [
    | e |
    e := self activeView selectedEntry.
    e isNil ifTrue: [^nil].
    ^self ask: 'New name of ' , e label , ':' initial: e label title: 'Rename' then: [:t | | n |
      n := t trimSeparators.
      n = e label ifFalse: [
        pendingSelect := n.
        self submit: (IoRenameJob path: e path to: n)]]
  ]
  newFolder [
    | d |
    d := self activeDir.
    ^self ask: 'Name of the new folder:' initial: (self freeName: 'New folder' in: d) title: 'Add folder' then: [:t |
      pendingSelect := t trimSeparators.
      self submit: (IoMkdirJob path: (Fs join: d with: t trimSeparators))]
  ]
  newFile [
    | d |
    d := self activeDir.
    ^self ask: 'Name of the new file:' initial: (self freeName: 'Empty file' in: d) title: 'Empty file' then: [:t |
      pendingSelect := t trimSeparators.
      self submit: (IoNewFileJob path: (Fs join: d with: t trimSeparators))]
  ]
  trashSelection [
    | ps |
    self isTrash ifTrue: [^self notify: 'Already in the trash: Shift-Delete removes for good' severity: #info].
    ps := self selectionPaths.
    ps isEmpty ifTrue: [^nil].
    ^self submit: (IoTrashJob sources: ps)
  ]
  "for good, after a confirmation (not undoable)"
  deleteSelection [
    | ps d |
    ps := self selectionPaths.
    (ps isEmpty or: [self mainWindow isNil]) ifTrue: [^nil].
    d := ConfirmDialog
      text: 'Delete ' , (ps size = 1 ifTrue: [Fs basename: ps first] ifFalse: [ps size printString , ' items']) , ' forever? This cannot be undone.'
      title: 'Delete forever'
      buttons: {'Delete' -> true. 'Cancel' -> false}.
    d severity: #warning.
    self mainWindow openDialog: d then: [:ok | ok == true ifTrue: [
      self submit: (self isTrash
        ifTrue: [IoTrashDeleteJob items: self selectedTrashItems asArray]
        ifFalse: [IoDeleteJob sources: ps])]].
    ^d
  ]
  "the properties dialog; its sizes come from a scan job, shown every 200 ms while it runs"
  showProperties [
    | sel d me |
    sel := self activeView selection.
    (sel isEmpty or: [self mainWindow isNil]) ifTrue: [^nil].
    d := FilePropertiesDialog on: sel asArray for: self.
    d startScan.
    d job isNil ifFalse: [submitted add: d job].
    me := self.
    d job isNil ifFalse: [
      ([| j fin |
         j := d job. fin := false.
         [d isDone or: [fin]] whileFalse: [
           (Delay forMilliseconds: 200) wait.
           fin := j isFinished.
           me post: [d isDone ifFalse: [d showScan]]]] newProcess)
        priority: Processor userSchedulingPriority; name: 'properties'; resume].
    self mainWindow openDialog: d then: [:a | a == #applied ifTrue: [self list]].
    ^d
  ]
  undoLast [
    | m |
    m := IoManager default.
    m undoManager canUndo ifFalse: [^self notify: 'Nothing to undo' severity: #info].
    ^submitted add: m undo
  ]
  "--- clipboard: copy and cut keep the paths (FileClipboard); paste submits a copy or a move into
   the focused folder; cut items are dimmed until pasted"
  cutSet [
    | c |
    c := FileClipboard current.
    ^c isCut ifTrue: [Set withAll: c paths] ifFalse: [Set new]
  ]
  showCut [
    | s |
    s := self cutSet.
    content cutPaths: s.
    pane view cutPaths: s
  ]
  copySelection [
    | ps |
    ps := self selectionPaths.
    ps isEmpty ifTrue: [^nil].
    FileClipboard current put: ps cut: false.
    self showCut.
    self notify: (ps size = 1 ifTrue: ['1 item'] ifFalse: [ps size printString , ' items']) , ' copied' severity: #info
  ]
  cutSelection [
    | ps |
    ps := self selectionPaths.
    ps isEmpty ifTrue: [^nil].
    FileClipboard current put: ps cut: true.
    self showCut.
    self notify: (ps size = 1 ifTrue: ['1 item'] ifFalse: [ps size printString , ' items']) , ' cut' severity: #info
  ]
  paste [
    | c job |
    c := FileClipboard current contents.
    c isNil ifTrue: [^self notify: 'Nothing to paste' severity: #info].
    job := c last
      ifTrue: [IoMoveJob sources: c first into: self activeDir]
      ifFalse: [IoCopyJob sources: c first into: self activeDir].
    c last ifTrue: [FileClipboard current clear. self showCut].
    ^self submit: job
  ]
  "--- drag and drop: paths dropped on a content view go into the folder under the pointer, or the
   view's folder. Dragged inside one view onto one of its folders: a move (reordering a folder);
   anything else: a copy. Dropped on the folder they come from, or on themselves: refused"
  dropPaths: paths into: target onto: aView from: aSession [
    | move |
    target isNil ifTrue: [^false].
    (paths anySatisfy: [:p | p = target or: [(Fs dirname: p) = target]]) ifTrue: [^false].
    move := aSession notNil and: [aSession source == aView].
    self submit: (move
      ifTrue: [IoMoveJob sources: paths into: target]
      ifFalse: [IoCopyJob sources: paths into: target]).
    ^true
  ]
  "--- the second pane (F3); F5 and F6 copy and move the focused pane's selection to the other"
  togglePanes [
    dual := dual not.
    pane view layoutSize: (dual ifTrue: [Constraint fr: 1] ifFalse: [Constraint fixed: 0]).
    panes layout.
    dual
      ifTrue: [pane dir isNil ifTrue: [pane go: dir]. self mainWindow isNil ifFalse: [self mainWindow focusView: pane view]]
      ifFalse: [self mainWindow isNil ifFalse: [self mainWindow focusView: content]].
    self mainWindow isNil ifFalse: [self mainWindow invalidate]
  ]
  functionFive [ ^dual ifTrue: [self copyToOther] ifFalse: [self refresh] ]
  copyToOther [
    | ps |
    (dual and: [self otherDir notNil]) ifFalse: [^nil].
    ps := self selectionPaths.
    ps isEmpty ifTrue: [^nil].
    ^self submit: (IoCopyJob sources: ps into: self otherDir)
  ]
  moveToOther [
    | ps |
    (dual and: [self otherDir notNil]) ifFalse: [^nil].
    ps := self selectionPaths.
    ps isEmpty ifTrue: [^nil].
    ^self submit: (IoMoveJob sources: ps into: self otherDir)
  ]

  "--- status line: items, selection, free space"
  updateStatus [
    | n sel w free |
    status isNil ifTrue: [^self].
    n := content entries size.
    sel := content selection.
    w := WriteStream on: String new.
    w print: n; nextPutAll: (n = 1 ifTrue: [' item'] ifFalse: [' items']).
    search notNil ifTrue: [w nextPutAll: ' found'].
    loaded == true ifFalse: [w nextPutAll: (search notNil ifTrue: [' (searching…)'] ifFalse: [' (listing…)'])].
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
"a scan changes nothing"
IoScanJob extend [ touchedDirectories [ ^#() ] ]
IoUndoJob extend [
  touchedDirectories [
    | r |
    r := Set new.
    self record items do: [:i | | o |
      r add: (Fs dirname: i path).
      o := i original.
      o isString ifTrue: [r add: (Fs dirname: o)].
      (o notNil and: [o isString not and: [o respondsTo: #path]]) ifTrue: [r add: (Fs dirname: o path)]].
    ^r
  ]
]

"An application claims the files it opens as a document (openDocument:); the file manager opens a
 file with the first that does, else with the system's application"
Application class extend [ opensDocument: aPath [ ^false ] ]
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
"requires: Application ArchiveFormat Array Association Attr Breadcrumb Checkbox ConfirmDialog DesktopEntry Dialog Constraint Date Delay Dialog Dictionary DomainLocal
  Error FileEntry FileError FileKind FileWatcher FormDialog Fs Horizontal IdentitySet Input InputDialog IoCompressJob IoCopyJob IoDeleteJob IoExtractJob IoJob IoManager
  Integer IoMkdirJob IoMoveJob IoNewFileJob IoRenameJob IoRestoreJob IoScanJob IoScanResult IoSearchJob IoTrashDeleteJob IoTrashJob IoTreeJob IoUndoJob Key Label ListView Object
  OrderedCollection Platform PollFileEvents Processor Rect Set String TextView Trash Utf8 Vertical Widget WriteStream Character"
