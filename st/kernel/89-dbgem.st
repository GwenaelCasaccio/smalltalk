"Base objet serveur, étape 3 (#287) : les gems de GemStone, des sessions qui exécutent le code à
 côté des données, chacune dans une VM enfant, clientes du coordinateur des commits (DbStone,
 89-dbstone.st).

 Une gem (DbGem, dans la VM enfant) tient une base cliente (ObjectDB connect:) et un processus de
 travail qui garde sa session : les objets chargés par une requête restent chargés pour les
 suivantes (une nouvelle transaction ne relit que ce que les autres ont validé depuis). Les
 requêtes (source d'un bloc [:db | …], évalué dans une transaction recommencée en cas de conflit)
 lui arrivent par evaluate: et sont faites une à la fois, dans l'ordre.

 Le groupe (DbGemPool, chez l'hôte) prépare d'abord un modèle de gem : copie du modèle des
 conteneurs (VmWorld fromTemplate), connectée, préchauffée (source d'un bloc [:db | …] qui lit ce
 qu'il faut garder en mémoire), puis son tas devient un segment commun (Smalltalk shareHeap,
 multicœur #226) et il est mis en pause. Chaque gem est une copie de ce modèle (cloneOf:, en copie
 à l'écriture) : les versions préchauffées, décodées une fois, sont partagées par toutes les gems
 sans copie ; une gem qui modifie un objet le reçoit dans une page privée. Une copie reprend la
 connexion de son modèle : elle se reconnecte à sa propre facette du coordinateur (reconnect:),
 offerte par l'hôte sur son lien.

 Équilibrage : une gem libre par requête (file des gems libres), attente sinon. Quotas : tas de la
 gem (celui du modèle des conteneurs) et délai par requête (timeoutMs: ; une gem qui le dépasse est
 détruite et remplacée)."
Object subclass: DbGem [
  | db worker requests number |
  "la gem de cette VM (une par VM)"
  Current := nil.
  "essais d'une requête en conflit"
  Retries := 30.
  DbGem class >> sharedVariables [ ^#(#Current) ]
  "--- dans la VM de la gem"
  "base cliente du coordinateur offert par le parent ; processus de travail ; dernier commit"
  DbGem class >> connect [ Current := self new setDb: (ObjectDB connect: Vat parent). ^Current db lastCommit ]
  DbGem class >> current [ ^Current ]
  "copie d'un modèle, numéro n : sa propre facette (le parent l'offre sur le lien de la copie)"
  DbGem class >> reconnect: n [ ^Current reconnect: n ]
  DbGem class >> run: aString [ ^Current run: aString ]
  DbGem class >> read: aString [ ^Current read: aString ]
  DbGem class >> inWorker: aBlock [ ^Current inWorker: aBlock ]
  setDb: aDb [
    db := aDb.
    number := 0.
    requests := SharedQueue new.
    worker := [[true] whileTrue: [requests next value]] newProcess.
    worker name: 'gem'.
    worker resume
  ]
  reconnect: n [ number := n. db reconnect: Vat parent. ^db lastCommit ]
  db [ ^db ]
  number [ ^number ]
  "aBlock value: base, dans le processus de travail (sa session) ; sa valeur, ou l'erreur signalée
   ici"
  inWorker: aBlock [
    | done result error |
    done := Semaphore new.
    requests nextPut: [
      [result := aBlock value: db] on: Error do: [:e | error := e messageText asString].
      done signal].
    done wait.
    error isNil ifFalse: [^DbError signal: error].
    ^result
  ]
  "source d'un bloc [:db | …] : évalué dans une transaction (recommencée en cas de conflit)"
  run: aString [
    ^self inWorker: [:x | | block |
      "le code changé dans la base d'abord : la requête peut nommer une de ses classes (89-dbcode.st)"
      x loadCodeIfChanged.
      block := self class blockFrom: aString.
      self retrying: [block value: x]]
  ]
  "transaction recommencée en cas de conflit, après une attente qui grandit et diffère d'une gem
   à l'autre : sans elle, des gems qui se disputent un objet dans un ordre déterministe peuvent
   perdre chaque fois face à la même"
  retrying: aBlock [
    | k |
    k := 0.
    ^[db transaction: aBlock] on: CommitConflict do: [:e |
      k := k + 1.
      k >= Retries ifTrue: [e pass].
      (Delay forMilliseconds: (k min: 8) * (number \\ 5 + 1)) wait.
      e retry]
  ]
  "le même en lecture : begin, bloc, abort (rien n'est écrit)"
  read: aString [
    ^self inWorker: [:x | | block |
      x loadCodeIfChanged.
      block := self class blockFrom: aString.
      [x begin. block value: x] ensure: [x inTransaction ifTrue: [x abort]]]
  ]
  DbGem class >> blockFrom: aString [
    | b |
    b := Compiler evaluate: aString.
    (b isKindOf: BlockClosure) ifFalse: [^DbError signal: 'db: a gem request is the source of a block [:db | ...]'].
    b numArgs = 1 ifFalse: [^DbError signal: 'db: a gem request is the source of a block [:db | ...]'].
    ^b
  ]
  "tas posé en segment commun : les copies partagent ce qui est chargé (modèle de gem)"
  DbGem class >> share [ Smalltalk shareHeap. ^true ]
]

"côté hôte : le groupe des gems d'un coordinateur"
Object subclass: DbGemPool [
  | stone template gems free lock warm timeoutMs served made |
  DbGemPool class >> on: aStone size: n [ ^self on: aStone size: n warm: nil ]
  "warm : nil ou la source d'un bloc [:db | …] évalué une fois dans le modèle (ce qu'il charge est
   partagé par les gems)"
  DbGemPool class >> on: aStone size: n warm: aString [ ^self new setStone: aStone warm: aString size: n ]
  setStone: aStone warm: aString size: n [
    stone := aStone.
    warm := aString.
    lock := Semaphore forMutualExclusion.
    free := SharedQueue new.
    gems := OrderedCollection new.
    served := 0.
    made := 0.
    template := VmWorld fromTemplate.
    template offer: stone access.
    template evaluate: 'DbGem connect'.
    warm isNil ifFalse: [template evaluate: 'DbGem read: ' , warm quotedLiteral].
    template evaluate: 'DbGem share'.
    template pause.
    n timesRepeat: [self addGem]
  ]
  "une gem de plus (copie du modèle, connectée sous sa propre facette)"
  addGem [
    | g |
    g := template class cloneOf: template.
    g offer: stone access.
    g evaluate: 'DbGem reconnect: ' , (lock critical: [made := made + 1]) printString.
    lock critical: [gems add: g].
    free nextPut: g.
    ^g
  ]
  size [ ^lock critical: [gems size] ]
  gems [ ^lock critical: [gems copy] ]
  template [ ^template ]
  served [ ^served ]
  "délai par requête (nil : aucun) ; une gem qui le dépasse est détruite et remplacée"
  timeoutMs: n [ timeoutMs := n ]
  "source d'un bloc [:db | …], évalué dans une transaction d'une gem libre (recommencée en cas de
   conflit) : sa valeur, copiée (Wire) ; une erreur de la gem : WorldError"
  run: aString [ ^self request: 'DbGem run: ' , aString quotedLiteral ]
  "le même sans rien écrire"
  read: aString [ ^self request: 'DbGem read: ' , aString quotedLiteral ]
  request: aString [
    | g ok r |
    g := free next.
    ok := false.
    ^[r := g evaluate: aString timeoutMs: timeoutMs. ok := true. served := served + 1. r]
      ensure: [ok | g isAlive ifTrue: [free nextPut: g] ifFalse: [self replace: g]]
  ]
  replace: aGem [
    lock critical: [gems remove: aGem ifAbsent: [nil]].
    [aGem kill] on: Error do: [:e | nil].
    self addGem
  ]
  "facette des clients légers (bureau, shell, pair d'un nœud) : run: et read: rendent une
   promesse, le travail se fait dans un processus à part"
  access [ ^DbGemAccess on: self ]
  "service d'un nœud (Node service: [:peer | pool serviceFor: peer])"
  serviceFor: aPeer [ ^self access ]
  close [
    lock critical: [gems do: [:g | [g kill] on: Error do: [:e | nil]]. gems := OrderedCollection new].
    [template kill] on: Error do: [:e | nil]
  ]
  printOn: aStream [ aStream nextPutAll: 'a DbGemPool('; print: self size; nextPutAll: ' gems)' ]
]

"seul protocole donné aux clients : le groupe lui-même (gems, modèle, coordinateur) ne sort pas"
Object subclass: DbGemAccess [
  | pool |
  DbGemAccess class >> on: aPool [ ^self new setPool: aPool ]
  setPool: aPool [ pool := aPool ]
  run: aString [ self check: aString. ^self later: [pool run: aString] ]
  read: aString [ self check: aString. ^self later: [pool read: aString] ]
  check: aString [ aString isString ifFalse: [^DbError signal: 'db: a gem request is a string'] ]
  later: aBlock [
    | r |
    r := PromiseResolver new.
    [[r resolve: aBlock value] on: Error do: [:e | r break: e]] fork.
    ^r promise
  ]
  printOn: aStream [ aStream nextPutAll: 'a DbGemAccess' ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: BlockClosure Compiler DbError Error Object ObjectDB OrderedCollection Semaphore SharedQueue
  Smalltalk Vat VmWorld CommitConflict Delay PromiseResolver"
