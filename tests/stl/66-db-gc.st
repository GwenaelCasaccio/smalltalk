"Base objet serveur, étape 6 (#290) : GC de la base en ligne. Objets inatteignables rendus,
 objet rangé de nouveau pendant le marquage gardé, attente d'une session plus ancienne, objet rendu
 encore tenu réécrit, stub d'un objet rendu refusé, relogement sans conflit, segments rendus
 (place), rétention (commits, étiquettes), test aléatoire différentiel avec relecture et verify:,
 coordinateur."
Object subclass: GNode [
  | value next |
  GNode class >> value: v next: n [ ^self new setValue: v next: n ]
  setValue: v next: n [ value := v. next := n ]
  value [ ^value ] value: v [ value := v ] next [ ^next ] next: n [ next := n ]
]
Object subclass: G [
  "chaîne de n nœuds"
  G class >> chain: n from: v [ | c | c := nil. n to: 1 by: -1 do: [:i | c := GNode value: v + i next: c]. ^c ]
  G class >> sum: aNode [ | s c | s := 0. c := aNode. [c notNil] whileTrue: [s := s + c value. c := c next]. ^s ]
  G class >> lock: db [ ^[:aBlock | db critical: [db log writeLocked: aBlock]] ]
  "GC en deux temps, aBlock entre le marquage et le balayage"
  G class >> gc: db between: aBlock [
    | r |
    r := DbGcReport new.
    r bytesBefore: db logBytes.
    db gcMark: r locking: (self lock: db).
    aBlock value.
    db gcSweep: r locking: (self lock: db).
    ^r
  ]
  G class >> problems: path [ ^(ObjectDB verify: path) problems asArray ]
  "GC sans session ouverte dans ce processus (elle garderait son instantané), jusqu'à ce que plus
   rien ne se rende ; rend le nombre de segments rendus"
  G class >> gcAll: db [
    | n r |
    n := 0.
    [db closeSession.
     r := db collectGarbage.
     n := n + r retired size.
     r retired notEmpty or: [r moved > 0]] whileTrue.
    ^n
  ]
]

Eval [
  | db r p q s sem t2 done before stub ok rnd seed model names |
  Processor timeSlice: 0.
  db := ObjectDB open: '/gc'.
  db log segmentLimit: 4000.
  db transaction: [db at: #keep put: (G chain: 20 from: 0). db at: #drop put: (G chain: 30 from: 100)].
  db transaction: [db removeKey: #drop].
  r := db collectGarbage.
  "objets inatteignables rendus"
  {r reached > 20. r freed. r waited} printNl.
  db begin. (G sum: (db at: #keep)) printNl. db abort.
  "un second GC n'a rien à rendre"
  db collectGarbage freed printNl.

  "rangé de nouveau pendant le marquage : gardé"
  db transaction: [db at: #tmp put: (G chain: 5 from: 200)].
  db begin. p := db at: #tmp. db removeKey: #tmp. db commit.
  r := G gc: db between: [db transaction: [db at: #back put: p]].
  {r freed. r kept} printNl.
  db begin. (G sum: (db at: #back)) printNl. db abort.

  "une session d'un autre processus, d'avant le marquage : rien n'est rendu"
  db transaction: [db removeKey: #back].
  sem := Semaphore new. done := Semaphore new.
  [db begin. (db at: #keep) value. sem signal. done wait. db abort. db closeSession. sem signal] fork.
  sem wait.
  db transaction: [db at: #counter put: 0].
  r := db collectGarbage.
  {r waited. r freed} printNl.
  done signal.
  sem wait.
  r := db collectGarbage.
  {r waited. r freed} printNl.

  "rendu mais encore tenu en mémoire : réécrit quand il est rangé de nouveau"
  db transaction: [db at: #held put: (GNode value: 7 next: nil)].
  db begin. q := db at: #held. db removeKey: #held. db commit.
  db collectGarbage freed printNl.
  db transaction: [db at: #held2 put: q].
  db begin. (db at: #held2) value printNl. db abort.

  "stub d'un objet rendu : refusé"
  db transaction: [db at: #two put: (GNode value: 1 next: (GNode value: 2 next: nil))].
  db closeSession.
  ObjectDB faultBatch: 1.
  db begin. q := db at: #two. stub := q next. stub dbIsStub printNl. db removeKey: #two. db commit.
  db collectGarbage freed printNl.
  ok := [db transaction: [db at: #two put: q]. #ok] on: DbError do: [:e | e return: e class name].
  ok printNl.
  db closeSession.
  ObjectDB faultBatch: 64.

  "nettoyage du journal : de nombreux commits sur un objet, segments rendus"
  1 to: 60 do: [:i | db transaction: [(db at: #keep) value: i]].
  before := db logBytes.
  {(G gcAll: db) > 0. db logBytes < before} printNl.
  db begin. {(db at: #keep) value. G sum: (db at: #keep)} printNl. db abort.

  "relogement : une session qui a lu avant écrit sans conflit"
  1 to: 40 do: [:i | db transaction: [db at: #counter put: i]].
  db closeSession.
  s := Semaphore new. done := Semaphore new.
  t2 := nil.
  [db begin. (db at: #keep) next value. s signal. done wait.
   t2 := [(db at: #keep) next value: 99. db commit. #ok] on: CommitConflict do: [:e | e return: #conflict].
   db closeSession. s signal] fork.
  s wait.
  "(la session a un instantané ancien : rien n'est rendu, mais rien n'empêche le relogement)"
  r := db compactLog.
  (r moved > 0) printNl.
  done signal. s wait.
  t2 printNl.
  db begin. (db at: #keep) next value printNl. db abort.

  "rétention : les 1000 derniers commits gardés, aucun segment rendu"
  1 to: 40 do: [:i | db transaction: [db at: #counter put: i]].
  db retention commits: 1000.
  db closeSession.
  r := db collectGarbage. db closeSession. r := db collectGarbage.
  {r moved. r retired size} printNl.
  db retention commits: 0.
  "étiquette : versions d'au moins ce commit gardées"
  ((db tag: 'v1') = db lastCommit) printNl.
  1 to: 40 do: [:i | db transaction: [db at: #counter put: i]].
  (G gcAll: db) > 0.
  db tags keys asArray printNl.
  ((db log segments select: [:k | db log isGone: k]) allSatisfy: [:k | (db log goneRangeOf: k) last < (db tags at: 'v1')]) printNl.
  db untag: 'v1'.

  "après relecture : mêmes valeurs, verify: sans problème"
  db close.
  db := ObjectDB open: '/gc'.
  db begin. {G sum: (db at: #keep). (db at: #held2) value. db at: #counter} printNl. db abort.
  db close.
  (G problems: '/gc') printNl.

  "test aléatoire différentiel : chaînes ajoutées, coupées, modifiées ; GC entre les opérations"
  seed := 42.
  rnd := [:a :b | seed := seed * 1103515245 + 12345 \\ 2147483648. seed // 65536 \\ (b - a + 1) + a].
  db := ObjectDB open: '/gcr'.
  db log segmentLimit: 3000.
  model := Dictionary new.
  ok := true.
  1 to: 120 do: [:step | | k op |
    k := ('k' , ((rnd value: 1 value: 12) printString)) asSymbol.
    op := rnd value: 1 value: 4.
    db transaction: [
      op = 1 ifTrue: [| n | n := rnd value: 1 value: 6. db at: k put: (G chain: n from: step * 10). model at: k put: (G sum: (G chain: n from: step * 10))].
      op = 2 ifTrue: [(db includesKey: k) ifTrue: [db removeKey: k. model removeKey: k]].
      op = 3 ifTrue: [(db includesKey: k) ifTrue: [| c | c := db at: k. c next isNil ifFalse: [c next: c next next]. model at: k put: (G sum: c)]].
      op = 4 ifTrue: [(db includesKey: k) ifTrue: [| c | c := db at: k. c value: c value + 1. model at: k put: (G sum: c)]]].
    step \\ 15 = 0 ifTrue: [db collectGarbage].
    db begin.
    names := db keys asSortedCollection asArray.
    ok := ok and: [names = (model keys asSortedCollection asArray) and: [names allSatisfy: [:x | (G sum: (db at: x)) = (model at: x)]]].
    db abort].
  ((G gcAll: db) > 0) printNl.
  db close.
  db := ObjectDB open: '/gcr'.
  db begin.
  ok := ok and: [(model keys allSatisfy: [:x | (G sum: (db at: x)) = (model at: x)])].
  {ok. (db log segments select: [:k | db log isGone: k]) size > 0} printNl.
  db abort.
  db close.
  (G problems: '/gcr') printNl.

  "coordinateur : les clients voient les objets rendus et les relogements, une version vide est refusée"
  [| stone c1 |
   stone := DbStone on: '/gcs'.
   c1 := ObjectDB connect: stone access.
   c1 transaction: [c1 at: #a put: (G chain: 4 from: 0). c1 at: #b put: (G chain: 4 from: 10)].
   c1 transaction: [c1 removeKey: #b].
   1 to: 30 do: [:i | c1 transaction: [c1 at: #n put: i]].
   stone database log segmentLimit: 2000.
   1 to: 30 do: [:i | c1 transaction: [c1 at: #n put: i]].
   r := stone collectGarbage.
   r := stone collectGarbage.
   {r freed >= 0. stone database logBytes > 0} printNl.
   c1 transaction: [(c1 at: #a) value: 50].
   c1 begin. {G sum: (c1 at: #a). c1 at: #n. c1 includesKey: #b} printNl. c1 abort.
   c1 close. stone close] value
]
