"Base objet serveur, étape 4 (#288) : concurrence. Verrous d'objets, classes à conflits réduits,
 notifications et signaux entre sessions.

 Verrous (DbLockTable) : lecture (#read, partagé), écriture (#write : un seul à la fois, compatible
 avec des lectures) et exclusif (#exclusive : seul). Pris dans une transaction (db readLock: o,
 writeLock:, exclusiveLock:, lockAll:mode:), rendus à la fin de la transaction (commit réussi ou
 abort). Tant qu'un verrou est tenu, aucune autre session ne valide d'écriture de l'objet (conflit
 au commit) : un verrou garantit que l'objet ne change pas sous la transaction qui le tient depuis
 qu'il est accordé (s'il a changé entre l'instantané et l'accord, le commit de celle-ci est en
 conflit comme toujours). Une demande incompatible attend (lockTimeoutMs, 10 s par défaut :
 DbLockTimeout) ; une attente qui fermerait un cycle (la session attendrait, de proche en proche,
 sur elle-même) est refusée tout de suite (DbDeadlock), la session choisie est celle qui demande.
 Base cliente d'un coordinateur : la table est chez le coordinateur (une pour tous ses clients,
 propriétaire {client. n° de session}) ; base locale : une table dans la base (les sessions de ce
 processus st ; d'autres processus st en mode fichiers ne la voient pas).

 Classes à conflits réduits (DbRcObject : DbCounter, DbQueue, DbBag, DbDictionary) : chaque
 opération d'une transaction est notée dans un champ transitoire ; quand l'objet est en conflit au
 commit, la session le relit à la dernière version validée et rejoue les opérations dessus (sous
 le verrou d'écriture de la base, ou sous le bail du coordinateur : rien ne peut s'intercaler).
 Une opération porte sa condition (retirer le premier élément de la file : il doit être le même ;
 dictionnaire : la clé doit avoir encore la valeur vue) ; si elle ne tient plus, le conflit reste.
 L'état est rangé dans des tableaux remplacés à chaque opération (pas de stockage partagé entre
 versions) : pour des tailles modestes (une opération coûte la taille de l'objet).

 Notifications : une session s'abonne à des objets (db notifyOn: o) ; chaque commit d'une autre
 session qui en modifie lui donne une DbNotification (n° du commit, objets touchés), attendue par
 db nextNotification (une promesse : wait, then:, sans bloquer la VM). Signaux : db signal: valeur
 to: idDeSession (données simples), reçus par db nextSignal (DbSignal : expéditeur, valeur) ; db
 sessionId = {client du coordinateur (0 : base locale). n° de session}. Base cliente : le
 coordinateur prévient la base (abonnement DbStoneListener) qui rattrape les commits dans un
 processus à part."
DbError subclass: DbLockTimeout [ ]
DbError subclass: DbDeadlock [ ]

Behavior extend [
  "objet à conflits réduits : ses conflits se fusionnent (DbRcObject)"
  dbMergeable [ ^false ]
]

"valeurs attendues par promesses (notifications, signaux) : next rend une promesse, déjà résolue
 si une valeur attend ; au plus 1000 valeurs gardées (les plus anciennes sont oubliées, dropped)"
Object subclass: DbMailbox [
  | mutex items waiters dropped |
  DbMailbox class >> new [ ^self basicNew init ]
  init [ mutex := Semaphore forMutualExclusion. items := OrderedCollection new. waiters := OrderedCollection new. dropped := 0 ]
  put: x [
    | r |
    r := mutex critical: [
      waiters isEmpty
        ifTrue: [
          items addLast: x.
          items size > 1000 ifTrue: [items removeFirst. dropped := dropped + 1].
          nil]
        ifFalse: [waiters removeFirst]].
    r isNil ifFalse: [r resolve: x].
    ^x
  ]
  next [
    | r |
    r := PromiseResolver new.
    mutex critical: [items isEmpty ifTrue: [waiters addLast: r] ifFalse: [r resolve: items removeFirst]].
    ^r promise
  ]
  size [ ^items size ]
  dropped [ ^dropped ]
  close [
    | ws |
    ws := mutex critical: [| w | w := waiters. waiters := OrderedCollection new. w].
    ws do: [:r | r break: (DbError new messageText: 'db: closed')]
  ]
]

Object subclass: DbNotification [
  | commit objects |
  DbNotification class >> commit: n objects: anArray [ ^self new setCommit: n objects: anArray ]
  setCommit: n objects: anArray [ commit := n. objects := anArray ]
  commit [ ^commit ]
  objects [ ^objects ]
  printOn: aStream [ aStream nextPutAll: 'a DbNotification(commit '; print: commit; nextPutAll: ', '; print: objects size; nextPutAll: ' object(s))' ]
]

Object subclass: DbSignal [
  | sender value |
  DbSignal class >> from: anId value: v [ ^self new setSender: anId value: v ]
  setSender: anId value: v [ sender := anId. value := v ]
  sender [ ^sender ]
  value [ ^value ]
  printOn: aStream [ aStream nextPutAll: 'a DbSignal(from '; print: sender; nextPutAll: ': '; print: value; nextPut: $) ]
]

"table des verrous : oid -> {propriétaire. mode}, demandes en attente dans l'ordre ; propriétaires
 comparés par = (une session locale, ou {client. n° de session} chez le coordinateur)"
Object subclass: DbLockTable [
  | mutex held waiting closed |
  DbLockTable class >> new [ ^self basicNew init ]
  DbLockTable class >> modes [ ^#(#read #write #exclusive) ]
  init [ mutex := Semaphore forMutualExclusion. held := Dictionary new. waiting := OrderedCollection new. closed := false ]
  "m demandé alors qu'un autre tient h : lectures partagées ; une écriture avec des lectures ;
   exclusif seul"
  compatible: h with: m [ ^h ~~ #exclusive and: [m ~~ #exclusive and: [h == #read or: [m == #read]]] ]
  "propriétaires (autres que o) dont un verrou empêche d'accorder m sur ces oids"
  blockersOf: oids mode: m owner: o [
    | r |
    r := OrderedCollection new.
    oids do: [:oid |
      (held at: oid ifAbsent: [#()]) do: [:h |
        ((h at: 1) = o or: [(self compatible: (h at: 2) with: m) or: [r includes: (h at: 1)]]) ifFalse: [r add: (h at: 1)]]].
    ^r
  ]
  "o attendrait-il sur lui-même, de proche en proche, s'il attendait ces propriétaires ?"
  cycleFrom: blockers to: o [
    | seen todo |
    seen := OrderedCollection new.
    todo := OrderedCollection new addAll: blockers; yourself.
    [todo isEmpty] whileFalse: [| b w |
      b := todo removeFirst.
      b = o ifTrue: [^true].
      (seen includes: b) ifFalse: [
        seen add: b.
        w := waiting detect: [:x | (x at: 1) = b] ifNone: [nil].
        w isNil ifFalse: [todo addAll: (self blockersOf: (w at: 2) mode: (w at: 3) owner: b)]]].
    ^false
  ]
  grant: oids mode: m owner: o [ oids do: [:oid | (held at: oid ifAbsentPut: [OrderedCollection new]) add: {o. m}] ]
  "#granted, #timeout (t = 0 et verrou tenu), #deadlock, #closed, ou une promesse de l'un d'eux"
  request: oids mode: m owner: o timeoutMs: t [
    ^mutex critical: [| bs r w |
      closed
        ifTrue: [#closed]
        ifFalse: [
          bs := self blockersOf: oids mode: m owner: o.
          bs isEmpty
            ifTrue: [self grant: oids mode: m owner: o. #granted]
            ifFalse: [
              (self cycleFrom: bs to: o)
                ifTrue: [#deadlock]
                ifFalse: [
                  t <= 0
                    ifTrue: [#timeout]
                    ifFalse: [
                      r := PromiseResolver new.
                      w := {o. oids. m. r. nil}.
                      waiting addLast: w.
                      w at: 5 put: [(Delay forMilliseconds: t) wait. self expire: w] newProcess.
                      (w at: 5) name: 'db lock timeout'.
                      (w at: 5) resume.
                      r promise]]]]]
  ]
  removeWaiter: w [ waiting := waiting reject: [:x | x == w] ]
  "(sous mutex) réponse à une demande en attente ; son minuteur arrêté (jamais appelé par le
   minuteur lui-même : expire: répond sans lui)"
  settle: w with: aSymbol [
    | p |
    p := w at: 5.
    w at: 5 put: nil.
    p isNil ifFalse: [p terminate].
    (w at: 4) resolve: aSymbol
  ]
  expire: w [
    mutex critical: [
      (waiting anySatisfy: [:x | x == w]) ifTrue: [
        self removeWaiter: w.
        w at: 5 put: nil.
        (w at: 4) resolve: #timeout]]
  ]
  "(sous mutex) demandes accordées ou refusées (cycle) après un changement, dans l'ordre"
  grantWaiters [
    waiting copy do: [:w | | bs |
      bs := self blockersOf: (w at: 2) mode: (w at: 3) owner: (w at: 1).
      bs isEmpty
        ifTrue: [self removeWaiter: w. self grant: (w at: 2) mode: (w at: 3) owner: (w at: 1). self settle: w with: #granted]
        ifFalse: [(self cycleFrom: bs to: (w at: 1)) ifTrue: [self removeWaiter: w. self settle: w with: #deadlock]]]
  ]
  "verrous de o rendus"
  release: o [ ^self dropWhere: [:x | x = o] ]
  "verrous et demandes des propriétaires partis (aBlock value: propriétaire)"
  dropWhere: aBlock [
    mutex critical: [
      held keys do: [:oid | | l |
        l := (held at: oid) reject: [:h | aBlock value: (h at: 1)].
        l isEmpty ifTrue: [held removeKey: oid] ifFalse: [held at: oid put: l]].
      (waiting select: [:w | aBlock value: (w at: 1)]) do: [:w | self removeWaiter: w. self settle: w with: #closed].
      self grantWaiters].
    ^true
  ]
  "un verrou de l'oid tenu par un propriétaire pour qui aBlock rend false ?"
  lockedOid: oid byOtherThan: aBlock [ ^mutex critical: [(held at: oid ifAbsent: [#()]) anySatisfy: [:h | (aBlock value: (h at: 1)) not]] ]
  "{oid. mode} des verrous de o, triés"
  locksOf: o [
    ^mutex critical: [| r |
      r := OrderedCollection new.
      held keysAndValuesDo: [:oid :l | l do: [:h | (h at: 1) = o ifTrue: [r add: {oid. h at: 2}]]].
      (r asArray sort: [:a :b | (a at: 1) <= (b at: 1)]; yourself)]
  ]
  lockedCount [ ^held size ]
  waitingCount [ ^waiting size ]
  close [
    mutex critical: [
      closed := true.
      waiting copy do: [:w | self removeWaiter: w. self settle: w with: #closed].
      held := Dictionary new]
  ]
]

"--- objets à conflits réduits"
"opérations d'une transaction notées (champ transitoire pending : {sélecteur. arguments…}) si
 l'objet est persistant ; le sélecteur applique l'opération et rend false si sa condition ne tient
 plus sur l'état relu"
Object subclass: DbRcObject [
  | pending |
  DbRcObject class >> dbTransientFieldNames [ ^#(#pending) ]
  DbRcObject class >> dbMergeable [ ^true ]
  "(avant la mutation : la première écriture d'un objet surveillé est notée par la base, et
   l'objet n'est plus surveillé ensuite ; un journal commencé est tenu jusqu'à la fin de la
   transaction)"
  rcNote: anArray [ (pending notNil or: [self dbIsWatched]) ifTrue: [(pending ifNil: [pending := OrderedCollection new]) add: anArray] ]
  dbPending [ ^pending ]
  dbPending: ops [ pending := ops ]
  dbRcClear [ pending := nil ]
  "rejoue les opérations sur l'état relu : false dès que l'une ne s'applique plus"
  dbReplay: ops [
    ops do: [:op | (self perform: (op at: 1) withArguments: (op copyFrom: 2 to: op size)) ifFalse: [^false]].
    ^true
  ]
]

"compteur : additions commutatives, aucun conflit entre deux incréments"
DbRcObject subclass: DbCounter [
  | count |
  value [ ^count ifNil: [0] ]
  increment [ ^self increment: 1 ]
  decrement [ ^self increment: -1 ]
  decrement: n [ ^self increment: n negated ]
  increment: n [
    n isInteger ifFalse: [^DbError signal: 'db: a counter step is an integer'].
    self rcNote: {#rcAdd:. n}.
    self rcAdd: n.
    ^self value
  ]
  rcAdd: n [ count := self value + n. ^true ]
  printOn: aStream [ aStream nextPutAll: 'a DbCounter('; print: self value; nextPut: $) ]
]

"éléments dans un tableau remplacé à chaque opération"
DbRcObject subclass: DbRcCollection [
  | items |
  items [ ^items ifNil: [#()] ]
  size [ ^self items size ]
  isEmpty [ ^self items isEmpty ]
  notEmpty [ ^self items notEmpty ]
  includes: x [ ^self items includes: x ]
  occurrencesOf: x [ ^(self items select: [:y | y = x]) size ]
  do: aBlock [ self items do: aBlock ]
  asArray [ ^self items copy ]
  add: x [ self rcNote: {#rcAdd:. x}. self rcAdd: x. ^x ]
  addAll: aCollection [ aCollection do: [:x | self add: x]. ^aCollection ]
  rcAdd: x [ items := self items , {x}. ^true ]
  printOn: aStream [ aStream nextPutAll: 'a '; nextPutAll: self class name; print: self items ]
]

"sac : ajouts et retraits sans conflit (un retrait exige que l'élément soit encore là)"
DbRcCollection subclass: DbBag [
  remove: x [ ^self remove: x ifAbsent: [DbError signal: 'db: not in the bag'] ]
  remove: x ifAbsent: aBlock [
    (self items includes: x) ifFalse: [^aBlock value].
    self rcNote: {#rcRemove:. x}.
    self rcRemove: x.
    ^x
  ]
  rcRemove: x [
    | i |
    i := self items indexOf: x.
    i = 0 ifTrue: [^false].
    items := (self items copyFrom: 1 to: i - 1) , (self items copyFrom: i + 1 to: self items size).
    ^true
  ]
]

"file : producteurs sans conflit ; deux consommateurs du même premier élément sont en conflit"
DbRcCollection subclass: DbQueue [
  first [ self isEmpty ifTrue: [^DbError signal: 'db: empty queue']. ^self items first ]
  removeFirst [
    | x |
    x := self first.
    self rcNote: {#rcRemoveFirst:. x}.
    self rcRemoveFirst: x.
    ^x
  ]
  rcRemoveFirst: x [
    (self items notEmpty and: [self items first = x]) ifFalse: [^false].
    items := self items copyFrom: 2 to: self items size.
    ^true
  ]
]

"dictionnaire : clés différentes sans conflit ; une clé changée par deux transactions en conflit
 (la condition d'une écriture : la valeur vue)"
DbRcObject subclass: DbDictionary [
  | keys values |
  keys [ ^keys ifNil: [#()] ]
  values [ ^values ifNil: [#()] ]
  size [ ^self keys size ]
  isEmpty [ ^self keys isEmpty ]
  includesKey: k [ ^(self keys indexOf: k) > 0 ]
  at: k [ ^self at: k ifAbsent: [DbError signal: 'db: key not found: ' , k printString] ]
  at: k ifAbsent: aBlock [
    | i |
    i := self keys indexOf: k.
    ^i = 0 ifTrue: [aBlock value] ifFalse: [self values at: i]
  ]
  keysAndValuesDo: aBlock [ 1 to: self keys size do: [:i | aBlock value: (self keys at: i) value: (self values at: i)] ]
  "valeur vue : {} si la clé est absente, {v} sinon"
  seen: k [ | i | i := self keys indexOf: k. ^i = 0 ifTrue: [#()] ifFalse: [{self values at: i}] ]
  at: k put: v [
    | old |
    old := self seen: k.
    self rcNote: {#rcAt:put:was:. k. v. old}.
    self rcAt: k put: v was: old.
    ^v
  ]
  removeKey: k [ ^self removeKey: k ifAbsent: [DbError signal: 'db: key not found: ' , k printString] ]
  removeKey: k ifAbsent: aBlock [
    | old |
    old := self seen: k.
    old isEmpty ifTrue: [^aBlock value].
    self rcNote: {#rcRemoveKey:was:. k. old}.
    self rcRemoveKey: k was: old.
    ^old first
  ]
  same: old at: i [ ^old isEmpty ifTrue: [i = 0] ifFalse: [i > 0 and: [(self values at: i) = old first]] ]
  rcAt: k put: v was: old [
    | i |
    i := self keys indexOf: k.
    (self same: old at: i) ifFalse: [^false].
    i = 0
      ifTrue: [keys := self keys , {k}. values := self values , {v}]
      ifFalse: [values := self values copy. values at: i put: v].
    ^true
  ]
  rcRemoveKey: k was: old [
    | i |
    i := self keys indexOf: k.
    (self same: old at: i) ifFalse: [^false].
    keys := (self keys copyFrom: 1 to: i - 1) , (self keys copyFrom: i + 1 to: self keys size).
    values := (self values copyFrom: 1 to: i - 1) , (self values copyFrom: i + 1 to: self values size).
    ^true
  ]
  printOn: aStream [
    aStream nextPutAll: 'a DbDictionary('.
    self keysAndValuesDo: [:k :v | aStream print: k; nextPutAll: '->'; print: v; space].
    aStream nextPut: $)
  ]
]

"--- base cliente : le coordinateur la prévient de chaque commit (et lui passe les signaux)"
Object subclass: DbStoneListener [
  | db sem process |
  DbStoneListener class >> on: aDb [ ^self new setDb: aDb ]
  setDb: aDb [
    db := aDb.
    sem := Semaphore new.
    process := [[db isClosed] whileFalse: [
      sem wait.
      db isClosed ifFalse: [[db catchUp] on: Error do: [:e | nil]]]] newProcess.
    process name: 'db listener'.
    process resume
  ]
  dbCommitted: n [ sem signal ]
  dbSignal: aValue to: aKey from: anId [ ^db deliverSignal: aValue to: aKey from: anId ]
  stop [ | p | p := process. process := nil. p isNil ifFalse: [p terminate] ]
]

DbSession extend [
  key [ ^key ]
  key: n [ key := n ]
  "{client du coordinateur (0 : base locale). n° de session} ; base cliente : prévenue par le
   coordinateur dès lors (une session qui donne son identité peut recevoir des signaux)"
  sessionId [ db ensureListener. ^{db clientId. key} ]

  "--- verrous"
  lockTimeoutMs [ ^lockTimeout ifNil: [10000] ]
  lockTimeoutMs: n [ lockTimeout := n ]
  readLock: anObject [ ^self lockAll: {anObject} mode: #read ]
  writeLock: anObject [ ^self lockAll: {anObject} mode: #write ]
  exclusiveLock: anObject [ ^self lockAll: {anObject} mode: #exclusive ]
  lock: anObject mode: m [ ^self lockAll: {anObject} mode: m ]
  "tous les objets d'un coup (aucun s'il faut attendre et que l'attente échoue)"
  lockAll: aCollection mode: m [
    | ids r |
    inTx ifFalse: [^DbError signal: 'db: no transaction'].
    (DbLockTable modes includes: m) ifFalse: [^DbError signal: 'db: a lock mode is #read, #write or #exclusive'].
    ids := (aCollection asArray collect: [:o | (oids includesKey: o) ifFalse: [^DbError signal: 'db: not a persistent object']. oids at: o]).
    ids isEmpty ifTrue: [^aCollection].
    r := db requestLocks: ids mode: m owner: self timeoutMs: self lockTimeoutMs.
    (Promise isPromise: r) ifTrue: [r := r wait].
    r == #granted ifTrue: [
      locks isNil ifTrue: [locks := DbOidTable new].
      ids do: [:i | locks at: i put: (self stronger: m than: (locks at: i ifAbsent: [nil]))].
      ^aCollection].
    r == #timeout ifTrue: [^DbLockTimeout new signal: 'db: lock not granted after ' , self lockTimeoutMs printString , ' ms'].
    r == #deadlock ifTrue: [^DbDeadlock new signal: 'db: deadlock, lock refused'].
    ^DbError signal: 'db: lock refused (' , r printString , ')'
  ]
  stronger: m than: old [
    old isNil ifTrue: [^m].
    ^(DbLockTable modes indexOf: m) > (DbLockTable modes indexOf: old) ifTrue: [m] ifFalse: [old]
  ]
  "mode du verrou que la session tient sur l'objet, ou nil"
  lockModeOf: anObject [
    | oid |
    oid := oids at: anObject ifAbsent: [^nil].
    ^locks isNil ifTrue: [nil] ifFalse: [locks at: oid ifAbsent: [nil]]
  ]
  holdsLockOn: oid [ ^locks notNil and: [locks includesKey: oid] ]
  hasLocks [ ^locks notNil ]
  releaseLocks [
    locks isNil ifTrue: [^self].
    locks := nil.
    db releaseLocksOf: self
  ]
  "oids de work verrouillés par une autre session de cette base (ce processus st)"
  lockedByOthersIn: work [
    | others |
    others := db sessions reject: [:s | s == self or: [s hasLocks not]].
    others isEmpty ifTrue: [^#()].
    ^(work select: [:oid | others anySatisfy: [:s | s holdsLockOn: oid]]) asArray
  ]

  "--- fusion des objets à conflits réduits (dans commitLocked)"
  "chaque objet à conflits réduits en conflit qui a des opérations notées est relu à la dernière
   version et les rejoue ; rend les conflits qui restent"
  merge: conflicts [
    | rest |
    rest := OrderedCollection new.
    conflicts do: [:oid | | o ops |
      o := objects at: oid ifAbsent: [nil].
      ops := (o notNil and: [o dbIsStub not and: [o class dbMergeable]]) ifTrue: [o dbPending] ifFalse: [nil].
      ops isNil
        ifTrue: [rest add: oid]
        ifFalse: [
          merged isNil ifTrue: [merged := DbOidTable new].
          (merged includesKey: oid) ifFalse: [merged at: oid put: (versionOf at: oid ifAbsent: [0])].
          ops := ops copy.
          "(reload: laisse l'objet non surveillé : le rejeu n'est pas noté)"
          o := self reload: oid from: (db latestRecord: oid).
          (o dbReplay: ops) ifFalse: [rest add: oid].
          o dbPending: ops.
          self watch: o]].
    ^rest
  ]
  "commit défait ou en conflit : les versions vues reviennent à celles d'avant la fusion (l'objet
   rejoué est repris à l'abandon, ou refusionné au commit suivant)"
  unmerge [
    merged isNil ifTrue: [^self].
    merged keysAndValuesDo: [:oid :v | versionOf at: oid put: v].
    merged := nil
  ]

  "--- notifications et signaux"
  notes [ ^notes ifNil: [notes := DbMailbox new] ]
  signalBox [ ^signals ifNil: [signals := DbMailbox new] ]
  notifyOn: anObject [
    | oid |
    oid := oids at: anObject ifAbsent: [^DbError signal: 'db: not a persistent object'].
    notifyOids isNil ifTrue: [notifyOids := DbOidTable new].
    notifyOids at: oid put: anObject.
    db noteNotifying.
    ^anObject
  ]
  stopNotifyOn: anObject [
    | oid |
    oid := oids at: anObject ifAbsent: [^anObject].
    notifyOids isNil ifFalse: [notifyOids removeKey: oid ifAbsent: [nil]].
    ^anObject
  ]
  notifiedObjects [ ^notifyOids isNil ifTrue: [#()] ifFalse: [notifyOids values asArray] ]
  nextNotification [ db noteNotifying. ^self notes next ]
  "commit d'une autre session (ObjectDB notifySessions:by:)"
  noteFrame: aFrame [
    | hit |
    (notifyOids isNil or: [notifyOids size = 0]) ifTrue: [^self].
    hit := OrderedCollection new.
    aFrame records do: [:r | | o | o := notifyOids at: r oid ifAbsent: [nil]. o isNil ifFalse: [hit add: o]].
    hit isEmpty ifFalse: [self notes put: (DbNotification commit: aFrame commit objects: hit asArray)]
  ]
  signal: aValue to: aSessionId [ ^db signal: aValue to: aSessionId from: self ]
  nextSignal [ db ensureListener. ^self signalBox next ]
  receiveSignal: aValue from: anId [ self signalBox put: (DbSignal from: anId value: aValue) ]
  closeMailboxes [ notes isNil ifFalse: [notes close]. signals isNil ifFalse: [signals close] ]
]

ObjectDB extend [
  "n° du client chez le coordinateur, 0 pour une base locale"
  clientId [ ^stone isNil ifTrue: [0] ifFalse: [stone clientId] ]
  lockTable [ ^lockTable ifNil: [lockTable := DbLockTable new] ]
  requestLocks: ids mode: m owner: aSession timeoutMs: t [
    stone isNil ifTrue: [^self lockTable request: ids mode: m owner: aSession timeoutMs: t].
    ^stone call: [:a | a lock: ids mode: m timeoutMs: t owner: aSession key]
  ]
  releaseLocksOf: aSession [
    stone isNil ifTrue: [lockTable isNil ifFalse: [lockTable release: aSession]. ^self].
    [stone call: [:a | a unlock: aSession key]] on: DbError do: [:e | nil]
  ]
  "une session attend des notifications : les commits sont suivis (base cliente : le coordinateur
   la prévient)"
  noteNotifying [ notifying := true. self ensureListener ]
  ensureListener [
    stone isNil ifTrue: [^self].
    listener isNil ifFalse: [^self].
    listener := DbStoneListener on: self.
    stone subscribe: listener
  ]
  notifySessions: aFrame by: aSession [ sessions do: [:s | s == aSession ifFalse: [s noteFrame: aFrame]] ]
  signal: aValue to: anId from: aSession [
    ((anId isArray and: [anId size = 2]) and: [(anId at: 1) isInteger and: [(anId at: 2) isInteger]])
      ifFalse: [^DbError signal: 'db: a session id is {client. session}'].
    stone isNil ifTrue: [
      (anId at: 1) = 0 ifFalse: [^DbError signal: 'db: unknown session ' , anId printString].
      ^self deliverSignal: aValue to: (anId at: 2) from: aSession sessionId].
    ^stone call: [:a | a signal: aValue to: anId from: aSession key]
  ]
  "signal pour la session n° aKey de cette base : false si elle n'existe pas"
  deliverSignal: aValue to: aKey from: anId [
    | s |
    s := sessions detect: [:x | x key = aKey] ifNone: [nil].
    s isNil ifTrue: [^false].
    s receiveSignal: aValue from: anId.
    ^true
  ]
  "raccourcis vers la session du processus actif"
  sessionId [ ^self session sessionId ]
  readLock: anObject [ ^self session readLock: anObject ]
  writeLock: anObject [ ^self session writeLock: anObject ]
  exclusiveLock: anObject [ ^self session exclusiveLock: anObject ]
  lock: anObject mode: m [ ^self session lock: anObject mode: m ]
  lockAll: aCollection mode: m [ ^self session lockAll: aCollection mode: m ]
  lockModeOf: anObject [ ^self session lockModeOf: anObject ]
  lockTimeoutMs: n [ ^self session lockTimeoutMs: n ]
  notifyOn: anObject [ ^self session notifyOn: anObject ]
  stopNotifyOn: anObject [ ^self session stopNotifyOn: anObject ]
  nextNotification [ ^self session nextNotification ]
  signal: aValue to: anId [ ^self session signal: aValue to: anId ]
  nextSignal [ ^self session nextSignal ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior DbError DbOidTable DbSession Delay Dictionary Error ObjectDB Object OrderedCollection Promise
  PromiseResolver Semaphore"
