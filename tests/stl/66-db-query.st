"Base objet serveur, étape 5 (#289) : index et requêtes. Collection indexée (DbIndexedSet), index
 de chemins tenus au commit (ajouts, retraits, éléments et objets traversés modifiés), requêtes
 servies par l'index ou par parcours, mêmes résultats (différentiel), objets chargés proportionnels
 au résultat, plan (explain:), transaction en cours, types, reconstruction et vérification."
Object subclass: QAddress [
  | city |
  QAddress class >> classTypes [ <ivar: #city type: 'String'> ]
  city [ ^city ] city: x [ city := x ]
]
Object subclass: QPerson [
  | name age address |
  QPerson class >> classTypes [ <ivar: #name type: 'String'> <ivar: #age type: 'Integer'> <ivar: #address type: 'QAddress'> ]
  QPerson class >> name: n age: a city: c [ ^self new setName: n age: a address: (QAddress new city: c; yourself) ]
  setName: n age: a address: x [ name := n. age := a. address := x ]
  name [ ^name ] age [ ^age ] age: x [ age := x ] address [ ^address ]
  printOn: aStream [ aStream nextPutAll: name ]
]
Object subclass: Q [
  Q class >> names: aCollection [ ^(aCollection collect: [:p | p name]) asArray sort: [:a :b | a <= b]; yourself ]
  Q class >> same: aBlock in: idx and: plain [
    ^(self names: (idx select: aBlock)) = (self names: (plain select: aBlock))
  ]
]

Eval [
  | db c plain cities blocks r before n v |
  Processor timeSlice: 0.
  db := ObjectDB open: '/query'.
  cities := #('Paris' 'Lyon' 'Nantes' 'Lille' 'Brest').
  db transaction: [
    c := DbIndexedSet of: QPerson.
    c index: #(age); index: 'address city'.
    plain := DbIndexedSet new.
    1 to: 300 do: [:i | | p |
      p := QPerson name: 'p' , (i printString: 10) age: i \\ 90 city: (cities at: i \\ 5 + 1).
      c add: p. plain add: p].
    db at: #people put: c.
    db at: #plain put: plain].
  "index tenus au commit"
  db begin.
  c := db at: #people. plain := db at: #plain.
  c printNl.
  c size printNl.
  "plan"
  (c explain: [:p | p age = 30]) printNl.
  (c explain: [:p | p address city = 'Lyon']) printNl.
  (c explain: [:p | (p age >= 10) & (p age < 20)]) printNl.
  (c explain: [:p | (p age between: 10 and: 12) & (p name = 'p17')]) printNl.
  "an index serves = nil; isNil is compiled inline (#659): the witness never sees it, the block scans"
  (c explain: [:p | p age = nil]) printNl.
  (c explain: [:p | p age isNil]) printNl.
  (c explain: [:p | p name = 'p17']) printNl.
  (c explain: [:p | (p age > 3) and: [p age < 5]]) printNl.
  (c explain: [:p | p age + 1 = 3]) printNl.
  "mêmes résultats avec et sans index"
  blocks := {[:p | p age = 30]. [:p | p age = 95]. [:p | p address city = 'Lyon']. [:p | (p age >= 10) & (p age < 20)].
    [:p | p age > 85]. [:p | p age <= 2]. [:p | (p age between: 10 and: 12) & (p address city = 'Brest')].
    [:p | p address city = 'Rome']. [:p | (p age > 3) and: [p age < 5]]. [:p | p age = 'x']}.
  (blocks collect: [:b | Q same: b in: c and: plain]) printNl.
  (blocks collect: [:b | (c select: b) size]) printNl.
  db abort.
  "objets chargés proportionnels au résultat : session neuve (autre processus), un objet par
   chargement"
  ObjectDB faultBatch: 1.
  r := nil. v := Semaphore new.
  [db begin. before := db session loadedCount.
   n := ((db at: #people) select: [:p | p age = 30]) size.
   r := {n. db session loadedCount - before}. db abort. v signal] fork.
  v wait. r printNl.
  r := nil.
  [db begin. before := db session loadedCount.
   n := ((db at: #plain) select: [:p | p age = 30]) size.
   r := {n. db session loadedCount - before}. db abort. v signal] fork.
  v wait. r printNl.
  ObjectDB faultBatch: 64.
  "tenue au commit : âge changé, ville d'une adresse changée (objet traversé), retrait, ajout"
  db transaction: [| p |
    c := db at: #people.
    p := c detect: [:x | x name = 'p1'].
    p age: 77.
    p address city: 'Rome'.
    c remove: (c detect: [:x | x name = 'p2']).
    c add: (QPerson name: 'neuf' age: 77 city: 'Rome')].
  db begin.
  c := db at: #people.
  (Q names: (c select: [:p | p age = 77])) printNl.
  (Q names: (c select: [:p | p address city = 'Rome'])) printNl.
  (c select: [:p | p name = 'p2']) size printNl.
  c size printNl.
  "transaction en cours : les changements non validés sont vus"
  (c detect: [:x | x name = 'p3']) age: 77.
  c add: (QPerson name: 'autre' age: 77 city: 'Rome').
  c remove: (c detect: [:x | x name = 'neuf']).
  (Q names: (c select: [:p | p age = 77])) printNl.
  db abort.
  db begin. (Q names: ((db at: #people) select: [:p | p age = 77])) printNl. db abort.
  "index ajouté à une collection remplie : rempli au commit"
  db transaction: [(db at: #people) index: #name].
  db begin. ((db at: #people) explain: [:p | p name = 'p17']) printNl. (Q names: ((db at: #people) select: [:p | p name = 'p17'])) printNl. db abort.
  "types : chemin incompris, clés non ordonnées, genre fixé par le type"
  ([(DbIndexedSet of: QPerson) index: #(adress city)] on: DbError do: [:e | e messageText]) printNl.
  ([(DbIndexedSet of: QPerson) index: #address] on: DbError do: [:e | e messageText]) printNl.
  ((DbIndexedSet of: QPerson) index: #(address city)) kind printNl.
  ((DbIndexedSet new) index: #age) kind printNl.
  "clé d'un autre genre (sans type) : refusée au commit"
  ([db transaction: [| s | s := DbIndexedSet new. s index: #city. s add: (QAddress new city: 1); add: (QAddress new city: 'x'). db at: #mixed put: s]]
    on: Error do: [:e | e class name]) printNl.
  "vérification et reconstruction : un index abîmé exprès (un élément retiré de l'index de l'âge)"
  db verifyIndexes printNl.
  db transaction: [| x | x := db at: #people. x indexes first delete: x members keys first].
  db verifyIndexes size printNl.
  db rebuildIndexes printNl.
  db verifyIndexes printNl.
  db begin. c := db at: #people.
  ((1 to: 89) allSatisfy: [:a | (Q names: (c select: [:p | p age = a])) = (Q names: (c asArray select: [:p | p age = a]))]) printNl.
  db abort.
  db keys asSortedCollection asArray printNl.
  db close.
  (ObjectDB verify: '/query') problems printNl
]
