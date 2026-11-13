"Base objet, étape 10 : B-arbres (PersistentDictionary, PersistentSet, PersistentList)"
Eval [
  | d ref x ok keys r l oc s db k loaded n |
  "--- dictionnaire contre un Dictionary de référence (petit ordre : plusieurs niveaux)"
  d := PersistentDictionary new: 4.
  ref := Dictionary new.
  x := 1.
  1 to: 2000 do: [:i |
    x := x * 75 + 74 \\ 65537.
    d at: x put: i. ref at: x put: i].
  {d size = ref size. d depth > 3. d verify} printNl.
  ok := true.
  ref keysAndValuesDo: [:kk :v | (d at: kk) = v ifFalse: [ok := false]].
  ok printNl.
  "parcours dans l'ordre"
  keys := d keys asArray.
  r := ref keys asArray sort: [:a :b | a <= b]; yourself.
  (keys = r) printNl.
  "retraits"
  1 to: r size by: 3 do: [:i | d removeKey: (r at: i). ref removeKey: (r at: i)].
  {d size = ref size. d keys asArray = (ref keys asArray sort: [:a :b | a <= b]; yourself). d verify} printNl.
  ok := true.
  r doWithIndex: [:kk :i | (d includesKey: kk) = (ref includesKey: kk) ifFalse: [ok := false]].
  ok printNl.
  ([d at: -5] on: Error do: [:e | e messageText]) printNl.
  (d at: -5 ifAbsent: [#absent]) printNl.
  (d removeKey: -5 ifAbsent: [#absent]) printNl.
  "intervalle"
  s := OrderedCollection new.
  d from: 100 to: 400 keysAndValuesDo: [:kk :v | s add: kk].
  (s asArray = (d keys asArray select: [:kk | kk >= 100 and: [kk <= 400]]) asArray) printNl.
  "rééquilibrage : presque tout retirer, dans un ordre mêlé, en vérifiant les invariants"
  ok := true.
  keys := d keys asArray.
  x := 3.
  [d size > 5] whileTrue: [| kk |
    x := x * 75 + 74 \\ 65537.
    kk := keys at: x \\ keys size + 1.
    (d includesKey: kk) ifTrue: [d removeKey: kk. ref removeKey: kk. d size \\ 50 = 0 ifTrue: [d verify]]].
  {d size. d depth. d verify. d keys asArray = (ref keys asArray sort: [:a :b | a <= b]; yourself)} printNl.
  "et remplir de nouveau"
  1 to: 300 do: [:i | d at: i * 7 put: i. ref at: i * 7 put: i].
  {d verify. d size = ref size. (ref keys allSatisfy: [:kk | (d at: kk) = (ref at: kk)])} printNl.
  "chaînes"
  d := PersistentDictionary new: 4.
  #('pomme' 'abricot' 'kiwi' 'banane' 'figue' 'cerise' 'datte') do: [:f | d at: f put: f size].
  d keys asArray printNl.
  (d at: 'kiwi') printNl.

  "--- liste contre une OrderedCollection"
  l := PersistentList new: 4.
  oc := OrderedCollection new.
  x := 7.
  1 to: 1500 do: [:i | | pos |
    x := x * 75 + 74 \\ 65537.
    pos := x \\ (oc size + 1) + 1.
    l insert: i before: pos.
    oc add: i beforeIndex: pos].
  {l size. l depth > 3. l asArray = oc asArray} printNl.
  1 to: 500 do: [:i | | pos |
    x := x * 75 + 74 \\ 65537.
    pos := x \\ oc size + 1.
    (l removeIndex: pos) = (oc removeIndex: pos) ifFalse: [ok := false]].
  {l size. l asArray = oc asArray. l verify} printNl.
  "rééquilibrage : vider presque tout, par le milieu, le début et la fin"
  [oc size > 3] whileTrue: [| pos |
    x := x * 75 + 74 \\ 65537.
    pos := x \\ oc size + 1.
    (l removeIndex: pos) = (oc removeIndex: pos) ifFalse: [ok := false].
    oc size \\ 40 = 0 ifTrue: [l verify]].
  {l size. l depth. l verify. l asArray = oc asArray. ok} printNl.
  1 to: 400 do: [:i | l add: i. oc add: i].
  l removeFirst. oc removeFirst.
  {l verify. l asArray = oc asArray} printNl.
  l at: 10 put: #dix. oc at: 10 put: #dix.
  {l at: 10. l first = oc first. l last = oc last. l asArray = oc asArray} printNl.
  s := OrderedCollection new.
  l from: 100 to: 120 do: [:e | s add: e].
  (s asArray = (oc asArray copyFrom: 100 to: 120)) printNl.
  ([l at: 0] on: Error do: [:e | e messageText]) printNl.
  l := PersistentList withAll: #(1 2 3).
  l addFirst: 0; addLast: 4.
  {l asArray. l removeFirst. l removeLast. l asArray} printNl.

  "--- ensemble"
  s := PersistentSet new: 4.
  #(5 3 9 3 1 5) do: [:e | s add: e].
  {s size. s asArray. s includes: 9. s includes: 4} printNl.
  s remove: 9.
  {s asArray. (s remove: 42 ifAbsent: [#absent])} printNl.

  "--- dans une base : chargé par morceaux, une modification ne réécrit que quelques nœuds"
  db := ObjectDB open: '/tree'.
  db begin.
  d := PersistentDictionary new: 32.
  1 to: 3000 do: [:i | d at: i put: i * 2].
  db at: #big put: d.
  db commit printNl.
  db closeSession.
  ObjectDB faultBatch: 8.
  k := (db at: #big) at: 1234.
  loaded := db loadedCount.
  {k. loaded < 100} printNl.
  db begin.
  (db at: #big) at: 1234 put: -1.
  (db at: #big) at: 5000 put: 10000.
  db commit printNl.
  {db encodedCount < 12. db loadedCount < 150} printNl.
  ObjectDB faultBatch: 64.
  d := (ObjectDB read: '/tree') at: #big.
  {d size. d at: 1234. d at: 5000. d at: 2999} printNl.
  n := 0. d do: [:v | n := n + 1].
  n printNl
]
