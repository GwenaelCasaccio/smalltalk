"OrderedCollection utilisée comme file (addLast: puis removeFirst) : le tableau reste borné (avant,
 grow doublait à chaque remplissage, même presque vide : la file d'un vat ou des Delay grandissait
 sans fin) ; l'ordre est gardé à travers grow, addFirst: et add:beforeIndex:"
Eval [
  | q cap ok s |
  q := OrderedCollection new.
  1 to: 100000 do: [:i | q addLast: i. q removeFirst].
  (q instVarAt: 1) size printNl.
  "toujours quelques éléments en file (jamais vide)"
  q := OrderedCollection new.
  q addLast: 0.
  1 to: 100000 do: [:i | q addLast: i. q removeFirst].
  ((q instVarAt: 1) size <= 16) printNl.
  q asArray printNl.
  "une file qui grossit vraiment : le tableau suit, l'ordre est gardé"
  q := OrderedCollection new.
  1 to: 1000 do: [:i | q addLast: i].
  1 to: 500 do: [:i | q removeFirst].
  1001 to: 3500 do: [:i | q addLast: i].
  ok := true.
  1 to: q size do: [:i | (q at: i) = (500 + i) ifFalse: [ok := false]].
  {q size. ok. (q instVarAt: 1) size <= 4096} printNl.
  "vide puis addFirst: et add:beforeIndex:"
  q := OrderedCollection new.
  q addLast: 1; removeFirst.
  q addFirst: 2; addFirst: 1; addLast: 4.
  q add: 3 beforeIndex: 3.
  q asArray printNl.
  "OrderedCollection new: 0"
  q := OrderedCollection new: 0.
  1 to: 5 do: [:i | q addLast: i].
  q asArray printNl.
  "SharedQueue (masque au lieu d'un sémaphore d'exclusion) : entre deux processus, dans l'ordre"
  s := SharedQueue new.
  [1 to: 1000 do: [:i | s nextPut: i]] fork.
  ok := true.
  1 to: 1000 do: [:i | s next = i ifFalse: [ok := false]].
  {ok. s isEmpty. s tryNext} printNl
]
