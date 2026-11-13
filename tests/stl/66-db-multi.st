"Base objet, étape 8 : plusieurs processus st sur une base (simulés par deux instances privées,
 chacune avec son journal et ses verrous : comme deux processus Unix)"
Object subclass: DbItem [ | n | n [ ^n ] n: x [ n := x ] ]
Object subclass: DbOther [ | label | label [ ^label ] label: s [ label := s ] ]
Object subclass: DbThird [ | v | v [ ^v ] v: x [ v := x ] ]

Eval [
  | a b c r va vb oa ob items |
  a := ObjectDB openUnshared: '/multi'.
  a transaction: [a at: #count put: 0. a at: #items put: OrderedCollection new. a at: #boxA put: OrderedCollection new. a at: #boxB put: OrderedCollection new].
  b := ObjectDB openUnshared: '/multi'.
  (a == b) printNl.
  {b lastCommit. b at: #count} printNl.

  "--- un commit de l'un est vu par l'autre au begin suivant (rattrapage du journal)"
  a transaction: [a at: #count put: 5].
  {b at: #count. b lastCommit} printNl.
  b begin.
  {b at: #count. b lastCommit} printNl.
  b abort.

  "--- conflit entre processus : vérifié sous le verrou, journal rattrapé"
  a begin. b begin.
  a at: #count put: (a at: #count) + 1.
  b at: #count put: (b at: #count) + 10.
  a commit printNl.
  r := [b commit] on: CommitConflict do: [:e | e messageText].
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
  c := ObjectDB read: '/multi'.
  {(c at: #boxA) first n. (c at: #boxB) first n. (c oidOf: (c at: #boxA) first) = oa. (c oidOf: (c at: #boxB) first) = ob} printNl.

  "--- formes nouvelles créées en même temps sous le même numéro : la locale est renumérotée"
  a begin. b begin.
  "(une forme naît hors commit quand une classe change, par exemple : ici, à la main)"
  va := a schema infoFor: DbOther.
  vb := b schema infoFor: DbThird.
  (va id = vb id) printNl.
  (a at: #boxA) add: (DbOther new label: 'de a'; yourself).
  (b at: #boxB) add: 99; add: (Array with: (DbThird new v: 'de b'; yourself)); add: (DbOther new label: 'aussi'; yourself).
  a commit printNl.
  b commit printNl.
  {va id = vb id. (b schema infoAt: va id) className. vb id > va id} printNl.
  c := ObjectDB read: '/multi'.
  {(c at: #boxA) last label. ((c at: #boxB) at: 2). ((c at: #boxB) at: 3) first v. ((c at: #boxB) at: 4) label} printNl.
  ((c schema infos collect: [:i | i id]) asArray = (1 to: c schema size) asArray) printNl.

  "--- un auteur mort au milieu d'une trame : les lecteurs s'arrêtent avant, l'écrivain suivant la coupe"
  Fs append: '/multi/log-000001' with: 'ODBC' , (String new: 10 withAll: (Character value: 7)).
  b begin. (b at: #count) printNl. b abort.
  (a transaction: [a at: #count put: 100]) printNl.
  b begin. (b at: #count) printNl. b abort.
  ((ObjectDB read: '/multi') at: #count) printNl.

  "--- la reprise à l'ouverture se fait sous le verrou : refusée tant qu'un autre écrit"
  r := Fs tryLock: '/multi/lock' exclusive: true.
  ([DbLog open: '/multi'. #ouvert] on: FileError do: [:e | e code]) printNl.
  r release.
  (DbLog open: '/multi') lastCommit printNl
]
