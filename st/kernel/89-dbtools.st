"Base objet, étape 13 : outils (en Smalltalk). ObjectDB stats: / verify: / backup:to: rendent un
 DbReport (lignes de statistiques, problèmes, remarques) ; la commande odb des shells les appelle,
 avec compact:, upgrade:, open:, browse: (outil du bureau, 99-dbtool.st).

 verify: relit tout le journal (sommes, numéros de commit), compare le point de reprise à cette
 relecture complète, puis parcourt depuis la racine la dernière version de chaque objet atteignable :
 forme connue, enregistrement lisible jusqu'au bout, références vers des oids existants. Classe
 disparue et forme dépassée sont des remarques (db upgrade), pas des problèmes. backup:to: copie la
 génération courante (segments, points de reprise, CURRENT) sous le verrou d'écriture : la copie
 est une base cohérente, synchronisée sur disque ; la destination ne doit pas exister."

"compte rendu d'un outil de la base"
Object subclass: DbReport [
  | title stats problems notes |
  DbReport class >> title: aString [ ^self new setTitle: aString ]
  setTitle: aString [ title := aString. stats := OrderedCollection new. problems := OrderedCollection new. notes := OrderedCollection new ]
  title [ ^title ]
  stat: label put: value [ stats add: label -> value ]
  statAt: label [ ^(stats detect: [:a | a key = label] ifNone: [nil -> nil]) value ]
  stats [ ^stats ]
  problem: aString [ problems add: aString ]
  note: aString [ notes add: aString ]
  problems [ ^problems ]
  notes [ ^notes ]
  isOk [ ^problems isEmpty ]
  shellString [
    | s |
    s := WriteStream on: (String new: 256).
    s nextPutAll: title; nextPutAll: (self isOk ifTrue: [' : OK'] ifFalse: [' : ' , problems size printString , ' problème(s)']).
    stats do: [:a | s nl; nextPutAll: '  '; nextPutAll: a key; nextPutAll: ' : '; nextPutAll: a value displayString].
    problems do: [:p | s nl; nextPutAll: '  ✗ '; nextPutAll: p].
    notes do: [:p | s nl; nextPutAll: '  · '; nextPutAll: p].
    ^s contents
  ]
  displayString [ ^self shellString ]
  printOn: aStream [ aStream nextPutAll: 'a DbReport('; nextPutAll: title; nextPutAll: (self isOk ifTrue: [' OK'] ifFalse: [' ' , problems size printString , ' problem(s)']); nextPut: $) ]
]

ObjectDB class extend [
  "statistiques de la base (sans vérification)"
  stats: aDirectory [
    | p v r |
    p := Fs absolute: aDirectory.
    (Fs isDirectory: p) ifFalse: [^DbError signal: 'db: no database in ' , p].
    v := self newOn: p readOnly: true shared: true.
    [r := DbReport title: 'base ' , p.
     self addStatsOf: v to: r]
      ensure: [v close].
    ^r
  ]
  addStatsOf: v to: r [
    | gen cps |
    gen := v generationDirectory.
    r stat: 'génération' put: (gen = v directory ifTrue: ['(racine)'] ifFalse: [Fs basename: gen]).
    r stat: 'segments' put: v log segments size.
    r stat: 'octets du journal' put: (self logBytesIn: gen).
    r stat: 'commits' put: v lastCommit.
    r stat: 'objets (oids)' put: v oidCount.
    r stat: 'octets de l''index' put: v pageStore bytesOnDisk.
    r stat: 'formes' put: v schema size.
    cps := v checkpointNames.
    r stat: 'point de reprise' put: (cps isEmpty ifTrue: ['aucun'] ifFalse: [(cps first copyFrom: 7 to: 16) asInteger printString])
  ]
  "formes enregistrées : numéro, classe, empreinte (82-classhash.st), état par rapport à la classe
   vivante (à jour, dépassée : db upgrade, disparue, format changé) ; les empreintes sont les mêmes d'une base à
   l'autre (comparer deux bases, ou une base et le code d'une autre version)"
  shapes: aDirectory [
    | p v r |
    p := Fs absolute: aDirectory.
    (Fs isDirectory: p) ifFalse: [^DbError signal: 'db: no database in ' , p].
    v := self newOn: p readOnly: true shared: true.
    [r := DbReport title: 'formes de ' , p.
     r stat: 'formes' put: v schema size.
     v schema infos do: [:i | | c state |
       state := nil.
       c := [i liveClassOrNil] on: DbError do: [:e | state := 'format changé'. e return: nil].
       state isNil ifTrue: [
         state := c isNil
           ifTrue: ['disparue']
           ifFalse: [(i hasShapeOf: c) ifTrue: ['à jour'] ifFalse: ['dépassée']]].
       r stat: i id printString , ' ' , i className put: i shapeHash , ' ' , state.
       state = 'à jour' ifFalse: [r note: i className , ' (' , i id printString , ') : forme ' , state]]]
      ensure: [v close].
    ^r
  ]
  "vérification complète (voir le commentaire du fichier)"
  verify: aDirectory [
    | p r v full |
    p := Fs absolute: aDirectory.
    r := DbReport title: 'base ' , p.
    (Fs isDirectory: p) ifFalse: [r problem: 'pas de base dans ' , p. ^r].
    v := [self new skipCheckpoint: true; setDir: p readOnly: true shared: true; yourself]
      on: DbError do: [:e | r problem: 'journal illisible : ' , e messageText. nil].
    v isNil ifTrue: [^r].
    self openDatabases add: v.
    [self addStatsOf: v to: r.
     "le point de reprise doit redonner ce que donne la relecture complète"
     v checkpointNames isEmpty ifFalse: [
       full := [self newOn: p readOnly: true shared: false] on: DbError do: [:e | r problem: 'point de reprise : ' , e messageText. nil].
       full isNil ifFalse: [
         [[self compareVersionsOf: full with: v into: r] on: DbError do: [:e | r problem: 'point de reprise : ' , e messageText]]
           ensure: [full close]]].
     self checkIndexOf: v into: r.
     self checkObjectsOf: v into: r.
     self checkQueryIndexesOf: v into: r]
      ensure: [v close].
    ^r
  ]
  "index des collections indexées (89-dbquery.st) comparés à leurs éléments ; une base dont ils
   s'écartent les reconstruit par db rebuildIndexes (ou upgrade)"
  checkQueryIndexesOf: v into: r [
    | reg |
    reg := [v indexRegistry] on: Error do: [:e | #()].
    reg isEmpty ifTrue: [^self].
    r stat: 'collections indexées' put: reg size.
    reg do: [:c |
      ([c verifyIndexes] on: Error do: [:e | {'lecture : ' , e messageText}])
        do: [:p | r problem: 'index de requête ' , p]]
  ]
  "dernière version de chaque oid : vue par le point de reprise (cp) et par la relecture complète"
  compareVersionsOf: cp with: v into: r [
    | bad |
    bad := 0.
    v latestRecordsDo: [:oid :last | | a |
      a := cp latestRecord: oid.
      (a isNil or: [a commit ~= last commit or: [a offset ~= last offset or: [a segment ~= last segment]]]) ifTrue: [bad := bad + 1]].
    cp liveCount = v liveCount ifFalse: [bad := bad + 1].
    bad > 0 ifTrue: [r problem: 'le point de reprise ne correspond pas au journal (' , bad printString , ' écart(s))']
  ]
  "index sur disque du point de reprise le plus récent : chaque page lue (sommes vérifiées), nombre d'oids"
  checkIndexOf: v into: r [
    | cp k |
    v checkpointNames isEmpty ifTrue: [^self].
    cp := [self newOn: v directory readOnly: true shared: false] on: DbError do: [:e | r problem: 'index : ' , e messageText. ^self].
    [k := [cp pageStore verify] on: DbError do: [:e | r problem: 'index : ' , e messageText. nil].
     k isNil ifFalse: [
       r stat: 'pages de l''index' put: (k at: 1).
       (k at: 2) = cp pageStore size ifFalse: [r problem: 'index : ' , (k at: 2) printString , ' oid(s) dans les pages, '
         , cp pageStore size printString , ' annoncé(s)']]]
      ensure: [cp close]
  ]
  checkObjectsOf: v into: r [
    | codec seen queue missing outdated |
    codec := DbCodec on: v schema.
    seen := Set new. queue := OrderedCollection new.
    missing := 0. outdated := 0.
    (v includesOid: 1) ifTrue: [queue add: 1].
    [queue isEmpty] whileFalse: [| oid rec b refs |
      oid := queue removeFirst.
      (seen includes: oid) ifFalse: [
        seen add: oid.
        rec := v latestRecord: oid.
        b := v bytesOf: rec.
        refs := [codec refsIn: b] on: DbError do: [:e | r problem: 'oid ' , oid printString , ' : ' , e messageText. #()].
        (v schema includesId: (codec classIdOf: b)) ifTrue: [| info |
          info := v schema infoAt: (codec classIdOf: b).
          info isMissing
            ifTrue: [missing := missing + 1]
            ifFalse: [info isOutdated ifTrue: [outdated := outdated + 1]]].
        refs do: [:x |
          (v includesOid: x)
            ifTrue: [(seen includes: x) ifFalse: [queue add: x]]
            ifFalse: [r problem: 'oid ' , oid printString , ' désigne l''oid ' , x printString , ' qui n''existe pas']]]].
    r stat: 'objets atteignables' put: seen size.
    r stat: 'objets inatteignables' put: v liveCount - seen size.
    v liveCount > seen size ifTrue: [r note: 'objets inatteignables : rendus par db collectGarbage (en ligne) ou compact: (hors ligne)'].
    missing > 0 ifTrue: [r note: missing printString , ' objet(s) de classe disparue (DbUnknown)'].
    outdated > 0 ifTrue: [r note: outdated printString , ' objet(s) de forme dépassée (upgrade)']
  ]
  "copie cohérente de la base (voir le commentaire du fichier)"
  backup: aDirectory to: aDestination [
    | p d v r |
    p := Fs absolute: aDirectory.
    d := Fs absolute: aDestination.
    (Fs isDirectory: p) ifFalse: [^DbError signal: 'db: no database in ' , p].
    (Fs exists: d) ifTrue: [^DbError signal: 'db: backup destination exists: ' , d].
    v := self newOn: p readOnly: true shared: true.
    r := DbReport title: 'copie de ' , p , ' dans ' , d.
    [v log writeLocked: [self copyGenerationOf: v to: d into: r]] ensure: [v close].
    ^r
  ]
  copyGenerationOf: v to: d into: r [
    | gen dgen files bytes |
    gen := v generationDirectory.
    Fs mkdir: d.
    Fs fsync: (DbLog parentOf: d).
    dgen := d.
    gen = v directory ifFalse: [
      dgen := d , '/' , (Fs basename: gen).
      Fs mkdir: dgen.
      Fs fsync: d].
    files := 0. bytes := 0.
    ((Fs names: gen) select: [:n | (n startsWith: 'log-') or: [(n startsWith: 'index-') or: [n startsWith: 'pages-']]]) do: [:n |
      bytes := bytes + (self copyFile: gen , '/' , n to: dgen , '/' , n).
      files := files + 1].
    Fs fsync: dgen.
    gen = v directory ifFalse: [
      Fs write: d , '/CURRENT' with: (Fs basename: gen).
      Fs fsync: d , '/CURRENT'.
      Fs fsync: d].
    r stat: 'fichiers' put: files.
    r stat: 'octets' put: bytes.
    r stat: 'commits' put: v log lastCommit
  ]
  "copie par morceaux de 4 Mo, synchronisée ; rend le nombre d'octets"
  copyFile: src to: dst [
    | size pos |
    size := Fs size: src.
    Fs write: dst with: ''.
    pos := 0.
    [pos < size] whileTrue: [| chunk |
      chunk := Fs read: src at: pos size: (4194304 min: size - pos).
      Fs append: dst with: chunk.
      pos := pos + chunk size].
    Fs fsync: dst.
    ^size
  ]
]

"commande des shells"
Command subclass: OdbCommand [
  helpText [ ^'odb open: path          the database in path (ObjectDB, created if needed)
  odb stats: path         statistics (commits, objects, log size, checkpoint)
  odb shapes: path        stored class shapes, their hashes and state (current, outdated, gone)
  odb verify: path        full check: log, checkpoint, every reachable object and reference
  odb compact: path       keep only the latest version of reachable objects (exclusive access)
  odb backup: path to: d  consistent copy of the database into a new directory
  odb upgrade: path       rewrite objects stored with an outdated class shape
  odb browse: path        open the database tool (desktop)
  odb monitor             coordinators, gem pools and web servers of this VM (docs/odb-serveur.md)' ]
  value [ ^self help ]
  open: path [ ^ObjectDB open: path ]
  stats: path [ ^ObjectDB stats: path ]
  shapes: path [ ^ObjectDB shapes: path ]
  verify: path [ ^ObjectDB verify: path ]
  compact: path [
    | r rep |
    r := ObjectDB compact: path.
    rep := DbReport title: 'compactage de ' , (Fs absolute: path).
    rep stat: 'objets gardés' put: (r at: 1); stat: 'octets avant' put: (r at: 2); stat: 'octets après' put: (r at: 3).
    ^rep
  ]
  backup: path to: dest [ ^ObjectDB backup: path to: dest ]
  upgrade: path [
    | r rep |
    r := (ObjectDB open: path) upgrade.
    rep := DbReport title: 'mise à jour de ' , (Fs absolute: path).
    rep stat: 'objets réécrits' put: (r at: 1); stat: 'laissés (classe disparue)' put: (r at: 2).
    ^rep
  ]
  browse: path [
    | d |
    d := Desktop forCommands ifNil: [RunError signal: 'odb: no desktop (st -i --gui)'].
    DbTool openIn: d dir: path.
    ^ShellSilent new
  ]
  printOn: aStream [ aStream nextPutAll: 'odb' ]
]

Eval [ Smalltalk at: 'odb' put: OdbCommand new ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Command DbCodec DbError DbLog DbTool Desktop Error Fs Object ObjectDB OrderedCollection RunError Set
  ShellSilent Smalltalk String WriteStream"
