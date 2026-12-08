"Bases de plans (plan « plans dans la base objet », étape 1). Une base de plans est une base objet
 (ObjectDB) dans un répertoire, avec un nom ; sa racine :
   #meta      Dictionary : #name (String), #format (entier)
   #outlines  PersistentDictionary : n° du plan -> Outline (étape 2)
   #nextOutline  prochain n° de plan
 Un seul processus Unix à la fois sur une base : un verrou exclusif (plans.lock, dans le
 répertoire) est pris à l'ouverture et rendu à la fermeture ; un second `st` reçoit
 PlanBaseError « base … déjà ouverte par un autre processus ». Dans un même `st`, la base ouverte
 est partagée (PlanBase directory: rend la même instance ; chaque processus Smalltalk y a sa
 session, voir 89-dbbase.st).
 Registre des bases nommées (PlanBases) : fichier ~/.st/plans/bases (PlanBases path:), une ligne
 « nom<TAB>répertoire » par base, et « #default<TAB>nom ». Le nom appartient à la base : une base
 déplacée puis ajoutée de nouveau (register:) remplace l'ancien répertoire de son nom."

Error subclass: PlanBaseError [ ]

Object subclass: PlanBase [
  | directory db lock subscribers listener |
  Format := 1.
  "bases ouvertes dans ce processus Unix (répertoire -> PlanBase)"
  Open := nil.
  PlanBase class >> openBases [ ^Open ifNil: [Open := Dictionary new] ]
  PlanBase class >> lockName [ ^'plans.lock' ]
  "crée le répertoire et ses parents s'il le faut"
  PlanBase class >> ensureDirectory: aDir [
    (aDir isEmpty or: [aDir = '/' or: [Fs exists: aDir]]) ifTrue: [^self].
    self ensureDirectory: (Fs dirname: aDir).
    Fs mkdir: aDir
  ]
  "vrai si le répertoire contient une base de plans"
  PlanBase class >> isBaseDirectory: aDir [
    | d |
    d := Fs absolute: aDir.
    ^(Fs isDirectory: d) and: [(Fs exists: d , '/' , self lockName) and: [(Fs names: d) anySatisfy: [:n | (n startsWith: 'log-') or: [n = 'CURRENT']]]]
  ]
  "ouvre la base du répertoire (déjà ouverte : la même instance) ; PlanBaseError si ce n'est pas une
   base de plans ou si un autre processus la tient"
  PlanBase class >> directory: aDir [
    | d b |
    d := Fs absolute: aDir.
    b := self openBases at: d ifAbsent: [nil].
    (b notNil and: [b isOpen]) ifTrue: [^b].
    (self isBaseDirectory: d) ifFalse: [^PlanBaseError signal: 'pas une base de plans : ' , d].
    b := self new setDirectory: d.
    b open.
    b name isNil ifTrue: [b close. ^PlanBaseError signal: 'pas une base de plans : ' , d].
    ^b
  ]
  "crée une base vide de ce nom dans le répertoire (créé si besoin, vide ou sans base)"
  PlanBase class >> create: aName in: aDir [
    | d b n |
    n := self checkName: aName.
    d := Fs absolute: aDir.
    (self isBaseDirectory: d) ifTrue: [^PlanBaseError signal: 'il y a déjà une base de plans dans ' , d].
    ((Fs exists: d) and: [(Fs names: d) notEmpty]) ifTrue: [^PlanBaseError signal: 'répertoire non vide : ' , d].
    b := self new setDirectory: d.
    b open.
    b db transaction: [
      b db at: #meta put: (Dictionary new at: #name put: n; at: #format put: Format; yourself).
      b db at: #outlines put: PersistentDictionary new.
      b db at: #tasks put: PersistentDictionary new.
      b db at: #nextOutline put: 1].
    ^b
  ]
  "nom valide (sans blanc autour, ni tabulation, ni saut de ligne, ni deux-points : base:plan)"
  PlanBase class >> checkName: aString [
    | s |
    aString isNil ifTrue: [^PlanBaseError signal: 'nom de base vide'].
    s := aString asString trimSeparators.
    s isEmpty ifTrue: [^PlanBaseError signal: 'nom de base vide'].
    (s anySatisfy: [:c | c value < 32 or: [c = $: or: [c = $#]]])
      ifTrue: [^PlanBaseError signal: 'caractère interdit dans un nom de base : ' , s].
    ^s
  ]

  setDirectory: aDir [ directory := aDir ]
  directory [ ^directory ]
  db [ ^db ]
  isOpen [ ^db notNil and: [db isClosed not] ]
  open [
    | l |
    PlanBase ensureDirectory: directory.
    l := Fs tryLock: directory , '/' , PlanBase lockName exclusive: true.
    l isNil ifTrue: [^PlanBaseError signal: 'base de plans déjà ouverte par un autre processus : ' , directory].
    lock := l.
    db := [ObjectDB open: directory] ifCurtailed: [lock release. lock := nil].
    PlanBase openBases at: directory put: self
  ]
  "fermeture : un point de reprise s'il y a eu des commits depuis le dernier (la réouverture ne
   relit pas tout le journal : ≈ 36 ms par commit relu)"
  close [
    (db notNil and: [db isClosed not and: [db isReadOnly not and: [db lastCommit > db lastCheckpoint]]])
      ifTrue: [[db checkpoint] on: Error do: [:e | nil]].
    (db notNil and: [listener notNil]) ifTrue: [db removeCommitListener: listener].
    listener := nil.
    db isNil ifFalse: [db close].
    lock isNil ifFalse: [lock release].
    db := nil. lock := nil.
    (PlanBase openBases at: directory ifAbsent: [nil]) == self ifTrue: [PlanBase openBases removeKey: directory]
  ]
  checkOpen [ self isOpen ifFalse: [^PlanBaseError signal: 'base de plans fermée : ' , directory] ]
  "nom de la base (nil si le répertoire n'en a pas)"
  name [ | m | m := (db includesKey: #meta) ifTrue: [db at: #meta] ifFalse: [nil]. ^m isNil ifTrue: [nil] ifFalse: [m at: #name ifAbsent: [nil]] ]
  format [ ^(db at: #meta) at: #format ifAbsent: [0] ]
  "renomme la base (son nom est gardé dans la base ; le registre suit : PlanBases rename:to:)"
  basicRename: aString [
    | n |
    n := PlanBase checkName: aString.
    self checkOpen.
    db transaction: [(db at: #meta) at: #name put: n].
    ^n
  ]

  "--- plans (étape 2). Toute modification d'un plan rangé passe par une transaction de la session
   du processus (db transaction: [ … ]) ; les identifiants de tous ses nœuds sont attribués à
   l'ajout (OutlineNode>>id en attribue un au premier besoin : une écriture hors transaction serait
   refusée)"
  outlineTable [ self checkOpen. ^db at: #outlines ]
  "plans rangés, par numéro croissant"
  outlines [ | t | t := self outlineTable. ^(t keys asArray sort; yourself) collect: [:k | t at: k] ]
  numbers [ ^self outlineTable keys asArray sort; yourself ]
  size [ ^self outlineTable size ]
  outlineAt: aNumber [ ^self outlineTable at: aNumber ifAbsent: [nil] ]
  "plan chargé en entier (par lots de LoadBatch objets au lieu de faultBatch : un plan se lit
   d'un coup quand on l'ouvre ou qu'on change une de ses tâches)"
  LoadBatch := 4096.
  loadedOutlineAt: aNumber [
    | o old |
    o := self outlineAt: aNumber.
    o isNil ifTrue: [^nil].
    old := ObjectDB faultBatch.
    ObjectDB faultBatch: (old max: LoadBatch).
    [o allDo: [:n | n title]] ensure: [ObjectDB faultBatch: old].
    ^o
  ]
  "premier plan de ce titre (nil s'il n'y en a pas)"
  outlineNamed: aString [ ^self outlines detect: [:o | o title = aString] ifNone: [nil] ]
  "numéro d'un plan de la base (nil s'il n'y est pas)"
  numberOf: anOutline [
    self outlineTable keysAndValuesDo: [:k :v | v == anOutline ifTrue: [^k]].
    ^nil
  ]
  includes: anOutline [ ^(self numberOf: anOutline) notNil ]
  "range un plan (nouveau : il ne doit être dans aucune base) ; rend son numéro"
  add: anOutline [
    | k |
    (anOutline isKindOf: Outline) ifFalse: [^PlanBaseError signal: 'pas un plan : ' , anOutline printString].
    (self includes: anOutline) ifTrue: [^self numberOf: anOutline].
    db transaction: [
      anOutline allDo: [:n | n id].
      k := db at: #nextOutline.
      db at: #nextOutline put: k + 1.
      self outlineTable at: k put: anOutline.
      self reindex: anOutline number: k touching: nil].
    ^k
  ]
  "retire un plan de la base (ses objets restent dans le journal jusqu'au compactage)"
  remove: anOutline [
    | k |
    k := self numberOf: anOutline.
    k isNil ifTrue: [^PlanBaseError signal: 'plan absent de la base ' , self name , ' : ' , anOutline title].
    db transaction: [
      self outlineTable removeKey: k.
      self removeIndexOf: k].
    ^anOutline
  ]
  "copie profonde par le registre de données (rien n'est évalué) ; la confiance est gardée"
  PlanBase class >> copyOf: anOutline [
    | c |
    c := OutlineSandbox build: (OutlineSandbox encodeOutline: anOutline).
    c trusted: anOutline isTrusted.
    ^c
  ]
  "copie du plan dans une autre base ; rend la copie (rangée)"
  copy: anOutline to: aPlanBase [
    | c |
    (self includes: anOutline) ifFalse: [^PlanBaseError signal: 'plan absent de la base ' , self name , ' : ' , anOutline title].
    c := PlanBase copyOf: anOutline.
    aPlanBase add: c.
    ^c
  ]
  "déplacement = copie puis retrait"
  move: anOutline to: aPlanBase [
    | c |
    aPlanBase == self ifTrue: [^anOutline].
    c := self copy: anOutline to: aPlanBase.
    self remove: anOutline.
    ^c
  ]
  "importe un fichier de plan (DSL) : lu par le bac à sable (rien du fichier ne s'exécute dans la
   session), non fiable ; rend le plan rangé"
  import: aPath [
    | o |
    o := Outline load: aPath.
    o trusted: false.
    self add: o.
    ^o
  ]
  "importe les plans d'un répertoire (fichiers *.st qui commencent par « Outline title: », triés) ;
   rend #(plans erreurs) — erreurs : Associations chemin -> message"
  importDirectory: aDir [
    | d ok bad |
    d := Fs absolute: aDir.
    ok := OrderedCollection new. bad := OrderedCollection new.
    (((Fs names: d) select: [:n | n endsWith: '.st']) sortedCopyBy: [:a :b | a <= b]) do: [:n | | p |
      p := d = '/' ifTrue: ['/' , n] ifFalse: [d , '/' , n].
      (Agenda isOutlineFile: p) ifTrue: [
        [ok add: (self import: p)] on: Error do: [:e | bad add: p -> e messageText]]].
    ^Array with: ok asArray with: bad asArray
  ]
  "écrit le plan en DSL (export ; relisible par import:)"
  export: anOutline to: aPath [ anOutline saveTo: aPath. ^aPath ]
  "--- modifier un plan rangé : aBlock dans une transaction, puis identifiants des nœuds ajoutés et
   index des tâches mis à jour dans la même transaction ; rend la valeur de aBlock. touching: les
   nœuds que aBlock change (index mis à jour pour leurs sous-arbres seulement ; le plan lui-même,
   ou nil : tout le plan)"
  update: anOutline do: aBlock [ ^self update: anOutline touching: nil do: aBlock ]
  update: anOutline touching: nodes do: aBlock [
    | k |
    k := self numberOf: anOutline.
    k isNil ifTrue: [^PlanBaseError signal: 'plan absent de la base ' , self name , ' : ' , anOutline title].
    ^db transaction: [| r |
      r := aBlock value.
      anOutline allDo: [:n | n rawId isNil ifTrue: [n id]].
      self reindex: anOutline number: k touching: nodes.
      r]
  ]

  "--- index des tâches (étape 4) : #tasks = PersistentDictionary n° du plan -> texte Wire
   #(1 titre-du-plan lignes), une ligne par tâche #(id titre état fini jours-de-l'échéance-ou-nil
   priorité étiquettes) triées par identifiant : une seule lecture par plan (et non un objet de la
   base par tâche, chargés un à un), décodée par la primitive de Wire. Tenu dans la transaction de
   chaque modification (update:touching:do:, add:, remove:) : seules les tâches des nœuds touchés
   sont recalculées, l'entrée n'est réécrite que si elle change. L'agenda le lit sans charger les
   plans"
  taskIndex [
    (db includesKey: #tasks) ifFalse: [
      db inTransaction
        ifTrue: [db at: #tasks put: PersistentDictionary new]
        ifFalse: [db transaction: [db at: #tasks put: PersistentDictionary new]]].
    ^db at: #tasks
  ]
  PlanBase class >> rowOf: aTask workflow: aWorkflow [
    | st d |
    st := aTask rawState ifNil: [aWorkflow initialState].
    d := aTask due.
    ^{aTask rawId. aTask title. st. aWorkflow isDone: st. (d isKindOf: Date) ifTrue: [d days] ifFalse: [nil]. aTask priority. aTask tags asArray}
  ]
  "lignes de l'index d'un plan (#() s'il n'y en a pas)"
  indexRowsOf: aNumber [
    | t |
    t := self taskIndex at: aNumber ifAbsent: [nil].
    t isNil ifTrue: [^#()].
    ^(Wire decode: t) at: 3
  ]
  indexDataOf: aNumber [ | t | t := self taskIndex at: aNumber ifAbsent: [nil]. ^t isNil ifTrue: [nil] ifFalse: [Wire decode: t] ]
  writeIndexOf: aNumber title: aTitle rows: rows [
    | sorted bytes old |
    sorted := rows asArray sort: [:x :y | (x at: 1) <= (y at: 1)]; yourself.
    bytes := Wire encode: {1. aTitle. sorted}.
    old := self taskIndex at: aNumber ifAbsent: [nil].
    old = bytes ifFalse: [self taskIndex at: aNumber put: bytes]
  ]
  "index d'un plan mis à jour (dans une transaction) ; nodes : nil ou le plan = tout le plan"
  reindex: anOutline number: aNumber [ ^self reindex: anOutline number: aNumber touching: nil ]
  reindex: anOutline number: aNumber touching: nodes [
    | wf rows data |
    wf := anOutline workflow.
    data := self indexDataOf: aNumber.
    (nodes isNil or: [data isNil or: [(nodes includes: anOutline) or: [(data at: 2) ~= anOutline title]]]) ifTrue: [
      ^self writeIndexOf: aNumber title: anOutline title rows: (anOutline tasks collect: [:t | PlanBase rowOf: t workflow: wf])].
    rows := Dictionary new.
    (data at: 3) do: [:r | rows at: (r at: 1) put: r].
    nodes do: [:n |
      n outline == anOutline
        ifTrue: [n allDo: [:x | x isTask ifTrue: [rows at: x rawId put: (PlanBase rowOf: x workflow: wf)]]]
        ifFalse: [n allDo: [:x | (x isTask and: [x rawId notNil]) ifTrue: [rows removeKey: x rawId ifAbsent: [nil]]]]].
    self writeIndexOf: aNumber title: anOutline title rows: rows values
  ]
  removeIndexOf: aNumber [ self taskIndex removeKey: aNumber ifAbsent: [nil] ]
  "refait tout l'index (une transaction) ; rend le nombre de tâches"
  reindex [
    db transaction: [
      db at: #tasks put: PersistentDictionary new.
      self outlineTable keysAndValuesDo: [:k :o | self reindex: o number: k]].
    ^self taskEntries size
  ]
  "écarts entre l'index et les plans (vide : à jour)"
  verifyIndex [
    | r |
    r := OrderedCollection new.
    self outlineTable keysAndValuesDo: [:k :o | | wf expected data have |
      wf := o workflow.
      expected := Dictionary new.
      o tasks do: [:t | expected at: t rawId put: (PlanBase rowOf: t workflow: wf)].
      data := self indexDataOf: k.
      data isNil ifTrue: [expected isEmpty ifFalse: [r add: 'plan sans index : ' , o title]] ifFalse: [
        (data at: 2) = o title ifFalse: [r add: 'titre périmé : ' , o title].
        have := Dictionary new.
        (data at: 3) do: [:x | have at: (x at: 1) put: x].
        expected keysAndValuesDo: [:id :x | | h |
          h := have at: id ifAbsent: [nil].
          h isNil ifTrue: [r add: 'absente de l''index : ' , (x at: 2)] ifFalse: [h = x ifFalse: [r add: 'périmée : ' , (x at: 2)]]].
        have keysAndValuesDo: [:id :x | (expected includesKey: id) ifFalse: [r add: 'en trop : ' , (x at: 2)]]]].
    self taskIndex keysAndValuesDo: [:k :v | (self outlineTable includesKey: k) ifFalse: [r add: 'index d''un plan absent : ' , k printString]].
    ^r
  ]
  "entrées de l'index (objets ordinaires, hors de la base : PlanTaskEntry), de tous les plans ou d'un"
  taskEntries [
    | r |
    r := OrderedCollection new.
    self taskIndex keysAndValuesDo: [:k :v | r addAll: (self entriesFrom: (Wire decode: v) number: k)].
    ^r
  ]
  taskEntriesOf: aNumber [ | d | d := self indexDataOf: aNumber. ^d isNil ifTrue: [#()] ifFalse: [self entriesFrom: d number: aNumber] ]
  entriesFrom: data number: aNumber [ ^(data at: 3) collect: [:row | PlanTaskEntry row: row number: aNumber planTitle: (data at: 2)] ]
  "tâche (nœud) d'une entrée de l'index (nil si elle n'existe plus)"
  taskOf: anEntry [
    | o |
    o := self loadedOutlineAt: anEntry number.
    ^o isNil ifTrue: [nil] ifFalse: [o nodeWithId: anEntry id]
  ]

  "--- avis des modifications (étape 6) : chaque commit de la base (outil, agenda, code
   quelconque) est annoncé aux abonnés, sauf à celui qui l'a fait (origine : PlanBase origin:do:) ;
   un abonné qui est une application qui tourne reçoit l'avis par sa file (post:), dans son
   processus ; sinon tout de suite"
  subscribers [ ^subscribers ifNil: [subscribers := OrderedCollection new] ]
  "abonne anOwner (l'outil, ou nil) : aBlock value: n° du commit ; rend l'abonnement"
  subscribe: anOwner do: aBlock [
    | s |
    self checkOpen.
    listener isNil ifTrue: [listener := db onCommit: [:n :session | self committed: n]].
    s := PlanSubscription owner: anOwner block: aBlock.
    self subscribers add: s.
    ^s
  ]
  unsubscribe: aSubscription [ subscribers isNil ifFalse: [subscribers remove: aSubscription ifAbsent: [nil]] ]
  committed: n [
    | origin |
    origin := PlanBase origin.
    self subscribers copy do: [:s | s owner == origin ifFalse: [s deliver: n]]
  ]
  "origine des modifications faites par aBlock dans ce processus (elle ne reçoit pas leurs avis)"
  PlanBase class >> origin: anObject do: aBlock [
    | env old |
    env := Processor activeProcess environment.
    old := env at: #planOrigin ifAbsent: [nil].
    env at: #planOrigin put: anObject.
    ^aBlock ensure: [env at: #planOrigin put: old]
  ]
  PlanBase class >> origin [ ^Processor activeProcess environment at: #planOrigin ifAbsent: [nil] ]

  "adresse d'un nœud pour un lien entre plans : plan://base/numéro#identifiant"
  addressOf: aNode [
    | o k |
    o := aNode outline.
    k := o isNil ifTrue: [nil] ifFalse: [self numberOf: o].
    k isNil ifTrue: [^PlanBaseError signal: 'nœud hors des plans de la base ' , self name].
    ^'plan://' , self name , '/' , k printString , '#' , aNode rawId printString
  ]
  printOn: aStream [ aStream nextPutAll: 'PlanBase('; nextPutAll: (self isOpen ifTrue: [self name ifNil: ['?']] ifFalse: ['fermée']); nextPutAll: ', '; nextPutAll: directory; nextPut: $) ]
]

"--- registre des bases nommées"
Object subclass: PlanBases [
  | path entries defaultName problems |
  Current := nil.
  PlanBases class >> current [ ^Current ifNil: [Current := self new setPath: self defaultPath] ]
  PlanBases class >> defaultPath [ ^Fs expand: '~/.st/plans/bases' ]
  "registre d'un autre fichier (tests) ; nil : celui par défaut, relu"
  PlanBases class >> path: aPath [ Current := aPath isNil ifTrue: [nil] ifFalse: [self new setPath: (Fs absolute: aPath)] ]
  "raccourcis"
  PlanBases class >> named: aName [ ^self current named: aName ]
  PlanBases class >> names [ ^self current names ]
  PlanBases class >> default [ ^self current default ]

  setPath: aPath [ path := aPath. self load ]
  path [ ^path ]
  "entrées : Associations nom -> répertoire, dans l'ordre"
  entries [ ^entries ]
  names [ ^(entries collect: [:a | a key]) asArray ]
  includes: aName [ ^entries anySatisfy: [:a | a key = aName asString] ]
  directoryOf: aName [ ^(entries detect: [:a | a key = aName asString] ifNone: [^nil]) value ]
  load [
    | t |
    entries := OrderedCollection new.
    defaultName := nil.
    problems := Dictionary new.
    (Fs exists: path) ifFalse: [^self].
    t := Fs read: path.
    t splitLines do: [:l | | i k v |
      i := l indexOf: (Character value: 9).
      i > 0 ifTrue: [
        k := l copyFrom: 1 to: i - 1. v := l copyFrom: i + 1 to: l size.
        k = '#default'
          ifTrue: [defaultName := v]
          ifFalse: [(k notEmpty and: [v notEmpty]) ifTrue: [entries add: k -> v]]]]
  ]
  save [
    | s tab nl dir |
    tab := String with: (Character value: 9). nl := String with: (Character value: 10).
    s := WriteStream on: (String new: 256).
    defaultName isNil ifFalse: [s nextPutAll: '#default'; nextPutAll: tab; nextPutAll: defaultName; nextPutAll: nl].
    entries do: [:a | s nextPutAll: a key; nextPutAll: tab; nextPutAll: a value; nextPutAll: nl].
    dir := Fs dirname: path.
    PlanBase ensureDirectory: dir.
    Fs write: path , '.tmp' with: s contents.
    Fs rename: path , '.tmp' to: path
  ]
  "base nommée (ouverte au besoin) ; PlanBaseError si le nom est inconnu ou la base indisponible
   (la raison est gardée : problemOf:)"
  named: aName [
    | d b |
    d := self directoryOf: aName.
    d isNil ifTrue: [^PlanBaseError signal: 'base de plans inconnue : ' , aName asString].
    b := [PlanBase directory: d] on: PlanBaseError do: [:e |
      problems at: aName asString put: e messageText.
      e pass].
    problems removeKey: aName asString ifAbsent: [nil].
    b name = aName asString ifFalse: [
      problems at: aName asString put: 'le répertoire contient la base ' , b name printString.
      ^PlanBaseError signal: 'le répertoire ' , d , ' contient la base ' , b name printString , ', pas ' , aName asString].
    ^b
  ]
  "raison de la dernière ouverture manquée de la base (nil : pas de problème connu)"
  problemOf: aName [ ^problems at: aName asString ifAbsent: [nil] ]
  isAvailable: aName [ ^[self named: aName. true] on: PlanBaseError do: [:e | false] ]
  "crée une base et l'inscrit (la première devient la base par défaut)"
  create: aName in: aDir [
    | n b |
    n := PlanBase checkName: aName.
    (self includes: n) ifTrue: [^PlanBaseError signal: 'une base s''appelle déjà ' , n].
    b := PlanBase create: n in: aDir.
    entries add: n -> b directory.
    defaultName isNil ifTrue: [defaultName := n].
    self save.
    ^b
  ]
  "inscrit une base existante sous son propre nom (une base déplacée remplace son ancien répertoire)"
  register: aDir [
    | b n old |
    b := PlanBase directory: aDir.
    n := b name.
    old := entries detect: [:a | a key = n] ifNone: [nil].
    old isNil
      ifTrue: [entries add: n -> b directory]
      ifFalse: [
        (old value ~= b directory and: [(Fs absolute: old value) ~= b directory and: [PlanBase isBaseDirectory: old value]])
          ifTrue: [^PlanBaseError signal: 'une autre base s''appelle déjà ' , n , ' (' , old value , ')'].
        old value: b directory].
    defaultName isNil ifTrue: [defaultName := n].
    problems removeKey: n ifAbsent: [nil].
    self save.
    ^b
  ]
  rename: oldName to: newName [
    | a n b |
    a := entries detect: [:x | x key = oldName asString] ifNone: [^PlanBaseError signal: 'base de plans inconnue : ' , oldName asString].
    n := PlanBase checkName: newName.
    n = a key ifTrue: [^self named: n].
    (self includes: n) ifTrue: [^PlanBaseError signal: 'une base s''appelle déjà ' , n].
    b := self named: oldName.
    b basicRename: n.
    entries at: (entries indexOf: a) put: n -> a value.
    defaultName = oldName asString ifTrue: [defaultName := n].
    self save.
    ^b
  ]
  "retire la base du registre (elle est fermée ; ses fichiers restent)"
  forget: aName [
    | a b |
    a := entries detect: [:x | x key = aName asString] ifNone: [^PlanBaseError signal: 'base de plans inconnue : ' , aName asString].
    b := PlanBase openBases at: a value ifAbsent: [nil].
    b isNil ifFalse: [b close].
    entries remove: a.
    defaultName = a key ifTrue: [defaultName := entries isEmpty ifTrue: [nil] ifFalse: [entries first key]].
    self save.
    ^a value
  ]
  defaultName [ ^defaultName ]
  default [ ^defaultName isNil ifTrue: [nil] ifFalse: [self named: defaultName] ]
  default: aName [
    (self includes: aName) ifFalse: [^PlanBaseError signal: 'base de plans inconnue : ' , aName asString].
    defaultName := aName asString.
    self save
  ]
  "bases disponibles (ouvertes au besoin ; les autres sont sautées, leur raison : problemOf:)"
  available [
    | r |
    r := OrderedCollection new.
    entries do: [:a | | b |
      b := [self named: a key] on: PlanBaseError do: [:e | nil].
      b isNil ifFalse: [r add: b]].
    ^r
  ]
  "ferme toutes les bases ouvertes (fin de session, tests)"
  closeAll [ PlanBase openBases values do: [:b | b close] ]
  printOn: aStream [ aStream nextPutAll: 'PlanBases('; print: entries size; nextPutAll: ' bases)' ]
]

"--- liens entre plans (étape 2) : cible « plan://base/numéro#identifiant » (String ; la base est
 cherchée par son nom dans le registre) ; un lien de fichier reste un chemin"
Link class extend [
  "lien vers un nœud d'un plan rangé dans une base"
  toNode: aNode inBase: aPlanBase label: aString [ ^self label: aString target: (aPlanBase addressOf: aNode) ]
  "#(base numéro identifiant) d'une adresse plan://…, ou nil"
  parsePlanAddress: aString [
    | rest i j base num id |
    (aString isString and: [aString startsWith: 'plan://']) ifFalse: [^nil].
    rest := aString copyFrom: 8 to: aString size.
    i := rest indexOf: $/.
    j := rest indexOf: $#.
    (i > 1 and: [j > (i + 1)]) ifFalse: [^nil].
    base := rest copyFrom: 1 to: i - 1.
    num := Integer readFrom: (rest copyFrom: i + 1 to: j - 1) radix: 10.
    id := Integer readFrom: (rest copyFrom: j + 1 to: rest size) radix: 10.
    (num isNil or: [id isNil]) ifTrue: [^nil].
    ^Array with: base with: num with: id
  ]
]
Link extend [
  isPlanLink [ ^(Link parsePlanAddress: target) notNil ]
  planAddress [ ^Link parsePlanAddress: target ]
  "nœud visé par un lien entre plans (nil : base inconnue ou indisponible, plan ou nœud absent)"
  resolvePlan [
    | a b o |
    a := self planAddress.
    a isNil ifTrue: [^nil].
    b := [PlanBases named: (a at: 1)] on: PlanBaseError do: [:e | nil].
    b isNil ifTrue: [^nil].
    o := b outlineAt: (a at: 2).
    ^o isNil ifTrue: [nil] ifFalse: [o nodeWithId: (a at: 3)]
  ]
]

"--- entrée de l'index des tâches d'une base (étape 4) : objet ordinaire (hors de la base), lu
 d'une ligne de l'index ; ce que l'agenda montre et trie sans charger le plan"
Object subclass: PlanTaskEntry [
  | number id title state done due priority tags planTitle |
  PlanTaskEntry class >> row: aRow number: aNumber planTitle: aString [ ^self new setRow: aRow number: aNumber planTitle: aString ]
  setRow: r number: aNumber planTitle: aString [
    number := aNumber. planTitle := aString.
    id := r at: 1. title := r at: 2. state := r at: 3. done := r at: 4.
    due := (r at: 5) isNil ifTrue: [nil] ifFalse: [Date fromDays: (r at: 5)].
    priority := r at: 6. tags := r at: 7
  ]
  number [ ^number ]
  id [ ^id ]
  title [ ^title ]
  state [ ^state ]
  isComplete [ ^done == true ]
  isOpen [ ^self isComplete not ]
  due [ ^due ]
  priority [ ^priority ]
  tags [ ^tags ifNil: [#()] ]
  hasTag: aSymbol [ ^self tags includes: aSymbol ]
  planTitle [ ^planTitle ]
  key [ ^number * 4294967296 + id ]
  printOn: aStream [ aStream nextPutAll: 'PlanTaskEntry('; print: number; nextPut: $#; print: id; space; nextPutAll: title; nextPut: $) ]
]

"--- abonnement aux modifications d'une base de plans (étape 6)"
Object subclass: PlanSubscription [
  | owner block process pending |
  PlanSubscription class >> owner: anObject block: aBlock [ ^self new setOwner: anObject block: aBlock ]
  setOwner: anObject block: aBlock [ owner := anObject. block := aBlock. process := Processor activeProcess. pending := false ]
  owner [ ^owner ]
  "un avis venu d'un autre processus pour un abonné sans processus à lui (bureau qui ne tourne
   pas) : noté, rien n'est exécuté (ses objets sont ceux de la session de son processus)"
  isPending [ ^pending ]
  takePending [ | p | p := pending. pending := false. ^p ]
  "une application terminée ne reçoit plus rien ; qui tourne : par sa file, dans son processus ;
   sinon dans le processus de l'abonnement s'il est le processus actif"
  deliver: n [
    (owner notNil and: [(owner respondsTo: #isAppRunning) and: [owner isAppRunning not]]) ifTrue: [^self].
    (owner notNil and: [(owner respondsTo: #isAsync) and: [owner isAsync]]) ifTrue: [^owner post: [block value: n]].
    process == Processor activeProcess ifTrue: [^block value: n].
    pending := true
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Agenda Array Character Date Dictionary Error Fs Integer Link Object ObjectDB OrderedCollection
  Outline OutlineSandbox PersistentDictionary Processor String Wire WriteStream"
