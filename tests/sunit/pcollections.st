"Collections persistantes (41-pcollections.st) : PList, PVector, PMap, PSet, PSortedMap, PSortedSet ;
 comparées à des collections ordinaires sur des suites d'opérations pseudo-aléatoires, anciennes
 versions intactes, puis rangées dans la base objet (chargement par morceaux, peu d'objets écrits)"
TestCase subclass: PCollectionsTest [
  | seed |
  PCollectionsTest class >> defaultTimeoutMs [ ^120000 ]
  setUp [ seed := 1 ]
  next: n [ seed := seed * 75 + 74 \\ 65537. ^seed \\ n + 1 ]

  "--- PList"
  testListBasics [
    | l |
    l := PList withAll: #(1 2 3).
    (self expect: l asArray) to equal: #(1 2 3).
    (self expect: (l copyWithFirst: 0) asArray) to equal: #(0 1 2 3).
    (self expect: l rest asArray) to equal: #(2 3).
    (self expect: (l copyWithFirst: 0) rest) to beIdenticalTo: l.
    (self expect: {l first. l last. l size. l at: 2}) to equal: #(1 3 3 2).
    (self expect: l reverse asArray) to equal: #(3 2 1).
    (self expect: (l , (PList with: 4)) asArray) to equal: #(1 2 3 4).
    (self expect: (l drop: 2) asArray) to equal: #(3).
    (self expect: (l take: 2) asArray) to equal: #(1 2).
    (self expect: (l collect: [:x | x * 10])) to equal: (PList withAll: #(10 20 30)).
    (self expect: (l select: [:x | x odd]) asArray) to equal: #(1 3).
    (self expect: PList empty isEmpty) to beTrue.
    (self expect: [PList empty first]) to raise: Error.
    (self expect: [l at: 4]) to raise: IndexOutOfRange
  ]
  testLongListHasNoRecursion [
    | l n |
    l := PList empty.
    1 to: 20000 do: [:i | l := l copyWithFirst: i].
    n := 0. l do: [:x | n := n + x].
    (self expect: {l size. n. l last}) to equal: {20000. 200010000. 1}.
    (self expect: l = l reverse reverse) to beTrue
  ]

  "--- PVector"
  testVectorAgainstOrderedCollection [
    | v ref old oldArray |
    v := PVector empty. ref := OrderedCollection new.
    1 to: 3000 do: [:step | | op |
      op := self next: 10.
      (op <= 6 or: [ref isEmpty])
        ifTrue: [v := v copyWith: step. ref add: step]
        ifFalse: [op <= 8
          ifTrue: [| i | i := self next: ref size. v := v copyAt: i put: step negated. ref at: i put: step negated]
          ifFalse: [v := v copyWithoutLast. ref removeLast]].
      step = 1500 ifTrue: [old := v. oldArray := ref asArray]].
    (self expect: v asArray) to equal: ref asArray.
    (self expect: v size) to equal: ref size.
    (self expect: ((1 to: ref size) allSatisfy: [:i | (v at: i) = (ref at: i)])) to beTrue.
    "l'ancienne version n'a pas bougé"
    (self expect: old asArray) to equal: oldArray
  ]
  testVectorLevels [
    | v w n |
    n := 40000.
    v := PVector withAll: (1 to: n) asArray.
    (self expect: v depth) to equal: 3.
    (self expect: {v at: 1. v at: 1025. v at: 33000. v last}) to equal: {1. 1025. 33000. n}.
    "même forme qu'en ajoutant un à un"
    w := PVector empty.
    1 to: 2000 do: [:i | w := w copyWith: i].
    (self expect: w) to equal: (PVector withAll: (1 to: 2000) asArray).
    (self expect: (w copyWith: 2001) last) to equal: 2001.
    "jusqu'au vide"
    1 to: 2000 do: [:i | w := w copyWithoutLast].
    (self expect: w isEmpty) to beTrue.
    (self expect: [w copyWithoutLast]) to raise: Error
  ]
  testVectorSharing [
    | v w |
    v := PVector withAll: (1 to: 100) asArray.
    w := v copyAt: 50 put: #x.
    (self expect: {v at: 50. w at: 50. w at: 49}) to equal: #(50 #x 49).
    (self expect: (w copyAt: 50 put: 50) = v) to beTrue.
    (self expect: (v copyFrom: 3 to: 5) asArray) to equal: #(3 4 5).
    (self expect: (v , #(101)) last) to equal: 101.
    (self expect: v reverse first) to equal: 100.
    (self expect: (v indexOf: 42)) to equal: 42.
    (self expect: v copy) to beIdenticalTo: v.
    (self expect: [v at: 101]) to raise: IndexOutOfRange.
    (self expect: [v add: 3]) to raise: Error.
    (self expect: [v at: 1 put: 3]) to raise: Error
  ]

  "--- PMap, PSet"
  testMapAgainstDictionary [
    | m ref old oldSize |
    m := PMap empty. ref := Dictionary new.
    1 to: 3000 do: [:step | | k |
      k := self next: 1500.
      (self next: 3) = 1
        ifTrue: [m := m copyWithoutKey: k. ref removeKey: k ifAbsent: []]
        ifFalse: [m := m copyAt: k put: step. ref at: k put: step].
      step = 1000 ifTrue: [old := m. oldSize := ref size]].
    (self expect: m size) to equal: ref size.
    (self expect: m verify) to beTrue.
    (self expect: (ref keys allSatisfy: [:k | (m at: k) = (ref at: k)])) to beTrue.
    (self expect: ((1 to: 1500) allSatisfy: [:k | (m includesKey: k) = (ref includesKey: k)])) to beTrue.
    (self expect: {old size. old verify}) to equal: {oldSize. true}.
    (self expect: (m at: -1 ifAbsent: [#absent])) to equal: #absent
  ]
  "forme canonique : mêmes entrées, même structure, quel que soit l'ordre des ajouts et retraits"
  testMapCanonicalForm [
    | a b |
    a := PMap empty. b := PMap empty.
    1 to: 300 do: [:i | a := a copyAt: i put: i].
    300 to: 1 by: -1 do: [:i | b := b copyAt: i put: i].
    1 to: 400 do: [:i | b := b copyAt: i + 1000 put: 0].
    1 to: 400 do: [:i | b := b copyWithoutKey: i + 1000].
    (self expect: a = b) to beTrue.
    (self expect: a hash) to equal: b hash.
    (self expect: b verify) to beTrue
  ]
  testMapCollisions [
    | m x |
    "même hachage sur 30 bits : nœuds de collision"
    m := PMap empty.
    1 to: 50 do: [:i | m := m copyAt: i * 1073741824 put: i].
    (self expect: {m size. m verify. m at: 3221225472}) to equal: #(50 true 3).
    x := m.
    1 to: 50 do: [:i | x := x copyWithoutKey: i * 1073741824. self assert: x verify].
    (self expect: x isEmpty) to beTrue
  ]
  testMapProtocol [
    | m |
    m := PMap withAll: {#a -> 1. #b -> 2. 'c' -> 3}.
    (self expect: (m copyAt: #a put: 1)) to beIdenticalTo: m.
    (self expect: (m copyWithoutKey: #zz)) to beIdenticalTo: m.
    (self expect: ((m collect: [:v | v * 10]) asDictionary at: #b)) to equal: 20.
    (self expect: ((m select: [:v | v odd]) keys asSortedArray: [:x :y | x printString <= y printString])) to equal: {#a. 'c'}.
    (self expect: m = (Dictionary new at: #a put: 1; at: #b put: 2; at: 'c' put: 3; yourself) asPMap) to beTrue.
    (self expect: [m at: #zz]) to raise: Error.
    (self expect: [m at: #q put: 1]) to raise: Error
  ]
  testSet [
    | s t |
    s := #(3 1 2 3) asPSet.
    t := s copyWith: 9.
    (self expect: {s size. t size. s includes: 9. t includes: 9}) to equal: #(3 4 false true).
    (self expect: (s copyWith: 1)) to beIdenticalTo: s.
    (self expect: (t difference: #(1 9)) = #(2 3) asPSet) to beTrue.
    (self expect: ((s union: #(5)) intersection: #(5 1 7)) = #(1 5) asPSet) to beTrue.
    (self expect: t verify) to beTrue
  ]

  "--- PSortedMap, PSortedSet"
  testSortedMapAgainstDictionary [
    | t ref range |
    t := PSortedMap empty. ref := Dictionary new.
    1 to: 3000 do: [:step | | k |
      k := self next: 1000.
      (self next: 3) = 1
        ifTrue: [t := t copyWithoutKey: k. ref removeKey: k ifAbsent: []]
        ifFalse: [t := t copyAt: k put: step. ref at: k put: step]].
    (self expect: {t size. t verify}) to equal: {ref size. true}.
    (self expect: t keys) to equal: (ref keys asArray sort; yourself).
    (self expect: (ref keys allSatisfy: [:k | (t at: k) = (ref at: k)])) to beTrue.
    (self expect: t depth <= 14) to beTrue.
    (self expect: {t firstKey. t lastKey}) to equal: {ref keys asArray min. ref keys asArray max}.
    range := OrderedCollection new.
    t from: 100 to: 120 keysAndValuesDo: [:k :v | range add: k].
    (self expect: range asArray) to equal: ((ref keys select: [:k | k between: 100 and: 120]) asArray sort; yourself)
  ]
  testSortedSet [
    | s r |
    s := #(5 3 8 1) asPSortedSet.
    (self expect: s asArray) to equal: #(1 3 5 8).
    (self expect: {s first. s last}) to equal: #(1 8).
    (self expect: (s copyWithout: 3) asArray) to equal: #(1 5 8).
    (self expect: s asArray) to equal: #(1 3 5 8).
    r := OrderedCollection new. s reverseDo: [:x | r add: x].
    (self expect: r asArray) to equal: #(8 5 3 1).
    r := OrderedCollection new. s from: 2 to: 6 do: [:x | r add: x].
    (self expect: r asArray) to equal: #(3 5)
  ]

  "--- dans la base objet"
  testStoredInTheDatabase [
    | db v w m loaded batch |
    batch := ObjectDB faultBatch.
    [db := ObjectDB open: '/pcoll'.
     db transaction: [
       db at: #v put: (PVector withAll: (1 to: 3000) asArray).
       db at: #m put: (PMap withAll: ((1 to: 3000) collect: [:i | i -> (i * 2)]))].
     db closeSession.
     ObjectDB faultBatch: 8.
     "une lecture ne charge que le chemin"
     (self expect: ((db at: #v) at: 1234)) to equal: 1234.
     (self expect: ((db at: #m) at: 2345)) to equal: 4690.
     loaded := db loadedCount.
     (self expect: loaded < 60) to beTrue.
     "une nouvelle version se calcule hors transaction ; la ranger n'écrit que les nœuds neufs"
     v := db at: #v.
     w := v copyAt: 1234 put: -1.
     db transaction: [db at: #v put: w].
     (self expect: db encodedCount < 12) to beTrue.
     m := (db at: #m) copyAt: 5000 put: #new.
     db transaction: [db at: #m put: m].
     (self expect: db encodedCount < 16) to beTrue.
     (self expect: {v at: 1234. w at: 1234}) to equal: #(1234 -1).
     ObjectDB faultBatch: batch.
     "relue ailleurs"
     db := ObjectDB read: '/pcoll'.
     v := db at: #v. m := db at: #m.
     (self expect: {v size. v at: 1234. v at: 3000. m size. m at: 5000. m at: 3}) to equal: #(3000 -1 3000 3001 #new 6).
     (self expect: v asArray = ((1 to: 3000) asArray at: 1234 put: -1; yourself)) to beTrue.
     (self expect: m verify) to beTrue.
     db close]
      ensure: [ObjectDB faultBatch: batch. ObjectDB closeAllOn: '/pcoll']
  ]
  testSortedAndListInTheDatabase [
    | db t l |
    db := ObjectDB open: '/pcoll2'.
    db transaction: [
      db at: #t put: (PSortedMap withAll: ((1 to: 500) collect: [:i | (i * 7 \\ 501) -> i])).
      db at: #l put: (PList withAll: (1 to: 500))].
    db := ObjectDB read: '/pcoll2'.
    t := db at: #t. l := db at: #l.
    (self expect: {t size. t verify. t firstKey. t lastKey. l size. l first. l last}) to equal: #(500 true 1 500 500 1 500).
    db close.
    ObjectDB closeAllOn: '/pcoll2'
  ]
]
