"Base objet serveur, étape 9 (#293) : secours à chaud (trames du coordinateur au même
 emplacement, lectures à chaud, suivi continu, bascule avec les clients rattachés), droits de la
 réplication, trame forgée refusée, restauration à un commit, une étiquette, une heure."
Object subclass: HaBox [ | v | v [ ^v ] v: x [ v := x ] ]
Object subclass: HaEvil [
  | real |
  real: a [ real := a ]
  replicateFrom: p [
    | r e b |
    r := real replicateFrom: p.
    (r at: 2) isEmpty ifTrue: [^r].
    e := (r at: 2) first.
    b := (e at: 3) copy.
    b at: 12 put: (Character value: ((b at: 12) value bitXor: 1)).
    ^{r at: 1. {{e at: 1. e at: 2. b}}}
  ]
]

Eval [
  | stone c sb n ok stone2 v sec r t |
  Processor timeSlice: 0.
  stone := DbStone on: '/ha'.
  stone database log segmentLimit: 300.
  c := ObjectDB connect: stone access.
  c transaction: [c at: #box put: (HaBox new v: 1). c at: #list put: (OrderedCollection withAll: #(1 2 3))].
  2 to: 6 do: [:i | c transaction: [(c at: #box) v: i]].
  "secours d'un répertoire vide : tout le journal, plusieurs segments"
  sb := DbStandby on: '/ha2' following: stone access.
  n := sb pull.
  {n. sb lastCommit = stone database lastCommit. sb position first > 1. sb position = {stone database log segments size. stone database log endSize. stone database lastCommit}} printNl.
  sb pull printNl.
  "lectures à chaud : la base du secours relit les trames ajoutées"
  sb db transaction: [{(sb db at: #box) v. (sb db at: #list) asArray} printNl].
  c transaction: [(c at: #box) v: 7. (c at: #list) add: 4].
  sb pull printNl.
  sb db transaction: [{(sb db at: #box) v. (sb db at: #list) asArray} printNl].
  "trame altérée : refusée, rien d'écrit"
  c transaction: [(c at: #box) v: 8].
  ([(DbStandby on: '/ha3' following: (HaEvil new real: stone access)) pull] on: DbError do: [:e | e messageText]) printNl.
  (Fs names: '/ha3') printNl.
  "suivi continu"
  sb interval: 20; start.
  c transaction: [(c at: #box) v: 9].
  ok := false.
  1 to: 200 do: [:i | ok ifFalse: [(Delay forMilliseconds: 10) wait. ok := sb lastCommit = stone database lastCommit]].
  sb stop.
  {ok. sb received} printNl.
  "droits : l'administrateur et le groupe replication seulement"
  sec := stone enableSecurity.
  sec addUser: 'bob' password: 'b' groups: #().
  sec addUser: 'rep' password: 'r' groups: #('replication').
  ([(stone accessFor: 'bob' password: 'b') replicateFrom: sb position] on: DbError do: [:e | e messageText]) printNl.
  ((stone accessFor: 'rep' password: 'r') replicateFrom: sb position) printNl.
  ([stone access replicateFrom: {1. 3. 0}] on: DbError do: [:e | e messageText]) printNl.
  "bascule : le coordinateur s'arrête, le secours devient coordinateur, le client s'y rattache"
  c transaction: [(c at: #box) v: 10].
  sb pull.
  c begin. (c at: #list) asArray printNl. c abort.
  stone close.
  stone2 := sb promote.
  c reconnect: stone2 access.
  c transaction: [{(c at: #box) v. (c at: #list) asArray} printNl].
  c transaction: [(c at: #box) v: 11].
  c begin. (c at: #box) v printNl. c abort.
  ([sb pull] on: DbError do: [:e | e messageText]) printNl.
  c close.
  stone2 close.

  "restauration à un instant"
  v := ObjectDB open: '/pit'.
  v transaction: [v at: #box put: (HaBox new v: 0)].
  1 to: 5 do: [:i | v transaction: [(v at: #box) v: i]].
  v tag: 'trois-plus'.
  v transaction: [(v at: #box) v: 100].
  r := ObjectDB restore: '/pit' to: '/pit-c3' commit: 3.
  {r statAt: 'commit'. ((ObjectDB read: '/pit-c3') at: #box) v} printNl.
  ObjectDB restore: '/pit' to: '/pit-tag' tag: 'trois-plus'.
  {((ObjectDB read: '/pit-tag') at: #box) v. (ObjectDB open: '/pit-tag') tags keys asArray} printNl.
  t := Fs wallClock at: 1.
  ObjectDB restore: '/pit' to: '/pit-t' time: t.
  ((ObjectDB read: '/pit-t') at: #box) v printNl.
  ((ObjectDB restore: '/pit' to: '/pit-0' time: 0) statAt: 'commit') printNl.
  "la copie restaurée est une base ordinaire"
  v := ObjectDB open: '/pit-c3'.
  v transaction: [(v at: #box) v: 33].
  v transaction: [(v at: #box) v printNl].
  (ObjectDB verify: '/pit-tag') problems size printNl.
  "refus : commit inconnu, avant l'horizon, étiquette inconnue, destination existante"
  ([ObjectDB restore: '/pit' to: '/x1' commit: 99] on: DbError do: [:e | e messageText]) printNl.
  (ObjectDB open: '/pit') noteRestorableFrom: 4.
  ([ObjectDB restore: '/pit' to: '/x2' commit: 3] on: DbError do: [:e | e messageText]) printNl.
  ([ObjectDB restore: '/pit' to: '/x3' tag: 'aucune'] on: DbError do: [:e | e messageText]) printNl.
  ([ObjectDB restore: '/pit' to: '/pit-c3' commit: 5] on: DbError do: [:e | e messageText]) printNl.
  {Fs exists: '/x1'. Fs exists: '/x2'. Fs exists: '/x3'} printNl
]
