"Base objet serveur, étape 2 (#286) : coordinateur des commits (DbStone). Le scénario de
 66-db-multi (deux processus sur une base) avec deux clients du coordinateur : mêmes résultats ;
 puis un processus en mode fichiers sur la même base, les avis de commit, l'ordre des baux et leur
 expiration, les requêtes forgées, le coordinateur tué en plein commit (aucun commit acquitté
 perdu, fin déchirée coupée, sessions reconnectées), et un client par le réseau (nœuds, MemNet)."
Object subclass: DbItem [ | n | n [ ^n ] n: x [ n := x ] ]
Object subclass: DbOther [ | label | label [ ^label ] label: s [ label := s ] ]
Object subclass: DbThird [ | v | v [ ^v ] v: x [ v := x ] ]
Object subclass: DbSeen [ | commits | dbCommitted: n [ (commits ifNil: [commits := OrderedCollection new]) add: n ] commits [ ^commits ] ]

Eval [
  | stone a b c r va vb oa ob f acc acc2 g t done seen stone2 alpha beta p d e q waitFor dbs boxes |
  Processor timeSlice: 0.
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 200]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  stone := DbStone on: '/stone'.
  a := ObjectDB connect: stone access.
  a isRemote printNl.
  a transaction: [a at: #count put: 0. a at: #items put: OrderedCollection new. a at: #boxA put: OrderedCollection new. a at: #boxB put: OrderedCollection new].
  b := ObjectDB connect: stone access.
  (a == b) printNl.
  {b lastCommit. b at: #count} printNl.

  "--- comme 66-db-multi : un commit de l'un est vu par l'autre au begin suivant"
  a transaction: [a at: #count put: 5].
  {b at: #count. b lastCommit} printNl.
  b begin.
  {b at: #count. b lastCommit} printNl.
  b abort.

  "--- conflit : vérifié sous le bail, commits rattrapés"
  a begin. b begin.
  a at: #count put: (a at: #count) + 1.
  b at: #count put: (b at: #count) + 10.
  a commit printNl.
  r := [b commit] on: CommitConflict do: [:x | x messageText].
  r printNl.
  b abort.
  (b transactionRetrying: [b at: #count put: (b at: #count) + 10]) printNl.
  a begin. (a at: #count) printNl. a abort.

  "--- nouveaux objets créés en même temps : oids sans collision"
  a begin. b begin.
  (a at: #boxA) add: (DbItem new n: 1; yourself).
  (b at: #boxB) add: (DbItem new n: 2; yourself).
  {b commit. a commit} printNl.
  oa := a oidOf: (a at: #boxA) first.
  ob := b oidOf: (b at: #boxB) first.
  (oa = ob) printNl.
  c := ObjectDB read: '/stone'.
  {(c at: #boxA) first n. (c at: #boxB) first n. (c oidOf: (c at: #boxA) first) = oa. (c oidOf: (c at: #boxB) first) = ob} printNl.
  c close.

  "--- formes nouvelles créées en même temps sous le même numéro : la locale est renumérotée"
  a begin. b begin.
  va := a schema infoFor: DbOther.
  vb := b schema infoFor: DbThird.
  (va id = vb id) printNl.
  (a at: #boxA) add: (DbOther new label: 'de a'; yourself).
  (b at: #boxB) add: 99; add: (Array with: (DbThird new v: 'de b'; yourself)); add: (DbOther new label: 'aussi'; yourself).
  a commit printNl.
  b commit printNl.
  {va id = vb id. (b schema infoAt: va id) className. vb id > va id} printNl.
  c := ObjectDB read: '/stone'.
  {(c at: #boxA) last label. ((c at: #boxB) at: 2). ((c at: #boxB) at: 3) first v. ((c at: #boxB) at: 4) label} printNl.
  ((c schema infos collect: [:i | i id]) asArray = (1 to: c schema size) asArray) printNl.
  c close.

  "--- objets chargés par le coordinateur (stubs) dans un client neuf"
  c := ObjectDB connect: stone access.
  {(c at: #boxA) first n. (c at: #boxB) last label. c lastCommit} printNl.
  c close.

  "--- un processus en mode fichiers écrit la même base : vu des clients, et l'inverse"
  f := ObjectDB openUnshared: '/stone'.
  (f transaction: [f at: #count put: 50]) printNl.
  a begin. (a at: #count) printNl. a abort.
  a transaction: [a at: #count put: 51].
  f begin. (f at: #count) printNl. f abort.
  f close.

  "--- avis de commit"
  seen := DbSeen new.
  b subscribe: seen.
  a transaction: [a at: #count put: 52].
  seen commits printNl.

  "--- les baux sont accordés dans l'ordre des demandes ; un bail non rendu expire"
  acc := stone access. acc2 := stone access.
  g := acc acquire.
  (g at: 1) isInteger printNl.
  done := OrderedCollection new.
  [a transaction: [a at: #count put: 60]. done add: #a] fork.
  [b transaction: [(b at: #items) add: 7]. done add: #b] fork.
  Processor yield.
  done printNl.
  acc release: (g at: 1).
  (waitFor value: [done size = 2]) printNl.
  done asArray printNl.
  stone leaseMs: 300.
  g := acc acquire.
  t := Delay clock.
  a transaction: [a at: #count put: 61].
  ((Delay clock - t) // 1000 >= 300) printNl.
  ([acc append: (g at: 1) frame: 'x'] on: DbError do: [:x | x messageText]) printNl.
  stone leaseMs: 30000.

  "--- requêtes forgées : DbError, rien d'écrit"
  g := acc acquire.
  ([acc append: (g at: 1) frame: 'pas une trame'] on: DbError do: [:x | x messageText]) printNl.
  d := DbFrame new. d commit: 0; time: 0. d addOid: 1 prev: 3 bytes: 'x'.
  (acc append: (g at: 1) frame: d payload key) printNl.
  d := DbFrame new. d commit: 0; time: 0. d addOid: (2 raisedTo: 62) prev: 0 bytes: 'x'.
  ([acc append: (g at: 1) frame: d payload key] on: DbError do: [:x | x messageText]) printNl.
  d := DbFrame new. d commit: 0; time: 0. d infos: {DbClassInfo id: 1 className: 'Faux' fieldNames: #('x') format: 0}. d addOid: 9999 prev: 0 bytes: 'x'.
  ([acc append: (g at: 1) frame: d payload key] on: DbError do: [:x | x messageText]) printNl.
  ([acc append: (g at: 1) + 1 frame: 'x'] on: DbError do: [:x | x messageText]) printNl.
  ([acc bytesAt: {99. 0. 10}] on: DbError do: [:x | x messageText]) printNl.
  ([acc bytesAt: {1. 0. -1}] on: DbError do: [:x | x messageText]) printNl.
  ([acc framesAfter: 10000 floor: 0] on: DbError do: [:x | x messageText]) printNl.
  acc release: (g at: 1).
  acc detach. acc2 detach.
  ([acc acquire] on: DbError do: [:x | x messageText]) printNl.
  {a lastCommit. stone database lastCommit} printNl.

  "--- coordinateur tué en plein commit : b tient le bail, a attend ; a échoue proprement"
  a transaction: [a at: #count put: 70].
  r := a lastCommit.
  acc := stone access.
  g := acc acquire.
  e := nil.
  [e := [a transaction: [a at: #count put: 71]. #valide] on: DbError do: [:x | x messageText]] fork.
  Processor yield.
  stone kill.
  (waitFor value: [e notNil]) printNl.
  e printNl.
  a inTransaction printNl.
  "auteur mort au milieu d'une trame (le système a rendu ses verrous)"
  Fs append: '/stone/log-000001' with: 'ODBC' , (String new: 10 withAll: (Character value: 7)).
  stone2 := DbStone on: '/stone'.
  (stone2 database lastCommit = r) printNl.
  a reconnect: stone2 access.
  b reconnect: stone2 access.
  b begin. (b at: #count) printNl. b abort.
  a transaction: [a at: #count put: 72].
  (a lastCommit = (r + 1)) printNl.
  b begin. (b at: #count) printNl. b abort.
  ((ObjectDB read: '/stone') at: #count) printNl.
  "un coordinateur qui a perdu des commits est refusé"
  ([a reconnect: (DbStone on: '/autre') access] on: DbError do: [:x | x messageText]) printNl.
  a close. b close.

  "--- par le réseau : le coordinateur est le service d'un nœud ; un pair qui tombe perd son bail"
  beta := Node named: 'beta'.
  beta service: [:peer | stone2 serviceFor: peer].
  beta listenOn: 47530.
  alpha := Node named: 'alpha'.
  p := alpha connect: 'localhost:47530'.
  q := ObjectDB connect: p root.
  q isRemote printNl.
  q begin. {q at: #count. (q at: #boxA) first n. (q at: #boxB) last label} printNl. q abort.
  q transaction: [q at: #count put: 80. (q at: #boxA) add: (DbItem new n: 3; yourself)].
  c := ObjectDB read: '/stone'.
  {c at: #count. (c at: #boxA) last n} printNl.
  c close.
  q transaction: [q at: #count put: (q at: #count) + 1].
  r := q lastCommit.
  (r = stone2 database lastCommit) printNl.
  "le pair prend le bail et tombe : le bail revient au suivant"
  g := p root acquire wait.
  p close.
  a := ObjectDB connect: stone2 access.
  a transaction: [a at: #count put: 90].
  (a lastCommit = (r + 1)) printNl.
  ([q transaction: [q at: #count put: 91]] on: DbError do: [:x | x messageText]) printNl.
  a close. stone2 close.
  alpha close. beta close.

  "--- quatre clients, points de reprise et oubli des versions fréquents (coordinateur et clients) :
   chaque client écrit sa boîte, puis tous la racine ; aucune version perdue"
  ObjectDB checkpointEvery: 5.
  stone := DbStone on: '/stone3'.
  dbs := (1 to: 4) collect: [:i | ObjectDB connect: stone access].
  boxes := (1 to: 4) collect: [:i | | x | x := dbs at: i. x transaction: [x at: i put: (DbItem new n: 0; yourself)]. x at: i].
  1 to: 30 do: [:k |
    1 to: 4 do: [:i | | x | x := dbs at: i.
      x transaction: [(boxes at: i) n: k].
      x transactionRetrying: [x at: #sum put: (x at: #sum ifAbsent: [0]) + 1]]].
  c := ObjectDB read: '/stone3'.
  {(1 to: 4) collect: [:i | (c at: i) n]. c at: #sum} printNl.
  c close.
  (dbs collect: [:x | x begin. (x at: 3) n + (x at: #sum)]) printNl.
  dbs do: [:x | x abort. x close].
  stone close.
  ObjectDB checkpointEvery: 100
]
