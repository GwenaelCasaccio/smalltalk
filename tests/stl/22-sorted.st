"SortedCollection (tableau trié : add: par dichotomie, après les éléments égaux ; addAll: en un tri),
 asSortedCollection, asSortedCollection:, asSet ; OrderedCollection>>remove: par removeIndex:"
Eval [
  | s t big ok r |
  s := #(5 3 9 1 7 3) asSortedCollection.
  s printNl.
  s add: 4; add: 0; add: 10.
  s printNl.
  s first printNl. s last printNl. s size printNl. s median printNl.
  (s at: 3) printNl.
  (s collect: [:x | x * 2]) printNl.
  (s select: [:x | x odd]) printNl.
  (s includes: 7) printNl.
  s remove: 3. s printNl.
  s removeFirst printNl. s removeLast printNl. s printNl.
  "ordre décroissant, changement de critère"
  t := #(5 3 9 1) asSortedCollection: [:a :b | a >= b].
  t printNl.
  t sortBlock: [:a :b | a <= b].
  t printNl.
  (SortedCollection sortBlock: [:a :b | a size <= b size]) addAll: #('ccc' 'a' 'bb' 'dd' 'e'); yourself; printNl.
  "stable : à clé égale, l'ordre d'insertion est gardé"
  t := SortedCollection sortBlock: [:a :b | (a at: 1) <= (b at: 1)].
  t add: #(2 #a); add: #(1 #b); add: #(2 #c); add: #(1 #d); add: #(2 #e).
  (t collect: [:p | p at: 2]) printNl.
  t := SortedCollection sortBlock: [:a :b | (a at: 1) <= (b at: 1)].
  t addAll: {#(2 #a). #(1 #b). #(2 #c). #(1 #d). #(2 #e). #(0 #f). #(1 #g). #(2 #h). #(0 #i)}.
  (t collect: [:p | p at: 2]) printNl.
  "copies : même critère"
  t := #(3 1 2) asSortedCollection: [:a :b | a >= b].
  (t copy add: 5; yourself) printNl.
  (t , #(0 4)) printNl.
  t printNl.
  "chaînes, SortedCollection vide"
  #('poire' 'abricot' 'banane') asSortedCollection asArray printNl.
  SortedCollection new isEmpty printNl.
  "beaucoup d'éléments, ajoutés un par un ou d'un coup"
  big := SortedCollection new.
  1 to: 500 do: [:i | big add: i * 7919 \\ 1009].
  ok := true.
  2 to: big size do: [:i | (big at: i - 1) <= (big at: i) ifFalse: [ok := false]].
  ok printNl. big size printNl.
  big := (1 to: 500) asArray collect: [:i | i * 7919 \\ 1009].
  big := big asSortedCollection.
  ok := true.
  2 to: big size do: [:i | (big at: i - 1) <= (big at: i) ifFalse: [ok := false]].
  ok printNl.
  "insertions refusées"
  #(#addFirst: #addLast:) do: [:sel |
    r := [s perform: sel with: 1. #accepte] on: Error do: [:e | e messageText].
    r printNl].
  r := [s at: 1 put: 99. #accepte] on: Error do: [:e | e messageText].
  r printNl.
  "asSet"
  #(1 2 2 3 3 3) asSet size printNl.
  (#(1 2 2 3) asSet includes: 2) printNl.
  ('hello' asSet size) printNl.
  (#(3 1 2 1) asOrderedCollection asSet asSortedCollection asArray) printNl.
  "OrderedCollection>>remove: (removeIndex:)"
  r := #(1 2 3 2 4) asOrderedCollection.
  (r remove: 2) printNl. r printNl.
  (r remove: 9 ifAbsent: [#absent]) printNl.
  r remove: 4. r remove: 1. r printNl
]
