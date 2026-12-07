"Classes par composition, étape 8 : démonstration — Rows, file à deux bouts composée hors du noyau
 (même texte que bench/composite.st), comparée à OrderedCollection sur une suite d'opérations ;
 instrumentation d'une seule instance (remplacement par instance), affichage remplacé pour la
 classe, base objet."
Component subclass: Ring [
  | items firstIndex lastIndex |
  initialize [ items := Array new: 8. firstIndex := 1. lastIndex := 0 ]
  size [ ^lastIndex - firstIndex + 1 ]
  at: i [
    (i between: 1 and: self size) ifFalse: [^local checkIndex: i].
    ^items at: firstIndex + i - 1
  ]
  at: i put: v [
    (i between: 1 and: self size) ifFalse: [^local checkIndex: i].
    ^items at: firstIndex + i - 1 put: v
  ]
  checkIndex: i [ ^self error: 'Index value ' , i printString , ' out of range: only ' , self size printString , ' elements' ]
  isEmpty [ ^lastIndex < firstIndex ]
  grow [
    | n live |
    live := lastIndex - firstIndex + 1.
    n := Array new: (live * 2 <= items size ifTrue: [items size max: 1] ifFalse: [items size * 2]).
    n primReplaceFrom: 1 to: live with: items startingAt: firstIndex.
    lastIndex := lastIndex - firstIndex + 1.
    firstIndex := 1.
    items := n
  ]
  add: x [
    lastIndex = items size ifTrue: [local grow].
    lastIndex := lastIndex + 1.
    items at: lastIndex put: x.
    ^x
  ]
  removeFirst [
    | x |
    self isEmpty ifTrue: [^self error: 'access beyond end of object'].
    x := items at: firstIndex.
    items at: firstIndex put: nil.
    firstIndex := firstIndex + 1.
    firstIndex > lastIndex ifTrue: [firstIndex := 1. lastIndex := 0].
    ^x
  ]
  do: aBlock [
    | i |
    i := firstIndex.
    [i <= lastIndex] whileTrue: [aBlock value: (items at: i). i := i + 1]
  ]
]
Component subclass: Walking [
  notEmpty [ ^self size > 0 ]
  inject: acc into: aBlock [ | r | r := acc. self do: [:e | r := aBlock value: r value: e]. ^r ]
  detect: aBlock ifNone: noneBlock [ self do: [:e | (aBlock value: e) ifTrue: [^e]]. ^noneBlock value ]
  includes: x [ self do: [:e | e = x ifTrue: [^true]]. ^false ]
  asArray [ | a i | a := Array new: self size. i := 0. self do: [:e | a at: (i := i + 1) put: e]. ^a ]
  Walking class >> requires [ ^#(#do: #size) ]
]
Component subclass: Showing [
  printOn: aStream [
    aStream nextPutAll: 'Rows ('.
    self do: [:e | e printOn: aStream. aStream space].
    aStream nextPut: $)
  ]
  Showing class >> requires [ ^#(#do:) ]
]
Composite subclass: Rows [
  <slot: #store is: #Ring>
  <slot: #walk is: #Walking>
  <slot: #show is: #Showing>
  Rows class >> withAll: aCollection [ | r | r := self new. aCollection do: [:e | r add: e]. ^r ]
]
"compte les accès de l'instance qui le reçoit"
Component subclass: CountingRing [
  | items firstIndex lastIndex reads |
  migrateFrom: old [ items := old at: #items. firstIndex := old at: #firstIndex. lastIndex := old at: #lastIndex. reads := 0 ]
  initialize [ items := Array new: 8. firstIndex := 1. lastIndex := 0. reads := 0 ]
  reads [ ^reads ]
  size [ ^lastIndex - firstIndex + 1 ]
  isEmpty [ ^lastIndex < firstIndex ]
  at: i [ reads := reads + 1. ^items at: firstIndex + i - 1 ]
  at: i put: v [ ^items at: firstIndex + i - 1 put: v ]
  add: x [
    lastIndex = items size ifTrue: [items := items , (Array new: items size)].
    lastIndex := lastIndex + 1.
    ^items at: lastIndex put: x
  ]
  removeFirst [ | x | x := items at: firstIndex. items at: firstIndex put: nil. firstIndex := firstIndex + 1. ^x ]
  do: aBlock [ firstIndex to: lastIndex do: [:i | reads := reads + 1. aBlock value: (items at: i)] ]
]
Component subclass: Terse [
  printOn: aStream [ aStream nextPutAll: 'Rows#'; print: self size ]
  Terse class >> requires [ ^#(#size) ]
]
Eval [
  | r o seed next ok a b v db |
  "--- même comportement qu'OrderedCollection sur 3000 opérations pseudo-aléatoires"
  r := Rows new. o := OrderedCollection new. seed := 7. ok := true.
  next := [seed := seed * 1103515245 + 12345 \\ 2147483648. seed // 65536].
  1 to: 3000 do: [:k | | op |
    op := next value \\ 4.
    (op <= 1) ifTrue: [| x | x := next value. r add: x. o add: x].
    (op = 2 and: [o notEmpty]) ifTrue: [r removeFirst = o removeFirst ifFalse: [ok := false]].
    (op = 3 and: [o notEmpty]) ifTrue: [| i | i := next value \\ o size + 1. (r at: i) = (o at: i) ifFalse: [ok := false]]].
  {ok. r size = o size. r asArray = o asArray. (r inject: 0 into: [:x :y | x + y]) = (o inject: 0 into: [:x :y | x + y])} printNl.
  {(Rows withAll: #(3 1 2)) printString. (Rows withAll: #(3 1 2)) includes: 2. Rows new isEmpty. (Rows withAll: #(4 5)) detect: [:x | x > 4] ifNone: [0]} printNl.
  ([Rows new at: 1] on: Error do: [:e | e messageText]) printNl.
  ([Rows new removeFirst] on: Error do: [:e | e messageText]) printNl.
  "--- une seule instance instrumentée"
  a := Rows withAll: #(10 20 30).
  b := Rows withAll: #(1 2).
  a replaceComponent: #store with: CountingRing.
  a at: 2. a do: [:x | x]. a add: 40.
  b add: 3.
  {a reads. a asArray. a class == Rows. a basicClass name. b respondsTo: #reads} printNl.
  "--- affichage remplacé pour toute la classe (les deux instances, variante comprise)"
  Rows replace: #show with: Terse.
  {a printString. b printString} printNl.
  Rows replace: #show with: Showing.
  {a printString. b printString} printNl.
  "--- base objet : l'instance instrumentée revient instrumentée"
  db := ObjectDB open: '/rows'.
  db begin. db at: #rows put: {a. b}. db commit.
  v := (ObjectDB read: '/rows') at: #rows.
  {(v at: 1) reads. (v at: 1) size. (v at: 1) basicClass name. (v at: 2) asArray. (v at: 2) basicClass == Rows} printNl
]
