"Collections persistantes (fonctionnelles) : immuables, à partage de structure. Une « modification »
 rend une nouvelle collection et laisse l'ancienne intacte et valable ; les deux partagent tout ce qui
 n'a pas changé (copie du seul chemin touché, comme Clojure).

 PList : liste chaînée (cellules), copyWithFirst: et rest en O(1), taille en O(1).
 PVector : vecteur en trie de largeur 32 avec une queue (Bagwell, Clojure) : at:, copyAt:put:,
   copyWith: (ajout en fin), copyWithoutLast en O(log32 n).
 PMap : table de hachage en trie compressé (CHAMP : deux bitmaps par nœud, données puis sous-nœuds ;
   forme canonique : deux tables égales ont la même structure) ; clés comparées par = et hash.
   PSet : un PMap (valeur true).
 PSortedMap : table triée en arbre AVL (clés comparées par < et =, d'un même genre) : parcours dans
   l'ordre, intervalles, première et dernière clé. PSortedSet : un PSortedMap.

 Messages qui modifieraient (add:, at:put:, remove:…) : erreur ; les versions fonctionnelles
 s'appellent copyWith:, copyAt:put:, copyWithout:, copyWithoutKey:, copyWithoutLast, copyWithFirst:.
 Les nœuds sont des objets ordinaires jamais écrits après leur construction : rangée dans la base
 objet, une collection se charge par morceaux, et une nouvelle version ne fait écrire au commit que
 les nœuds neufs (une dizaine pour une modification d'un PVector ou d'un PMap d'un million
 d'éléments) ; une nouvelle version se calcule même hors transaction (seuls les objets déjà rangés
 sont protégés), seule son rangement en demande une. Dans une base, les clés d'un PMap ou d'un PSet
 doivent avoir un hachage de valeur (entiers, chaînes, symboles, caractères, collections
 persistantes…) : un hachage d'identité change d'une session à l'autre. Le code des nœuds compare à
 nil par == (un objet pas encore chargé n'est pas chargé pour rien)."

"--- base commune"
Collection subclass: PCollection [
  PCollection class >> new [ ^self empty ]
  PCollection class >> empty [ ^self subclassResponsibility ]
  PCollection class >> with: a [ ^self withAll: {a} ]
  PCollection class >> with: a with: b [ ^self withAll: {a. b} ]
  PCollection class >> with: a with: b with: c [ ^self withAll: {a. b. c} ]
  PCollection class >> with: a with: b with: c with: d [ ^self withAll: {a. b. c. d} ]
  PCollection class >> withAll: aCollection [ ^aCollection inject: self empty into: [:r :e | r copyWith: e] ]

  "tableaux : copies avec un élément de plus, de moins, ou remplacé (jamais d'écriture dans un
   tableau partagé)"
  PCollection class >> array: a insert: x at: i [
    | r n |
    n := a size.
    r := Array new: n + 1.
    r primReplaceFrom: 1 to: i - 1 with: a startingAt: 1.
    r at: i put: x.
    r primReplaceFrom: i + 1 to: n + 1 with: a startingAt: i.
    ^r
  ]
  PCollection class >> array: a removeAt: i [
    | r n |
    n := a size.
    r := Array new: n - 1.
    r primReplaceFrom: 1 to: i - 1 with: a startingAt: 1.
    r primReplaceFrom: i to: n - 1 with: a startingAt: i + 1.
    ^r
  ]
  PCollection class >> array: a at: i put: x [ ^a copy at: i put: x; yourself ]
  PCollection class >> array: a first: n [
    | r |
    r := Array new: n.
    r primReplaceFrom: 1 to: n with: a startingAt: 1.
    ^r
  ]

  isPersistentCollection [ ^true ]
  immutable [ ^self error: self class name , ' is immutable (use copyWith:, copyAt:put:, copyWithout:…)' ]
  add: x [ ^self immutable ]
  addAll: c [ ^self immutable ]
  addFirst: x [ ^self immutable ]
  addLast: x [ ^self immutable ]
  remove: x [ ^self immutable ]
  remove: x ifAbsent: aBlock [ ^self immutable ]
  removeAll [ ^self immutable ]
  removeFirst [ ^self immutable ]
  removeLast [ ^self immutable ]
  removeKey: k [ ^self immutable ]
  removeKey: k ifAbsent: aBlock [ ^self immutable ]
  at: i put: x [ ^self immutable ]
  "une valeur immuable : copier rend elle-même"
  copy [ ^self ]
  copyWithAll: aCollection [ ^aCollection inject: self into: [:r :e | r copyWith: e] ]
]

Object extend [ isPersistentCollection [ ^false ] ]

"--- PList"
PCollection subclass: PList [
  | first rest size |
  PList class >> empty [ ^self basicNew setFirst: nil rest: nil size: 0 ]
  PList class >> first: x rest: aPList [ ^self basicNew setFirst: x rest: aPList size: aPList size + 1 ]
  "dans l'ordre de la collection"
  PList class >> withAll: aCollection [
    | r |
    r := self empty.
    aCollection asArray reverseDo: [:e | r := r copyWithFirst: e].
    ^r
  ]
  setFirst: x rest: aPList size: n [ first := x. rest := aPList. size := n ]
  size [ ^size ]
  isEmpty [ ^size = 0 ]
  notEmpty [ ^size > 0 ]
  first [ size = 0 ifTrue: [^self error: 'empty list']. ^first ]
  "la liste sans son premier élément (partagée, O(1))"
  rest [ size = 0 ifTrue: [^self error: 'empty list']. ^rest ]
  allButFirst [ ^self rest ]
  copyWithFirst: x [ ^PList first: x rest: self ]
  "ajouter : en tête (l'opération en O(1) d'une liste)"
  copyWith: x [ ^self copyWithFirst: x ]
  do: aBlock [
    | l |
    l := self.
    [l size > 0] whileTrue: [aBlock value: l first. l := l rest]
  ]
  last [ | l | size = 0 ifTrue: [^self error: 'empty list']. l := self. [l size > 1] whileTrue: [l := l rest]. ^l first ]
  at: i [
    | l |
    (i isInteger and: [i between: 1 and: size]) ifFalse: [^IndexOutOfRange new signal: 'index ' , i printString , ' out of range'].
    l := self.
    i - 1 timesRepeat: [l := l rest].
    ^l first
  ]
  reverse [ | r | r := PList empty. self do: [:e | r := r copyWithFirst: e]. ^r ]
  "les n premiers (copiés) ; le reste est partagé par drop:"
  take: n [ | a | a := OrderedCollection new. self do: [:e | a size < n ifTrue: [a add: e]]. ^PList withAll: a ]
  drop: n [ | l | l := self. [n > 0 and: [l size > 0]] whileTrue: [l := l rest. n := n - 1]. ^l ]
  "concaténation : self est copiée, l'argument partagé"
  , aPList [
    | r |
    r := aPList class == PList ifTrue: [aPList] ifFalse: [PList withAll: aPList].
    self asArray reverseDo: [:e | r := r copyWithFirst: e].
    ^r
  ]
  collect: aBlock [ ^PList withAll: (super collect: aBlock) ]
  select: aBlock [ ^PList withAll: (super select: aBlock) ]
  copyWithout: x [ ^self reject: [:e | e = x] ]
  asArray [ | a i | a := Array new: size. i := 0. self do: [:e | a at: (i := i + 1) put: e]. ^a ]
  = other [
    | a b |
    self == other ifTrue: [^true].
    (other isPersistentCollection and: [other class == PList and: [other size = size]]) ifFalse: [^false].
    a := self. b := other.
    [a size > 0] whileTrue: [
      a == b ifTrue: [^true].
      a first = b first ifFalse: [^false].
      a := a rest. b := b rest].
    ^true
  ]
  hash [ | h | h := size. self do: [:e | h := (h * 31 + e hash) bitAnd: 1073741823]. ^h ]
]

"--- PVector"
PCollection subclass: PVector [
  | count shift root tail |
  PVector class >> empty [ ^self basicNew setCount: 0 shift: 5 root: (Array new: 0) tail: (Array new: 0) ]
  "construit d'un coup : feuilles pleines de 32, la dernière tranche devient la queue, puis les
   niveaux du trie de bas en haut (même forme que par des ajouts successifs)"
  PVector class >> withAll: aCollection [
    | a n nodes tailSize s chunks |
    a := aCollection asArray.
    n := a size.
    n = 0 ifTrue: [^self empty].
    tailSize := n - (n - 1 // 32 * 32).
    nodes := OrderedCollection new.
    1 to: n - tailSize by: 32 do: [:i | | leaf |
      leaf := Array new: 32.
      leaf primReplaceFrom: 1 to: 32 with: a startingAt: i.
      nodes add: leaf].
    s := 5.
    [nodes size > 32] whileTrue: [
      chunks := OrderedCollection new.
      1 to: nodes size by: 32 do: [:i | | m node |
        m := (nodes size - i + 1) min: 32.
        node := Array new: m.
        1 to: m do: [:j | node at: j put: (nodes at: i + j - 1)].
        chunks add: node].
      nodes := chunks.
      s := s + 5].
    ^self basicNew setCount: n shift: s root: nodes asArray tail: (a copyFrom: n - tailSize + 1 to: n)
  ]
  PVector class >> new: n withAll: v [ ^self withAll: (Array new: n withAll: v) ]
  setCount: n shift: s root: r tail: t [ count := n. shift := s. root := r. tail := t ]
  size [ ^count ]
  isEmpty [ ^count = 0 ]
  notEmpty [ ^count > 0 ]
  "rang (à partir de 0) du premier élément de la queue"
  tailOff [ count <= 32 ifTrue: [^0]. ^(count - 1 bitShift: -5) bitShift: 5 ]
  "feuille qui contient le rang i (à partir de 0)"
  leafFor: i [
    | node level |
    i >= self tailOff ifTrue: [^tail].
    node := root. level := shift.
    [level > 0] whileTrue: [
      node := node at: ((i bitShift: 0 - level) bitAnd: 31) + 1.
      level := level - 5].
    ^node
  ]
  checkIndex: k [
    (k isInteger and: [k between: 1 and: count]) ifFalse: [
      ^IndexOutOfRange new signal: 'index ' , k printString , ' out of range: ' , count printString , ' elements']
  ]
  at: k [ self checkIndex: k. ^(self leafFor: k - 1) at: (k - 1 bitAnd: 31) + 1 ]
  at: k ifAbsent: aBlock [ (k isInteger and: [k between: 1 and: count]) ifFalse: [^aBlock value]. ^self at: k ]
  first [ ^self at: 1 ]
  last [ ^self at: count ]

  "nouvelle version où l'élément k vaut v (le chemin de la racine à sa feuille est copié)"
  copyAt: k put: v [
    | i |
    self checkIndex: k.
    i := k - 1.
    i >= self tailOff ifTrue: [
      ^PVector basicNew setCount: count shift: shift root: root tail: (PCollection array: tail at: (i bitAnd: 31) + 1 put: v)].
    ^PVector basicNew setCount: count shift: shift root: (self assoc: shift node: root index: i value: v) tail: tail
  ]
  assoc: level node: node index: i value: v [
    | slot |
    level = 0 ifTrue: [^PCollection array: node at: (i bitAnd: 31) + 1 put: v].
    slot := ((i bitShift: 0 - level) bitAnd: 31) + 1.
    ^PCollection array: node at: slot put: (self assoc: level - 5 node: (node at: slot) index: i value: v)
  ]

  "ajout en fin"
  copyWith: x [
    | newRoot newShift |
    count - self tailOff < 32 ifTrue: [
      ^PVector basicNew setCount: count + 1 shift: shift root: root tail: (PCollection array: tail insert: x at: tail size + 1)].
    "queue pleine : elle entre dans le trie"
    newShift := shift.
    (count bitShift: -5) > (1 bitShift: shift)
      ifTrue: [newRoot := Array with: root with: (self newPath: shift node: tail). newShift := shift + 5]
      ifFalse: [newRoot := self pushTail: shift parent: root leaf: tail].
    ^PVector basicNew setCount: count + 1 shift: newShift root: newRoot tail: (Array with: x)
  ]
  newPath: level node: node [ level = 0 ifTrue: [^node]. ^Array with: (self newPath: level - 5 node: node) ]
  pushTail: level parent: parent leaf: leaf [
    | slot child |
    slot := ((count - 1 bitShift: 0 - level) bitAnd: 31) + 1.
    level = 5 ifTrue: [child := leaf] ifFalse: [
      child := slot <= parent size
        ifTrue: [self pushTail: level - 5 parent: (parent at: slot) leaf: leaf]
        ifFalse: [self newPath: level - 5 node: leaf]].
    slot <= parent size ifTrue: [^PCollection array: parent at: slot put: child].
    ^PCollection array: parent insert: child at: slot
  ]

  "sans le dernier élément"
  copyWithoutLast [
    | newTail newRoot newShift |
    count = 0 ifTrue: [^self error: 'empty vector'].
    count = 1 ifTrue: [^PVector empty].
    count - self tailOff > 1 ifTrue: [
      ^PVector basicNew setCount: count - 1 shift: shift root: root tail: (PCollection array: tail first: tail size - 1)].
    newTail := self leafFor: count - 2.
    newRoot := self popTail: shift node: root.
    newRoot == nil ifTrue: [newRoot := Array new: 0].
    newShift := shift.
    (shift > 5 and: [newRoot size = 1]) ifTrue: [newRoot := newRoot at: 1. newShift := shift - 5].
    ^PVector basicNew setCount: count - 1 shift: newShift root: newRoot tail: newTail
  ]
  popTail: level node: node [
    | slot child |
    slot := ((count - 2 bitShift: 0 - level) bitAnd: 31) + 1.
    level > 5 ifTrue: [
      child := self popTail: level - 5 node: (node at: slot).
      (child == nil and: [slot = 1]) ifTrue: [^nil].
      child == nil ifTrue: [^PCollection array: node first: slot - 1].
      ^PCollection array: node at: slot put: child].
    slot = 1 ifTrue: [^nil].
    ^PCollection array: node first: slot - 1
  ]

  "parcours : les feuilles du trie dans l'ordre, puis la queue"
  leavesDo: aBlock [ self node: root level: shift leavesDo: aBlock. count > 0 ifTrue: [aBlock value: tail] ]
  node: node level: level leavesDo: aBlock [
    level = 0 ifTrue: [^aBlock value: node].
    node do: [:child | self node: child level: level - 5 leavesDo: aBlock]
  ]
  do: aBlock [ self leavesDo: [:leaf | leaf do: aBlock] ]
  doWithIndex: aBlock [ | i | i := 0. self do: [:e | aBlock value: e value: (i := i + 1)] ]
  keysAndValuesDo: aBlock [ | i | i := 0. self do: [:e | aBlock value: (i := i + 1) value: e] ]
  reverseDo: aBlock [ count to: 1 by: -1 do: [:k | aBlock value: (self at: k)] ]
  asArray [ | a i | a := Array new: count. i := 0. self do: [:e | a at: (i := i + 1) put: e]. ^a ]
  indexOf: x [ self doWithIndex: [:e :i | e = x ifTrue: [^i]]. ^0 ]
  collect: aBlock [ ^PVector withAll: (super collect: aBlock) ]
  select: aBlock [ ^PVector withAll: (super select: aBlock) ]
  copyWithout: x [ ^self reject: [:e | e = x] ]
  copyFrom: start to: stop [ ^PVector withAll: ((start to: stop) collect: [:k | self at: k]) ]
  reverse [ ^PVector withAll: self asArray reverse ]
  , aCollection [ ^self copyWithAll: aCollection ]
  = other [
    self == other ifTrue: [^true].
    (other isPersistentCollection and: [other class == PVector and: [other size = count]]) ifFalse: [^false].
    1 to: count do: [:k | (self at: k) = (other at: k) ifFalse: [^false]].
    ^true
  ]
  hash [ | h | h := count. self do: [:e | h := (h * 31 + e hash) bitAnd: 1073741823]. ^h ]
  "profondeur du trie (tests)"
  depth [ ^shift // 5 ]
]

"--- PMap (CHAMP)"
Object subclass: PMapNode [
  | dataMap nodeMap items |
  BitCounts := nil.
  PMapNode class >> bitCounts [
    | t |
    BitCounts == nil ifFalse: [^BitCounts].
    t := Array new: 256.
    t at: 1 put: 0.
    1 to: 255 do: [:i | t at: i + 1 put: (t at: (i bitShift: -1) + 1) + (i bitAnd: 1)].
    ^BitCounts := t
  ]
  "nombre de bits à 1 (bitmap de 32 bits)"
  PMapNode class >> bitCount: x [
    | t |
    t := self bitCounts.
    ^(t at: (x bitAnd: 255) + 1) + (t at: ((x bitShift: -8) bitAnd: 255) + 1)
      + (t at: ((x bitShift: -16) bitAnd: 255) + 1) + (t at: (x bitShift: -24) + 1)
  ]
  PMapNode class >> empty [ ^self data: 0 nodes: 0 items: (Array new: 0) ]
  PMapNode class >> data: d nodes: n items: a [ ^self basicNew setData: d nodes: n items: a ]
  PMapNode class >> hashOf: key [ ^key hash bitAnd: 1073741823 ]
  "nœud qui contient deux entrées de hachages h1, h2 à partir du décalage s"
  PMapNode class >> merge: k1 value: v1 hash: h1 with: k2 value: v2 hash: h2 shift: s [
    | f1 f2 |
    s >= 30 ifTrue: [^PMapCollision hash: h1 items: {k1. v1. k2. v2}].
    f1 := (h1 bitShift: 0 - s) bitAnd: 31.
    f2 := (h2 bitShift: 0 - s) bitAnd: 31.
    f1 = f2 ifTrue: [
      ^self data: 0 nodes: (1 bitShift: f1) items: {self merge: k1 value: v1 hash: h1 with: k2 value: v2 hash: h2 shift: s + 5}].
    ^self data: ((1 bitShift: f1) bitOr: (1 bitShift: f2)) nodes: 0
      items: (f1 < f2 ifTrue: [{k1. v1. k2. v2}] ifFalse: [{k2. v2. k1. v1}])
  ]
  setData: d nodes: n items: a [ dataMap := d. nodeMap := n. items := a ]
  dataCount [ ^PMapNode bitCount: dataMap ]
  nodeCount [ ^PMapNode bitCount: nodeMap ]
  "rang (à partir de 1) de la clé de l'entrée du bit, et du sous-nœud du bit"
  dataIndex: bit [ ^(PMapNode bitCount: (dataMap bitAnd: bit - 1)) * 2 + 1 ]
  nodeIndex: bit [ ^self dataCount * 2 + (PMapNode bitCount: (nodeMap bitAnd: bit - 1)) + 1 ]
  "une seule entrée et aucun sous-nœud : remonte dans son parent"
  isSingleton [ ^nodeMap = 0 and: [items size = 2] ]
  singleKey [ ^items at: 1 ]
  singleValue [ ^items at: 2 ]

  at: key hash: h shift: s ifAbsent: aBlock [
    | bit i |
    bit := 1 bitShift: ((h bitShift: 0 - s) bitAnd: 31).
    (dataMap bitAnd: bit) = 0 ifFalse: [
      i := self dataIndex: bit.
      ^(items at: i) = key ifTrue: [items at: i + 1] ifFalse: [aBlock value]].
    (nodeMap bitAnd: bit) = 0 ifFalse: [^(items at: (self nodeIndex: bit)) at: key hash: h shift: s + 5 ifAbsent: aBlock].
    ^aBlock value
  ]
  "nouvelle version avec key -> v (self si rien ne change) ; added at: 1 := true si la clé est nouvelle"
  at: key put: v hash: h shift: s added: added [
    | bit i k sub newSub a |
    bit := 1 bitShift: ((h bitShift: 0 - s) bitAnd: 31).
    (dataMap bitAnd: bit) = 0 ifFalse: [
      i := self dataIndex: bit.
      k := items at: i.
      k = key ifTrue: [
        (items at: i + 1) == v ifTrue: [^self].
        ^PMapNode data: dataMap nodes: nodeMap items: (PCollection array: items at: i + 1 put: v)].
      added at: 1 put: true.
      sub := PMapNode merge: k value: (items at: i + 1) hash: (PMapNode hashOf: k) with: key value: v hash: h shift: s + 5.
      "l'entrée devient un sous-nœud"
      a := PCollection array: (PCollection array: items removeAt: i) removeAt: i.
      a := PCollection array: a insert: sub at: (self dataCount - 1) * 2 + (PMapNode bitCount: (nodeMap bitAnd: bit - 1)) + 1.
      ^PMapNode data: (dataMap bitXor: bit) nodes: (nodeMap bitOr: bit) items: a].
    (nodeMap bitAnd: bit) = 0 ifFalse: [
      i := self nodeIndex: bit.
      sub := items at: i.
      newSub := sub at: key put: v hash: h shift: s + 5 added: added.
      newSub == sub ifTrue: [^self].
      ^PMapNode data: dataMap nodes: nodeMap items: (PCollection array: items at: i put: newSub)].
    added at: 1 put: true.
    i := self dataIndex: bit.
    a := PCollection array: (PCollection array: items insert: v at: i) insert: key at: i.
    ^PMapNode data: (dataMap bitOr: bit) nodes: nodeMap items: a
  ]
  "nouvelle version sans key (self si absente) ; removed at: 1 := true sinon"
  removeKey: key hash: h shift: s removed: removed [
    | bit i sub newSub a |
    bit := 1 bitShift: ((h bitShift: 0 - s) bitAnd: 31).
    (dataMap bitAnd: bit) = 0 ifFalse: [
      i := self dataIndex: bit.
      (items at: i) = key ifFalse: [^self].
      removed at: 1 put: true.
      a := PCollection array: (PCollection array: items removeAt: i) removeAt: i.
      ^PMapNode data: (dataMap bitXor: bit) nodes: nodeMap items: a].
    (nodeMap bitAnd: bit) = 0 ifFalse: [
      i := self nodeIndex: bit.
      sub := items at: i.
      newSub := sub removeKey: key hash: h shift: s + 5 removed: removed.
      newSub == sub ifTrue: [^self].
      newSub isSingleton ifFalse: [^PMapNode data: dataMap nodes: nodeMap items: (PCollection array: items at: i put: newSub)].
      "le sous-nœud n'a plus qu'une entrée : elle remonte ici (forme canonique)"
      a := PCollection array: items removeAt: i.
      i := self dataIndex: bit.
      a := PCollection array: (PCollection array: a insert: newSub singleValue at: i) insert: newSub singleKey at: i.
      ^PMapNode data: (dataMap bitOr: bit) nodes: (nodeMap bitXor: bit) items: a].
    ^self
  ]
  keysAndValuesDo: aBlock [
    | d |
    d := self dataCount * 2.
    1 to: d by: 2 do: [:i | aBlock value: (items at: i) value: (items at: i + 1)].
    d + 1 to: items size do: [:i | (items at: i) keysAndValuesDo: aBlock]
  ]
  "invariants (tests) : bitmaps disjoints et tailles, sous-nœuds d'au moins deux entrées ; rend le
   nombre d'entrées"
  verifyAt: s root: isRoot [
    | n |
    (dataMap bitAnd: nodeMap) = 0 ifFalse: [^self error: 'PMap: bitmaps overlap'].
    items size = (self dataCount * 2 + self nodeCount) ifFalse: [^self error: 'PMap: bad node size'].
    n := self dataCount.
    self dataCount * 2 + 1 to: items size do: [:i | n := n + ((items at: i) verifyAt: s + 5 root: false)].
    (isRoot not and: [n < 2]) ifTrue: [^self error: 'PMap: non canonical node'].
    ^n
  ]
]

"entrées de même hachage sur 30 bits (au-delà du dernier niveau)"
Object subclass: PMapCollision [
  | hash items |
  PMapCollision class >> hash: h items: a [ ^self basicNew setHash: h items: a ]
  setHash: h items: a [ hash := h. items := a ]
  indexOf: key [ 1 to: items size by: 2 do: [:i | (items at: i) = key ifTrue: [^i]]. ^0 ]
  isSingleton [ ^items size = 2 ]
  singleKey [ ^items at: 1 ]
  singleValue [ ^items at: 2 ]
  at: key hash: h shift: s ifAbsent: aBlock [ | i | i := self indexOf: key. i = 0 ifTrue: [^aBlock value]. ^items at: i + 1 ]
  at: key put: v hash: h shift: s added: added [
    | i |
    i := self indexOf: key.
    i = 0 ifTrue: [
      added at: 1 put: true.
      ^PMapCollision hash: hash items: (PCollection array: (PCollection array: items insert: key at: items size + 1) insert: v at: items size + 2)].
    (items at: i + 1) == v ifTrue: [^self].
    ^PMapCollision hash: hash items: (PCollection array: items at: i + 1 put: v)
  ]
  removeKey: key hash: h shift: s removed: removed [
    | i |
    i := self indexOf: key.
    i = 0 ifTrue: [^self].
    removed at: 1 put: true.
    ^PMapCollision hash: hash items: (PCollection array: (PCollection array: items removeAt: i) removeAt: i)
  ]
  keysAndValuesDo: aBlock [ 1 to: items size by: 2 do: [:i | aBlock value: (items at: i) value: (items at: i + 1)] ]
  verifyAt: s root: isRoot [ items size >= 4 ifFalse: [^self error: 'PMap: non canonical collision']. ^items size // 2 ]
]

PCollection subclass: PMap [
  | root count |
  PMap class >> empty [ ^self basicNew setRoot: PMapNode empty count: 0 ]
  "Associations, ou dictionnaire"
  PMap class >> withAll: aCollection [
    | r |
    r := self empty.
    (aCollection isKindOf: Dictionary)
      ifTrue: [aCollection keysAndValuesDo: [:k :v | r := r copyAt: k put: v]]
      ifFalse: [aCollection do: [:a | r := r copyAt: a key put: a value]].
    ^r
  ]
  PMap class >> keys: keys values: values [
    | r |
    r := self empty.
    1 to: keys size do: [:i | r := r copyAt: (keys at: i) put: (values at: i)].
    ^r
  ]
  setRoot: aNode count: n [ root := aNode. count := n ]
  size [ ^count ]
  isEmpty [ ^count = 0 ]
  notEmpty [ ^count > 0 ]
  at: key [ ^self at: key ifAbsent: [self error: 'key not found'] ]
  at: key ifAbsent: aBlock [ ^root at: key hash: (PMapNode hashOf: key) shift: 0 ifAbsent: aBlock ]
  at: key ifPresent: aBlock [ ^aBlock value: (self at: key ifAbsent: [^nil]) ]
  includesKey: key [ self at: key ifAbsent: [^false]. ^true ]
  includes: v [ self do: [:x | x = v ifTrue: [^true]]. ^false ]
  copyAt: key put: v [
    | added r |
    added := Array new: 1.
    r := root at: key put: v hash: (PMapNode hashOf: key) shift: 0 added: added.
    r == root ifTrue: [^self].
    ^PMap basicNew setRoot: r count: ((added at: 1) == true ifTrue: [count + 1] ifFalse: [count])
  ]
  copyWithoutKey: key [
    | removed r |
    removed := Array new: 1.
    r := root removeKey: key hash: (PMapNode hashOf: key) shift: 0 removed: removed.
    r == root ifTrue: [^self].
    ^PMap basicNew setRoot: r count: count - 1
  ]
  "ajouter une Association"
  copyWith: anAssociation [ ^self copyAt: anAssociation key put: anAssociation value ]
  copyWithAll: aCollection [
    | r |
    r := self.
    (aCollection isKindOf: Dictionary) | (aCollection isKindOf: PMap)
      ifTrue: [aCollection keysAndValuesDo: [:k :v | r := r copyAt: k put: v]]
      ifFalse: [aCollection do: [:a | r := r copyAt: a key put: a value]].
    ^r
  ]
  keysAndValuesDo: aBlock [ root keysAndValuesDo: aBlock ]
  associationsDo: aBlock [ self keysAndValuesDo: [:k :v | aBlock value: (Association key: k value: v)] ]
  do: aBlock [ self keysAndValuesDo: [:k :v | aBlock value: v] ]
  keysDo: aBlock [ self keysAndValuesDo: [:k :v | aBlock value: k] ]
  keys [ | r | r := OrderedCollection new. self keysDo: [:k | r add: k]. ^r asArray ]
  values [ | r | r := OrderedCollection new. self do: [:v | r add: v]. ^r asArray ]
  "mêmes clés, valeurs transformées"
  collect: aBlock [ | r | r := PMap empty. self keysAndValuesDo: [:k :v | r := r copyAt: k put: (aBlock value: v)]. ^r ]
  select: aBlock [ | r | r := self. self keysAndValuesDo: [:k :v | (aBlock value: v) ifFalse: [r := r copyWithoutKey: k]]. ^r ]
  keysAndValuesSelect: aBlock [ | r | r := self. self keysAndValuesDo: [:k :v | (aBlock value: k value: v) ifFalse: [r := r copyWithoutKey: k]]. ^r ]
  asDictionary [ | d | d := Dictionary new. self keysAndValuesDo: [:k :v | d at: k put: v]. ^d ]
  = other [
    self == other ifTrue: [^true].
    (other isPersistentCollection and: [other class == PMap and: [other size = count]]) ifFalse: [^false].
    self keysAndValuesDo: [:k :v | (other at: k ifAbsent: [^false]) = v ifFalse: [^false]].
    ^true
  ]
  hash [ | h | h := count. self keysAndValuesDo: [:k :v | h := (h + (k hash bitXor: v hash)) bitAnd: 1073741823]. ^h ]
  printOn: aStream [
    aStream nextPutAll: self class name; nextPutAll: ' ('.
    self keysAndValuesDo: [:k :v | aStream print: k; nextPutAll: '->'; print: v; space].
    aStream nextPut: $)
  ]
  verify [ ^(root verifyAt: 0 root: true) = count ]
]

PCollection subclass: PSet [
  | map |
  PSet class >> empty [ ^self basicNew setMap: PMap empty ]
  setMap: aMap [ map := aMap ]
  size [ ^map size ]
  isEmpty [ ^map isEmpty ]
  notEmpty [ ^map notEmpty ]
  includes: x [ ^map includesKey: x ]
  copyWith: x [ | m | m := map copyAt: x put: true. m == map ifTrue: [^self]. ^PSet basicNew setMap: m ]
  copyWithout: x [ | m | m := map copyWithoutKey: x. m == map ifTrue: [^self]. ^PSet basicNew setMap: m ]
  do: aBlock [ map keysDo: aBlock ]
  collect: aBlock [ ^PSet withAll: (super collect: aBlock) ]
  select: aBlock [ | r | r := self. self do: [:x | (aBlock value: x) ifFalse: [r := r copyWithout: x]]. ^r ]
  union: aCollection [ ^self copyWithAll: aCollection ]
  intersection: aCollection [ ^self select: [:x | aCollection includes: x] ]
  difference: aCollection [ ^aCollection inject: self into: [:r :x | r copyWithout: x] ]
  = other [
    self == other ifTrue: [^true].
    (other isPersistentCollection and: [other class == PSet and: [other size = self size]]) ifFalse: [^false].
    self do: [:x | (other includes: x) ifFalse: [^false]].
    ^true
  ]
  hash [ | h | h := self size. self do: [:x | h := (h + x hash) bitAnd: 1073741823]. ^h ]
  verify [ ^map verify ]
]

"--- PSortedMap (AVL)"
Object subclass: PTreeNode [
  | key value left right height |
  PTreeNode class >> key: k value: v left: l right: r [ ^self basicNew setKey: k value: v left: l right: r ]
  PTreeNode class >> heightOf: n [ n == nil ifTrue: [^0]. ^n height ]
  "nœud équilibré (une ou deux rotations si les hauteurs diffèrent de 2)"
  PTreeNode class >> balance: k value: v left: l right: r [
    | hl hr lr rl |
    hl := self heightOf: l. hr := self heightOf: r.
    hl > (hr + 1) ifTrue: [
      (self heightOf: l left) >= (self heightOf: l right) ifTrue: [
        ^self key: l key value: l value left: l left right: (self key: k value: v left: l right right: r)].
      lr := l right.
      ^self key: lr key value: lr value
        left: (self key: l key value: l value left: l left right: lr left)
        right: (self key: k value: v left: lr right right: r)].
    hr > (hl + 1) ifTrue: [
      (self heightOf: r right) >= (self heightOf: r left) ifTrue: [
        ^self key: r key value: r value left: (self key: k value: v left: l right: r left) right: r right].
      rl := r left.
      ^self key: rl key value: rl value
        left: (self key: k value: v left: l right: rl left)
        right: (self key: r key value: r value left: rl right right: r right)].
    ^self key: k value: v left: l right: r
  ]
  PTreeNode class >> insert: k value: v in: n added: added [
    | l r |
    n == nil ifTrue: [added at: 1 put: true. ^self key: k value: v left: nil right: nil].
    k < n key ifTrue: [
      l := self insert: k value: v in: n left added: added.
      l == n left ifTrue: [^n].
      ^self balance: n key value: n value left: l right: n right].
    n key < k ifTrue: [
      r := self insert: k value: v in: n right added: added.
      r == n right ifTrue: [^n].
      ^self balance: n key value: n value left: n left right: r].
    n value == v ifTrue: [^n].
    ^self key: n key value: v left: n left right: n right
  ]
  PTreeNode class >> remove: k in: n removed: removed [
    | l r m |
    n == nil ifTrue: [^nil].
    k < n key ifTrue: [
      l := self remove: k in: n left removed: removed.
      l == n left ifTrue: [^n].
      ^self balance: n key value: n value left: l right: n right].
    n key < k ifTrue: [
      r := self remove: k in: n right removed: removed.
      r == n right ifTrue: [^n].
      ^self balance: n key value: n value left: n left right: r].
    removed at: 1 put: true.
    n left == nil ifTrue: [^n right].
    n right == nil ifTrue: [^n left].
    m := n right.
    [m left == nil] whileFalse: [m := m left].
    ^self balance: m key value: m value left: n left right: (self removeMin: n right)
  ]
  PTreeNode class >> removeMin: n [
    n left == nil ifTrue: [^n right].
    ^self balance: n key value: n value left: (self removeMin: n left) right: n right
  ]
  setKey: k value: v left: l right: r [
    key := k. value := v. left := l. right := r.
    height := ((PTreeNode heightOf: l) max: (PTreeNode heightOf: r)) + 1
  ]
  key [ ^key ] value [ ^value ] left [ ^left ] right [ ^right ] height [ ^height ]
  keysAndValuesDo: aBlock [
    left == nil ifFalse: [left keysAndValuesDo: aBlock].
    aBlock value: key value: value.
    right == nil ifFalse: [right keysAndValuesDo: aBlock]
  ]
  "clés de lo à hi comprises, dans l'ordre (seuls les sous-arbres concernés sont parcourus)"
  from: lo to: hi keysAndValuesDo: aBlock [
    (left ~~ nil and: [lo < key]) ifTrue: [left from: lo to: hi keysAndValuesDo: aBlock].
    (key < lo or: [hi < key]) ifFalse: [aBlock value: key value: value].
    (right ~~ nil and: [key < hi]) ifTrue: [right from: lo to: hi keysAndValuesDo: aBlock]
  ]
  reverseKeysAndValuesDo: aBlock [
    right == nil ifFalse: [right reverseKeysAndValuesDo: aBlock].
    aBlock value: key value: value.
    left == nil ifFalse: [left reverseKeysAndValuesDo: aBlock]
  ]
  "invariants (tests) : hauteurs, équilibre, ordre ; rend le nombre de nœuds"
  verifyAbove: lo below: hi [
    | n |
    (lo notNil and: [(lo < key) not]) ifTrue: [^self error: 'PSortedMap: order'].
    (hi notNil and: [(key < hi) not]) ifTrue: [^self error: 'PSortedMap: order'].
    height = (((PTreeNode heightOf: left) max: (PTreeNode heightOf: right)) + 1) ifFalse: [^self error: 'PSortedMap: height'].
    ((PTreeNode heightOf: left) - (PTreeNode heightOf: right)) abs > 1 ifTrue: [^self error: 'PSortedMap: balance'].
    n := 1.
    left == nil ifFalse: [n := n + (left verifyAbove: lo below: key)].
    right == nil ifFalse: [n := n + (right verifyAbove: key below: hi)].
    ^n
  ]
]

PCollection subclass: PSortedMap [
  | root count |
  PSortedMap class >> empty [ ^self basicNew setRoot: nil count: 0 ]
  PSortedMap class >> withAll: aCollection [ ^self empty copyWithAll: aCollection ]
  setRoot: aNode count: n [ root := aNode. count := n ]
  size [ ^count ]
  isEmpty [ ^count = 0 ]
  notEmpty [ ^count > 0 ]
  at: k [ ^self at: k ifAbsent: [self error: 'key not found'] ]
  at: k ifAbsent: aBlock [
    | n |
    n := root.
    [n == nil] whileFalse: [
      k < n key ifTrue: [n := n left] ifFalse: [
        n key < k ifTrue: [n := n right] ifFalse: [^n value]]].
    ^aBlock value
  ]
  at: k ifPresent: aBlock [ ^aBlock value: (self at: k ifAbsent: [^nil]) ]
  includesKey: k [ self at: k ifAbsent: [^false]. ^true ]
  includes: v [ self do: [:x | x = v ifTrue: [^true]]. ^false ]
  copyAt: k put: v [
    | added r |
    added := Array new: 1.
    r := PTreeNode insert: k value: v in: root added: added.
    r == root ifTrue: [^self].
    ^PSortedMap basicNew setRoot: r count: ((added at: 1) == true ifTrue: [count + 1] ifFalse: [count])
  ]
  copyWithoutKey: k [
    | removed r |
    removed := Array new: 1.
    r := PTreeNode remove: k in: root removed: removed.
    (removed at: 1) == true ifFalse: [^self].
    ^PSortedMap basicNew setRoot: r count: count - 1
  ]
  copyWith: anAssociation [ ^self copyAt: anAssociation key put: anAssociation value ]
  copyWithAll: aCollection [
    | r |
    r := self.
    (aCollection isKindOf: Dictionary) | (aCollection isKindOf: PMap) | (aCollection isKindOf: PSortedMap)
      ifTrue: [aCollection keysAndValuesDo: [:k :v | r := r copyAt: k put: v]]
      ifFalse: [aCollection do: [:a | r := r copyAt: a key put: a value]].
    ^r
  ]
  keysAndValuesDo: aBlock [ root == nil ifFalse: [root keysAndValuesDo: aBlock] ]
  reverseKeysAndValuesDo: aBlock [ root == nil ifFalse: [root reverseKeysAndValuesDo: aBlock] ]
  from: lo to: hi keysAndValuesDo: aBlock [ root == nil ifFalse: [root from: lo to: hi keysAndValuesDo: aBlock] ]
  from: lo to: hi do: aBlock [ self from: lo to: hi keysAndValuesDo: [:k :v | aBlock value: v] ]
  associationsDo: aBlock [ self keysAndValuesDo: [:k :v | aBlock value: (Association key: k value: v)] ]
  do: aBlock [ self keysAndValuesDo: [:k :v | aBlock value: v] ]
  keysDo: aBlock [ self keysAndValuesDo: [:k :v | aBlock value: k] ]
  keys [ | r | r := OrderedCollection new. self keysDo: [:k | r add: k]. ^r asArray ]
  values [ | r | r := OrderedCollection new. self do: [:v | r add: v]. ^r asArray ]
  firstKey [ | n | root == nil ifTrue: [^nil]. n := root. [n left == nil] whileFalse: [n := n left]. ^n key ]
  lastKey [ | n | root == nil ifTrue: [^nil]. n := root. [n right == nil] whileFalse: [n := n right]. ^n key ]
  collect: aBlock [ | r | r := PSortedMap empty. self keysAndValuesDo: [:k :v | r := r copyAt: k put: (aBlock value: v)]. ^r ]
  select: aBlock [ | r | r := self. self keysAndValuesDo: [:k :v | (aBlock value: v) ifFalse: [r := r copyWithoutKey: k]]. ^r ]
  asDictionary [ | d | d := Dictionary new. self keysAndValuesDo: [:k :v | d at: k put: v]. ^d ]
  = other [
    self == other ifTrue: [^true].
    (other isPersistentCollection and: [other class == PSortedMap and: [other size = count]]) ifFalse: [^false].
    self keysAndValuesDo: [:k :v | (other at: k ifAbsent: [^false]) = v ifFalse: [^false]].
    ^true
  ]
  hash [ | h | h := count. self keysAndValuesDo: [:k :v | h := (h + (k hash bitXor: v hash)) bitAnd: 1073741823]. ^h ]
  printOn: aStream [
    aStream nextPutAll: self class name; nextPutAll: ' ('.
    self keysAndValuesDo: [:k :v | aStream print: k; nextPutAll: '->'; print: v; space].
    aStream nextPut: $)
  ]
  depth [ ^PTreeNode heightOf: root ]
  verify [ ^root == nil ifTrue: [count = 0] ifFalse: [(root verifyAbove: nil below: nil) = count] ]
]

PCollection subclass: PSortedSet [
  | map |
  PSortedSet class >> empty [ ^self basicNew setMap: PSortedMap empty ]
  setMap: aMap [ map := aMap ]
  size [ ^map size ]
  isEmpty [ ^map isEmpty ]
  notEmpty [ ^map notEmpty ]
  includes: x [ ^map includesKey: x ]
  copyWith: x [ | m | m := map copyAt: x put: true. m == map ifTrue: [^self]. ^PSortedSet basicNew setMap: m ]
  copyWithout: x [ | m | m := map copyWithoutKey: x. m == map ifTrue: [^self]. ^PSortedSet basicNew setMap: m ]
  do: aBlock [ map keysDo: aBlock ]
  reverseDo: aBlock [ map reverseKeysAndValuesDo: [:k :v | aBlock value: k] ]
  from: lo to: hi do: aBlock [ map from: lo to: hi keysAndValuesDo: [:k :v | aBlock value: k] ]
  first [ ^map firstKey ]
  last [ ^map lastKey ]
  asArray [ ^map keys ]
  collect: aBlock [ ^PSortedSet withAll: (super collect: aBlock) ]
  select: aBlock [ | r | r := self. self do: [:x | (aBlock value: x) ifFalse: [r := r copyWithout: x]]. ^r ]
  = other [
    self == other ifTrue: [^true].
    (other isPersistentCollection and: [other class == PSortedSet and: [other size = self size]]) ifFalse: [^false].
    self do: [:x | (other includes: x) ifFalse: [^false]].
    ^true
  ]
  hash [ | h | h := self size. self do: [:x | h := (h + x hash) bitAnd: 1073741823]. ^h ]
  verify [ ^map verify ]
]

Collection extend [
  asPList [ ^PList withAll: self ]
  asPVector [ ^PVector withAll: self ]
  asPSet [ ^PSet withAll: self ]
  asPSortedSet [ ^PSortedSet withAll: self ]
]
Dictionary extend [
  asPMap [ ^PMap withAll: self ]
  asPSortedMap [ ^PSortedMap withAll: self ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Collection Dictionary IndexOutOfRange Object OrderedCollection"
