"Images préservées (épique #70, migration hors ligne des images ; docs/journal/migration-image.md).
 Le format est lu et écrit ici, en Smalltalk ; la VM ne connaît que son image cache (vidage de la
 mémoire, src/image.rs, jetable). Une image préservée n'est jamais supprimée ni refaite en silence.

 Fichier : marque 'STPRESV1' ; en-tête : nombre de champs (u32), puis chaque champ : clé (u16 de
 longueur, octets), valeur (u32 de longueur, octets) ; sections : nombre (u32), puis chacune : nom
 (u16, octets), contenu (u64 de longueur, octets) ; enfin la somme SHA-256 (32 octets) de tout ce qui
 précède. Entiers petit-boutistes. Un lecteur ignore les clés et les sections qu'il ne connaît pas :
 on en ajoute sans changer de format. L'en-tête se lit sans lire le reste (ImageFile headerOf:,
 comme qemu-img info). Octets non fiables : toute taille est bornée par ce qui reste à lire, toute
 erreur est une ImageFormatError.

 ImageContract : ce que le runtime suppose des objets d'une image (st/88-image.lisp), décrit par une
 donnée versionnée, gardée dans l'en-tête de chaque image (champ contract-description) et dans le
 dépôt (st/contract/N.txt, test cliquet tests/image_contract.rs)."

Error subclass: ImageFormatError [ ]

Object subclass: ImageContract [
  | text version lines |
  "description du runtime courant (miroir du Lisp, requête 24)"
  ImageContract class >> current [ ^self fromText: (LispEnvironment primQuery: 24 with: nil) ]
  ImageContract class >> fromText: aString [ ^self new setText: aString ]
  setText: aString [
    text := aString.
    lines := (aString splitLines reject: [:l | l isEmpty]) collect: [:l | l substrings asArray].
    (lines isEmpty or: [(lines first at: 1) ~= 'contract' or: [lines first size < 2]])
      ifTrue: [^ImageFormatError new signal: 'image: not a contract description'].
    version := Integer readFrom: (lines first at: 2) radix: 10.
    version isNil ifTrue: [^ImageFormatError new signal: 'image: bad contract version']
  ]
  text [ ^text ]
  version [ ^version ]
  "lignes dont le premier mot est aWord (tableaux de mots)"
  linesAt: aWord [ ^lines select: [:l | (l at: 1) = aWord] ]
  "noms des racines du GC, dans l'ordre"
  rootNames [ ^(self linesAt: 'root') collect: [:l | l at: 3] ]
  "classe lue à place fixe : #(format champsFixes ivars) ou nil (absente du runtime)"
  layoutOf: aName [
    | l |
    l := (self linesAt: 'class') detect: [:x | (x at: 2) = aName] ifNone: [^nil].
    (l at: 3) = 'absent' ifTrue: [^nil].
    ^{(l at: 3) asInteger. (l at: 4) asInteger. (l copyFrom: 5 to: l size)}
  ]
  opcodeNames [ ^(self linesAt: 'opcode') collect: [:l | l at: 3] ]
  "rang (à partir de 0) du champ aName d'une classe (superclass methods format fixed name this ivars
   cvars mcount)"
  classField: aName [ ^((self linesAt: 'class-field') detect: [:l | (l at: 2) = aName] ifNone: [^nil]) last asInteger ]
  "valeur entière d'une ligne « mot valeur » (class-slots, method-slots…)"
  integerAt: aWord [ | l | l := self linesAt: aWord. ^l isEmpty ifTrue: [nil] ifFalse: [l first last asInteger] ]
  primitiveNamed: aName [
    | l |
    l := (self linesAt: 'primitive') detect: [:x | (x at: 3) = aName] ifNone: [^nil].
    ^(l at: 2) asInteger
  ]
  = other [ ^other class == self class and: [other text = text] ]
  hash [ ^text hash ]
  printOn: aStream [ aStream nextPutAll: 'ImageContract '; print: version ]
]

Object subclass: ImageHeader [
  | fields |
  "clés connues"
  ImageHeader class >> formatKey [ ^'format' ]
  ImageHeader class >> kindKey [ ^'kind' ]
  ImageHeader class >> contractKey [ ^'contract' ]
  ImageHeader class >> contractTextKey [ ^'contract-description' ]
  ImageHeader class >> programKey [ ^'program' ]
  ImageHeader class >> vmKey [ ^'vm' ]
  ImageHeader class >> kernelKey [ ^'kernel' ]
  ImageHeader class >> platformKey [ ^'platform' ]
  ImageHeader class >> heapKey [ ^'heap' ]
  ImageHeader class >> new [ ^self basicNew setFields: OrderedCollection new ]
  setFields: aCollection [ fields := aCollection ]
  "champs dans l'ordre du fichier (Associations clé → valeur, des chaînes d'octets)"
  fields [ ^fields ]
  keys [ ^fields collect: [:a | a key] ]
  at: aKey [ ^self at: aKey ifAbsent: [nil] ]
  at: aKey ifAbsent: aBlock [ ^(fields detect: [:a | a key = aKey] ifNone: [^aBlock value]) value ]
  at: aKey put: aString [
    | a |
    a := fields detect: [:x | x key = aKey] ifNone: [nil].
    a isNil ifTrue: [fields add: (Association key: aKey value: aString)] ifFalse: [a value: aString].
    ^aString
  ]
  includesKey: aKey [ ^(fields detect: [:a | a key = aKey] ifNone: [nil]) notNil ]
  kind [ ^self at: ImageHeader kindKey ]
  isPreserved [ ^self kind = 'preserved' ]
  formatVersion [ ^self integerAt: ImageHeader formatKey ]
  contractVersion [ ^self integerAt: ImageHeader contractKey ]
  integerAt: aKey [ | v | v := self at: aKey. v isNil ifTrue: [^0]. ^(Integer readFrom: v radix: 10) ifNil: [0] ]
  "description du contrat gardée dans l'image (ImageContract), nil si absente"
  contract [ | t | t := self at: ImageHeader contractTextKey. ^t isNil ifTrue: [nil] ifFalse: [ImageContract fromText: t] ]
  putOn: s [
    ImageBytes u32: fields size on: s.
    fields do: [:a |
      ImageBytes u16: a key size on: s. s nextPutAll: a key.
      ImageBytes u32: a value size on: s. s nextPutAll: a value]
  ]
  printOn: aStream [
    aStream nextPutAll: 'ImageHeader('.
    fields do: [:a | aStream nextPutAll: a key; nextPutAll: '='; nextPutAll: (a value size > 40 ifTrue: ['…'] ifFalse: [a value])] separatedBy: [aStream space].
    aStream nextPut: $)
  ]
]

"Lecture et écriture d'entiers petit-boutistes ; lecture bornée dans une chaîne d'octets"
Object subclass: ImageBytes [
  | bytes pos limit |
  ImageBytes class >> on: aString [ ^self new setBytes: aString from: 1 to: aString size ]
  ImageBytes class >> u16: n on: s [ self uint: n bytes: 2 on: s ]
  ImageBytes class >> u32: n on: s [ self uint: n bytes: 4 on: s ]
  ImageBytes class >> u64: n on: s [ self uint: n bytes: 8 on: s ]
  ImageBytes class >> uint: n bytes: k on: s [
    | v |
    v := n.
    k timesRepeat: [s nextPut: (Character value: v \\ 256). v := v // 256]
  ]
  setBytes: aString from: start to: end [ bytes := aString. pos := start. limit := end ]
  position [ ^pos ]
  remaining [ ^limit - pos + 1 ]
  atEnd [ ^pos > limit ]
  truncated [ ^ImageFormatError new signal: 'image: truncated' ]
  uint: k [
    | v m |
    self remaining < k ifTrue: [^self truncated].
    v := 0. m := 1.
    0 to: k - 1 do: [:i | v := v + ((bytes at: pos + i) value * m). m := m * 256].
    pos := pos + k.
    ^v
  ]
  u16 [ ^self uint: 2 ]
  u32 [ ^self uint: 4 ]
  u64 [ ^self uint: 8 ]
  "n octets (n borné par ce qui reste)"
  next: n [
    | r |
    (n < 0 or: [n > self remaining]) ifTrue: [^self truncated].
    r := bytes copyFrom: pos to: pos + n - 1.
    pos := pos + n.
    ^r
  ]
  "en-tête à la position courante ; au plus un champ par 6 octets restants (un nombre forgé ne fait
   rien allouer)"
  header [
    | n f k |
    n := self u32.
    n > (self remaining // 6) ifTrue: [^self truncated].
    f := OrderedCollection new.
    n timesRepeat: [
      k := self next: self u16.
      f add: (Association key: k value: (self next: self u32))].
    ^ImageHeader basicNew setFields: f
  ]
]

Object subclass: ImageFile [
  | header sections |
  ImageFile class >> magic [ ^'STPRESV1' ]
  ImageFile class >> formatVersion [ ^1 ]
  "extension des images préservées (les images caches de la VM sont des .img)"
  ImageFile class >> extension [ ^'.stimage' ]
  "image préservée vide, en-tête rempli pour le runtime courant"
  ImageFile class >> new [ ^self basicNew setHeader: self currentHeader sections: OrderedCollection new ]
  ImageFile class >> currentHeader [
    | h c |
    h := ImageHeader new.
    c := ImageContract current.
    h at: ImageHeader formatKey put: self formatVersion printString.
    h at: ImageHeader kindKey put: 'preserved'.
    h at: ImageHeader contractKey put: c version printString.
    h at: ImageHeader platformKey put: Platform current name asString.
    h at: ImageHeader contractTextKey put: c text.
    ^h
  ]
  setHeader: aHeader sections: aCollection [ header := aHeader. sections := aCollection ]
  header [ ^header ]
  "sections : Associations nom → octets, dans l'ordre du fichier"
  sections [ ^sections ]
  sectionNames [ ^sections collect: [:a | a key] ]
  section: aName [ ^(sections detect: [:a | a key = aName] ifNone: [^nil]) value ]
  section: aName put: aString [
    | a |
    a := sections detect: [:x | x key = aName] ifNone: [nil].
    a isNil ifTrue: [sections add: (Association key: aName value: aString)] ifFalse: [a value: aString].
    ^aString
  ]
  "--- octets du fichier"
  contents [
    | s body |
    s := WriteStream on: (String new: 4096).
    s nextPutAll: ImageFile magic.
    header putOn: s.
    ImageBytes u32: sections size on: s.
    sections do: [:a |
      ImageBytes u16: a key size on: s. s nextPutAll: a key.
      ImageBytes u64: a value size on: s. s nextPutAll: a value].
    body := s contents.
    ^body , (ImageFile digest: body)
  ]
  "octets sans la somme (les 32 derniers octets de contents)"
  contentsWithoutDigest [ | c | c := self contents. ^c copyFrom: 1 to: c size - 32 ]
  "somme SHA-256 (32 octets)"
  ImageFile class >> digest: aString [
    | hex r |
    hex := Sha256 hexDigestOf: aString.
    r := String new: 32.
    1 to: 32 do: [:i | r at: i put: (Character value: (Integer readFrom: (hex copyFrom: i * 2 - 1 to: i * 2) radix: 16))].
    ^r
  ]
  ImageFile class >> fromBytes: aString [ ^self fromBytes: aString checked: true ]
  "checked false : somme non vérifiée (fuzz : une image forgée peut avoir une somme juste)"
  ImageFile class >> fromBytes: aString checked: aBoolean [
    | r h n secs name body |
    (aString size < (8 + 32) or: [(aString copyFrom: 1 to: 8) ~= self magic])
      ifTrue: [^ImageFormatError new signal: 'image: not a preserved image'].
    aBoolean ifTrue: [
      body := aString copyFrom: 1 to: aString size - 32.
      (self digest: body) = (aString copyFrom: aString size - 31 to: aString size)
        ifFalse: [^ImageFormatError new signal: 'image: bad checksum (truncated or corrupt image)']].
    r := ImageBytes new setBytes: aString from: 9 to: aString size - 32.
    h := r header.
    n := r u32.
    n > (r remaining // 10) ifTrue: [^r truncated].
    secs := OrderedCollection new.
    n timesRepeat: [
      name := r next: r u16.
      secs add: (Association key: name value: (r next: r u64))].
    r atEnd ifFalse: [^ImageFormatError new signal: 'image: trailing bytes'].
    ^self basicNew setHeader: h sections: secs
  ]
  "--- fichiers : seulement par le service des fichiers du processus (Fs)"
  ImageFile class >> files [ ^Fs ]
  ImageFile class >> read: aPath [ ^self fromBytes: (self files read: aPath) ]
  "en-tête seul, sans lire le reste du fichier (seulement les octets de l'en-tête, par morceaux)"
  ImageFile class >> headerOf: aPath [
    | size want bytes |
    size := self files size: aPath.
    want := 4096 min: size.
    [bytes := self files read: aPath at: 0 size: want.
     (bytes size < 8 or: [(bytes copyFrom: 1 to: 8) ~= self magic])
       ifTrue: [^ImageFormatError new signal: 'image: not a preserved image'].
     [^(ImageBytes new setBytes: bytes from: 9 to: bytes size) header]
       on: ImageFormatError do: [:e | want >= size ifTrue: [e pass]. e return: nil].
     want := want * 4 min: size] repeat
  ]
  "écrit l'image ; une image préservée déjà à cette place n'est jamais remplacée (ImageFormatError) ;
   écriture dans un fichier temporaire puis renommage : jamais d'image à moitié écrite"
  writeTo: aPath [
    (ImageFile files exists: aPath) ifTrue: [^ImageFormatError new signal: 'image: ' , aPath , ' exists (a preserved image is never replaced)'].
    ^self writeTo: aPath replacing: false
  ]
  "remplace volontairement le fichier aPath (outil qui écrit une nouvelle version, jamais en silence)"
  writeTo: aPath replacing: aBoolean [
    | tmp |
    (aBoolean not and: [ImageFile files exists: aPath]) ifTrue: [^ImageFormatError new signal: 'image: ' , aPath , ' exists'].
    tmp := aPath , '.tmp'.
    ImageFile files write: tmp with: self contents; rename: tmp to: aPath.
    ^aPath
  ]
  printOn: aStream [ aStream nextPutAll: 'ImageFile'; print: self sectionNames asArray ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Character Error Fs Integer LispEnvironment Object OrderedCollection Platform Sha256 String WriteStream"
