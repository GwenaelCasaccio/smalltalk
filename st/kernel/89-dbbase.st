"Base objet (en Smalltalk), sur le journal (DbLog) et le codec : étapes 4 à 7.

 Une base = un répertoire. ObjectDB open: chemin rend la base ouverte de ce répertoire (une seule
 par session Smalltalk : tous les processus la partagent) ; ObjectDB read: chemin ouvre une vue
 privée en lecture seule (relit le journal ; tests, inspection). La base garde le journal, le
 schéma, l'index des versions (oid -> versions, par commit croissant) et les oids de chaque commit.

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

"objet pas encore chargé d'une session (sa superclasse est retirée par l'Eval qui suit)"
Object subclass: DbStub [
  | dbStubDb dbStubOid |
  DbStub class >> db: aSession oid: n [ ^self basicNew dbStubSetDb: aSession oid: n ]
  DbStub class >> dbStorable [ ^false ]
  dbStubSetDb: aSession oid: n [ dbStubDb := aSession. dbStubOid := n ]
  "la session (DbSession) du stub"
  dbStubDb [ ^dbStubDb ]
  dbStubOid [ ^dbStubOid ]
  dbIsStub [ ^true ]
  identityHash [ <primitive: 97> ]
  dbPutOn: aCodec [ aCodec putRef: self ]
  doesNotUnderstand: aMessage [
    "après fault:, self est l'objet chargé : plus de variable d'instance du stub ici"
    ^(dbStubDb fault: self) perform: aMessage selector withArguments: aMessage arguments
  ]
]
Eval [ DbStub instVarAt: 1 put: nil ]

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
  primDbWatch: aBoolean [ <primitive: 213> ^false ]
  dbIsWatched [ <primitive: 214> ^false ]
]

"conflit au commit : des objets écrits ont été modifiés par un autre commit depuis l'instantané"
DbError subclass: CommitConflict [
  | oids |
  oids [ ^oids ]
  oids: anArray [ oids := anArray ]
]

Object subclass: ObjectDB [
  | dir log schema versions commitOids nextOid lock sessions readOnly closed |
  Open := nil.
  Registry := nil.
  Capacity := 65536.
  FaultBatch := 64.
  Retries := 10.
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
  ObjectDB class >> newOn: aPath readOnly: aBoolean [
    | db |
    self prepareBarrier.
    db := self new setDir: aPath readOnly: aBoolean.
    self openDatabases add: db.
    ^db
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
  ObjectDB class >> primTakeDirty [ <primitive: 215> ^-1 ]
  ObjectDB class >> primDirtyCapacity: n [ <primitive: 216> ^0 ]
  ObjectDB class >> primDirtyCapacity [ ^self primDirtyCapacity: -1 ]
  ObjectDB class >> primDirtyRaise: aBoolean [ <primitive: 217> ^false ]
  "capacité de la liste des écritures entre deux relevés (au-delà : comparaison complète)"
  ObjectDB class >> dirtyCapacity: n [ Capacity := n. self primDirtyCapacity: n ]
  ObjectDB class >> dirtyCapacity [ ^Capacity ]
  "relève la liste de la VM, la répartit entre les sessions des bases ouvertes, puis signale les
   refus (au processus qui a écrit ; tout de suite si c'est le processus actif)"
  ObjectDB class >> distributeDirty [
    | d refusals mine |
    d := self primTakeDirty.
    d = -1 ifTrue: [^self openDatabases do: [:db | db noteOverflow]].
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

  setDir: aPath readOnly: aBoolean [
    dir := aPath.
    readOnly := aBoolean.
    log := DbLog open: dir.
    schema := DbSchema new.
    versions := Dictionary new.
    commitOids := Dictionary new.
    nextOid := 2.
    lock := Semaphore forMutualExclusion.
    sessions := IdentityDictionary new.
    closed := false.
    self readLog.
    "commits des autres processus, lus par catchUp"
    log listener: [:f | self noteFrame: f]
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
    ObjectDB openDatabases remove: self ifAbsent: [nil].
    (ObjectDB registry at: dir ifAbsent: [nil]) == self ifTrue: [ObjectDB registry removeKey: dir]
  ]
  "exclusion des commits (et de l'attribution des oids)"
  critical: aBlock [ ^lock critical: aBlock ]
  "commits des autres processus st lus (sans verrou de fichier) ; rend leur nombre"
  catchUp [ ^readOnly ifTrue: [0] ifFalse: [self critical: [log catchUp]] ]

  "--- journal et versions"
  readLog [
    log keepBytes: false.
    log framesDo: [:f | self noteFrame: f].
    log keepBytes: true.
    schema clearPending
  ]
  noteFrame: aFrame [
    aFrame infos do: [:i | schema merge: i].
    aFrame records do: [:r |
      r forgetBytes.
      (versions at: r oid ifAbsent: [versions at: r oid put: OrderedCollection new]) add: r.
      nextOid := nextOid max: r oid + 1].
    commitOids at: aFrame commit put: (aFrame records collect: [:r | r oid]) asArray
  ]
  "dernière version de l'oid (nil s'il n'existe pas)"
  latestRecord: oid [ | v | v := versions at: oid ifAbsent: [nil]. ^v isNil ifTrue: [nil] ifFalse: [v last] ]
  "version visible à l'instantané s (la plus récente de commit ≤ s), ou nil"
  recordFor: oid at: s [
    | v |
    v := versions at: oid ifAbsent: [nil].
    v isNil ifTrue: [^nil].
    v size to: 1 by: -1 do: [:i | (v at: i) commit <= s ifTrue: [^v at: i]].
    ^nil
  ]
  includesOid: oid [ ^versions includesKey: oid ]
  bytesOf: aRecord [ ^log bytesOf: aRecord ]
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
    encodedCount loading loadTouched hooked loadSeq tick loadedN maxLoaded |
  DbSession class >> on: aDb process: aProcess [ ^self new setDb: aDb process: aProcess ]
  setDb: aDb process: aProcess [
    db := aDb.
    process := aProcess.
    codec := DbCodec on: db schema.
    "second codec : crée les objets vides pendant qu'un remplissage est en cours"
    shells := DbCodec on: db schema.
    objects := Dictionary new.
    oids := IdentityDictionary new.
    saved := Dictionary new.
    versionOf := Dictionary new.
    snapshot := db lastCommit.
    inTx := false.
    dirty := IdentitySet new.
    touched := Set new.
    fullScan := false.
    encodedCount := 0.
    loading := false.
    hooked := IdentitySet new.
    loadSeq := Dictionary new.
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
          anObject becomeForward: fresh]].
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
    | batch bytes recs queue must stubs reals fill |
    batch := OrderedCollection new.
    bytes := Dictionary new.
    recs := Dictionary new.
    queue := OrderedCollection with: oid.
    "must : références d'un objet qui doivent venir avec lui (dbLoadsReferences), hors limite"
    must := OrderedCollection new.
    [must notEmpty or: [queue notEmpty and: [batch size < ObjectDB faultBatch]]] whileTrue: [| o |
      o := must notEmpty ifTrue: [must removeFirst] ifFalse: [queue removeFirst].
      ((bytes includesKey: o) not and: [(objects at: o ifAbsent: [nil]) == nil or: [(objects at: o) dbIsStub]]) ifTrue: [| r b refs |
        r := self recordOf: o.
        b := db bytesOf: r.
        bytes at: o put: b.
        recs at: o put: r.
        batch add: o.
        refs := (shells refsIn: b) reject: [:x | bytes includesKey: x].
        (db schema infoAt: (shells classIdOf: b)) liveClass dbLoadsReferences
          ifTrue: [must addAll: refs]
          ifFalse: [queue addAll: refs]]].
    "objets vides, remplis : leurs références vers des objets non chargés sont des stubs"
    reals := batch collect: [:o | shells instantiate: (bytes at: o)].
    fill := DbCodec on: db schema.
    batch doWithIndex: [:o :k | fill fill: (reals at: k) from: (bytes at: o) resolve: [:r | self resolve: r]].
    stubs := batch collect: [:o | objects at: o ifAbsent: [self stubFor: o]].
    stubs asArray primBecomeForward: reals asArray.
    "désormais objects, oids et toutes les références désignent les objets chargés"
    reals do: [:o | o class dbLoadsReferences ifTrue: [hooked add: o]. o dbAfterLoad].
    batch do: [:o | | x |
      x := objects at: o.
      versionOf at: o put: (recs at: o) commit.
      saved at: o put: (fill encode: x refs: [:y | oids at: y]).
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
    reals primBecomeForward: stubs.
    loadedN := loadedN - anArray size.
    ^anArray size
  ]

  "--- racine"
  holder [ ^objects at: 1 ]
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
  keys [ ^self rootDictionary keys ]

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
      (codec encode: o refs: [:x | oids at: x ifAbsent: [0]]) = (saved at: oid ifAbsent: [nil]) ifFalse: [r add: o]].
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
            refreshed add: (self reload: oid from: r)]]].
      "dictionnaires dont l'objet ou les tableaux ont été relus : rangés selon les hachages de cette session"
      hooked do: [:h |
        ((refreshed includes: h) or: [(1 to: h instSize) anySatisfy: [:i | refreshed includes: (h instVarAt: i)]])
          ifTrue: [h dbAfterLoad]]].
    snapshot := last.
    refreshed do: [:o | | oid |
      oid := oids at: o.
      saved at: oid put: (codec encode: o refs: [:y | oids at: y]).
      self watch: o]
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
      o becomeForward: fresh].
    versionOf at: oid put: r commit.
    ^objects at: oid
  ]
  "l'objet compte comme écrit par la transaction (conflit si un autre commit l'a modifié)"
  touch: anObject [
    inTx ifFalse: [^DbError signal: 'db: no transaction'].
    (oids includesKey: anObject) ifFalse: [^DbError signal: 'db: not a persistent object'].
    touched add: (oids at: anObject).
    ^anObject
  ]
  commit [
    db checkOpen.
    inTx ifFalse: [^DbError signal: 'db: no transaction'].
    ObjectDB distributeDirty.
    "verrou de la session Smalltalk, puis du fichier (autres processus st) : journal rattrapé"
    ^db critical: [db log writeLocked: [self commitLocked]]
  ]
  commitLocked [
    | work assigned frame encoded i first before conflicts |
    work := OrderedCollection new addAll: self candidates; yourself.
    conflicts := work select: [:oid | | r | r := db latestRecord: oid. r notNil and: [r commit > snapshot and: [r commit ~= (versionOf at: oid ifAbsent: [0])]]].
    conflicts isEmpty ifFalse: [
      ^(CommitConflict new oids: conflicts asArray) signal: 'db: commit conflict on ' , conflicts size printString , ' object(s)'].
    assigned := OrderedCollection new.
    first := db nextOid.
    encoded := OrderedCollection new.
    before := db lastCommit.
    [i := 1.
     [i <= work size] whileTrue: [| oid o b |
       oid := work at: i.
       o := oid < first ifTrue: [objects at: oid] ifFalse: [assigned at: oid - first + 1].
       b := codec encode: o refs: [:y | self oidForCommit: y assigned: assigned work: work].
       "une racine vide jamais enregistrée n'est pas une modification"
       ((b = (saved at: oid ifAbsent: [nil]) and: [(touched includes: oid) not])
          or: [oid = 1 and: [o value == nil and: [(saved includesKey: 1) not]]])
         ifFalse: [encoded add: {oid. b}].
       i := i + 1].
     encoded isEmpty ifFalse: [
       frame := DbFrame new.
       frame infos: db schema pending.
       encoded do: [:e | | v |
         v := db latestRecord: (e at: 1).
         frame addOid: (e at: 1) prev: (v isNil ifTrue: [0] ifFalse: [v commit]) bytes: (e at: 2)].
       db log appendLocked: frame]]
      ifCurtailed: [
        assigned do: [:x | oids removeKey: x].
        db nextOid: first].
    encodedCount := work size.
    assigned doWithIndex: [:x :k | objects at: first + k - 1 put: x. self noteLoaded: first + k - 1].
    work do: [:oid | self watch: (objects at: oid)].
    inTx := false.
    self clearCandidates.
    encoded isEmpty ifTrue: [^nil].
    frame records do: [:r |
      saved at: r oid put: r bytes.
      versionOf at: r oid put: frame commit].
    db noteFrame: frame.
    db schema clearPending.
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
    (oids includesKey: x) ifTrue: [^oids at: x].
    (db sessionOwning: x) isNil ifFalse: [^DbError signal: 'db: object of another session'].
    assigned add: x.
    oids at: x put: db allocateOid.
    work add: (oids at: x).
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
      (codec encode: o refs: [:x | oids at: x ifAbsent: [0]]) = b ifFalse: [
        "la reprise elle-même n'est pas une écriture à noter"
        o primDbWatch: false.
        self restore: o]].
    inTx := false.
    self clearCandidates
  ]
  printOn: aStream [
    aStream nextPutAll: 'DbSession('; print: snapshot.
    inTx ifTrue: [aStream nextPutAll: ' tx'].
    aStream nextPut: $)
  ]
]
