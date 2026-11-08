"Noyau : système de fichiers (Fs), entrées de fichiers (FileEntry) et commandes du shell (ls, cd, cp, ...)"

Object extend [
  "erreur sans trace (voir prim 136)"
  primFail: aString [ <primitive: 136> ^nil ]
]

Error subclass: FileError [
  | code |
  FileError class >> code: c path: p [ ^self new setCode: c; signal: p , ': ' , (self describe: c) ]
  FileError class >> describe: c [
    c = 2 ifTrue: [^'No such file or directory'].
    c = 13 ifTrue: [^'Permission denied'].
    c = 17 ifTrue: [^'File exists'].
    c = 18 ifTrue: [^'Invalid cross-device link'].
    c = 20 ifTrue: [^'Not a directory'].
    c = 21 ifTrue: [^'Is a directory'].
    c = 22 ifTrue: [^'Invalid argument'].
    c = 38 ifTrue: [^'Not supported'].
    c = 39 ifTrue: [^'Directory not empty'].
    ^'I/O error ' , c printString
  ]
  setCode: c [ code := c ]
  code [ ^code ]
  description [ ^'File error' ]
  defaultAction [ ^self primFail: self messageText ]
]

String extend [
  padLeft: n [ self size >= n ifTrue: [^self]. ^(String new: n - self size withAll: Character space) , self ]
  padRight: n [ self size >= n ifTrue: [^self]. ^self , (String new: n - self size withAll: Character space) ]
  "lignes séparées par des retours à la ligne (la dernière sans retour est conservée)"
  splitLines [
    | r start |
    r := OrderedCollection new. start := 1.
    1 to: self size do: [:i |
      (self at: i) value = 10 ifTrue: [r add: (self copyFrom: start to: i - 1). start := i + 1]].
    start <= self size ifTrue: [r add: (self copyFrom: start to: self size)].
    ^r
  ]
]

"Système d'exploitation : appels système (instruction Sys) ; toutes les erreurs lèvent FileError"
Object subclass: Fs [
  Status := 0.
  Fs class >> primSys: op a: a b: b [ <primitive: 134> ^-38 ]
  Fs class >> primFetch [ <primitive: 135> ^'' ]

  "chemin avec ~ remplacé par $HOME"
  Fs class >> expand: p [
    | home |
    p isNil ifTrue: [^p].
    (p size > 0 and: [(p at: 1) = $~ and: [p size = 1 or: [(p at: 2) = $/]]]) ifFalse: [^p].
    home := self getenv: 'HOME'.
    home isNil ifTrue: [^p].
    ^home , (p copyFrom: 2 to: p size)
  ]
  Fs class >> sys: op a: a b: b [
    | pa pb |
    pa := (op = 14 or: [op = 15]) ifTrue: [a] ifFalse: [self expand: a].
    pb := op = 10 ifTrue: [self expand: b] ifFalse: [b].
    ^self primSys: op a: pa b: pb
  ]
  Fs class >> call: op a: a b: b [
    | r |
    r := self sys: op a: a b: b.
    r < 0 ifTrue: [^FileError code: 0 - r path: (a ifNil: [''])].
    ^r
  ]
  Fs class >> data: op a: a b: b [ self call: op a: a b: b. ^self primFetch ]

  Fs class >> cwd [ ^self data: 1 a: nil b: nil ]
  "répertoire courant, ou nil si le système n'en fournit pas"
  Fs class >> cwdOrNil [ ^(self primSys: 1 a: nil b: nil) < 0 ifTrue: [nil] ifFalse: [self primFetch] ]
  Fs class >> chdir: p [ ^self call: 2 a: p b: nil ]
  "0 fichier, 1 répertoire"
  Fs class >> kind: p [ ^self call: 3 a: p b: nil ]
  "0 fichier, 1 répertoire, 2 lien symbolique (sans le suivre)"
  Fs class >> lkind: p [ ^self call: 16 a: p b: nil ]
  Fs class >> size: p [ ^self call: 4 a: p b: nil ]
  "secondes depuis le 1er janvier 1970 (UTC)"
  Fs class >> mtime: p [ ^self call: 5 a: p b: nil ]
  Fs class >> exists: p [ ^(self sys: 3 a: p b: nil) >= 0 ]
  Fs class >> isDirectory: p [ ^(self sys: 3 a: p b: nil) = 1 ]
  "noms (triés) du contenu d'un répertoire"
  Fs class >> names: p [
    | raw r start |
    raw := self data: 6 a: p b: nil.
    r := OrderedCollection new. start := 1.
    1 to: raw size do: [:i |
      (raw at: i) value = 0 ifTrue: [r add: (raw copyFrom: start to: i - 1). start := i + 1]].
    ^r
  ]
  Fs class >> mkdir: p [ ^self call: 7 a: p b: nil ]
  Fs class >> unlink: p [ ^self call: 8 a: p b: nil ]
  Fs class >> rmdir: p [ ^self call: 9 a: p b: nil ]
  Fs class >> rename: from to: to [ ^self call: 10 a: from b: to ]
  Fs class >> read: p [ ^self data: 11 a: p b: nil ]
  Fs class >> write: p with: aString [ ^self call: 12 a: p b: aString ]
  Fs class >> append: p with: aString [ ^self call: 13 a: p b: aString ]
  "exécute une commande par sh (stdin fermé, erreurs fusionnées) ; renvoie la sortie, le code de sortie est dans `status`"
  Fs class >> run: cmd [
    Status := self sys: 14 a: cmd b: nil.
    Status < 0 ifTrue: [^FileError code: 0 - Status path: cmd].
    ^self primFetch
  ]
  Fs class >> status [ ^Status ]
  "valeur d'une variable d'environnement, ou nil"
  Fs class >> getenv: name [ ^(self sys: 15 a: name b: nil) < 0 ifTrue: [nil] ifFalse: [self primFetch] ]

  "--- chemins"
  Fs class >> basename: p [
    | e i |
    e := p size.
    [e > 1 and: [(p at: e) = $/]] whileTrue: [e := e - 1].
    i := e.
    [i > 0 and: [(p at: i) ~= $/]] whileTrue: [i := i - 1].
    e = i ifTrue: [^p].
    ^p copyFrom: i + 1 to: e
  ]
  Fs class >> dirname: p [
    | e i |
    e := p size.
    [e > 1 and: [(p at: e) = $/]] whileTrue: [e := e - 1].
    i := e.
    [i > 0 and: [(p at: i) ~= $/]] whileTrue: [i := i - 1].
    i = 0 ifTrue: [^'.'].
    i = 1 ifTrue: [^'/'].
    ^p copyFrom: 1 to: i - 1
  ]
  Fs class >> join: dir with: name [
    (name size > 0 and: [(name at: 1) = $/]) ifTrue: [^name].
    (dir isEmpty or: [(dir at: dir size) = $/]) ifTrue: [^dir , name].
    ^dir , '/' , name
  ]
]

"Un fichier ou répertoire avec ses attributs (instantané au moment de la création)"
Object subclass: FileEntry [
  | path label isDir size modified |
  FileEntry class >> path: p [ ^self path: p label: (Fs basename: p) ]
  FileEntry class >> path: p label: l [ ^self basicNew setPath: p label: l ]
  "entrées d'un répertoire (cachées incluses si hidden)"
  FileEntry class >> entriesIn: dir hidden: hidden [
    | r |
    r := OrderedCollection new.
    (Fs names: dir) do: [:n |
      (hidden or: [(n at: 1) ~= $.]) ifTrue: [r add: (self path: (Fs join: dir with: n) label: n)]].
    ^r
  ]
  setPath: p label: l [
    path := p. label := l.
    isDir := (Fs kind: p) = 1.
    size := Fs size: p.
    modified := Fs mtime: p
  ]
  path [ ^path ]
  name [ ^Fs basename: path ]
  label [ ^label ]
  isDirectory [ ^isDir ]
  isFile [ ^isDir not ]
  size [ ^size ]
  modified [ ^modified ]
  isHidden [ ^self name first = $. ]
  contents [ ^Fs read: path ]
  lines [ ^self contents splitLines ]
  children [ ^isDir ifTrue: [FileEntry entriesIn: path hidden: true] ifFalse: [OrderedCollection new] ]
  displayString [ ^label ]
  printOn: aStream [
    aStream nextPutAll: (isDir ifTrue: ['Directory('] ifFalse: ['File(']); nextPutAll: path; nextPut: $)
  ]
]

"Une commande est un objet global (ls, cd, ...) : seule, elle s'évalue en son résultat par défaut ;
 les messages qu'elle ne comprend pas sont transmis à ce résultat (ls select: [...])"
Object subclass: Command [
  value [ ^self subclassResponsibility ]
  helpText [ ^'no help available' ]
  "description des messages de la commande (ls help)"
  help [ ^'  ' , self helpText ]
  shellString [ ^self value shellString ]
  printOn: aStream [ aStream print: self value ]
  "messages déjà définis par Object : transmis explicitement au résultat"
  size [ ^self value size ]
  isEmpty [ ^self value isEmpty ]
  notEmpty [ ^self value notEmpty ]
  at: i [ ^self value at: i ]
  displayString [ ^self value displayString ]
  do: aBlock [ ^self value do: aBlock ]
  select: aBlock [ ^self value select: aBlock ]
  reject: aBlock [ ^self value reject: aBlock ]
  collect: aBlock [ ^self value collect: aBlock ]
  inject: x into: aBlock [ ^self value inject: x into: aBlock ]
  includes: x [ ^self value includes: x ]
  doesNotUnderstand: aMessage [ ^self value perform: aMessage selector withArguments: aMessage arguments ]
]

Command subclass: Ls [
  helpText [ ^'ls                  entries of the current directory (hidden files excluded)
  ls all              include hidden files
  ls of: path         entries of a directory (or the file itself)
  ls allOf: path      same, hidden files included' ]
  value [ ^self of: '.' ]
  of: path [ ^self entries: path hidden: false ]
  all [ ^self allOf: '.' ]
  allOf: path [ ^self entries: path hidden: true ]
  entries: path hidden: hidden [
    (Fs isDirectory: path) ifTrue: [^FileEntry entriesIn: path hidden: hidden].
    ^OrderedCollection new add: (FileEntry path: path); yourself
  ]
]

Command subclass: Pwd [
  helpText [ ^'pwd                  current directory' ]
  value [ ^Fs cwd ]
]

Command subclass: Cd [
  helpText [ ^'cd                   go to $HOME
  cd to: path         change directory, returns the new directory' ]
  "sans argument : le répertoire personnel"
  value [
    | home |
    home := Fs getenv: 'HOME'.
    home isNil ifTrue: [^self error: 'cd: HOME is not set'].
    ^self to: home
  ]
  to: path [ Fs chdir: path. ^Fs cwd ]
  printOn: aStream [ aStream nextPutAll: 'cd' ]
]

Command subclass: Cat [
  helpText [ ^'cat file: path       contents of a file as a String' ]
  value [ ^self helpText ]
  file: path [ ^Fs read: path ]
]

Command subclass: Mkdir [
  helpText [ ^'mkdir named: path     create a directory
  mkdir parents: path   create it and any missing parent' ]
  value [ ^self helpText ]
  named: path [ Fs mkdir: path. ^FileEntry path: path ]
  "crée aussi les répertoires parents manquants"
  parents: path [
    | p d |
    p := Fs expand: path.
    1 to: p size do: [:i |
      ((p at: i) = $/ and: [i > 1]) ifTrue: [
        d := p copyFrom: 1 to: i - 1.
        (Fs exists: d) ifFalse: [Fs mkdir: d]]].
    (Fs exists: p) ifFalse: [Fs mkdir: p].
    ^FileEntry path: p
  ]
]

Command subclass: Rm [
  helpText [ ^'rm path: p           remove a file or an empty directory
  rm tree: p          remove a directory and its contents' ]
  value [ ^self helpText ]
  path: p [
    (Fs lkind: p) = 1 ifTrue: [Fs rmdir: p] ifFalse: [Fs unlink: p].
    ^p
  ]
  "supprime un répertoire et son contenu (les liens symboliques ne sont pas suivis)"
  tree: p [
    (Fs lkind: p) = 1
      ifTrue: [(Fs names: p) do: [:n | self tree: (Fs join: p with: n)]. Fs rmdir: p]
      ifFalse: [Fs unlink: p].
    ^p
  ]
]

Command subclass: Cp [
  helpText [ ^'cp from: a to: b     copy a file or directory (recursive); b may be a directory' ]
  value [ ^self helpText ]
  from: source to: target [
    | dest |
    dest := (Fs isDirectory: target) ifTrue: [Fs join: target with: (Fs basename: source)] ifFalse: [target].
    ((Fs expand: dest) startsWith: (Fs expand: source) , '/')
      ifTrue: [^FileError code: 22 path: source].
    self copy: source onto: dest.
    ^FileEntry path: dest
  ]
  copy: source onto: dest [
    (Fs lkind: source) = 1
      ifTrue: [
        (Fs exists: dest) ifFalse: [Fs mkdir: dest].
        (Fs names: source) do: [:n | self copy: (Fs join: source with: n) onto: (Fs join: dest with: n)]]
      ifFalse: [Fs write: dest with: (Fs read: source)]
  ]
]

Command subclass: Mv [
  helpText [ ^'mv from: a to: b     move or rename; b may be a directory' ]
  value [ ^self helpText ]
  from: source to: target [
    | dest |
    dest := (Fs isDirectory: target) ifTrue: [Fs join: target with: (Fs basename: source)] ifFalse: [target].
    Fs rename: source to: dest.
    ^FileEntry path: dest
  ]
]

Command subclass: Touch [
  helpText [ ^'touch file: path     create an empty file if it does not exist' ]
  value [ ^self helpText ]
  file: path [
    (Fs exists: path) ifFalse: [Fs write: path with: ''].
    ^FileEntry path: path
  ]
]

Command subclass: Find [
  helpText [ ^'find                 all entries below the current directory
  find from: path     all entries below path' ]
  "récursif, depuis le répertoire courant"
  value [ ^self from: '.' ]
  from: path [
    | r |
    r := OrderedCollection new.
    self collect: path into: r.
    ^r
  ]
  collect: path into: r [
    r add: (FileEntry path: path label: path).
    (Fs lkind: path) = 1 ifTrue: [(Fs names: path) do: [:n | self collect: (Fs join: path with: n) into: r]]
  ]
]

Command subclass: Env [
  helpText [ ^'env at: NAME        value of an environment variable (nil if unset)
  env at: NAME ifAbsent: [...]' ]
  value [ ^self helpText ]
  at: name [ ^Fs getenv: name ]
  at: name ifAbsent: aBlock [ | v | v := Fs getenv: name. ^v isNil ifTrue: [aBlock value] ifFalse: [v] ]
]

"commandes externes : `sh run: 'git status'` renvoie la sortie, `sh status` le code de sortie"
Command subclass: Sh [
  helpText [ ^'sh run: command      run a command with sh, returns its output
  sh status           exit code of the last run' ]
  value [ ^self helpText ]
  run: cmd [ ^Fs run: cmd ]
  status [ ^Fs status ]
]

Eval [
  Smalltalk at: 'ls' put: Ls new.
  Smalltalk at: 'pwd' put: Pwd new.
  Smalltalk at: 'cd' put: Cd new.
  Smalltalk at: 'cat' put: Cat new.
  Smalltalk at: 'mkdir' put: Mkdir new.
  Smalltalk at: 'rm' put: Rm new.
  Smalltalk at: 'cp' put: Cp new.
  Smalltalk at: 'mv' put: Mv new.
  Smalltalk at: 'touch' put: Touch new.
  Smalltalk at: 'find' put: Find new.
  Smalltalk at: 'env' put: Env new.
  Smalltalk at: 'sh' put: Sh new
]
