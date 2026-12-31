"Corbeille : rm (path: tree: matching:) y met les fichiers au lieu de les supprimer ; rm forever:
 supprime pour de bon. Commande trash : contenu, restore:, empty.
 Linux (et autres Unix) : spécification freedesktop.org (celle de Nautilus, Dolphin, gio trash) —
 $XDG_DATA_HOME/Trash (sinon ~/.local/share/Trash), fichier dans files/NOM et sa description dans
 info/NOM.trashinfo ([Trash Info], Path= chemin absolu encodé en %XX, DeletionDate= heure locale
 AAAA-MM-JJTHH:MM:SS) écrite avant le déplacement, NOM rendu unique (« nom 2.ext ») ; les
 gestionnaires de fichiers voient donc ces fichiers et savent les restaurer.
 macOS : ~/.Trash (le Finder les montre) ; le chemin d'origine est noté dans ~/.st/trash-macos
 (nom, chemin, date par ligne) pour trash restore: (le « Remettre » du Finder ne les connaît pas).
 Un fichier sur un autre système de fichiers que la corbeille (rename : EXDEV) est copié (liens,
 droits gardés) puis supprimé."
"An error of a trash description (a .trashinfo, the macOS index): the only error their parsers raise"
Error subclass: TrashInfoError [
  description [ ^'malformed trash information' ]
]

"The trash descriptions, untrusted bytes written by other programs: a .trashinfo ([Trash Info] then
 Path= and DeletionDate=) and the macOS index ~/.st/trash-macos (lines name TAB path TAB date).
 Bounds: 16 KiB a description, 4096 bytes a decoded path, 1 MiB and 10 000 lines for the index. Path
 is strictly %XX-decoded (two hex digits) and must be absolute, without NUL nor . or .. segments; a
 DeletionDate that is not AAAA-MM-JJTHH:MM:SS is an unknown date. Only TrashInfoError is raised."
Object subclass: TrashInfo [
  TrashInfo class >> maxBytes [ ^16384 ]
  TrashInfo class >> maxPath [ ^4096 ]
  TrashInfo class >> maxIndexBytes [ ^1048576 ]
  TrashInfo class >> maxIndexLines [ ^10000 ]
  TrashInfo class >> fail: aString [ ^TrashInfoError new signal: aString ]
  "{path. date (or nil)} of a .trashinfo text"
  TrashInfo class >> parse: aString [
    | group path date seen |
    aString isString ifFalse: [^self fail: 'not a text'].
    aString size > self maxBytes ifTrue: [^self fail: 'too large'].
    group := nil. seen := false.
    aString splitLines do: [:l0 | | l i k v |
      l := (l0 notEmpty and: [l0 last value = 13]) ifTrue: [l0 copyFrom: 1 to: l0 size - 1] ifFalse: [l0].
      (l isEmpty or: [l first = $#]) ifFalse: [
        l first = $[
          ifTrue: [
            (seen not and: [l ~= '[Trash Info]']) ifTrue: [^self fail: 'not a trash description'].
            seen := true. group := l]
          ifFalse: [
            seen ifFalse: [^self fail: 'not a trash description'].
            group = '[Trash Info]' ifTrue: [
              i := l indexOf: $=.
              i = 0 ifTrue: [^self fail: 'not a key'].
              k := l copyFrom: 1 to: i - 1. v := l copyFrom: i + 1 to: l size.
              k = 'Path' ifTrue: [path isNil ifFalse: [^self fail: 'two paths']. path := self decodePath: v].
              k = 'DeletionDate' ifTrue: [date := self dateOrNil: v]]]]].
    path isNil ifTrue: [^self fail: 'no Path'].
    ^{path. date}
  ]
  TrashInfo class >> hex: c [
    | v |
    v := c value.
    (v between: 48 and: 57) ifTrue: [^v - 48].
    (v between: 65 and: 70) ifTrue: [^v - 55].
    (v between: 97 and: 102) ifTrue: [^v - 87].
    ^self fail: 'bad percent escape'
  ]
  TrashInfo class >> decodePath: aString [
    | w i p |
    aString size > (self maxPath * 3) ifTrue: [^self fail: 'path too long'].
    w := WriteStream on: (String new: aString size).
    i := 1.
    [i <= aString size] whileTrue: [| c |
      c := aString at: i.
      c = $%
        ifTrue: [
          i + 2 > aString size ifTrue: [^self fail: 'bad percent escape'].
          w nextPut: (Character value: (self hex: (aString at: i + 1)) * 16 + (self hex: (aString at: i + 2))).
          i := i + 3]
        ifFalse: [w nextPut: c. i := i + 1]].
    p := w contents.
    self checkPath: p.
    ^p
  ]
  "an absolute path without NUL nor . or .. segments, at most maxPath bytes"
  TrashInfo class >> checkPath: p [
    (p isEmpty or: [p first ~= $/]) ifTrue: [^self fail: 'not an absolute path'].
    p size > self maxPath ifTrue: [^self fail: 'path too long'].
    (p includes: (Character value: 0)) ifTrue: [^self fail: 'NUL in a path'].
    ((p splitOn: $/) anySatisfy: [:seg | seg = '.' or: [seg = '..']]) ifTrue: [^self fail: 'dot segment in a path'].
    ^p
  ]
  "AAAA-MM-JJTHH:MM:SS, or nil"
  TrashInfo class >> dateOrNil: aString [
    aString size = 19 ifFalse: [^nil].
    1 to: 19 do: [:i | | c ok |
      c := aString at: i.
      ok := (#(5 8) includes: i) ifTrue: [c = $-] ifFalse: [
        i = 11 ifTrue: [c = $T] ifFalse: [
          (#(14 17) includes: i) ifTrue: [c = $:] ifFalse: [c isDigit]]].
      ok ifFalse: [^nil]].
    ^aString
  ]
  "the macOS index: name -> {name. path. date}; a malformed line is left out (its item has an unknown
   origin)"
  TrashInfo class >> parseIndex: aString [
    | d n |
    aString isString ifFalse: [^self fail: 'not a text'].
    aString size > self maxIndexBytes ifTrue: [^self fail: 'index too large'].
    d := Dictionary new. n := 0.
    aString splitLines do: [:l | | f |
      n := n + 1.
      n > self maxIndexLines ifTrue: [^self fail: 'too many lines'].
      f := l splitOn: (Character value: 9).
      (f size = 3 and: [(f at: 1) notEmpty and: [((f at: 1) includes: $/) not]]) ifTrue: [
        ([self checkPath: (f at: 2)] on: TrashInfoError do: [:e | e return: nil]) isNil ifFalse: [
          d at: (f at: 1) put: {f at: 1. f at: 2. self dateOrNil: (f at: 3)}]]].
    ^d
  ]
]

Object subclass: TrashItem [
  | name path date |
  TrashItem class >> name: n path: p date: d [ ^self new setName: n path: p date: d ]
  setName: n path: p date: d [ name := n. path := p. date := d ]
  "nom dans la corbeille"
  name [ ^name ]
  "chemin d'origine (nil s'il n'est pas connu)"
  path [ ^path ]
  "date de la mise à la corbeille, AAAA-MM-JJTHH:MM:SS (heure locale ; nil si inconnue)"
  date [ ^date ]
  trashPath [ ^Fs join: Trash filesDir with: name ]
  printOn: aStream [
    aStream nextPutAll: name.
    path isNil ifFalse: [aStream nextPutAll: '  ← '; nextPutAll: path].
    date isNil ifFalse: [| d | d := date copy. 1 to: d size do: [:i | (d at: i) = $T ifTrue: [d at: i put: $ ]]. aStream nextPutAll: '  ('; nextPutAll: d; nextPut: $)]
  ]
  shellString [ ^self printString ]
]

Object subclass: Trash [
  Style := nil.
  "#freedesktop ou #mac (détecté : macOS si /System/Library/CoreServices/SystemVersion.plist)"
  Trash class >> style [ ^Style ifNil: [(Fs exists: '/System/Library/CoreServices/SystemVersion.plist') ifTrue: [#mac] ifFalse: [#freedesktop]] ]
  "nil : détecté (tests : #mac pour essayer la forme de macOS)"
  Trash class >> style: aSymbol [ Style := aSymbol ]
  Trash class >> isMac [ ^self style == #mac ]
  "répertoire de la corbeille"
  Trash class >> home [
    | x |
    self isMac ifTrue: [^Fs absolute: '~/.Trash'].
    x := Fs getenv: 'XDG_DATA_HOME'.
    ^(x isNil or: [x isEmpty or: [(x at: 1) ~= $/]])
      ifTrue: [Fs absolute: '~/.local/share/Trash']
      ifFalse: [Fs join: (Fs absolute: x) with: 'Trash']
  ]
  Trash class >> filesDir [ ^self isMac ifTrue: [self home] ifFalse: [Fs join: self home with: 'files'] ]
  Trash class >> infoDir [ ^Fs join: self home with: 'info' ]
  Trash class >> macIndex [ ^Fs absolute: '~/.st/trash-macos' ]
  Trash class >> ensureDirs [
    (Fs exists: self filesDir) ifFalse: [Mkdir new parents: self filesDir].
    self isMac
      ifTrue: [(Fs exists: (Fs dirname: self macIndex)) ifFalse: [Mkdir new parents: (Fs dirname: self macIndex)]]
      ifFalse: [(Fs exists: self infoDir) ifFalse: [Mkdir new parents: self infoDir]]
  ]

  "--- mettre à la corbeille ; rend le TrashItem"
  Trash class >> put: aPath [ ^self put: aPath mover: [:from :to | self move: from to: to] ]
  "same, the move done by aBlock value: from value: to (an IoTrashJob moves in chunks)"
  Trash class >> put: aPath mover: aBlock [
    | p name item |
    p := Fs absolute: aPath.
    Fs lkind: p.
    (p = '/' or: [p = self home or: [(self home startsWith: p , '/') or: [p startsWith: self home , '/']]])
      ifTrue: [^FileError code: 22 path: aPath].
    self ensureDirs.
    name := self uniqueName: (Fs basename: p).
    item := TrashItem name: name path: p date: self now.
    self isMac
      ifTrue: [aBlock value: p value: (Fs join: self filesDir with: name). self noteMac: item]
      ifFalse: [
        "la description d'abord (spécification) ; retirée si le déplacement échoue"
        Fs write: (self infoPathOf: name) with: (self infoText: item).
        [aBlock value: p value: (Fs join: self filesDir with: name)]
          ifCurtailed: [[Fs unlink: (self infoPathOf: name)] on: Error do: [:e | nil]]].
    ^item
  ]
  "déplace ; sur un autre système de fichiers (EXDEV 18) : copie puis suppression"
  Trash class >> move: from to: to [
    [Fs rename: from to: to] on: FileError do: [:e |
      e code = 18 ifFalse: [^e pass].
      self copyTree: from to: to.
      Rm new forever: from]
  ]
  "copie d'un arbre en gardant liens symboliques et droits"
  Trash class >> copyTree: from to: to [
    | k |
    k := Fs lkind: from.
    k = 2 ifTrue: [^Fs symlink: (Fs readlink: from) at: to].
    k = 1 ifTrue: [
      Fs mkdir: to.
      (Fs names: from) do: [:n | self copyTree: (Fs join: from with: n) to: (Fs join: to with: n)].
      ^[Fs chmod: to to: (Fs mode: from)] on: Error do: [:e | nil]].
    Fs write: to with: (Fs read: from).
    [Fs chmod: to to: (Fs mode: from)] on: Error do: [:e | nil]
  ]
  "nom libre dans la corbeille : nom, puis « nom 2.ext », « nom 3.ext »…"
  Trash class >> uniqueName: aName [ ^IoJob freeName: aName taken: [:n | self isTaken: n] ]
  Trash class >> isTaken: aName [
    (Fs lexists: (Fs join: self filesDir with: aName)) ifTrue: [^true].
    ^self isMac not and: [Fs exists: (self infoPathOf: aName)]
  ]
  Trash class >> infoPathOf: aName [ ^Fs join: self infoDir with: aName , '.trashinfo' ]
  "heure locale AAAA-MM-JJTHH:MM:SS"
  Trash class >> now [
    | s t two |
    s := Fs localSeconds.
    t := s \\ 86400.
    two := [:n | n < 10 ifTrue: ['0' , n printString] ifFalse: [n printString]].
    ^(Date fromDays: s // 86400) isoString , 'T' , (two value: t // 3600) , ':' , (two value: t \\ 3600 // 60) , ':' , (two value: t \\ 60)
  ]
  Trash class >> infoText: anItem [
    | nl |
    nl := String with: (Character value: 10).
    ^'[Trash Info]' , nl , 'Path=' , (self encodePath: anItem path) , nl , 'DeletionDate=' , anItem date , nl
  ]
  "octets hors de [A-Za-z0-9-._~/] en %XX (RFC 2396, comme le demande la spécification)"
  Trash class >> encodePath: aString [
    | w |
    w := WriteStream on: (String new: aString size).
    aString do: [:c | | v |
      v := c value.
      ((v between: 65 and: 90) or: [(v between: 97 and: 122) or: [(v between: 48 and: 57) or: ['-._~/' includes: c]]])
        ifTrue: [w nextPut: c]
        ifFalse: [w nextPut: $%; nextPutAll: ((v printString: 16) size = 1 ifTrue: ['0' , (v printString: 16)] ifFalse: [v printString: 16])]].
    ^w contents
  ]
  Trash class >> decodePath: aString [
    | w i |
    w := WriteStream on: (String new: aString size).
    i := 1.
    [i <= aString size] whileTrue: [| c v |
      c := aString at: i.
      (c = $% and: [i + 2 <= aString size and: [(v := Integer readFrom: (aString copyFrom: i + 1 to: i + 2) radix: 16) notNil]])
        ifTrue: [w nextPut: (Character value: v). i := i + 3]
        ifFalse: [w nextPut: c. i := i + 1]].
    ^w contents
  ]
  "macOS : ligne nom TAB chemin TAB date"
  Trash class >> noteMac: anItem [
    | t |
    t := String with: (Character value: 9).
    [Fs append: self macIndex with: anItem name , t , anItem path , t , anItem date , (String with: (Character value: 10))]
      on: Error do: [:e | nil]
  ]
  "the macOS index (bounded parser: an index too large or unreadable gives no origins)"
  Trash class >> macRecords [
    (Fs exists: self macIndex) ifFalse: [^Dictionary new].
    ^[(Fs size: self macIndex) > TrashInfo maxIndexBytes
        ifTrue: [Dictionary new]
        ifFalse: [TrashInfo parseIndex: (Fs read: self macIndex)]]
      on: TrashInfoError, FileError do: [:e | e return: Dictionary new]
  ]
  Trash class >> saveMacRecords: aDictionary [
    | w t |
    t := String with: (Character value: 9).
    w := WriteStream on: String new.
    aDictionary do: [:f | w nextPutAll: (f at: 1); nextPutAll: t; nextPutAll: (f at: 2); nextPutAll: t; nextPutAll: ((f at: 3) ifNil: ['']); nl].
    Fs write: self macIndex with: w contents
  ]

  "--- contenu, restauration, vidage"
  "TrashItem du plus récent au plus ancien (ceux dont on ignore la date à la fin)"
  Trash class >> items [
    | r |
    (Fs exists: self filesDir) ifFalse: [^#()].
    r := self isMac ifTrue: [self macItems] ifFalse: [self freedesktopItems].
    ^r asArray sort: [:a :b | b date isNil or: [a date notNil and: [a date >= b date]]]
  ]
  Trash class >> freedesktopItems [
    | r |
    r := OrderedCollection new.
    (Fs exists: self infoDir) ifFalse: [^r].
    (Fs names: self infoDir) do: [:n |
      ((n endsWith: '.trashinfo') and: [n size > 10]) ifTrue: [| name path date |
        name := n copyFrom: 1 to: n size - 10.
        (Fs lexists: (Fs join: self filesDir with: name)) ifTrue: [| info |
          "untrusted: a description too large, unreadable or malformed gives an unknown origin"
          info := [| f |
              f := Fs join: self infoDir with: n.
              (Fs size: f) > TrashInfo maxBytes ifTrue: [nil] ifFalse: [TrashInfo parse: (Fs read: f)]]
            on: TrashInfoError, FileError do: [:e | e return: nil].
          info isNil ifFalse: [path := info first. date := info last].
          r add: (TrashItem name: name path: path date: date)]]].
    ^r
  ]
  Trash class >> macItems [
    | rec |
    rec := self macRecords.
    ^((Fs names: self filesDir) reject: [:n | n = '.DS_Store' or: [n = '.localized']]) collect: [:n | | f |
      f := rec at: n ifAbsent: [nil].
      TrashItem name: n path: (f ifNotNil: [:x | x at: 2]) date: (f ifNotNil: [:x | x at: 3])]
  ]
  "élément de la corbeille par son nom, ou par son chemin d'origine (le plus récent)"
  Trash class >> itemNamed: aString [
    | all p |
    all := self items.
    (all detect: [:x | x name = aString] ifNone: [nil]) ifNotNil: [:x | ^x].
    p := Fs absolute: aString.
    ^all detect: [:x | x path = p] ifNone: [FileError code: 2 path: aString]
  ]
  "remet à sa place (rend son chemin) ; refusé si quelque chose y est déjà (EEXIST)"
  Trash class >> restore: nameOrPath [ ^self restore: nameOrPath mover: [:from :to | self move: from to: to] ]
  "same, the move done by aBlock value: from value: to"
  Trash class >> restore: nameOrPath mover: aBlock [
    | item rec |
    item := self itemNamed: nameOrPath.
    item path isNil ifTrue: [^RunError signal: 'trash: original place of ' , item name , ' unknown (use the Finder)'].
    (Fs lexists: item path) ifTrue: [^FileError code: 17 path: item path].
    (Fs exists: (Fs dirname: item path)) ifFalse: [Mkdir new parents: (Fs dirname: item path)].
    aBlock value: item trashPath value: item path.
    self isMac
      ifTrue: [rec := self macRecords. rec removeKey: item name ifAbsent: [nil]. self saveMacRecords: rec]
      ifFalse: [[Fs unlink: (self infoPathOf: item name)] on: Error do: [:e | nil]].
    ^item path
  ]
  "forgets the description of an item (restored or deleted for good)"
  Trash class >> forget: anItem [
    | rec |
    self isMac
      ifTrue: [rec := self macRecords. (rec includesKey: anItem name) ifTrue: [rec removeKey: anItem name. self saveMacRecords: rec]]
      ifFalse: [[Fs unlink: (self infoPathOf: anItem name)] on: FileError do: [:e | nil]]
  ]
  "vide la corbeille (pour de bon) ; rend le nombre d'éléments supprimés"
  Trash class >> empty [
    | n |
    (Fs exists: self filesDir) ifFalse: [^0].
    n := 0.
    ((Fs names: self filesDir) reject: [:x | self isMac and: [x = '.DS_Store' or: [x = '.localized']]]) do: [:x |
      Rm new forever: (Fs join: self filesDir with: x). n := n + 1].
    self isMac
      ifTrue: [(Fs exists: self macIndex) ifTrue: [Fs unlink: self macIndex]]
      ifFalse: [(Fs exists: self infoDir) ifTrue: [(Fs names: self infoDir) do: [:x | Fs unlink: (Fs join: self infoDir with: x)]]].
    ^n
  ]
]

Fs class extend [
  "existe, lien symbolique cassé compris"
  lexists: p [ ^(self sys: 16 a: p b: nil) >= 0 ]
]

Rm extend [
  helpText [ ^'rm path: p           move a file or directory to the trash (Linux: freedesktop trash,
                      seen by the file managers; macOS: ~/.Trash)
  rm tree: p          same (kept for compatibility)
  rm matching: glob   move the files matching a pattern to the trash
  rm forever: p       remove for good (a directory with its contents)
  rm foreverMatching: glob   remove for good the files matching a pattern
  see also: trash (contents, restore:, empty)' ]
  "a trash job of the I/O manager, run in this process (undoable by io undo)"
  path: p [ (IoTrashJob sources: {p}) onError: #fail; runInShell. ^p ]
  tree: p [ ^self path: p ]
  "supprime pour de bon (un répertoire avec son contenu ; les liens symboliques ne sont pas suivis) :
   une tâche de suppression, interrompue par Ctrl-C"
  forever: p [
    Fs lkind: p.
    (IoDeleteJob sources: {p}) onError: #fail; runInShell.
    ^p
  ]
  foreverMatching: glob [
    | r |
    r := OrderedCollection new.
    (Glob expand: glob) do: [:p | self forever: p. r add: p].
    ^r
  ]
]

Command subclass: TrashCommand [
  helpText [ ^'trash               contents of the trash, most recent first (name ← original path (date))
  trash restore: name  put back an item (by its name in the trash, or its original path)
  trash empty          empty the trash for good; answers the number of items removed
  trash put: path      move to the trash (same as rm path:)
  trash where          the trash directory' ]
  value [ ^Trash items asOrderedCollection ]
  restore: aString [ ^Trash restore: aString ]
  empty [ ^Trash empty ]
  put: aPath [ ^Trash put: aPath ]
  where [ ^Trash home ]
]

Eval [ Smalltalk at: 'trash' put: TrashCommand new ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Command Date Dictionary Error FileError Fs Glob Integer IoDeleteJob IoJob IoTrashJob Mkdir Object OrderedCollection Rm
  RunError Smalltalk String WriteStream"
