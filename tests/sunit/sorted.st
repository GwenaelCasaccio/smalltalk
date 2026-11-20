"SortedCollection (tableau trié : add: par dichotomie, après les éléments égaux ; addAll: en un tri),
 asSortedCollection, asSortedCollection:, asSet ; OrderedCollection>>remove: par removeIndex:
 (migré de tests/stl/22-sorted.st)"
TestCase subclass: SortedCollectionTest [
  | s |
  setUp [ s := #(5 3 9 1 7 3) asSortedCollection ]
  ascending: aCollection [ ^(2 to: aCollection size) allSatisfy: [:i | (aCollection at: i - 1) <= (aCollection at: i)] ]

  testCreatedSorted [ (self expect: s asArray) to equal: #(1 3 3 5 7 9) ]
  testAddKeepsTheOrder [
    s add: 4; add: 0; add: 10.
    (self expect: s asArray) to equal: #(0 1 3 3 4 5 7 9 10).
    (self expect: {s first. s last. s size. s median. s at: 3}) to equal: #(0 10 9 4 3)
  ]
  testEnumeration [
    (self expect: (s collect: [:x | x * 2])) to beKindOf: OrderedCollection; equal: #(2 6 6 10 14 18) asOrderedCollection.
    (self expect: (s select: [:x | x odd]) asArray) to equal: #(1 3 3 5 7 9).
    (self expect: s) to include: 7
  ]
  testRemove [
    s remove: 3.
    (self expect: s asArray) to equal: #(1 3 5 7 9).
    (self expect: s removeFirst) to equal: 1.
    (self expect: s removeLast) to equal: 9.
    (self expect: s asArray) to equal: #(3 5 7)
  ]
  testSortBlock [
    | t |
    t := #(5 3 9 1) asSortedCollection: [:a :b | a >= b].
    (self expect: t asArray) to equal: #(9 5 3 1).
    t sortBlock: [:a :b | a <= b].
    (self expect: t asArray) to equal: #(1 3 5 9).
    t := (SortedCollection sortBlock: [:a :b | a size <= b size]) addAll: #('ccc' 'a' 'bb' 'dd' 'e'); yourself.
    (self expect: t asArray) to equal: #('a' 'e' 'bb' 'dd' 'ccc')
  ]
  "stable : à clé égale, l'ordre d'insertion est gardé (un par un, et en un tri pour addAll:)"
  testStableOneByOne [
    | t |
    t := SortedCollection sortBlock: [:a :b | (a at: 1) <= (b at: 1)].
    t add: #(2 #a); add: #(1 #b); add: #(2 #c); add: #(1 #d); add: #(2 #e).
    (self expect: (t collect: [:p | p at: 2]) asArray) to equal: #(#b #d #a #c #e)
  ]
  testStableAddAll [
    | t |
    t := SortedCollection sortBlock: [:a :b | (a at: 1) <= (b at: 1)].
    t addAll: {#(2 #a). #(1 #b). #(2 #c). #(1 #d). #(2 #e). #(0 #f). #(1 #g). #(2 #h). #(0 #i)}.
    (self expect: (t collect: [:p | p at: 2]) asArray) to equal: #(#f #i #b #d #g #a #c #e #h)
  ]
  testCopiesKeepTheSortBlock [
    | t |
    t := #(3 1 2) asSortedCollection: [:a :b | a >= b].
    (self expect: (t copy add: 5; yourself) asArray) to equal: #(5 3 2 1).
    (self expect: (t , #(0 4)) asArray) to equal: #(4 3 2 1 0).
    (self expect: t asArray) to equal: #(3 2 1)
  ]
  testStrings [ (self expect: #('poire' 'abricot' 'banane') asSortedCollection asArray) to equal: #('abricot' 'banane' 'poire') ]
  testEmpty [ (self expect: SortedCollection new) to beEmpty ]
  "beaucoup d'éléments, ajoutés un par un ou d'un coup"
  testManyOneByOne [
    | big |
    big := SortedCollection new.
    1 to: 500 do: [:i | big add: i * 7919 \\ 1009].
    (self expect: big) to haveSize: 500.
    (self expect: (self ascending: big)) to beTrue
  ]
  testManyAtOnce [ (self expect: (self ascending: ((1 to: 500) asArray collect: [:i | i * 7919 \\ 1009]) asSortedCollection)) to beTrue ]
  refusedInsertions [ ^#(#addFirst: #addLast:) ]
  testRefused: aSelector [
    <data: #refusedInsertions>
    (self expect: [s perform: aSelector with: 1]) to raise: Error withMessage: 'This method should not be called for instances of this class'
  ]
  testAtPutRefused [ (self expect: [s at: 1 put: 99]) to raise: Error withMessage: 'This method should not be called for instances of this class' ]
  testAsSet [
    (self expect: #(1 2 2 3 3 3) asSet) to haveSize: 3.
    (self expect: #(1 2 2 3) asSet) to include: 2.
    (self expect: 'hello' asSet) to haveSize: 4.
    (self expect: #(3 1 2 1) asOrderedCollection asSet asSortedCollection asArray) to equal: #(1 2 3)
  ]
  testOrderedCollectionRemove [
    | r |
    r := #(1 2 3 2 4) asOrderedCollection.
    (self expect: (r remove: 2)) to equal: 2.
    (self expect: r asArray) to equal: #(1 3 2 4).
    (self expect: (r remove: 9 ifAbsent: [#absent])) to equal: #absent.
    r remove: 4. r remove: 1.
    (self expect: r asArray) to equal: #(3 2)
  ]
  "includes: par dichotomie : doublons, absents aux bords, ordre décroissant, éléments égaux pour
   le tri mais différents"
  testIncludesByBisection [
    | r w |
    (self expect: (s includes: 3)) to beTrue.
    (self expect: (s includes: 9)) to beTrue.
    (self expect: (s includes: 1)) to beTrue.
    (self expect: (s includes: 0)) to beFalse.
    (self expect: (s includes: 4)) to beFalse.
    (self expect: (s includes: 10)) to beFalse.
    (self expect: (SortedCollection new includes: 1)) to beFalse.
    r := SortedCollection sortBlock: [:a :b | a >= b].
    r addAll: #(5 1 9 3).
    (self expect: (r includes: 9)) to beTrue.
    (self expect: (r includes: 4)) to beFalse.
    w := SortedCollection sortBlock: [:a :b | a size <= b size].
    w addAll: #('bb' 'aa' 'c' 'dd').
    (self expect: (w includes: 'aa')) to beTrue.
    (self expect: (w includes: 'dd')) to beTrue.
    (self expect: (w includes: 'zz')) to beFalse.
    (self expect: (w includes: 'c')) to beTrue
  ]
]
