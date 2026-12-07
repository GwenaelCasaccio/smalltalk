"Classes par composition, étape 2 : self global (le composite, liaison tardive) et local (le
 composant), noms d'emplacements dans les méthodes du composite, exports, conflits résolus
 (resolve:, exclude:, alias:, hide:), requires, envois locaux vérifiés, repli doesNotUnderstand:,
 super refusé dans un composant."
Component subclass: Store [
  | items |
  initItems [ items := OrderedCollection new ]
  add: x [ items isNil ifTrue: [local initItems]. items add: x. ^x ]
  size [ ^items isNil ifTrue: [0] ifFalse: [items size] ]
  at: i [ ^items at: i ]
  describe [ ^'store of ' , local size printString ]
]
Component subclass: Walk [
  do: aBlock [ 1 to: self size do: [:i | aBlock value: (self at: i)] ]
  collectAll: aBlock [ | r | r := OrderedCollection new. self do: [:x | r add: (aBlock value: x)]. ^r asArray ]
  describe [ ^'walker' ]
  size [ ^#walkSize ]
  Walk class >> requires [ ^#(#size #at:) ]
]
Component subclass: Fallback [
  doesNotUnderstand: aMessage [ ^{#fallback. aMessage selector} ]
]
Component subclass: Broken [
  run [ ^local missing ]
]
Eval [
  | try b cls x |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  '--- conflits' displayNl.
  (try value: [Composite named: #Bag components: {#store -> Store. #walk -> Walk}]) displayNl.
  ([Composite named: #Bag components: {#store -> Store. #walk -> Walk}] on: CompositeError do: [:e | e problems]) printNl.
  (Smalltalk includesKey: #Bag) printNl.
  '--- résolus' displayNl.
  cls := (Composite build: #Bag)
    slot: #store is: Store; slot: #walk is: Walk;
    resolve: #size with: #store; resolve: #describe with: #walk;
    alias: #storeDescription for: #describe from: #store;
    exclude: #at: from: #walk;
    method: 'count [ ^store size ]';
    method: 'fill: n [ 1 to: n do: [:i | store add: i * 10; add: i] ]';
    mount.
  (cls layout exports keys asArray sort: [:p :q | p <= q]) printNl.
  b := cls new.
  b fill: 2.
  "self global : Walk>>do: appelle size et at: du composite (ceux de Store)"
  {b size. b count. b collectAll: [:v | v + 1]} printNl.
  "local : Store>>describe appelle size@store, même si describe public vient de Walk"
  {b describe. b storeDescription. b perform: #'size@walk'. b perform: #'describe@store'} printNl.
  (cls layout originOf: #storeDescription) printNl.
  '--- méthodes du composite : emplacements par leur nom' displayNl.
  cls compile: 'twice [ store add: 1; add: 2. ^store size ]'.
  b twice printNl.
  (try value: [cls compile: 'bad [ ^store ]']) displayNl.
  (try value: [cls compile: 'bad [ store := 3 ]']) displayNl.
  (cls compile: 'shadow: store [ ^store + 1 ]') notNil printNl.
  (b shadow: 41) printNl.
  "une méthode du composite l'emporte sur les composants (pas de conflit)"
  cls compile: 'describe [ ^#mine ]'.
  b describe printNl.
  '--- remontage : la méthode du composite reste et l''emporte' displayNl.
  (Composite build: #Bag) slot: #store is: Store; slot: #walk is: Walk; resolve: #size with: #store; mount.
  {b describe. b twice. cls includesSelector: #storeDescription. b respondsTo: #at:} printNl.
  '--- composants : local, super' displayNl.
  (try value: [Store compile: 'bad [ ^super size ]']) displayNl.
  (try value: [Store compile: 'bad [ ^local ]']) displayNl.
  (try value: [Store compile: 'bad [ local := 3 ]']) displayNl.
  (try value: [Store compile: 'bad [ local size; size. ^super printString ]']) displayNl.
  (Store compile: 'shadow [ | local | local := 3. ^local + 1 ]') notNil printNl.
  Store removeSelector: #shadow.
  '--- vérifications du montage' displayNl.
  ([(Composite build: #Bag2) slot: #store is: Store; slot: #walk is: Walk; resolve: #size with: #store; resolve: #describe with: #walk; hide: #at:; mount]
    on: CompositeError do: [:e | e problems]) printNl.
  ([(Composite build: #Bag2) slot: #walk is: Walk; mount] on: CompositeError do: [:e | e problems]) printNl.
  ([(Composite build: #Bag2) slot: #b is: Broken; mount] on: CompositeError do: [:e | e problems]) printNl.
  ([(Composite build: #Bag2) slot: #store is: Store; method: 'run [ ^store nothing ]'; mount] on: CompositeError do: [:e | e problems]) printNl.
  ([(Composite build: #Bag2) slot: #store is: Store; resolve: #nope with: #store; exclude: #a from: #zz; alias: #x for: #nope from: #store; mount]
    on: CompositeError do: [:e | e problems]) printNl.
  ([(Composite build: #Bag2) slot: #store is: Store; alias: #size for: #at: from: #store; mount] on: CompositeError do: [:e | e problems]) printNl.
  ([(Composite build: #Bag2) slot: #local is: Store; mount] on: CompositeError do: [:e | e problems]) printNl.
  (Smalltalk includesKey: #Bag2) printNl.
  '--- repli doesNotUnderstand:' displayNl.
  cls := (Composite build: #Lenient) slot: #store is: Store; slot: #fb is: Fallback; mount.
  x := cls new.
  x add: 3.
  {x size. x frobnicate. x frob: 1 nicate: 2} printNl
]
