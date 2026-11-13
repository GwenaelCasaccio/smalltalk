"Base objet, étape 12 : évolution du schéma (champs renommés, migrations, classe renommée ou disparue, upgrade)"
Object subclass: DbPersonA [ | nom age | ]
Object subclass: DbTemp [ | celsius | ]
Object subclass: DbOldName [ | x | ]
Object subclass: DbGone [ | a b | ]

Eval [
  | db v p m t g r mk |
  mk := [:cls :pairs | | o mm |
    o := cls new. mm := ObjectMirror on: o.
    pairs do: [:a | mm fieldNamed: a key put: a value].
    o].
  db := ObjectDB open: '/schema'.
  db transaction: [
    db at: #p put: (mk value: DbPersonA value: {'nom' -> 'Ada'. 'age' -> 36}).
    db at: #t put: (mk value: DbTemp value: {'celsius' -> 20}).
    db at: #o put: (mk value: DbOldName value: {'x' -> 5}).
    db at: #g put: (mk value: DbGone value: {'a' -> 1. 'b' -> 'deux'}).
    db at: #gl put: (Array with: (mk value: DbGone value: {'a' -> 3. 'b' -> (Array with: 4 with: 5)}))].
  db close.

  "--- les classes changent"
  DbPersonA instanceVariableNames: 'name age email'.
  DbPersonA class compile: 'dbRenamedFields [ ^{''nom'' -> ''name''} ]'.
  DbTemp instanceVariableNames: 'kelvin'.
  DbTemp compile: 'kelvin [ ^kelvin ]'.
  DbTemp compile: 'dbMigrateFrom: old [ kelvin := (old at: ''celsius'') + 273 ]'.
  Object subclass: #DbNewName instanceVariableNames: 'x' classVariableNames: '' package: 'tests'.
  (Smalltalk at: #DbNewName) class compile: 'dbFormerNames [ ^#(''DbOldName'') ]'.
  (Smalltalk at: #DbNewName) compile: 'x [ ^x ]'.
  Smalltalk removeKey: #DbOldName.
  Smalltalk removeKey: #DbGone.

  "--- relecture : renommage, champ nouveau, migration, classe renommée, classe disparue"
  v := ObjectDB read: '/schema'.
  p := v at: #p. m := ObjectMirror on: p.
  {m fieldNamed: 'name'. m fieldNamed: 'age'. m fieldNamed: 'email'} printNl.
  (v at: #t) kelvin printNl.
  {(v at: #o) class name. (v at: #o) x} printNl.
  g := v at: #g.
  {g printString. g className. g fieldNamed: 'a'. g fieldNamed: 'b'. g fields fieldNames} printNl.
  {(v at: #gl) first fieldNamed: 'b'} printNl.
  ([g fieldNamed: 'zz'] on: DbError do: [:e | e messageText]) printNl.

  "--- un objet de classe disparue n'est pas réécrit"
  db := ObjectDB open: '/schema'.
  db begin.
  db touch: (db at: #g).
  r := [db commit] on: DbError do: [:e | e messageText].
  r printNl.
  db abort.

  "--- upgrade : les formes dépassées sont réécrites dans la forme actuelle"
  r := db upgrade.
  r printNl.
  db upgrade printNl.
  "les crochets d'évolution ne servent plus"
  DbPersonA class removeSelector: #dbRenamedFields.
  DbTemp removeSelector: #dbMigrateFrom:.
  (Smalltalk at: #DbNewName) class removeSelector: #dbFormerNames.
  v := ObjectDB read: '/schema'.
  {(ObjectMirror on: (v at: #p)) fieldNamed: 'name'. (v at: #t) kelvin. (v at: #o) class name. (v at: #o) x. (v at: #g) className} printNl.
  "la session qui a fait l'upgrade a déjà les objets migrés"
  {(ObjectMirror on: (db at: #p)) fieldNamed: 'name'. (db at: #t) kelvin} printNl
]
