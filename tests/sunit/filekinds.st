"File kinds and applications (epic #573 step 9): MimeGlobs (globs2), MimeMagic (magic), KeyFile,
 DesktopEntry (Exec), MimeApps (mimeapps.list, mimeinfo.cache), FileKind over MemFs fixtures, and the
 file manager's kinds, glyphs and Launch with. Untrusted inputs raise only their format's error."

Object subclass: FileKindFixtures [
  FileKindFixtures class >> nl [ ^String with: (Character value: 10) ]
  FileKindFixtures class >> globs [
    ^'# globs2
50:text/plain:*.txt
50:image/png:*.png
50:application/gzip:*.gz
50:application/x-compressed-tar:*.tar.gz
50:text/x-makefile:makefile
50:text/x-csrc:*.c
50:text/x-c++src:*.C:cs
80:text/x-readme:README*
10:text/x-other:*.other
'
  ]
  "magic in the shared-mime-info binary format: rules given as {indent. offset. value. mask or nil. word. range}"
  FileKindFixtures class >> magicFrom: sections [
    | w |
    w := WriteStream on: String new.
    w nextPutAll: 'MIME-Magic'; nextPut: (Character value: 0); nextPut: (Character value: 10).
    sections do: [:sec |
      w nextPutAll: '[' , sec first printString , ':' , (sec at: 2) , ']'; nextPut: (Character value: 10).
      (sec at: 3) do: [:r | | v |
        v := r at: 3.
        (r at: 1) > 0 ifTrue: [w nextPutAll: (r at: 1) printString].
        w nextPutAll: '>' , (r at: 2) printString , '='.
        w nextPut: (Character value: v size // 256); nextPut: (Character value: v size \\ 256); nextPutAll: v.
        (r at: 4) isNil ifFalse: [w nextPutAll: '&' , (r at: 4)].
        (r at: 5) > 1 ifTrue: [w nextPutAll: '~' , (r at: 5) printString].
        (r at: 6) > 1 ifTrue: [w nextPutAll: '+' , (r at: 6) printString].
        w nextPut: (Character value: 10)]].
    ^w contents
  ]
  FileKindFixtures class >> bytes: anArray [ ^String withAll: (anArray collect: [:b | Character value: b]) ]
  FileKindFixtures class >> magic [
    ^self magicFrom: {
      {50. 'image/png'. {{0. 0. self bytes: #(137 80 78 71). nil. 1. 1}}}.
      {80. 'application/x-thing'. {{0. 0. 'THING'. nil. 1. 1}. {1. 8. 'v2'. nil. 1. 1}}}.
      {40. 'application/x-masked'. {{0. 0. 'AB'. self bytes: #(255 0). 1. 1}}}.
      {30. 'application/x-ranged'. {{0. 0. 'MARK'. nil. 1. 16}}}.
      {20. 'application/x-word'. {{0. 0. self bytes: #(18 52). nil. 2. 1}}}}
  ]
  FileKindFixtures class >> editor [ ^'[Desktop Entry]
Type=Application
Name=Text Editor
Exec=gedit --new-window %U
MimeType=text/plain;text/x-csrc;
' ]
  FileKindFixtures class >> viewer [ ^'[Desktop Entry]
Type=Application
Name=Viewer
Exec=view "a b" --name=%c %f
Icon=viewer
MimeType=image/png;text/plain;
' ]
  FileKindFixtures class >> hidden [ ^'[Desktop Entry]
Type=Application
Name=Hidden
Exec=hid %f
Hidden=true
MimeType=text/plain;
' ]
  FileKindFixtures class >> install [
    #('/kd' '/kd/share' '/kd/share/mime' '/kd/share/applications' '/kd/share/applications/kde' '/kd/home' '/kd/home/mime' '/kd/config' '/kd/files') do: [:d |
      (Fs lexists: d) ifFalse: [Fs mkdir: d]].
    Fs write: '/kd/share/mime/globs2' with: self globs.
    Fs write: '/kd/share/mime/magic' with: self magic.
    Fs write: '/kd/home/mime/globs2' with: '60:text/x-mine:*.mine
'.
    Fs write: '/kd/share/applications/editor.desktop' with: self editor.
    Fs write: '/kd/share/applications/kde/viewer.desktop' with: self viewer.
    Fs write: '/kd/share/applications/hidden.desktop' with: self hidden.
    Fs write: '/kd/share/applications/broken.desktop' with: '[Desktop Entry]
Type=Application
Exec=x'.
    Fs write: '/kd/share/applications/mimeinfo.cache' with: '[MIME Cache]
text/plain=editor.desktop;kde-viewer.desktop;hidden.desktop;broken.desktop;
image/png=kde-viewer.desktop;
'.
    Fs write: '/kd/config/mimeapps.list' with: '[Default Applications]
text/plain=kde-viewer.desktop;
[Removed Associations]
image/png=kde-viewer.desktop;
'.
    Fs write: '/kd/files/a.txt' with: 'hello'.
    Fs write: '/kd/files/pic' with: (self bytes: #(137 80 78 71 13 10)).
    Fs write: '/kd/files/thing' with: 'THING...v2'.
    Fs write: '/kd/files/thing1' with: 'THING...v1'.
    Fs write: '/kd/files/blob' with: (self bytes: #(1 2 0 3)).
    Fs write: '/kd/files/plain' with: 'just words'.
    Fs write: '/kd/files/empty' with: ''.
    ^FileKind dataDirs: #('/kd/home' '/kd/share') configDirs: #('/kd/config')
  ]
]

TestCase subclass: MimeGlobsTest [
  | g |
  setUp [ g := MimeGlobs parse: FileKindFixtures globs ]
  names [
    ^#(#('a.txt' 'text/plain') #('A.TXT' 'text/plain') #('x.tar.gz' 'application/x-compressed-tar') #('x.gz' 'application/gzip')
      #('Makefile' 'text/x-makefile') #('makefile' 'text/x-makefile') #('a.c' 'text/x-csrc') #('a.C' 'text/x-c++src')
      #('README.md' 'text/x-readme') #('readme' 'text/x-readme') #('nothing' nil) #('.txt' 'text/plain') #('a.' nil))
  ]
  testNames: pair [
    <data: #names>
    (self expect: (g typeOf: pair first)) to equal: pair last
  ]
  malformed [
    ^#('50:text/plain' '50:text/plain:*.txt:cs:x' 'x:text/plain:*.txt' '1234:text/plain:*.txt' '50:plain:*.txt' '50:text/a/b:*.txt'
       '50:text/plain:' '50:text/plain:a/b' '50:te xt/plain:*.c')
  ]
  testMalformed: line [
    <data: #malformed>
    (self expect: ([MimeGlobs parse: line. #accepted] on: FileKindError do: [:e | e return: #refused])) to equal: #refused
  ]
  testBounds [
    <timeout: 60000>
    (self expect: ([MimeGlobs parse: (String new: MimeGlobs maxBytes + 1 withAll: $#)] on: FileKindError do: [:e | e return: #refused])) to equal: #refused.
    (self expect: ([MimeGlobs parse: 42] on: FileKindError do: [:e | e return: #refused])) to equal: #refused.
    (self expect: (MimeGlobs parse: '') isEmpty) to beTrue
  ]
]

TestCase subclass: MimeMagicTest [
  | m |
  setUp [ m := MimeMagic parse: FileKindFixtures magic ]
  heads [
    ^{{FileKindFixtures bytes: #(137 80 78 71 1). 'image/png'}.
      {'THING...v2'. 'application/x-thing'}.
      {'THING...v1'. nil}.
      {'AZ'. 'application/x-masked'}.
      {'...........MARK'. 'application/x-ranged'}.
      {'................MARK'. nil}.
      {FileKindFixtures bytes: #(52 18 0). 'application/x-word'}.
      {FileKindFixtures bytes: #(18 52 0). nil}.
      {''. nil}}
  ]
  testHeads: pair [
    <data: #heads>
    (self expect: (m typeOfHead: pair first)) to equal: pair last
  ]
  testPriorityOrder [
    (self expect: (m sections collect: [:s | s first]) asArray) to equal: #(80 50 40 30 20).
    (self expect: m extent) to equal: 19
  ]
  malformed [
    | h nl |
    h := 'MIME-Magic' , (String with: (Character value: 0) with: (Character value: 10)).
    nl := String with: (Character value: 10).
    ^{'no header'. 'MIME-Magic' , nl.
      'rule outside'. h , '>0=' , (FileKindFixtures bytes: #(0 1)) , 'a' , nl.
      'bad section'. h , '[50:image/png' , nl.
      'bad type'. h , '[50:png]' , nl.
      'zero length'. h , '[50:a/b]' , nl , '>0=' , (FileKindFixtures bytes: #(0 0)) , nl.
      'truncated value'. h , '[50:a/b]' , nl , '>0=' , (FileKindFixtures bytes: #(0 9)) , 'ab'.
      'no end'. h , '[50:a/b]' , nl , '>0=' , (FileKindFixtures bytes: #(0 1)) , 'aX'.
      'bad word'. h , '[50:a/b]' , nl , '>0=' , (FileKindFixtures bytes: #(0 2)) , 'ab~3' , nl.
      'odd word'. h , '[50:a/b]' , nl , '>0=' , (FileKindFixtures bytes: #(0 3)) , 'abc~2' , nl.
      'huge indent'. h , '[50:a/b]' , nl , '99>0=' , (FileKindFixtures bytes: #(0 1)) , 'a' , nl.
      'huge offset'. h , '[50:a/b]' , nl , '>99999999999=' , (FileKindFixtures bytes: #(0 1)) , 'a' , nl}
  ]
  cases [ | x | x := self malformed. ^(1 to: x size by: 2) collect: [:i | {x at: i. x at: i + 1}] ]
  testMalformed: c [
    <data: #cases>
    (self expect: ([MimeMagic parse: (c at: 2). #accepted] on: FileKindError do: [:e | e return: #refused])) to equal: #refused
  ]
  "a rule past the first 64 KiB is dropped, the file still read"
  testFarRulesDropped [
    | x |
    x := MimeMagic parse: (FileKindFixtures magicFrom: {{50. 'a/b'. {{0. 70000. 'x'. nil. 1. 1}}}}).
    (self expect: x extent) to equal: 0.
    (self expect: (x typeOfHead: 'x')) to beNil
  ]
]

TestCase subclass: DesktopEntryTest [
  entry: text [ ^DesktopEntry id: 'x.desktop' text: text path: '/apps/x.desktop' ]
  testEditor [
    | e |
    e := self entry: FileKindFixtures editor.
    (self expect: e name) to equal: 'Text Editor'.
    (self expect: e mimeTypes) to equal: #('text/plain' 'text/x-csrc').
    (self expect: (e argvsFor: #('/a' '/b'))) to equal: #(#('gedit' '--new-window' '/a' '/b')).
    (self expect: (e argvsFor: #())) to equal: #(#('gedit' '--new-window'))
  ]
  testViewerOneLaunchAFile [
    | e |
    e := self entry: FileKindFixtures viewer.
    (self expect: (e argvsFor: #('/a' '/b'))) to equal: #(#('view' 'a b' '--name=Viewer' '/a') #('view' 'a b' '--name=Viewer' '/b'))
  ]
  execs [
    ^#(#('prog "x\"y" %%' #('prog' 'x"y' '%'))
       #('prog %i %k %d' #('prog' '--icon' 'ic' '/apps/x.desktop'))
       #('prog   spaced    out' #('prog' 'spaced' 'out'))
       #('prog "" %f' #('prog' '' '/a'))
       #('prog a\sb' #('prog' 'a' 'b')))
  ]
  testExec: pair [
    <data: #execs>
    | e |
    e := self entry: '[Desktop Entry]
Type=Application
Name=P
Icon=ic
Exec=' , pair first.
    (self expect: (e argvsFor: #('/a')) first) to equal: pair last
  ]
  testNotLaunchable [
    (self expect: (self entry: FileKindFixtures hidden)) to beNil.
    (self expect: (self entry: '[Desktop Entry]
Type=Link
Name=L
URL=x')) to beNil.
    (self expect: (self entry: '[Desktop Entry]
Type=Application
Name=NoExec')) to beNil
  ]
  malformed [
    ^#('Type=Application' '[Other]
Type=Application' '[Desktop Entry]
Name=n
Exec=x' '[Desktop Entry]
Type=Application
Exec=x' '[Desktop Entry]
Type=Application
Name=n
Exec="unterminated' '[Desktop Entry]
Type=Application
Name=n
Exec=%f prog' '[Desktop Entry]
Type=Application
Name=n
Exec=prog %z' '[Desktop Entry]
Type=Application
Name=n
Exec=prog --x=%F' '[Desktop Entry]
Type=Application
Name=n
Exec=prog %' '[Desktop Entry]
Type=Application
Name=n
Exec=' '[Desktop Entry
Type=Application' '[Desktop Entry]
bad key!=1' '[Desktop Entry]
novalue')
  ]
  testMalformed: text [
    <data: #malformed>
    (self expect: ([self entry: text. #accepted] on: DesktopEntryError do: [:e | e return: #refused])) to equal: #refused
  ]
  testBounds [
    (self expect: ([self entry: (String new: DesktopEntry maxBytes + 1 withAll: $#)] on: DesktopEntryError do: [:e | e return: #refused])) to equal: #refused.
    (self expect: ([self entry: '[Desktop Entry]
Type=Application
Name=n
Exec=' , (String new: 5000 withAll: $a)] on: DesktopEntryError do: [:e | e return: #refused])) to equal: #refused.
    (self expect: ([self entry: '[Desktop Entry]
Type=Application
Name=n
Exec=' , ((1 to: 300) inject: 'p' into: [:a :i | a , ' x'])] on: DesktopEntryError do: [:e | e return: #refused])) to equal: #refused
  ]
  testKeyFileValues [
    (self expect: (KeyFile list: 'a;b\;c;;d')) to equal: #('a' 'b;c' 'd').
    (self expect: (KeyFile unescape: 'a\sb\\c\q')) to equal: 'a b\c\q'.
    (self expect: ((KeyFile group: 'G' in: (KeyFile parse: '# c
[G]
k = v
k=w
k[fr]=x
' maxBytes: 1000)) at: 'k')) to equal: 'v'
  ]
]

TestCase subclass: FileKindTest [
  | kinds |
  setUp [ MemFsControl reset. kinds := FileKindFixtures install ]
  tearDown [ FileKind reset. MemFsControl reset ]
  entry: p [ ^FileEntry path: p ]
  testFromNamesThenContents [
    (self expect: (kinds typeOf: (self entry: '/kd/files/a.txt'))) to equal: 'text/plain'.
    (self expect: (kinds typeOf: (self entry: '/kd/files/pic'))) to equal: 'image/png'.
    (self expect: (kinds typeOf: (self entry: '/kd/files/thing'))) to equal: 'application/x-thing'.
    (self expect: (kinds typeOf: (self entry: '/kd/files/thing1'))) to equal: 'text/plain'.
    (self expect: (kinds typeOf: (self entry: '/kd/files/blob'))) to equal: 'application/octet-stream'.
    (self expect: (kinds typeOf: (self entry: '/kd/files/empty'))) to equal: 'application/x-zerosize'.
    (self expect: (kinds typeOf: (self entry: '/kd/files'))) to equal: 'inode/directory'.
    (self expect: (kinds typeOf: (self entry: '/kd/files/pic') content: false)) to beNil
  ]
  "the user's data folder comes first and adds to the system's"
  testDataFoldersMerge [
    (self expect: (kinds typeOfName: 'x.mine')) to equal: 'text/x-mine'.
    (self expect: (kinds typeOfName: 'x.png')) to equal: 'image/png'
  ]
  "without shared-mime-info: the built-in table, contents still by text or binary"
  testBuiltinFallback [
    | k |
    k := FileKind dataDirs: #('/nowhere') configDirs: #().
    (self expect: (k typeOfName: 'a.PDF')) to equal: 'application/pdf'.
    (self expect: (k typeOfName: 'a.tar.gz')) to equal: 'application/x-compressed-tar'.
    (self expect: (k typeOf: (self entry: '/kd/files/plain'))) to equal: 'text/plain'.
    (self expect: (k applicationsFor: 'text/plain')) to equal: #()
  ]
  "a broken globs2 or magic is left out (the built-in table then)"
  testBrokenDataIsLeftOut [
    | k |
    Fs write: '/kd/share/mime/globs2' with: 'not globs'.
    Fs write: '/kd/share/mime/magic' with: 'not magic'.
    Fs write: '/kd/home/mime/globs2' with: ''.
    k := FileKind dataDirs: #('/kd/home' '/kd/share') configDirs: #().
    (self expect: (k typeOfName: 'a.png')) to equal: 'image/png'.
    (self expect: (k typeOf: (self entry: '/kd/files/thing'))) to equal: 'text/plain'
  ]
  testApplications [
    (self expect: ((kinds applicationsFor: 'text/plain') collect: [:e | e id])) to equal: #('kde-viewer.desktop' 'editor.desktop').
    (self expect: ((kinds applicationsFor: 'text/x-csrc') collect: [:e | e id])) to equal: #('kde-viewer.desktop' 'editor.desktop').
    (self expect: (kinds applicationsFor: 'image/png')) to equal: #().
    (self expect: (kinds apps defaultFor: 'text/plain') name) to equal: 'Viewer'.
    (self expect: (kinds apps entryAt: '../x.desktop')) to beNil
  ]
  testDescriptionsAndGlyphs [
    (self expect: (FileKind describe: 'image/png')) to equal: 'PNG image'.
    (self expect: (FileKind describe: 'text/x-csrc')) to equal: 'csrc text'.
    (self expect: (FileKind describe: 'application/vnd.oasis.opendocument.text')) to equal: 'text file'.
    (self expect: (FileKind describe: 'application/pdf')) to equal: 'PDF document'.
    (self expect: (FileKind categoryOf: 'application/x-compressed-tar')) to equal: #archive.
    (self expect: (FileKind glyphOf: #archive)) to equal: '▦ '.
    (self expect: (FileKind glyphOf: #other)) to equal: '  '
  ]
  testPlatformFolders [
    | d |
    d := Platform current dataDirectories.
    (self expect: (d allSatisfy: [:x | x first = $/])) to beTrue.
    (self expect: d size) to beAtMost: 16
  ]
]

"Kinds in the file manager, and Launch with"
TestCase subclass: FileKindsViewTest [
  | desktop app |
  setUp [
    Processor timeSlice: 0.
    MemFsControl reset.
    FileKind current: FileKindFixtures install.
    desktop := Desktop on: (Screen width: 120 height: 24).
    app := desktop launch: FileManager.
    app go: '/kd/files'.
    self settle
  ]
  tearDown [ app listing isNil ifFalse: [app listing cancel]. app watcher isNil ifFalse: [app watcher stop]. FileKind reset. MemFsControl reset ]
  settle [
    | t |
    t := Delay clock.
    [(app isLoaded and: [app submitted isEmpty]) or: [Delay clock - t > 3000000]] whileFalse: [(Delay forMilliseconds: 1) wait]
  ]
  screenHas: s [ desktop draw. ^desktop screen lines anySatisfy: [:l | (l indexOfSubstring: s) > 0] ]
  testKindsAndGlyphs [
    (self expect: (self screenHas: 'plain text')) to beTrue.
    (self expect: (self screenHas: '≡ a.txt')) to beTrue.
    "the listing reads no contents: pic has no kind word from its bytes"
    (self expect: (self screenHas: 'PNG image')) to beFalse
  ]
  testPropertiesReadContents [
    (self expect: (FileManager kindTextOf: (FileEntry path: '/kd/files/pic'))) to equal: 'PNG image (image/png)'.
    (self expect: (FileManager kindTextOf: (FileEntry path: '/kd/files/a.txt'))) to equal: 'plain text (text/plain)'
  ]
  testLaunchWithLists [
    | d |
    app content selectName: 'a.txt'.
    d := app launchWith.
    (self expect: (d body items collect: [:c | app labelOfChoice: c]) asArray) to equal: {TextEditor appName , ' (internal)'. 'Viewer'. 'Text Editor'}.
    d cancel
  ]
  "an internal tool opens the file; a host application that cannot start is said, not raised"
  testLaunchWithChoices [
    | d r |
    app content selectName: 'a.txt'.
    d := app launchWith.
    r := app open: #('/kd/files/a.txt') with: d body items last.
    (self expect: r) to beNil.
    (self expect: app lastMessage notNil) to beTrue.
    d cancel
  ]
]

"Launch with and the kind glyphs painted natively in both themes"
TestCase subclass: FileKindsNativeTest [
  | device desktop app |
  variants [ ^#(#platine #nuit) ]
  setUpFor: variant [
    Processor timeSlice: 0.
    MemFsControl reset.
    FileKind current: FileKindFixtures install.
    device := NativeCellDevice on: DisplaySession simulated settings: (UiSettings new variant: variant; yourself).
    device openTitle: 'files' columns: 80 rows: 18.
    desktop := Desktop on: (Screen width: 80 height: 18).
    desktop device: device.
    app := desktop launch: FileManager.
    app go: '/kd/files'.
    [app isLoaded] whileFalse: [(Delay forMilliseconds: 1) wait].
    self fullRepaintChecksum
  ]
  tearDown [
    app isNil ifFalse: [app listing isNil ifFalse: [app listing cancel]. app watcher isNil ifFalse: [app watcher stop]].
    device isNil ifFalse: [device close].
    FileKind reset.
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
  testLaunchWithPaint: variant [
    <data: #variants>
    <timeout: 120000>
    | sums d |
    self setUpFor: variant.
    sums := OrderedCollection new.
    sums add: self checkPaint.
    app content selectName: 'a.txt'.
    d := app launchWith.
    sums add: self checkPaint.
    d cancel.
    (self expect: sums asSet size) to equal: 2.
    (self expect: device session remoteChecksum) to equal: (DisplaySimulator checksumOf: device painter form)
  ]
]
