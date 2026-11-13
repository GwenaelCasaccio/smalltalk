"Base objet, étape 4 : base à une session (commit par comparaison des encodages, abort, reprise)"
Object subclass: DbPerson [
  | name age friend |
  name [ ^name ] name: s [ name := s ]
  age [ ^age ] age: n [ age := n ]
  friend [ ^friend ] friend: p [ friend := p ]
  printOn: aStream [ aStream nextPutAll: 'DbPerson('; nextPutAll: name; nextPut: $) ]
]

Eval [
  | db alice bob people idx c v vp frames shared n r |
  db := ObjectDB open: '/base'.
  {db root. db lastCommit. db inTransaction} printNl.
  db begin. db commit printNl.
  "--- un graphe : partage, cycle, dictionnaire par identité"
  db begin.
  alice := DbPerson new name: 'Alice'; age: 30; yourself.
  bob := DbPerson new name: 'Bob'; age: 25; yourself.
  alice friend: bob. bob friend: alice.
  people := OrderedCollection new add: alice; add: bob; yourself.
  idx := IdentityDictionary new.
  idx at: alice put: #a; at: bob put: #b.
  shared := 'partagée'.
  db at: #people put: people.
  db at: #index put: idx.
  db at: #pair put: {shared. shared. 'partagée'}.
  db at: #misc put: {nil. true. 42. -7. $x. #sym. DbPerson}.
  c := db commit.
  {c. db lastCommit. db size. db isPersistent: alice. (db oidOf: db root) notNil. db inTransaction} printNl.
  db begin. db commit printNl.
  "la même base pour tout open: du même répertoire"
  ((ObjectDB open: '/base') == db) printNl.

  "--- relecture (vue privée en lecture seule : journal relu)"
  v := ObjectDB read: '/base'.
  vp := v at: #people.
  {vp size. vp first name. vp first age. vp last name} printNl.
  (vp first friend == vp last and: [vp last friend == vp first]) printNl.
  ((v at: #index) at: vp first) printNl.
  ((v at: #index) at: vp last) printNl.
  r := v at: #pair.
  {(r at: 1) == (r at: 2). (r at: 1) == (r at: 3). (r at: 1) = (r at: 3)} printNl.
  (v at: #misc) printNl.
  (v keys asArray sort: [:a :b | a <= b]; yourself) printNl.
  ([v begin] on: DbError do: [:e | e messageText]) printNl.

  "--- hors transaction : écriture refusée, l'objet reprend son état"
  r := [alice age: 77. #ecrit] on: DbError do: [:e | e messageText].
  {r. alice age} printNl.

  "--- modification : seules les versions changées sont écrites"
  db begin.
  people first age: 31.
  (db changedObjects collect: [:o | o class]) asArray printNl.
  db commit printNl.
  frames := OrderedCollection new.
  db log framesDo: [:f | frames add: f].
  ((frames last records collect: [:x | x oid]) asArray = {db oidOf: people first}) printNl.
  ((frames last records first prev) = 1) printNl.
  "un nouvel objet atteint depuis un objet enregistré"
  db begin.
  people add: (DbPerson new name: 'Carol'; age: 40; yourself).
  db commit printNl.
  ((ObjectDB read: '/base') at: #people) asArray printNl.
  ((ObjectDB read: '/base') at: #people) first age printNl.

  "--- abort : état enregistré repris, sur place ou par becomeForward:"
  db begin.
  alice := people first.
  alice name: 'Alicia'.
  people add: (DbPerson new name: 'Dave'; yourself).
  n := DbPerson new name: 'Eve'; yourself.
  bob := people at: 2.
  bob friend: n.
  db abort.
  {alice name. people size. bob friend == alice. db isPersistent: n. db inTransaction} printNl.
  db begin.
  db changedObjects isEmpty printNl.
  db commit printNl.

  "--- erreur : rien n'est écrit ni attribué (la transaction reste ouverte)"
  db begin.
  n := DbPerson new name: 'Fred'; yourself.
  n friend: [:x | x].
  people add: n.
  r := [db commit] on: DbError do: [:e | e messageText].
  {r. db lastCommit. db isPersistent: n. db inTransaction} printNl.
  n friend: nil.
  db commit printNl.
  (db isPersistent: n) printNl.
  ((ObjectDB read: '/base') at: #people) last name printNl.

  "--- coupure : un commit rendu est durable"
  db transaction: [people first age: 99].
  Fs simulateCrash: 0.
  ((ObjectDB read: '/base') at: #people) first age printNl.

  "--- la classe a changé entre deux sessions : champs rapprochés par nom"
  DbPerson instanceVariableNames: 'name age friend email'.
  vp := (ObjectDB read: '/base') at: #people.
  {vp first name. vp first age. (ObjectMirror on: vp first) fieldNamed: 'email'} printNl.
  "racine quelconque ; racine qui n'est pas un dictionnaire"
  db := ObjectDB open: '/autre'.
  (db transaction: [db root: 'texte'. #fait]) printNl.
  (ObjectDB read: '/autre') root printNl.
  ([(ObjectDB read: '/autre') at: #x] on: DbError do: [:e | e messageText]) printNl
]
