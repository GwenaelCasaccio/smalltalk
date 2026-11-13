"Base objet, étape 15 : isolation sérialisable (optionnelle)"
Object subclass: DbAcc [ | v | v [ ^v ] v: x [ v := x ] ]
Object subclass: DbW [
  | inbox outbox |
  start [
    inbox := SharedQueue new. outbox := SharedQueue new.
    [[true] whileTrue: [| b | b := inbox next. outbox nextPut: ([b value] on: Error do: [:e | e class name , ' : ' , e messageText])]] fork
  ]
  do: aBlock [ inbox nextPut: aBlock. ^outbox next ]
]

Eval [
  | db p1 p2 r |
  db := ObjectDB open: '/serial'.
  db transaction: [db at: #a put: (DbAcc new v: 100; yourself). db at: #b put: (DbAcc new v: 100; yourself). db at: #list put: OrderedCollection new].
  p1 := DbW new start. p2 := DbW new start.

  "--- write skew : passe en isolation par instantané, refusé en sérialisable"
  p1 do: [db begin]. p2 do: [db begin].
  p1 do: [(db at: #a) v: (db at: #b) v - 150].
  p2 do: [(db at: #b) v: (db at: #a) v - 150].
  {p1 do: [db commit]. p2 do: [db commit]} printNl.
  p1 do: [db serializable: true]. p2 do: [db serializable: true].
  p1 do: [db begin]. p2 do: [db begin].
  p1 do: [(db at: #a) v: (db at: #b) v - 1].
  p2 do: [(db at: #b) v: (db at: #a) v - 1].
  (p1 do: [db commit]) printNl.
  (p2 do: [db commit]) printNl.
  (p2 do: [db abort. db inTransaction]) printNl.
  "nouvel essai : réussit sur l'état à jour"
  (p2 do: [db transactionRetrying: [(db at: #b) v: (db at: #a) v - 1]. (db at: #b) v]) printNl.

  "--- lecture seule de ce qu'un autre modifie : conflit en sérialisable seulement"
  p1 do: [db serializable: false].
  p1 do: [db begin. (db at: #list) size].
  p2 do: [db transaction: [(db at: #list) add: 'x']].
  (p1 do: [db at: #b put: (db at: #list) size. db commit]) printNl.
  p1 do: [db serializable: true].
  p1 do: [db begin. (db at: #list) size].
  p2 do: [db transaction: [(db at: #list) add: 'y']].
  "(une insertion dans la liste lue : pas de fantôme)"
  r := p1 do: [db at: #c put: (db at: #list) size. db commit].
  r printNl.
  p1 do: [db abort].
  "les objets modifiés seulement par soi ne comptent pas"
  (p1 do: [db transaction: [(db at: #a) v: 1]. db transaction: [(db at: #a) v: 2]. (db at: #a) v]) printNl.
  "--- transaction sérialisable ponctuelle"
  p2 do: [db serializable: false].
  (p2 do: [db serializableTransaction: [(db at: #a) v + 1]. db session serializable]) printNl
]
