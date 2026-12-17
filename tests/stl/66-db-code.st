"Base objet serveur, étape 7 (#291) : code versionné dans la base. Une classe déployée par l'hôte
 est chargée par les deux gems avant leur requête (même version) ; une version nouvelle (méthode
 changée, méthode retirée, champ ajouté) aussi ; instances d'avant migrées sans perte, à la lecture
 puis par lot (upgrade) ; chargement local qui attend la fin d'une transaction en cours ; clé
 cachée ; source qui ne définit pas sa classe."
Object subclass: Cd [
  "requête adressée à chaque gem"
  Cd class >> each: pool read: aString [ ^pool gems collect: [:g | g evaluate: 'DbGem read: ' , aString quotedLiteral] ]
]

Eval [
  | stone db pool r sem done order t |
  Processor timeSlice: 0.
  VmWorld makeTemplate.
  stone := DbStone on: '/code'.
  db := ObjectDB connect: stone access.
  pool := DbGemPool on: stone size: 2.
  "une classe qui n'existe que dans l'hôte (créée après le modèle des gems)"
  StLoader load: 'Object subclass: CodeThing [ | a | a [ ^a ] a: x [ a := x ] answer [ ^1 ] old [ ^#old ] ]'.
  (db deploy: CodeThing) printNl.
  (db deploy: CodeThing) printNl.
  db transaction: [db at: #things put: ((1 to: 3) collect: [:i | (Smalltalk at: #CodeThing) new a: i; yourself]) asArray].
  db keys printNl.
  (Cd each: pool read: '[:db | {CodeThing new answer. db loadedCode at: ''CodeThing''. (db at: #things) last a}]') printNl.

  "version 2 : méthode changée, méthode retirée, champ ajouté"
  StLoader load: 'Object subclass: CodeThing [ | a b | a [ ^a ] a: x [ a := x ] b [ ^b ] answer [ ^2 ] ]'.
  CodeThing removeSelector: #old.
  (db deploy: CodeThing) printNl.
  (db codeVersionOf: 'CodeThing') printNl.
  (Cd each: pool read: '[:db | {CodeThing new answer. db loadedCode at: ''CodeThing''. CodeThing instVarNames size. (CodeThing new respondsTo: #old)}]') printNl.
  "instances d'avant : migrées à la lecture, sans perte"
  (Cd each: pool read: '[:db | (db at: #things) collect: [:x | {x a. x b}]]') printNl.
  "puis par lot"
  stone upgrade printNl.
  db begin. ((db at: #things) collect: [:x | x a]) printNl. db abort.

  "chargement local : attend la fin d'une transaction en cours d'un autre processus"
  StLoader load: 'Object subclass: CodeThing [ | a b | a [ ^a ] a: x [ a := x ] b [ ^b ] answer [ ^3 ] ]'.
  (db deploy: CodeThing) printNl.
  "(dans cette VM, simule une VM restée à la version 2)"
  StLoader load: 'Object subclass: CodeThing [ | a b | a [ ^a ] a: x [ a := x ] b [ ^b ] answer [ ^2 ] ]'.
  order := OrderedCollection new.
  sem := Semaphore new. done := Semaphore new.
  [db begin. order add: {#tx. CodeThing new answer}. sem signal. done wait. order add: {#txEnd. CodeThing new answer}. db abort. db closeSession] fork.
  sem wait.
  t := [db loadCode. order add: {#loaded. CodeThing new answer}. sem signal] fork.
  Processor yield.
  order add: #released.
  done signal.
  sem wait.
  order asArray printNl.
  db loadCodeIfChanged printNl.

  "source qui ne définit pas la classe : DbError"
  ([db install: (DbCodeVersion new instVarNamed: 'className' put: 'Nope'; instVarNamed: 'source' put: '3 + 4'; yourself)]
     on: DbError do: [:e | e class name]) printNl.
  pool close.
  db close. stone close
]
