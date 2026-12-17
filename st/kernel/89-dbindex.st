"Base objet serveur, étape 1 (#285) : index des versions sur disque.

 La dernière version de chaque oid connue au dernier point de reprise est rangée sur disque dans un
 arbre de pages à copie sur écriture (DbPageStore) ; la base ne garde en mémoire que les versions
 écrites depuis (ObjectDB : delta) et un cache borné de pages. Mémoire d'un processus bornée par
 les objets en usage, ce qui a changé depuis le point de reprise et le cache ; ouverture sans
 relire l'index (seule sa racine est dans le point de reprise).

 Fichiers pages-NNNNNN de la génération, écrits seulement à la fin (jamais réécrits : un point de
 reprise plus ancien et les autres processus qui lisent encore l'ancienne racine restent valides) ;
 la place des pages remplacées est rendue par le compactage de la base (nouvelle génération).
 Feuille : 256 entrées de 26 octets (oid = numéro de feuille × 256 + rang) : commit (6 octets,
 gros-boutiste), commit de la version précédente (6), segment (4), position dans le segment (6),
 taille (4) ; commit 0 = pas d'objet. Nœud intérieur : 256 références de 16 octets : fichier (2),
 position (6), 8 premiers octets du SHA-256 du nœud désigné (vérifiés à chaque lecture : une page
 abîmée est une DbError, jamais une version fausse) ; fichier 0 = sous-arbre vide. Hauteur h (nombre
 de niveaux intérieurs) : l'arbre couvre les oids de 0 à 256^(h+1) - 1 ; il grandit d'un niveau
 quand un oid dépasse (racine ancienne = premier enfant de la nouvelle) : oids sur 64 bits, sans
 falaise. La racine (référence, hauteur, nombre d'oids) est écrite dans le point de reprise."

Object subclass: DbPageStore [
  | dir root height count cache order cacheLimit fileNo paths pending decoded capacity leaves leafOrder |
  LeafEntry := 26.
  RefSize := 16.
  DbPageStore class >> on: aGenerationDirectory [ ^self new setDir: aGenerationDirectory ]
  DbPageStore class >> leafEntrySize [ ^LeafEntry ]
  DbPageStore class >> leafBytes [ ^LeafEntry * 256 ]
  DbPageStore class >> innerBytes [ ^RefSize * 256 ]
  "plus grand numéro de fichier, position, hauteur acceptés (octets non fiables d'un point de reprise)"
  DbPageStore class >> maxFile [ ^65535 ]
  DbPageStore class >> maxHeight [ ^7 ]
  setDir: aPath [
    dir := aPath.
    root := nil. height := 0. count := 0.
    cache := DbOidTable new. order := OrderedCollection new.
    decoded := DbOidTable new.
    leaves := DbOidTable new. leafOrder := OrderedCollection new.
    capacity := 256.
    cacheLimit := 512.
    paths := Dictionary new
  ]
  "seul accès aux fichiers (pages)"
  fs [ ^Fs ]
  "--- racine"
  root [ ^root ]
  height [ ^height ]
  "nombre d'oids présents"
  size [ ^count ]
  root: aRef height: h count: n [
    root := aRef. height := h. count := n. capacity := 256 raisedTo: h + 1.
    leaves := DbOidTable new. leafOrder := OrderedCollection new
  ]
  "(index d'une base cliente : DbStonePages) ; ici les pages ont déjà la version"
  forget: oid [ ]
  isEmpty [ ^root isNil ]
  "oids couverts par l'arbre : de 0 à capacity - 1"
  capacity [ ^capacity ]
  "nœuds gardés en mémoire au plus (512), et autant de feuilles décodées (versions déjà lues) :
   quelques Mo"
  cacheLimit [ ^cacheLimit ]
  cacheLimit: n [ cacheLimit := n max: 4 ]
  cachedPages [ ^cache size ]
  "--- entiers gros-boutistes"
  int: s at: pos width: w [
    | v |
    v := 0.
    pos to: pos + w - 1 do: [:i | v := (v bitShift: 8) + (s basicAt: i)].
    ^v
  ]
  put: v into: s at: pos width: w [
    | x |
    x := v.
    pos + w - 1 to: pos by: -1 do: [:i | s basicAt: i put: (x bitAnd: 255). x := x bitShift: -8].
    x = 0 ifFalse: [^DbError signal: 'db: index value too large: ' , v printString]
  ]
  "--- fichiers"
  pathOf: n [ ^paths at: n ifAbsent: [paths at: n put: dir , '/pages-' , (ObjectDB pad: n width: 6)] ]
  "numéros des fichiers de pages de la génération"
  fileNumbers [
    | r |
    r := OrderedCollection new.
    (self fs exists: dir) ifFalse: [^r].
    (self fs names: dir) do: [:x | (x size = 12 and: [x startsWith: 'pages-']) ifTrue: [| k |
      k := [(x copyFrom: 7 to: 12) asNumber] on: Error do: [:e | nil].
      (k isInteger and: [k > 0]) ifTrue: [r add: k]]].
    ^r asSortedCollection asArray
  ]
  bytesOnDisk [ ^self fileNumbers inject: 0 into: [:t :n | t + (self fs sizeAbs: (self pathOf: n))] ]
  "--- références : {fichier. position. somme (8 octets)} ou nil"
  refIn: node at: i [
    | p f |
    p := i - 1 * RefSize + 1.
    f := self int: node at: p width: 2.
    f = 0 ifTrue: [^nil].
    ^{f. self int: node at: p + 2 width: 6. node copyFrom: p + 8 to: p + 15}
  ]
  putRef: aRef into: node at: i [
    | p |
    p := i - 1 * RefSize + 1.
    aRef isNil ifTrue: [1 to: RefSize do: [:j | node basicAt: p + j - 1 put: 0]. ^self].
    self put: (aRef at: 1) into: node at: p width: 2.
    self put: (aRef at: 2) into: node at: p + 2 width: 6.
    node primReplaceFrom: p + 8 to: p + 15 with: (aRef at: 3) startingAt: 1
  ]
  "clé d'un nœud dans le cache : un nœud fait au moins 4 Ko, deux nœuds d'un fichier ne commencent
   jamais dans le même bloc de 64 octets (clés denses : DbOidTable, sans hachage)"
  keyOf: aRef [ ^(aRef at: 1) - 1 * 1099511627776 + ((aRef at: 2) // 64) ]
  checkOf: bytes [ ^(DbLog sha256: bytes) copyFrom: 1 to: 8 ]
  "nœud désigné par aRef (n octets), vérifié, gardé dans le cache borné"
  node: aRef size: n [
    | key b |
    key := self keyOf: aRef.
    b := cache at: key ifAbsent: [nil].
    b isNil ifFalse: [^b].
    "nœud écrit par l'écriture en cours, pas encore sur disque"
    (pending notNil and: [(b := pending at: key ifAbsent: [nil]) notNil]) ifTrue: [^b].
    ((aRef at: 1) between: 1 and: DbPageStore maxFile) ifFalse: [^DbError signal: 'db: bad index page reference'].
    b := [self fs readAbs: (self pathOf: (aRef at: 1)) at: (aRef at: 2) size: n] on: FileError do: [:e | nil].
    (b isNil or: [b size ~= n]) ifTrue: [^DbError signal: 'db: index page missing'].
    (self checkOf: b) = (aRef at: 3) ifFalse: [^DbError signal: 'db: index page corrupt'].
    self remember: b at: key.
    ^b
  ]
  remember: bytes at: key [
    (cache includesKey: key) ifTrue: [^self].
    cache at: key put: bytes.
    order addLast: key.
    [order size > cacheLimit] whileTrue: [| k |
      k := order removeFirst.
      cache removeKey: k ifAbsent: [nil].
      decoded removeKey: k ifAbsent: [nil]]
  ]
  "--- lecture"
  "référence de la feuille de l'oid, ou nil"
  leafRefOf: oid [
    | ref node shift |
    (oid isInteger and: [oid >= 0 and: [oid < capacity]]) ifFalse: [^nil].
    ref := root.
    shift := height * 8.
    height timesRepeat: [
      ref isNil ifTrue: [^nil].
      ref := self childOf: ref at: ((oid bitShift: 0 - shift) bitAnd: 255) + 1.
      shift := shift - 8].
    ^ref
  ]
  "i-ième enfant d'un nœud intérieur ; références décodées à la demande et gardées avec le nœud"
  childOf: aRef at: i [
    | node key refs c |
    node := self node: aRef size: DbPageStore innerBytes.
    key := self keyOf: aRef.
    refs := decoded at: key ifAbsent: [(cache includesKey: key) ifTrue: [decoded at: key put: (Array new: 256)] ifFalse: [nil]].
    (refs notNil and: [(c := refs at: i) notNil]) ifTrue: [^c == 0 ifTrue: [nil] ifFalse: [c]].
    c := self refIn: node at: i.
    refs isNil ifFalse: [refs at: i put: (c isNil ifTrue: [0] ifFalse: [c])].
    ^c
  ]
  "feuille de l'oid (octets) ou nil"
  leafOf: oid [ | ref | ref := self leafRefOf: oid. ^ref isNil ifTrue: [nil] ifFalse: [self node: ref size: DbPageStore leafBytes] ]
  "dernière version de l'oid au point de reprise (DbLogRecord sans octets, partagé : ne pas le
   modifier), ou nil ; versions d'une feuille décodées à la demande et gardées avec elle"
  recordAt: oid [
    | n recs i r |
    (oid isInteger and: [oid >= 0 and: [oid < capacity]]) ifFalse: [^nil].
    n := oid bitShift: -8.
    "versions de la feuille : 256 cases (nil : pas décodée, 0 : pas d'objet), puis les octets"
    recs := leaves at: n ifAbsent: [| leaf |
      leaf := self leafOf: oid.
      leaf isNil ifTrue: [^nil].
      recs := Array new: 257.
      recs at: 257 put: leaf.
      leaves at: n put: recs.
      leafOrder addLast: n.
      [leafOrder size > cacheLimit] whileTrue: [leaves removeKey: leafOrder removeFirst ifAbsent: [nil]].
      recs].
    i := (oid bitAnd: 255) + 1.
    (r := recs at: i) isNil ifFalse: [^r == 0 ifTrue: [nil] ifFalse: [r]].
    r := self recordIn: (recs at: 257) at: i oid: oid.
    recs at: i put: (r isNil ifTrue: [0] ifFalse: [r]).
    ^r
  ]
  recordIn: leaf at: i oid: oid [
    | p c |
    p := i - 1 * LeafEntry + 1.
    c := self int: leaf at: p width: 6.
    c = 0 ifTrue: [^nil].
    ^DbLogRecord oid: oid prev: (self int: leaf at: p + 6 width: 6)
      segment: (self int: leaf at: p + 12 width: 4) offset: (self int: leaf at: p + 16 width: 6)
      size: (self int: leaf at: p + 22 width: 4) commit: c
  ]
  includes: oid [ ^(self recordAt: oid) notNil ]
  "chaque oid présent et sa version, par oid croissant"
  keysAndValuesDo: aBlock [ root isNil ifFalse: [self walk: root level: height base: 0 do: aBlock] ]
  walk: aRef level: h base: b do: aBlock [
    | node span |
    h = 0 ifTrue: [
      node := self node: aRef size: DbPageStore leafBytes.
      1 to: 256 do: [:i | | r | (r := self recordIn: node at: i oid: b + i - 1) isNil ifFalse: [aBlock value: b + i - 1 value: r]].
      ^self].
    node := self node: aRef size: DbPageStore innerBytes.
    span := 256 raisedTo: h.
    1 to: 256 do: [:i | | c | (c := self refIn: node at: i) isNil ifFalse: [self walk: c level: h - 1 base: b + (i - 1 * span) do: aBlock]]
  ]
  "lit chaque nœud (sommes vérifiées) ; rend {nœuds. oids présents}"
  verify [
    | nodes n |
    nodes := 0. n := 0.
    root isNil ifTrue: [^{0. 0}].
    self verify: root level: height into: [:k :c | nodes := nodes + k. n := n + c].
    ^{nodes. n}
  ]
  verify: aRef level: h into: aBlock [
    | node |
    h = 0 ifTrue: [| c |
      node := self node: aRef size: DbPageStore leafBytes.
      c := 0.
      1 to: 256 do: [:i | (self int: node at: i - 1 * LeafEntry + 1 width: 6) = 0 ifFalse: [c := c + 1]].
      ^aBlock value: 1 value: c].
    node := self node: aRef size: DbPageStore innerBytes.
    aBlock value: 1 value: 0.
    1 to: 256 do: [:i | | c | (c := self refIn: node at: i) isNil ifFalse: [self verify: c level: h - 1 into: aBlock]]
  ]
  "--- écriture (sous le verrou d'écriture du journal)"
  "range les versions (DbLogRecord, une par oid, sans ordre) : nouveaux nœuds ajoutés au dernier
   fichier de pages (synchronisé), nouvelle racine ; rend le nombre de nœuds écrits. En cas
   d'erreur (oid hors de 0 à 256^8 - 1, valeur trop large), rien n'est écrit ni changé."
  write: records [
    | r0 h0 c0 |
    r0 := root. h0 := height. c0 := count.
    ^[self writeSorted: (self sortedByOid: records asArray)]
      ifCurtailed: [root := r0. height := h0. count := c0. capacity := 256 raisedTo: h0 + 1. pending := nil]
  ]
  "trié par oid (souvent déjà dans l'ordre : venu d'une DbOidTable)"
  sortedByOid: anArray [
    2 to: anArray size do: [:i | (anArray at: i - 1) oid <= (anArray at: i) oid ifFalse: [^anArray sort: [:a :b | a oid <= b oid]; yourself]].
    ^anArray
  ]
  writeSorted: sorted [
    | maxOid out base written |
    sorted isEmpty ifTrue: [^0].
    maxOid := sorted last oid.
    ((sorted first oid isInteger and: [sorted first oid >= 0]) and: [maxOid < (256 raisedTo: DbPageStore maxHeight + 1)])
      ifFalse: [^DbError signal: 'db: bad oid for the index'].
    fileNo isNil ifTrue: [fileNo := self fileNumbers inject: 1 into: [:m :k | m max: k]].
    base := (self fs exists: (self pathOf: fileNo)) ifTrue: [self fs sizeAbs: (self pathOf: fileNo)] ifFalse: [0].
    "un fichier ne dépasse pas 2^40 octets (positions sur 6 octets, large marge)"
    out := DbWriter new.
    pending := DbOidTable new.
    written := 0.
    [maxOid >= self capacity] whileTrue: [
      root isNil ifFalse: [| node |
        node := String new: DbPageStore innerBytes.
        self putRef: root into: node at: 1.
        root := self emit: node to: out base: base.
        written := written + 1].
      height := height + 1.
      capacity := 256 raisedTo: height + 1].
    root := self rewrite: root level: height base: 0 records: sorted from: 1 to: sorted size out: out base: base
      counting: [written := written + 1].
    self fs append: (self pathOf: fileNo) with: out contents.
    self fs fsync: (self pathOf: fileNo).
    "en cache seulement une fois écrits (après un échec, les mêmes positions resservent)"
    pending keysAndValuesDo: [:k :v | self remember: v at: k].
    pending := nil.
    "feuilles réécrites : leurs versions décodées ne valent plus"
    sorted do: [:r | leaves removeKey: (r oid bitShift: -8) ifAbsent: [nil]].
    ^written
  ]
  "écrit un nœud dans le tampon, le garde dans le cache, rend sa référence"
  emit: node to: out base: base [
    | ref |
    ref := {fileNo. base + out size. self checkOf: node}.
    out raw: node.
    pending at: (self keyOf: ref) put: node.
    ^ref
  ]
  rewrite: aRef level: h base: b records: sorted from: i to: j out: out base: fileBase counting: aBlock [
    | node span k |
    h = 0 ifTrue: [
      node := aRef isNil
        ifTrue: [String new: DbPageStore leafBytes]
        ifFalse: [(self node: aRef size: DbPageStore leafBytes) copy].
      i to: j do: [:x | | r p |
        r := sorted at: x.
        p := r oid - b * LeafEntry + 1.
        (self int: node at: p width: 6) = 0 ifTrue: [count := count + 1].
        r commit > 0 ifFalse: [^DbError signal: 'db: version without commit'].
        self put: r commit into: node at: p width: 6.
        self put: r prev into: node at: p + 6 width: 6.
        self put: r segment into: node at: p + 12 width: 4.
        self put: r offset into: node at: p + 16 width: 6.
        self put: r size into: node at: p + 22 width: 4].
      aBlock value.
      ^self emit: node to: out base: fileBase].
    node := aRef isNil
      ifTrue: [String new: DbPageStore innerBytes]
      ifFalse: [(self node: aRef size: DbPageStore innerBytes) copy].
    span := 256 raisedTo: h.
    k := i.
    [k <= j] whileTrue: [| c e |
      c := (sorted at: k) oid - b // span.
      e := k.
      [e < j and: [(sorted at: e + 1) oid - b // span = c]] whileTrue: [e := e + 1].
      self putRef: (self rewrite: (self refIn: node at: c + 1) level: h - 1 base: b + (c * span)
          records: sorted from: k to: e out: out base: fileBase counting: aBlock)
        into: node at: c + 1.
      k := e + 1].
    aBlock value.
    ^self emit: node to: out base: fileBase
  ]
]

"requires: Array DbError DbLog DbLogRecord DbOidTable DbWriter Dictionary Error FileError Fs Object ObjectDB
  OrderedCollection String"
