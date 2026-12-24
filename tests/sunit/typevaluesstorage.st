"Les types comme valeurs, étape 9 (#246) : représentation des données choisie par le type."

TestCase subclass: TypeValuesStorageTest [
  testKindChosenByType [
    (self expect: (Array ofType: 'Character' new: 3) storageKind) to equal: #string.
    (self expect: (Array ofType: 'Integer' new: 3) storageKind) to equal: #bytes.
    (self expect: (Array ofType: 'Integer where [:n | n >= 0]' new: 3) storageKind) to equal: #bytes.
    (self expect: (Array ofType: 'Integer | nil' new: 3) storageKind) to equal: #general.
    (self expect: (Array ofType: 'Float' new: 3) storageKind) to equal: #general.
    (self expect: (Array ofType: 'String' new: 3) storageKind) to equal: #general.
    (self expect: (Array ofType: 'Character' new: 2) asArray) to equal: {Character value: 0. Character value: 0}.
    (self expect: (Array ofType: 'Integer' new: 2) asArray) to equal: #(0 0).
    (self expect: (Array ofType: 'Float' new: 2) asArray) to equal: #(nil nil)
  ]
  testFallbackKeepsBehaviour [
    | a b |
    a := Array ofType: 'Character' withAll: 'abc'.
    (self expect: a storageKind) to equal: #string.
    a at: 2 put: 7.
    (self expect: a storageKind) to equal: #general.
    (self expect: a asArray) to equal: {$a. 7. $c}.
    b := Array ofType: 'Integer' withAll: #(1 2 3).
    b at: 1 put: 300.
    (self expect: b storageKind) to equal: #general.
    (self expect: b asArray) to equal: #(300 2 3).
    b := Array ofType: 'Integer' withAll: #(1 2 3).
    b at: 3 put: -1.
    (self expect: b asArray) to equal: #(1 2 -1).
    a := Array ofType: 'Character' new: 1.
    a at: 1 put: (Character value: 300).
    (self expect: (a at: 1) value) to equal: 300.
    (self expect: a storageKind) to equal: #general
  ]
  testArrayProtocol [
    | a c |
    a := Array ofType: 'Integer' withAll: #(5 6 7).
    (self expect: [a at: 0]) to raise: Error.
    (self expect: [a at: 4 put: 1]) to raise: Error.
    (self expect: [a at: nil]) to raise: Error.
    (self expect: a size) to equal: 3.
    (self expect: (a collect: [:x | x * 2])) to equal: #(10 12 14).
    (self expect: (a inject: 0 into: [:s :x | s + x])) to equal: 18.
    c := a copy.
    c at: 1 put: 1000.
    (self expect: (a at: 1)) to equal: 5.
    (self expect: c storageKind) to equal: #general.
    (self expect: a storageKind) to equal: #bytes.
    (self expect: a = (Array ofType: 'Integer' withAll: #(5 6 7))) to beTrue.
    (self expect: a hash) to equal: (Array ofType: 'Integer' withAll: #(5 6 7)) hash.
    (self expect: a printString) to equal: 'TypedArray<Integer>(5 6 7)'
  ]
  testBecomeAndIdentity [
    | a b |
    a := Array ofType: 'Integer' withAll: #(1 2).
    b := Array with: 9.
    a become: b.
    (self expect: b storageKind) to equal: #bytes.
    (self expect: a) to equal: #(9).
    (self expect: (b at: 2)) to equal: 2
  ]
  testMemoryGain [
    | n arr typed |
    n := 10000.
    arr := Array new: n withAll: $a.
    typed := Array ofType: 'Character' new: n.
    "un octet par élément au lieu d'un mot : 8 fois moins"
    (self expect: typed storage basicSize) to equal: n.
    (self expect: (typed storage class == String)) to beTrue.
    (self expect: arr basicSize) to equal: n
  ]
  testWireAndJsonRoundTrip [
    | a |
    a := Array ofType: 'Integer' withAll: #(1 2 3).
    (self expect: ('Array<Integer>' asType encode: a asArray)) to equal: #(1 2 3).
    (self expect: ('Array<Integer>' asType includes: a asArray)) to beTrue
  ]
]
