"Research track #101: census of the homogeneous collections of the heap and of their elements that
 are referenced from elsewhere (the elements a column layout would have to materialize).
   st bench/realtime/soacensus.st                 (the heap after start-up)
   st bench/sheet.st bench/realtime/soacensus.st  (after a bench, if it keeps its data)
 A candidate is an Array (hash tables' arrays included, holes allowed), or the items of an
 OrderedCollection, of at least 8 elements that are all
 instances of one class with named fields only (no indexed part; not a class, symbol, string,
 number). The heap is collected twice first. An element escapes when any other object of the heap refers to it (another collection,
 a field, a context), counted over the whole heap."
Eval [
  | eligible owner elements counts excluded byClass nColl nElem nEsc t0 walked |
  Smalltalk gcAtOnce; gcAtOnce.
  t0 := Delay millisecondClock.
  eligible := [:e | e isNumber not and: [e isCharacter not and: [e isString not and: [(e isKindOf: Behavior) not and: [e instSize > 0 and: [e basicSize = 0]]]]]].
  owner := IdentityDictionary new: 400000.
  byClass := Dictionary new.
  nColl := 0.
  (HeapWalker on: nil) do: [:o | | arr lo hi c ok |
    arr := nil.
    o class == Array ifTrue: [arr := o. lo := 1. hi := o size].
    o class == OrderedCollection ifTrue: [arr := o instVarAt: 1. lo := o instVarAt: 2. hi := o instVarAt: 3].
    (arr notNil and: [hi - lo >= 7 and: [(owner includesKey: arr) not]]) ifTrue: [| n first |
      "holes (nil, the empty slots of hash tables) allowed; at least 8 elements"
      c := nil. ok := true. n := 0.
      lo to: hi do: [:i | | e |
        e := arr at: i.
        (e isNil or: [e class == EmptySlot]) ifFalse: [
          n := n + 1.
          c isNil ifTrue: [c := e class. ok := eligible value: e] ifFalse: [e class == c ifFalse: [ok := false]]]].
      (ok and: [n >= 8]) ifTrue: [
        nColl := nColl + 1.
        lo to: hi do: [:i | | e | e := arr at: i. (e isNil or: [e class == EmptySlot]) ifFalse: [
          (owner includesKey: e) ifTrue: [owner at: e put: #shared] ifFalse: [owner at: e put: arr]]].
        (byClass at: c name ifAbsentPut: [Array with: 0 with: 0 with: 0]) at: 1 put: ((byClass at: c name) at: 1) + 1]]].
  counts := IdentityDictionary new: owner size * 2.
  excluded := IdentitySet new.
  {owner. counts} do: [:d | excluded add: d; add: (d instVarAt: 1); add: (d instVarAt: 2)].
  excluded add: excluded; add: (excluded instVarAt: 1); add: ((excluded instVarAt: 1) instVarAt: 1); add: ((excluded instVarAt: 1) instVarAt: 2).
  walked := 0.
  (HeapWalker on: nil) do: [:x | | note |
    walked := walked + 1.
    note := [:v | | own | own := owner at: v ifAbsent: [nil].
      (own notNil and: [own ~~ x]) ifTrue: [counts at: v put: (counts at: v ifAbsent: [0]) + 1]].
    ((excluded includes: x) or: [x isNumber or: [x isString or: [x class == ByteArray]]]) ifFalse: [
      1 to: x instSize do: [:i | note value: (x instVarAt: i)].
      1 to: x basicSize do: [:i | note value: (x basicAt: i)]]].
  nElem := 0. nEsc := 0.
  owner keysAndValuesDo: [:e :own | | r esc |
    esc := own == #shared or: [(counts at: e ifAbsent: [0]) > 0].
    nElem := nElem + 1. esc ifTrue: [nEsc := nEsc + 1].
    r := byClass at: e class name.
    r at: 2 put: (r at: 2) + 1.
    esc ifTrue: [r at: 3 put: (r at: 3) + 1]].
  Transcript showCr: 'objects walked ' , walked printString , ', collections ' , nColl printString , ', elements ' , nElem printString ,
    ', escaped ' , nEsc printString , ', ms ' , (Delay millisecondClock - t0) printString.
  ((byClass keys asSortedCollection: [:a :b | ((byClass at: a) at: 2) >= ((byClass at: b) at: 2)]) asArray first: (byClass size min: 25)) do: [:k | | r |
    r := byClass at: k.
    Transcript showCr: k , ' collections ' , (r at: 1) printString , ' elements ' , (r at: 2) printString , ' escaped ' , (r at: 3) printString]
]
