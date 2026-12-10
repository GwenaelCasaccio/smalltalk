"Historique des classes (plan du 2026-12-06).

 ImageSession : un lancement de la VM. L'image n'est qu'un cache du démarrage (prise juste après le
 noyau) : ce qui fait l'état de l'utilisateur, c'est le lancement et le journal des changements
 qu'il rejoue. Chaque lancement a donc son identifiant (128 bits tirés au hasard), créé à la
 première demande (ImageSession current), jamais pendant le chargement du noyau : sinon l'image
 l'emporterait et deux lancements le partageraient. Une session peut avoir une session parente
 (parentId), dont elle reprend l'histoire jusqu'au point parentSeq : la dernière session qui a écrit
 le même journal des changements (ClassHistoryStore, à l'enregistrement de la session), l'hôte d'un
 conteneur.

 ClassVersion : une version d'une classe, adressée par son contenu (key = classHash : forme et code
 des deux côtés, variables de classe) ; garde aussi shapeHash (forme des instances, pour les
 données), behaviorHash, format, noms de tous les champs, superclasse, définition et source complet
 (fileOutString). Deux classes sans rapport qui portent le même nom ont des versions différentes ;
 deux sessions qui écrivent la même version écrivent la même entrée.

 ClassHistory : versions (par clé) et journal d'événements « dans la session S, la classe N est
 passée à la version K » (seq croissant). La lignée d'une classe dans une session = celle de sa
 parente jusqu'à parentSeq, puis ses propres événements : deux lancements sur la même image ou deux
 conteneurs font deux branches, sans se mélanger ; revenir à une ancienne version est un événement
 de plus (la lignée n'est pas un graphe de versions mais une suite). Les données passent par
 quelques accès (versionAt:, storeVersion:, eventsNamed:, storeEvent:, sessionAt:, storeSession:,
 nextSeq) : en mémoire ici, dans une base objet pour PersistentClassHistory.

 ClassHistoryStore : l'historique de l'utilisateur (~/.st/history, base objet partagée entre les
 processus st), tenu par son propre processus comme EvalHistory ; rien de persistant n'en sort
 (ClassVersion, événements et sessions sont recopiés). Coupé hors session interactive (le REPL et le
 bureau l'activent après avoir rejoué le journal des changements, comme ChangeLog). Les
 compilations, retraits de méthodes et définitions de classes (compile:, removeSelector:, subclass:,
 instanceVariableNames:, donc le Browser et le REPL) le préviennent : avant (willChange: : la
 version d'avant est notée si la classe n'a encore rien dans la lignée) et après (changed: : la
 version est calculée tout de suite, rangée sans attendre par le processus du magasin). Ce que ces crochets ne voient pas (fichier chargé,
 Deployer, Lisp) est rattrapé quand on interroge l'historique d'une classe : sa version actuelle est
 notée d'abord si elle a changé. Une panne de l'historique ne fait jamais échouer une compilation."

Object subclass: ImageSession [
  | id parentId parentSeq startedAt name |
  Current := nil.
  ImageSession class >> id: anId parent: aParentId seq: n [ ^self new setId: anId parent: aParentId seq: n ]
  "la session de ce lancement (créée à la première demande)"
  ImageSession class >> current [ ^Current ifNil: [Current := self id: self newId parent: nil seq: 0] ]
  ImageSession class >> isStarted [ ^Current notNil ]
  ImageSession class >> resetCurrent [ Current := nil ]
  "128 bits tirés de l'aléa du système (Crypto) ; repli sans lui (vat léger, conteneur scellé) :
   horloge et hachages, moins sûr mais propre au lancement"
  ImageSession class >> newId [
    ^[Crypto randomHex: 16] on: Error do: [:e |
      | s |
      s := WriteStream on: String new.
      s nextPutAll: 'x'; nextPutAll: (Delay clock printString: 16); nextPutAll: (Object new identityHash printString: 16).
      s contents]
  ]
  "#(id parent seq début nom), rangé dans une base"
  ImageSession class >> fromArray: a [
    ^(self id: (a at: 1) parent: (a at: 2) seq: (a at: 3)) setStartedAt: (a at: 4) name: (a at: 5)
  ]
  setId: anId parent: aParentId seq: n [
    id := anId. parentId := aParentId. parentSeq := n.
    startedAt := [Fs localSeconds] on: Error do: [:e | nil]
  ]
  setStartedAt: t name: aName [ startedAt := t. name := aName ]
  "rattachée à une session parente, jusqu'à l'événement n de celle-ci"
  parent: aParentId seq: n [ parentId := aParentId. parentSeq := n ]
  asArray [ ^{id. parentId. parentSeq. startedAt. name} ]
  id [ ^id ]
  parentId [ ^parentId ]
  "dernier événement de la parente qui fait partie de l'histoire de cette session"
  parentSeq [ ^parentSeq ]
  startedAt [ ^startedAt ]
  "nom donné par l'utilisateur, sinon d'après la date"
  name [
    | m |
    name isNil ifFalse: [^name].
    startedAt isNil ifTrue: [^id copyFrom: 1 to: (8 min: id size)].
    m := startedAt \\ 86400 // 60.
    ^(Date fromDays: startedAt // 86400) isoString , ' ' , (m // 60 printPaddedWith: $0 to: 2) , ':' , (m \\ 60 printPaddedWith: $0 to: 2)
  ]
  name: aString [ name := aString ]
  = other [ ^(other isKindOf: ImageSession) and: [id = other id] ]
  hash [ ^id hash ]
  printOn: aStream [ aStream nextPutAll: 'ImageSession('; nextPutAll: (id copyFrom: 1 to: (8 min: id size)); nextPut: $) ]
]

Object subclass: ClassVersion [
  | key className shapeHash behaviorHash format fieldNames superclassName definition source recordedAt sessionId |
  "version actuelle de aClass (les deux côtés), notée par la session aSession"
  ClassVersion class >> of: aClass session: aSession [ ^self new setClass: aClass instanceClass session: aSession ]
  ClassVersion class >> fromArray: a [ ^self new setArray: a ]
  setClass: c session: aSession [
    key := c classHash.
    className := c name asString.
    shapeHash := c shapeHash.
    behaviorHash := c behaviorHash.
    format := c instVarAt: 3.
    fieldNames := (c allInstVarNames collect: [:n | n asString]) asArray.
    superclassName := c superclass isNil ifTrue: [nil] ifFalse: [c superclass name asString].
    definition := c definitionString.
    source := c fileOutString.
    recordedAt := [Fs localSeconds] on: Error do: [:e | nil].
    sessionId := aSession id
  ]
  setArray: a [
    key := a at: 1. className := a at: 2. shapeHash := a at: 3. behaviorHash := a at: 4. format := a at: 5.
    fieldNames := a at: 6. superclassName := a at: 7. definition := a at: 8. source := a at: 9.
    recordedAt := a at: 10. sessionId := a at: 11
  ]
  asArray [ ^{key. className. shapeHash. behaviorHash. format. fieldNames. superclassName. definition. source. recordedAt. sessionId} ]
  "empreinte complète (classHash) : identifie la version"
  key [ ^key ]
  className [ ^className ]
  shapeHash [ ^shapeHash ]
  behaviorHash [ ^behaviorHash ]
  format [ ^format ]
  "tous les champs des instances, hérités compris, dans l'ordre"
  fieldNames [ ^fieldNames ]
  superclassName [ ^superclassName ]
  definition [ ^definition ]
  source [ ^source ]
  recordedAt [ ^recordedAt ]
  "session qui l'a notée la première"
  sessionId [ ^sessionId ]
  "même forme des instances qu'une autre version ou qu'une classe"
  sameShapeAs: aVersionOrClass [ ^shapeHash = aVersionOrClass shapeHash ]
  = other [ ^(other isKindOf: ClassVersion) and: [key = other key] ]
  hash [ ^key hash ]
  printOn: aStream [ aStream nextPutAll: 'ClassVersion('; nextPutAll: className; space; nextPutAll: (key copyFrom: 1 to: 8); nextPut: $) ]
]

"un événement du journal : dans la session sessionId, la classe className est passée à la version key"
Object subclass: ClassVersionEvent [
  | seq sessionId className key |
  ClassVersionEvent class >> seq: n session: anId className: aName key: aKey [ ^self new setSeq: n session: anId className: aName key: aKey ]
  ClassVersionEvent class >> fromArray: a [ ^self seq: (a at: 1) session: (a at: 2) className: (a at: 3) key: (a at: 4) ]
  setSeq: n session: anId className: aName key: aKey [ seq := n. sessionId := anId. className := aName. key := aKey ]
  asArray [ ^{seq. sessionId. className. key} ]
  seq [ ^seq ]
  sessionId [ ^sessionId ]
  className [ ^className ]
  key [ ^key ]
  printOn: aStream [ aStream nextPutAll: 'ClassVersionEvent('; print: seq; space; nextPutAll: className; space; nextPutAll: (key copyFrom: 1 to: 8); nextPut: $) ]
]

Object subclass: ClassHistory [
  | versions byName sessions nextSeq |
  ClassHistory class >> new [ ^self basicNew init ]
  init [ versions := Dictionary new. byName := Dictionary new. sessions := Dictionary new. nextSeq := 1 ]
  "--- accès aux données (redéfinis par PersistentClassHistory)"
  versionAt: aKey [ ^versions at: aKey ifAbsent: [nil] ]
  "range v si sa clé est nouvelle ; rend la version rangée"
  storeVersion: v [ ^versions at: v key ifAbsentPut: [v] ]
  versionsCount [ ^versions size ]
  "événements de la classe de ce nom, par seq croissant"
  eventsNamed: aName [ ^byName at: aName ifAbsent: [#()] ]
  "nouvel événement (seq suivant) ; rend l'événement"
  storeEvent: aName session: anId key: aKey [
    | e |
    e := ClassVersionEvent seq: nextSeq session: anId className: aName key: aKey.
    nextSeq := nextSeq + 1.
    (byName at: aName ifAbsentPut: [OrderedCollection new]) add: e.
    ^e
  ]
  eventsCount [ ^nextSeq - 1 ]
  "seq du dernier événement"
  lastSeq [ ^nextSeq - 1 ]
  sessionAt: anId [ ^sessions at: anId ifAbsent: [nil] ]
  storeSession: aSession [ ^sessions at: aSession id put: aSession ]
  sessions [ ^sessions values ]
  "--- sessions"
  addSession: aSession [ ^self storeSession: aSession ]
  "session fille de aSession, qui reprend son histoire jusqu'ici (conteneur, lancement suivant)"
  childOf: aSession [ ^self addSession: (ImageSession id: ImageSession newId parent: aSession id seq: self lastSeq) ]
  "--- versions"
  "toutes les versions connues sous ce nom, toutes sessions confondues, dans l'ordre où elles
   sont apparues"
  versionsOf: aClassOrName [
    | seen r |
    seen := Set new.
    r := OrderedCollection new.
    (self eventsNamed: (self nameOf: aClassOrName)) do: [:e |
      (seen includes: e key) ifFalse: [seen add: e key. r add: (self versionAt: e key)]].
    ^r asArray
  ]
  "--- enregistrement"
  "note la version actuelle de aClass dans la session de ce lancement"
  record: aClass [ ^self record: aClass session: ImageSession current ]
  record: aClass session: aSession [ ^self recordVersion: (ClassVersion of: aClass session: aSession) session: aSession ]
  "note la version v dans aSession : un événement seulement si elle diffère de la dernière de la
   lignée ; rend la version rangée"
  recordVersion: aVersion session: aSession [
    | v head |
    (self sessionAt: aSession id) isNil ifTrue: [self addSession: aSession].
    v := self storeVersion: aVersion.
    head := self headOf: v className in: aSession.
    (head notNil and: [head key = v key]) ifTrue: [^v].
    self storeEvent: v className session: aSession id key: v key.
    ^v
  ]
  "note aClass si elle n'a rien dans la lignée de aSession, ou si elle a changé depuis"
  recordIfChanged: aClass session: aSession [
    | head |
    head := self headOf: aClass instanceClass name asString in: aSession.
    (head notNil and: [head key = aClass instanceClass classHash]) ifTrue: [^head].
    ^self record: aClass session: aSession
  ]
  "--- lignée"
  "sessions de la lignée de aSession avec le dernier seq qui en fait partie (nil : tout)"
  ancestryOf: aSession [
    | r s max |
    r := Dictionary new.
    s := aSession.
    max := nil.
    [s notNil and: [(r includesKey: s id) not]] whileTrue: [
      r at: s id put: max.
      max := max isNil ifTrue: [s parentSeq] ifFalse: [max min: s parentSeq].
      s := s parentId isNil ifTrue: [nil] ifFalse: [self sessionAt: s parentId]].
    ^r
  ]
  "événements de la classe dans la lignée de aSession (parentes comprises, chacune jusqu'au point où
   sa fille est partie), du plus ancien au plus récent"
  eventsOf: aClassOrName in: aSession [
    | anc r |
    anc := self ancestryOf: aSession.
    r := OrderedCollection new.
    (self eventsNamed: (self nameOf: aClassOrName)) do: [:e |
      (anc includesKey: e sessionId) ifTrue: [| max |
        max := anc at: e sessionId.
        (max isNil or: [e seq <= max]) ifTrue: [r add: e]]].
    ^r asArray
  ]
  "versions successives de la classe dans la lignée de aSession (une version reprise apparaît
   de nouveau : retour arrière)"
  lineageOf: aClassOrName in: aSession [ ^(self eventsOf: aClassOrName in: aSession) collect: [:e | self versionAt: e key] ]
  lineageOf: aClassOrName [ ^self lineageOf: aClassOrName in: ImageSession current ]
  "dernière version de la classe dans la lignée de aSession, ou nil"
  headOf: aClassOrName in: aSession [
    | es |
    es := self eventsOf: aClassOrName in: aSession.
    ^es isEmpty ifTrue: [nil] ifFalse: [self versionAt: es last key]
  ]
  "version précédente de la classe dans la lignée (avant la dernière), ou nil"
  previousOf: aClassOrName in: aSession [
    | es |
    es := self eventsOf: aClassOrName in: aSession.
    ^es size < 2 ifTrue: [nil] ifFalse: [self versionAt: (es at: es size - 1) key]
  ]
  nameOf: aClassOrName [ ^aClassOrName isString ifTrue: [aClassOrName asString] ifFalse: [aClassOrName instanceClass name asString] ]
  printOn: aStream [ aStream nextPutAll: self class name; nextPut: $(; print: self versionsCount; nextPutAll: ' versions, '; print: self eventsCount; nextPutAll: ' events)' ]
]

"historique rangé dans une base objet ouverte (à utiliser dans une transaction, par le processus
 qui tient la base) : racine #classVersions (clé -> tableau de ClassVersion), #classEvents (nom ->
 PersistentList de #(seq session nom clé)), #classSessions (id -> tableau d'ImageSession),
 #classLastSession (journal des changements -> id de la dernière session), #classNextSeq.
 Ce qui en sort est recopié."
ClassHistory subclass: PersistentClassHistory [
  | db |
  PersistentClassHistory class >> on: anObjectDB [ ^self basicNew setDb: anObjectDB ]
  setDb: anObjectDB [ db := anObjectDB ]
  ensureRoot [
    #(#classVersions #classEvents #classSessions #classLastSession) do: [:k |
      (db includesKey: k) ifFalse: [db at: k put: PersistentDictionary new]].
    (db includesKey: #classNextSeq) ifFalse: [db at: #classNextSeq put: 1]
  ]
  copyOut: x [
    x isString ifTrue: [^x isSymbol ifTrue: [x] ifFalse: [x copy]].
    (x isKindOf: Array) ifTrue: [^x collect: [:e | self copyOut: e]].
    ^x
  ]
  versionAt: aKey [
    | a |
    a := (db at: #classVersions) at: aKey ifAbsent: [nil].
    ^a isNil ifTrue: [nil] ifFalse: [ClassVersion fromArray: (self copyOut: a)]
  ]
  storeVersion: v [
    | d |
    d := db at: #classVersions.
    (d includesKey: v key) ifTrue: [^self versionAt: v key].
    d at: v key put: (self copyOut: v asArray).
    ^v
  ]
  versionsCount [ ^(db at: #classVersions) size ]
  eventsNamed: aName [
    | l |
    l := (db at: #classEvents) at: aName ifAbsent: [nil].
    l isNil ifTrue: [^#()].
    ^(1 to: l size) collect: [:i | ClassVersionEvent fromArray: (self copyOut: (l at: i))]
  ]
  storeEvent: aName session: anId key: aKey [
    | n e |
    n := db at: #classNextSeq.
    db at: #classNextSeq put: n + 1.
    e := ClassVersionEvent seq: n session: anId className: aName key: aKey.
    ((db at: #classEvents) at: aName copy ifAbsentPut: [PersistentList new]) add: (self copyOut: e asArray).
    ^e
  ]
  eventsCount [ ^(db at: #classNextSeq) - 1 ]
  lastSeq [ ^(db at: #classNextSeq) - 1 ]
  sessionAt: anId [
    | a |
    a := (db at: #classSessions) at: anId ifAbsent: [nil].
    ^a isNil ifTrue: [nil] ifFalse: [ImageSession fromArray: (self copyOut: a)]
  ]
  storeSession: aSession [ (db at: #classSessions) at: aSession id copy put: (self copyOut: aSession asArray). ^aSession ]
  sessions [ ^(db at: #classSessions) values asArray collect: [:a | ImageSession fromArray: (self copyOut: a)] ]
  "rattache aSession (pas encore rangée) à la dernière session qui a écrit le journal des
   changements aPath, jusqu'à maintenant, puis la range et en fait la dernière"
  registerSession: aSession changes: aPath [
    | last |
    (self sessionAt: aSession id) notNil ifTrue: [^aSession].
    aPath isNil ifFalse: [
      last := (db at: #classLastSession) at: aPath ifAbsent: [nil].
      (last notNil and: [last ~= aSession id]) ifTrue: [aSession parent: last seq: self lastSeq].
      (db at: #classLastSession) at: aPath copy put: aSession id copy].
    ^self storeSession: aSession
  ]
]

"historique de l'utilisateur (voir le commentaire du fichier)"
Object subclass: ClassHistoryStore [
  | dir db history queue process done failures lastError registered session |
  Default := nil.
  Enabled := false.
  Problem := nil.
  "processus dont les compilations ne sont pas notées une à une (retour à une version : un seul
   événement, la version obtenue)"
  Muted := nil.
  "variables partagées par tous les domaines (étape 6) : le magasin de l'historique des classes (un par lancement)"
  ClassHistoryStore class >> sharedVariables [ ^#(#Default #Enabled #Muted #Problem) ]
  ClassHistoryStore class >> muteDuring: aBlock [
    | prev |
    prev := Muted.
    Muted := Processor activeProcess.
    ^aBlock ensure: [Muted := prev]
  ]
  ClassHistoryStore class >> isMuted [ ^Muted notNil and: [Muted == Processor activeProcess] ]
  ClassHistoryStore class >> default [
    Enabled ifFalse: [^nil].
    Default isNil ifFalse: [^Default].
    ^[Default := self on: self defaultPath]
      on: Error do: [:e | Problem := e messageText. Enabled := false. nil]
  ]
  "un autre historique (tests) ; nil : celui par défaut, rouvert au besoin"
  ClassHistoryStore class >> default: aStore [
    (Default isNil or: [Default == aStore]) ifFalse: [Default close].
    Default := aStore.
    aStore isNil ifFalse: [Enabled := true]
  ]
  ClassHistoryStore class >> defaultPath [ ^Fs expand: '~/.st/history' ]
  ClassHistoryStore class >> enabled [ ^Enabled ]
  ClassHistoryStore class >> enabled: aBoolean [ Enabled := aBoolean. Problem := nil ]
  ClassHistoryStore class >> lastProblem [ ^Problem ]
  ClassHistoryStore class >> on: aPath [ ^self new setDir: (Fs absolute: aPath) shared: true ]
  ClassHistoryStore class >> onUnshared: aPath [ ^self new setDir: (Fs absolute: aPath) shared: false ]
  "--- crochets des compilations (rien si l'historique est coupé ; jamais d'erreur)"
  ClassHistoryStore class >> willChange: aBehavior [
    | s |
    (Enabled not or: [self isMuted]) ifTrue: [^self].
    [(s := self default) isNil ifFalse: [s noteBefore: aBehavior]] on: Error do: [:e | Problem := e messageText]
  ]
  ClassHistoryStore class >> changed: aBehavior [
    | s |
    "les vues déclarées (89-views.st) se relisent"
    View flush: aBehavior.
    (Enabled not or: [self isMuted]) ifTrue: [^self].
    [(s := self default) isNil ifFalse: [s noteAfter: aBehavior]] on: Error do: [:e | Problem := e messageText]
  ]
  setDir: aPath shared: aBoolean [
    dir := aPath.
    queue := SharedQueue new.
    failures := 0. done := Semaphore new.
    registered := false.
    process := [self loop] newProcess.
    process name: 'class-history'.
    process resume.
    self do: [
      self ensureDirectory: dir.
      db := aBoolean ifTrue: [ObjectDB open: dir] ifFalse: [ObjectDB openUnshared: dir].
      history := PersistentClassHistory on: db.
      db transactionRetrying: [history ensureRoot]]
  ]
  directory [ ^dir ]
  ensureDirectory: aDir [
    (aDir isEmpty or: [aDir = '/' or: [Fs exists: aDir]]) ifTrue: [^self].
    self ensureDirectory: (Fs dirname: aDir).
    Fs mkdir: aDir
  ]
  "--- processus du magasin : travaux {#do bloc sémaphore résultat} (bloc dans une transaction, la
   session de ce lancement enregistrée d'abord), {#close}"
  loop [
    | job |
    job := queue next.
    [(job at: 1) == #close] whileFalse: [
      job at: 4 put: ([| r |
          db isNil
            ifTrue: ["ouverture de la base" r := (job at: 2) value]
            ifFalse: [
              db refresh.
              r := db transactionRetrying: [self ensureSession. (job at: 2) value].
              "la session n'est rangée qu'une fois la transaction validée"
              registered := true].
          {#ok. r}]
        on: Error do: [:e | failures := failures + 1. lastError := e messageText. {#error. e messageText}]).
      (job at: 3) isNil ifFalse: [(job at: 3) signal].
      job := queue next].
    db isNil ifFalse: [db closeSession].
    done signal
  ]
  ensureSession [
    registered ifTrue: [^self].
    history registerSession: self session changes: ([ChangeLog path] on: Error do: [:e | nil])
  ]
  "aBlock exécuté par le magasin dans une transaction ; sa valeur (Error si le bloc échoue)"
  do: aBlock [
    | job r |
    process isNil ifTrue: [^Error signal: 'class history closed'].
    job := Array with: #do with: aBlock with: Semaphore new with: nil.
    queue nextPut: job.
    (job at: 3) wait.
    r := job at: 4.
    (r at: 1) == #ok ifFalse: [^Error signal: 'class history: ' , (r at: 2)].
    ^r at: 2
  ]
  "aBlock exécuté plus tard (sans attendre)"
  write: aBlock [ process isNil ifFalse: [queue nextPut: (Array with: #do with: aBlock with: nil with: nil)] ]
  sync [ process isNil ifFalse: [self do: [nil]] ]
  "#(échecs dernière-erreur)"
  stats [ ^{failures. lastError} ]
  close [
    process isNil ifTrue: [^self].
    queue nextPut: (Array with: #close).
    process := nil.
    done wait.
    Default == self ifTrue: [Default := nil]
  ]
  "session des événements notés : celle du lancement, ou une autre (tests : un autre lancement)"
  session [ ^session ifNil: [ImageSession current] ]
  session: anImageSession [ session := anImageSession. registered := false ]
  "--- crochets"
  "avant un changement : la version d'avant, si la classe n'a encore rien dans la lignée"
  noteBefore: aBehavior [
    | c |
    c := aBehavior instanceClass.
    self do: [(history headOf: c name asString in: self session) isNil ifTrue: [history record: c session: self session]]
  ]
  "après : la version nouvelle, calculée tout de suite (un changement suivant ne doit pas la
   cacher), rangée sans attendre par le processus du magasin"
  noteAfter: aBehavior [
    | v s |
    s := self session.
    v := ClassVersion of: aBehavior session: s.
    self write: [history recordVersion: v session: s]
  ]
  "--- requêtes (la version actuelle de la classe notée d'abord si elle a changé)"
  record: aClass [ ^self do: [history record: aClass session: self session] ]
  lineageOf: aClass [ ^self do: [history recordIfChanged: aClass session: self session. history lineageOf: aClass in: self session] ]
  headOf: aClass [ ^self do: [history recordIfChanged: aClass session: self session] ]
  previousOf: aClass [ ^self do: [history recordIfChanged: aClass session: self session. history previousOf: aClass in: self session] ]
  versionsOf: aClassOrName [ ^self do: [history versionsOf: aClassOrName] ]
  "lignée d'une classe (nom) dans une autre session"
  lineageOf: aName in: aSessionId [ ^self do: [history lineageOf: aName in: (history sessionAt: aSessionId)] ]
  versionAt: aKey [ ^self do: [history versionAt: aKey] ]
  sessions [ ^self do: [history sessions] ]
  sessionAt: anId [ ^self do: [history sessionAt: anId] ]
  rename: aSessionId to: aString [
    ^self do: [| s | s := history sessionAt: aSessionId. s isNil ifFalse: [s name: aString copy. history storeSession: s]. s]
  ]
  "l'historique lui-même, dans le processus du magasin (aBlock reçoit le PersistentClassHistory)"
  with: aBlock [ ^self do: [aBlock value: history] ]
  printOn: aStream [ aStream nextPutAll: 'ClassHistoryStore('; nextPutAll: (dir ifNil: ['?']); nextPut: $) ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ChangeLog Crypto Date Delay Dictionary Error Fs Object ObjectDB OrderedCollection
  PersistentDictionary PersistentList Processor Semaphore Set SharedQueue String View WriteStream"
