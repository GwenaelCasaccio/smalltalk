"Base objet serveur, étape 2 (#286) : coordinateur des commits, la « stone » de GemStone.

 DbStone tient la base (un ObjectDB du répertoire, seul à écrire le journal et les points de
 reprise) et sert ses clients par un protocole de données simples (entiers, chaînes, tableaux :
 copiés tels quels par les vats et CapTP) :
   state                       {nom de la base. dernier commit. prochain oid. formes. nombre d'oids}
   framesAfter: c floor: s     résumés des commits qui suivent c (au plus 1000) ; s : plus ancien
                               instantané des sessions du client (versions gardées pour lui)
   record: oid at: c           version de l'oid visible au commit c, ou nil
   bytesAt: {seg. pos. n. oid} octets d'une version (de cet oid : droits, 89-dbstonesec.st)
   acquire                     bail d'écriture, accordé dans l'ordre des demandes (une promesse
                               s'il faut attendre) : {bail. dernier commit. #()}
   acquireAfter: c floor: s    le même, avec les résumés des commits qui suivent c
   append: octets after: c     le même sans bail, si rien n'a été validé depuis c : sinon {#stale}
   append: bail frame: octets  écrit le commit (trame encodée par le client), durable avant la
                               réponse : {#ok. commit. heure. segment. position. taille. positions}
                               ou {#conflict. oids}
   release: bail               rend le bail
   subscribe: objet            objet dbCommitted: n après chaque commit (envoi lointain s'il est loin)
   lock: oids mode: m timeoutMs: t owner: k
                               verrous (#read, #write, #exclusive) de la session k du client
                               (89-dbconcur.st) : #granted, #timeout, #deadlock, ou une promesse
   unlock: k                   verrous de la session k rendus
   signal: v to: {client. k} from: k2
                               abonné du client : dbSignal: v to: k from: {client. k2}
 Un client encode sa trame sur ce qu'il connaît et l'envoie sans bail (un aller-retour) ; s'il
 était en retard, il prend le bail, rattrape les commits jusqu'à celui de l'accord, encode et
 envoie sa trame : exactement le déroulement du mode à fichiers partagés (verrou flock, rattrapage, ajout),
 donc mêmes formes, mêmes oids, mêmes conflits ; le coordinateur revérifie quand même chaque
 version précédente et chaque forme (un client n'est pas cru sur parole). Pendant un bail le
 coordinateur tient aussi le verrou de fichier : des processus en mode fichiers peuvent écrire la
 même base en même temps. Un bail non rendu expire (leaseMs, 30 s) ; un client dont le lien
 tombe perd son bail et sa place.

 Les clients n'ont qu'une facette (DbStoneAccess : le protocole, à leur numéro), jamais le
 coordinateur : stone access (dans cette VM) ou stone serviceFor: unPair (service d'un Node).
 Côté client : ObjectDB connect: facette (journal DbStoneLog, index DbStonePages : tout passe
 par le coordinateur, aucun fichier) ; les sessions, transactions et stubs sont ceux de toujours."
Object subclass: DbStone [
  | db mutex queue holder lockFile watchdog leaseNo leaseMs recent recentRecords clients nextClient subscribers closed locks
    security clientUsers stats |
  DbStone class >> on: aDirectory [ ^self new setDir: aDirectory ]
  "résumés de commits gardés pour les clients en retard, au plus (nombre de versions)"
  DbStone class >> recentLimit [ ^1000000 ]
  setDir: aDirectory [
    mutex := Semaphore forMutualExclusion.
    queue := OrderedCollection new.
    leaseNo := 0.
    leaseMs := 30000.
    recent := OrderedCollection new.
    recentRecords := 0.
    clients := Dictionary new.
    nextClient := 0.
    subscribers := OrderedCollection new.
    closed := false.
    stats := Dictionary new.
    locks := DbLockTable new.
    "instance à part (hors du registre des bases ouvertes : comme un autre processus)"
    db := ObjectDB openUnshared: aDirectory.
    db frameHook: [:f | self remember: f].
    db snapshotFloor: [self clientFloor].
    "commits depuis le point de reprise (relus à l'ouverture, avant le crochet) : servis eux aussi"
    self rememberLogSinceCheckpoint
  ]
  database [ ^db ]
  leaseMs [ ^leaseMs ]
  leaseMs: n [ leaseMs := n ]
  isClosed [ ^closed ]
  printOn: aStream [ aStream nextPutAll: 'DbStone('; nextPutAll: db directory; nextPutAll: ', commit '; print: db lastCommit; nextPut: $) ]

  "--- clients"
  "une facette pour un client de cette VM"
  access [ ^mutex critical: [self newAccess] ]
  "service d'un Node (Node service: [:peer | stone serviceFor: peer]) : une facette par pair,
   rendue (bail, place dans la file) quand son lien tombe"
  serviceFor: aPeer [
    | a |
    "droits actifs : le pair se connecte d'abord (89-dbstonesec.st)"
    security isNil ifFalse: [^DbStoneLogin on: self].
    a := mutex critical: [self newAccess].
    aPeer whenDown: [:reason | self drop: a clientId].
    ^a
  ]
  newAccess [
    nextClient := nextClient + 1.
    clients at: nextClient put: {0. 0}.
    ^DbStoneAccess on: self client: nextClient
  ]
  "client parti : son bail, sa place, ses abonnements, ses versions gardées"
  drop: aClient [
    mutex critical: [
      clients removeKey: aClient ifAbsent: [nil].
      clientUsers isNil ifFalse: [clientUsers removeKey: aClient ifAbsent: [nil]].
      subscribers := subscribers reject: [:s | (s at: 1) = aClient].
      queue := queue reject: [:e | (e at: 1) = aClient].
      (holder notNil and: [(holder at: 1) = aClient]) ifTrue: [self endLease. self grantNext]].
    locks dropWhere: [:o | (o at: 1) = aClient].
    ^self
  ]
  "plus ancien instantané dont un client a besoin (le coordinateur garde ces versions)"
  clientFloor [
    | m |
    m := nil.
    clients do: [:c | (c at: 2) > 0 ifTrue: [m := m isNil ifTrue: [c at: 2] ifFalse: [m min: (c at: 2)]]].
    ^m
  ]
  checkOpen [ closed ifTrue: [^DbError signal: 'db: coordinator closed'] ]
  checkClient: aClient [ (clients includesKey: aClient) ifFalse: [^DbError signal: 'db: unknown client of the coordinator'] ]

  "--- protocole (appelé par DbStoneAccess)"
  stateFor: aClient [
    ^mutex critical: [
      self checkOpen. self checkClient: aClient.
      db catchUp.
      clients at: aClient put: {db lastCommit. db lastCommit}.
      {db directory. db lastCommit. db nextOid. db schema asData. db oidCount}]
  ]
  framesAfter: c floor: s for: aClient [
    ^mutex critical: [
      self checkOpen. self checkClient: aClient.
      db catchUp.
      self framesFrom: c floor: s for: aClient]
  ]
  "(dans mutex critical:)"
  framesFrom: c floor: s for: aClient [
    | r n i |
      (c isInteger and: [c >= 0 and: [s isInteger and: [s >= 0]]]) ifFalse: [^DbError signal: 'db: bad request'].
      c > db lastCommit ifTrue: [^DbError signal: 'db: client ahead of the coordinator'].
      clients at: aClient put: {c. s min: c}.
      (recent notEmpty and: [c + 1 < (recent first at: 1)]) ifTrue: [^DbError signal: 'db: client too far behind the coordinator'].
      (recent isEmpty and: [c < db lastCommit]) ifTrue: [^DbError signal: 'db: client too far behind the coordinator'].
      self trimRecent.
      r := OrderedCollection new. n := 0.
      i := recent isEmpty ifTrue: [1] ifFalse: [c + 2 - (recent first at: 1)].
      [i <= recent size and: [r size < 1000 and: [n < 100000]]] whileTrue: [| f |
        f := recent at: i.
        r add: f. n := n + (f at: 4) size.
        i := i + 1].
      ^r asArray
  ]
  record: oid at: c [ ^self record: oid at: c for: nil ]
  record: oid at: c for: aClient [
    | v |
    ^mutex critical: [
      self checkOpen.
      (oid isInteger and: [c isInteger]) ifFalse: [^DbError signal: 'db: bad request'].
      self checkRead: oid for: aClient.
      v := db recordFor: oid at: c.
      v isNil ifTrue: [nil] ifFalse: [{v commit. v prev. v segment. v offset. v size}]]
  ]
  "lecture groupée (#287) : versions au commit c des oids demandés (au plus 64) et des objets
   qu'ils désignent directement, avec leurs octets ; au plus 256 entrées et 1 Mo d'octets :
   {{oid. commit. prev. segment. position. taille. octets} ou {oid} (aucune version)}"
  fetch: oids at: c [ ^self fetch: oids at: c for: nil ]
  fetch: oids at: c for: aClient [
    | r seen n codec add |
    ^mutex critical: [
      self checkOpen.
      ((oids isArray and: [oids size between: 1 and: 64]) and: [c isInteger and: [oids allSatisfy: [:o | o isInteger and: [o >= 0]]]])
        ifFalse: [^DbError signal: 'db: bad request'].
      "objets non lisibles (droits, 89-dbstonesec.st) : pas envoyés ; le client redemande alors
       l'objet voulu par record:at:, qui refuse"
      r := OrderedCollection new. seen := Set new. n := 0.
      codec := DbCodec on: db schema.
      add := [:oid | | v b |
        (r size < 256 and: [n < 1048576 and: [(seen includes: oid) not and: [self may: aClient read: oid]]])
          ifTrue: [
            seen add: oid.
            v := db recordFor: oid at: c.
            v isNil
              ifTrue: [r add: {oid}. nil]
              ifFalse: [
                b := [db bytesOf: v] on: FileError do: [:e | ^DbError signal: 'db: bad request'].
                n := n + b size.
                r add: {oid. v commit. v prev. v segment. v offset. v size. b}.
                b]]
          ifFalse: [nil]].
      (oids collect: [:o | add value: o]) do: [:b |
        b isNil ifFalse: [([codec refsIn: b] on: Error do: [:e | #()]) do: [:o | add value: o]]].
      r asArray]
  ]
  bytesAt: anArray [ ^self bytesAt: anArray for: nil ]
  bytesAt: anArray for: aClient [
    | s o n |
    ^mutex critical: [
      self checkOpen.
      (anArray isArray and: [anArray size = 3 or: [anArray size = 4]]) ifFalse: [^DbError signal: 'db: bad request'].
      s := anArray at: 1. o := anArray at: 2. n := anArray at: 3.
      ((s isInteger and: [s >= 1 and: [s <= db log segments size]]) and: [(o isInteger and: [o >= 0])
        and: [n isInteger and: [n >= 0 and: [n <= DbLog maxFrame]]]]) ifFalse: [^DbError signal: 'db: bad request'].
      "droits : une version désignée par son oid, lisible, et qui est bien à cet emplacement"
      self checkBytesAt: anArray for: aClient.
      [db bytesOf: (DbLogRecord oid: 0 prev: 0 segment: s offset: o size: n commit: 0)]
        on: FileError do: [:e | DbError signal: 'db: bad request']]
  ]
  "rend {bail. dernier commit. commits}, ou une promesse de ce tableau s'il faut attendre son tour ;
   commits : ceux qui suivent c, au moment de l'accord (le client n'a pas à les demander pendant
   qu'il tient le bail), vide si c est nil"
  acquireFor: aClient after: c floor: s [
    | r |
    ^mutex critical: [
      self checkOpen. self checkClient: aClient.
      (c isNil or: [c isInteger and: [s isInteger]]) ifFalse: [^DbError signal: 'db: bad request'].
      r := PromiseResolver new.
      queue addLast: {aClient. r. c. s}.
      holder isNil ifTrue: [self grantNext].
      r promise isPending ifTrue: [r promise] ifFalse: [
        r promise isBroken ifTrue: [^DbError signal: r promise reason messageText].
        r promise value]]
  ]
  "accorde le bail au premier de la file : verrou du fichier pris, journal rattrapé"
  grantNext [
    | e n |
    [holder isNil and: [queue notEmpty]] whileTrue: [
      e := queue removeFirst.
      [lockFile := db log holdLock.
       db critical: [db log catchUp. db log cutTornTail].
       leaseNo := leaseNo + 1.
       n := leaseNo.
       holder := {e at: 1. n}.
       watchdog := [(Delay forMilliseconds: leaseMs) wait. self expire: n] newProcess.
       watchdog resume.
       (e at: 2) resolve: {n. db lastCommit. (e at: 3) isNil
         ifTrue: [#()]
         ifFalse: [[self framesFrom: (e at: 3) floor: (e at: 4) for: (e at: 1)] on: DbError do: [:x | #()]]}]
        on: Error do: [:x |
          lockFile isNil ifFalse: [lockFile release. lockFile := nil].
          holder := nil.
          (e at: 2) break: (DbError new messageText: 'db: lease refused: ' , x messageText)]]
  ]
  endLease [
    | w |
    holder := nil.
    lockFile isNil ifFalse: [lockFile release. lockFile := nil].
    "(l'expiration remet watchdog à nil avant : le processus qui expire ne se termine pas lui-même)"
    w := watchdog. watchdog := nil.
    w isNil ifFalse: [w terminate]
  ]
  expire: n [
    mutex critical: [(holder notNil and: [(holder at: 2) = n]) ifTrue: [watchdog := nil. self endLease. self grantNext]]
  ]
  release: lease for: aClient [
    mutex critical: [
      (holder notNil and: [(holder at: 1) = aClient and: [(holder at: 2) = lease]]) ifTrue: [self endLease. self grantNext]].
    ^true
  ]
  append: lease frame: aString for: aClient [
    | r |
    r := mutex critical: [
      self checkOpen.
      (holder notNil and: [(holder at: 1) = aClient and: [(holder at: 2) = lease]]) ifFalse: [^DbError signal: 'db: no write lease (expired?)'].
      "(le verrou du journal est tenu pendant tout le bail)"
      db critical: [self appendFrame: aString for: aClient]].
    (r at: 1) = #ok ifTrue: [self notify: (r at: 2)].
    ^r
  ]
  "écriture sans bail : seulement si personne ne tient le bail et que rien n'a été validé depuis le
   commit c (le client a encodé sur la base à jour) ; sinon {#stale}, et le client prend le bail"
  append: aString after: c for: aClient [
    | r |
    r := mutex critical: [
      self checkOpen. self checkClient: aClient.
      c isInteger ifFalse: [^DbError signal: 'db: bad request'].
      holder notNil
        ifTrue: [{#stale}]
        ifFalse: [db critical: [db log writeLocked: [db lastCommit = c ifTrue: [self appendFrame: aString for: aClient] ifFalse: [{#stale}]]]]].
    (r at: 1) = #ok ifTrue: [self notify: (r at: 2)].
    ^r
  ]
  "sous le verrou du journal, journal rattrapé, et dans db critical:"
  appendFrame: aString for: aClient [
    | f bad |
      aString isString ifFalse: [^DbError signal: 'db: bad frame'].
      aString size > DbLog maxFrame ifTrue: [^DbError signal: 'db: commit too large'].
      f := DbFrame new.
      f readPayload: aString keepBytes: true.
      f records isEmpty ifTrue: [^DbError signal: 'db: empty commit'].
      "versions vides : seulement le GC de la base (89-dbgc.st)"
      (f records anySatisfy: [:x | x size = 0]) ifTrue: [^DbError signal: 'db: empty version'].
      "le client ne fixe ni le numéro ni l'heure, ni la méta (auteur du commit : audit)"
      f commit: nil; time: nil.
      f meta: (self authorOf: aClient).
      "droits (89-dbstonesec.st) : objets existants modifiables par l'utilisateur ; nouveaux
       objets rangés dans sa politique par défaut (notée avant la trame)"
      self checkWrite: f for: aClient.
      bad := self conflictsIn: f.
      "objets verrouillés par un autre client"
      bad := bad , ((f records select: [:x | (bad includes: x oid) not and: [locks lockedOid: x oid byOtherThan: [:o | (o at: 1) = aClient]]])
        collect: [:x | x oid]).
      bad isEmpty ifFalse: [self noteStat: #conflicts. ^{#conflict. bad asArray}].
      db log appendLocked: f.
      self noteStat: #commits.
      db noteFrame: f.
      db afterCommit.
      ^{#ok. f commit. f time. f segment. f position. f size. (f records collect: [:x | x offset]) asArray}
  ]
  "oids dont la version précédente annoncée n'est pas la dernière ; forme contraire à la base : DbError"
  conflictsIn: aFrame [
    | seen fresh |
    seen := Set new.
    fresh := OrderedCollection new.
    aFrame infos do: [:i |
      (i id isInteger and: [i id >= 1]) ifFalse: [^DbError signal: 'db: bad class id'].
      (db schema includesId: i id)
        ifTrue: [((db schema infoAt: i id) sameShapeAs: i) ifFalse: [^DbError signal: 'db: schema conflict on class id ' , i id printString]]
        ifFalse: [fresh add: i id]].
    "formes nouvelles : numérotées à la suite de celles de la base (dans un ordre quelconque : le
     client a pu en renuméroter en rattrapant)"
    fresh asSortedCollection asArray = (db schema nextId to: db schema nextId + fresh size - 1) asArray
      ifFalse: [^DbError signal: 'db: bad class ids ' , fresh asArray printString].
    ^(aFrame records select: [:x | | v |
      (x oid isInteger and: [x oid >= 1 and: [x oid < 4611686018427387904]]) ifFalse: [^DbError signal: 'db: bad oid'].
      (seen includes: x oid) ifTrue: [^DbError signal: 'db: oid written twice'].
      seen add: x oid.
      v := db latestRecord: x oid.
      x prev ~= (v isNil ifTrue: [0] ifFalse: [v commit])
        and: [v isNil or: [(db movedSince: x prev record: v) not]]]) collect: [:x | x oid]
  ]
  "instances de formes dépassées réécrites par lots (code déployé : 89-dbcode.st) ; les clients
   n'ont pas la liste des oids, le coordinateur la fait sur sa base"
  upgrade [
    | c0 r |
    c0 := db lastCommit.
    r := db upgrade.
    c0 + 1 to: db lastCommit do: [:c | self notify: c].
    ^r
  ]
  "--- GC de la base (89-dbgc.st) : chaque passage sous le verrou du journal, hors d'un bail"
  collectGarbage [ ^db collectGarbageLocking: [:aBlock | self gcLocked: aBlock] ]
  gcLocked: aBlock [
    | r done c0 |
    done := false.
    [done] whileFalse: [
      mutex critical: [
        self checkOpen.
        holder isNil ifTrue: [
          c0 := db lastCommit.
          r := db critical: [db log writeLocked: aBlock].
          done := true]].
      done ifFalse: [(Delay forMilliseconds: 5) wait]].
    c0 + 1 to: db lastCommit do: [:c | self notify: c].
    ^r
  ]
  subscribe: anObject for: aClient [
    mutex critical: [self checkOpen. self checkClient: aClient. subscribers add: {aClient. anObject}].
    ^true
  ]
  "--- verrous et signaux (89-dbconcur.st)"
  lock: oids mode: m timeoutMs: t owner: k for: aClient [
    mutex critical: [self checkOpen. self checkClient: aClient].
    ((oids isArray and: [oids size between: 1 and: 10000]) and: [oids allSatisfy: [:o | o isInteger and: [o >= 1]]])
      ifFalse: [^DbError signal: 'db: bad request'].
    ((DbLockTable modes includes: m) and: [(t isInteger and: [t between: 0 and: 3600000]) and: [k isInteger and: [k >= 0]]])
      ifFalse: [^DbError signal: 'db: bad request'].
    ^locks request: oids mode: m owner: {aClient. k} timeoutMs: t
  ]
  unlock: k for: aClient [
    k isInteger ifFalse: [^DbError signal: 'db: bad request'].
    ^locks release: {aClient. k}
  ]
  lockTable [ ^locks ]
  signal: aValue to: anId from: k for: aClient [
    | targets |
    ((anId isArray and: [anId size = 2]) and: [(anId at: 1) isInteger and: [(anId at: 2) isInteger and: [k isInteger]]])
      ifFalse: [^DbError signal: 'db: bad request'].
    targets := mutex critical: [self checkOpen. self checkClient: aClient. subscribers select: [:s | (s at: 1) = (anId at: 1)]].
    targets isEmpty ifTrue: [^DbError signal: 'db: unknown session ' , anId printString].
    targets do: [:s | [(s at: 2) dbSignal: aValue to: (anId at: 2) from: {aClient. k}] on: Error do: [:e | nil]].
    ^true
  ]
  notify: n [
    subscribers do: [:s | [(s at: 2) dbCommitted: n] on: Error do: [:e | nil]]
  ]

  "--- commits retenus pour les clients (sans les octets)"
  remember: aFrame [
    recent addLast: (self summaryOf: aFrame).
    recentRecords := recentRecords + aFrame records size.
    [recentRecords > DbStone recentLimit and: [recent size > 1]] whileTrue: [
      recentRecords := recentRecords - (recent removeFirst at: 4) size]
  ]
  "{commit. heure. formes. versions} ; version : oid, précédent, segment, position, taille, puis
   la version qu'elle remplace (commit, précédent, segment, position, taille ; 0 : objet nouveau)"
  summaryOf: aFrame [
    ^{aFrame commit. aFrame time. (aFrame infos collect: [:i | i asData]) asArray.
      (aFrame records collect: [:x | | l b |
        l := db versionsOf: x oid.
        b := (l notNil and: [l size >= 2]) ifTrue: [l at: l size - 1] ifFalse: [nil].
        b isNil
          ifTrue: [{x oid. x prev. x segment. x offset. x size. 0. 0. 0. 0. 0}]
          ifFalse: [{x oid. x prev. x segment. x offset. x size. b commit. b prev. b segment. b offset. b size}]]) asArray}
  ]
  "les commits relus à l'ouverture (depuis le point de reprise, ou tout le journal s'il n'y en a
   pas) : les versions qu'ils remplacent sont dans le delta, qui a tout depuis le point de reprise"
  rememberLogSinceCheckpoint [
    | start |
    start := db log usedStart.
    start isNil
      ifTrue: [db log framesFrom: 1 position: DbLog header size after: 0 do: [:f | self rememberReplayed: f]]
      ifFalse: [db log framesFrom: (start at: 1) position: (start at: 2) after: (start at: 3) do: [:f | self rememberReplayed: f]]
  ]
  rememberReplayed: aFrame [
    | s |
    s := self summaryOf: aFrame.
    "la version remplacée par chaque commit relu : celle qui le précède dans le delta"
    (s at: 4) do: [:x | | l k |
      l := db versionsOf: (x at: 1).
      k := l isNil ifTrue: [0] ifFalse: [(1 to: l size) detect: [:j | (l at: j) commit = aFrame commit] ifNone: [0]].
      k > 1
        ifTrue: [| b | b := l at: k - 1. x at: 6 put: b commit; at: 7 put: b prev; at: 8 put: b segment; at: 9 put: b offset; at: 10 put: b size]
        ifFalse: [6 to: 10 do: [:j | x at: j put: 0]]].
    recent addLast: s.
    recentRecords := recentRecords + (s at: 4) size
  ]
  trimRecent [
    | m |
    m := nil.
    clients do: [:c | m := m isNil ifTrue: [c at: 1] ifFalse: [m min: (c at: 1)]].
    m isNil ifTrue: [m := db lastCommit].
    [recent notEmpty and: [(recent first at: 1) <= m]] whileTrue: [recentRecords := recentRecords - (recent removeFirst at: 4) size]
  ]

  "--- fin"
  close [
    | waiting |
    waiting := mutex critical: [
      closed ifTrue: [^self].
      closed := true.
      holder isNil ifFalse: [self endLease].
      queue].
    locks close.
    queue := OrderedCollection new.
    waiting do: [:e | (e at: 2) break: (DbError new messageText: 'db: coordinator closed')].
    db close
  ]
  "mort du coordinateur (tests) : verrous rendus comme par le système à la mort d'un processus,
   rien d'autre (ni point de reprise, ni écriture en cours terminée)"
  kill [ self close ]
]

"le coordinateur a validé d'autres commits : l'écriture sans bail est refaite sous le bail (interne)"
Error subclass: DbStale [ ]

"facette d'un client : le protocole du coordinateur, à son numéro ; ni le coordinateur, ni la base"
Object subclass: DbStoneAccess [
  | stone client |
  DbStoneAccess class >> on: aStone client: n [ ^self new setStone: aStone client: n ]
  setStone: aStone client: n [ stone := aStone. client := n ]
  clientId [ ^client ]
  state [ ^stone stateFor: client ]
  framesAfter: c floor: s [ ^stone framesAfter: c floor: s for: client ]
  record: oid at: c [ ^stone record: oid at: c for: client ]
  bytesAt: anArray [ ^stone bytesAt: anArray for: client ]
  fetch: oids at: c [ ^stone fetch: oids at: c for: client ]
  acquire [ ^stone acquireFor: client after: nil floor: nil ]
  acquireAfter: c floor: s [ ^stone acquireFor: client after: c floor: s ]
  release: lease [ ^stone release: lease for: client ]
  append: lease frame: aString [ ^stone append: lease frame: aString for: client ]
  append: aString after: c [ ^stone append: aString after: c for: client ]
  subscribe: anObject [ ^stone subscribe: anObject for: client ]
  lock: oids mode: m timeoutMs: t owner: k [ ^stone lock: oids mode: m timeoutMs: t owner: k for: client ]
  unlock: k [ ^stone unlock: k for: client ]
  signal: aValue to: anId from: k [ ^stone signal: aValue to: anId from: k for: client ]
  detach [ stone drop: client. ^true ]
  printOn: aStream [ aStream nextPutAll: 'DbStoneAccess('; print: client; nextPut: $) ]
]

"journal d'une base cliente (ObjectDB connect:) : le protocole de DbLog dont la base se sert, par
 le coordinateur"
Object subclass: DbStoneLog [
  | access db lastCommit horizon lease bases optimistic fetched fetchedBytes clientId |
  DbStoneLog class >> on: anAccess db: aDb [ ^self new setAccess: anAccess db: aDb ]
  setAccess: anAccess db: aDb [ access := anAccess. db := aDb. lastCommit := 0. horizon := 0 ]
  access [ ^access ]
  db [ ^db ]
  clientId [ ^clientId ifNil: [clientId := self call: [:a | a clientId]] ]
  "nouvelle facette (coordinateur relancé) : il doit avoir tous les commits déjà vus"
  access: anAccess [
    | st |
    access := anAccess.
    lease := nil.
    clientId := nil.
    st := self call: [:a | a state].
    (st at: 2) < lastCommit ifTrue: [^DbError signal: 'db: coordinator lost commits (' , (st at: 2) printString , ' < ' , lastCommit printString , ')'].
    ^st
  ]
  "résultat d'un appel ; une promesse (coordinateur lointain, ou attente du bail) est attendue ;
   une panne ou une erreur de l'autre côté devient une DbError"
  call: aBlock [
    | r |
    r := [aBlock value: access] on: BrokenPromise do: [:e | ^self failed: e].
    (Promise isPromise: r) ifTrue: [r := [r wait] on: BrokenPromise do: [:e | ^self failed: e]].
    ^r
  ]
  failed: aBrokenPromise [
    | why |
    why := [aBrokenPromise reason messageText] on: Error do: [:e | aBrokenPromise messageText].
    why isString ifFalse: [why := why printString].
    ^DbError signal: ((why startsWith: 'db: ') ifTrue: [why] ifFalse: ['db: coordinator: ' , why])
  ]
  lastCommit [ ^lastCommit ]
  lastCommit: n [ lastCommit := n. horizon := n ]
  "commit auquel l'index du coordinateur est lu (pendant le rattrapage : juste avant la trame)"
  horizon [ ^horizon ]
  "version remplacée par la trame en cours de rattrapage (le coordinateur l'a jointe)"
  baseOf: oid [ ^bases isNil ifTrue: [nil] ifFalse: [bases at: oid ifAbsent: [nil]] ]
  segments [ ^#() ]
  usedStart [ ^nil ]
  catchUp [
    | n fs |
    n := 0.
    [fs := self call: [:a | a framesAfter: lastCommit floor: db oldestSnapshot].
     fs do: [:d | self install: d].
     n := n + fs size.
     fs size >= 1000] whileTrue.
    ^n
  ]
  install: d [
    | f c |
    (d isArray and: [d size = 4 and: [(d at: 4) isArray]]) ifFalse: [^DbError signal: 'db: bad answer from the coordinator'].
    c := d at: 1.
    c = (lastCommit + 1) ifFalse: [^DbError signal: 'db: commit ' , c printString , ' after ' , lastCommit printString].
    f := DbFrame new.
    f commit: c; time: (d at: 2).
    f infos: ((d at: 3) collect: [:x | DbClassInfo fromData: x]).
    bases := DbOidTable new.
    (d at: 4) do: [:x |
      f add: (DbLogRecord oid: (x at: 1) prev: (x at: 2) segment: (x at: 3) offset: (x at: 4) size: (x at: 5) commit: c).
      (x at: 6) > 0 ifTrue: [
        bases at: (x at: 1) put: (DbLogRecord oid: (x at: 1) prev: (x at: 7) segment: (x at: 8) offset: (x at: 9) size: (x at: 10) commit: (x at: 6))]].
    horizon := c - 1.
    [db noteFrame: f] ensure: [bases := nil. horizon := lastCommit].
    lastCommit := c.
    horizon := c
  ]
  "d'abord sans bail (appendLocked: envoie la trame encodée sur ce que la base connaît) ; le
   coordinateur répond {#stale} si un commit est passé depuis : le bloc est défait (ifCurtailed de
   commitLocked) et refait sous le bail, commits rattrapés"
  writeLocked: aBlock [
    | g |
    optimistic := true.
    [[^aBlock value] on: DbStale do: [:e | e return: nil]] ensure: [optimistic := false].
    g := self call: [:a | a acquireAfter: lastCommit floor: db oldestSnapshot].
    (g isArray and: [g size = 3 and: [(g at: 3) isArray]]) ifFalse: [^DbError signal: 'db: bad answer from the coordinator'].
    lease := g at: 1.
    ^[(g at: 3) do: [:d | lastCommit < (d at: 1) ifTrue: [self install: d]].
      [lastCommit < (g at: 2)] whileTrue: [self catchUp = 0 ifTrue: [^DbError signal: 'db: coordinator did not send its commits']].
      aBlock value]
        ensure: [| l | l := lease. lease := nil. [access release: l] on: Error do: [:e | nil]]
  ]
  appendLocked: aFrame [
    | r body |
    (lease isNil and: [optimistic ~~ true]) ifTrue: [^DbError signal: 'db: no write lease'].
    aFrame commit: lastCommit + 1; time: 0.
    body := aFrame payload key.
    body size > DbLog maxFrame ifTrue: [^DbError signal: 'db: commit too large'].
    r := optimistic == true
      ifTrue: [self call: [:a | a append: body after: lastCommit]]
      ifFalse: [self call: [:a | a append: lease frame: body]].
    (r at: 1) = #stale ifTrue: [^DbStale new signal].
    (r at: 1) = #conflict ifTrue: [
      ^(CommitConflict new oids: (r at: 2)) signal: 'db: commit conflict on ' , (r at: 2) size printString , ' object(s)'].
    aFrame commit: (r at: 2); time: (r at: 3).
    aFrame records doWithIndex: [:x :i | x segment: (r at: 4) offset: ((r at: 7) at: i). x commit: (r at: 2)].
    aFrame segment: (r at: 4) position: (r at: 5) size: (r at: 6).
    lastCommit := r at: 2.
    horizon := lastCommit.
    ^aFrame
  ]
  "lecture groupée (DbStonePages) : {oid → version ou nil} ; les octets reçus sont gardés pour
   bytesOf: (une version est immuable : rangés par segment et position, au plus 8 Mo)"
  fetch: oids [
    | es r |
    es := self call: [:a | a fetch: oids asArray at: horizon].
    es isArray ifFalse: [^DbError signal: 'db: bad answer from the coordinator'].
    (fetched isNil or: [fetchedBytes > 8388608]) ifTrue: [fetched := Dictionary new. fetchedBytes := 0].
    r := OrderedCollection new.
    es do: [:e |
      (e isArray and: [(e size = 1 or: [e size = 7]) and: [(e at: 1) isInteger]]) ifFalse: [^DbError signal: 'db: bad answer from the coordinator'].
      e size = 1
        ifTrue: [r add: (e at: 1) -> nil]
        ifFalse: [| v |
          ((e allSatisfy: [:x | x == e last or: [x isInteger and: [x >= 0]]]) and: [(e at: 7) isString and: [(e at: 7) size = (e at: 6)]])
            ifFalse: [^DbError signal: 'db: bad answer from the coordinator'].
          v := DbLogRecord oid: (e at: 1) prev: (e at: 3) segment: (e at: 4) offset: (e at: 5) size: (e at: 6) commit: (e at: 2).
          fetched at: (self keyOf: v) put: (e at: 7).
          fetchedBytes := fetchedBytes + (e at: 6).
          r add: (e at: 1) -> v]].
    ^r
  ]
  keyOf: aRecord [ ^aRecord segment * 1099511627776 + aRecord offset ]
  bytesOf: aRecord [
    | b |
    fetched isNil ifFalse: [
      b := fetched at: (self keyOf: aRecord) ifAbsent: [nil].
      (b notNil and: [b size = aRecord size]) ifTrue: [^b]].
    b := self call: [:a | a bytesAt: {aRecord segment. aRecord offset. aRecord size. aRecord oid}].
    (b isString and: [b size = aRecord size]) ifFalse: [^DbError signal: 'db: bad answer from the coordinator'].
    ^b
  ]
  subscribe: anObject [ ^self call: [:a | a subscribe: anObject] ]
  detach [ [access detach] on: Error do: [:e | nil] ]
  printOn: aStream [ aStream nextPutAll: 'DbStoneLog(commit '; print: lastCommit; nextPut: $) ]
]

"index d'une base cliente : les versions d'avant ses commits connus, demandées au coordinateur
 (gardées en cache : le delta de la base, consulté d'abord, a les plus récentes)"
Object subclass: DbStonePages [
  | log size cache siblings codec |
  DbStonePages class >> on: aLog size: n [ ^self new setLog: aLog size: n ]
  setLog: aLog size: n [ log := aLog. size := n. cache := DbOidTable new. siblings := DbOidTable new ]
  size [ ^size ]
  isEmpty [ ^size = 0 ]
  recordAt: oid [
    | r d |
    r := log baseOf: oid.
    r isNil ifFalse: [^r].
    (oid isInteger and: [oid >= 0]) ifFalse: [^nil].
    r := cache at: oid ifAbsent: [nil].
    r isNil ifFalse: [^r == 0 ifTrue: [nil] ifFalse: [r]].
    cache size > 100000 ifTrue: [cache := DbOidTable new. siblings := DbOidTable new].
    "lecture groupée : l'oid, les suivants de l'objet qui le désignait, et ce qu'ils désignent"
    (log fetch: (self batchFor: oid)) do: [:a | | v |
      v := a value.
      (cache includesKey: a key) ifFalse: [
        cache at: a key put: (v isNil ifTrue: [0] ifFalse: [v]).
        v isNil ifFalse: [self noteRefsOf: v]]].
    r := cache at: oid ifAbsent: [nil].
    r isNil ifTrue: [
      d := log call: [:a | a record: oid at: log horizon].
      r := d isNil ifTrue: [nil] ifFalse: [
        (d isArray and: [d size = 5]) ifFalse: [^DbError signal: 'db: bad answer from the coordinator'].
        DbLogRecord oid: oid prev: (d at: 2) segment: (d at: 3) offset: (d at: 4) size: (d at: 5) commit: (d at: 1)].
      cache at: oid put: (r isNil ifTrue: [0] ifFalse: [r])].
    ^r == 0 ifTrue: [nil] ifFalse: [r]
  ]
  "oid et au plus 63 oids qui le suivaient dans l'objet qui le désigne (pas encore connus)"
  batchFor: oid [
    | h refs i b |
    b := OrderedCollection with: oid.
    h := siblings at: oid ifAbsent: [nil].
    h isNil ifTrue: [^b].
    refs := h key. i := h value + 1.
    [i <= refs size and: [b size < 64]] whileTrue: [| o |
      o := refs at: i.
      ((cache includesKey: o) or: [b includes: o]) ifFalse: [b add: o].
      i := i + 1].
    ^b
  ]
  "les oids que désigne la version v : chacun se souvient de sa place (lecture groupée suivante)"
  noteRefsOf: v [
    | refs |
    codec isNil ifTrue: [codec := DbCodec on: log db schema].
    refs := [(codec refsIn: (log bytesOf: v)) asArray] on: Error do: [:e | ^self].
    refs size > 1 ifTrue: [refs doWithIndex: [:o :i | (cache includesKey: o) ifFalse: [siblings at: o put: refs -> i]]]
  ]
  includes: oid [ ^(self recordAt: oid) notNil ]
  "l'oid n'est plus dans le delta : sa version se redemande"
  forget: oid [ cache removeKey: oid ifAbsent: [nil] ]
  keysAndValuesDo: aBlock [ ^DbError signal: 'db: not available through the coordinator (use the database directory)' ]
  cacheLimit: n [ ]
  cachedPages [ ^cache size ]
  bytesOnDisk [ ^0 ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array BrokenPromise CommitConflict DbClassInfo DbCodec DbError DbFrame DbLockTable DbLog DbLogRecord DbOidTable DbStoneLogin Delay
  Dictionary Error FileError Object ObjectDB OrderedCollection Promise PromiseResolver Semaphore Set"
