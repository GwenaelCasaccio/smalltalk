"Vérificateur, réécriture, journal, comparaison et contrôles du runtime (épique #70, étape 3 ;
 st/kernel/88-imageverify.st), sur la plus petite image saine (ImageBuilder minimal) : rapides ; le
 système entier est écrit, réécrit et importé par tests/stl/88-imageinstall.st."
TestCase subclass: ImageVerifyTest [
  ImageVerifyTest class >> defaultTimeoutMs [ ^60000 ]
  dir [ (Fs exists: '/imageverify') ifFalse: [Fs mkdir: '/imageverify']. ^'/imageverify/' ]
  heapOf: aBuilder [ ^ImageHeap on: (ImageFile fromBytes: aBuilder contents) ]
  problemsOf: aBuilder [ ^(ImageVerifier on: (self heapOf: aBuilder)) verify ]
  "premier problème trouvé dans une image minimale abîmée par aBlock (valeur : le builder)"
  problemAfter: aBlock [
    | b |
    b := ImageBuilder minimal.
    aBlock value: b.
    ^(self problemsOf: b) first
  ]
  address: aRoot in: b [ ^b rootNamed: aRoot ]

  testMinimalImageIsValid [
    | b h v |
    b := ImageBuilder minimal.
    h := self heapOf: b.
    v := ImageVerifier on: h.
    (self expect: v verify) to equal: OrderedCollection new.
    (self expect: v objectCount) to equal: h objectCount.
    (self expect: v check) to equal: true.
    (self expect: (h classNamed: 'Character') name) to equal: 'Character'
  ]
  testFieldOutsideTheObjects [
    | p |
    p := self problemAfter: [:b | b at: (self address: 'st-globals' in: b) field: 1 put: (self address: 'st-chartab' in: b) + 8].
    (self expect: (p includesSubstring: 'an instance of Array): field 1 does not designate an object')) to equal: true
  ]
  "tous les problèmes trouvés dans une image minimale abîmée par aBlock"
  problemsAfter: aBlock [ | b | b := ImageBuilder minimal. aBlock value: b. ^self problemsOf: b ]
  testClassThatIsNotAClass [
    | b c p |
    b := ImageBuilder minimal.
    c := b field: 66 of: (b rootNamed: 'st-chartab').
    p := self problemAfter: [:x | x classOf: c put: (x rootNamed: 'st-globals')].
    (self expect: p) to equal: 'image: object at ' , c printString , ' (oid ' , (b oidOf: c) printString , ', an instance of an unnamed class): its class (object at '
      , (b rootNamed: 'st-globals') printString , ') is not a class'.
    (self expect: (self problemsAfter: [:x | x classOf: (x rootNamed: 'st-nil') put: (x rootNamed: 'st-chartab')]) first)
      to equal: 'image: root st-nil is not an instance of cls-undefined'
  ]
  testShapeOfItsClass [
    | p |
    p := self problemAfter: [:b | b object: (self address: 'cls-character' in: b) size: 0].
    (self expect: (p includesSubstring: 'an instance of Character): 0 fields, its class declares 1')) to equal: true.
    p := self problemAfter: [:b | b bytes: (self address: 'cls-array' in: b) string: 'abc'].
    (self expect: (p includesSubstring: 'an instance of Array): format 1, its class has format 0')) to equal: true
  ]
  testBadImmediate [
    | p |
    p := self problemAfter: [:b | b at: (self address: 'st-globals' in: b) field: 2 put: 4].
    (self expect: (p includesSubstring: 'field 2 is not a valid immediate')) to equal: true
  ]
  testFreeBlockAndTruncation [
    | p |
    p := self problemAfter: [:b | b allocate: 0 format: 3].
    (self expect: (p includesSubstring: 'a free block among the objects')) to equal: true
  ]
  testRequiredRootsAndSpecialObjects [
    | p |
    p := self problemAfter: [:b | b root: 'st-globals' put: 0].
    (self expect: p) to equal: 'image: required root st-globals is missing'.
    p := self problemAfter: [:b | b root: 'cls-array' put: (self address: 'cls-string' in: b)].
    (self expect: p) to equal: 'image: root st-globals is not an instance of cls-array'.
    p := self problemAfter: [:b | b root: 'ip-ctx' put: (self address: 'st-nil' in: b)].
    (self expect: p) to equal: 'image: root ip-ctx must be empty (state of a running system)'.
    (self expect: ((self problemsAfter: [:b | | t | t := b rootNamed: 'cls-true'. b root: 'cls-true' put: (b rootNamed: 'cls-false'). b root: 'cls-false' put: t])
      includes: 'image: root cls-true should be the class True, not False')) to equal: true
  ]
  testDuplicates [
    | p |
    p := self problemAfter: [:b | b bytes: (self address: 'cls-symbol' in: b) string: 'Object'].
    (self expect: (p includesSubstring: 'the symbol #Object appears twice')) to equal: true.
    p := self problemAfter: [:b | | g |
      g := self address: 'st-globals' in: b.
      b at: g field: (b sizeOf: g) put: (b object: (self address: 'cls-assoc' in: b) fields: {b bytes: (self address: 'cls-symbol' in: b) string: 'Zork'. b int: 2})].
    (self expect: (p includesSubstring: 'after the end of the globals')) to equal: true
  ]
  testMethodHeader [
    | p |
    p := self problemAfter: [:b | | m |
      m := b object: (self address: 'cls-method' in: b) size: 12.
      1 to: 12 do: [:i | b at: m field: i put: (self address: 'st-nil' in: b)].
      b at: m field: 1 put: (b int: 300); at: m field: 2 put: (b int: 0); at: m field: 3 put: (b int: 0); at: m field: 8 put: (b int: 0);
        at: m field: 5 put: (b bytes: (self address: 'cls-bytearray' in: b) string: 'x')].
    (self expect: (p includesSubstring: 'an instance of CompiledMethod): numArgs is not an integer from 0 to 255')) to equal: true
  ]
  "check : ImageFormatError, avec le premier problème"
  testCheckSignals [
    | b |
    b := ImageBuilder minimal.
    b root: 'st-chartab' put: 0.
    (self expect: [(ImageVerifier on: (self heapOf: b)) check]) to raise: ImageFormatError withMessage: 'image: required root st-chartab is missing'.
    (self expect: ((ImageVerifier on: (self heapOf: b)) maxProblems: 1; verify) size) to equal: 1
  ]
  "les contrôles du runtime (prim 360 sans texte : rien n'est installé) acceptent ce que le
   vérificateur accepte, et refusent un pointeur hors des objets"
  testRuntimeChecks [
    | b f l |
    l := ImageLoader new.
    b := ImageBuilder minimal.
    f := ImageFile fromBytes: b contents.
    (self expect: (l primInstall: (f section: 'objects') roots: (f section: 'roots') weak: '' source: nil)) to equal: true.
    b at: (b rootNamed: 'st-globals') field: 1 put: 12345678.
    f := ImageFile fromBytes: b contents.
    (self expect: (l primInstall: (f section: 'objects') roots: (f section: 'roots') weak: '' source: nil)) to equal: false.
    (self expect: (l primInstall: 'abc' roots: (f section: 'roots') weak: '' source: nil)) to equal: false
  ]
  "the loader reads the objects section with nothing else from the file kept alive: the section
   becomes the new world in place and must fit next to the live heap (a full system needs twice the
   live heap; the page cache of the source, 4 MiB, made the full-system imports fail)"
  testObjectsReadWithoutCachedPages [
    | b f l a |
    b := ImageBuilder minimal.
    a := self dir , 'pages.stimage'.
    (Fs exists: a) ifTrue: [Fs unlink: a].
    b imageFile writeTo: a.
    f := ImageFile read: a.
    l := ImageLoader new.
    l verify: f.
    (self expect: f source cachedBytes > 0) to equal: true.
    (self expect: (l objectsOf: f)) to equal: ((ImageFile fromBytes: b contents) section: 'objects').
    (self expect: f source cachedBytes) to equal: 0.
    (self expect: (l check: f)) to equal: nil
  ]
  "réécrite sans transformation : mêmes octets, journal dans l'image et à côté, original intact"
  testRewriteIsACopyWithAJournal [
    | b a r j c |
    b := ImageBuilder minimal.
    a := self dir , 'a.stimage'.
    (Fs exists: a) ifFalse: [b imageFile writeTo: a].
    (Fs exists: self dir , 'b.stimage') ifTrue: [Fs unlink: self dir , 'b.stimage'].
    r := ImageRewriter read: a.
    r writeTo: self dir , 'b.stimage'.
    (self expect: ((ImageFile read: self dir , 'b.stimage') section: 'objects')) to equal: ((ImageFile read: a) section: 'objects').
    (self expect: ((ImageFile read: self dir , 'b.stimage') section: 'roots')) to equal: ((ImageFile read: a) section: 'roots').
    j := ImageJournal of: (ImageFile read: self dir , 'b.stimage').
    (self expect: (j linesAt: 'step') asArray) to equal: #('copy').
    (self expect: (j linesAt: 'objects') first) to equal: b addresses size printString , ' moved 0'.
    (self expect: (j linesAt: 'from') first size) to equal: 64.
    j := ImageJournal fromText: (Fs read: self dir , 'b.stimage.journal').
    (self expect: (j linesAt: 'digest') first size) to equal: 64.
    "une deuxième écriture garde la première au journal"
    (Fs exists: self dir , 'c.stimage') ifTrue: [Fs unlink: self dir , 'c.stimage'].
    c := ImageRewriter read: self dir , 'b.stimage'.
    c noteStep: 'nothing'.
    c writeTo: self dir , 'c.stimage'.
    j := ImageJournal of: (ImageFile read: self dir , 'c.stimage').
    (self expect: (j linesAt: 'migration') asArray) to equal: #('1' '2').
    (self expect: (j linesAt: 'step') asArray) to equal: #('copy' 'nothing').
    (self expect: [r writeTo: a]) to raise: ImageFormatError.
    (self expect: [(ImageRewriter read: a) writeTo: self dir , 'b.stimage']) to raise: ImageFormatError
  ]
  "objets déplacés : chaque pointeur suit (table des emplacements), oids recopiés ; la comparaison
   par oid les trouve identiques"
  testReorderedObjects [
    | b h r h2 cmp |
    b := ImageBuilder minimal.
    h := self heapOf: b.
    r := ImageRewriter on: h.
    r order: b addresses reverse.
    (self expect: r movedCount) to equal: b addresses size.
    h2 := ImageHeap on: (ImageFile fromBytes: r imageFile contents).
    (self expect: (ImageVerifier on: h2) verify) to equal: OrderedCollection new.
    (self expect: (h2 rootNamed: 'st-nil') = (h rootNamed: 'st-nil')) to equal: false.
    cmp := ImageComparison of: h with: h2.
    (self expect: cmp isIdentical) to equal: true.
    (self expect: cmp sameCount) to equal: b addresses size.
    (self expect: (h2 classNamed: 'Association') name) to equal: 'Association'.
    (self expect: [r order: (b addresses copyFrom: 2 to: b addresses size); imageFile]) to raise: ImageFormatError
  ]
  testComparisonFindsChanges [
    | b c cmp |
    b := ImageBuilder minimal.
    c := ImageBuilder minimal.
    c at: (c field: 8 of: (c rootNamed: 'st-chartab')) field: 1 put: (c int: 99).
    c object: (c rootNamed: 'cls-array') size: 1.
    cmp := ImageComparison of: (self heapOf: b) with: (self heapOf: c).
    (self expect: cmp changed size) to equal: 1.
    (self expect: cmp onlyRight size) to equal: 1.
    (self expect: cmp onlyLeft size) to equal: 0.
    (self expect: cmp isIdentical) to equal: false
  ]
  "une image d'un autre contrat se migre d'abord"
  testOtherContractIsRefused [
    | f t v |
    f := ImageBuilder minimal imageFile.
    t := ImageContract current text.
    v := ImageContract current version.
    f header at: 'contract-description' put: 'contract ' , (v + 1) printString , (t copyFrom: (t indexOf: Character lf) to: t size).
    f header at: 'contract' put: (v + 1) printString.
    (self expect: [ImageLoader new check: (ImageFile fromBytes: f contents)]) to raise: ImageFormatError
      withMessage: 'image: contract ' , (v + 1) printString , ', this runtime has contract ' , v printString , ' (migrate the image first)'
  ]
]
