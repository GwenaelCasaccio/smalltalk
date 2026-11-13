"Base objet, étape 9 : éviction (objets chargés non modifiés → stubs)"
Object subclass: DbLink [
  | value next |
  value [ ^value ] value: v [ value := v ]
  next [ ^next ] next: n [ next := n ]
  "évince pendant qu'une méthode du receveur s'exécute : le receveur reste chargé"
  evictIn: db [ | n | n := db evict. ^{n > 0. value. self dbIsStub} ]
]

Eval [
  | db head n ids sum walk r k before |
  db := ObjectDB open: '/evict'.
  db begin.
  head := DbLink new value: 1; yourself.
  n := head.
  2 to: 300 do: [:i | | m | m := DbLink new value: i; yourself. n next: m. n := m].
  ids := IdentityDictionary new.
  ids at: head put: #tete; at: n put: #queue.
  db at: #head put: head; at: #ids put: ids; at: #tail put: n.
  db commit printNl.
  walk := [| s x | s := 0. x := db at: #head. [x == nil] whileFalse: [s := s + x value. x := x next]. s].

  "--- tout charger, tout évincer, relire (les objets de la première session ne sont plus tenus)"
  ids := nil. n := nil.
  db closeSession.
  head := db at: #head.
  walk value printNl.
  before := db loadedCount.
  (before > 300) printNl.
  k := db evict.
  {k > 290. db loadedCount < 10. head dbIsStub} printNl.
  Smalltalk gc.
  (DbLink allInstances size < 300) printNl.
  walk value printNl.
  "identité et hachage d'identité conservés à travers éviction et rechargement"
  (head == (db at: #head)) printNl.
  {(db at: #ids) at: (db at: #head). (db at: #ids) at: (db at: #tail)} printNl.
  db evict.
  {(db at: #ids) at: head. (db at: #ids) at: (db at: #tail)} printNl.

  "--- un objet modifié dans la transaction reste chargé ; le commit l'écrit"
  db begin.
  n := (db at: #head) next next.
  n value: 3000.
  db evict.
  {n dbIsStub. n value} printNl.
  db commit printNl.
  ((ObjectDB read: '/evict') at: #head) next next value printNl.
  "après évince, la valeur relue est celle du commit"
  db evict.
  (db at: #head) next next value printNl.

  "--- le receveur d'une méthode en cours n'est pas évincé"
  n := (db at: #head) next.
  (n evictIn: db) printNl.

  "--- limite : jamais beaucoup plus que maxLoaded objets chargés"
  db closeSession.
  db maxLoaded: 50.
  ObjectDB faultBatch: 8.
  sum := 0. n := db at: #head. r := 0.
  [n == nil] whileFalse: [sum := sum + n value. r := r max: db loadedCount. n := n next].
  "(l'éviction suit chaque lot : au plus maxLoaded + un lot + les tableaux d'un dictionnaire)"
  {sum. r <= 70. db loadedCount <= 50} printNl.
  ObjectDB faultBatch: 64.
  db maxLoaded: nil.

  "--- garder les n plus récents"
  db closeSession.
  walk value printNl.
  ((db evictKeeping: 20) > 250) printNl.
  (db loadedCount <= 25) printNl.
  walk value printNl
]
