Eval [
  | oc d s a |
  oc := OrderedCollection new.
  1 to: 20 do: [:i | oc add: i * i].
  oc size printNl.
  oc first printNl.
  oc last printNl.
  oc removeFirst printNl.
  oc removeLast printNl.
  oc addFirst: 0.
  (oc at: 1) printNl.
  (oc collect: [:e | e + 1]) size printNl.
  (oc select: [:e | e even]) size printNl.
  (oc inject: 0 into: [:x :y | x + y]) printNl.
  (oc detect: [:e | e > 100] ifNone: [nil]) printNl.
  (oc includes: 49) printNl.
  (oc indexOf: 9) printNl.
  a := #(5 3 9 1 7) copy.
  a sort.
  a printNl.
  (a sort: [:x :y | x > y]) printNl.
  a printNl.
  a reverse printNl.
  (a , #(0)) printNl.
  (a copyFrom: 2 to: 4) printNl.
  (a collect: [:e | e * 2]) printNl.
  d := Dictionary new.
  1 to: 50 do: [:i | d at: i put: i * 10].
  d size printNl.
  (d at: 7) printNl.
  (d at: 99 ifAbsent: ['none']) printNl.
  (d includesKey: 50) printNl.
  d removeKey: 7.
  (d includesKey: 7) printNl.
  d size printNl.
  d := Dictionary new.
  d at: 'one' put: 1. d at: 'two' put: 2. d at: #three put: 3.
  (d at: 'two') printNl.
  s := Set new.
  s add: 3; add: 4; add: 3; add: 'x'; add: 'x'.
  s size printNl.
  (s includes: 'x') printNl.
  (1 to: 10 by: 3) asOrderedCollection printNl.
  (10 to: 1 by: -4) asArray printNl.
  (Array new: 3) printNl.
  (Array with: 1 with: 2) printNl
]

Eval [
  "nombres négatifs dans un tableau littéral, après un autre élément"
  #(1 -1 2) printNl.
  #(1 - 2) printNl.
  #(a -5 #(-6 7)) printNl
]
Eval [
  "un intervalle est immuable : at:put: et ce qui en dépend refusent clairement"
  ([(1 to: 3) at: 1 put: 5] on: Error do: [:e | e messageText]) printNl.
  ([(3 to: 1 by: -1) sort] on: Error do: [:e | e messageText]) printNl.
  ([(1 to: 3) atAllPut: 0] on: Error do: [:e | e messageText]) printNl.
  ((3 to: 1 by: -1) asArray sort; yourself) printNl.
  ((Array new: 3) atAllPut: 7; yourself) printNl.
  ([#(1 2) copy add: 3] on: Error do: [:e | e messageText]) printNl.
  (Object new respondsTo: #shouldNotImplement) printNl
]
