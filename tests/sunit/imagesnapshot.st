"Snapshots des images préservées (épique #70, étape 9 ; st/kernel/88-imagezsnapshot.st), sur de petites
 images (ImageBuilder) : manifestes (texte canonique, échappement, refus), index des pages, magasin
 adressé par contenu (image rendue octet pour octet, pages partagées), résolution des références,
 arbre et méta-informations sans aucune page (des centaines de snapshots), export puis import
 (snapshot identique), différences, migration en enfant, suppression et ramasse-miettes (propriété :
 aucune page encore désignée n'est retirée). Une image synthétique (grapheImage:) couvre le graphe et
 chaque format d'objet : relue telle quelle, placement relu depuis le magasin, snapshot ouvert parent
 du suivant (à la place d'un second programme du système entier). Le système entier, une fois :
 tests/stl/88-imagesnapshot.st."
TestCase subclass: ImageSnapshotTest [
  | dir st |
  Count := 0.
  ImageSnapshotTest class >> defaultTimeoutMs [ ^300000 ]
  ImageSnapshotTest class >> nextDir [ Count := Count + 1. ^'/snaptest' , Count printString ]
  setUp [ dir := self class nextDir. st := ImageSnapshotStore on: dir ]
  "petite image : la minimale et des classes nommées d'après n (variables ivars)"
  image: n classes: k ivars: ivars [
    | b p |
    b := ImageBuilder minimal.
    "de quoi remplir quelques pages, identique d'une image à l'autre"
    b string: (String new: 30000 withAll: $p).
    1 to: k do: [:i | b defineClass: n , i printString superclass: (b rootNamed: 'cls-object') ivars: ivars].
    p := dir , '/' , n , (Fs exists: dir , '/' , n , '.stimage') printString , '.stimage'.
    Fs write: p with: b contents.
    ^p
  ]
  image: n classes: k [ ^self image: n classes: k ivars: #('a') ]
  add: aPath parent: anId [ ^(st addFile: aPath parent: anId name: nil description: nil) at: 1 ]
  "--- image synthétique : le graphe et chaque format d'objet, en quelques objets ; rend
   #(chemin builder objets) (objets : Dictionary nom -> adresse)"
  graphImage: n [
    | b node o s big p chars |
    b := ImageBuilder minimal.
    node := b defineClass: 'SnapNode' , n superclass: (b rootNamed: 'cls-object') ivars: #('next' 'value' 'other').
    o := Dictionary new.
    "octets : chaîne partagée par deux objets, toutes les valeurs d'octet, grand objet sur plusieurs pages"
    s := b string: 'partagée'.
    o at: #shared put: s.
    o at: #bytes put: (b bytes: (b rootNamed: 'cls-bytearray') string: ((0 to: 255) inject: '' into: [:a :i | a , (String with: (Character value: i))])).
    big := String new: 10000.
    1 to: big size do: [:i | big at: i put: (Character value: i \\ 26 + 97)].
    o at: #big put: (b string: big).
    "pointeurs à champs nommés : cycle, boucle sur soi, champs nil, immédiats (entier négatif, plus grand
     entier, flottant)"
    o at: #a put: (b object: node fields: {b nilWord. b int: -5. s}).
    o at: #b put: (b object: node fields: {o at: #a. ImageWords immediateFloat: (ImageWords bitsOf: 1.5). s}).
    b at: (o at: #a) field: 1 put: (o at: #b).
    o at: #self put: (b object: node fields: {b nilWord. b int: SmallInteger maxVal. b nilWord}).
    b at: (o at: #self) field: 1 put: (o at: #self).
    "pointeurs indexés : tableau qui désigne les autres, un caractère et nil"
    chars := b rootNamed: 'st-chartab'.
    o at: #array put: (b array: {o at: #a. o at: #self. b field: 66 of: chars. b nilWord. o at: #bytes. b int: n size}).
    "mots : un flottant en boîte (format 2)"
    o at: #words put: (b allocate: 1 format: 2).
    b classOf: (o at: #words) put: (b rootNamed: 'cls-boxedfloat').
    b at: (o at: #words) field: 1 put: (ImageWords bitsOf: 1.0e300).
    p := dir , '/' , n , '.stimage'.
    Fs write: p with: b contents.
    ^{p. b. o}
  ]
  "l'image synthétique se vérifie, et chaque objet se relit tel qu'il a été construit"
  testGraphImageKeepsEveryFormat [
    | g heap o b |
    g := self graphImage: 'G'.
    b := g at: 2. o := g at: 3.
    heap := ImageHeap read: (g at: 1).
    self assert: (ImageVerifier on: heap) check.
    self assert: (heap formatAt: (o at: #a)) = 0.
    self assert: (heap slotWordAt: (o at: #a) index: 1) = (o at: #b).
    self assert: (heap slotWordAt: (o at: #b) index: 1) = (o at: #a).
    self assert: (heap slotWordAt: (o at: #self) index: 1) = (o at: #self).
    self assert: (heap slotWordAt: (o at: #a) index: 3) = (heap slotWordAt: (o at: #b) index: 3).
    self assert: (ImageWords smallIntegerValue: (heap slotWordAt: (o at: #a) index: 2)) = -5.
    self assert: (ImageWords smallIntegerValue: (heap slotWordAt: (o at: #self) index: 2)) = SmallInteger maxVal.
    self assert: (ImageWords floatOfImmediate: (heap slotWordAt: (o at: #b) index: 2)) = 1.5.
    self assert: (heap sizeAt: (o at: #array)) = 6.
    self assert: (heap slotWordAt: (o at: #array) index: 4) = b nilWord.
    self assert: (heap formatAt: (o at: #bytes)) = 1.
    self assert: ((heap bytesAt: (o at: #bytes)) collect: [:c | c value]) asArray = (0 to: 255) asArray.
    self assert: (heap bytesAt: (o at: #big)) size = 10000.
    self assert: (heap formatAt: (o at: #words)) = 2.
    self assert: (ImageWords floatFromBits: (heap slotWordAt: (o at: #words) index: 1)) = 1.0e300.
    self assert: (b addresses allSatisfy: [:a | (heap oidAt: a) = (b oidOf: a)])
  ]
  "rangée dans le magasin : rendue octet pour octet, et le placement relu depuis ses pages (celui d'un
   snapshot ouvert, ImageLayout) donne l'oid et l'adresse de chaque objet, dans l'ordre, et la fin"
  testLayoutReadBackFromTheStore [
    | g a lay b addrs |
    g := self graphImage: 'L'.
    b := g at: 2.
    a := self add: (g at: 1) parent: nil.
    st exportImage: a id to: dir , '/l2.stimage'.
    self assert: (Fs read: dir , '/l2.stimage') = (Fs read: (g at: 1)).
    lay := st layoutOf: a id.
    addrs := b addresses.
    self assert: lay size = addrs size.
    self assert: lay end = (ImageWriter base + b objectsSize).
    self assert: ((1 to: lay size) allSatisfy: [:r | (lay addressAt: r) = (addrs at: r) and: [(lay oidAt: r) = (b oidOf: (addrs at: r))]]).
    self assert: ((1 to: lay size) allSatisfy: [:r | (lay rankOfOid: (lay oidAt: r)) = r]).
    self assert: (lay rankOfOid: lay maxOid + 1) isNil
  ]
  "snapshot ouvert (importé) : il devient le snapshot courant, son placement est relu depuis le magasin,
   le suivant est son enfant, et l'original rend toujours son image"
  testOpenedSnapshotIsTheParentOfTheNext [
    | old a c path before |
    old := ImageSnapshotStore current.
    [a := self add: (self graphImage: 'O') first parent: nil.
     before := Fs read: (self graphImage: 'O') first.
     path := dir , '/open.stimage'.
     st exportImage: a id to: path.
     self assert: (ImageSnapshotStore opened: a id in: dir file: path then: '3 + 4') = 7.
     self deny: (Fs exists: path).
     self assert: st currentId = a id.
     self assert: (st systemLayoutOf: a id) size = (st layoutOf: a id) size.
     c := (st addFile: (self graphImage: 'P') first parent: st currentId name: 'branche' description: 'depuis O') at: 1.
     self assert: c parent = a id.
     st exportImage: a id to: dir , '/again.stimage'.
     self assert: (Fs read: dir , '/again.stimage') = before.
     self assert: (Fs names: dir , '/work') isEmpty]
      ensure: [ImageSnapshotStore current: old]
  ]
  "--- manifestes"
  sample [
    | s |
    s := ImageSnapshot new.
    s parent: 'abcdef0123456789'; name: 'nom avec \ et
retour'; description: 'l''image d''hier'; date: 1234567890; session: 'sess'.
    s digest: (String new: 64 withAll: $a); index: (String new: 64 withAll: $b); classes: nil; size: 4096.
    s metaAt: 'image.contract' put: '1'; metaAt: 'note' put: 'deux
lignes'.
    ^s
  ]
  testManifestRoundTrip [
    | s r |
    s := self sample.
    r := ImageSnapshot fromText: s text id: s id.
    self assert: r text = s text.
    self assert: r id = s id.
    self assert: r name = s name.
    self assert: (r metaAt: 'note') = 'deux
lignes'.
    self assert: (s text splitLines allSatisfy: [:l | l notEmpty]).
    self assert: (ImageSnapshot isId: s id)
  ]
  testBadManifests [
    | good |
    good := self sample text.
    {''. 'stsnapshot 2'. good , 'zork 1'. good , 'meta x'. good , 'meta  y'.
     good copyReplacing: $a with: $A.
     (good copyFrom: 1 to: (good indexOf: $d) - 1).
     good , 'size -3'. good , 'size 99999999999999999999'. good , 'name bad\q'. good , 'name bad\'.
     good , 'parent xyz'. good , 'classes 12'}
      do: [:t | self should: [ImageSnapshot fromText: t id: nil] raise: ImageFormatError].
    self should: [ImageSnapshot fromText: good id: '0123456789abcdef'] raise: ImageFormatError
  ]
  testIndex [
    | h r |
    h := String new: 64 withAll: $c.
    r := ImageSnapshotStore indexFromText: 'stindex 1
piece 5000 ' , h , ' ' , h , '
piece 0
'.
    self assert: r size = 2.
    self assert: ((r at: 1) at: 1) = 5000.
    self assert: ((r at: 2) at: 2) isEmpty.
    {'stindex 2'. 'stindex 1
piece 5000 ' , h. 'stindex 1
piece 1 zz'. 'stindex 1
piece -1'. 'stindex 1
part 1 ' , h}
      do: [:t | self should: [ImageSnapshotStore indexFromText: t] raise: ImageFormatError]
  ]
  "--- magasin"
  testImageGivenBackByteForByte [
    | p s out |
    p := self image: 'K' classes: 3.
    s := self add: p parent: nil.
    out := dir , '/out.stimage'.
    st exportImage: s id to: out.
    self assert: (Fs read: out) = (Fs read: p).
    self assert: (s metaAt: 'classes') = (ImageHeap read: p) classes size printString.
    self assert: (s metaAt: 'image.contract') = ImageContract current version printString.
    self should: [st exportImage: s id to: out] raise: ImageFormatError
  ]
  testPagesAreShared [
    | a b r |
    a := self add: (self image: 'K' classes: 4) parent: nil.
    r := st addFile: (self image: 'K' classes: 5) parent: a id name: nil description: nil.
    b := r at: 1.
    self assert: b parent = a id.
    self assert: (r at: 3) * 4 < (r at: 2).
    r := st addFile: (self image: 'K' classes: 4) parent: nil name: nil description: nil.
    self assert: (r at: 3) = 0
  ]
  testCorruptPageIsRefused [
    | s h p |
    s := self add: (self image: 'K' classes: 2) parent: nil.
    h := ((st indexOf: s) detect: [:pc | (pc at: 2) notEmpty]) at: 2.
    p := st pagePath: h first.
    Fs write: p with: (Fs read: p) , 'x'.
    self should: [st exportImage: s id to: dir , '/x.stimage'] raise: ImageFormatError.
    self deny: (Fs exists: dir , '/x.stimage')
  ]
  testResolve [
    | a b |
    a := self add: (self image: 'K' classes: 1) parent: nil.
    b := (st addFile: (self image: 'L' classes: 1) parent: a id name: 'second' description: 'deux') at: 1.
    self assert: (st resolve: a id) = a id.
    self assert: (st resolve: (b id copyFrom: 1 to: 8)) = b id.
    self assert: (st resolve: 'second') = b id.
    st tag: a id as: 'v1'.
    self assert: (st resolve: 'v1') = a id.
    self assert: (st tagsOf: a id) asArray = #('v1').
    st tag: b id as: 'v1'.
    self assert: (st resolve: 'v1') = b id.
    self should: [st resolve: 'nulle-part'] raise: ImageFormatError.
    self should: [st tag: a id as: 'bad/name'] raise: ImageFormatError.
    self should: [st tag: a id as: a id] raise: ImageFormatError.
    (st addFile: (self image: 'M' classes: 1) parent: nil name: 'second' description: nil).
    self should: [st resolve: 'second'] raise: ImageFormatError
  ]
  "list et info ne lisent aucune page : des centaines de snapshots, pages retirées"
  testHundredsOfSnapshotsWithoutPages [
    | parent s ids lines |
    ids := OrderedCollection new.
    parent := nil.
    1 to: 300 do: [:i |
      s := ImageSnapshot new.
      s parent: parent; name: 'n' , i printString.
      s metaAt: 'image.contract' put: '1'.
      s := (st addPieces: {'page ' , i printString} digest: (String new: 64 withAll: $e) snapshot: s) at: 1.
      ids add: s id.
      parent := i \\ 10 = 0 ifTrue: [nil] ifFalse: [s id]].
    (Fs names: dir , '/pages') do: [:d | (Fs names: dir , '/pages/' , d) do: [:n | Fs unlink: dir , '/pages/' , d , '/' , n]].
    lines := st treeLines.
    self assert: lines size = 300.
    self assert: (lines select: [:l | l first ~= $ ]) size = 30.
    self assert: ((st infoLines: (ids at: 7)) includes: 'name: n7').
    self assert: ((st infoLines: (ids at: 7)) includes: 'parent: ' , (ids at: 6)).
    self should: [st exportImage: (ids at: 7) to: dir , '/x'] raise: ImageFormatError
  ]
  testExportImportGivesTheSameSnapshot [
    | a b f other r |
    a := self add: (self image: 'K' classes: 3) parent: nil.
    b := (st addFile: (self image: 'K' classes: 4) parent: a id name: 'b' description: 'enfant') at: 1.
    f := dir , '/b.stexport'.
    st export: b id to: f.
    other := ImageSnapshotStore on: dir , '-autre'.
    r := other import: f.
    self assert: (r at: 1) id = b id.
    self assert: (r at: 1) text = b text.
    self assert: (other treeLines size = 1).
    other exportImage: b id to: dir , '/b1.stimage'.
    st exportImage: b id to: dir , '/b2.stimage'.
    self assert: (Fs read: dir , '/b1.stimage') = (Fs read: dir , '/b2.stimage').
    self assert: (other diff: b id with: b id) isEmpty.
    self should: [other import: (self image: 'Z' classes: 1)] raise: ImageFormatError
  ]
  testDiff [
    | a b d |
    a := self add: (self image: 'K' classes: 3 ivars: #('a')) parent: nil.
    b := self add: (self image: 'K' classes: 2 ivars: #('b')) parent: a id.
    d := st diff: a id with: b id.
    self assert: (d includes: '~ K1').
    self assert: (d includes: '~ K2').
    self assert: (d includes: '- K3').
    self assert: (d anySatisfy: [:l | l startsWith: 'meta classes: ']).
    d := st diff: b id with: a id.
    self assert: (d includes: '+ K3')
  ]
  testMigratedChild [
    | a r c |
    a := self add: (self image: 'K' classes: 2) parent: nil.
    r := st migrate: a id changelog: (ImageChangelog fromText: 'step 0 1 champ
add ivar K1 z
') description: nil.
    c := r at: 1.
    self assert: c parent = a id.
    self assert: (c metaAt: 'migrated-from') = a id.
    self assert: c description = ('migrated from ' , a id).
    self assert: ((st diff: a id with: c id) includes: '~ K1').
    self deny: ((st diff: a id with: c id) includes: '~ K2').
    self assert: (Fs names: dir , '/work') isEmpty
  ]
  "suppression explicite et ramasse-miettes : après chaque prune, chaque snapshot restant rend son image"
  testDeleteAndPruneKeepEveryReferencedPage [
    | seed next live s leaves r k |
    seed := 12345.
    next := [:n | seed := seed * 1103515245 + 12345 \\ 2147483648. seed \\ n + 1].
    live := OrderedCollection new.
    1 to: 6 do: [:round |
      1 to: 3 do: [:i |
        s := self add: (self image: 'R' , (next value: 5) printString classes: (next value: 6))
          parent: (live isEmpty ifTrue: [nil] ifFalse: [live at: (next value: live size)]).
        (live includes: s id) ifFalse: [live add: s id]].
      leaves := live select: [:x | (st childrenOf: x) isEmpty].
      k := live detect: [:x | (st childrenOf: x) notEmpty] ifNone: [nil].
      k isNil ifFalse: [self should: [st delete: k] raise: ImageFormatError].
      (next value: 2) = 1 ifTrue: [st delete: (leaves at: (next value: leaves size)). live := live select: [:x | (Fs exists: dir , '/snapshots/' , x)]].
      r := st prune.
      self assert: (r at: 2) = st pageCount.
      live do: [:x | | out |
        out := dir , '/check.stimage'.
        (Fs exists: out) ifTrue: [Fs unlink: out].
        st exportImage: x to: out]].
    self assert: st snapshots size = live size
  ]
  testDeleteRemovesItsTags [
    | a |
    a := self add: (self image: 'K' classes: 1) parent: nil.
    st tag: a id as: 'v1'.
    st delete: a id.
    self assert: st tags isEmpty.
    self assert: st treeLines isEmpty.
    self assert: (st prune at: 2) = 0
  ]
]
