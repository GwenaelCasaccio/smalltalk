"Noyau : collections"

Collection extend [
  do: aBlock [ ^self subclassResponsibility ]
  "collections qui grandissent ; les autres le refusent (ArrayedCollection, Interval, persistantes)"
  add: anObject [ ^self subclassResponsibility ]
  addAll: aCollection [ aCollection do: [:e | self add: e]. ^aCollection ]
  isEmpty [ ^self size = 0 ]
  notEmpty [ ^self size > 0 ]
  size [ | n | n := 0. self do: [:e | n := n + 1]. ^n ]
  includes: x [ self do: [:e | e = x ifTrue: [^true]]. ^false ]
  inject: acc into: aBlock [
    | r |
    r := acc.
    self do: [:e | r := aBlock value: r value: e].
    ^r
  ]
  detect: aBlock ifNone: noneBlock [
    self do: [:e | (aBlock value: e) ifTrue: [^e]].
    ^noneBlock value
  ]
  detect: aBlock [ ^self detect: aBlock ifNone: [self error: 'Element not found'] ]
  anySatisfy: aBlock [ self do: [:e | (aBlock value: e) ifTrue: [^true]]. ^false ]
  allSatisfy: aBlock [ self do: [:e | (aBlock value: e) ifFalse: [^false]]. ^true ]
  count: aBlock [ ^self inject: 0 into: [:n :e | (aBlock value: e) ifTrue: [n + 1] ifFalse: [n]] ]
  do: aBlock separatedBy: sepBlock [
    | first |
    first := true.
    self do: [:e | first ifTrue: [first := false] ifFalse: [sepBlock value]. aBlock value: e]
  ]
  select: aBlock [
    | r |
    r := OrderedCollection new.
    self do: [:e | (aBlock value: e) ifTrue: [r add: e]].
    ^r
  ]
  reject: aBlock [ ^self select: [:e | (aBlock value: e) not] ]
  collect: aBlock [
    | r |
    r := OrderedCollection new.
    self do: [:e | r add: (aBlock value: e)].
    ^r
  ]
  asArray [ ^self asOrderedCollection asArray ]
  "tableau neuf, trié (le receveur n'est pas modifié)"
  asSortedArray [ ^self asArray sort; yourself ]
  asSortedArray: aBlock [ ^self asArray sort: aBlock; yourself ]
  asSet [ ^Set new addAll: self; yourself ]
  asSortedCollection [ ^SortedCollection new addAll: self; yourself ]
  "aBlock value: a value: b = a peut venir avant b"
  asSortedCollection: aBlock [ ^(SortedCollection sortBlock: aBlock) addAll: self; yourself ]
  asOrderedCollection [
    | r |
    r := OrderedCollection new.
    self do: [:e | r add: e].
    ^r
  ]
  max [ ^self inject: self anyOne into: [:a :b | a max: b] ]
  min [ ^self inject: self anyOne into: [:a :b | a min: b] ]
  anyOne [
    self do: [:e | ^e].
    ^self error: 'collection is empty'
  ]
  printOn: aStream [
    aStream nextPutAll: self class name; nextPutAll: ' ('.
    self do: [:e | aStream print: e; space].
    aStream nextPut: $)
  ]
]

SequenceableCollection extend [
  "élément de rang i, ou la valeur de aBlock si i n'est pas un rang (entier de 1 à size)"
  at: i ifAbsent: aBlock [
    ^(i isInteger and: [i >= 1 and: [i <= self size]])
      ifTrue: [self at: i]
      ifFalse: [aBlock value]
  ]
  first [ ^self at: 1 ]
  last [ ^self at: self size ]
  do: aBlock [
    | i n |
    i := 1. n := self size.
    [i <= n] whileTrue: [aBlock value: (self at: i). i := i + 1]
  ]
  doWithIndex: aBlock [
    1 to: self size do: [:i | aBlock value: (self at: i) value: i]
  ]
  keysAndValuesDo: aBlock [
    1 to: self size do: [:i | aBlock value: i value: (self at: i)]
  ]
  atAllPut: v [ 1 to: self size do: [:i | self at: i put: v] ]
  reverseDo: aBlock [
    | i |
    i := self size.
    [i >= 1] whileTrue: [aBlock value: (self at: i). i := i - 1]
  ]
  with: other do: aBlock [
    1 to: self size do: [:i | aBlock value: (self at: i) value: (other at: i)]
  ]
  indexOf: x [
    1 to: self size do: [:i | (self at: i) = x ifTrue: [^i]].
    ^0
  ]
  = other [
    self class == other class ifFalse: [^false].
    self size = other size ifFalse: [^false].
    1 to: self size do: [:i | (self at: i) = (other at: i) ifFalse: [^false]].
    ^true
  ]
  "cohérent avec = (mêmes éléments aux mêmes places) : la taille et un échantillon régulier d'au
   plus seize éléments (tous en dessous de seize ; un grand Interval ne se parcourt pas en entier).
   La taille seule mettait toutes les clés de même longueur dans la même alvéole : les plages de
   cellules du rendu natif (CellPainter>>paintRow:…, banc windowmove) se cherchaient par
   comparaisons successives ; tous les éléments (jusqu'à 256) coûtaient plus que la recherche
   (banc cells : +5 %)"
  hash [
    | n h step i |
    n := self size. h := n.
    step := n // 16 + 1.
    i := 1.
    [i <= n] whileTrue: [h := (h * 31 + (self at: i) hash) bitAnd: 1073741823. i := i + step].
    ^h
  ]
  copyFrom: start to: stop [
    | r |
    r := self copyEmpty: (stop - start + 1 max: 0).
    r primReplaceFrom: 1 to: stop - start + 1 with: self startingAt: start.
    ^r
  ]
  copyFrom: start [ ^self copyFrom: start to: self size ]
  copyEmpty: n [ ^self class new: n ]
  primReplaceFrom: start to: stop with: src startingAt: srcStart [
    <primitive: #largePositiveIntegerBytesFromToWith>
    | j |
    j := srcStart.
    start to: stop do: [:i | self at: i put: (src at: j). j := j + 1]
  ]
  , other [
    | r n |
    n := self size.
    r := self copyEmpty: n + other size.
    r primReplaceFrom: 1 to: n with: self startingAt: 1.
    r primReplaceFrom: n + 1 to: n + other size with: other startingAt: 1.
    ^r
  ]
  reverse [
    | r n |
    n := self size.
    r := self copyEmpty: n.
    1 to: n do: [:i | r at: i put: (self at: n - i + 1)].
    ^r
  ]
  reversed [ ^self reverse ]
  collect: aBlock [
    | r |
    r := Array new: self size.
    1 to: self size do: [:i | r at: i put: (aBlock value: (self at: i))].
    ^r
  ]
  asArray [ ^self collect: [:e | e] ]
  isEmpty [ ^self size = 0 ]
  sort [ ^self sort: [:a :b | a <= b] ]
  "tri fusion ascendant, stable (aBlock value: a value: b = a avant b)"
  sort: aBlock [
    | n src dst width i mid hi a b k tmp |
    n := self size.
    n < 2 ifTrue: [^self].
    src := Array new: n.
    1 to: n do: [:x | src at: x put: (self at: x)].
    dst := Array new: n.
    width := 1.
    [width < n] whileTrue: [
      i := 1.
      [i <= n] whileTrue: [
        mid := (i + width) min: n + 1.
        hi := (i + (2 * width)) min: n + 1.
        a := i. b := mid. k := i.
        [k < hi] whileTrue: [
          (a < mid and: [b >= hi or: [aBlock value: (src at: a) value: (src at: b)]])
            ifTrue: [dst at: k put: (src at: a). a := a + 1]
            ifFalse: [dst at: k put: (src at: b). b := b + 1].
          k := k + 1].
        i := hi].
      tmp := src. src := dst. dst := tmp.
      width := width * 2].
    1 to: n do: [:x | self at: x put: (src at: x)]
  ]
]

ArrayedCollection extend [
  size [ ^self basicSize ]
  at: i [ ^self basicAt: i ]
  at: i put: v [ ^self basicAt: i put: v ]
  add: x [ ^self shouldNotImplement ]
  "mot de 64 bits non signé, petit-boutiste, des octets i à i+7 d'un objet d'octets (images) ; la
   primitive rend un SmallInteger, le repli fait le même calcul octet par octet (un grand entier pour
   un mot ≥ 2^62, une erreur d'indice hors des bornes)"
  word64At: i [
    <primitive: #bytesWord64At>
    ^((((((self basicAt: i + 7) * 256 + (self basicAt: i + 6)) * 256 + (self basicAt: i + 5)) * 256
      + (self basicAt: i + 4)) * 256 + (self basicAt: i + 3)) * 256 + (self basicAt: i + 2)) * 256
      + (self basicAt: i + 1) * 256 + (self basicAt: i)
  ]
  "écrit les 8 octets petit-boutistes de v (0 ≤ v < 2^64) aux octets i à i+7 ; rend v"
  word64At: i put: v [
    <primitive: #bytesWord64AtPut>
    | w |
    (v isInteger and: [v >= 0 and: [v < 18446744073709551616]]) ifFalse: [^self error: 'word64At:put: needs 0 <= v < 2^64'].
    (i isInteger and: [i >= 1 and: [i + 7 <= self basicSize]]) ifFalse: [^self error: 'word64At:put: index out of bounds'].
    w := v.
    0 to: 7 do: [:k | self basicAt: i + k put: (w bitAnd: 255). w := w bitShift: -8].
    ^v
  ]
]

ArrayedCollection class extend [
  new: n withAll: v [ ^(self new: n) atAllPut: v; yourself ]
  with: a [ ^(self new: 1) at: 1 put: a; yourself ]
  with: a with: b [ ^(self new: 2) at: 1 put: a; at: 2 put: b; yourself ]
  with: a with: b with: c [ ^(self new: 3) at: 1 put: a; at: 2 put: b; at: 3 put: c; yourself ]
  with: a with: b with: c with: d [ ^(self new: 4) at: 1 put: a; at: 2 put: b; at: 3 put: c; at: 4 put: d; yourself ]
  withAll: aCollection [ | r i | r := self new: aCollection size. i := 0. aCollection do: [:e | r at: (i := i + 1) put: e]. ^r ]
  new [ ^self new: 0 ]
]

"collections qui grandissent par add: (Set, IdentitySet, OrderedCollection, Dictionary d'Associations…)"
Collection class extend [
  with: a [ ^self new add: a; yourself ]
  with: a with: b [ ^self new add: a; add: b; yourself ]
  with: a with: b with: c [ ^self new add: a; add: b; add: c; yourself ]
  with: a with: b with: c with: d [ ^self new add: a; add: b; add: c; add: d; yourself ]
  withAll: aCollection [ ^self new addAll: aCollection; yourself ]
]

Array extend [
  isArray [ ^true ]
  "élément de rang i, ou la valeur de aBlock si i n'est pas un rang du tableau (entier de 1 à size)"
  at: i ifAbsent: aBlock [
    ^(i isInteger and: [i >= 1 and: [i <= self size]])
      ifTrue: [self basicAt: i]
      ifFalse: [aBlock value]
  ]
  primFrom: a to: b put: v [
    <primitive: #arrayFromToPut>
    self isReadOnlyObject ifTrue: [^ModificationForbidden new signal].
    ^self error: 'bad range'
  ]
  from: a to: b put: v [ b >= a ifTrue: [self primFrom: a to: b put: v] ]
  atAllPut: v [ self from: 1 to: self size put: v ]
  printOn: aStream [
    aStream nextPut: $(.
    self do: [:e | aStream print: e; space].
    aStream nextPut: $)
  ]
]

Interval extend [
  "un intervalle est immuable : at:put: (donc atAllPut:, sort:, primReplaceFrom:…) refusé"
  at: i put: v [ ^self shouldNotImplement ]
  "les copies d'un intervalle (copyFrom:to:, reverse, ,) sont des Array"
  copyEmpty: n [ ^Array new: n ]
  collect: aBlock [
    | r |
    r := OrderedCollection new.
    self do: [:e | r add: (aBlock value: e)].
    ^r asArray
  ]
  printOn: aStream [
    aStream nextPut: $(.
    self do: [:e | aStream print: e; space].
    aStream nextPut: $)
  ]
]

Collection subclass: OrderedCollection [
  | items firstIndex lastIndex |
  OrderedCollection class >> new [ ^self basicNew init: 8 ]
  OrderedCollection class >> new: n [ ^self basicNew init: (n max: 4) ]
  OrderedCollection class >> with: a [ ^self new add: a; yourself ]
  OrderedCollection class >> with: a with: b [ ^self new add: a; add: b; yourself ]
  OrderedCollection class >> with: a with: b with: c [ ^self new add: a; add: b; add: c; yourself ]
  init: n [ items := Array new: n. firstIndex := 1. lastIndex := 0 ]
  postCopy [ items := items copy ]
  size [ ^lastIndex - firstIndex + 1 ]
  "bornes comparées en ligne (between:and: et size sont de vrais envois, sur un chemin très chaud)"
  at: i [
    (i >= 1 and: [i <= (lastIndex - firstIndex + 1)]) ifFalse: [^self checkIndex: i].
    ^items at: firstIndex + i - 1
  ]
  at: i put: v [
    (i >= 1 and: [i <= (lastIndex - firstIndex + 1)]) ifFalse: [^self checkIndex: i].
    ^items at: firstIndex + i - 1 put: v
  ]
  checkIndex: i [ ^self error: 'Index value ' , i printString , ' out of range: only ' , self size printString , ' elements' ]
  "plus de place à la fin : recopie au début d'un tableau deux fois plus grand, ou de même taille si
   la moitié suffit (une file, où l'on retire au début, ne grandit pas sans fin)"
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
    lastIndex = items size ifTrue: [self grow].
    lastIndex := lastIndex + 1.
    items at: lastIndex put: x.
    ^x
  ]
  addLast: x [ ^self add: x ]
  addFirst: x [
    firstIndex = 1 ifTrue: [self growFront].
    firstIndex := firstIndex - 1.
    items at: firstIndex put: x.
    ^x
  ]
  growFront [
    | n k |
    k := items size.
    n := Array new: k * 2.
    n primReplaceFrom: k + 1 to: k + (lastIndex - firstIndex + 1) with: items startingAt: firstIndex.
    lastIndex := k + (lastIndex - firstIndex + 1).
    firstIndex := k + 1.
    items := n
  ]
  addAll: aCollection [ aCollection do: [:e | self add: e]. ^aCollection ]
  "insère x à la position i (1..size+1)"
  add: x beforeIndex: i [
    (i between: 1 and: self size + 1) ifFalse: [^self checkIndex: i].
    lastIndex = items size ifTrue: [self grow].
    lastIndex := lastIndex + 1.
    firstIndex + i - 1 < lastIndex ifTrue: [
      items primReplaceFrom: firstIndex + i to: lastIndex with: items startingAt: firstIndex + i - 1].
    items at: firstIndex + i - 1 put: x.
    ^x
  ]
  removeIndex: i [
    | x |
    (i between: 1 and: self size) ifFalse: [^self checkIndex: i].
    x := items at: firstIndex + i - 1.
    firstIndex + i - 1 < lastIndex ifTrue: [
      items primReplaceFrom: firstIndex + i - 1 to: lastIndex - 1 with: items startingAt: firstIndex + i].
    items at: lastIndex put: nil.
    lastIndex := lastIndex - 1.
    ^x
  ]
  removeAll [ self init: 8 ]
  removeFirst [
    | x |
    self isEmpty ifTrue: [^self error: 'access beyond end of object'].
    x := items at: firstIndex.
    items at: firstIndex put: nil.
    firstIndex := firstIndex + 1.
    "vide : de nouveau au début du tableau"
    firstIndex > lastIndex ifTrue: [firstIndex := 1. lastIndex := 0].
    ^x
  ]
  removeLast [
    | x |
    self isEmpty ifTrue: [^self error: 'access beyond end of object'].
    x := items at: lastIndex.
    items at: lastIndex put: nil.
    lastIndex := lastIndex - 1.
    ^x
  ]
  remove: x ifAbsent: aBlock [
    1 to: self size do: [:i |
      (self at: i) = x ifTrue: [self removeIndex: i. ^x]].
    ^aBlock value
  ]
  remove: x [ ^self remove: x ifAbsent: [self error: 'Object not found'] ]
  do: aBlock [
    | i |
    i := firstIndex.
    [i <= lastIndex] whileTrue: [aBlock value: (items at: i). i := i + 1]
  ]
  first [ ^self at: 1 ]
  last [ ^self at: self size ]
  asOrderedCollection [ ^self ]
  asArray [
    | r |
    r := Array new: self size.
    r primReplaceFrom: 1 to: self size with: items startingAt: firstIndex.
    ^r
  ]
  copyEmpty: n [ ^self class new ]
  primReplaceFrom: start to: stop with: src startingAt: srcStart [
    | j |
    j := srcStart.
    start to: stop do: [:i |
      i > self size ifTrue: [self add: nil].
      self at: i put: (src at: j). j := j + 1]
  ]
  copyFrom: start to: stop [
    | r |
    r := OrderedCollection new.
    start to: stop do: [:i | r add: (self at: i)].
    ^r
  ]
  reverse [ | r | r := OrderedCollection new. self reverseDo: [:e | r add: e]. ^r ]
  reverseDo: aBlock [ self size to: 1 by: -1 do: [:i | aBlock value: (self at: i)] ]
  , other [ | r | r := self copy. r addAll: other. ^r ]
  copy [ | r | r := OrderedCollection new. self do: [:e | r add: e]. ^r ]
  indexOf: x [ 1 to: self size do: [:i | (self at: i) = x ifTrue: [^i]]. ^0 ]
  = other [
    (other isKindOf: OrderedCollection) ifFalse: [^false].
    self size = other size ifFalse: [^false].
    1 to: self size do: [:i | (self at: i) = (other at: i) ifFalse: [^false]].
    ^true
  ]
  collect: aBlock [ | r | r := OrderedCollection new. self do: [:e | r add: (aBlock value: e)]. ^r ]
  sort: aBlock [ | a | a := self asArray. a sort: aBlock. 1 to: a size do: [:i | self at: i put: (a at: i)] ]
  sort [ ^self sort: [:a :b | a <= b] ]
  doWithIndex: aBlock [ 1 to: self size do: [:i | aBlock value: (self at: i) value: i] ]
  keysAndValuesDo: aBlock [ 1 to: self size do: [:i | aBlock value: i value: (self at: i)] ]
  with: other do: aBlock [ 1 to: self size do: [:i | aBlock value: (self at: i) value: (other at: i)] ]
  isEmpty [ ^lastIndex < firstIndex ]
]

"collection gardée triée par sortBlock (bloc à deux arguments : vrai si le premier peut venir avant
 le second ; défaut [:a :b | a <= b]) ; add: insère par dichotomie après les éléments égaux (ordre
 d'insertion gardé) ; addFirst: addLast: add:beforeIndex: at:put: refusés"
OrderedCollection subclass: SortedCollection [
  | sortBlock |
  SortedCollection class >> sortBlock: aBlock [ ^self new setSortBlock: aBlock ]
  init: n [ super init: n. sortBlock isNil ifTrue: [sortBlock := [:a :b | a <= b]] ]
  setSortBlock: aBlock [ sortBlock := aBlock ]
  sortBlock [ ^sortBlock ]
  "nouveau critère : la collection est triée à nouveau"
  sortBlock: aBlock [ sortBlock := aBlock. self reSort ]
  "rang (1..size+1) où insérer x : après tout élément e tel que sortBlock(e, x)"
  indexForInserting: x [
    | lo hi mid |
    lo := 1. hi := self size + 1.
    [lo < hi] whileTrue: [
      mid := (lo + hi) // 2.
      (sortBlock value: (items at: firstIndex + mid - 1) value: x) ifTrue: [lo := mid + 1] ifFalse: [hi := mid]].
    ^lo
  ]
  add: x [ ^super add: x beforeIndex: (self indexForInserting: x) ]
  "par dichotomie : x est, s'il y est, parmi les éléments qui le précèdent à égalité de tri
   (juste avant son point d'insertion, qui suit les éléments égaux)"
  includes: x [
    | i e |
    i := (self indexForInserting: x) - 1.
    [i >= 1] whileTrue: [
      e := self at: i.
      e = x ifTrue: [^true].
      (sortBlock value: x value: e) ifFalse: [^false].
      i := i - 1].
    ^false
  ]
  "beaucoup d'éléments : ajoutés à la fin puis un seul tri (stable)"
  addAll: aCollection [
    aCollection size < 8 ifTrue: [aCollection do: [:e | self add: e]. ^aCollection].
    aCollection do: [:e | self appendUnsorted: e].
    self reSort.
    ^aCollection
  ]
  appendUnsorted: x [
    lastIndex = items size ifTrue: [self grow].
    lastIndex := lastIndex + 1.
    items at: lastIndex put: x
  ]
  reSort [
    | a |
    a := self asArray.
    a sort: sortBlock.
    1 to: a size do: [:i | items at: firstIndex + i - 1 put: (a at: i)]
  ]
  sort: aBlock [ self sortBlock: aBlock ]
  sort [ self reSort ]
  addFirst: x [ ^self shouldNotImplement ]
  addLast: x [ ^self shouldNotImplement ]
  add: x beforeIndex: i [ ^self shouldNotImplement ]
  at: i put: x [ ^self shouldNotImplement ]
  copyEmpty: n [ ^self class sortBlock: sortBlock ]
  copy [ | r | r := self copyEmpty: self size. self do: [:e | r appendUnsorted: e]. ^r ]
  median [ ^self at: self size + 1 // 2 ]
]

"Table à adressage ouvert linéaire. Une case vide contient la sentinelle Empty (un objet unique) :
 nil est une clé comme une autre. Points d'extension : hashOf: et key:matches: (hash et = ici,
 identityHash et == dans IdentityDictionary). Le hachage est mélangé (multiplication par une
 constante impaire) : des clés consécutives (SmallIntegers, numéros d'objet) ne forment pas de
 longue suite de cases occupées."
"marqueur des cases vides des dictionnaires (une classe à lui : une base objet le reconnaît)"
Object subclass: EmptySlot [ printOn: aStream [ aStream nextPutAll: 'an EmptySlot' ] ]

Collection subclass: Dictionary [
  | keys values count |
  Empty := EmptySlot new.
  Dictionary class >> new [ ^self basicNew init: 8 ]
  Dictionary class >> new: n [ | c | c := 8. [c < (n * 2)] whileTrue: [c := c * 2]. ^self basicNew init: c ]
  init: n [ keys := Array new: n withAll: Empty. values := Array new: n. count := 0 ]
  size [ ^count ]
  capacity [ ^keys size ]
  "hachage d'une clé et comparaison de deux clés"
  hashOf: k [ ^k hash ]
  key: a matches: b [ ^a = b ]
  "case d'origine de la clé k (avant les collisions)"
  homeOf: k [ ^((self hashOf: k) bitAnd: 1073741823) * 40503 \\ keys size + 1 ]
  "case de la clé k, ou case vide où la mettre. Chemin le plus fréquent des dictionnaires : homeOf:,
   hashOf: et key:matches: y sont écrits en ligne (hash et =) ; une sous-classe qui change hashOf:
   ou key:matches: redéfinit aussi slotFor: (IdentityDictionary)"
  slotFor: k [
    | i e n |
    n := keys size.
    i := (k hash bitAnd: 1073741823) * 40503 \\ n + 1.
    [(e := keys at: i) == Empty or: [e = k]] whileFalse: [i := i \\ n + 1].
    ^i
  ]
  grow [
    | ok ov |
    ok := keys. ov := values.
    self init: ok size * 2.
    1 to: ok size do: [:i | (ok at: i) == Empty ifFalse: [self at: (ok at: i) put: (ov at: i)]]
  ]
  "table refaite à la même capacité (hachage des clés changé : migration des images, étape 7)"
  rehash [
    | ok ov |
    ok := keys. ov := values.
    self init: ok size.
    1 to: ok size do: [:i | (ok at: i) == Empty ifFalse: [self at: (ok at: i) put: (ov at: i)]]
  ]
  "anAssociation : sa clé et sa valeur"
  add: anAssociation [ self at: anAssociation key put: anAssociation value. ^anAssociation ]
  at: k put: v [
    | i |
    count * 2 >= keys size ifTrue: [self grow].
    i := self slotFor: k.
    (keys at: i) == Empty ifTrue: [count := count + 1. keys at: i put: k].
    values at: i put: v.
    ^v
  ]
  at: k ifAbsent: aBlock [
    | i |
    i := self slotFor: k.
    (keys at: i) == Empty ifTrue: [^aBlock value].
    ^values at: i
  ]
  at: k [
    | i |
    i := self slotFor: k.
    (keys at: i) == Empty ifTrue: [^self error: 'key not found'].
    ^values at: i
  ]
  at: k ifAbsentPut: aBlock [ ^self at: k ifAbsent: [self at: k put: aBlock value] ]
  includesKey: k [ ^(keys at: (self slotFor: k)) == Empty ifTrue: [false] ifFalse: [true] ]
  removeKey: k [ ^self removeKey: k ifAbsent: [self error: 'key not found'] ]
  "retrait sans reconstruire la table : les entrées suivantes de la même suite de cases occupées
   reculent dans le trou si leur case d'origine le permet (sondage linéaire)"
  removeKey: k ifAbsent: aBlock [
    | i j h r n |
    i := self slotFor: k.
    (keys at: i) == Empty ifTrue: [^aBlock value].
    r := values at: i.
    n := keys size.
    keys at: i put: Empty. values at: i put: nil. count := count - 1.
    j := i.
    [j := j \\ n + 1. (keys at: j) == Empty] whileFalse: [
      h := self homeOf: (keys at: j).
      "l'entrée j recule en i si sa case d'origine h n'est pas dans l'intervalle circulaire ]i, j]"
      ((i < j) ifTrue: [h <= i or: [h > j]] ifFalse: [h <= i and: [h > j]]) ifTrue: [
        keys at: i put: (keys at: j). values at: i put: (values at: j).
        keys at: j put: Empty. values at: j put: nil.
        i := j]].
    ^r
  ]
  keysAndValuesDo: aBlock [
    1 to: keys size do: [:i | (keys at: i) == Empty ifFalse: [aBlock value: (keys at: i) value: (values at: i)]]
  ]
  do: aBlock [ self keysAndValuesDo: [:k :v | aBlock value: v] ]
  keysDo: aBlock [ self keysAndValuesDo: [:k :v | aBlock value: k] ]
  keys [ | r | r := OrderedCollection new. self keysDo: [:k | r add: k]. ^r ]
  values [ | r | r := OrderedCollection new. self do: [:v | r add: v]. ^r ]
  associationsDo: aBlock [ self keysAndValuesDo: [:k :v | aBlock value: k -> v] ]
  printOn: aStream [
    aStream nextPutAll: self class name; nextPutAll: ' ('.
    self keysAndValuesDo: [:k :v | aStream print: k; nextPutAll: '->'; print: v; space].
    aStream nextPut: $)
  ]
]

Collection subclass: Set [
  | dict |
  Set class >> new [ ^self basicNew init ]
  "classe du dictionnaire sous-jacent (IdentitySet : IdentityDictionary)"
  dictionaryClass [ ^Dictionary ]
  init [ dict := self dictionaryClass new ]
  size [ ^dict size ]
  add: x [ dict at: x put: x. ^x ]
  addAll: c [ c do: [:e | self add: e]. ^c ]
  includes: x [ ^dict includesKey: x ]
  remove: x [ ^dict removeKey: x ]
  remove: x ifAbsent: aBlock [ ^dict removeKey: x ifAbsent: aBlock ]
  do: aBlock [ dict keysDo: aBlock ]
]

"The table of the symbols of the system, kept by the runtime (its global sym-table, one of its
 roots). Like its symbols, it lives in the old heap: it never points to a young object, and a
 minor collection never visits it. The runtime fills it when a symbol is made (asSymbol, the
 compilers, an image being loaded). slots is an Array whose size is a power of two, nil for an empty
 slot, probed linearly from the hash of the characters (String>>hash): the runtime (sym-find,
 sym-put!) probes it the same way. Read only from Smalltalk: SymbolTable current."
Set subclass: SymbolTable [
  | tally slots |
  "made by the runtime, never by a constructor"
  SymbolTable class >> classTypes [ <lateInit: #tally> <lateInit: #slots> ]
  SymbolTable class >> new [ ^self shouldNotImplement ]
  size [ ^tally ]
  capacity [ ^slots size ]
  do: aBlock [ slots do: [:each | each isNil ifFalse: [aBlock value: each]] ]
  includes: anObject [ ^anObject isSymbol and: [(self like: anObject) == anObject] ]
  "the symbol made of the characters of aString, or nil"
  like: aString [
    | n i each |
    n := slots size.
    i := (aString hash bitAnd: n - 1) + 1.
    [(each := slots at: i) isNil] whileFalse: [
      (each size = aString size and: [each asString = aString asString]) ifTrue: [^each].
      i := i \\ n + 1].
    ^nil
  ]
  add: anObject [ ^self error: 'symbols are made by asSymbol' ]
  remove: anObject [ ^self error: 'symbols are never removed' ]
  remove: anObject ifAbsent: aBlock [ ^self remove: anObject ]
]

"clés comparées par identité (==) et hachées par identityHash (numéro de l'objet : stable à travers
 les collectes et les migrations) : deux chaînes égales mais distinctes sont deux clés ; une clé
 modifiée après son insertion est toujours retrouvée"
Dictionary subclass: IdentityDictionary [
  hashOf: k [ ^k identityHash ]
  key: a matches: b [ ^a == b ]
  slotFor: k [
    | i e n |
    n := keys size.
    i := (k identityHash bitAnd: 1073741823) * 40503 \\ n + 1.
    [(e := keys at: i) == Empty or: [e == k]] whileFalse: [i := i \\ n + 1].
    ^i
  ]
]

"ensemble par identité (==)"
Set subclass: IdentitySet [
  dictionaryClass [ ^IdentityDictionary ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ArrayedCollection Collection Interval ModificationForbidden Object SequenceableCollection"
