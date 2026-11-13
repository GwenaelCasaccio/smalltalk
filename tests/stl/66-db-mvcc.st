"Base objet, étape 7 : sessions par processus, transactions, instantanés, conflits"
Object subclass: DbAccount [
  | owner balance |
  owner [ ^owner ] owner: s [ owner := s ]
  balance [ ^balance ] balance: n [ balance := n ]
]

"processus durable (sa session reste la même) : exécute les blocs qu'on lui envoie"
Object subclass: DbWorker [
  | inbox outbox |
  start [
    inbox := SharedQueue new. outbox := SharedQueue new.
    [[true] whileTrue: [| b |
      b := inbox next.
      outbox nextPut: ([b value] on: Error do: [:e | e class name , ' : ' , e messageText])]] fork
  ]
  do: aBlock [ inbox nextPut: aBlock. ^outbox next ]
]

Eval [
  | db a b p1 p2 r shared child ok d |
  db := ObjectDB open: '/mvcc'.
  db transaction: [
    db at: #a put: (DbAccount new owner: 'a'; balance: 100; yourself).
    db at: #b put: (DbAccount new owner: 'b'; balance: 100; yourself).
    db at: #index put: IdentityDictionary new].
  p1 := DbWorker new start.
  p2 := DbWorker new start.

  "--- chaque processus a sa session, ses copies"
  (p1 do: [db session == db session]) printNl.
  ((p1 do: [db session]) == (p2 do: [db session])) printNl.
  ((p1 do: [db at: #a]) == (p2 do: [db at: #a])) printNl.
  {p1 do: [(db at: #a) balance]. p2 do: [(db at: #a) balance]} printNl.

  "--- instantané : hors transaction, l'état ne bouge pas ; begin rafraîchit"
  (p1 do: [db transaction: [(db at: #a) balance: 150]]) printNl.
  (p2 do: [(db at: #a) balance]) printNl.
  (p2 do: [db begin. (db at: #a) balance]) printNl.
  p2 do: [db abort].
  "refresh hors transaction"
  (p1 do: [db transaction: [(db at: #a) balance: 160]. #ok]) printNl.
  (p2 do: [db refresh. (db at: #a) balance]) printNl.

  "--- conflit : le premier qui valide gagne"
  p1 do: [db begin. (db at: #a) balance: 1].
  p2 do: [db begin. (db at: #a) balance: 2].
  (p1 do: [db commit]) printNl.
  (p2 do: [db commit]) printNl.
  (p2 do: [db inTransaction]) printNl.
  (p2 do: [| oids | oids := [db commit] on: CommitConflict do: [:e | e oids]. db abort. oids = {db oidOf: (db at: #a)}]) printNl.
  (p2 do: [(db at: #a) balance]) printNl.
  "nouvel essai : transactionRetrying: recommence sur l'état à jour"
  p1 do: [db begin. (db at: #a) balance: 10].
  r := p2 do: [| n |
    n := 0.
    db transactionRetrying: [
      n := n + 1.
      (db at: #a) balance: (db at: #a) balance + 5.
      "le premier essai voit p1 valider avant lui"
      n = 1 ifTrue: [p1 do: [db commit]]].
    n].
  {r. p2 do: [(db at: #a) balance]. p1 do: [db begin. (db at: #a) balance]} printNl.
  p1 do: [db abort].

  "--- objets différents : pas de conflit"
  p1 do: [db begin. (db at: #a) balance: 300].
  p2 do: [db begin. (db at: #b) balance: 400].
  {p1 do: [db commit]. p2 do: [db commit]} printNl.
  {p1 do: [db begin. (db at: #b) balance]. p2 do: [db begin. (db at: #a) balance]} printNl.
  p1 do: [db abort]. p2 do: [db abort].

  "--- write skew : chacun lit les deux comptes, écrit l'autre ; touch: l'empêche"
  p1 do: [db begin]. p2 do: [db begin].
  p1 do: [(db at: #a) balance: (db at: #b) balance + 1].
  p2 do: [(db at: #b) balance: (db at: #a) balance + 1].
  r := {p1 do: [db commit]. p2 do: [db commit]}.
  "les deux passent : chacun a lu l'ancienne valeur de l'autre compte"
  {r. p1 do: [db begin. {(db at: #a) balance. (db at: #b) balance}]} printNl.
  p1 do: [db abort].
  p1 do: [db begin. db touch: (db at: #b). (db at: #a) balance: 0].
  p2 do: [db begin. db touch: (db at: #a). (db at: #b) balance: 0].
  (p1 do: [db commit]) printNl.
  (p2 do: [db commit]) printNl.
  p2 do: [db abort].
  ([db touch: (db at: #a)] on: DbError do: [:e | e messageText]) printNl.

  "--- écrire dans l'objet de la session d'un autre processus : refusé, l'objet reprend son état"
  shared := p1 do: [db at: #a].
  r := p2 do: [db begin. shared balance: -1. #ecrit].
  r printNl.
  p2 do: [db abort].
  (p1 do: [shared balance]) printNl.
  "ranger un objet d'une autre session : refusé au commit"
  r := p2 do: [db begin. db at: #autre put: shared. [db commit] ensure: [db abort]].
  r printNl.
  "hors transaction, même dans son propre processus"
  (p1 do: [shared balance: -2. #ecrit]) printNl.
  (p1 do: [shared balance]) printNl.

  "--- lecture paresseuse à l'instantané de la session"
  ObjectDB faultBatch: 1.
  p2 do: [db closeSession. db session. #ok].
  p1 do: [db transaction: [(db at: #b) balance: 999]].
  (p2 do: [(db at: #b) balance]) printNl.
  (p2 do: [db begin. (db at: #b) balance]) printNl.
  p2 do: [db abort].
  ObjectDB faultBatch: 64.

  "--- dictionnaire par identité modifié par une autre session : rangé de nouveau au rafraîchissement"
  p1 do: [db transaction: [(db at: #index) at: (db at: #a) put: #compteA; at: (db at: #b) put: #compteB]].
  r := p2 do: [db begin. {(db at: #index) at: (db at: #a) ifAbsent: [#absent]. (db at: #index) at: (db at: #b) ifAbsent: [#absent]. db changedObjects size}].
  r printNl.
  p2 do: [db abort].

  "--- un processus créé ne partage pas la session de son créateur"
  r := p1 do: [| sem s |
    sem := Semaphore new.
    [s := db session. sem signal] fork.
    sem wait.
    s == db session].
  r printNl.

  "--- erreurs"
  ([db commit] on: DbError do: [:e | e messageText]) printNl.
  db begin.
  ([db begin] on: DbError do: [:e | e messageText]) printNl.
  ([db refresh] on: DbError do: [:e | e messageText]) printNl.
  db abort.
  ok := (ObjectDB read: '/mvcc') at: #a.
  {ok balance. (ObjectDB read: '/mvcc') lastCommit = db lastCommit} printNl
]
