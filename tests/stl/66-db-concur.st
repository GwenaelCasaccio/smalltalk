"Base objet serveur, étape 4 (#288) : concurrence. Objets à conflits réduits (fusionnés au lieu
 d'entrer en conflit), verrous (attente, délai, interblocage, commit refusé), notifications et
 signaux entre sessions ; en base locale, puis par le coordinateur avec des gems."
Object subclass: CcItem [ | n | n [ ^n ] n: x [ n := x ] ]

"deux processus (deux sessions) entrelacés : a fait ses étapes, b les siennes entre la première
 et la seconde de a"
Object subclass: Cc [
  Cc class >> fork: aBlock [
    | s r |
    s := Semaphore new.
    [r := [aBlock value] on: Error do: [:e | e class name]. s signal] fork.
    ^[s wait. r]
  ]
  "a1 dans le processus A, puis b en entier dans B, puis a2 dans A ; rend {résultat de b. de a2}"
  Cc class >> a: a1 b: b then: a2 [
    | go back ra rb wa |
    go := Semaphore new. back := Semaphore new.
    wa := self fork: [[a1 value] on: Error do: [:e | ('a1 : ' , e messageText) displayNl]. go signal. back wait. a2 value].
    go wait.
    rb := (self fork: b) value.
    back signal.
    ra := wa value.
    ^{rb. ra}
  ]
]

Eval [
  | db r ids s1 s2 pa pb |
  Processor timeSlice: 0.
  db := ObjectDB open: '/concur'.
  db transaction: [
    db at: #c put: DbCounter new.
    db at: #q put: DbQueue new.
    db at: #d put: DbDictionary new.
    db at: #bag put: DbBag new.
    db at: #x put: (CcItem new n: 0).
    db at: #y put: (CcItem new n: 0)].
  "compteur : deux transactions qui incrémentent en même temps, aucun conflit"
  (Cc a: [db begin. (db at: #c) increment: 5]
      b: [db transaction: [(db at: #c) increment]]
      then: [db commit. db begin. r := (db at: #c) value. db abort. r]) printNl.
  "objet ordinaire : toujours en conflit"
  (Cc a: [db begin. (db at: #x) n: 1]
      b: [db transaction: [(db at: #x) n: 2]]
      then: [[db commit] on: CommitConflict do: [:e | db abort. e class name]]) printNl.
  "file : deux producteurs sans conflit ; deux consommateurs du même élément en conflit"
  (Cc a: [db begin. (db at: #q) add: 'a'; add: 'b']
      b: [db transaction: [(db at: #q) add: 'c']]
      then: [db commit. db begin. r := (db at: #q) asArray. db abort. r]) printNl.
  (Cc a: [db begin. (db at: #q) removeFirst]
      b: [db transaction: [(db at: #q) removeFirst]]
      then: [[db commit] on: CommitConflict do: [:e | db abort. e class name]]) printNl.
  db begin. (db at: #q) asArray printNl. db abort.
  "dictionnaire : clés différentes fusionnées, même clé en conflit"
  (Cc a: [db begin. (db at: #d) at: #un put: 1]
      b: [db transaction: [(db at: #d) at: #deux put: 2]]
      then: [db commit. db begin. r := (db at: #d) keys. db abort. r]) printNl.
  (Cc a: [db begin. (db at: #d) at: #un put: 10]
      b: [db transaction: [(db at: #d) at: #un put: 100]]
      then: [[db commit] on: CommitConflict do: [:e | db abort. e class name]]) printNl.
  (Cc a: [db begin. (db at: #d) removeKey: #deux]
      b: [db transaction: [(db at: #d) at: #trois put: 3]]
      then: [db commit. db begin. r := (db at: #d) printString. db abort. r]) printNl.
  "sac : retrait d'un élément encore là, puis d'un élément retiré par l'autre"
  db transaction: [(db at: #bag) add: 1; add: 2; add: 2].
  (Cc a: [db begin. (db at: #bag) remove: 2]
      b: [db transaction: [(db at: #bag) remove: 2]]
      then: [db commit. db begin. r := (db at: #bag) asArray. db abort. r]) printNl.
  (Cc a: [db begin. (db at: #bag) remove: 1]
      b: [db transaction: [(db at: #bag) remove: 1]]
      then: [[db commit] on: CommitConflict do: [:e | db abort. e class name]]) printNl.
  "abandon : les opérations notées sont oubliées (un incrément annulé n'est pas rejoué)"
  db begin. (db at: #c) increment; decrement. db abort.
  db begin. (db at: #c) increment: 1000. db abort.
  (Cc a: [db begin. (db at: #c) increment]
      b: [db transaction: [(db at: #c) increment]]
      then: [db commit. db begin. r := (db at: #c) value. db abort. r]) printNl.

  "--- verrous"
  "écriture tenue : une autre écriture attend puis échoue au délai, une lecture passe"
  (Cc a: [db begin. db writeLock: (db at: #x)]
      b: [db begin. db lockTimeoutMs: 100.
          r := {[db writeLock: (db at: #x). #ok] on: DbLockTimeout do: [:e | e class name].
                [db readLock: (db at: #x). db lockModeOf: (db at: #x)] on: DbError do: [:e | e class name].
                [db exclusiveLock: (db at: #y). db exclusiveLock: (db at: #x). #ok] on: DbLockTimeout do: [:e | e class name].
                db lockModeOf: (db at: #y)}.
          db abort. r]
      then: [r := db lockModeOf: (db at: #x). db abort. r]) printNl.
  "verrou de lecture tenu : le commit d'un autre qui écrit l'objet est refusé"
  (Cc a: [db begin. db readLock: (db at: #x)]
      b: [[db transaction: [(db at: #x) n: 7]] on: CommitConflict do: [:e | e class name]]
      then: [db commit]) printNl.
  "une demande qui attend est accordée quand le verrou est rendu (commit de celui qui le tient)"
  s1 := Semaphore new. s2 := Semaphore new.
  pa := Cc fork: [db begin. db exclusiveLock: (db at: #x). s1 signal. s2 wait. db commit. #rendu].
  s1 wait.
  pb := Cc fork: [db begin. db lockTimeoutMs: 5000. db writeLock: (db at: #x). r := db lockModeOf: (db at: #x). db abort. r].
  [db lockTable waitingCount < 1] whileTrue: [Processor yield].
  s2 signal.
  {pa value. pb value} printNl.
  "interblocage : A tient x et attend y, B tient y et demande x : refusé à B ; A obtient y quand B abandonne"
  s1 := Semaphore new. s2 := Semaphore new.
  pa := Cc fork: [db begin. db writeLock: (db at: #x). s1 signal. s2 wait. db lockTimeoutMs: 5000. db writeLock: (db at: #y). db commit. #obtenu].
  pb := Cc fork: [
    s1 wait. db begin. db writeLock: (db at: #y). s2 signal.
    [db lockTable waitingCount < 1] whileTrue: [Processor yield].
    [db lockTimeoutMs: 5000. db writeLock: (db at: #x). #ok] on: DbDeadlock do: [:e | db abort. e class name]].
  {pb value. pa value} printNl.
  db lockTable lockedCount printNl.

  "--- notifications et signaux"
  ids := Cc a: [db begin. db notifyOn: (db at: #x). db abort. db sessionId]
           b: [db transaction: [(db at: #x) n: 11]. db transaction: [(db at: #y) n: 12]. db transaction: [(db at: #x) n: 13]. db sessionId first]
           then: [| n m | n := db nextNotification waitMs: 1000. m := db nextNotification waitMs: 1000. db begin. r := {n commit. m commit - n commit. m objects size. m objects first n. db session notes size}. db abort. r].
  ids printNl.
  (Cc a: [r := db sessionId. nil]
      b: [db signal: 'bonjour' to: r. db signal: #(1 2) to: r]
      then: [| g | g := db nextSignal waitMs: 1000. {g value. g sender first. (db nextSignal waitMs: 1000) value}]) printNl.
  ([db signal: 1 to: #(0)] on: DbError do: [:e | e messageText]) printNl.
  ([db begin. [db lock: (db at: #x) mode: #big] ensure: [db abort]] on: DbError do: [:e | e messageText]) printNl.
  ([db lock: (db at: #x) mode: #read] on: DbError do: [:e | e messageText]) printNl.
  db close
]

"par le coordinateur : 8 gems sur un même compteur, verrous entre clients, notification et signaux
 entre l'hôte et une gem"
Eval [
  | stone db pool ps r gem id |
  Processor timeSlice: 0.
  VmWorld makeTemplate.
  stone := DbStone on: '/concur-stone'.
  db := ObjectDB connect: stone access.
  db transaction: [db at: #c put: DbCounter new. db at: #x put: (CcItem new n: 0)].
  pool := DbGemPool on: stone size: 8.
  "8 gems, 5 incréments chacune, sans recommencer une transaction : ni conflit ni perte"
  ps := (1 to: 8) collect: [:i | Cc fork: [(1 to: 5) collect: [:k | pool request: 'DbGem inWorker: [:db | db transaction: [(db at: #c) increment]]']]].
  r := ps collect: [:p | p value].
  (r reject: [:x | x isArray]) size printNl.
  db begin. (db at: #c) value printNl. db abort.
  "verrou de l'hôte : le commit d'une gem sur l'objet est refusé, sa demande de verrou échoue au délai"
  db begin. db writeLock: (db at: #x).
  (pool request: 'DbGem inWorker: [:db | [db transaction: [(db at: #x) n: 5]. #ok] on: CommitConflict do: [:e | e class name]]') printNl.
  (pool request: 'DbGem inWorker: [:db | db begin. db lockTimeoutMs: 100. [[db writeLock: (db at: #x). #ok] on: DbLockTimeout do: [:e | e class name]] ensure: [db abort]]') printNl.
  db commit.
  (pool request: 'DbGem inWorker: [:db | db transaction: [db writeLock: (db at: #x). (db at: #x) n: 5]. #ok]') printNl.
  stone lockTable lockedCount printNl.
  "notification : une gem s'abonne à x, l'hôte le modifie"
  gem := pool gems first.
  id := gem evaluate: 'DbGem inWorker: [:db | db begin. db notifyOn: (db at: #x). db abort. db sessionId]'.
  db transaction: [(db at: #x) n: 42].
  (gem evaluate: 'DbGem inWorker: [:db | | n | n := db nextNotification waitMs: 5000. db begin. [{n objects size. n objects first n}] ensure: [db abort]]') printNl.
  "signaux : l'hôte à la session de la gem, la gem répond à l'expéditeur"
  db sessionId size printNl.
  db signal: 'ping' to: id.
  (gem evaluate: 'DbGem inWorker: [:db | | s | s := db nextSignal waitMs: 5000. db signal: s value , ''-pong'' to: s sender. s value]') printNl.
  (db nextSignal waitMs: 5000) value printNl.
  pool close.
  db close.
  stone close
]
