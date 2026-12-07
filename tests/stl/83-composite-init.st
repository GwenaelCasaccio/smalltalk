"Classes par composition, étape 3 : initialisation synchronisée — new = basicNew initialize, chaque
 composant initialisé par son initialize (initialize@emplacement) dans l'ordre des dépendances
 (requires), méthode initializeComponents engendrée au montage, cycles refusés, initialize écrit
 dans le composite tenu d'appeler initializeComponents."
Component subclass: Config [
  | settings |
  initialize [ InitLog add: #config. settings := Dictionary new. settings at: #size put: 3 ]
  setting: k [ ^settings at: k ]
]
Component subclass: Cache [
  | slots |
  initialize [ InitLog add: #cache. slots := Array new: (self setting: #size) ]
  cacheSize [ ^slots size ]
  Cache class >> requires [ ^#(#setting:) ]
]
Component subclass: Front [
  | label |
  initialize [ InitLog add: #front. label := 'front of ' , self cacheSize printString ]
  label [ ^label ]
  Front class >> requires [ ^#(#cacheSize) ]
]
Component subclass: Plain [
  | n |
  n [ ^n ]
  bump [ n := (n ifNil: [0]) + 1 ]
]
Component subclass: PingA [
  initialize [ ]
  a [ ^1 ]
  PingA class >> requires [ ^#(#b) ]
]
Component subclass: PingB [
  initialize [ ]
  b [ ^2 ]
  PingB class >> requires [ ^#(#a) ]
]
Eval [
  | try cls x |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  Smalltalk at: #InitLog put: OrderedCollection new.
  '--- ordre des dépendances (emplacements donnés à l''envers)' displayNl.
  cls := Composite named: #Service components: {#front -> Front. #plain -> Plain. #cache -> Cache. #config -> Config}.
  cls layout initOrder printNl.
  (cls >> #initializeComponents) sourceString printNl.
  x := cls new.
  InitLog asArray printNl.
  {x label. x cacheSize. x setting: #size. x n} printNl.
  '--- initialize du composite' displayNl.
  (try value: [(Composite build: #Service) slot: #front is: Front; slot: #cache is: Cache; slot: #config is: Config;
    method: 'initialize [ InitLog add: #own ]'; mount]) displayNl.
  Smalltalk at: #InitLog put: OrderedCollection new.
  (Composite build: #Service) slot: #front is: Front; slot: #cache is: Cache; slot: #config is: Config;
    method: 'initialize [ InitLog add: #before. self initializeComponents. InitLog add: #after ]'; mount.
  cls new label printNl.
  InitLog asArray printNl.
  '--- sans initialize : rien à appeler' displayNl.
  cls := Composite named: #Counter2 components: {#plain -> Plain}.
  (cls >> #initializeComponents) sourceString printNl.
  x := cls new.
  x bump; bump.
  x n printNl.
  '--- cycle' displayNl.
  ([Composite named: #Ping components: {#a -> PingA. #b -> PingB}] on: CompositeError do: [:e | e problems]) printNl.
  (Smalltalk includesKey: #Ping) printNl
]
