"unités: 350000 — file à deux bouts composée (Rows : composants Ring, Walking, Showing ; plan des composites, étape 8) : montage compris (≈ 75 M instructions, ≈ 210 par unité), puis 50 fois 2000 add:, do:, 2000 at:, 1000 removeFirst ; même travail que ocollection"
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
Eval [ | oc s | s := 0. 1 to: 50 do: [:k | oc := Rows new. 1 to: 2000 do: [:i | oc add: i]. oc do: [:e | s := s + e]. 1 to: 2000 do: [:i | s := s + (oc at: i)]. 1 to: 1000 do: [:i | s := s + oc removeFirst]] ]
