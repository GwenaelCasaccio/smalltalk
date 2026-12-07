"Classes par composition, étape 4 : remplacement d'un composant par classe (forme changée par nom,
 migrateFrom: pour chaque instance, tout ou rien) et retrait d'un emplacement."
Component subclass: ArrayStore [
  | array top |
  initialize [ array := Array new: 8. top := 0 ]
  push: x [ top := top + 1. array at: top put: x. ^x ]
  pop [ | x | x := array at: top. array at: top put: nil. top := top - 1. ^x ]
  depth [ ^top ]
  contents [ ^(array copyFrom: 1 to: top) asArray ]
]
Component subclass: ListStore [
  | list |
  initialize [ list := OrderedCollection new ]
  migrateFrom: old [ list := OrderedCollection new. 1 to: (old at: #top) do: [:i | list add: ((old at: #array) at: i)] ]
  push: x [ ^list addLast: x ]
  pop [ ^list removeLast ]
  depth [ ^list size ]
  contents [ ^list asArray ]
]
Component subclass: BadStore [
  | list |
  migrateFrom: old [ (old at: #list) size > 1 ifTrue: [self error: 'too many'] ]
  push: x [ ]
  pop [ ]
  depth [ ^0 ]
  contents [ ^#() ]
]
Component subclass: Named [
  | name |
  name [ ^name ]
  name: s [ name := s ]
]
Component subclass: Shouty [
  | name |
  name [ ^name asUppercase ]
  name: s [ name := s ]
]
Eval [
  | try cls a b |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  cls := Composite named: #Pile components: {#store -> ArrayStore. #tag -> Named}.
  cls compile: 'peek [ ^store contents last ]'.
  a := cls new. a push: 1; push: 2; push: 3; name: 'a'.
  b := cls new. b push: 9; name: 'b'.
  {a contents. b contents. a peek} printNl.
  '--- remplacement avec migration' displayNl.
  cls replace: #store with: ListStore.
  cls allInstVarNames printNl.
  (cls layout componentAt: #store) printNl.
  {a contents. b contents. a pop. a contents. a peek. a name} printNl.
  cls new push: 5; contents.
  (cls new push: 5; push: 6; yourself) contents printNl.
  (cls includesSelector: #migrateFrom:) printNl.
  '--- remplacement sans migration : champs gardés par nom' displayNl.
  cls replace: #tag with: Shouty.
  {a name. b name} printNl.
  '--- migration qui échoue : rien ne change' displayNl.
  (try value: [cls replace: #store with: BadStore]) displayNl.
  {(cls layout componentAt: #store) name. a contents. b contents. a peek. cls allInstVarNames} printNl.
  '--- refus' displayNl.
  (try value: [cls replace: #nope with: ListStore]) displayNl.
  (try value: [cls replace: #store with: Object]) displayNl.
  (cls layout componentAt: #store) printNl.
  '--- retrait' displayNl.
  cls removeSlot: #tag.
  {cls allInstVarNames. a respondsTo: #name. a contents} printNl.
  (try value: [cls removeSlot: #store]) displayNl
]
