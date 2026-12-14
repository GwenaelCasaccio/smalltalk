"Format des images préservées (épique #70, étape 1 ; st/kernel/88-image.st) : en-tête de champs
 extensible (clés inconnues ignorées), lu sans lire le reste du fichier, sections, somme SHA-256 ;
 octets forgés : ImageFormatError, jamais une allocation démesurée ; une image préservée n'est
 jamais remplacée en silence ; contrat du runtime décrit et gardé dans l'en-tête."
TestCase subclass: ImageFileTest [
  | dir |
  setUp [ dir := '/imagefile'. (Fs exists: dir) ifFalse: [Fs mkdir: dir] ]
  path: aName [ ^dir , '/' , aName ]
  sample [
    | f |
    f := ImageFile new.
    f section: 'objects' put: 'abc'.
    f section: 'roots' put: (String new: 300 withAll: $r).
    ^f
  ]
  u32: n [ | s | s := WriteStream on: String new. ImageBytes u32: n on: s. ^s contents ]
  "octets suivis de leur somme"
  sealed: body [ ^body , (ImageFile digestOf: (ImageStringSource on: body) size: body size) ]

  testHeaderOfTheCurrentRuntime [
    | h |
    h := ImageFile new header.
    (self expect: h isPreserved) to equal: true.
    (self expect: h formatVersion) to equal: ImageFile formatVersion.
    (self expect: h contractVersion) to equal: ImageContract current version.
    (self expect: h contract) to equal: ImageContract current.
    (self expect: (h at: 'platform')) to equal: Platform current name asString
  ]
  testRoundTrip [
    | f g |
    f := self sample.
    g := ImageFile fromBytes: f contents.
    (self expect: g sectionNames asArray) to equal: #('objects' 'roots').
    (self expect: (g section: 'objects')) to equal: 'abc'.
    (self expect: (g section: 'roots') size) to equal: 300.
    (self expect: g header fields asArray) to equal: f header fields asArray.
    (self expect: g contents) to equal: f contents
  ]
  "une clé inconnue est gardée et ignorée : on ajoute des champs sans changer de format"
  testUnknownKeyIsIgnored [
    | f g |
    f := self sample.
    f header at: 'from-the-future' put: 'x'.
    g := ImageFile fromBytes: f contents.
    (self expect: (g header at: 'from-the-future')) to equal: 'x'.
    (self expect: g header contractVersion) to equal: ImageContract current version.
    (self expect: (g section: 'objects')) to equal: 'abc'
  ]
  "l'en-tête se lit sans lire le reste : un fichier tronqué juste après lui le donne encore,
   alors que l'image entière est refusée"
  testHeaderWithoutTheBody [
    | f bytes p h |
    f := self sample.
    f section: 'big' put: (String new: 20000 withAll: $b).
    bytes := f contents.
    p := self path: 'cut.stimage'.
    Fs write: p with: (bytes copyFrom: 1 to: bytes size - 15000).
    h := ImageFile headerOf: p.
    (self expect: h contractVersion) to equal: ImageContract current version.
    (self expect: [ImageFile read: p]) to raise: ImageFormatError
  ]
  "en-tête plus long que le premier morceau lu"
  testLongHeaderIsReadByChunks [
    | f p |
    f := self sample.
    f header at: 'long' put: (String new: 70000 withAll: $l).
    p := self path: 'long.stimage'.
    f writeTo: p.
    (self expect: ((ImageFile headerOf: p) at: 'long') size) to equal: 70000
  ]
  testChecksumIsVerified [
    | bytes |
    bytes := self sample contents copy.
    bytes at: 20 put: (Character value: (bytes at: 20) value + 1 \\ 256).
    (self expect: [ImageFile fromBytes: bytes]) to raise: ImageFormatError withMessage: 'image: bad checksum (truncated or corrupt image)'.
    (self expect: [ImageFile fromBytes: 'STIMAGE2']) to raise: ImageFormatError
  ]
  "longueurs forgées : bornées par ce qui reste à lire"
  testForgedLengths [
    | body |
    body := ImageFile magic , (self u32: 16r7FFFFFFF).
    (self expect: [ImageFile fromBytes: (self sealed: body)]) to raise: ImageFormatError withMessage: 'image: truncated'.
    body := ImageFile magic , (self u32: 1) , (String with: (Character value: 255) with: (Character value: 255)) , 'k'.
    (self expect: [ImageFile fromBytes: (self sealed: body)]) to raise: ImageFormatError withMessage: 'image: truncated'.
    body := ImageFile magic , (self u32: 0) , (self u32: 1) , (String new: 2) , (String new: 8 withAll: (Character value: 255)).
    (self expect: [ImageFile fromBytes: (self sealed: body)]) to raise: ImageFormatError withMessage: 'image: truncated'
  ]
  "image de plusieurs blocs de 1 Mio : écrite par blocs, relue depuis le fichier sans charger ses
   sections, somme vérifiée bloc par bloc ; un octet changé dans le deuxième bloc est vu"
  testSeveralBlocks [
    | f p g big bytes |
    big := String new: 2621440.
    1 to: big size by: 4093 do: [:i | big at: i put: (Character value: i \\ 251)].
    f := self sample.
    f section: 'big' put: big.
    f section: 'after' put: 'end'.
    p := self path: 'blocks.stimage'.
    f writeTo: p.
    g := ImageFile read: p.
    (self expect: (g extentOf: 'big') last) to equal: big size.
    (self expect: (g section: 'after')) to equal: 'end'.
    (self expect: ((g source bytesAt: (g extentOf: 'big') first + 4093 size: 3))) to equal: (big copyFrom: 4094 to: 4096).
    (self expect: (g section: 'big') = big) to equal: true.
    (self expect: (ImageFile files read: p) = f contents) to equal: true.
    bytes := (ImageFile files read: p) copy.
    bytes at: 1500000 put: (Character value: (bytes at: 1500000) value + 1 \\ 256).
    ImageFile files write: p with: bytes.
    (self expect: [ImageFile read: p]) to raise: ImageFormatError withMessage: 'image: bad checksum (truncated or corrupt image)'.
    (self expect: (ImageFile headerOf: p) isPreserved) to equal: true
  ]
  "une image préservée n'est jamais remplacée en silence"
  testNeverReplacedSilently [
    | p |
    p := self path: 'kept.stimage'.
    self sample writeTo: p.
    (self expect: [ImageFile new writeTo: p]) to raise: ImageFormatError.
    (self expect: ((ImageFile read: p) section: 'objects')) to equal: 'abc'.
    ImageFile new writeTo: p replacing: true.
    (self expect: (ImageFile read: p) sectionNames isEmpty) to equal: true
  ]
  testContractDescription [
    | c |
    c := ImageContract current.
    (self expect: c version) to beAtLeast: 1.
    (self expect: c rootNames first) to equal: 'st-nil'.
    (self expect: c rootNames size) to beAtLeast: 60.
    (self expect: ((c layoutOf: 'CompiledMethod') first: 2) asArray) to equal: #(0 12).
    (self expect: ((c layoutOf: 'Context') at: 3) asArray) to equal: #('sender' 'pc' 'sp' 'method' 'receiver' 'outer').
    (self expect: (c opcodeNames at: 1)) to equal: 'PUSH_SELF'.
    (self expect: (c classField: 'name')) to equal: 4.
    (self expect: (c integerAt: 'method-slots')) to equal: 12.
    (self expect: (c primitiveNamed: 'lispEnvironmentQueryWith')) to equal: 245.
    (self expect: [ImageContract fromText: 'nonsense']) to raise: ImageFormatError
  ]
]
