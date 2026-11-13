"Base objet, étape 11 : points de reprise (index-N) et compactage (générations du journal)"
Object subclass: DbBox [ | v | v [ ^v ] v: x [ v := x ] ]

Eval [
  | db v names raw r st old |
  "--- points de reprise automatiques tous les 5 commits ; les deux plus récents sont gardés"
  old := ObjectDB checkpointEvery.
  ObjectDB checkpointEvery: 5.
  db := ObjectDB open: '/cp'.
  db transaction: [db at: #box put: (DbBox new v: 0; yourself). db at: #list put: (PersistentList new: 4)].
  1 to: 11 do: [:i | db transaction: [(db at: #box) v: i. (db at: #list) add: i]].
  names := (Fs names: '/cp') select: [:n | n startsWith: 'index-'].
  {db lastCommit. db lastCheckpoint. names asArray} printNl.
  "relecture : le point de reprise, puis les commits qui le suivent"
  v := ObjectDB read: '/cp'.
  {v log usedStart. v lastCommit. (v at: #box) v. (v at: #list) asArray} printNl.
  "un point de reprise abîmé : le précédent sert"
  raw := Fs read: '/cp/index-0000000010'.
  raw at: 20 put: (Character value: ((raw at: 20) value bitXor: 1)).
  Fs write: '/cp/index-0000000010' with: raw.
  v := ObjectDB read: '/cp'.
  {v log usedStart. (v at: #box) v} printNl.
  "aucun point de reprise : tout le journal est relu"
  ((Fs names: '/cp') select: [:n | n startsWith: 'index-']) do: [:n | Fs unlink: '/cp/' , n].
  v := ObjectDB read: '/cp'.
  {v log usedStart. (v at: #box) v. (v at: #list) size} printNl.
  "écrit à la demande"
  {db checkpoint. ((Fs names: '/cp') select: [:n | n startsWith: 'index-']) asArray} printNl.
  "coupure après le point de reprise : seuls les commits durables comptent"
  db transaction: [(db at: #box) v: 100].
  Fs simulateCrash: 0.
  ((ObjectDB read: '/cp') at: #box) v printNl.
  ObjectDB checkpointEvery: old.

  "--- compactage : seules les dernières versions des objets atteignables restent"
  db := ObjectDB open: '/cmp'.
  db transaction: [db at: #box put: (DbBox new v: 0; yourself). db at: #tmp put: (DbBox new v: #temporaire; yourself)].
  1 to: 30 do: [:i | db transaction: [(db at: #box) v: (String new: 200 withAll: $x) , i printString]].
  db transaction: [db removeKey: #tmp].
  r := ObjectDB compact: '/cmp'.
  {r at: 1. (r at: 3) < ((r at: 2) // 5)} printNl.
  ((Fs names: '/cmp') asArray) printNl.
  (Fs read: '/cmp/CURRENT') printNl.
  ((Fs names: '/cmp/gen-000001') asArray) printNl.
  "l'instance ouverte avant est fermée"
  ([db begin] on: DbError do: [:e | e messageText]) printNl.
  db := ObjectDB open: '/cmp'.
  {db lastCommit. ((db at: #box) v copyFrom: 200 to: 202). db includesKey: #tmp. db log usedStart notNil} printNl.
  "la base compactée continue"
  db transaction: [db at: #apres put: (DbBox new v: 42; yourself)].
  ((ObjectDB read: '/cmp') at: #apres) v printNl.
  "chargement paresseux sur la nouvelle génération"
  db closeSession.
  ((db at: #apres) v) printNl.
  "compactage suivant : nouvelle génération, l'ancienne disparaît"
  r := ObjectDB compact: '/cmp'.
  {r at: 1. (Fs names: '/cmp') asArray. Fs read: '/cmp/CURRENT'} printNl.
  ((ObjectDB read: '/cmp') at: #apres) v printNl.
  "refusé si un autre processus a la base ouverte (verrou partagé users)"
  st := Fs tryLock: '/cmp/users' exclusive: false.
  ([ObjectDB compact: '/cmp'] on: DbError do: [:e | e messageText]) printNl.
  st release.
  "un compactage interrompu avant la bascule ne change rien"
  Fs mkdir: '/cmp/gen-000003'.
  Fs write: '/cmp/gen-000003/log-000001' with: 'débris'.
  ((ObjectDB read: '/cmp') at: #apres) v printNl.
  r := ObjectDB compact: '/cmp'.
  {(Fs names: '/cmp') asArray. Fs read: '/cmp/CURRENT'} printNl.
  ([ObjectDB compact: '/absente'] on: DbError do: [:e | e messageText]) printNl
]
