"Migrations qui demandent la sémantique du code (épique #70, étape 7 ; st/kernel/88-imagezsemantic.st),
 sur l'image minimale : simulation du code de l'image (arithmétique, blocs, retour non local, allocation,
 hachage, refus), tables de hachage recalculées par l'outil pour une autre fonction de hachage des
 chaînes, clés à hachage propre par la simulation, actions différées notées dans l'image. Le système
 entier : tests/stl/88-imagesemantic.st."
TestCase subclass: ImageSemanticTest [
  | b |
  ImageSemanticTest class >> defaultTimeoutMs [ ^60000 ]
  "image minimale + Point (x y), Dictionary du noyau (Empty), une clé à hachage propre"
  setUp [
    | e |
    b := ImageBuilder minimal.
    b defineClass: 'Point' superclass: (b rootNamed: 'cls-object') ivars: #('x' 'y').
    b defineClass: 'EmptySlot' superclass: (b rootNamed: 'cls-object') ivars: #().
    b defineClass: 'Dictionary' superclass: (b rootNamed: 'cls-object') ivars: #('keys' 'values' 'count').
    b defineClass: 'IdentityDictionary' superclass: (b rootNamed: 'cls-object') ivars: #().
    b defineClass: 'ImageDeferred' superclass: (b rootNamed: 'cls-object') ivars: #().
    b defineClass: 'Key' superclass: (b rootNamed: 'cls-object') ivars: #('n').
    e := ImageEditor on: (self heapOf: b contents).
    self fixHierarchyIn: e.
    #('sum ^x + y' 'scaled: k ^(x * k) + (y * k)' 'each: aBlock aBlock value: x. aBlock value: y'
      'firstOver: n self each: [:v | v > n ifTrue: [^v]]. ^nil'
      'loop | i s | i := 0. s := 0. [i < 10] whileTrue: [i := i + 1. s := s + i]. ^s'
      'pair ^Object basicNew: 0'
      'forever ^[true] whileTrue: [x := x]'
      'fail ^self zork'
      'counter | c | c := 0. self each: [:v | c := c + v]. ^c'
      'divide ^x // y'
      'setX: v x := v')
      do: [:s | e compile: s in: 'Point'].
    e compile: 'basicNew: n <primitive: #classBasicNewSized> ^nil' in: 'Object class'.
    e compile: 'hash <primitive: #stringHash> ^0' in: 'String'.
    e compile: 'hash ^n \\ 7' in: 'Key'.
    #('+ a <primitive: #smallIntegerAdd> ^nil' '- a <primitive: #smallIntegerSub> ^nil' '* a <primitive: #smallIntegerMul> ^nil'
      '// a <primitive: #smallIntegerFloorDiv> ^self zork' '\\ a <primitive: #smallIntegerRem> ^nil'
      '< a <primitive: #smallIntegerLt> ^nil' '> a <primitive: #smallIntegerGt> ^nil' '= a <primitive: #smallIntegerEq> ^nil')
      do: [:src | e compile: src in: 'SmallInteger'].
    e compile: 'hash ^self zork' in: 'Point'.
    b := e imageFile contents
  ]
  "IdentityDictionary sous Dictionary, Object class sous Class (les classes définies par ImageBuilder
   n'ont pas les liens dont la simulation a besoin)"
  fixHierarchyIn: e [
    | d o |
    d := e classNamed: 'Dictionary'.
    e at: (e classField: 'superclass') of: (e classNamed: 'IdentityDictionary') put: d.
    e at: (e classField: 'ivars') of: (e classNamed: 'IdentityDictionary') put: (e classField: 'ivars' of: d).
    e at: (e classField: 'fixed') of: (e classNamed: 'IdentityDictionary') put: (e classField: 'fixed' of: d).
    "variable de classe Empty de Dictionary"
    o := e newObject: (e classNamed: 'EmptySlot') format: 0 contents: #() frozen: false.
    e at: (e classField: 'cvars') of: d put: (e newObject: (e rootNamed: 'cls-array') format: 0
      contents: {e newObject: (e rootNamed: 'cls-assoc') format: 0 contents: {e internSymbol: 'Empty'. o} frozen: false} frozen: false).
    "variable de classe Actions d'ImageDeferred"
    e at: (e classField: 'cvars') of: (e classNamed: 'ImageDeferred') put: (e newObject: (e rootNamed: 'cls-array') format: 0
      contents: {e newObject: (e rootNamed: 'cls-assoc') format: 0 contents: {e internSymbol: 'Actions'. e nilAddress} frozen: false} frozen: false)
  ]
  heapOf: bytes [ ^ImageHeap on: (ImageFile fromBytes: bytes) ]
  editor [ ^ImageEditor on: (self heapOf: b) ]
  result: e [
    | h |
    h := self heapOf: e imageFile contents.
    (self expect: (ImageVerifier on: h) verify) to equal: OrderedCollection new.
    ^h
  ]
  point: e x: x y: y [ ^e newObject: (e classNamed: 'Point') format: 0 contents: {e int: x. e int: y} frozen: false ]
  value: w [ ^ImageWords smallIntegerValue: w ]

  "--- simulation"
  testArithmeticBlocksAndReturns [
    | e s p |
    e := self editor.
    s := ImageSimulator on: e.
    p := self point: e x: 3 y: 4.
    (self expect: (self value: (s send: #sum to: p with: #()))) to equal: 7.
    (self expect: (self value: (s send: #scaled: to: p with: {e int: 10}))) to equal: 70.
    (self expect: (self value: (s send: #firstOver: to: p with: {e int: 3}))) to equal: 4.
    (self expect: (s send: #firstOver: to: p with: {e int: 9})) to equal: e nilAddress.
    (self expect: (self value: (s send: #loop to: p with: #()))) to equal: 55.
    (self expect: (self value: (s send: #counter to: p with: #()))) to equal: 7.
    (self expect: (self value: (s send: #divide to: (self point: e x: -7 y: 2) with: #()))) to equal: -4
  ]
  testAllocationAndWrites [
    | e s p o h |
    e := self editor.
    s := ImageSimulator on: e.
    p := self point: e x: 1 y: 2.
    o := s send: #pair to: p with: #().
    (self expect: (e classOf: o)) to equal: (e rootNamed: 'cls-object').
    s send: #setX: to: p with: {e int: 42}.
    (self expect: (e field: 1 of: p)) to equal: (e int: 42).
    h := self result: e.
    (self expect: h objectCount > 0) to equal: true
  ]
  testRefusals [
    | e s p |
    e := self editor.
    s := ImageSimulator on: e.
    p := self point: e x: 1 y: 2.
    (self expect: [s send: #fail to: p with: #()]) to raise: ImageMigrationError.
    s budget: 1000.
    (self expect: [s send: #forever to: p with: #()]) to raise: ImageMigrationError.
    (self expect: ([s send: #fail to: p with: #()] on: ImageMigrationError do: [:x | x return: x messageText]))
      to equal: 'image: simulation: a Point does not understand #zork'.
    (self expect: [s send: #divide to: (self point: e x: 1 y: 0) with: #()]) to raise: ImageMigrationError
  ]
  "même hachage des chaînes que le runtime"
  testStringHashOfTheRuntime [
    | e s w |
    #('' 'a' 'abc' 'une chaîne plus longue, avec des accents : éàü') do: [:t |
      (self expect: (ImageRehasher djb2 value: t)) to equal: t hash].
    e := self editor.
    s := ImageSimulator on: e.
    w := e newObject: (e rootNamed: 'cls-string') format: 1 contents: 'abc' frozen: false.
    (self expect: (self value: (s send: #hash to: w with: #()))) to equal: 'abc' hash
  ]

  "--- tables de hachage"
  "dictionnaire de l'image, rangé comme Dictionary>>at:put: le ferait avec la fonction aBlock"
  dictionary: e keys: keyWords hash: aBlock class: aName [
    | n keys values d r empty |
    n := 32.
    r := ImageRehasher on: e.
    r prepare.
    empty := (e fieldsOf: (e classField: 'cvars' of: (e classNamed: 'Dictionary'))) first.
    empty := e field: 2 of: empty.
    keys := Array new: n withAll: empty. values := Array new: n withAll: e nilAddress.
    keyWords doWithIndex: [:k :i | | s |
      s := ((aBlock value: k) bitAnd: 1073741823) * 40503 \\ n + 1.
      [(keys at: s) = empty] whileFalse: [s := s \\ n + 1].
      keys at: s put: k. values at: s put: (e int: i)].
    d := e newObject: (e classNamed: aName) format: 0 contents: {
      e newObject: (e rootNamed: 'cls-array') format: 0 contents: keys frozen: false.
      e newObject: (e rootNamed: 'cls-array') format: 0 contents: values frozen: false.
      e int: keyWords size} frozen: false.
    ^d
  ]
  fnv [ ^[:bytes | | h | h := 2166136261. bytes do: [:c | h := ((h bitXor: c value) * 16777619) bitAnd: 4294967295]. h bitAnd: 1073741823] ]
  strings: e [ ^(1 to: 20) collect: [:i | e newObject: (e rootNamed: 'cls-string') format: 1 contents: 'key' , i printString frozen: false] ]
  testStringKeysForAnotherHashFunction [
    | e d keys r found h |
    e := self editor.
    keys := self strings: e.
    "rangée par une autre fonction (FNV) : l'image d'un runtime d'avant"
    d := self dictionary: e keys: keys hash: [:k | self fnv value: (e bytesOf: k)] class: 'Dictionary'.
    r := ImageRehasher on: e.
    found := (keys select: [:k | (r lookup: k in: d) notNil]) size.
    (self expect: found < keys size) to equal: true.
    (self expect: (e rehashCollections: nil)) to equal: #(1 0 0).
    found := keys select: [:k | (r lookup: k in: d) notNil].
    (self expect: found size) to equal: keys size.
    (self expect: (keys collect: [:k | self value: (r lookup: k in: d)])) to equal: (1 to: keys size) asArray.
    h := self result: e.
    (self expect: (((ImageJournal of: h image) linesAt: 'step') includes: 'rehash collections 1 unresolved 0')) to equal: true
  ]
  testIdentityAndIntegerKeys [
    | e d ks r |
    e := self editor.
    ks := (self strings: e) , ((1 to: 10) collect: [:i | e int: i * 1000003]).
    d := self dictionary: e keys: ks hash: [:k | (ImageWords isSmallInteger: k) ifTrue: [7] ifFalse: [(e oidOf: k) * 3]] class: 'IdentityDictionary'.
    e rehashCollections: self fnv.
    r := ImageRehasher on: e.
    (self expect: (ks allSatisfy: [:k | (r lookup: k in: d) notNil])) to equal: true.
    self result: e
  ]
  "clés à hachage propre : hash simulé ; hash en erreur : action différée"
  testOwnHashSimulatedOrDeferred [
    | e ks d r p d2 |
    e := self editor.
    ks := (1 to: 12) collect: [:i | e newObject: (e classNamed: 'Key') format: 0 contents: {e int: i} frozen: false].
    d := self dictionary: e keys: ks hash: [:k | 0] class: 'Dictionary'.
    p := self point: e x: 1 y: 1.
    d2 := self dictionary: e keys: {p} hash: [:k | 5] class: 'Dictionary'.
    e compile: 'rehash ^self' in: 'Dictionary'.
    (self expect: (e rehashCollections: nil)) to equal: #(0 1 1).
    r := ImageRehasher on: e.
    r otherHash: [:w | (ImageWords smallIntegerValue: (e field: 1 of: w)) \\ 7].
    (self expect: (ks allSatisfy: [:k | (r lookup: k in: d) notNil])) to equal: true.
    (self expect: (self deferredOf: e) size) to equal: 1.
    (self expect: (e stringOf: (e field: 1 of: (self deferredOf: e) first))) to equal: 'rehash collections'.
    self result: e
  ]
  deferredOf: e [
    | a |
    a := (e fieldsOf: (e classField: 'cvars' of: (e classNamed: 'ImageDeferred'))) first.
    ^e fieldsOf: (e field: 2 of: a)
  ]
  testDeferredActionsAreAppended [
    | e entries |
    e := self editor.
    e defer: #step onInstancesOf: 'Point' named: 'first'.
    e defer: #reset onClass: 'Point' named: 'second'.
    entries := self deferredOf: e.
    (self expect: (entries collect: [:x | e stringOf: (e field: 1 of: x)])) to equal: #('first' 'second').
    (self expect: (entries collect: [:x | e stringOf: (e field: 4 of: x)])) to equal: #('pending' 'pending').
    (self expect: (e fieldsOf: (e field: 2 of: entries last))) to equal: {e classNamed: 'Point'}.
    self result: e
  ]
]
