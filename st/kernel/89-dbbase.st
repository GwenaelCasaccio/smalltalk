"Base objet (en Smalltalk), sur le journal (DbLog) et le codec : étapes 4 à 7.

 Une base = un répertoire. ObjectDB open: chemin rend la base ouverte de ce répertoire (une seule
 par session Smalltalk : tous les processus la partagent) ; ObjectDB read: chemin ouvre une vue
 privée en lecture seule (relit le journal ; tests, inspection). La base garde le journal, le
 schéma, l'index des versions (oid -> versions, par commit croissant : sur disque jusqu'au dernier
 point de reprise, DbPageStore (89-dbindex.st), en mémoire depuis : delta) et les oids de chaque
 commit encore utile à une session.

 Sessions (étape 7) : chaque processus Smalltalk a sa session (DbSession, créée au premier usage,
 non héritée par les processus qu'il crée) : ses propres copies des objets, un instantané (n° de
 commit). Hors transaction, on lit l'état de l'instantané ; toute écriture dans un objet enregistré
 est refusée (DbError, l'objet reprend son état). begin rafraîchit sur place les objets chargés
 jusqu'au dernier commit puis ouvre la transaction ; commit (isolation par instantané) : si un
 objet écrit a une version plus récente que l'instantané, CommitConflict (le premier qui valide
 gagne ; abort puis nouvel essai : transactionRetrying:) ; touch: objet le compte comme écrit
 (contre le « write skew » : deux transactions qui lisent la même donnée et écrivent chacune
 ailleurs). Écrire dans un objet de la session d'un autre processus est refusé ; le lire n'est pas
 détecté (règle : ne pas passer d'objets enregistrés d'un processus à l'autre).

 Refus : la VM note chaque première écriture dans un objet surveillé avec le processus qui écrit et
 lève le vecteur logiciel 9 ; son gestionnaire (ObjectDB distributeDirty) répartit les écritures
 entre les sessions et refuse ce qui doit l'être. Avec les interruptions masquées
 (withoutInterrupts:), le refus vient au démasquage ; si la liste a déborde (dirtyCapacity:), les
 écritures perdues ne peuvent plus être refusées : chaque session compare alors tous ses objets.

 Chargement paresseux (étape 6) : une référence vers un objet pas encore chargé est un DbStub
 (classe sans superclasse : tout message passe par doesNotUnderstand:), qui au premier message
 charge son objet (version de l'instantané de sa session) et ceux qu'il atteint (au plus faultBatch
 objets pas encore chargés, en largeur), puis un seul becomeForward: remplace tous les stubs du lot
 par leurs objets (collecte complète : un oid n'est jamais représenté que par un seul objet dans
 une session, stub avant, objet après) ; le message est alors renvoyé à l'objet. À un stub, on
 n'envoie que ==, dbIsStub, identityHash, dbStubOid, dbStubDb (tout autre message le charge).

 L'oid 1 est la tenue de la racine (DbRoot) : root / root: (n'importe quel objet enregistrable), et
 at: / at:put: / removeKey: / includesKey: / keys sur une racine Dictionary (créée au premier
 besoin). commit : chaque objet écrit dans la transaction (barrière d'écriture, étape 5) est
 réencodé et comparé à son dernier état enregistré ; les objets nouveaux atteints reçoivent un oid
 (parcours en largeur) ; un seul commit (trame) pour toutes les versions changées, durable au
 retour ; rend son numéro, ou nil si rien n'a changé. En cas d'erreur, rien n'est écrit ni
 attribué. abort : chaque objet modifié reprend son dernier état enregistré (sur place, ou par
 becomeForward: si sa taille a changé) ; les objets nouveaux redeviennent ordinaires.
 Chargement et rafraîchissement : dbAfterLoad (rehachage des dictionnaires : les hachages
 d'identité sont propres à chaque session), écritures de la phase de chargement non comptées ;
 l'état de référence de chaque objet est son encodage après coup. Un objet enregistré mais devenu
 inatteignable reste dans la session et le journal (compactage : étape 11)."

"objet pas encore chargé d'une session : un Proxy (81-proxy.st) dont la cible est son DbStub
 (session et oid), de gestionnaire DbStubHandler default. Le gestionnaire répond sans charger à
 identityHash, ~~, dbIsStub, dbStubOid, dbStubDb et dbPutOn: ; tout autre message charge l'objet
 (fault:, qui remplace le mandataire par l'objet chargé) et lui est transmis."
Object subclass: DbStub [
  | dbStubDb dbStubOid |
  DbStub class >> db: aSession oid: n [
    ^Proxy target: (self basicNew dbStubSetDb: aSession oid: n) handler: DbStubHandler default
  ]
  DbStub class >> dbStorable [ ^false ]
  dbStubSetDb: aSession oid: n [ dbStubDb := aSession. dbStubOid := n ]
  "la session (DbSession) du stub"
  dbStubDb [ ^dbStubDb ]
  dbStubOid [ ^dbStubOid ]
]

ProxyHandler subclass: DbStubHandler [
  Default := DbStubHandler new.
  DbStubHandler class >> default [ ^Default ]
  "la cible (session, oid) ne passe jamais par une primitive : son repli charge l'objet"
  allowsUnwrapping [ ^false ]
  proxy: p target: t send: aSelector [ ^self stub: p of: t send: aSelector arguments: #() ]
  proxy: p target: t send: aSelector with: a [ ^self stub: p of: t send: aSelector arguments: {a} ]
  proxy: p target: t send: aSelector with: a with: b [ ^self stub: p of: t send: aSelector arguments: {a. b} ]
  proxy: p target: t send: aSelector with: a with: b with: c [ ^self stub: p of: t send: aSelector arguments: {a. b. c} ]
  proxy: p target: t send: aSelector withArguments: args [ ^self stub: p of: t send: aSelector arguments: args ]
  stub: p of: t send: aSelector arguments: args [
    aSelector == #identityHash ifTrue: [^self identityHashOf: p].
    aSelector == #~~ ifTrue: [^(p == args first) not].
    aSelector == #dbIsStub ifTrue: [^true].
    aSelector == #dbStubOid ifTrue: [^t dbStubOid].
    aSelector == #dbStubDb ifTrue: [^t dbStubDb].
    aSelector == #dbPutOn: ifTrue: [args first putRef: p. ^p].
    "Wire : l'objet chargé"
    aSelector == #proxyWireForm ifTrue: [^t dbStubDb fault: p].
    "après fault:, le mandataire est remplacé par l'objet chargé"
    ^(t dbStubDb fault: p) perform: aSelector withArguments: args
  ]
]

Object extend [ dbIsStub [ ^false ] ]

"tenue de la racine d'une base (oid 1)"
Object subclass: DbRoot [
  | value |
  value [ ^value ]
  value: v [ value := v ]
]

"barrière d'écriture (prims 213-217, 10-object.lisp)"
Object extend [
  "pose (true) ou retire la surveillance ; rend l'ancien état (faux pour un SmallInteger)"
  primDbWatch: aBoolean [ <primitive: #objectDbWatch> ^false ]
  dbIsWatched [ <primitive: #objectDbIsWatched> ^false ]
]

"conflit au commit : des objets écrits ont été modifiés par un autre commit depuis l'instantané"
DbError subclass: CommitConflict [
  | oids |
  oids [ ^oids ]
  oids: anArray [ oids := anArray ]
]

Object subclass: ObjectDB [
  | dir log schema delta pages unfolded newOids pagesNextOid commitOids nextOid lock sessions readOnly closed users gen
    lastCheckpoint skipCheckpoint listeners typed stone frameHook snapshotFloor sessionKeys notifying listener lockTable
    freed gcSnapshot gcWritten retention loadedCode codeSerial |
  Open := nil.
  Registry := nil.
  Capacity := 65536.
  FaultBatch := 64.
  Retries := 10.
  "relire une trame coûte ≈ 36 ms : au plus 100 trames à relire à l'ouverture"
  CheckpointEvery := 100.
  "point de reprise aussi dès que tant d'oids ont changé depuis le précédent (mémoire du delta)"
  FoldLimit := 100000.
  "un point de reprise est écrit tous les n commits (nil = jamais automatiquement)"
  ObjectDB class >> checkpointEvery [ ^CheckpointEvery ]
  ObjectDB class >> checkpointEvery: n [ CheckpointEvery := n ]
  ObjectDB class >> foldLimit [ ^FoldLimit ]
  "objets chargés au plus par un défaut de stub (lui et ceux qu'il atteint, en largeur)"
  ObjectDB class >> faultBatch [ ^FaultBatch ]
  ObjectDB class >> faultBatch: n [ FaultBatch := n max: 1 ]
  "essais de transactionRetrying:"
  ObjectDB class >> retries [ ^Retries ]
  ObjectDB class >> retries: n [ Retries := n max: 1 ]
  "la base ouverte du répertoire (partagée par les processus) ; ouverte si besoin"
  ObjectDB class >> open: aDirectory [
    | p db |
    p := Fs absolute: aDirectory.
    db := self registry at: p ifAbsent: [nil].
    (db notNil and: [db isClosed not]) ifTrue: [^db].
    db := self newOn: p readOnly: false.
    self registry at: p put: db.
    ^db
  ]
  "vue privée en lecture seule (journal relu, instantané au dernier commit)"
  ObjectDB class >> read: aDirectory [ ^self newOn: (Fs absolute: aDirectory) readOnly: true ]
  "instance privée en écriture (hors du registre) : comme un autre processus st sur le même
   répertoire (tests)"
  ObjectDB class >> openUnshared: aDirectory [ ^self newOn: (Fs absolute: aDirectory) readOnly: false ]
  "base cliente d'un coordinateur (89-dbstone.st) : anAccess est sa facette (DbStoneAccess ici,
   ou FarRef vers celle d'un autre nœud) ; pas de fichier, pas de registre"
  ObjectDB class >> connect: anAccess [
    | db |
    self prepareBarrier.
    db := self new setStone: anAccess.
    self openDatabases add: db.
    ^db
  ]
  ObjectDB class >> newOn: aPath readOnly: aBoolean [ ^self newOn: aPath readOnly: aBoolean shared: true ]
  "shared : prend le verrou partagé users (toute instance ouverte ; le compactage le prend exclusif)"
  ObjectDB class >> newOn: aPath readOnly: aBoolean shared: aFlag [
    | db |
    self prepareBarrier.
    db := self new setDir: aPath readOnly: aBoolean shared: aFlag.
    self openDatabases add: db.
    ^db
  ]
  "ferme les instances de cette session Smalltalk sur le répertoire"
  ObjectDB class >> closeAllOn: aDirectory [
    | p |
    p := Fs absolute: aDirectory.
    (self openDatabases select: [:db | db directory = p]) do: [:db | db close]
  ]
  "répertoire de la génération courante du journal (fichier CURRENT ; sans lui, la base elle-même)"
  ObjectDB class >> generationDirOf: aPath [
    | c |
    (Fs exists: aPath , '/CURRENT') ifFalse: [^aPath].
    c := (Fs read: aPath , '/CURRENT') trimSeparators.
    ^aPath , '/' , c
  ]
  "--- compactage (étape 11) : ne garde que la dernière version des objets atteignables depuis la
   racine, dans une nouvelle génération du journal (gen-NNNNNN, commits renumérotés à partir de 1,
   trames d'au plus 4 Mo), avec son point de reprise ; puis CURRENT désigne la nouvelle génération
   (temporaire, fsync, renommage, fsync) et l'ancienne est supprimée. Une coupure avant la bascule
   laisse l'ancienne intacte (les restes sont nettoyés au compactage suivant), après, la nouvelle.
   Exige l'accès exclusif : les instances de cette session Smalltalk sont fermées, et aucun autre
   processus ne doit avoir la base ouverte (verrou users, sinon DbError). Les oids sont gardés.
   Rend {objets gardés. octets avant. octets après}."
  ObjectDB class >> compact: aDirectory [
    | p excl |
    p := Fs absolute: aDirectory.
    self closeAllOn: p.
    (Fs exists: p) ifFalse: [^DbError signal: 'db: no database in ' , p].
    excl := Fs tryLock: p , '/users' exclusive: true.
    excl isNil ifTrue: [^DbError signal: 'db: database in use (compaction needs exclusive access)'].
    ^[self compactLocked: p] ensure: [excl release]
  ]
  ObjectDB class >> compactLocked: p [
    | reader oldGen codec seen queue order n newName newDir newLog frame sz before after w |
    reader := self new setDir: p readOnly: true shared: false.
    "le parcours lit l'index dans le désordre : tout l'index en cache (≈ 26 octets par oid ; le
     compactage garde déjà un ensemble des oids atteints)"
    reader pageStore cacheLimit: reader oidCount // 256 + 64.
    oldGen := reader generationDirectory.
    before := self logBytesIn: oldGen.
    "objets atteignables depuis la racine, en largeur"
    codec := DbCodec on: reader schema.
    seen := Set new. queue := OrderedCollection new. order := OrderedCollection new.
    (reader includesOid: 1) ifTrue: [queue add: 1].
    [queue isEmpty] whileFalse: [| oid |
      oid := queue removeFirst.
      (seen includes: oid) ifFalse: [
        seen add: oid.
        order add: oid.
        (codec refsIn: (reader bytesOf: (reader latestRecord: oid))) do: [:r | (seen includes: r) ifFalse: [queue add: r]]]].
    "génération suivante ; restes d'un compactage interrompu supprimés"
    n := oldGen = p ifTrue: [0] ifFalse: [(oldGen copyFrom: oldGen size - 5 to: oldGen size) asInteger].
    newName := 'gen-' , (self pad: n + 1 width: 6).
    newDir := p , '/' , newName.
    (Fs names: p) do: [:x | ((x startsWith: 'gen-') and: [(p , '/' , x) ~= oldGen]) ifTrue: [self removeFlatDirectory: p , '/' , x]].
    Fs mkdir: newDir.
    Fs fsync: p.
    newLog := DbLog open: newDir lockPath: p , '/lock' after: nil.
    frame := DbFrame new.
    frame infos: (reader schema infos).
    sz := 0.
    order do: [:oid | | b |
      b := reader bytesOf: (reader latestRecord: oid).
      frame addOid: oid prev: 0 bytes: b.
      sz := sz + b size + 16.
      sz > 4194304 ifTrue: [newLog append: frame. frame := DbFrame new. sz := 0]].
    frame records isEmpty ifFalse: [newLog append: frame].
    after := self logBytesIn: newDir.
    "bascule"
    Fs write: p , '/CURRENT.tmp' with: newName.
    Fs fsync: p , '/CURRENT.tmp'.
    Fs rename: p , '/CURRENT.tmp' to: p , '/CURRENT'.
    Fs fsync: p.
    "ancienne génération"
    oldGen = p
      ifTrue: [(Fs names: p) do: [:x | ((x startsWith: 'log-') or: [(x startsWith: 'index-') or: [x startsWith: 'pages-']]) ifTrue: [Fs unlink: p , '/' , x]]]
      ifFalse: [self removeFlatDirectory: oldGen].
    Fs fsync: p.
    "point de reprise de la nouvelle génération"
    w := self new setDir: p readOnly: false shared: false.
    w checkpoint.
    ^{order size. before. after}
  ]
  "octets des segments du journal d'un répertoire de génération"
  ObjectDB class >> logBytesIn: aDir [
    | t |
    t := 0.
    (Fs names: aDir) do: [:x | (x startsWith: 'log-') ifTrue: [t := t + (Fs size: aDir , '/' , x)]].
    ^t
  ]
  ObjectDB class >> pad: n width: w [ | s | s := n printString. ^(String new: (w - s size max: 0) withAll: $0) , s ]
  "supprime les fichiers d'un répertoire (sans sous-répertoires) puis le répertoire"
  ObjectDB class >> removeFlatDirectory: aPath [
    (Fs exists: aPath) ifFalse: [^self].
    (Fs names: aPath) do: [:n | Fs unlink: aPath , '/' , n].
    Fs rmdir: aPath
  ]
  ObjectDB class >> registry [ ^Registry ifNil: [Registry := Dictionary new] ]
  ObjectDB class >> openDatabases [ ^Open ifNil: [Open := OrderedCollection new] ]
  "liste des écritures assez grande, vecteur 9 levé à chaque écriture notée, gestionnaire posé"
  ObjectDB class >> prepareBarrier [
    self primDirtyCapacity < Capacity ifTrue: [self primDirtyCapacity: Capacity].
    (Smalltalk signalHandlerAt: 9) isNil ifTrue: [Smalltalk onSignal: 9 do: [ObjectDB distributeDirty]].
    self primDirtyRaise: true
  ]
  "écritures notées depuis le relevé précédent : Array de paires (objet, processus), ou -1"
  ObjectDB class >> primTakeDirty [ <primitive: #objectDBTakeDirty> ^-1 ]
  ObjectDB class >> primDirtyCapacity: n [ <primitive: #objectDBDirtyCapacity> ^0 ]
  ObjectDB class >> primDirtyCapacity [ ^self primDirtyCapacity: -1 ]
  ObjectDB class >> primDirtyRaise: aBoolean [ <primitive: #objectDBDirtyRaise> ^false ]
  "capacité de la liste des écritures entre deux relevés (au-delà : comparaison complète)"
  ObjectDB class >> dirtyCapacity: n [ Capacity := n. self primDirtyCapacity: n ]
  ObjectDB class >> dirtyCapacity [ ^Capacity ]
  "relève la liste de la VM, la répartit entre les sessions des bases ouvertes, puis signale les
   refus (au processus qui a écrit ; tout de suite si c'est le processus actif)"
  ObjectDB class >> distributeDirty [
    | d refusals mine |
    d := self primTakeDirty.
    "-1 : débordement (sinon un tableau de paires)"
    d isInteger ifTrue: [^self openDatabases do: [:db | db noteOverflow]].
    refusals := OrderedCollection new.
    1 to: d size by: 2 do: [:i | | o p |
      o := d at: i. p := d at: i + 1.
      p isNil ifTrue: [p := Processor activeProcess].
      self openDatabases do: [:db | | r |
        r := db noteWrite: o by: p.
        r isNil ifFalse: [refusals add: p -> r]]].
    mine := nil.
    refusals do: [:a |
      a key == Processor activeProcess
        ifTrue: [mine isNil ifTrue: [mine := a value]]
        ifFalse: [a key isTerminated ifFalse: [a key signal: (DbError new messageText: a value)]]].
    mine isNil ifFalse: [^DbError new signal: mine]
  ]

  setDir: aPath readOnly: aBoolean shared: aFlag [
    | cp |
    dir := aPath.
    readOnly := aBoolean.
    (Fs exists: dir) ifFalse: [[Fs mkdir: dir] on: FileError do: [:e | (Fs isDirectory: dir) ifFalse: [e pass]]].
    "un compactage en cours tient ce verrou exclusif"
    users := aFlag ifTrue: [Fs lock: dir , '/users' exclusive: false timeoutMs: 10000] ifFalse: [nil].
    gen := ObjectDB generationDirOf: dir.
    schema := DbSchema new.
    delta := DbOidTable new.
    unfolded := DbOidTable new.
    newOids := 0.
    pagesNextOid := 0.
    pages := DbPageStore on: gen.
    commitOids := Dictionary new.
    nextOid := 2.
    lock := Semaphore forMutualExclusion.
    sessions := IdentityDictionary new.
    closed := false.
    cp := skipCheckpoint == true ifTrue: [nil] ifFalse: [self readCheckpoint].
    (cp notNil and: [self checkpointFits: (cp at: 1)]) ifFalse: [cp := nil].
    lastCheckpoint := 0.
    cp isNil ifFalse: [self installCheckpointData: (cp at: 2) start: (cp at: 1)].
    "une seule lecture du journal : la reprise passe chaque trame (après le point de reprise) à
     noteFrame:, qui reste le destinataire des commits des autres processus (catchUp)"
    log := DbLog open: gen lockPath: dir , '/lock' after: (cp isNil ifTrue: [nil] ifFalse: [cp at: 1]) listener: [:f | self noteFrame: f].
    (cp notNil and: [log usedStart isNil]) ifTrue: [^DbError signal: 'db: checkpoint rejected by the log'].
    schema clearPending
  ]
  setStone: anAccess [
    | st |
    log := DbStoneLog on: anAccess db: self.
    readOnly := false.
    closed := false.
    lock := Semaphore forMutualExclusion.
    sessions := IdentityDictionary new.
    st := log call: [:a | a state].
    (st isArray and: [st size = 5]) ifFalse: [^DbError signal: 'db: bad answer from the coordinator'].
    (st at: 1) isString ifFalse: [^DbError signal: 'db: bad answer from the coordinator'].
    dir := 'coordinator:' , (st at: 1).
    schema := DbSchema new.
    (st at: 4) do: [:d | schema merge: (DbClassInfo fromData: d)].
    schema clearPending.
    delta := DbOidTable new.
    unfolded := DbOidTable new.
    commitOids := Dictionary new.
    nextOid := st at: 3.
    pagesNextOid := nextOid.
    newOids := 0.
    pages := DbStonePages on: log size: (st at: 5).
    log lastCommit: (st at: 2).
    lastCheckpoint := st at: 2.
    stone := log
  ]
  "base cliente d'un coordinateur ?"
  isRemote [ ^stone notNil ]
  "nouvelle facette (coordinateur relancé sur le même répertoire) : les sessions continuent"
  reconnect: anAccess [
    stone isNil ifTrue: [^DbError signal: 'db: not a client of a coordinator'].
    self critical: [log access: anAccess].
    ^self
  ]
  "objet dbCommitted: n après chaque commit validé par le coordinateur (base cliente)"
  subscribe: anObject [
    stone isNil ifTrue: [^DbError signal: 'db: not a client of a coordinator'].
    ^log subscribe: anObject
  ]
  "bloc appelé avec chaque trame notée (coordinateur : commits servis aux clients)"
  frameHook: aBlock [ frameHook := aBlock ]
  "bloc qui rend le plus ancien instantané dont d'autres ont besoin (clients d'un coordinateur), ou nil"
  snapshotFloor: aBlock [ snapshotFloor := aBlock ]
  "versions en mémoire de l'oid (delta), ou nil"
  versionsOf: oid [ ^delta at: oid ifAbsent: [nil] ]
  "le point de reprise désigne-t-il un segment présent et assez long ? (même règle que DbLog)"
  checkpointFits: start [
    | p |
    p := gen , '/' , (DbLog segmentName: (start at: 1)).
    ^(Fs exists: p) and: [(Fs sizeAbs: p) >= (start at: 2)]
  ]
  directory [ ^dir ]
  log [ ^log ]
  schema [ ^schema ]
  lastCommit [ ^log lastCommit ]
  isReadOnly [ ^readOnly ]
  isClosed [ ^closed ]
  checkOpen [ closed ifTrue: [^DbError signal: 'db: closed'] ]
  close [
    closed ifTrue: [^self].
    ObjectDB distributeDirty.
    closed := true.
    "concurrence (89-dbconcur.st) : écouteur du coordinateur, verrous locaux, attentes"
    listener isNil ifFalse: [listener stop. listener := nil].
    lockTable isNil ifFalse: [lockTable close].
    sessions isNil ifFalse: [sessions do: [:s | s closeMailboxes]].
    stone isNil ifFalse: [stone detach].
    users isNil ifFalse: [users release].
    ObjectDB openDatabases remove: self ifAbsent: [nil].
    (ObjectDB registry at: dir ifAbsent: [nil]) == self ifTrue: [ObjectDB registry removeKey: dir]
  ]
  generationDirectory [ ^gen ]
  "avant setDir: : ne pas utiliser de point de reprise (tout le journal est relu ; db verify)"
  skipCheckpoint: aBoolean [ skipCheckpoint := aBoolean ]
  "--- index des versions : nombre d'oids, parcours (outils), magasin de pages, taille du delta"
  oidCount [ ^pages size + newOids ]
  "chaque oid et sa dernière version (oids des pages par ordre croissant, puis les nouveaux)"
  "dernière version de chaque objet (les objets rendus par le GC n'y sont pas)"
  latestRecordsDo: aBlock [
    pages keysAndValuesDo: [:oid :r | | l v |
      l := delta at: oid ifAbsent: [nil].
      v := l isNil ifTrue: [r] ifFalse: [l last].
      v isFreed ifFalse: [aBlock value: oid value: v]].
    delta keysAndValuesDo: [:oid :l |
      ((oid >= pagesNextOid or: [(pages includes: oid) not]) and: [l last isFreed not]) ifTrue: [aBlock value: oid value: l last]]
  ]
  pageStore [ ^pages ]
  "oids dont des versions sont en mémoire (écrites depuis le point de reprise, ou gardées pour une session)"
  deltaSize [ ^delta size ]
  commitsInMemory [ ^commitOids size ]
  "--- points de reprise (étape 11 ; incrémentaux depuis l'étape 1 du serveur, #285) : fichier
   index-NNNNNNNNNN de la génération : 'ODBIDX2' + saut de ligne, varint commit, segment, position
   (fin du journal à ce commit), prochain oid, formes écrites, puis la racine de l'index sur disque
   (varint nombre d'oids, hauteur, fichier (0 = vide), position, 8 octets de somme), puis SHA-256 de
   tout ce qui précède. Écrire un point de reprise range dans les pages les oids changés depuis le
   précédent (nœuds nouveaux seulement) puis oublie du delta ce qu'aucune session n'utilise plus.
   L'ancien format 'ODBIDX1' (dernière version de chaque oid à la suite) est encore lu : ses
   versions vont dans le delta, le point de reprise suivant les range dans les pages. À l'ouverture,
   le plus récent valide est pris et seule la suite du journal est relue. Écrit sous le verrou
   d'écriture : temporaire, fsync, renommage, fsync du répertoire ; seuls les deux plus récents sont
   gardés (les pages ne sont jamais réécrites : le précédent reste valide)."
  checkpoint [
    stone isNil ifFalse: [^DbError signal: 'db: checkpoints are written by the coordinator'].
    ^self critical: [log writeLocked: [self writeCheckpoint]]
  ]
  lastCheckpoint [ ^lastCheckpoint ]
  writeCheckpoint [
    | w body name tmp infos olds recs root |
    "les oids changés depuis le point de reprise précédent vont dans les pages"
    recs := OrderedCollection new: unfolded size.
    unfolded keysDo: [:oid | recs add: (delta at: oid) last].
    pages write: recs.
    unfolded := DbOidTable new.
    newOids := 0.
    pagesNextOid := nextOid.
    w := DbWriter new.
    w raw: 'ODBIDX2' , (String with: (Character value: 10)).
    w varint: log lastCommit; varint: log segments last; varint: log endSize; varint: nextOid.
    infos := schema infos reject: [:i | schema pending includes: i].
    w varint: infos size.
    infos do: [:i |
      w varint: i id; string: i className; varint: i fieldNames size.
      i fieldNames do: [:f | w string: f].
      w varint: i format].
    w varint: pages size; varint: pages height.
    root := pages root.
    root isNil
      ifTrue: [w varint: 0]
      ifFalse: [w varint: (root at: 1); varint: (root at: 2); raw: (root at: 3)].
    body := w contents.
    name := gen , '/index-' , (ObjectDB pad: log lastCommit width: 10).
    tmp := name , '.tmp'.
    Fs write: tmp with: body , (DbLog sha256: body).
    Fs fsync: tmp.
    Fs rename: tmp to: name.
    Fs fsync: gen.
    lastCheckpoint := log lastCommit.
    olds := self checkpointNames.
    olds size > 2 ifTrue: [(olds copyFrom: 3 to: olds size) do: [:n | Fs unlink: gen , '/' , n]].
    self prune.
    ^lastCheckpoint
  ]
  "plus ancien instantané d'une session vivante (le dernier commit s'il n'y en a pas)"
  oldestSnapshot [
    | m f |
    m := log lastCommit.
    sessions keysAndValuesDo: [:p :s | (p isTerminated or: [s snapshot isNil]) ifFalse: [m := m min: s snapshot]].
    snapshotFloor isNil ifFalse: [f := snapshotFloor value. f isNil ifFalse: [m := m min: f]].
    "instantané d'un marquage du GC en cours"
    gcSnapshot isNil ifFalse: [m := m min: gcSnapshot].
    ^m
  ]
  "oublie du delta les versions qu'aucune session ne peut plus lire (les pages ont la dernière) et
   les oids des commits que toutes les sessions ont déjà vus ; jamais un oid pas encore rangé"
  prune [
    | min drop |
    min := self oldestSnapshot.
    drop := OrderedCollection new.
    delta keysAndValuesDo: [:oid :list | | k |
      (unfolded includesKey: oid) ifFalse: [
        "version visible à min : la dernière de commit <= min"
        k := list size.
        [k > 1 and: [(list at: k) commit > min]] whileTrue: [k := k - 1].
        k = list size
          ifTrue: [drop add: oid]
          ifFalse: [(list at: k) commit <= min ifTrue: [(k - 1) timesRepeat: [list removeFirst]]]]].
    drop do: [:oid | delta removeKey: oid. pages forget: oid].
    (commitOids keys select: [:c | c <= min]) do: [:c | commitOids removeKey: c]
  ]
  "noms des points de reprise, le plus récent d'abord"
  checkpointNames [
    | r |
    r := ((Fs names: gen) select: [:n | n size = 16 and: [n startsWith: 'index-']]) asArray.
    r sort: [:a :b | a >= b].
    ^r
  ]
  "le plus récent point de reprise valide : {{segment. position. commit}. données}, ou nil"
  readCheckpoint [
    | names r i |
    (Fs exists: gen) ifFalse: [^nil].
    names := self checkpointNames.
    r := nil. i := 1.
    [r isNil and: [i <= names size]] whileTrue: [
      r := self checkpointAt: gen , '/' , (names at: i).
      i := i + 1].
    ^r
  ]
  checkpointAt: aPath [
    | raw body |
    raw := Fs read: aPath.
    raw size > 40 ifFalse: [^nil].
    body := raw copyFrom: 1 to: raw size - 32.
    (DbLog sha256: body) = (raw copyFrom: raw size - 31 to: raw size) ifFalse: [^nil].
    ^[self parseCheckpoint: body] on: DbError do: [:e | nil]
  ]
  "données : {prochain oid. formes. versions (ODBIDX1) ou {nombre. hauteur. racine} (ODBIDX2)}"
  parseCheckpoint: body [
    | rd magic commit seg pos data k infos recs |
    rd := DbReader on: body.
    magic := rd raw: 8.
    (magic = ('ODBIDX1' , (String with: (Character value: 10))) or: [magic = ('ODBIDX2' , (String with: (Character value: 10)))])
      ifFalse: [^nil].
    commit := rd varint. seg := rd varint. pos := rd varint.
    data := OrderedCollection new.
    data add: rd varint.
    k := rd varint.
    infos := OrderedCollection new.
    k timesRepeat: [| id name n fields |
      id := rd varint. name := rd string. n := rd varint.
      fields := OrderedCollection new.
      n timesRepeat: [fields add: rd string].
      infos add: (DbClassInfo id: id className: name fieldNames: fields asArray format: rd varint)].
    data add: infos.
    (magic at: 7) = $1
      ifTrue: [
        k := rd varint.
        recs := OrderedCollection new.
        k timesRepeat: [| oid c prev sg off size |
          oid := rd varint. c := rd varint. prev := rd varint. sg := rd varint. off := rd varint. size := rd varint.
          recs add: (DbLogRecord oid: oid prev: prev segment: sg offset: off size: size commit: c)].
        data add: recs]
      ifFalse: [| n h f root |
        n := rd varint. h := rd varint. f := rd varint.
        h > DbPageStore maxHeight ifTrue: [^nil].
        f > DbPageStore maxFile ifTrue: [^nil].
        root := f = 0 ifTrue: [nil] ifFalse: [{f. rd varint. rd raw: 8}].
        (root isNil and: [n > 0]) ifTrue: [^nil].
        data add: {n. h. root}].
    rd atEnd ifFalse: [^nil].
    ^{{seg. pos. commit}. data}
  ]
  "état du point de reprise (les commits qui le suivent arrivent par la reprise du journal)"
  installCheckpointData: data start: start [
    | idx |
    nextOid := data at: 1.
    (data at: 2) do: [:i | schema merge: i].
    idx := data at: 3.
    (idx isArray and: [idx size = 3 and: [(idx at: 1) isInteger]])
      ifTrue: [pages root: (idx at: 3) height: (idx at: 2) count: (idx at: 1). pagesNextOid := nextOid]
      ifFalse: [
        "ancien format : tout dans le delta, rangé dans les pages au point de reprise suivant"
        idx do: [:r | delta at: r oid put: (OrderedCollection with: r). unfolded at: r oid put: true].
        newOids := idx size].
    lastCheckpoint := start at: 3
  ]
  "point de reprise automatique (sous le verrou d'écriture, après un commit)"
  afterCommit [
    CheckpointEvery isNil ifTrue: [^self].
    "base cliente : pas de point de reprise (le coordinateur les écrit), seulement l'oubli"
    stone isNil ifFalse: [^self pruneRemote].
    (log lastCommit - lastCheckpoint >= CheckpointEvery or: [unfolded size >= FoldLimit]) ifTrue: [self writeCheckpoint]
  ]
  "base cliente : tous les CheckpointEvery commits, oubli de ce qu'aucune session ne lit plus ; tout
   ce que la base connaît est validé chez le coordinateur, qui le redonne (DbStonePages) : les
   oids jusqu'au prochain sont désormais lus de lui"
  pruneRemote [
    (CheckpointEvery isNil or: [log lastCommit - lastCheckpoint < CheckpointEvery]) ifTrue: [^self].
    unfolded := DbOidTable new.
    pagesNextOid := nextOid.
    lastCheckpoint := log lastCommit.
    self prune
  ]
  "--- avis de commit (dans ce processus Unix) : aBlock value: n° du commit value: session qui l'a
   fait, après chaque commit, dans le processus qui a validé, hors des verrous de la base ; une
   erreur d'un écouteur est ignorée ; rend aBlock (pour removeCommitListener:)"
  onCommit: aBlock [ listeners isNil ifTrue: [listeners := OrderedCollection new]. listeners add: aBlock. ^aBlock ]
  removeCommitListener: aBlock [ listeners isNil ifFalse: [listeners remove: aBlock ifAbsent: [nil]] ]
  noteCommitted: n by: aSession [
    listeners isNil ifTrue: [^self].
    listeners copy do: [:b | [b value: n value: aSession] on: Error do: [:e | nil]]
  ]
  "exclusion des commits (et de l'attribution des oids)"
  critical: aBlock [ ^lock critical: aBlock ]
  "(pas de taille d'avance : le nombre d'oids vient du point de reprise, non vérifié)"
  allOids [ | r | r := OrderedCollection new. self latestRecordsDo: [:oid :x | r add: oid]. ^r ]
  "n° de forme d'une version (lu au début de ses octets)"
  classIdOf: aRecord [
    stone isNil ifFalse: [^(DbReader on: (self bytesOf: aRecord)) varint].
    ^(DbReader on: (Fs read: (log pathOf: aRecord segment) at: aRecord offset size: (10 min: aRecord size))) varint
  ]
  "réécrit dans la forme actuelle les objets enregistrés sous une forme dépassée : {réécrits. laissés (classe disparue)}"
  upgrade [ ^self session upgrade: 200 ]
  "commits des autres processus st lus (sans verrou de fichier) ; rend leur nombre"
  catchUp [ ^readOnly ifTrue: [0] ifFalse: [self critical: [| n | n := log catchUp. stone isNil ifFalse: [self pruneRemote]. n]] ]

  "--- journal et versions"
  noteFrame: aFrame [ ^self noteFrame: aFrame by: nil ]
  "aSession : celle qui a fait le commit (pas de notification pour elle), nil pour un autre client"
  noteFrame: aFrame by: aSession [
    aFrame infos do: [:i | schema merge: i].
    "GC de la base (89-dbgc.st) : objets rendus, versions relogées, écrits pendant un marquage"
    aFrame meta = 'gc-move' ifTrue: [aFrame records do: [:r | r beMoved]].
    aFrame records do: [:r |
      r isFreed
        ifTrue: [(freed ifNil: [freed := Set new]) add: r oid]
        ifFalse: [freed isNil ifFalse: [freed remove: r oid ifAbsent: [nil]]].
      gcWritten isNil ifFalse: [gcWritten add: r oid]].
    aFrame records do: [:r | | list |
      r forgetBytes.
      list := delta at: r oid ifAbsent: [nil].
      list isNil ifTrue: [| base |
        list := delta at: r oid put: OrderedCollection new.
        "la version du point de reprise d'abord (une session d'avant ce commit la lit encore)"
        base := r oid < pagesNextOid ifTrue: [pages recordAt: r oid] ifFalse: [nil].
        base isNil ifTrue: [newOids := newOids + 1] ifFalse: [list add: base]].
      list add: r.
      unfolded at: r oid put: true.
      nextOid := nextOid max: r oid + 1].
    commitOids at: aFrame commit put: (aFrame records collect: [:r | r oid]) asArray.
    frameHook isNil ifFalse: [frameHook value: aFrame].
    notifying == true ifTrue: [self notifySessions: aFrame by: aSession]
  ]
  "dernière version de l'oid (nil s'il n'existe pas)"
  latestRecord: oid [
    | v |
    v := delta at: oid ifAbsent: [nil].
    v isNil ifFalse: [^v last].
    ^(oid isInteger and: [oid < pagesNextOid]) ifTrue: [pages recordAt: oid] ifFalse: [nil]
  ]
  "version visible à l'instantané s (la plus récente de commit ≤ s), ou nil"
  recordFor: oid at: s [
    | v |
    v := delta at: oid ifAbsent: [nil].
    v isNil ifTrue: [
      v := (oid isInteger and: [oid < pagesNextOid]) ifTrue: [pages recordAt: oid] ifFalse: [nil].
      ^(v notNil and: [v commit <= s]) ifTrue: [v] ifFalse: [nil]].
    "(l'élagage d'un commit d'un autre processus raccourcit la liste : parcours d'un seul tenant)"
    ^Smalltalk withoutInterrupts: [| r |
      r := nil.
      v size to: 1 by: -1 do: [:i | (r isNil and: [(v at: i) commit <= s]) ifTrue: [r := v at: i]].
      r]
  ]
  includesOid: oid [ | r | r := self latestRecord: oid. ^r notNil and: [r isFreed not] ]
  bytesOf: aRecord [
    aRecord isFreed ifTrue: [^DbError signal: 'db: object collected (oid ' , aRecord oid printString , ')'].
    ^log bytesOf: aRecord
  ]
  "oid rendu par le GC de la base (vu par cette instance)"
  isFreed: oid [ ^freed notNil and: [freed includes: oid] ]
  "oids écrits par les commits de a à b"
  oidsChangedFrom: a to: b [
    | r |
    r := Set new.
    a to: b do: [:c | (commitOids at: c ifAbsent: [#()]) do: [:o | r add: o]].
    ^r
  ]
  allocateOid [ nextOid := nextOid + 1. ^nextOid - 1 ]
  nextOid [ ^nextOid ]
  nextOid: n [ nextOid := n ]

  "--- sessions"
  "session du processus actif (créée au premier usage)"
  session [ ^self sessionFor: Processor activeProcess ]
  sessionFor: aProcess [
    | s |
    s := sessions at: aProcess ifAbsent: [nil].
    s isNil ifFalse: [^s].
    self checkOpen.
    "les sessions des processus terminés sont oubliées"
    (sessions keys select: [:p | p isTerminated]) do: [:p | sessions removeKey: p].
    s := DbSession on: self process: aProcess.
    s key: (sessionKeys := (sessionKeys ifNil: [0]) + 1).
    sessions at: aProcess put: s.
    s loadRoot.
    ^s
  ]
  sessions [ ^sessions values ]
  "oublie la session du processus actif (une nouvelle sera créée au prochain usage)"
  closeSession [ sessions removeKey: Processor activeProcess ifAbsent: [nil] ]
  noteWrite: anObject by: aProcess [
    | s |
    s := self sessionOwning: anObject.
    ^s isNil ifTrue: [nil] ifFalse: [s noteWrite: anObject by: aProcess]
  ]
  noteOverflow [ sessions do: [:s | s noteOverflow] ]
  "la session (de cette base) qui possède l'objet, ou nil"
  sessionOwning: anObject [ ^sessions detect: [:s | s owns: anObject] ifNone: [nil] ]

  "--- raccourcis vers la session du processus actif"
  begin [ ^self session begin ]
  commit [ ^self session commit ]
  "types aux frontières (épique #214, étape 6) : les objets écrits par un commit sont comparés aux
   types déclarés de leurs variables d'instance ; un objet mal typé fait échouer le commit
   (BoundaryTypeError, rien n'est écrit)"
  checkTypes: aBoolean [ typed := aBoolean ifTrue: [TypedBoundary named: 'base objet'] ifFalse: [nil] ]
  typedBoundary [ ^typed ]
  abort [ ^self session abort ]
  refresh [ ^self session refresh ]
  touch: anObject [ ^self session touch: anObject ]
  inTransaction [ ^self session inTransaction ]
  snapshot [ ^self session snapshot ]
  "begin, aBlock, commit ; abort si aBlock ou le commit échoue (CommitConflict compris)"
  transaction: aBlock [
    | r |
    self begin.
    [r := aBlock value. self commit] ifCurtailed: [self session inTransaction ifTrue: [self abort]].
    ^r
  ]
  "isolation sérialisable pour les transactions suivantes de la session du processus"
  serializable: aBoolean [ ^self session serializable: aBoolean ]
  "une transaction sérialisable (la session retrouve ensuite son réglage)"
  serializableTransaction: aBlock [
    | s old |
    s := self session.
    old := s serializable.
    s serializable: true.
    ^[self transaction: aBlock] ensure: [s serializable: old]
  ]
  "comme transaction:, recommencée (au plus retries fois) tant qu'il y a conflit"
  transactionRetrying: aBlock [
    | n |
    n := 0.
    ^[self transaction: aBlock] on: CommitConflict do: [:e |
      n := n + 1.
      n >= Retries ifTrue: [e pass] ifFalse: [e retry]]
  ]
  root [ ^self session root ]
  root: anObject [ ^self session root: anObject ]
  at: key [ ^self session at: key ]
  at: key ifAbsent: aBlock [ ^self session at: key ifAbsent: aBlock ]
  at: key put: value [ ^self session at: key put: value ]
  includesKey: key [ ^self session includesKey: key ]
  removeKey: key [ ^self session removeKey: key ]
  keys [ ^self session keys ]
  isPersistent: anObject [ ^self session isPersistent: anObject ]
  oidOf: anObject [ ^self session oidOf: anObject ]
  objectAt: oid [ ^self session objectAt: oid ]
  changedObjects [ ^self session changedObjects ]
  encodedCount [ ^self session encodedCount ]
  loadedCount [ ^self session loadedCount ]
  evict [ ^self session evict ]
  evictKeeping: n [ ^self session evictKeeping: n except: #() ]
  maxLoaded: n [ ^self session maxLoaded: n ]
  size [ ^self session size ]
  printOn: aStream [ aStream nextPutAll: 'ObjectDB('; nextPutAll: dir; nextPutAll: ', commit '; print: self lastCommit; nextPut: $) ]
]

"vue d'un processus sur une base : ses copies des objets, son instantané, sa transaction"
Object subclass: DbSession [
  | db process codec shells objects oids saved versionOf snapshot inTx dirty touched fullScan
    encodedCount loading loadTouched hooked loadSeq tick loadedN maxLoaded serializable
    key locks lockTimeout merged notes signals notifyOids indexed initRequirement |
  "facette (plan des applications en vats légers, étape 4) : le chargement et l'éviction remplacent
   des stubs par become (primitives du tas, refusées dans un vat) ; une capacité à la session, servie
   seulement pour ses propres remplacements : la base marche dans une application placée dans un vat"
  Granted := nil.
  DbSession class >> initCapability [
    (Granted isNil and: [Capability system notNil]) ifTrue: [Granted := Capability system attenuateTo: #heap]
  ]
  DbSession class >> granted: aBlock [ ^Granted isNil ifTrue: [aBlock value] ifFalse: [Granted grant: aBlock] ]
  DbSession class >> on: aDb process: aProcess [ ^self new setDb: aDb process: aProcess ]
  setDb: aDb process: aProcess [
    db := aDb.
    process := aProcess.
    codec := DbCodec on: db schema.
    "second codec : crée les objets vides pendant qu'un remplissage est en cours"
    shells := DbCodec on: db schema.
    objects := DbOidTable new.
    oids := IdentityDictionary new.
    saved := DbOidTable new.
    versionOf := DbOidTable new.
    snapshot := db lastCommit.
    inTx := false.
    dirty := IdentitySet new.
    touched := Set new.
    fullScan := false.
    encodedCount := 0.
    loading := false.
    hooked := IdentitySet new.
    loadSeq := DbOidTable new.
    tick := 0.
    loadedN := 0.
    maxLoaded := nil
  ]
  db [ ^db ]
  process [ ^process ]
  snapshot [ ^snapshot ]
  inTransaction [ ^inTx ]
  encodedCount [ ^encodedCount ]
  size [ ^objects size ]
  "nombre d'objets chargés (sans les stubs)"
  loadedCount [ | n | n := 0. objects do: [:o | o dbIsStub ifFalse: [n := n + 1]]. ^n ]
  owns: anObject [ ^oids includesKey: anObject ]
  watch: anObject [ anObject primDbWatch: true ]

  "--- écritures notées (ObjectDB distributeDirty) : nil, ou le message du refus"
  noteWrite: anObject by: aProcess [
    aProcess == process ifFalse: [self restore: anObject. ^'db: object of another session'].
    loading ifTrue: [loadTouched add: anObject. ^nil].
    inTx ifFalse: [self restore: anObject. ^'db: write outside a transaction'].
    dirty add: anObject.
    ^nil
  ]
  noteOverflow [ fullScan := true ]
  "écriture refusée : l'objet reprend son état enregistré"
  restore: anObject [
    | oid b fresh c |
    oid := oids at: anObject.
    b := saved at: oid ifAbsent: [nil].
    c := DbCodec on: db schema.
    b isNil
      ifTrue: [oid = 1 ifTrue: [anObject value: nil]]
      ifFalse: [
        (c refresh: anObject from: b resolve: [:r | self resolve: r]) ifFalse: [
          fresh := c decode: b resolve: [:r | self resolve: r].
          DbSession granted: [anObject becomeForward: fresh]]].
    "les écritures de la reprise elle-même (objet non surveillé) ne sont pas notées"
    self watch: (objects at: oid)
  ]
  resolve: oid [ ^objects at: oid ifAbsent: [self stubFor: oid] ]

  "--- chargement"
  "racine : la tenue (oid 1) est chargée tout de suite"
  loadRoot [
    | holder |
    (db includesOid: 1) ifFalse: [
      holder := DbRoot new.
      objects at: 1 put: holder.
      oids at: holder put: 1.
      self noteLoaded: 1.
      ^self watch: holder].
    self fault: (self stubFor: 1)
  ]
  stubFor: oid [
    | st |
    st := DbStub db: self oid: oid.
    objects at: oid put: st.
    oids at: st put: oid.
    ^st
  ]
  "version de l'oid pour cette session : celle de l'instantané, ou la sienne si plus récente"
  recordOf: oid [
    | r |
    r := db recordFor: oid at: snapshot.
    (r isNil or: [(versionOf at: oid ifAbsent: [0]) > r commit]) ifTrue: [r := db latestRecord: oid].
    r isNil ifTrue: [^DbError signal: 'db: dangling reference to oid ' , oid printString].
    ^r
  ]
  "aBlock en phase de chargement : les écritures de cette session par son processus n'y sont pas
   des modifications ; l'état de référence de ce qu'elle a écrit est repris ensuite"
  loading: aBlock [
    | r |
    ObjectDB distributeDirty.
    loading ifTrue: [^aBlock value].
    loading := true.
    loadTouched := IdentitySet new.
    [r := aBlock value. ObjectDB distributeDirty] ensure: [loading := false].
    loadTouched do: [:o | | oid |
      oid := oids at: o.
      saved at: oid put: (codec encode: o refs: [:y | oids at: y]).
      self watch: o].
    ^r
  ]
  "charge l'objet du stub et un lot de ceux qu'il atteint ; rend l'objet (le stub est remplacé)"
  fault: aStub [
    | oid |
    oid := aStub dbStubOid.
    (objects at: oid ifAbsent: [nil]) == aStub ifFalse: [^DbError signal: 'db: stale stub'].
    self loading: [self loadBatchFrom: oid].
    "au-delà de maxLoaded : les plus anciens chargés redeviennent des stubs (pas l'objet demandé)"
    (maxLoaded notNil and: [loadedN > maxLoaded]) ifTrue: [
      self evictKeeping: maxLoaded * 3 // 4 except: {objects at: oid}].
    ^objects at: oid
  ]
  noteLoaded: oid [ tick := tick + 1. loadSeq at: oid put: tick. loadedN := loadedN + 1 ]
  loadBatchFrom: oid [
    | batch bytes recs queue must stubs reals fill migrations migrators |
    batch := OrderedCollection new: ObjectDB faultBatch.
    "tables du lot à sa taille (petites : un Dictionary, plus rapide à créer qu'une page)"
    bytes := Dictionary new: ObjectDB faultBatch.
    recs := Dictionary new: ObjectDB faultBatch.
    queue := OrderedCollection with: oid.
    "must : références d'un objet qui doivent venir avec lui (dbLoadsReferences), hors limite"
    must := OrderedCollection new.
    [must notEmpty or: [queue notEmpty and: [batch size < ObjectDB faultBatch]]] whileTrue: [| o |
      o := must notEmpty ifTrue: [must removeFirst] ifFalse: [queue removeFirst].
      ((bytes includesKey: o) not and: [(objects at: o ifAbsent: [nil]) == nil or: [(objects at: o) dbIsStub]]) ifTrue: [| r b refs |
        "un voisin illisible (droits du coordinateur, 89-dbstonesec.st) reste un stub : refusé
         seulement quand on l'atteint"
        o = oid
          ifTrue: [r := self recordOf: o. b := db bytesOf: r]
          ifFalse: [[r := self recordOf: o. b := db bytesOf: r] on: DbError do: [:e | r := nil]].
        r isNil ifFalse: [
          bytes at: o put: b.
          recs at: o put: r.
          batch add: o.
          refs := (shells refsIn: b) reject: [:x | bytes includesKey: x].
          ((db schema infoAt: (shells classIdOf: b)) liveClassOrNil ifNil: [false] ifNotNil: [:c | c dbLoadsReferences])
            ifTrue: [must addAll: refs]
            ifFalse: [queue addAll: refs]]]].
    "objets vides, remplis : leurs références vers des objets non chargés sont des stubs"
    reals := batch collect: [:o | shells instantiate: (bytes at: o)].
    fill := DbCodec on: db schema.
    migrations := Dictionary new.
    batch doWithIndex: [:o :k |
      fill fill: (reals at: k) from: (bytes at: o) resolve: [:r | self resolve: r].
      fill migrationData isNil ifFalse: [migrations at: o put: fill migrationData]].
    "le nil (#500) : un objet d'une classe <initStrict> dont une variable déclarée sans nil l'est
     (aucun constructeur ne l'a faite) est refusé s'il est celui demandé ; un voisin du lot reste un
     stub (refusé quand on l'atteint) ; un objet à migrer est vérifié après sa migration"
    batch size > 0 ifTrue: [| keep |
      keep := (1 to: batch size) select: [:k | | o |
        o := batch at: k.
        (migrations includesKey: o) or: [(self initMissingIn: (reals at: k)) isNil or: [
          o = oid ifTrue: [self checkInitOf: (reals at: k)].
          false]]].
      keep size < batch size ifTrue: [
        batch := keep collect: [:k | batch at: k].
        reals := keep collect: [:k | reals at: k]]].
    stubs := batch collect: [:o | objects at: o ifAbsent: [self stubFor: o]].
    DbSession granted: [stubs asArray primBecomeForward: reals asArray].
    "désormais objects, oids et toutes les références désignent les objets chargés ; formes
     dépassées migrées (avant les rehachages : une migration peut changer un hachage)"
    migrators := IdentityDictionary new.
    migrations keysAndValuesDo: [:o :d | (objects at: o) dbMigrateLoaded: d migrators: migrators].
    reals do: [:o | o class dbLoadsReferences ifTrue: [hooked add: o]. o dbAfterLoad].
    migrations keysDo: [:o | self checkInitOf: (objects at: o)].
    batch do: [:o | | x |
      x := objects at: o.
      versionOf at: o put: (recs at: o) commit.
      saved at: o put: ((x class dbStorable) ifTrue: [fill encode: x refs: [:y | oids at: y]] ifFalse: [bytes at: o]).
      self noteLoaded: o.
      self watch: x]
  ]

  "--- éviction (étape 9) : des objets chargés redeviennent des stubs (un seul becomeForward: dans
   l'autre sens ; le stub reprend le hachage d'identité de l'objet, puis le rendra à l'objet
   rechargé). Jamais évincés : objets écrits ou touchés dans la transaction, tenue de la racine,
   tableaux d'un dictionnaire chargé (sinon il faudrait le rehacher), receveurs d'une méthode en
   cours dans un processus (leurs variables d'instance seraient lues dans le stub)."
  "nombre d'objets chargés au plus (nil = pas de limite) : au-delà, éviction des plus anciens"
  maxLoaded [ ^maxLoaded ]
  maxLoaded: n [ maxLoaded := n ]
  pinned [
    | r |
    ObjectDB distributeDirty.
    r := IdentitySet new.
    dirty do: [:o | r add: o].
    touched do: [:oid | r add: (objects at: oid)].
    r add: self holder.
    hooked do: [:h | 1 to: h instSize do: [:i | r add: (h instVarAt: i)]].
    self activeReceiversInto: r.
    ^r
  ]
  activeReceiversInto: aSet [
    | visit |
    visit := [:start | | c |
      c := start.
      [c notNil] whileTrue: [aSet add: c receiver. c := c sender]].
    visit value: self primContext.
    Process allProcesses do: [:p | p == Processor activeProcess ifFalse: [visit value: p frameContext]]
  ]
  "tous les objets évinçables ; rend leur nombre"
  evict [ ^self evictKeeping: 0 except: #() ]
  "garde au plus n objets chargés (les plus récemment chargés), sans toucher à others"
  evictKeeping: n except: others [
    | pins cands k chosen |
    pins := self pinned.
    others do: [:o | pins add: o].
    cands := OrderedCollection new.
    objects keysAndValuesDo: [:oid :o | (o dbIsStub not and: [(pins includes: o) not]) ifTrue: [cands add: oid]].
    k := (self loadedCount - n) min: cands size.
    k <= 0 ifTrue: [^0].
    chosen := cands asArray sort: [:a :b | (loadSeq at: a ifAbsent: [0]) <= (loadSeq at: b ifAbsent: [0])]; yourself.
    ^self evictOids: (chosen copyFrom: 1 to: k)
  ]
  evictOids: anArray [
    | reals stubs |
    reals := anArray collect: [:oid | objects at: oid].
    stubs := anArray collect: [:oid | DbStub db: self oid: oid].
    reals do: [:o | o primDbWatch: false. (hooked includes: o) ifTrue: [hooked remove: o]].
    anArray do: [:oid | saved removeKey: oid ifAbsent: [nil]. loadSeq removeKey: oid ifAbsent: [nil]].
    "objects, oids et toutes les références désignent désormais les stubs"
    DbSession granted: [reals primBecomeForward: stubs].
    loadedN := loadedN - anArray size.
    ^anArray size
  ]

  "--- racine"
  "tenue de la racine (oid 1) : un DbRoot, sinon la base est abîmée (forme forgée : DbUnknown)"
  holder [
    | h |
    h := objects at: 1.
    h dbIsStub ifTrue: [h := self fault: h].
    h class == DbRoot ifFalse: [^DbError signal: 'db: bad root holder'].
    ^h
  ]
  root [ ^self holder value ]
  root: anObject [ self holder value: anObject. ^anObject ]
  rootDictionary [
    | r |
    r := self root.
    r == nil ifTrue: [^self root: Dictionary new].
    (r isKindOf: Dictionary) ifFalse: [^DbError signal: 'db: root is not a Dictionary'].
    ^r
  ]
  at: key [ ^self rootDictionary at: key ]
  at: key ifAbsent: aBlock [ ^self rootDictionary at: key ifAbsent: aBlock ]
  at: key put: value [ ^self rootDictionary at: key put: value ]
  includesKey: key [ ^self rootDictionary includesKey: key ]
  removeKey: key [ ^self rootDictionary removeKey: key ]
  keys [ ^self rootDictionary keys reject: [:k | DbSession isHiddenKey: k] ]

  "--- identité"
  isPersistent: anObject [ ^oids includesKey: anObject ]
  oidOf: anObject [ ^oids at: anObject ifAbsent: [nil] ]
  "objet de l'oid (un stub s'il n'est pas encore chargé), nil si l'oid n'a jamais été enregistré"
  objectAt: oid [ ^objects at: oid ifAbsent: [(db includesOid: oid) ifTrue: [self stubFor: oid] ifFalse: [nil]] ]

  "--- transactions"
  "oids à examiner : écrits dans la transaction (tous les objets chargés si la liste a débordé), triés"
  candidates [
    | r |
    ObjectDB distributeDirty.
    r := Set new.
    fullScan
      ifTrue: [objects keysAndValuesDo: [:oid :o | o dbIsStub ifFalse: [r add: oid]]]
      ifFalse: [dirty do: [:o | r add: (oids at: o)]].
    r addAll: touched.
    ^r asArray sort: [:a :b | a <= b]; yourself
  ]
  clearCandidates [ dirty := IdentitySet new. touched := Set new. fullScan := false ]
  "objets dont l'encodage diffère du dernier état enregistré (sans les nouveaux)"
  changedObjects [
    | r |
    r := OrderedCollection new.
    self candidates do: [:oid | | o |
      o := objects at: oid.
      (o class dbStorable and: [(codec encode: o refs: [:x | oids at: x ifAbsent: [0]]) = (saved at: oid ifAbsent: [nil])])
        ifFalse: [r add: o]].
    ^r
  ]
  begin [
    db checkOpen.
    db isReadOnly ifTrue: [^DbError signal: 'db: read-only view'].
    inTx ifTrue: [^DbError signal: 'db: transaction already open'].
    self refresh.
    inTx := true.
    self clearCandidates
  ]
  "instantané avancé au dernier commit : les objets chargés modifiés depuis sont relus sur place"
  refresh [
    | last changed refreshed |
    inTx ifTrue: [^DbError signal: 'db: refresh inside a transaction'].
    db catchUp.
    last := db lastCommit.
    last = snapshot ifTrue: [^self].
    changed := db oidsChangedFrom: snapshot + 1 to: last.
    refreshed := IdentitySet new.
    self loading: [
      changed do: [:oid | | o r |
        o := objects at: oid ifAbsent: [nil].
        (o == nil or: [o dbIsStub]) ifFalse: [
          r := db recordFor: oid at: last.
          r commit = (versionOf at: oid ifAbsent: [0]) ifFalse: [
            "rendu par le GC (gardé tel quel : réécrit s'il est rangé de nouveau) ou seulement
             relogé (même contenu) : pas relu"
            (r isFreed or: [db movedSince: (versionOf at: oid ifAbsent: [0]) record: r])
              ifTrue: [versionOf at: oid put: r commit]
              ifFalse: [refreshed add: (self reload: oid from: r)]]]].
      "dictionnaires dont l'objet ou les tableaux ont été relus : rangés selon les hachages de cette session"
      hooked do: [:h |
        ((refreshed includes: h) or: [(1 to: h instSize) anySatisfy: [:i | refreshed includes: (h instVarAt: i)]])
          ifTrue: [h dbAfterLoad]]].
    snapshot := last.
    refreshed do: [:o | | oid |
      oid := oids at: o.
      saved at: oid put: (o class dbStorable
        ifTrue: [codec encode: o refs: [:y | oids at: y]]
        ifFalse: [db bytesOf: (db recordFor: oid at: last)]).
      self watch: o]
  ]
  "le nil (épique #280, #500) : un objet chargé (puis migré) d'une classe <initStrict> a ses variables
   déclarées sans nil non nil, hors champs transitoires (dbTransientFieldNames) ; sinon DbError"
  checkInitOf: anObject [
    | n |
    n := self initMissingIn: anObject.
    n isNil ifFalse: [^DbError signal: 'db: field ' , n , ' of ' , anObject class name , ' is nil']
  ]
  initMissingIn: anObject [
    (anObject isNil or: [anObject dbIsStub]) ifTrue: [^nil].
    anObject class == MembraneRef ifTrue: [^nil].
    initRequirement isNil ifTrue: [initRequirement := InitRequirement new].
    "classe qui ne demande rien : sans rien allouer"
    (initRequirement requiredOf: anObject class) isEmpty ifTrue: [^nil].
    ^initRequirement missingIn: anObject except: (anObject class dbTransientFieldNames collect: [:x | x asString])
  ]
  "objet de l'oid relu depuis la version r (sur place, ou remplacé si sa taille a changé)"
  reload: oid from: r [
    | o b c fresh |
    o := objects at: oid.
    b := db bytesOf: r.
    c := DbCodec on: db schema.
    o primDbWatch: false.
    (c refresh: o from: b resolve: [:x | self resolve: x]) ifFalse: [
      fresh := c decode: b resolve: [:x | self resolve: x].
      DbSession granted: [o becomeForward: fresh]].
    c migrationData isNil ifFalse: [(objects at: oid) dbMigrateLoaded: c migrationData migrators: nil].
    self checkInitOf: (objects at: oid).
    versionOf at: oid put: r commit.
    ^objects at: oid
  ]
  "--- évolution du schéma (étape 12) : les objets enregistrés sous une forme dépassée sont
   réécrits dans la forme actuelle (par lots de batch objets, une transaction chacun) ; les objets
   dont la classe a disparu sont laissés. Rend {réécrits. laissés}"
  upgrade: batch [
    | outdated missing done |
    inTx ifTrue: [^DbError signal: 'db: upgrade inside a transaction'].
    db catchUp.
    outdated := OrderedCollection new.
    missing := 0.
    (db allOids asArray sort: [:a :b | a <= b]; yourself) do: [:oid | | info |
      info := db schema infoAt: (db classIdOf: (db latestRecord: oid)).
      info isMissing
        ifTrue: [missing := missing + 1]
        ifFalse: [info isOutdated ifTrue: [outdated add: oid]]].
    done := 0.
    [done < outdated size] whileTrue: [| part |
      part := outdated copyFrom: done + 1 to: (done + batch min: outdated size).
      db transaction: [
        part do: [:oid | | o |
          o := self objectAt: oid.
          o dbIsStub ifTrue: [o := self fault: o].
          self touch: o]].
      done := done + part size].
    "index des collections indexées reconstruits (les clés viennent de méthodes qui ont pu changer)"
    self indexRegistry isEmpty ifFalse: [db transaction: [self indexRegistry do: [:c | c rebuildIndexes]]].
    ^{outdated size. missing}
  ]
  "--- isolation sérialisable (étape 15, optionnelle) : la base ne voit pas les lectures, mais tout
   objet lu est chargé ; au commit, un objet chargé (pas un stub) modifié par un commit d'un autre
   depuis l'instantané est un conflit. Validation optimiste de l'ensemble des lectures, prudente
   (des conflits de trop : un objet chargé mais pas lu dans la transaction compte aussi), mais
   sérialisable ; une insertion dans une collection lue la modifie (pas de fantôme)."
  serializable [ ^serializable == true ]
  serializable: aBoolean [ serializable := aBoolean ]
  readConflicts [
    | changed |
    changed := db oidsChangedFrom: snapshot + 1 to: db lastCommit.
    ^(changed select: [:oid | | o r |
      o := objects at: oid ifAbsent: [nil].
      r := db latestRecord: oid.
      (o == nil or: [o dbIsStub]) not and: [r notNil and: [r commit ~= (versionOf at: oid ifAbsent: [0])]]]) asArray
  ]
  "l'objet compte comme écrit par la transaction (conflit si un autre commit l'a modifié)"
  touch: anObject [
    inTx ifFalse: [^DbError signal: 'db: no transaction'].
    (oids includesKey: anObject) ifFalse: [^DbError signal: 'db: not a persistent object'].
    touched add: (oids at: anObject).
    ^anObject
  ]
  commit [
    | n |
    db checkOpen.
    inTx ifFalse: [^DbError signal: 'db: no transaction'].
    ObjectDB distributeDirty.
    "verrou de la session Smalltalk, puis du fichier (autres processus st) : journal rattrapé"
    n := db critical: [db log writeLocked: [self commitLocked]].
    "verrous d'objets rendus à la fin de la transaction (89-dbconcur.st)"
    self releaseLocks.
    "avis de commit : après les verrous (un écouteur peut relire la base)"
    n isNil ifFalse: [db noteCommitted: n by: self].
    ^n
  ]
  commitLocked [
    | work assigned frame encoded i first before conflicts encodedAt |
    work := OrderedCollection new addAll: self candidates; yourself.
    assigned := OrderedCollection new.
    first := db nextOid.
    encoded := OrderedCollection new.
    before := db lastCommit.
    [
    "collections indexées (89-dbquery.st) : index tenus à jour avant le contrôle des conflits (les
     nœuds qu'ils touchent en sont)"
    self maintainIndexes: work assigned: assigned.
    conflicts := work select: [:oid | | r | r := db latestRecord: oid. r notNil and: [r commit > snapshot and: [r commit ~= (versionOf at: oid ifAbsent: [0]) and: [(db movedSince: (versionOf at: oid ifAbsent: [0]) record: r) not]]]].
    "sérialisable : aussi les objets chargés (ils contiennent les objets lus) modifiés depuis l'instantané"
    serializable == true ifTrue: [conflicts := (Set new addAll: conflicts; addAll: self readConflicts; yourself) asOrderedCollection].
    "objets à conflits réduits : relus à la dernière version, leurs opérations rejouées (89-dbconcur.st)"
    conflicts isEmpty ifFalse: [conflicts := self merge: conflicts].
    "objets verrouillés par une autre session de ce processus st (les autres clients : le coordinateur)"
    conflicts := conflicts , (self lockedByOthersIn: work).
    conflicts isEmpty ifFalse: [
      ^(CommitConflict new oids: conflicts asArray) signal: 'db: commit conflict on ' , conflicts size printString , ' object(s)'].
     i := 1.
     encodedAt := Dictionary new.
     "(une passe est recommencée quand des collections indexées nouvelles sont inscrites dans la
      racine, qui a peut-être déjà été encodée : 89-dbquery.st)"
     [[i <= work size] whileTrue: [| oid o b k |
        oid := work at: i.
        o := oid < first ifTrue: [objects at: oid] ifFalse: [assigned at: oid - first + 1].
        db typedBoundary isNil ifFalse: [db typedBoundary checkObject: o].
        b := codec encode: o refs: [:y | self oidForCommit: y assigned: assigned work: work].
        "une racine vide jamais enregistrée n'est pas une modification"
        ((b = (saved at: oid ifAbsent: [nil]) and: [(touched includes: oid) not])
           or: [oid = 1 and: [o value == nil and: [(saved includesKey: 1) not]]])
          ifFalse: [
            k := encodedAt at: oid ifAbsent: [nil].
            k isNil
              ifTrue: [encoded add: {oid. b}. encodedAt at: oid put: encoded size]
              ifFalse: [encoded at: k put: {oid. b}]].
        i := i + 1].
      (self registerIndexedIn: work assigned: assigned)
        ifTrue: [i := 1. encoded := OrderedCollection new. encodedAt := Dictionary new. true]
        ifFalse: [false]] whileTrue.
     encoded isEmpty ifFalse: [
       frame := DbFrame new.
       frame infos: db schema pending.
       encoded do: [:e | | v |
         v := db latestRecord: (e at: 1).
         frame addOid: (e at: 1) prev: (v isNil ifTrue: [0] ifFalse: [v commit]) bytes: (e at: 2)].
       db log appendLocked: frame]]
      ifCurtailed: [
        assigned do: [:x | oids removeKey: x].
        db nextOid: first.
        self unmerge].
    merged := nil.
    encodedCount := work size.
    assigned doWithIndex: [:x :k | objects at: first + k - 1 put: x. self noteLoaded: first + k - 1].
    work do: [:oid | | o |
      o := objects at: oid.
      "opérations notées des objets à conflits réduits : oubliées (sans écriture notée)"
      (o dbIsStub not and: [o class dbMergeable]) ifTrue: [o primDbWatch: false. o dbRcClear].
      self watch: o].
    inTx := false.
    self clearCandidates.
    encoded isEmpty ifTrue: [^nil].
    frame records do: [:r |
      saved at: r oid put: r bytes.
      versionOf at: r oid put: frame commit].
    db noteFrame: frame by: self.
    db schema clearPending.
    db afterCommit.
    "rien n'a été validé par d'autres entre l'instantané et ce commit : l'instantané avance"
    before = snapshot ifTrue: [snapshot := frame commit].
    ^frame commit
  ]
  "oid d'un objet référencé pendant le commit (nouvel objet : oid attribué, à encoder aussi)"
  oidForCommit: y assigned: assigned work: work [
    | x |
    x := y.
    x dbIsStub ifTrue: [
      x dbStubDb == self ifFalse: [
        x dbStubDb db == db ifTrue: [^DbError signal: 'db: object of another session'].
        "stub d'une autre base : son objet, copié ici comme objet nouveau"
        x := x dbStubDb fault: x]].
    (oids includesKey: x) ifTrue: [| o |
      o := oids at: x.
      "objet rendu par le GC de la base, encore tenu ici : réécrit (89-dbgc.st)"
      (db isFreed: o) ifTrue: [self resurrect: x oid: o work: work].
      ^o].
    "le mandataire d'un bord (89-vatmembrane.st) ne s'écrit pas : l'écrire emporterait son objet
     entier ; on ne lui envoie que dbIsStub (qu'il traite lui-même) et class (après : un stub
     se chargerait)"
    x class == MembraneRef ifTrue: [^DbError signal: 'db: a membrane reference is not stored'].
    (db sessionOwning: x) isNil ifFalse: [^DbError signal: 'db: object of another session'].
    assigned add: x.
    oids at: x put: db allocateOid.
    work add: (oids at: x).
    "collection indexée nouvelle (89-dbquery.st) : remplie et inscrite ici"
    x class dbIndexed ifTrue: [self indexNew: x assigned: assigned work: work].
    ^oids at: x
  ]
  abort [
    | cands |
    db checkOpen.
    cands := self candidates.
    encodedCount := cands size.
    cands do: [:oid | | o b |
      o := objects at: oid.
      b := saved at: oid ifAbsent: [nil].
      "un DbUnknown (classe disparue) ne s'encode pas : il reprend ses octets"
      (o class dbStorable and: [(codec encode: o refs: [:x | oids at: x ifAbsent: [0]]) = b]) ifFalse: [
        "la reprise elle-même n'est pas une écriture à noter"
        o primDbWatch: false.
        self restore: o]].
    "opérations notées des objets à conflits réduits : oubliées (même quand l'objet revient à son
     état enregistré et n'est pas repris)"
    cands do: [:oid | | o |
      o := objects at: oid.
      (o dbIsStub not and: [o class dbMergeable and: [o dbPending notNil]]) ifTrue: [o primDbWatch: false. o dbRcClear. self watch: o].
      "collection indexée : ajouts et retraits en attente oubliés (89-dbquery.st)"
      (o dbIsStub not and: [o class dbIndexed]) ifTrue: [o primDbWatch: false. o dbClearPending. self watch: o]].
    indexed := nil.
    inTx := false.
    self clearCandidates.
    self releaseLocks
  ]
  printOn: aStream [
    aStream nextPutAll: 'DbSession('; print: snapshot.
    inTx ifTrue: [aStream nextPutAll: ' tx'].
    aStream nextPut: $)
  ]
]

Eval [ DbSession initCapability ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Capability Character DbClassInfo DbCodec DbError DbFrame DbLog DbLogRecord DbOidTable
  DbPageStore DbReader DbSchema DbStoneLog DbStonePages DbWriter Dictionary Error FileError Fs
  IdentityDictionary IdentitySet InitRequirement MembraneRef Object OrderedCollection Process Processor Proxy
  ProxyHandler Semaphore Set Smalltalk String TypedBoundary"
