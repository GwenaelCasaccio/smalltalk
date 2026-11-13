"Base objet, étape 4 : base à une session (commit par comparaison des encodages, abort, reprise)"
Object subclass: DbPerson [
  | name age friend |
  name [ ^name ] name: s [ name := s ]
  age [ ^age ] age: n [ age := n ]
  friend [ ^friend ] friend: p [ friend := p ]
  printOn: aStream [ aStream nextPutAll: 'DbPerson('; nextPutAll: name; nextPut: $) ]
]

Eval [
  | db alice bob people idx c db2 frames shared s1 s2 n r |
  db := ObjectDB open: '/base'.
  {db root. db lastCommit. db commit} printNl.
  "--- un graphe : partage, cycle, dictionnaire par identité"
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
  {c. db lastCommit. db size. db isPersistent: alice. (db oidOf: db root) notNil} printNl.
  db commit printNl.

  "--- relecture dans une autre session"
  db2 := ObjectDB open: '/base'.
  people := db2 at: #people.
  {people size. people first name. people first age. people last name} printNl.
  (people first friend == people last and: [people last friend == people first]) printNl.
  ((db2 at: #index) at: people first) printNl.
  ((db2 at: #index) at: people last) printNl.
  r := db2 at: #pair.
  {(r at: 1) == (r at: 2). (r at: 1) == (r at: 3). (r at: 1) = (r at: 3)} printNl.
  (db2 at: #misc) printNl.
  (db2 keys asArray sort: [:a :b | a <= b]; yourself) printNl.
  db2 commit printNl.

  "--- modification : seules les versions changées sont écrites"
  people first age: 31.
  (db2 changedObjects collect: [:o | o class]) asArray printNl.
  db2 commit printNl.
  frames := OrderedCollection new.
  db2 log framesDo: [:f | frames add: f].
  ((frames last records collect: [:x | x oid]) asArray = {db2 oidOf: people first}) printNl.
  ((frames last records first prev) = 1) printNl.
  "un nouvel objet atteint depuis un objet enregistré"
  people add: (DbPerson new name: 'Carol'; age: 40; yourself).
  db2 commit printNl.
  ((ObjectDB open: '/base') at: #people) asArray printNl.
  ((ObjectDB open: '/base') at: #people) first age printNl.

  "--- abort : état enregistré repris, sur place ou par becomeForward:"
  alice := people first.
  alice name: 'Alicia'.
  people add: (DbPerson new name: 'Dave'; yourself).
  n := DbPerson new name: 'Eve'; yourself.
  bob := people at: 2.
  bob friend: n.
  db2 abort.
  {alice name. people size. bob friend == alice. db2 isPersistent: n} printNl.
  db2 changedObjects isEmpty printNl.
  db2 commit printNl.

  "--- erreur : rien n'est écrit ni attribué"
  n := DbPerson new name: 'Fred'; yourself.
  n friend: [:x | x].
  people add: n.
  r := [db2 commit] on: DbError do: [:e | e messageText].
  {r. db2 lastCommit. db2 isPersistent: n} printNl.
  n friend: nil.
  db2 commit printNl.
  (db2 isPersistent: n) printNl.
  ((ObjectDB open: '/base') at: #people) last name printNl.

  "--- coupure : un commit rendu est durable"
  people first age: 99.
  db2 commit.
  Fs simulateCrash: 0.
  ((ObjectDB open: '/base') at: #people) first age printNl.

  "--- la classe a changé entre deux sessions : champs rapprochés par nom"
  DbPerson instanceVariableNames: 'name age friend email'.
  people := (ObjectDB open: '/base') at: #people.
  {people first name. people first age. (ObjectMirror on: people first) fieldNamed: 'email'} printNl.
  "racine quelconque ; racine qui n'est pas un dictionnaire"
  db := ObjectDB open: '/autre'.
  db root: 'texte'.
  db commit printNl.
  (ObjectDB open: '/autre') root printNl.
  ([(ObjectDB open: '/autre') at: #x] on: DbError do: [:e | e messageText]) printNl
]
