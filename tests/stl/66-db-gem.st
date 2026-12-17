"Base objet serveur, étape 3 (#287) : gems (DbGem, DbGemPool). Requêtes dans des VM enfants,
 copies d'un modèle préchauffé ; isolation (conflits), erreurs, délai dépassé (gem remplacée),
 segment commun du modèle."
Object subclass: GemItem [ | n | n [ ^n ] n: x [ n := x ] ]

Eval [
  | stone db pool r ps a b |
  Processor timeSlice: 0.
  VmWorld makeTemplate.
  stone := DbStone on: '/gem'.
  db := ObjectDB connect: stone access.
  db transaction: [db at: #count put: 0. db at: #items put: ((1 to: 200) collect: [:i | GemItem new n: i; yourself]) asOrderedCollection].
  pool := DbGemPool on: stone size: 2 warm: '[:db | (db at: #items) inject: 0 into: [:s :x | s + x n]]'.
  pool printNl.
  "lecture et écriture par une gem, vues par l'hôte"
  (pool read: '[:db | (db at: #items) inject: 0 into: [:s :x | s + x n]]') printNl.
  (pool run: '[:db | db at: #count put: (db at: #count) + 1]') printNl.
  db begin. (db at: #count) printNl. db abort.
  "un commit de l'hôte est vu par les gems (objet préchauffé modifié)"
  db transaction: [(db at: #items) first n: 1000].
  (pool read: '[:db | (db at: #items) first n]') printNl.
  (pool read: '[:db | (db at: #items) first n]') printNl.
  "chaque gem a sa session : un objet modifié dans l'une, puis lu dans l'autre"
  (pool run: '[:db | (db at: #items) last n: -1. 0]') printNl.
  ((1 to: 2) collect: [:i | pool read: '[:db | (db at: #items) last n]']) printNl.
  "conflits : deux gems qui incrémentent en même temps, recommencées ; aucun incrément perdu"
  ps := (1 to: 4) collect: [:i | | s | s := Semaphore new. [[10 timesRepeat: [pool run: '[:db | db at: #count put: (db at: #count) + 1]']] on: Error do: [:e | e messageText displayNl]. s signal] fork. s].
  ps do: [:s | s wait].
  (pool read: '[:db | db at: #count]') printNl.
  pool served printNl.
  "erreurs : source qui n'est pas un bloc, erreur dans la requête ; la gem reste utilisable"
  ([pool run: '3 + 4'] on: Error do: [:e | e messageText]) printNl.
  ([pool run: '[:db | db at: #nope]'] on: Error do: [:e | e class name]) printNl.
  (pool read: '[:db | db at: #count]') printNl.
  "délai dépassé : la gem est détruite et remplacée"
  pool timeoutMs: 200.
  a := pool gems.
  ([pool read: '[:db | [true] whileTrue]'] on: Error do: [:e | e class name]) printNl.
  pool timeoutMs: nil.
  b := pool gems.
  {b size. (a reject: [:g | b includes: g]) size} printNl.
  ((1 to: 2) collect: [:i | pool read: '[:db | db at: #count]']) printNl.
  "clients légers : la facette (promesses), localement puis par un nœud (le groupe ne sort pas)"
  a := pool access.
  ((a run: '[:db | db at: #count put: (db at: #count) + 100]') wait) printNl.
  ([(a read: '[:db | db at: #nope]') wait] on: Error do: [:e | e class name]) printNl.
  ([a run: 42] on: DbError do: [:e | e messageText]) printNl.
  b := Node named: 'gems'.
  b service: [:peer | pool serviceFor: peer].
  b listenOn: 47540.
  r := (Node named: 'client') connect: 'localhost:47540'.
  ((r root read: '[:db | db at: #count]') wait) printNl.
  ((r root run: '[:db | (db at: #items) size]') wait) printNl.
  ([(r root template) wait] on: Error do: [:e | e class name]) printNl.
  r close. b close.
  pool close.
  db close. stone close
]
