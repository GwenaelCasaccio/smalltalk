"Base objet, étape 10 : collections en B-arbres, en Smalltalk. Ce sont des objets ordinaires (elles
 marchent aussi en mémoire) ; dans une base, chaque nœud et ses tableaux sont des objets de la base :
 une grosse collection se charge (et s'évince) par morceaux, et une modification ne réécrit que les
 nœuds touchés (le chemin de la racine à la feuille, au pire).

 PersistentDictionary : B+arbre ordonné par < et = sur les clés (entiers, chaînes, symboles… d'un
 même genre) ; feuilles chaînées (next) pour les parcours dans l'ordre et par intervalle.
 PersistentSet : un PersistentDictionary (éléments = clés). PersistentList : B-arbre compté (taille
 de chaque sous-arbre) : at:, at:put:, insert:before:, add:, addFirst:, removeIndex: en
  O(log n). Ordre (taille maximale d'un nœud) : new: n (par défaut 32, au moins 4).
 Rééquilibrage aux retraits : un nœud (sauf la racine) garde au moins order // 2 éléments (2 enfants
 au moins pour un nœud interne) ; sinon il emprunte au voisin qui en a plus, ou fusionne avec lui ;
 une racine interne à un seul enfant est remplacée par lui. verify contrôle les invariants
 (tests)."

Array extend [ primBSearch: key count: n inner: aBoolean [ <primitive: #arrayBSearchCountInner> ^nil ] ]

"--- PersistentDictionary"
Object subclass: BTreeLeaf [
  | count keys values next |
  BTreeLeaf class >> new: order [ ^self new setOrder: order ]
  setOrder: order [ count := 0. keys := Array new: order + 1. values := Array new: order + 1 ]
  count [ ^count ] keys [ ^keys ] values [ ^values ] next [ ^next ]
  next: aLeaf [ next := aLeaf ]
  isLeaf [ ^true ]
  "premier rang i (1..count+1) tel que keys[i] >= key (prim 224 pour les clés entières et
   chaînes ; repli et référence : findSlow:)"
  find: key [ ^(keys primBSearch: key count: count inner: false) ifNil: [self findSlow: key] ]
  findSlow: key [
    | lo hi mid |
    lo := 1. hi := count + 1.
    [lo < hi] whileTrue: [
      mid := lo + hi // 2.
      (keys at: mid) < key ifTrue: [lo := mid + 1] ifFalse: [hi := mid]].
    ^lo
  ]
  at: key ifAbsent: aBlock [
    | i |
    i := self find: key.
    (i <= count and: [(keys at: i) = key]) ifTrue: [^values at: i].
    ^aBlock value
  ]
  "range ; rend nil, ou (clé séparatrice -> nouvelle feuille) si la feuille a dû se couper ;
   added: reçoit vrai si la clé est nouvelle"
  at: key put: value order: order added: flag [
    | i |
    i := self find: key.
    (i <= count and: [(keys at: i) = key]) ifTrue: [values at: i put: value. flag value: false. ^nil].
    i <= count ifTrue: [
      keys primReplaceFrom: i + 1 to: count + 1 with: keys startingAt: i.
      values primReplaceFrom: i + 1 to: count + 1 with: values startingAt: i].
    keys at: i put: key. values at: i put: value.
    count := count + 1.
    flag value: true.
    count > order ifFalse: [^nil].
    ^self split: order
  ]
  split: order [
    | right half n |
    half := count // 2.
    n := count - half.
    right := BTreeLeaf new: order.
    right keys primReplaceFrom: 1 to: n with: keys startingAt: half + 1.
    right values primReplaceFrom: 1 to: n with: values startingAt: half + 1.
    right setCount: n next: next.
    keys from: half + 1 to: keys size put: nil.
    values from: half + 1 to: values size put: nil.
    count := half.
    next := right.
    ^(right keys at: 1) -> right
  ]
  setCount: n next: aLeaf [ count := n. next := aLeaf ]
  "retire la clé ; rend vrai si elle y était"
  removeKey: key [
    | i |
    i := self find: key.
    (i <= count and: [(keys at: i) = key]) ifFalse: [^false].
    i < count ifTrue: [
      keys primReplaceFrom: i to: count - 1 with: keys startingAt: i + 1.
      values primReplaceFrom: i to: count - 1 with: values startingAt: i + 1].
    keys at: count put: nil. values at: count put: nil.
    count := count - 1.
    ^true
  ]
  removeKey: key order: order [ ^self removeKey: key ]
  "--- rééquilibrage"
  popFirst [ | e | e := {keys at: 1. values at: 1}. self removeKey: (keys at: 1). ^e ]
  popLast [ | e | e := {keys at: count. values at: count}. keys at: count put: nil. values at: count put: nil. count := count - 1. ^e ]
  pushFirst: e [
    count > 0 ifTrue: [
      keys primReplaceFrom: 2 to: count + 1 with: keys startingAt: 1.
      values primReplaceFrom: 2 to: count + 1 with: values startingAt: 1].
    keys at: 1 put: (e at: 1). values at: 1 put: (e at: 2).
    count := count + 1
  ]
  pushLast: e [ count := count + 1. keys at: count put: (e at: 1). values at: count put: (e at: 2) ]
  "reprend toutes les entrées de la feuille de droite (qui disparaît)"
  absorb: right [
    | n |
    n := right count.
    n > 0 ifTrue: [
      keys primReplaceFrom: count + 1 to: count + n with: right keys startingAt: 1.
      values primReplaceFrom: count + 1 to: count + n with: right values startingAt: 1].
    count := count + n.
    next := right next
  ]
  verifyLo: lo hi: hi min: m root: isRoot into: leaves [
    (isRoot or: [count >= m]) ifFalse: [^self error: 'btree: leaf underflow'].
    1 to: count do: [:i |
      (i > 1 and: [((keys at: i - 1) < (keys at: i)) not]) ifTrue: [^self error: 'btree: leaf keys out of order'].
      (lo notNil and: [(keys at: i) < lo]) ifTrue: [^self error: 'btree: key below its bound'].
      (hi notNil and: [((keys at: i) < hi) not]) ifTrue: [^self error: 'btree: key above its bound']].
    leaves add: self.
    ^1
  ]
  leafFor: key [ ^self ]
  firstLeaf [ ^self ]
  depth [ ^1 ]
]

Object subclass: BTreeInner [
  | count keys children |
  "count enfants ; keys[i] (i < count) = plus petite clé de l'enfant i + 1"
  BTreeInner class >> new: order left: a sep: k right: b [ ^self new setOrder: order left: a sep: k right: b ]
  BTreeInner class >> new: order [ ^self new setOrder: order ]
  setOrder: order [ count := 0. keys := Array new: order + 1. children := Array new: order + 2 ]
  setOrder: order left: a sep: k right: b [
    self setOrder: order.
    children at: 1 put: a; at: 2 put: b.
    keys at: 1 put: k.
    count := 2
  ]
  count [ ^count ] keys [ ^keys ] children [ ^children ]
  setCount: n [ count := n ]
  isLeaf [ ^false ]
  "tests : séparateurs donnés (enfants factices) — n enfants, séparateurs = les n - 1 dernières clés"
  setChildren: sortedKeys first: n [
    count := n.
    1 to: n - 1 do: [:i | keys at: i put: (sortedKeys at: i + 1)].
    1 to: n do: [:i | children at: i put: nil]
  ]
  "rang de l'enfant qui contient key (prim 224 ; repli et référence : childIndexSlow:)"
  childIndex: key [ ^(keys primBSearch: key count: count inner: true) ifNil: [self childIndexSlow: key] ]
  childIndexSlow: key [
    | lo hi mid |
    lo := 1. hi := count.
    [lo < hi] whileTrue: [
      mid := lo + hi // 2.
      key < (keys at: mid) ifTrue: [hi := mid] ifFalse: [lo := mid + 1]].
    ^lo
  ]
  at: key ifAbsent: aBlock [ ^(children at: (self childIndex: key)) at: key ifAbsent: aBlock ]
  at: key put: value order: order added: flag [
    | i r |
    i := self childIndex: key.
    r := (children at: i) at: key put: value order: order added: flag.
    r isNil ifTrue: [^nil].
    "nouvel enfant après i, séparé par r key"
    i < count ifTrue: [
      keys primReplaceFrom: i + 1 to: count with: keys startingAt: i.
      children primReplaceFrom: i + 2 to: count + 1 with: children startingAt: i + 1].
    keys at: i put: r key.
    children at: i + 1 put: r value.
    count := count + 1.
    count > order ifFalse: [^nil].
    ^self split: order
  ]
  split: order [
    | right half n sep |
    half := count // 2.
    n := count - half.
    sep := keys at: half.
    right := BTreeInner new: order.
    right children primReplaceFrom: 1 to: n with: children startingAt: half + 1.
    n > 1 ifTrue: [right keys primReplaceFrom: 1 to: n - 1 with: keys startingAt: half + 1].
    right setCount: n.
    keys from: half to: keys size put: nil.
    children from: half + 1 to: children size put: nil.
    count := half.
    ^sep -> right
  ]
  "retire la clé du sous-arbre (rend vrai si elle y était) ; l'enfant touché est rééquilibré"
  removeKey: key order: order [
    | i r |
    i := self childIndex: key.
    r := (children at: i) removeKey: key order: order.
    r ifTrue: [self fixChild: i order: order].
    ^r
  ]
  fixChild: i order: order [
    | m c left right e |
    m := order // 2.
    c := children at: i.
    c isLeaf ifFalse: [m := m max: 2].
    c count >= m ifTrue: [^self].
    left := i > 1 ifTrue: [children at: i - 1] ifFalse: [nil].
    right := i < count ifTrue: [children at: i + 1] ifFalse: [nil].
    c isLeaf ifTrue: [
      (left notNil and: [left count > m]) ifTrue: [
        e := left popLast. c pushFirst: e. keys at: i - 1 put: (e at: 1). ^self].
      (right notNil and: [right count > m]) ifTrue: [
        c pushLast: right popFirst. keys at: i put: (right keys at: 1). ^self].
      left notNil ifTrue: [left absorb: c. ^self removeChildAt: i].
      c absorb: right.
      ^self removeChildAt: i + 1].
    (left notNil and: [left count > m]) ifTrue: [
      e := left popLastChild. c pushFirstChild: (e at: 1) sep: (keys at: i - 1). keys at: i - 1 put: (e at: 2). ^self].
    (right notNil and: [right count > m]) ifTrue: [
      e := right popFirstChild. c pushLastChild: (e at: 1) sep: (keys at: i). keys at: i put: (e at: 2). ^self].
    left notNil ifTrue: [left absorb: c sep: (keys at: i - 1). ^self removeChildAt: i].
    c absorb: right sep: (keys at: i).
    ^self removeChildAt: i + 1
  ]
  "retire l'enfant j (j >= 2) et le séparateur qui le précède"
  removeChildAt: j [
    j < count ifTrue: [
      children primReplaceFrom: j to: count - 1 with: children startingAt: j + 1.
      keys primReplaceFrom: j - 1 to: count - 2 with: keys startingAt: j].
    children at: count put: nil.
    keys at: count - 1 put: nil.
    count := count - 1
  ]
  "premier enfant retiré : {enfant. nouvelle plus petite clé du nœud}"
  popFirstChild [
    | e |
    e := {children at: 1. keys at: 1}.
    children primReplaceFrom: 1 to: count - 1 with: children startingAt: 2.
    count > 2 ifTrue: [keys primReplaceFrom: 1 to: count - 2 with: keys startingAt: 2].
    children at: count put: nil.
    keys at: count - 1 put: nil.
    count := count - 1.
    ^e
  ]
  "dernier enfant retiré : {enfant. sa plus petite clé}"
  popLastChild [
    | e |
    e := {children at: count. keys at: count - 1}.
    children at: count put: nil.
    keys at: count - 1 put: nil.
    count := count - 1.
    ^e
  ]
  "nouvel enfant en tête ; sep = plus petite clé de l'ancien premier enfant"
  pushFirstChild: aNode sep: sep [
    children primReplaceFrom: 2 to: count + 1 with: children startingAt: 1.
    count > 1 ifTrue: [keys primReplaceFrom: 2 to: count with: keys startingAt: 1].
    children at: 1 put: aNode.
    keys at: 1 put: sep.
    count := count + 1
  ]
  "nouvel enfant en queue ; sep = sa plus petite clé"
  pushLastChild: aNode sep: sep [
    keys at: count put: sep.
    count := count + 1.
    children at: count put: aNode
  ]
  "reprend tous les enfants du nœud de droite, séparés par sep"
  absorb: right sep: sep [
    | n |
    n := right count.
    keys at: count put: sep.
    n > 1 ifTrue: [keys primReplaceFrom: count + 1 to: count + n - 1 with: right keys startingAt: 1].
    children primReplaceFrom: count + 1 to: count + n with: right children startingAt: 1.
    count := count + n
  ]
  verifyLo: lo hi: hi min: m root: isRoot into: leaves [
    | d dd |
    (isRoot ifTrue: [count >= 2] ifFalse: [count >= (m max: 2)]) ifFalse: [^self error: 'btree: inner underflow'].
    2 to: count - 1 do: [:i | ((keys at: i - 1) < (keys at: i)) ifFalse: [^self error: 'btree: separators out of order']].
    d := nil.
    1 to: count do: [:j |
      dd := (children at: j)
        verifyLo: (j = 1 ifTrue: [lo] ifFalse: [keys at: j - 1])
        hi: (j = count ifTrue: [hi] ifFalse: [keys at: j])
        min: m root: false into: leaves.
      (d notNil and: [d ~= dd]) ifTrue: [^self error: 'btree: leaves at different depths'].
      d := dd].
    ^d + 1
  ]
  leafFor: key [ ^(children at: (self childIndex: key)) leafFor: key ]
  firstLeaf [ ^(children at: 1) firstLeaf ]
  depth [ ^(children at: 1) depth + 1 ]
]

Object subclass: PersistentDictionary [
  | root size order |
  PersistentDictionary class >> new [ ^self new: 32 ]
  PersistentDictionary class >> new: order [ ^self basicNew setOrder: order ]
  setOrder: n [ order := n max: 4. root := BTreeLeaf new: order. size := 0 ]
  size [ ^size ]
  isEmpty [ ^size = 0 ]
  notEmpty [ ^size > 0 ]
  order [ ^order ]
  "hauteur de l'arbre (1 = une seule feuille)"
  depth [ ^root depth ]
  at: key ifAbsent: aBlock [ ^root at: key ifAbsent: aBlock ]
  at: key [ ^self at: key ifAbsent: [self error: 'key not found'] ]
  includesKey: key [ | absent | absent := false. self at: key ifAbsent: [absent := true]. ^absent not ]
  at: key ifAbsentPut: aBlock [ ^self at: key ifAbsent: [self at: key put: aBlock value] ]
  at: key put: value [
    | r added |
    added := false.
    r := root at: key put: value order: order added: [:b | added := b].
    added ifTrue: [size := size + 1].
    r isNil ifFalse: [root := BTreeInner new: order left: root sep: r key right: r value].
    ^value
  ]
  removeKey: key ifAbsent: aBlock [
    | v absent |
    absent := false.
    v := root at: key ifAbsent: [absent := true].
    absent ifTrue: [^aBlock value].
    root removeKey: key order: order.
    size := size - 1.
    (root isLeaf not and: [root count = 1]) ifTrue: [root := root children at: 1].
    ^v
  ]
  "invariants (tests) : rend vrai, ou une erreur"
  verify [
    | leaves leaf n |
    leaves := OrderedCollection new.
    root verifyLo: nil hi: nil min: order // 2 root: true into: leaves.
    leaf := root firstLeaf. n := 0.
    1 to: leaves size do: [:i | | l |
      l := leaves at: i.
      l == leaf ifFalse: [^self error: 'btree: broken leaf chain'].
      n := n + l count.
      leaf := l next].
    leaf isNil ifFalse: [^self error: 'btree: leaf chain too long'].
    n = size ifFalse: [^self error: 'btree: size mismatch'].
    ^true
  ]
  removeKey: key [ ^self removeKey: key ifAbsent: [self error: 'key not found'] ]
  "dans l'ordre des clés"
  keysAndValuesDo: aBlock [
    | leaf |
    leaf := root firstLeaf.
    [leaf == nil] whileFalse: [
      1 to: leaf count do: [:i | aBlock value: (leaf keys at: i) value: (leaf values at: i)].
      leaf := leaf next]
  ]
  "clés dans [low, high] (bornes comprises), dans l'ordre"
  from: low to: high keysAndValuesDo: aBlock [
    | leaf i done k |
    leaf := root leafFor: low.
    i := leaf find: low.
    done := false.
    [done or: [leaf == nil]] whileFalse: [
      [done not and: [i <= leaf count]] whileTrue: [
        k := leaf keys at: i.
        high < k ifTrue: [done := true] ifFalse: [aBlock value: k value: (leaf values at: i). i := i + 1]].
      leaf := leaf next.
      i := 1]
  ]
  "clés dans [low, high], bornes comprises, nil : pas de borne"
  openFrom: low to: high keysAndValuesDo: aBlock [
    | leaf i k |
    low isNil
      ifTrue: [leaf := root firstLeaf. i := 1]
      ifFalse: [leaf := root leafFor: low. i := leaf find: low].
    [leaf == nil] whileFalse: [
      [i <= leaf count] whileTrue: [
        k := leaf keys at: i.
        (high notNil and: [high < k]) ifTrue: [^self].
        aBlock value: k value: (leaf values at: i).
        i := i + 1].
      leaf := leaf next.
      i := 1]
  ]
  from: low to: high do: aBlock [ self from: low to: high keysAndValuesDo: [:k :v | aBlock value: v] ]
  do: aBlock [ self keysAndValuesDo: [:k :v | aBlock value: v] ]
  keysDo: aBlock [ self keysAndValuesDo: [:k :v | aBlock value: k] ]
  associationsDo: aBlock [ self keysAndValuesDo: [:k :v | aBlock value: k -> v] ]
  keys [ | r | r := OrderedCollection new. self keysDo: [:k | r add: k]. ^r ]
  values [ | r | r := OrderedCollection new. self do: [:v | r add: v]. ^r ]
  "plus petite clé (nil si vide)"
  firstKey [ | r | r := nil. self keysAndValuesDo: [:k :v | r isNil ifTrue: [r := k]]. ^r ]
  printOn: aStream [ aStream nextPutAll: 'a PersistentDictionary('; print: size; nextPut: $) ]
]

Object subclass: PersistentSet [
  | dict |
  PersistentSet class >> new [ ^self new: 32 ]
  PersistentSet class >> new: order [ ^self basicNew setDict: (PersistentDictionary new: order) ]
  setDict: d [ dict := d ]
  add: x [ dict at: x put: true. ^x ]
  addAll: aCollection [ aCollection do: [:x | self add: x]. ^aCollection ]
  remove: x ifAbsent: aBlock [ (dict includesKey: x) ifFalse: [^aBlock value]. dict removeKey: x. ^x ]
  remove: x [ ^self remove: x ifAbsent: [self error: 'Object not found'] ]
  includes: x [ ^dict includesKey: x ]
  size [ ^dict size ]
  isEmpty [ ^dict isEmpty ]
  do: aBlock [ dict keysDo: aBlock ]
  from: low to: high do: aBlock [ dict from: low to: high keysAndValuesDo: [:k :v | aBlock value: k] ]
  asArray [ | r | r := OrderedCollection new. self do: [:x | r add: x]. ^r asArray ]
  printOn: aStream [ aStream nextPutAll: 'a PersistentSet('; print: dict size; nextPut: $) ]
]

"--- PersistentList : B-arbre compté"
Object subclass: CListLeaf [
  | count items |
  CListLeaf class >> new: order [ ^self new setOrder: order ]
  setOrder: order [ count := 0. items := Array new: order + 1 ]
  count [ ^count ] items [ ^items ]
  setCount: n [ count := n ]
  size [ ^count ]
  at: i [ ^items at: i ]
  at: i put: x [ ^items at: i put: x ]
  "insère x au rang i (1..count+1) ; rend nil ou la nouvelle feuille de droite (coupure)"
  insert: x at: i order: order [
    i <= count ifTrue: [items primReplaceFrom: i + 1 to: count + 1 with: items startingAt: i].
    items at: i put: x.
    count := count + 1.
    count > order ifFalse: [^nil].
    ^self split: order
  ]
  split: order [
    | right half n |
    half := count // 2.
    n := count - half.
    right := CListLeaf new: order.
    right items primReplaceFrom: 1 to: n with: items startingAt: half + 1.
    right setCount: n.
    items from: half + 1 to: items size put: nil.
    count := half.
    ^right
  ]
  removeAt: i [
    | x |
    x := items at: i.
    i < count ifTrue: [items primReplaceFrom: i to: count - 1 with: items startingAt: i + 1].
    items at: count put: nil.
    count := count - 1.
    ^x
  ]
  from: a to: b do: aBlock [ a to: b do: [:i | aBlock value: (items at: i)] ]
  depth [ ^1 ]
  removeAt: i order: order [ ^self removeAt: i ]
  isLeaf [ ^true ]
  popFirst [ ^self removeAt: 1 ]
  popLast [ ^self removeAt: count ]
  pushFirst: x [ count > 0 ifTrue: [items primReplaceFrom: 2 to: count + 1 with: items startingAt: 1]. items at: 1 put: x. count := count + 1 ]
  pushLast: x [ count := count + 1. items at: count put: x ]
  absorb: right [
    right count > 0 ifTrue: [items primReplaceFrom: count + 1 to: count + right count with: right items startingAt: 1].
    count := count + right count
  ]
  verifyMin: m root: isRoot [
    (isRoot or: [count >= m]) ifFalse: [^self error: 'btree: leaf underflow'].
    ^{1. count}
  ]
]

Object subclass: CListInner [
  | count children sizes |
  CListInner class >> new: order [ ^self new setOrder: order ]
  setOrder: order [ count := 0. children := Array new: order + 1. sizes := Array new: order + 1 ]
  count [ ^count ] children [ ^children ] sizes [ ^sizes ]
  setCount: n [ count := n ]
  size [ | n | n := 0. 1 to: count do: [:i | n := n + (sizes at: i)]. ^n ]
  setChildren: aCollection [
    1 to: aCollection size do: [:i | children at: i put: (aCollection at: i). sizes at: i put: (aCollection at: i) size].
    count := aCollection size
  ]
  "rang i (1-based) → {rang de l'enfant. rang dans l'enfant}"
  locate: i [
    | k r |
    k := 1. r := i.
    [k < count and: [r > (sizes at: k)]] whileTrue: [r := r - (sizes at: k). k := k + 1].
    ^{k. r}
  ]
  at: i [ | p | p := self locate: i. ^(children at: (p at: 1)) at: (p at: 2) ]
  at: i put: x [ | p | p := self locate: i. ^(children at: (p at: 1)) at: (p at: 2) put: x ]
  insert: x at: i order: order [
    | p k r right |
    "au-delà du dernier : dans le dernier enfant"
    p := self locate: i.
    k := p at: 1. r := p at: 2.
    right := (children at: k) insert: x at: r order: order.
    sizes at: k put: (sizes at: k) + 1.
    right isNil ifTrue: [^nil].
    sizes at: k put: (children at: k) size.
    k < count ifTrue: [
      children primReplaceFrom: k + 2 to: count + 1 with: children startingAt: k + 1.
      sizes primReplaceFrom: k + 2 to: count + 1 with: sizes startingAt: k + 1].
    children at: k + 1 put: right.
    sizes at: k + 1 put: right size.
    count := count + 1.
    count > order ifFalse: [^nil].
    ^self split: order
  ]
  split: order [
    | right half n |
    half := count // 2.
    n := count - half.
    right := CListInner new: order.
    right children primReplaceFrom: 1 to: n with: children startingAt: half + 1.
    right sizes primReplaceFrom: 1 to: n with: sizes startingAt: half + 1.
    right setCount: n.
    children from: half + 1 to: children size put: nil.
    sizes from: half + 1 to: sizes size put: nil.
    count := half.
    ^right
  ]
  removeAt: i order: order [
    | p x |
    p := self locate: i.
    x := (children at: (p at: 1)) removeAt: (p at: 2) order: order.
    sizes at: (p at: 1) put: (sizes at: (p at: 1)) - 1.
    self fixChild: (p at: 1) order: order.
    ^x
  ]
  isLeaf [ ^false ]
  fixChild: i order: order [
    | m c left right |
    m := order // 2.
    c := children at: i.
    c isLeaf ifFalse: [m := m max: 2].
    c count >= m ifTrue: [^self].
    left := i > 1 ifTrue: [children at: i - 1] ifFalse: [nil].
    right := i < count ifTrue: [children at: i + 1] ifFalse: [nil].
    (left notNil and: [left count > m]) ifTrue: [
      c pushFirst: left popLast. self resize: i - 1; resize: i. ^self].
    (right notNil and: [right count > m]) ifTrue: [
      c pushLast: right popFirst. self resize: i; resize: i + 1. ^self].
    left notNil ifTrue: [left absorb: c. self resize: i - 1. ^self removeChildAt: i].
    c absorb: right.
    self resize: i.
    ^self removeChildAt: i + 1
  ]
  resize: j [ sizes at: j put: (children at: j) size ]
  removeChildAt: j [
    j < count ifTrue: [
      children primReplaceFrom: j to: count - 1 with: children startingAt: j + 1.
      sizes primReplaceFrom: j to: count - 1 with: sizes startingAt: j + 1].
    children at: count put: nil.
    sizes at: count put: nil.
    count := count - 1
  ]
  popFirst [ | c | c := children at: 1. self removeChildAt: 1. ^c ]
  popLast [ | c | c := children at: count. self removeChildAt: count. ^c ]
  pushFirst: aNode [
    children primReplaceFrom: 2 to: count + 1 with: children startingAt: 1.
    sizes primReplaceFrom: 2 to: count + 1 with: sizes startingAt: 1.
    children at: 1 put: aNode.
    sizes at: 1 put: aNode size.
    count := count + 1
  ]
  pushLast: aNode [ count := count + 1. children at: count put: aNode. sizes at: count put: aNode size ]
  absorb: right [
    children primReplaceFrom: count + 1 to: count + right count with: right children startingAt: 1.
    sizes primReplaceFrom: count + 1 to: count + right count with: right sizes startingAt: 1.
    count := count + right count
  ]
  "{profondeur. nombre d'éléments}, ou une erreur"
  verifyMin: m root: isRoot [
    | d n r |
    (isRoot ifTrue: [count >= 2] ifFalse: [count >= (m max: 2)]) ifFalse: [^self error: 'btree: inner underflow'].
    d := nil. n := 0.
    1 to: count do: [:j |
      r := (children at: j) verifyMin: m root: false.
      (r at: 2) = (sizes at: j) ifFalse: [^self error: 'btree: wrong subtree size'].
      (d notNil and: [d ~= (r at: 1)]) ifTrue: [^self error: 'btree: leaves at different depths'].
      d := r at: 1.
      n := n + (r at: 2)].
    ^{d + 1. n}
  ]
  "éléments a..b (rangs dans ce sous-arbre)"
  from: a to: b do: aBlock [
    | base k lo hi |
    base := 0.
    k := 1.
    [k <= count and: [base < b]] whileTrue: [
      lo := (a - base) max: 1.
      hi := (b - base) min: (sizes at: k).
      lo <= hi ifTrue: [(children at: k) from: lo to: hi do: aBlock].
      base := base + (sizes at: k).
      k := k + 1]
  ]
  depth [ ^(children at: 1) depth + 1 ]
]

Object subclass: PersistentList [
  | root size order |
  PersistentList class >> new [ ^self new: 32 ]
  PersistentList class >> new: order [ ^self basicNew setOrder: order ]
  PersistentList class >> withAll: aCollection [ | l | l := self new. aCollection do: [:x | l add: x]. ^l ]
  setOrder: n [ order := n max: 4. root := CListLeaf new: order. size := 0 ]
  size [ ^size ]
  isEmpty [ ^size = 0 ]
  notEmpty [ ^size > 0 ]
  depth [ ^root depth ]
  check: i [ (i isInteger and: [i >= 1 and: [i <= size]]) ifFalse: [^IndexOutOfRange new signal: 'index ' , i printString , ' out of bounds'] ]
  at: i [ self check: i. ^root at: i ]
  at: i put: x [ self check: i. ^root at: i put: x ]
  first [ ^self at: 1 ]
  last [ ^self at: size ]
  "insère x pour qu'il soit au rang i (1..size+1)"
  insert: x before: i [
    | right |
    (i isInteger and: [i >= 1 and: [i <= (size + 1)]]) ifFalse: [^IndexOutOfRange new signal: 'index ' , i printString , ' out of bounds'].
    right := root insert: x at: i order: order.
    size := size + 1.
    right isNil ifFalse: [| r | r := CListInner new: order. r setChildren: {root. right}. root := r].
    ^x
  ]
  add: x [ ^self insert: x before: size + 1 ]
  addLast: x [ ^self add: x ]
  addFirst: x [ ^self insert: x before: 1 ]
  addAll: aCollection [ aCollection do: [:x | self add: x]. ^aCollection ]
  removeIndex: i [
    | x |
    self check: i.
    x := root removeAt: i order: order.
    size := size - 1.
    (root isLeaf not and: [root count = 1]) ifTrue: [root := root children at: 1].
    ^x
  ]
  "invariants (tests) : rend vrai, ou une erreur"
  verify [
    | r |
    r := root verifyMin: order // 2 root: true.
    (r at: 2) = size ifFalse: [^self error: 'btree: size mismatch'].
    ^true
  ]
  removeFirst [ ^self removeIndex: 1 ]
  removeLast [ ^self removeIndex: size ]
  from: a to: b do: aBlock [ (a <= b and: [size > 0]) ifTrue: [root from: (a max: 1) to: (b min: size) do: aBlock] ]
  do: aBlock [ self from: 1 to: size do: aBlock ]
  doWithIndex: aBlock [ | i | i := 0. self do: [:x | i := i + 1. aBlock value: x value: i] ]
  asArray [ | r i | r := Array new: size. i := 0. self do: [:x | i := i + 1. r at: i put: x]. ^r ]
  printOn: aStream [ aStream nextPutAll: 'a PersistentList('; print: size; nextPut: $) ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array IndexOutOfRange Object OrderedCollection"
