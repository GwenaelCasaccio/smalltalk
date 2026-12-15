"Snapshots des images préservées (épique #70, étape 9 ; st/kernel/88-imagezsnapshot.st), sur de petites
 images (ImageBuilder) : manifestes (texte canonique, échappement, refus), index des pages, magasin
 adressé par contenu (image rendue octet pour octet, pages partagées), résolution des références,
 arbre et méta-informations sans aucune page (des centaines de snapshots), export puis import
 (snapshot identique), différences, migration en enfant, suppression et ramasse-miettes (propriété :
 aucune page encore désignée n'est retirée). Le système entier : tests/stl/88-imagesnapshot.st."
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
