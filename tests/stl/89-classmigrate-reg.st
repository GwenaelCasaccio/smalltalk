"Migrations entre formes, étape 4 : registre de données. Le producteur décrit les champs de ses
 déclarations (cinquième élément du graphe) ; un consommateur dont la déclaration diffère migre au
 lieu de refuser s'il a un chemin, puis vérifie par ses types ; sinon « shape mismatch » ; sur un
 canal, la migration vaut pour les graphes suivants"
Object subclass: RgPerson [ | nom age ami | ]
Object subclass: RgTag [ | label | ]

Eval [
  | old new data a b t d v verified data2 enc announced r |
  old := DataRegistry new.
  old register: RgPerson fields: {#nom -> DataType string. #age -> DataType integer. #ami -> (DataType optional: (DataType object: RgPerson))}.
  old root: #p put: (DataType object: RgPerson).
  a := RgPerson new. b := RgPerson new.
  (ObjectMirror on: a) fieldNamed: 'nom' put: 'Ana'; fieldNamed: 'age' put: 30; fieldNamed: 'ami' put: b.
  (ObjectMirror on: b) fieldNamed: 'nom' put: 'Bo'; fieldNamed: 'age' put: 7; fieldNamed: 'ami' put: a.
  data := old encode: a root: #p.
  Transcript showCr: {data size. data at: 5} printString.
  "sur un canal : le producteur n'annonce qu'une fois"
  announced := Set new.
  enc := [:x | DataEncoder new registry: old; announced: announced; encode: x as: (old rootNamed: #p)].
  enc value: a.
  data2 := enc value: b.
  Transcript showCr: {data2 at: 4. data2 at: 5} printString.
  "le consommateur : la classe a changé, sa déclaration aussi"
  Smalltalk removeKey: #RgPerson.
  Object subclass: #RgPerson instanceVariableNames: 'name naissance ami' classVariableNames: '' package: 'tests'.
  new := DataRegistry new.
  new register: (Smalltalk at: #RgPerson) fields: {#name -> DataType string. #naissance -> (DataType integer min: 1900 max: 2100). #ami -> (DataType optional: (DataType object: (Smalltalk at: #RgPerson)))}.
  new root: #p put: (DataType object: (Smalltalk at: #RgPerson)).
  "sans migration : refus"
  r := [new decode: data root: #p] on: DataError do: [:e | e messageText].
  Transcript showCr: r printString.
  (Smalltalk at: #RgPerson) class compile: 'shapeMigrations [
    ^{ShapeMigration from: #(''nom'' ''age'' ''ami'') to: #(''name'' ''naissance'' ''ami'') do: [:old :new |
      new at: ''name'' put: (old at: ''nom''). new at: ''naissance'' put: 2026 - (old at: ''age'')]} ]'.
  v := new decode: data root: #p.
  t := [:o | | m | m := ObjectMirror on: o. {m fieldNamed: 'name'. m fieldNamed: 'naissance'. (m fieldNamed: 'ami') == nil}].
  Transcript showCr: {t value: v. t value: ((ObjectMirror on: v) fieldNamed: 'ami'). ((ObjectMirror on: ((ObjectMirror on: v) fieldNamed: 'ami')) fieldNamed: 'ami') == v} printString.
  "les valeurs migrées passent par nos types (borne de naissance)"
  (Smalltalk at: #RgPerson) class compile: 'shapeMigrations [
    ^{ShapeMigration from: #(''nom'' ''age'' ''ami'') to: #(''name'' ''naissance'' ''ami'') do: [:old :new |
      new at: ''name'' put: (old at: ''nom''). new at: ''naissance'' put: 1000]} ]'.
  r := [new decode: data root: #p] on: DataError do: [:e | e messageText].
  Transcript showCr: r printString.
  (Smalltalk at: #RgPerson) class compile: 'shapeMigrations [
    ^{ShapeMigration from: #(''nom'' ''age'' ''ami'') to: #(''name'' ''naissance'' ''ami'') do: [:old :new |
      new at: ''name'' put: (old at: ''nom''). new at: ''naissance'' put: 2026 - (old at: ''nom'')]} ]'.
  r := [new decode: data root: #p] on: DataError do: [:e | (e messageText includesSubstring: 'migration') printString].
  Transcript showCr: r printString.
  (Smalltalk at: #RgPerson) class compile: 'shapeMigrations [
    ^{ShapeMigration from: #(''nom'' ''age'' ''ami'') to: #(''name'' ''naissance'' ''ami'') do: [:old :new |
      new at: ''name'' put: (old at: ''nom''). new at: ''naissance'' put: 2026 - (old at: ''age'')]} ]'.
  "un graphe à quatre éléments (sans descriptions) ne peut pas être migré"
  r := [new decode: (data copyFrom: 1 to: 4) root: #p] on: DataError do: [:e | e messageText].
  Transcript showCr: r printString.
  "sur un canal : vérifié une fois, le graphe suivant (sans forme) est migré aussi"
  verified := Dictionary new.
  d := [:x | (DataDecoder new registry: new; verified: verified; yourself) decode: x as: (new rootNamed: #p)].
  announced := Set new.
  data := enc value: a.
  data2 := enc value: b.
  d value: data.
  Transcript showCr: (t value: (d value: data2)) printString.
  "descriptions forgées"
  r := [new decode: ((data copy) at: 5 put: #('RgPerson' (1 2)); yourself) root: #p] on: DataError do: [:e | e messageText].
  Transcript showCr: r printString.
  r := [new decode: ((data copy) at: 5 put: #('RgPerson'); yourself) root: #p] on: DataError do: [:e | e messageText].
  Transcript showCr: r printString.
  "une valeur sans type qui n'en est pas une"
  r := [new decode: ((data copy) at: 3 put: {{#obj. 1. 'RgPerson'. {'x'. {#weird}. nil}}}; yourself) root: #p] on: DataError do: [:e | e messageText].
  Transcript showCr: r printString
]

"octets non fiables : graphes altérés au hasard (déterministe) ; jamais d'autre erreur qu'une DataError"
Eval [
  | old new a data seed rnd pick other ok bad mutate |
  Object subclass: #RgFz instanceVariableNames: 'nom age' classVariableNames: '' package: 'tests'.
  old := DataRegistry new.
  old register: (Smalltalk at: #RgFz) fields: {#nom -> DataType string. #age -> DataType integer}.
  a := (Smalltalk at: #RgFz) new.
  (ObjectMirror on: a) fieldNamed: 'nom' put: 'Ana'; fieldNamed: 'age' put: 30.
  data := old encode: a as: (DataType object: (Smalltalk at: #RgFz)).
  Smalltalk removeKey: #RgFz.
  Object subclass: #RgFz instanceVariableNames: 'name naissance' classVariableNames: '' package: 'tests'.
  (Smalltalk at: #RgFz) class compile: 'shapeMigrations [
    ^{ShapeMigration from: #(''nom'' ''age'') to: #(''name'' ''naissance'') do: [:old :new |
      new at: ''name'' put: (old at: ''nom''). new at: ''naissance'' put: 2026 - (old at: ''age'')]} ]'.
  new := DataRegistry new.
  new register: (Smalltalk at: #RgFz) fields: {#name -> DataType string. #naissance -> DataType integer}.
  seed := 12345.
  rnd := [:n | seed := seed * 1103515245 + 12345 \\ 2147483648. seed \\ n + 1].
  other := {nil. true. 7. -1. 'x'. #sym. #(). {#ref. 99}. {#arr. 1. {#ref. 1}}. {#weird}. 'RgFz'. #('nom'). #('nom' 'age' 'ami'). 3.5}.
  pick := [other at: (rnd value: other size)].
  "remplace une case au hasard, à une profondeur au hasard"
  mutate := nil.
  mutate := [:x :depth | | c i |
    ((x isKindOf: Array) and: [x notEmpty and: [depth < 4]])
      ifTrue: [c := x copy. i := rnd value: c size.
        (rnd value: 3) = 1 ifTrue: [c at: i put: pick value] ifFalse: [c at: i put: (mutate value: (c at: i) value: depth + 1)].
        c]
      ifFalse: [pick value]].
  ok := 0. bad := OrderedCollection new.
  400 timesRepeat: [| m |
    m := mutate value: data value: 0.
    [new decode: m as: (DataType object: (Smalltalk at: #RgFz)). ok := ok + 1]
      on: Error do: [:e | (e isKindOf: DataError) ifFalse: [bad add: e class name -> e messageText]]].
  Transcript showCr: {ok > 0. ok < 400. bad asArray} printString
]
