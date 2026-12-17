"Base objet serveur, étape 0 (#284) : limites en taille. Pour chaque taille N (nombre d'objets),
 une base neuve remplie par transactions de B objets (une chaîne par transaction, rangée sous un
 entier) ; puis : débit d'écriture, taille du journal, ouverture sans et avec point de reprise,
 mémoire vivante prise par la base ouverte (index des versions et oids des commits : octets par
 objet), table des oids (Dictionary au-delà de 2^24), chargement à froid d'une chaîne, après
 éviction, durée de la sauvegarde (verrou d'écriture tenu) et du compactage (accès exclusif). Une taille par processus (une base refermée reste retenue
 en mémoire) : ./bench/odbscale.sh 10000 100000 1000000. Lancer une taille (temps réel, fichiers dans $ST_BENCH_DIR, par défaut
 /tmp/st-bench-odbscale, retiré à la fin) :
   ./target/release/st --heap-max 8589934592 bench/realtime/odbscale.st
 $ODB_SIZES : tailles (par défaut '10000 100000 1000000') ; $ODB_BATCH : objets par transaction
 (10000) ; $ODB_KEEP=1 : garde les bases ; $ODB_PHASE : write ou read (bench/odbscale.sh) ;
 $ODB_NO_COMPACT=1 : sans le compactage."

Object subclass: OdbScaleItem [
  | n next |
  n [ ^n ] n: i [ n := i ]
  next [ ^next ] next: o [ next := o ]
]

Object subclass: OdbScale [
  | dir sizes batch phase |
  setUp [
    dir := (Fs getenv: 'ST_BENCH_DIR') ifNil: ['/tmp/st-bench-odbscale'].
    sizes := ((Fs getenv: 'ODB_SIZES') ifNil: ['10000 100000 1000000']) substrings collect: [:s | s asNumber].
    batch := ((Fs getenv: 'ODB_BATCH') ifNil: ['10000']) asNumber.
    "ODB_PHASE : write (écrit la base et s'arrête), read (la suite, sur la base écrite : mesure de la
     mémoire dans un processus neuf), rien : les deux"
    phase := Fs getenv: 'ODB_PHASE'.
    phase = 'read' ifTrue: [^self].
    (Fs exists: dir) ifTrue: [rm tree: dir].
    Fs mkdir: dir
  ]
  "temps d'un bloc (ms), sa valeur ignorée"
  ms: aBlock [ | t0 | t0 := Delay clock. aBlock value. ^Delay clock - t0 // 1000 ]
  live [ Smalltalk gcAtOnce. Smalltalk gcAtOnce. ^Smalltalk gcStats at: #liveBytes ]
  chain: k from: base [
    | head x |
    head := x := OdbScaleItem new n: base.
    2 to: k do: [:i | | y | y := OdbScaleItem new n: base + i. x next: y. x := y].
    ^head
  ]
  walk: head [ | x c | c := 0. x := head. [x == nil] whileFalse: [c := c + 1. x := x next]. ^c ]
  bytesOf: path [
    | t |
    t := 0.
    (Fs names: path) do: [:f | | p |
      p := path , '/' , f.
      t := t + ((Fs isDirectory: p) ifTrue: [self bytesOf: p] ifFalse: [Fs size: p])].
    ^t
  ]
  line: label value: v [ Transcript showCr: '  ' , label , (String new: (40 - label size max: 1) withAll: $ ) , v ]
  run [
    self setUp.
    sizes do: [:n |
      phase = 'read' ifFalse: [self write: n].
      phase = 'write' ifFalse: [self read: n]].
    ((Fs getenv: 'ODB_KEEP') = '1' or: [phase = 'write']) ifFalse: [rm tree: dir].
    Transcript showCr: 'fini'
  ]
  write: n [
    | path db txs t b first last |
    path := dir , '/n' , n printString.
    txs := n + batch - 1 // batch.
    b := n min: batch.
    Transcript cr; showCr: '== ' , n printString , ' objets (' , txs printString , ' transactions de ' , b printString , ')'.
    db := ObjectDB open: path.
    t := self ms: [1 to: txs do: [:i | | ti |
      ti := self ms: [db transaction: [db at: i put: (self chain: b from: i * batch)]].
      i = 1 ifTrue: [first := ti].
      last := ti]].
    self line: 'écriture' value: t printString , ' ms, ' , (n * 1000 // (t max: 1)) printString , ' objets/s, '
      , (txs * 1000 // (t max: 1)) printString , ' tx/s'.
    self line: 'première et dernière transaction' value: first printString , ' ms, ' , last printString , ' ms'.
    db close.
    db := nil.
    self line: 'journal et index' value: ((self bytesOf: path) // 1024) printString , ' Ko, '
      , ((self bytesOf: path) // n) printString , ' octets/objet'
  ]
  read: n [
    | path db t m0 m1 b |
    path := dir , '/n' , n printString.
    b := n min: batch.
    "mémoire : avant et après l'ouverture (dans un processus neuf avec ODB_PHASE=read : la session
     de l'écrivain retient ce qu'elle a écrit)"
    m0 := self live.
    t := self ms: [db := ObjectDB open: path].
    self line: 'première ouverture' value: t printString , ' ms'.
    m1 := self live.
    self line: 'mémoire de la base ouverte' value: ((m1 - m0) // 1024) printString , ' Ko, '
      , ((m1 - m0) // n) printString , ' octets/objet'.
    self line: 'index' value: db oidCount printString , ' oids, ' , db deltaSize printString , ' en mémoire (delta), '
      , (db pageStore bytesOnDisk // 1024) printString , ' Ko de pages, ' , db pageStore cachedPages printString , ' pages en cache'.
    db checkpoint.
    db close.
    db := nil.
    t := self ms: [db := ObjectDB open: path].
    self line: 'ouverture avec point de reprise' value: t printString , ' ms'.
    m1 := self live.
    self line: 'mémoire après point de reprise' value: ((m1 - m0) // 1024) printString , ' Ko, '
      , ((m1 - m0) // n) printString , ' octets/objet'.
    t := self ms: [self walk: (db at: 1)].
    self line: 'chargement à froid' value: (t * 1000 // b) printString , ' µs/objet (' , b printString , ')'.
    t := self ms: [self walk: (db at: 1)].
    self line: 'parcours à chaud' value: (t * 1000 // b) printString , ' µs/objet'.
    db evict.
    t := self ms: [self walk: (db at: 1)].
    self line: 'chargement après éviction' value: (t * 1000 // b) printString , ' µs/objet'.
    db close.
    "sauvegarde : copie de la génération sous le verrou d'écriture (les écrivains attendent tout ce temps)"
    t := self ms: [ObjectDB backup: path to: path , '-copie'].
    self line: 'sauvegarde (verrou d''écriture)' value: t printString , ' ms'.
    rm tree: path , '-copie'.
    "ODB_NO_COMPACT=1 : sans le compactage (plus d'une heure à 10^7 objets)"
    (Fs getenv: 'ODB_NO_COMPACT') = '1' ifTrue: [^self].
    t := self ms: [ObjectDB compact: path].
    self line: 'compactage' value: t printString , ' ms, journal ' , ((self bytesOf: path) // 1024) printString , ' Ko'
  ]
]

Eval [ OdbScale new run ]
