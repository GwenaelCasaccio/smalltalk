"Are We Fast Yet core library, ported from its SOM version (benchmarks/SOM/Core: Vector,
 Dictionary, IdentityDictionary, Set, IdentitySet). MIT licence: see bench/awfy/LICENSE.

 AWFY's rule is that every language runs the macro benchmarks on this same small library, so
 that they measure the language and not its collections. Indices are 1-based as in SOM; a Vector allocates its storage at its first store, as in SOM. SOM's
 customHash is #hash here (a benchmark class that is a dictionary key defines #hash), and SOM's
 unsigned shift hash >>> 16 is bitShift: -16 (hashes are non-negative)."

Object subclass: AwfyVector [
  | firstIdx lastIdx storage |
  AwfyVector class >> new [ ^self new: 0 ]
  AwfyVector class >> new: initialSize [ ^self basicNew initialize: initialSize ]
  AwfyVector class >> with: elem [ | newVector |
    newVector := self new: 1.
    newVector append: elem.
    ^newVector ]
  initialize: size [
    firstIdx := 1.
    lastIdx := 1.
    size = 0 ifFalse: [storage := Array new: size] ]
  at: index [
    (storage == nil or: [index > storage size]) ifTrue: [^nil].
    ^storage at: index ]
  at: index put: val [
    storage == nil
      ifTrue: [storage := Array new: (index max: 10)]
      ifFalse: [
        index > storage size ifTrue: [ | newLength newStorage |
          newLength := storage size.
          [newLength < index] whileTrue: [newLength := newLength * 2].
          newStorage := Array new: newLength.
          1 to: storage size do: [:i | newStorage at: i put: (storage at: i)].
          storage := newStorage]].
    storage at: index put: val.
    lastIdx < (index + 1) ifTrue: [lastIdx := index + 1] ]
  append: element [
    storage == nil
      ifTrue: [storage := Array new: 10]
      ifFalse: [
        lastIdx > storage size ifTrue: [ | newStorage |
          newStorage := Array new: 2 * storage size.
          1 to: storage size do: [:i | newStorage at: i put: (storage at: i)].
          storage := newStorage]].
    storage at: lastIdx put: element.
    lastIdx := lastIdx + 1.
    ^self ]
  isEmpty [ ^lastIdx = firstIdx ]
  forEach: aBlock [ firstIdx to: lastIdx - 1 do: [:i | aBlock value: (storage at: i)] ]
  hasSome: aBlock [
    firstIdx to: lastIdx - 1 do: [:i | (aBlock value: (storage at: i)) ifTrue: [^true]].
    ^false ]
  getOne: aBlock [
    firstIdx to: lastIdx - 1 do: [:i | | e | e := storage at: i. (aBlock value: e) ifTrue: [^e]].
    ^nil ]
  first [ self isEmpty ifTrue: [^nil]. ^storage at: firstIdx ]
  removeFirst [
    self isEmpty ifTrue: [^nil].
    firstIdx := firstIdx + 1.
    ^storage at: firstIdx - 1 ]
  removeAll [
    firstIdx := 1.
    lastIdx := 1.
    storage == nil ifFalse: [storage := Array new: storage size] ]
  remove: object [ | newArray newLast found |
    (storage == nil or: [self isEmpty]) ifTrue: [^false].
    newArray := Array new: self capacity.
    newLast := 1.
    found := false.
    self forEach: [:it |
      it == object
        ifTrue: [found := true]
        ifFalse: [newArray at: newLast put: it. newLast := newLast + 1]].
    storage := newArray.
    lastIdx := newLast.
    firstIdx := 1.
    ^found ]
  size [ ^lastIdx - firstIdx ]
  capacity [ storage == nil ifTrue: [^0] ifFalse: [^storage size] ]
  swap: i with: j [ | t | t := storage at: i. storage at: i put: (storage at: j). storage at: j put: t ]
  sort: aBlock [ self size > 0 ifTrue: [self sort: firstIdx to: lastIdx - 1 with: aBlock] ]
  sort: i to: j with: sorter [ | di dij dj tt ij k l n |
    "Squeak's quicksort, as in SOM (SOM's default sort without a block is not ported)."
    (n := j + 1 - i) <= 1 ifTrue: [^self].
    di := storage at: i.
    dj := storage at: j.
    (sorter value: di value: dj) ifFalse: [self swap: i with: j. tt := di. di := dj. dj := tt].
    n > 2 ifTrue: [
      ij := (i + j) // 2.
      dij := storage at: ij.
      (sorter value: di value: dij)
        ifTrue: [(sorter value: dij value: dj) ifFalse: [self swap: j with: ij. dij := dj]]
        ifFalse: [self swap: i with: ij. dij := di].
      n > 3 ifTrue: [
        k := i.
        l := j.
        [[l := l - 1. k <= l and: [sorter value: dij value: (storage at: l)]] whileTrue.
         [k := k + 1. k <= l and: [sorter value: (storage at: k) value: dij]] whileTrue.
         k <= l] whileTrue: [self swap: k with: l].
        self sort: i to: l with: sorter.
        self sort: k to: j with: sorter]] ]
]

Object subclass: AwfyDictEntry [
  | hash key value next |
  AwfyDictEntry class >> new: aHash key: aKey value: aValue next: anEntry [
    ^self new init: aHash key: aKey value: aValue next: anEntry ]
  init: aHash key: aKey value: aValue next: anEntry [ hash := aHash. key := aKey. value := aValue. next := anEntry ]
  hash [ ^hash ]
  key [ ^key ]
  value [ ^value ]
  value: v [ value := v ]
  next [ ^next ]
  next: e [ next := e ]
  match: aHash key: aKey [ ^hash = aHash and: [key = aKey] ]
]

AwfyDictEntry subclass: AwfyIdEntry [
  match: aHash key: aKey [ ^hash = aHash and: [key == aKey] ]
]

Object subclass: AwfyDictionary [
  | buckets size |
  AwfyDictionary class >> new [ ^self new: 16 ]
  AwfyDictionary class >> new: n [ ^self basicNew init: n ]
  init: n [ buckets := Array new: n. size := 0 ]
  hash: key [ | h |
    key isNil ifTrue: [^0].
    h := key hash.
    ^h bitXor: (h bitShift: -16) ]
  size [ ^size ]
  isEmpty [ ^size = 0 ]
  bucketIdx: h [ ^((buckets size - 1) bitAnd: h) + 1 ]
  at: aKey [ | h e |
    h := self hash: aKey.
    e := buckets at: (self bucketIdx: h).
    [e notNil] whileTrue: [
      (e match: h key: aKey) ifTrue: [^e value].
      e := e next].
    ^nil ]
  containsKey: aKey [ | h e |
    h := self hash: aKey.
    e := buckets at: (self bucketIdx: h).
    [e notNil] whileTrue: [
      (e match: h key: aKey) ifTrue: [^true].
      e := e next].
    ^false ]
  at: aKey put: aValue [ | h i current |
    h := self hash: aKey.
    i := self bucketIdx: h.
    current := buckets at: i.
    current isNil
      ifTrue: [buckets at: i put: (self newEntry: aKey value: aValue hash: h). size := size + 1]
      ifFalse: [self insertBucketEntry: aKey value: aValue hash: h head: current].
    size > buckets size ifTrue: [self resize] ]
  newEntry: aKey value: value hash: h [ ^AwfyDictEntry new: h key: aKey value: value next: nil ]
  insertBucketEntry: key value: value hash: h head: head [ | current |
    current := head.
    [true] whileTrue: [
      (current match: h key: key) ifTrue: [current value: value. ^self].
      current next isNil ifTrue: [
        size := size + 1.
        current next: (self newEntry: key value: value hash: h).
        ^self].
      current := current next] ]
  resize [ | oldStorage |
    oldStorage := buckets.
    buckets := Array new: oldStorage size * 2.
    self transferEntries: oldStorage ]
  transferEntries: oldStorage [
    1 to: oldStorage size do: [:i | | current |
      current := oldStorage at: i.
      current notNil ifTrue: [
        oldStorage at: i put: nil.
        current next isNil
          ifTrue: [buckets at: ((current hash bitAnd: buckets size - 1) + 1) put: current]
          ifFalse: [self splitBucket: oldStorage bucket: i head: current]]] ]
  splitBucket: oldStorage bucket: i head: head [ | loHead loTail hiHead hiTail current |
    current := head.
    [current notNil] whileTrue: [
      (current hash bitAnd: oldStorage size) = 0
        ifTrue: [loTail isNil ifTrue: [loHead := current] ifFalse: [loTail next: current]. loTail := current]
        ifFalse: [hiTail isNil ifTrue: [hiHead := current] ifFalse: [hiTail next: current]. hiTail := current].
      current := current next].
    loTail notNil ifTrue: [loTail next: nil. buckets at: i put: loHead].
    hiTail notNil ifTrue: [hiTail next: nil. buckets at: i + oldStorage size put: hiHead] ]
  removeAll [ buckets := Array new: buckets size. size := 0 ]
  keys [ | keys |
    keys := AwfyVector new: size.
    1 to: buckets size do: [:i | | current |
      current := buckets at: i.
      [current notNil] whileTrue: [keys append: current key. current := current next]].
    ^keys ]
  values [ | values |
    values := AwfyVector new: size.
    1 to: buckets size do: [:i | | current |
      current := buckets at: i.
      [current notNil] whileTrue: [values append: current value. current := current next]].
    ^values ]
]

AwfyDictionary subclass: AwfyIdentityDictionary [
  newEntry: aKey value: value hash: h [ ^AwfyIdEntry new: h key: aKey value: value next: nil ]
]

Object subclass: AwfySet [
  | items |
  AwfySet class >> new [ ^self new: 10 ]
  AwfySet class >> new: n [ ^self basicNew init: n ]
  collect: aBlock [ | coll | coll := AwfyVector new. self forEach: [:e | coll append: (aBlock value: e)]. ^coll ]
  init: n [ items := AwfyVector new: n ]
  forEach: aBlock [ items forEach: aBlock ]
  hasSome: aBlock [ ^items hasSome: aBlock ]
  getOne: aBlock [ ^items getOne: aBlock ]
  add: anObject [ (self contains: anObject) ifFalse: [items append: anObject] ]
  contains: anObject [ ^self hasSome: [:it | it = anObject] ]
  size [ ^items size ]
  removeAll [ items removeAll ]
]

AwfySet subclass: AwfyIdentitySet [
  contains: anObject [ ^self hasSome: [:it | it == anObject] ]
]
