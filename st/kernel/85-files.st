"Noyau : système de fichiers (Fs), entrées de fichiers (FileEntry) et commandes du shell (ls, cd, cp, ...)"

Object extend [
  "erreur sans trace (voir prim 136)"
  primFail: aString [ <primitive: #objectFail> ^nil ]
]

String extend [
  "chemin absolu sans `.`, `..` ni `/` en double (le receveur doit commencer par /)"
  primNormalizePath [ <primitive: #stringNormalizePath> ^self ]
]

Error subclass: FileError [
  | code |
  FileError class >> code: c path: p [ ^self new setCode: c; signal: p , ': ' , (self describe: c) ]
  FileError class >> describe: c [
    c = 1 ifTrue: [^'Operation not permitted'].
    c = 2 ifTrue: [^'No such file or directory'].
    c = 5 ifTrue: [^'Input/output error'].
    c = 11 ifTrue: [^'Resource temporarily unavailable'].
    c = 13 ifTrue: [^'Permission denied'].
    c = 17 ifTrue: [^'File exists'].
    c = 18 ifTrue: [^'Invalid cross-device link'].
    c = 20 ifTrue: [^'Not a directory'].
    c = 21 ifTrue: [^'Is a directory'].
    c = 22 ifTrue: [^'Invalid argument'].
    c = 27 ifTrue: [^'File too large'].
    c = 28 ifTrue: [^'No space left on device'].
    c = 30 ifTrue: [^'Read-only file system'].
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
  "lignes, sans ligne vide finale pour un saut de ligne final"
  splitLines [
    | r |
    r := self linesWithFinal.
    r last isEmpty ifTrue: [r removeLast].
    ^r
  ]
]

"Verrou tenu (Fs tryLock:exclusive:) : release le libère (sans effet s'il l'est déjà)"
"Test bed of MemFs for long file operations (tests only; epic #573, step 1): a disk that fills
 up, injected faults, read-only places, volumes, huge virtual files (patterns) and sinks that keep
 only the size and a digest of what is written under them. Each message runs a simulated program
 of MemFs (src/fs/testbed.rs); outside MemFs it raises an error and changes nothing."
Object subclass: MemFsControl [
  MemFsControl class >> run: args [
    | r |
    self isAvailable ifFalse: [^self error: 'MemFsControl works only on the simulated file system'].
    r := self exec: args.
    r status = 0 ifFalse: [^FileError code: 22 path: (args inject: '' into: [:a :x | a , ' ' , x])].
    ^r output
  ]
  MemFsControl class >> absolute: p [ ^Fs absolute: p ]
  MemFsControl class >> exec: args [ ^Fs exec: args stdin: '' ]
  "true on MemFs (the harness), false on the real file system"
  MemFsControl class >> isAvailable [
    ^[(self exec: #('memfs-testbed')) output = ('memfs' , (String with: Character lf))]
      on: Error do: [:e | e return: false]
  ]
  "no quota, faults, read-only places, volumes nor sinks (call it in setUp)"
  MemFsControl class >> reset [ self run: #('memfs-testbed' 'reset') ]
  "the disk holds n bytes (stored files and sinks, not patterns): a write past it writes what fits,
   then fails with ENOSPC; DISK reports it"
  MemFsControl class >> quota: n [ self run: {'memfs-quota'. n printString} ]
  MemFsControl class >> noQuota [ self run: #('memfs-quota' 'none') ]
  "op (#read #write #mkdir #unlink #rmdir #rename #fsync #chmod #touch #symlink #readdir #stat #any)
   on paths under prefix fails with errno; after: bytes moved by matching calls first, skip: matching
   calls that succeed first, times: number of failures (nil = forever)"
  MemFsControl class >> fault: op under: prefix errno: e [ self fault: op under: prefix errno: e after: nil skip: nil times: nil ]
  MemFsControl class >> fault: op under: prefix errno: e after: bytes skip: calls times: n [
    | args |
    args := OrderedCollection new.
    args add: 'memfs-fault'; add: op asString; add: (self absolute: prefix); add: e printString.
    bytes isNil ifFalse: [args add: 'after'; add: bytes printString].
    calls isNil ifFalse: [args add: 'skip'; add: calls printString].
    n isNil ifFalse: [args add: 'times'; add: n printString].
    self run: args asArray
  ]
  MemFsControl class >> clearFaults [ self run: #('memfs-fault' 'clear') ]
  "writes, renames and removals under p fail with EACCES; its modes show no write permission"
  MemFsControl class >> readOnly: p [ self run: {'memfs-readonly'. self absolute: p} ]
  "p is the root of a second volume: a rename across volumes fails with EXDEV"
  MemFsControl class >> volume: p [ self run: {'memfs-volume'. self absolute: p} ]
  "a file of n bytes computed from (offset, seed), read without being stored (n up to 2^63 - 1)"
  MemFsControl class >> pattern: p size: n seed: s [ self run: {'memfs-pattern'. self absolute: p. n printString. s printString} ]
  "n empty files p/f0000001… in the existing directory p (huge folders)"
  MemFsControl class >> populate: p count: n [ self run: {'memfs-populate'. self absolute: p. n printString} ]
  "removes what populate:count: made"
  MemFsControl class >> unpopulate: p count: n [ self run: {'memfs-unpopulate'. self absolute: p. n printString} ]
  "files written under p keep only their size and digest"
  MemFsControl class >> sink: p [ self run: {'memfs-sink'. self absolute: p} ]
  "'size hex' of a file, a pattern or a sink file: equal for equal bytes"
  MemFsControl class >> digestOf: p [ ^(self run: {'memfs-digest'. self absolute: p}) trimSeparators ]
]

Object subclass: FileLock [
  | path handle exclusive |
  FileLock class >> path: p handle: n exclusive: b [ ^self new setPath: p handle: n exclusive: b ]
  setPath: p handle: n exclusive: b [ path := p. handle := n. exclusive := b ]
  path [ ^path ]
  isExclusive [ ^exclusive ]
  isHeld [ ^handle notNil ]
  release [
    handle isNil ifTrue: [^self].
    Fs sys: 56 a: path b: 'un ' , handle printString.
    handle := nil
  ]
  printOn: aStream [
    aStream nextPutAll: 'a FileLock('; nextPutAll: path; nextPutAll: (exclusive ifTrue: [' ex'] ifFalse: [' sh']).
    handle isNil ifTrue: [aStream nextPutAll: ' released'].
    aStream nextPut: $)
  ]
]

"Système d'exploitation : appels système (instruction Sys) ; toutes les erreurs lèvent FileError"
Object subclass: Fs [
  "appel système (le programme lancé par RUN, EXEC, EXEC_TTY, SPAWN travaille dans le répertoire d ;
   EXEC_ENV : avec les variables d'environnement e) sous la capacité du processus (Fs capability),
   passée en dernier argument à la primitive (plan « sans globales, primitives explicites », étape 3) ;
   sans capacité (processus d'un vat léger) : par le refus ambiant et l'accès du processus"
  Fs class >> primSys: op a: a b: b [
    ^self capability ifNil: [self ambientSys: op a: a b: b] ifNotNil: [:c | self primSys: op a: a b: b cap: c]
  ]
  Fs class >> primSys: op a: a b: b dir: d [
    ^self capability ifNil: [self ambientSys: op a: a b: b dir: d] ifNotNil: [:c | self primSys: op a: a b: b dir: d cap: c]
  ]
  Fs class >> primSys: op a: a b: b dir: d env: e [
    ^self capability
      ifNil: [self ambientSys: op a: a b: b dir: d env: e]
      ifNotNil: [:c | self primSys: op a: a b: b dir: d env: e cap: c]
  ]
  "capacité des appels système du processus : celle de son environnement (#capability, posée par
   useCapability:during:), sinon la racine de l'hôte (Capability system ; nil dans un vat léger)"
  Fs class >> capability [ ^Process active environment at: #capability ifAbsent: [Capability system] ]
  "aBlock évalué avec cette capacité pour les appels système du processus (et de ceux qu'il crée) :
   une capacité atténuée ou révocable, ou un double (tout objet qui répond à sys:a:b:dir:env:)"
  Fs class >> useCapability: aCapability during: aBlock [
    | env had old |
    env := Process active environment.
    had := env includesKey: #capability.
    old := env at: #capability ifAbsent: [nil].
    env at: #capability put: aCapability.
    ^aBlock ensure: [had ifTrue: [env at: #capability put: old] ifFalse: [env removeKey: #capability ifAbsent: [nil]]]
  ]
  "sous la capacité c : un objet qui n'est pas une Capability du runtime est un double, qui reçoit
   l'appel ; une Capability va en dernier argument de la primitive (capSys:…), vérifiée par le runtime
   (genre #system, pas révoquée) et retirée avant l'appel ; repli : elle ne permet pas les appels
   système (-1, EPERM), ou la primitive a échoué pour une autre raison (-38)"
  Fs class >> primSys: op a: a b: b cap: c [
    c class == Capability ifFalse: [^c sys: op a: a b: b dir: nil env: nil].
    ^self capSys: op a: a b: b cap: c
  ]
  Fs class >> primSys: op a: a b: b dir: d cap: c [
    c class == Capability ifFalse: [^c sys: op a: a b: b dir: d env: nil].
    ^self capSys: op a: a b: b dir: d cap: c
  ]
  Fs class >> primSys: op a: a b: b dir: d env: e cap: c [
    c class == Capability ifFalse: [^c sys: op a: a b: b dir: d env: e].
    ^self capSys: op a: a b: b dir: d env: e cap: c
  ]
  Fs class >> capSys: op a: a b: b cap: c [ <primitive: #fsSys> ^self capability: c refused: op a: a ]
  Fs class >> capSys: op a: a b: b dir: d cap: c [ <primitive: #fsSysDir> ^self capability: c refused: op a: a ]
  Fs class >> capSys: op a: a b: b dir: d env: e cap: c [ <primitive: #fsSysDirEnv> ^self capability: c refused: op a: a ]
  Fs class >> capability: c refused: op a: a [
    (c allows: #system) ifFalse: [FileAccess noteRefusal: op a: a. ^-1].
    ^-38
  ]
  "sans capacité explicite : refusée dans un processus d'un vat léger, où l'accès du processus, s'il
   en a un, peut la permettre (vatSys:…)"
  Fs class >> ambientSys: op a: a b: b [ <primitive: #fsSys> ^self vatSys: op a: a b: b dir: nil env: nil ]
  Fs class >> ambientSys: op a: a b: b dir: d [ <primitive: #fsSysDir> ^self vatSys: op a: a b: b dir: d env: nil ]
  Fs class >> ambientSys: op a: a b: b dir: d env: e [ <primitive: #fsSysDirEnv> ^self vatSys: op a: a b: b dir: d env: e ]
  "appel système refusé à un processus d'un vat léger : permis par son accès (FileAccess, clé
   #fileAccess de son environnement, héritée par ses processus) s'il couvre l'opération et ses
   chemins ; -1 (EPERM) sinon ; hors d'un vat (la primitive a échoué pour une autre raison) : -38"
  Fs class >> vatSys: op a: a b: b dir: d env: e [
    | acc |
    Process active vat isNil ifTrue: [^-38].
    acc := Process active environment at: #fileAccess ifAbsent: [nil].
    (acc isNil or: [(acc permits: op a: a b: b) not]) ifTrue: [FileAccess noteRefusal: op a: a. ^-1].
    ^acc run: op a: a b: b dir: d env: e
  ]
  Fs class >> primFetch [ <primitive: #fsFetch> ^'' ]
  "ressource embarquée dans la VM (op RESOURCE, 90 : polices de st/fonts/) : ses octets, ou nil"
  Fs class >> resource: aName [ ^(self sys: 90 a: aName b: '') < 0 ifTrue: [nil] ifFalse: [self primFetch] ]

  "chemin avec ~ remplacé par $HOME"
  Fs class >> expand: p [
    | home |
    p isNil ifTrue: [^p].
    (p size > 0 and: [(p at: 1) = $~ and: [p size = 1 or: [(p at: 2) = $/]]]) ifFalse: [^p].
    home := self getenv: 'HOME'.
    home isNil ifTrue: [^p].
    ^home , (p copyFrom: 2 to: p size)
  ]
  "Répertoire courant propre à chaque processus : les chemins sont rendus absolus ici (relatifs
   au cwd du processus, ~ = $HOME, `.`/`..` résolus logiquement comme cd en bash) avant d'aller à
   la VM ; les programmes lancés reçoivent le cwd du processus (EXEC_DIR)."
  "opérations dont le 1er argument est un chemin : 3-13, 16, 23-25, 27-29 (pas la cible de 26), 44, 54-57"
  Fs class >> isPathOp: op [ ^op <= 13 ifTrue: [op >= 3] ifFalse: [op = 16 or: [op = 44 or: [op = 54 or: [op = 55 or: [op = 56 or: [op = 57 or: [op = 72 or: [op = 73 or: [op >= 23 and: [op <= 29 and: [op ~= 26]]]]]]]]]]] ]
  "opérations qui lancent un programme : RUN, EXEC, EXEC_TTY, SPAWN, JOB_START"
  Fs class >> isExecOp: op [ ^op = 14 or: [op = 22 or: [op = 30 or: [op = 31 or: [op = 37]]]] ]
  Fs class >> sys: op a: a b: b [
    | pa pb |
    pa := a. pb := b.
    a isNil ifFalse: [
      (self isPathOp: op) ifTrue: [pa := self absolute: a].
      "cible d'un lien symbolique : gardée telle quelle (relative au lien)"
      op = 26 ifTrue: [pa := self expand: a]].
    (b notNil and: [op = 10 or: [op = 26]]) ifTrue: [pb := self absolute: b].
    (self isExecOp: op) ifTrue: [^self primSys: op a: pa b: pb dir: (self cwdOrNil ifNil: ['']) env: self envOverlayString].
    ^self primSys: op a: pa b: pb
  ]
  "chemin absolu normalisé"
  Fs class >> absolute: p [
    | q |
    q := self expand: p.
    (q notEmpty and: [(q at: 1) = $/]) ifFalse: [q := self cwd , '/' , q].
    ^q primNormalizePath
  ]
  Fs class >> call: op a: a b: b [
    | r |
    r := self sys: op a: a b: b.
    r < 0 ifTrue: [^FileError code: 0 - r path: (a ifNil: [''])].
    ^r
  ]
  Fs class >> data: op a: a b: b [ self call: op a: a b: b. ^self primFetch ]

  "répertoire courant du processus (hérité à sa création ; au départ, celui du système)"
  Fs class >> cwd [
    | env d |
    env := Process active environment.
    d := env at: #cwd ifAbsent: [nil].
    d isNil ifTrue: [d := self data: 1 a: nil b: nil. env at: #cwd put: d].
    ^d
  ]
  "répertoire courant, ou nil si le système n'en fournit pas"
  Fs class >> cwdOrNil [
    | d |
    d := Process active environment at: #cwd ifAbsent: [nil].
    d isNil ifFalse: [^d].
    ^(self primSys: 1 a: nil b: nil) < 0 ifTrue: [nil] ifFalse: [self cwd]
  ]
  "change le répertoire courant du processus seulement (le répertoire doit exister)"
  Fs class >> chdir: p [
    | d |
    d := self absolute: p.
    (self kind: d) = 1 ifFalse: [^FileError code: 20 path: p].
    Process active environment at: #cwd put: d.
    ^0
  ]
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
  Fs class >> names: p [ ^self splitNul: (self data: 6 a: p b: nil) ]
  "parties d'un texte dont chaque élément est terminé par un octet nul"
  Fs class >> splitNul: raw [
    | r start i nul a |
    a := raw primSplitNul.
    a isNil ifFalse: [^a].
    r := OrderedCollection new. start := 1.
    nul := String with: (Character value: 0).
    "recherche d'octets par la primitive (prim 178) : pas un envoi par octet"
    [(i := raw indexOfSubstring: nul startingAt: start) > 0] whileTrue: [
      r add: (raw copyFrom: start to: i - 1). start := i + 1].
    ^r
  ]
  "attributs d'une entrée en un appel (op STAT_ALL, voir src/fs.rs) : {nil. nature. cible existe.
   répertoire. taille. date. droits. propriétaire. lien ou nil. suivant}"
  Fs class >> statAll: p [ ^self statFieldsIn: (self data: 72 a: p b: nil) at: 1 named: false ]
  "entrées d'un répertoire avec leurs attributs en un appel (op READDIR_STAT) : texte brut, lu
   entrée par entrée par statFieldsIn:at:named: (un gros répertoire n'est pas découpé d'un coup)"
  Fs class >> namesAndStats: p [ ^self data: 73 a: p b: nil ]
  "entrée à l'octet i (champs terminés par un octet nul ; le nom d'abord si named), comme
   statAll: ; nil s'il n'y en a plus. Primitive 251, sinon le même calcul en Smalltalk"
  Fs class >> statFieldsIn: raw at: i named: named [
    | r f j k nul |
    r := raw primStatFieldsAt: i named: named.
    r isNil ifFalse: [^r].
    nul := String with: (Character value: 0).
    f := OrderedCollection new. j := i.
    1 to: (named ifTrue: [9] ifFalse: [8]) do: [:x |
      k := raw indexOfSubstring: nul startingAt: j.
      k = 0 ifTrue: [^nil].
      f add: (raw copyFrom: j to: k - 1). j := k + 1].
    named ifFalse: [f addFirst: nil].
    ^{f at: 1} , ((f copyFrom: 2 to: 7) collect: [:x | Integer readFrom: x radix: 10]) asArray ,
      {f at: 8. (f at: 9) isEmpty ifTrue: [nil] ifFalse: [f at: 9]. j}
  ]
  "droits (entier, ex. 493 = 8r755) en suivant les liens"
  Fs class >> mode: p [ ^self call: 23 a: p b: nil ]
  Fs class >> chmod: p to: mode [ ^self call: 24 a: p b: mode printString ]
  "date de modification = maintenant ; crée le fichier vide s'il n'existe pas"
  Fs class >> touch: p [ ^self call: 25 a: p b: nil ]
  "crée le lien symbolique link qui désigne target"
  Fs class >> symlink: target at: link [ ^self call: 26 a: target b: link ]
  Fs class >> readlink: p [ ^self data: 27 a: p b: nil ]
  "'utilisateur groupe'"
  Fs class >> owner: p [ ^self data: 28 a: p b: nil ]
  "association total -> libre (octets) du volume de p"
  Fs class >> disk: p [
    | t sp |
    t := self data: 29 a: p b: nil.
    sp := t indexOf: (Character value: 32).
    ^(t copyFrom: 1 to: sp - 1) asInteger -> (t copyFrom: sp + 1 to: t size) asInteger
  ]
  Fs class >> mkdir: p [ ^self call: 7 a: p b: nil ]
  Fs class >> unlink: p [ ^self call: 8 a: p b: nil ]
  Fs class >> rmdir: p [ ^self call: 9 a: p b: nil ]
  Fs class >> rename: from to: to [ ^self call: 10 a: from b: to ]
  Fs class >> read: p [ ^self data: 11 a: p b: nil ]
  Fs class >> write: p with: aString [ ^self call: 12 a: p b: aString ]
  Fs class >> append: p with: aString [ ^self call: 13 a: p b: aString ]
  "Durabilité (op FSYNC) : met sur disque le contenu d'un fichier, ou les entrées d'un répertoire
   (créations, renommages, suppressions). Remplacement sûr : écrire un temporaire, fsync:,
   rename:to:, fsync: du répertoire."
  Fs class >> fsync: p [ ^self call: 55 a: p b: nil ]
  "taille du fichier ramenée à n octets (prolongé par des zéros si n est plus grand ; op TRUNCATE)"
  Fs class >> truncate: p to: n [ ^self call: 57 a: p b: n printString ]
  "Verrous consultatifs entre processus (op FLOCK, flock sans attente) : un FileLock, ou nil si le
   verrou est pris ; le fichier est créé s'il manque. Deux prises dans la même session se gênent
   comme deux processus. Un verrou tombe avec le processus Unix."
  Fs class >> tryLock: p exclusive: aBoolean [
    | r |
    r := self sys: 56 a: p b: (aBoolean ifTrue: ['ex'] ifFalse: ['sh']).
    r = -11 ifTrue: [^nil].
    r < 0 ifTrue: [^FileError code: 0 - r path: p].
    ^FileLock path: (self absolute: p) handle: r exclusive: aBoolean
  ]
  "attend le verrou au plus ms millisecondes (essais espacés) ; FileError (11) sinon"
  Fs class >> lock: p exclusive: aBoolean timeoutMs: ms [
    | l start pause |
    start := Delay millisecondClock. pause := 1.
    [(l := self tryLock: p exclusive: aBoolean) isNil] whileTrue: [
      Delay millisecondClock - start >= ms ifTrue: [^FileError code: 11 path: p].
      (Delay forMilliseconds: pause) wait.
      pause := pause * 2 min: 50].
    ^l
  ]
  "exécute aBlock sous le verrou (attente au plus 10 s), libéré à la sortie"
  Fs class >> withLock: p exclusive: aBoolean do: aBlock [
    | l |
    l := self lock: p exclusive: aBoolean timeoutMs: 10000.
    ^aBlock ensure: [l release]
  ]
  "Tests (MemFs seulement) : coupure de courant simulée ; ne reste sur disque que ce qui a été
   synchronisé par fsync:, plus les n premiers octets de chaque suite écrite après"
  Fs class >> simulateCrash: n [ ^(self exec: {'memfs-crash'. n printString} stdin: '') status ]
  "exécute une commande par sh (stdin fermé, erreurs fusionnées) ; renvoie la sortie, le code de sortie est dans `status`"
  Fs class >> run: cmd [
    | r |
    r := self exec: (Array with: 'sh' with: '-c' with: cmd) stdin: ''.
    Process active environment at: #fsStatus put: r status.
    ^r output
  ]
  "code de sortie du dernier `run:` de ce processus"
  Fs class >> status [ ^Process active environment at: #fsStatus ifAbsent: [0] ]
  "valeur d'une variable d'environnement, ou nil"
"Variables d'environnement propres à chaque processus : surcouche #envOverlay de son environnement
 (Dictionary nom -> valeur, nil = supprimée), par-dessus celles du système ; héritée par les
 processus créés ; recopiée à chaque modification (un enfant ne change pas son parent) ; transmise
 aux programmes lancés (EXEC_ENV)."
  Fs class >> envOverlay [ ^Process active environment at: #envOverlay ifAbsent: [nil] ]
  Fs class >> envOverlay: aDictionary [ Process active environment at: #envOverlay put: aDictionary ]
  "variable du système, sans la surcouche"
  Fs class >> systemGetenv: name [ ^(self sys: 15 a: name b: nil) < 0 ifTrue: [nil] ifFalse: [self primFetch] ]
  Fs class >> getenv: name [
    | o |
    o := self envOverlay.
    (o notNil and: [o includesKey: name]) ifTrue: [^o at: name].
    ^self systemGetenv: name
  ]
  Fs class >> validEnvName: name [
    name isEmpty ifTrue: [^false].
    1 to: name size do: [:i | | v |
      v := (name at: i) value.
      ((v >= 48 and: [v <= 57]) or: [(v >= 65 and: [v <= 90]) or: [(v >= 97 and: [v <= 122]) or: [v = 95]]])
        ifFalse: [^false]].
    ^true
  ]
  "nouvelle surcouche (copie) où name vaut value (nil = supprimée)"
  Fs class >> overlayWith: name value: value [
    | o d |
    (self validEnvName: name) ifFalse: [^FileError code: 22 path: name].
    d := Dictionary new.
    o := self envOverlay.
    o isNil ifFalse: [o keysAndValuesDo: [:k :v | d at: k put: v]].
    d at: name put: value.
    self envOverlay: d
  ]
  Fs class >> setenv: name to: value [ self overlayWith: name value: value. ^value ]
  Fs class >> unsetenv: name [ self overlayWith: name value: nil. ^0 ]
  "entrées EXEC_ENV de la surcouche ('' s'il n'y en a pas)"
  Fs class >> envOverlayString [
    | o s z |
    o := self envOverlay.
    o isNil ifTrue: [^''].
    z := String with: (Character value: 0).
    s := WriteStream on: (String new: 64).
    o keysAndValuesDo: [:k :v |
      s nextPutAll: k.
      v isNil ifFalse: [s nextPut: $=; nextPutAll: v].
      s nextPutAll: z].
    ^s contents
  ]
  "toutes les variables : associations nom -> valeur triées par nom"
  "toutes les variables vues par le processus (système + surcouche), triées par nom"
  Fs class >> env [
    | d o r |
    d := Dictionary new.
    (self splitNul: (self data: 19 a: nil b: nil)) do: [:kv | | eq |
      eq := kv indexOf: $=.
      d at: (kv copyFrom: 1 to: eq - 1) put: (kv copyFrom: eq + 1 to: kv size)].
    o := self envOverlay.
    o isNil ifFalse: [o keysAndValuesDo: [:k :v | v isNil ifTrue: [(d includesKey: k) ifTrue: [d removeKey: k]] ifFalse: [d at: k put: v]]].
    r := OrderedCollection new.
    d keysAndValuesDo: [:k :v | r add: k -> v].
    ^(r asArray sort: [:a :b | a key <= b key]) asOrderedCollection
  ]
  "lance un programme (sans shell) : argv = collection de chaînes, le premier est le programme"
  "lance argv (sortie et erreurs fusionnées) et attend sa fin sans bloquer la VM ; Ctrl-C pendant
   l'attente arrête le programme"
  Fs class >> exec: argv stdin: input [ ^self exec: argv stdin: input echo: false ]
  "echo : la sortie est aussi montrée au fur et à mesure sur le Transcript (le résultat est alors
   marqué « déjà affiché » : le shell ne la répète pas)"
  Fs class >> exec: argv stdin: input echo: aBoolean [
    | j |
    j := Job launch: argv options: 'merge'.
    ^[| r shown |
      input isEmpty ifFalse: [j write: input].
      j closeInput.
      aBoolean ifTrue: [shown := j echoUntilDone].
      r := j result.
      r setCommand: argv first.
      aBoolean ifTrue: [r markEchoed: shown].
      r]
      ensure: [j kill; forget]
  ]
  "sortie au fil de l'eau demandée par l'environnement du processus (shell du bureau et REPL ;
   héritée par les processus créés)"
  Fs class >> echoing [ ^Process active environment at: #liveOutput ifAbsent: [false] ]
  "montre (ou non) la sortie des programmes lancés par run au fur et à mesure"
  Fs class >> echoing: aBoolean [ Process active environment at: #liveOutput put: aBoolean ]
  "limite de cet affichage : lignes par programme (nil = sans limite ; voir Job echoLines, echoBytes)"
  Fs class >> echoLines [ ^Job echoLines ]
  Fs class >> echoLines: n [ Job echoLines: n ]

  "programme interactif : hérite du terminal ; sortie vide, statut = code de sortie"
  Fs class >> execTty: argv [
    | a st |
    a := ''.
    argv do: [:w | a := a , w , (String new: 1 withAll: (Character value: 0))].
    st := self sys: 30 a: a b: ''.
    st < 0 ifTrue: [^FileError code: 0 - st path: argv first].
    ^ProcessResult output: '' status: st command: argv first
  ]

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

"Un fichier ou répertoire avec ses attributs (instantané au moment de la création).
 An entry of a listing keeps its directory and name; its path is joined on first use (a large
 listing does not pay one string concatenation per entry: epic #573, step 6)"
Object subclass: FileEntry [
  | path label isDir size modified mode owner link dir |
  FileEntry class >> path: p [ ^self path: p label: (Fs basename: p) ]
  FileEntry class >> path: p label: l [ ^self basicNew setPath: p label: l ]
  "entrées d'un répertoire (cachées incluses si hidden), attributs lus en un appel"
  FileEntry class >> entriesIn: dir hidden: hidden [
    ^self entriesIn: dir hidden: hidden fullLabels: false
  ]
  "même chose ; fullLabels : libellé = chemin complet (find), sinon le nom"
  FileEntry class >> entriesIn: dir hidden: hidden fullLabels: full [
    | r raw f i n p own |
    r := FileList new.
    raw := Fs namesAndStats: dir.
    i := 1.
    [(f := Fs statFieldsIn: raw at: i named: true) notNil] whileTrue: [
      n := f at: 1.
      (hidden or: [(n at: 1) ~= $.]) ifTrue: [
        "une seule chaîne par propriétaire consécutif (gros répertoires : mémoire)"
        (own notNil and: [own = (f at: 8)]) ifTrue: [f at: 8 put: own] ifFalse: [own := f at: 8].
        full
          ifTrue: [p := Fs join: dir with: n. r add: (self basicNew setPath: p label: p fields: f)]
          ifFalse: [r add: (self basicNew setDir: dir name: n fields: f)]].
      i := f at: 10].
    ^r
  ]
  setPath: p label: l [ ^self setPath: p label: l fields: (Fs statAll: p) ]
  "an entry of the listing of directory d: its path is joined when first asked"
  setDir: d name: n fields: f [
    self setPath: nil label: n fields: f.
    dir := d
  ]
  "f = {nom. nature (lien non suivi). cible existe. répertoire. taille. date. droits. propriétaire
   et groupe. cible du lien ou nil. suivant} (Fs statFieldsIn:at:named:)"
  setPath: p label: l fields: f [
    path := p. label := l.
    link := (f at: 2) = 2 ifTrue: [(f at: 9) ifNil: ['']] ifFalse: [nil].
    (f at: 3) = 1
      ifTrue: [isDir := (f at: 4) = 1. size := f at: 5. modified := f at: 6. mode := f at: 7. owner := f at: 8]
      ifFalse: [isDir := false. size := 0. modified := 0. mode := 511. owner := '? ?']
  ]
  path [
    path isNil ifTrue: [path := Fs join: dir with: label].
    ^path
  ]
  name [ ^path isNil ifTrue: [label] ifFalse: [Fs basename: path] ]
  label [ ^label ]
  isDirectory [ ^isDir ]
  isFile [ ^isDir not ]
  isLink [ ^link notNil ]
  "cible du lien symbolique, ou nil"
  link [ ^link ]
  size [ ^size ]
  modified [ ^modified ]
  mode [ ^mode ]
  owner [ ^(owner copyFrom: 1 to: (owner indexOf: (Character value: 32)) - 1) ]
  group [ ^(owner copyFrom: (owner indexOf: (Character value: 32)) + 1 to: owner size) ]
  "rwxr-xr-x"
  modeString [
    | r bits |
    r := ''. bits := 256.
    9 timesRepeat: [
      r := r , ((mode bitAnd: bits) = 0
        ifTrue: ['-']
        ifFalse: [r size \\ 3 = 0 ifTrue: ['r'] ifFalse: [r size \\ 3 = 1 ifTrue: ['w'] ifFalse: ['x']]]).
      bits := bits // 2].
    ^r
  ]
  isHidden [ ^self name first = $. ]
  contents [ ^Fs read: self path ]
  lines [ ^self contents splitLines ]
  children [ ^isDir ifTrue: [FileEntry entriesIn: self path hidden: true] ifFalse: [OrderedCollection new] ]
  displayString [ ^label ]
  printOn: aStream [
    aStream nextPutAll: (link notNil ifTrue: ['Link('] ifFalse: [isDir ifTrue: ['Directory('] ifFalse: ['File(']]); nextPutAll: self path; nextPut: $)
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

"résultat de ls (et de ls matching:) : une OrderedCollection qui s'affiche au shell
 « (aucun fichier) » quand elle est vide, au lieu de « OrderedCollection () »"
OrderedCollection subclass: FileList [
  "un filtre de fichiers reste une liste de fichiers (ls select: [...])"
  select: aBlock [ | r | r := FileList new. self do: [:e | (aBlock value: e) ifTrue: [r add: e]]. ^r ]
  reject: aBlock [ ^self select: [:e | (aBlock value: e) not] ]
]

Command subclass: Ls [
  helpText [ ^'ls                  entries of the current directory (hidden files excluded)
  ls all              include hidden files
  ls of: path         entries of a directory (or the file itself)
  ls allOf: path      same, hidden files included
  ls matching: glob   entries matching a pattern (* ? [abc] [a-z] [!abc]), e.g. ''src/*.st''' ]
  value [ ^self of: '.' ]
  of: path [ ^self entries: path hidden: false ]
  all [ ^self allOf: '.' ]
  allOf: path [ ^self entries: path hidden: true ]
  entries: path hidden: hidden [
    (Fs isDirectory: path) ifTrue: [^FileEntry entriesIn: path hidden: hidden].
    ^FileList new add: (FileEntry path: path); yourself
  ]
]

Command subclass: Pwd [
  helpText [ ^'pwd                  current directory' ]
  value [ ^Fs cwd ]
]

Command subclass: Cd [
  helpText [ ^'cd                   go to $HOME
  cd to: path         change directory, returns the new directory
  cd up               go to the parent directory
  cd up: n            go up n levels (stops at /)' ]
  "sans argument : le répertoire personnel"
  value [
    | home |
    home := Fs getenv: 'HOME'.
    home isNil ifTrue: [^self error: 'cd: HOME is not set'].
    ^self to: home
  ]
  to: path [ Fs chdir: path. ^CdResult path: Fs cwd ]
  "répertoire parent"
  up [ ^self up: 1 ]
  "remonte de n niveaux (logiquement, comme cd .. en bash ; on s'arrête à /)"
  up: n [
    | p |
    (n isInteger and: [n >= 1]) ifFalse: [^self error: 'cd up: expects a positive integer'].
    p := WriteStream on: (String new: 3 * n).
    1 to: n do: [:i | i > 1 ifTrue: [p nextPut: $/]. p nextPutAll: '..'].
    ^self to: p contents
  ]
  printOn: aStream [ aStream nextPutAll: 'cd' ]
]

"résultat de cd, cd to:, cd up, cd up: n : le nouveau répertoire (affiché comme lui, les autres messages lui
 sont transmis), qui comprend encore to:, up et up: pour enchaîner : cd up up, cd to: 'src' up"
Command subclass: CdResult [
  | path |
  CdResult class >> path: aString [ ^self new setPath: aString ]
  setPath: aString [ path := aString ]
  value [ ^path ]
  to: p [ ^Cd new to: p ]
  up [ ^Cd new up ]
  up: n [ ^Cd new up: n ]
  = other [ ^path = ((other isKindOf: CdResult) ifTrue: [other value] ifFalse: [other]) ]
  hash [ ^path hash ]
]

Command subclass: Cat [
  helpText [ ^'cat file: path       contents of a file as a String ; above FileText threshold (1 MB), a
                       FileText (read on demand : preview, viewer, grep: count first: last:, contents)
  cat all: path        the whole file as a String, whatever its size' ]
  value [ ^self helpText ]
  file: path [ ^(Fs size: path) > FileText threshold ifTrue: [FileText on: path] ifFalse: [Fs read: path] ]
  all: path [ ^Fs read: path ]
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
  rm tree: p          remove a directory and its contents
  rm matching: glob   remove the files matching a pattern' ]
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
  helpText [ ^'cp from: a to: b     copy a file or directory (recursive); b may be a directory
  cp from: a to: b onConflict: #skip   #replace (default: files replaced, directories merged),
                      #skip or #rename (« name 2.ext ») when the target exists, or #ask
                      (a prompt in an interactive shell, a dialog on the desktop)
  cp matching: glob to: dir   copy the files matching a pattern into a directory
  see also: io (jobs, undo)' ]
  value [ ^self helpText ]
  "a copy job of the I/O manager run in this process (shown with the other jobs, interrupted by
   Ctrl-C, undoable): files replaced, directories merged, the first error raised"
  from: source to: target [ ^self from: source to: target onConflict: #replace ]
  "onConflict: #replace (merge directories), #skip, #rename or #ask"
  from: source to: target onConflict: aSymbol [
    | job dest |
    dest := self destinationOf: source in: target.
    job := (IoCopyJob from: source to: target) onConflict: aSymbol; onError: #fail; yourself.
    job runInShell.
    ^self entryOf: job as: dest
  ]
  "where source goes, as the user wrote it (relative stays relative)"
  destinationOf: source in: target [ ^(Fs isDirectory: target) ifTrue: [Fs join: target with: (Fs basename: source)] ifFalse: [target] ]
  "the result: dest, unless the job chose another name"
  entryOf: aJob as: dest [
    (Fs basename: dest) = (Fs basename: aJob pairs first value) ifFalse: [^FileEntry path: aJob pairs first value].
    ^FileEntry path: dest
  ]
]

Command subclass: Mv [
  helpText [ ^'mv from: a to: b     move or rename; b may be a directory (also to another file system)
  mv from: a to: b onConflict: #skip   #replace (default), #skip, #rename or #ask
  mv matching: glob to: dir   move the files matching a pattern into a directory
  see also: io (jobs, undo)' ]
  value [ ^self helpText ]
  "a move job (across file systems: copied then removed), run in this process"
  from: source to: target [ ^self from: source to: target onConflict: #replace ]
  from: source to: target onConflict: aSymbol [
    | job dest |
    dest := Cp new destinationOf: source in: target.
    job := (IoMoveJob from: source to: target) onConflict: aSymbol; onError: #fail; yourself.
    job runInShell.
    ^Cp new entryOf: job as: dest
  ]
]

Command subclass: Touch [
  helpText [ ^'touch file: path     create an empty file, or set its modification time to now' ]
  value [ ^self helpText ]
  file: path [
    Fs touch: path.
    ^FileEntry path: path
  ]
]

Command subclass: Find [
  helpText [ ^'find                              all entries below the current directory
  find from: path                   all entries below path (links are not followed)
  find name: glob                    entries whose name matches a pattern (* ? [abc])
  find from: p name: glob            same, below p
  find from: p type: #file           #file, #dir or #link
  find from: p larger: n             files larger than n bytes (smaller: n likewise)
  find from: p newer: ref            entries modified after the file ref
  find from: p maxDepth: n           stop n levels below p (0 = p only)
  find from: p where: [:e | ...]     custom filter on FileEntry
  find from: p name: glob type: t    name and type together
  find removeFrom: p name: glob      remove the matching files, answer how many
  Result: a list of FileEntry (select:, do:, | Pipe ... work as usual)' ]
  "récursif, depuis le répertoire courant"
  value [ ^self from: '.' ]
  from: path [ ^self from: path maxDepth: 1000000 ]
  from: path maxDepth: n [
    | r |
    r := OrderedCollection new.
    self collect: path depth: n into: r.
    ^r
  ]
  collect: path depth: n into: r [
    | e |
    e := FileEntry path: path label: path.
    r add: e.
    (n > 0 and: [e isDirectory and: [e isLink not]]) ifTrue: [self collectIn: path depth: n - 1 into: r]
  ]
  "contenu de dir (répertoire, pas un lien), attributs lus en un appel par répertoire"
  collectIn: dir depth: n into: r [
    (FileEntry entriesIn: dir hidden: true fullLabels: true) do: [:e |
      r add: e.
      (n > 0 and: [e isDirectory and: [e isLink not]]) ifTrue: [self collectIn: e path depth: n - 1 into: r]]
  ]
  from: path where: aBlock [ ^(self from: path) select: aBlock ]
  name: glob [ ^self from: '.' name: glob ]
  from: path name: glob [ ^self from: path where: [:e | Glob match: glob name: e name] ]
  from: path type: t [ ^self from: path where: [:e | self is: e type: t] ]
  from: path name: glob type: t [
    ^self from: path where: [:e | (self is: e type: t) and: [Glob match: glob name: e name]]
  ]
  from: path larger: n [ ^self from: path where: [:e | e isFile and: [e isLink not and: [e size > n]]] ]
  from: path smaller: n [ ^self from: path where: [:e | e isFile and: [e isLink not and: [e size < n]]] ]
  from: path newer: ref [
    | t |
    t := Fs mtime: ref.
    ^self from: path where: [:e | e modified > t]
  ]
  is: e type: t [
    t = #link ifTrue: [^e isLink].
    t = #dir ifTrue: [^e isDirectory and: [e isLink not]].
    t = #file ifTrue: [^e isFile and: [e isLink not]].
    ^RunError signal: 'find: unknown type ' , t printString , ' (#file #dir #link)'
  ]
  removeFrom: path name: glob [
    | l |
    l := self from: path name: glob type: #file.
    l do: [:e | Fs unlink: e path].
    ^l size
  ]
]

Command subclass: Env [
  helpText [ ^'env                  all variables (NAME->value)
  env at: NAME        value of a variable (nil if unset)
  env at: NAME ifAbsent: [...]
  env at: NAME put: v   set a variable for this process (inherited by processes and programs it starts)
  env remove: NAME    unset a variable
  env expand: text    replace $NAME and ${NAME} in text' ]
  value [ ^Fs env ]
  all [ ^Fs env ]
  at: name [ ^Fs getenv: name ]
  at: name ifAbsent: aBlock [ | v | v := Fs getenv: name. ^v isNil ifTrue: [aBlock value] ifFalse: [v] ]
  at: name put: value [ ^Fs setenv: name to: value ]
  remove: name [ Fs unsetenv: name. ^name ]
  isNameChar: c [ ^(c >= 48 and: [c <= 57]) or: [(c >= 65 and: [c <= 90]) or: [(c >= 97 and: [c <= 122]) or: [c = 95]]] ]
  expand: s [
    | out i n c j name v |
    out := ''. i := 1. n := s size.
    [i <= n] whileTrue: [
      c := (s at: i) value. name := nil.
      c = 36 ifTrue: [
        j := i + 1.
        (j <= n and: [(s at: j) value = 123])
          ifTrue: [
            j := j + 1.
            [j <= n and: [(s at: j) value ~= 125]] whileTrue: [j := j + 1].
            j <= n ifTrue: [name := s copyFrom: i + 2 to: j - 1. i := j]]
          ifFalse: [
            [j <= n and: [self isNameChar: (s at: j) value]] whileTrue: [j := j + 1].
            j > (i + 1) ifTrue: [name := s copyFrom: i + 1 to: j - 1. i := j - 1]]].
      name isNil
        ifTrue: [out := out , (s copyFrom: i to: i)]
        ifFalse: [v := Fs getenv: name. v isNil ifFalse: [out := out , v]].
      i := i + 1].
    ^out
  ]
  shellString [
    | s |
    s := WriteStream on: (String new: 1024).
    self value do: [:kv | s nextPutAll: kv key; nextPut: $=; nextPutAll: kv value; nextPut: (Character value: 10)].
    ^s contents
  ]
]

"commandes externes : `sh run: 'git status'` renvoie la sortie, `sh status` le code de sortie"
Command subclass: Sh [
  helpText [ ^'sh run: command      run a command with sh, returns its output
  sh status           exit code of the last run' ]
  value [ ^self helpText ]
  run: cmd [ ^Fs run: cmd ]
  status [ ^Fs status ]
]

Error subclass: RunError [
  description [ ^'Run error' ]
  defaultAction [ ^self primFail: self messageText ]
]

"résultat d'un programme lancé : sortie (stderr fusionné), code de sortie"
Object subclass: ProcessResult [
  | output status command errorOutput echoed |
  "echoed : nil, ou le nombre d'octets de output déjà montrés au fil de l'eau"
  ProcessResult class >> output: o status: s command: c [ ^self basicNew setOutput: o status: s command: c ]
  setOutput: o status: s command: c [ output := o. status := s. command := c. errorOutput := '' ]
  setCommand: c [ command := c ]
  "la sortie a déjà été montrée au fur et à mesure (en entier, ou ses n premiers octets)"
  markEchoed [ echoed := output size ]
  markEchoed: n [ echoed := n ]
  isEchoed [ ^echoed notNil ]
  "octets de la sortie qui n'ont pas été montrés (affichage arrêté par la limite)"
  hiddenSize [ ^echoed isNil ifTrue: [0] ifFalse: [output size - echoed max: 0] ]
  output [ ^output ]
  "erreurs (stderr) quand elles n'ont pas été fusionnées dans output"
  errorOutput [ ^errorOutput ]
  errorOutput: s [ errorOutput := s ]
  status [ ^status ]
  command [ ^command ]
  succeeded [ ^status = 0 ]
  lines [ ^output splitLines ]
  "lève RunError si le code de sortie n'est pas 0, sinon se renvoie"
  check [
    status = 0 ifFalse: [^RunError signal: command , ': exit status ' , status printString].
    ^self
  ]
  asPipeInput [ ^output ]
  "succès sans sortie (ex. run tty:) : le shell n'affiche rien"
  isSilentResult [ ^(output isEmpty or: [self isEchoed and: [self hiddenSize = 0]]) and: [status = 0] ]
  displayString [ ^output ]
  printOn: aStream [ aStream nextPutAll: 'ProcessResult('; nextPutAll: command; nextPutAll: ' -> '; print: status; nextPut: $) ]
  shellString [
    | text |
    text := self isEchoed
      ifTrue: [self hiddenSize = 0
        ifTrue: ['']
        ifFalse: [Ansi gray: '… ' , self hiddenSize humanSize , ' de sortie non affichés (output)']]
      ifFalse: [output].
    (text size > 0 and: [(text at: text size) value = 10]) ifTrue: [text := text copyFrom: 1 to: text size - 1].
    status = 0 ifFalse: [
      text := (text isEmpty ifTrue: [''] ifFalse: [text , (String new: 1 withAll: (Character value: 10))]) ,
        (Ansi red: '[exit ' , status printString , ']')].
    ^text
  ]
]

Object extend [
  isSilentResult [ ^false ]
  "valeur reçue par une étape Pipe"
  asPipeInput [ ^self ]
]

"programmes : `run command: 'git' args: #('status' '-s')` (sans shell) ou `run line: 'git status -s'`"
Command subclass: Run [
  helpText [ ^'run command: prog args: #(a b)         run a program (no shell), returns a ProcessResult
  run command: prog args: list stdin: text   same, with text on standard input
  run line: ''prog a "b c"''                  same, the line is split into words (quotes allowed)
  run line: line stdin: text
  run tty: ''vim notes.txt''                  run an interactive program on the terminal (returns the status)
  run tty: prog args: #(a b)                same, without splitting a line
  run stream: line                          start a program as a streaming pipe source
  run split: line                           the words of a line
  run which: name                           path of a program found in PATH (nil if none)
  !prog a b!                                (shell only) run prog, *, ? and ~ expanded, @{expr} for values;
                                            a non-zero status stops the line (see :help)
  Results: output status succeeded check lines (check fails when the status is not 0)' ]
  value [ ^self helpText ]
  command: c args: list [ ^self command: c args: list stdin: '' ]
  command: c args: list stdin: text [
    | argv |
    argv := OrderedCollection new. argv add: c.
    list do: [:w | argv add: w].
    ^Fs exec: argv stdin: text echo: Fs echoing
  ]
  "programme lancé comme source de pipe : sa sortie passe à l'étape suivante au fil de l'eau
   (run stream: 'producteur' ==> exec: 'consommateur')"
  stream: line [
    | words j |
    words := self split: line.
    words isEmpty ifTrue: [^RunError signal: 'empty command'].
    j := Job launch: words options: 'merge'.
    j closeInput.
    ^PipeStage on: j
  ]
  tty: line [
    | words |
    words := self split: line.
    words isEmpty ifTrue: [^RunError signal: 'empty command'].
    ^Fs execTty: words
  ]
  tty: c args: list [
    | argv |
    argv := OrderedCollection new. argv add: c.
    list do: [:w | argv add: w].
    ^Fs execTty: argv
  ]
  line: line [ ^self line: line stdin: '' ]
  line: line stdin: text [
    | words |
    words := self split: line.
    words isEmpty ifTrue: [^RunError signal: 'empty command'].
    ^Fs exec: words stdin: text echo: Fs echoing
  ]
  "mots séparés par des blancs ; les guillemets simples ou doubles groupent, l'antislash protège le caractère suivant"
  split: s [
    | r cur inWord q i n c |
    r := OrderedCollection new. cur := ''. inWord := false. q := 0. i := 1. n := s size.
    [i <= n] whileTrue: [
      c := (s at: i) value.
      q ~= 0
        ifTrue: [c = q ifTrue: [q := 0] ifFalse: [cur := cur , (s copyFrom: i to: i)]]
        ifFalse: [
          (c = 39 or: [c = 34])
            ifTrue: [q := c. inWord := true]
            ifFalse: [
              (c = 32 or: [c = 9 or: [c = 10]])
                ifTrue: [inWord ifTrue: [r add: cur. cur := ''. inWord := false]]
                ifFalse: [
                  inWord := true.
                  (c = 92 and: [i < n]) ifTrue: [i := i + 1].
                  cur := cur , (s copyFrom: i to: i)]]].
      i := i + 1].
    q ~= 0 ifTrue: [^RunError signal: 'unterminated quote'].
    inWord ifTrue: [r add: cur].
    ^r
  ]
  which: name [
    | path i start d p found n |
    (name indexOf: $/) > 0 ifTrue: [^(Fs exists: name) ifTrue: [name] ifFalse: [nil]].
    path := Fs getenv: 'PATH'.
    path isNil ifTrue: [^nil].
    path := path , ':'. n := path size. start := 1. i := 1. found := nil.
    [i <= n and: [found isNil]] whileTrue: [
      (path at: i) value = 58 ifTrue: [
        d := path copyFrom: start to: i - 1.
        d isEmpty ifTrue: [d := '.'].
        p := Fs join: d with: name.
        ((Fs exists: p) and: [(Fs isDirectory: p) not]) ifTrue: [found := p].
        start := i + 1].
      i := i + 1].
    ^found
  ]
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
  Smalltalk at: 'sh' put: Sh new.
  Smalltalk at: 'run' put: Run new
]

"heure murale (op TIME 43) : voir 86-date.st (Date today)"
Fs class extend [
  "heure murale : #(secondes UTC, microsecondes, décalage local en secondes)"
  wallClock [ ^((self data: 43 a: nil b: nil) substrings collect: [:s | s asSignedInteger]) asArray ]
  "secondes depuis 1970 en heure locale"
  localSeconds [ | w | w := self wallClock. ^(w at: 1) + (w at: 3) ]
]

"Accès aux fichiers, aux programmes et au réseau d'un processus d'un vat léger (plan des applications
 en vats légers, étape 3) : une facette qui garde une capacité #system et ne la sert que pour les
 appels système qu'elle couvre — chemins sous ses racines (lecture, ou écriture si la racine est
 inscriptible), programmes (allowExec:), réseau (allowNetwork: #any ou #('hôte:port' …) ; les
 sockets suivantes seulement celles qu'elle a ouvertes), variables d'environnement (lecture) ; le
 reste (conteneurs, image, code de la VM, liens symboliques…) jamais. Posée dans l'environnement
 d'un processus (#fileAccess, héritée par ceux qu'il crée) : Fs class>>vatSys:… la consulte quand
 une primitive système est refusée. Seul l'hôte la crée et l'élargit ; revoke la vide."
Object subclass: FileAccess [
  | capability roots exec network env owned |
  "journal des refus (mise au point, inventaire) : nil, ou une collection de #(op chemin)"
  Refusals := nil.
  "variables partagées par tous les domaines (étape 6) : le journal des refus (l'hôte y lit ce qui a été refusé aux vats)"
  FileAccess class >> sharedVariables [ ^#(#Refusals) ]
  FileAccess class >> noteRefusal: op a: a [ Refusals isNil ifFalse: [Refusals add: {op. a}] ]
  "aBlock évalué (depuis l'hôte) en notant les appels système refusés aux processus des vats :
   rend les #(op chemin) dans l'ordre"
  FileAccess class >> refusalsDuring: aBlock [
    | old r |
    old := Refusals.
    Refusals := OrderedCollection new.
    [aBlock value] ensure: [r := Refusals. Refusals := old].
    ^r asArray
  ]
  FileAccess class >> new [ ^self basicNew init ]
  init [
    | root |
    root := Capability system.
    root isNil ifTrue: [^CapabilityError new signal: 'a FileAccess is made by the host'].
    capability := root attenuateTo: #system.
    roots := OrderedCollection new.
    exec := false. network := #(). env := true.
    owned := Set new
  ]
  checkHost [ Process active vat isNil ifFalse: [^CapabilityError new signal: 'only the host widens a FileAccess'] ]
  "--- réglage (hôte)"
  addRoot: aPath writable: aBoolean [
    | p |
    self checkHost.
    p := (Fs absolute: aPath) primNormalizePath.
    roots := roots reject: [:r | r first = p].
    roots add: {p. aBoolean == true}
  ]
  removeRoot: aPath [ | p | p := (Fs absolute: aPath) primNormalizePath. roots := roots reject: [:r | r first = p] ]
  roots [ ^(roots collect: [:r | r first]) asArray ]
  isWritable: aPath [ | p | p := aPath primNormalizePath. ^roots anySatisfy: [:r | r first = p and: [r last]] ]
  allowExec: aBoolean [ self checkHost. exec := aBoolean == true ]
  allowNetwork: anyOrArray [ self checkHost. network := anyOrArray ]
  "une adresse (hôte:port) de plus"
  addNetwork: aHostPort [
    self checkHost.
    network == #any ifTrue: [^self].
    (network includes: aHostPort) ifFalse: [network := network asArray , {aHostPort}]
  ]
  allowEnv: aBoolean [ self checkHost. env := aBoolean == true ]
  allowsExec [ ^exec ]
  network [ ^network ]
  "plus rien (et les processus qui la tiennent non plus)"
  revoke [ capability revoke. roots := OrderedCollection new ]
  isRevoked [ ^capability isRevoked ]
  "--- décision"
  covers: aPath write: aBoolean [
    | p |
    (aPath isString and: [aPath notEmpty and: [aPath first = $/]]) ifFalse: [^false].
    p := aPath primNormalizePath.
    ^roots anySatisfy: [:r | (aBoolean not or: [r last]) and: [
      p = r first or: [p startsWith: (r first = '/' ifTrue: ['/'] ifFalse: [r first , '/'])]]]
  ]
  isAncestorOfWritableRoot: aPath [
    | p |
    (aPath isString and: [aPath notEmpty and: [aPath first = $/]]) ifFalse: [^false].
    p := aPath primNormalizePath.
    p = '/' ifTrue: [^roots anySatisfy: [:r | r last]].
    ^roots anySatisfy: [:r | r last and: [r first startsWith: p , '/']]
  ]
  "opérations : sans autorité (répertoire courant de la VM, longueur, heure, hachage, compte
   d'instructions, événements prêts),
   environnement lu, chemins lus, chemins écrits, programmes et leurs jobs, réseau"
  FileAccess class >> freeOps [ ^#(1 20 43 53 74 85) ]
  FileAccess class >> envOps [ ^#(15 19) ]
  FileAccess class >> readOps [ ^#(3 4 5 6 11 16 23 27 28 29 44 72 73) ]
  FileAccess class >> writeOps [ ^#(7 8 9 12 13 24 25 55 56 57) ]
  FileAccess class >> execOps [ ^#(14 22 30 31 32 33 34 35 36 37 38 39 40 41 42 75) ]
  FileAccess class >> netOps [ ^#(45 46 47 48 49 50 51 52 54) ]
  "TLS (epic #587, step 5): the session ops and the anchor sets are computation over bytes and
   numbers the caller holds (the VM's numbers are sparse: holding one is the authority); what
   names files (a server's cert= and key=, an identity loaded or saved) needs these files"
  FileAccess class >> tlsOps [ ^#(97 98 99 100 101 102 103 104 105 106) ]
  permits: op a: a b: b [
    capability isRevoked ifTrue: [^false].
    (FileAccess freeOps includes: op) ifTrue: [^true].
    (FileAccess envOps includes: op) ifTrue: [^env].
    "nature d'un ancêtre d'une racine inscriptible, ou le créer : ce qu'il faut pour créer la racine
     elle-même (Fs mkdirAll:)"
    ((op = 3 or: [op = 16 or: [op = 7]]) and: [self isAncestorOfWritableRoot: a]) ifTrue: [^true].
    (FileAccess readOps includes: op) ifTrue: [^self covers: a write: false].
    (FileAccess writeOps includes: op) ifTrue: [^self covers: a write: true].
    "renommer : les deux chemins inscriptibles"
    op = 10 ifTrue: [^(self covers: a write: true) and: [self covers: b write: true]].
    (FileAccess execOps includes: op) ifTrue: [^exec].
    (FileAccess netOps includes: op) ifTrue: [^self permitsNet: op a: a b: b].
    op = 107 ifTrue: [^self permitsFd: a].
    (FileAccess tlsOps includes: op) ifTrue: [^self permitsTls: op a: a].
    ^false
  ]
  "descriptors (op 107, epic #616): with the network allowed, new shared memory, and only the sockets
   and handles it opened"
  permitsFd: a [
    | w |
    (network == #any or: [network notEmpty]) ifFalse: [^false].
    a isString ifFalse: [^false].
    w := a substrings.
    (w isEmpty or: [w size < 2]) ifTrue: [^false].
    w first = 'memfd' ifTrue: [^true].
    (w first = 'recv' or: [w first = 'count' or: [w first = 'send']]) ifTrue: [
      (owned includes: (w at: 2)) ifFalse: [^false].
      ^(w copyFrom: 3 to: w size) allSatisfy: [:h | owned includes: 'fd' , h]].
    ^owned includes: 'fd' , (w at: 2)
  ]
  "TLS_NEW and TLS_IDENTITY: every cert= and key= of the options covered (written by save)"
  permitsTls: op a: a [
    | words write |
    (op = 97 or: [op = 105]) ifFalse: [^true].
    a isString ifFalse: [^false].
    words := a substrings.
    write := op = 105 and: [words notEmpty and: [words first = 'save']].
    ^words allSatisfy: [:w |
      ((w startsWith: 'cert=') or: [w startsWith: 'key='])
        ifTrue: [self covers: (w copyFrom: (w indexOf: $=) + 1 to: w size) write: write]
        ifFalse: [true]]
  ]
  permitsNet: op a: a b: b [
    (network == #any or: [network notEmpty]) ifFalse: [^false].
    "écouter, se connecter : l'adresse (hôte:port) ; certificat TLS : un répertoire sous les racines"
    (op = 45 or: [op = 47]) ifTrue: [^network == #any or: [network includes: a]].
    op = 54 ifTrue: [^self covers: a write: true].
    "les autres : une socket qu'elle a ouverte"
    ^owned includes: a
  ]
  run: op a: a0 b: b0 dir: d env: e [
    | r a b |
    "chemins passés tels que vérifiés (normalisés : pas de .. résolu autrement par le système)"
    a := a0. b := b0.
    ((FileAccess readOps includes: op) or: [(FileAccess writeOps includes: op) or: [op = 10]]) ifTrue: [a := a0 primNormalizePath].
    op = 10 ifTrue: [b := b0 primNormalizePath].
    "la capacité de l'accès, passée à la primitive (étape 9 : plus de grant: ambiant)"
    r := e notNil
      ifTrue: [Fs capSys: op a: a b: b dir: d env: e cap: capability]
      ifFalse: [d notNil ifTrue: [Fs capSys: op a: a b: b dir: d cap: capability] ifFalse: [Fs capSys: op a: a b: b cap: capability]].
    ((op = 45 or: [op = 46 or: [op = 47]]) and: [r >= 0]) ifTrue: [owned add: r printString].
    (op = 107 and: [r > 0 and: [(a startsWith: 'memfd') or: [a startsWith: 'recv']]]) ifTrue: [owned add: 'fd' , r printString].
    ^r
  ]
  printOn: aStream [
    aStream nextPutAll: 'a FileAccess'; print: self roots.
    exec ifTrue: [aStream nextPutAll: ' +exec'].
    (network == #any or: [network notEmpty]) ifTrue: [aStream nextPutAll: ' +net'].
    self isRevoked ifTrue: [aStream nextPutAll: ' (revoked)']
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Ansi Array Capability CapabilityError Character Delay Dictionary Error FileText Glob Integer IoCopyJob IoMoveJob Job
  Object OrderedCollection PipeStage Process Set Smalltalk String WriteStream"
