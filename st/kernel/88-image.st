"Images préservées (épique #70, migration hors ligne des images ; docs/journal/migration-image.md).
 Le format est lu et écrit ici, en Smalltalk ; la VM ne connaît que son image cache (vidage de la
 mémoire, src/image.rs, jetable). Une image préservée n'est jamais supprimée ni refaite en silence.

 Fichier : marque 'STPRESV1' ; en-tête : nombre de champs (u32), puis chaque champ : clé (u16 de
 longueur, octets), valeur (u32 de longueur, octets) ; sections : nombre (u32), puis chacune : nom
 (u16, octets), contenu (u64 de longueur, octets) ; enfin la somme (32 octets) : SHA-256 des
 SHA-256 de chaque bloc de 1 Mio de ce qui précède (écrite et vérifiée bloc par bloc : une image
 n'est jamais tenue entière en mémoire). Entiers petit-boutistes. Un lecteur ignore les clés et les sections qu'il ne connaît pas :
 on en ajoute sans changer de format. L'en-tête se lit sans lire le reste (ImageFile headerOf:,
 comme qemu-img info). Octets non fiables : toute taille est bornée par ce qui reste à lire, toute
 erreur est une ImageFormatError.

 ImageContract : ce que le runtime suppose des objets d'une image (st/88-image.lisp), décrit par une
 donnée versionnée, gardée dans l'en-tête de chaque image (champ contract-description) et dans le
 dépôt (st/contract/N.txt, test cliquet tests/image_contract.rs)."

Error subclass: ImageFormatError [ ]

Object subclass: ImageContract [
  | text version lines byWord |
  "dernière description lue du runtime (le texte ne change pas pendant une session ; relu et
   comparé à chaque appel : l'analyse coûte bien plus que la comparaison)"
  Current := nil.
  ImageContract class >> sharedVariables [ ^#(#Current) ]
  "description du runtime courant (miroir du Lisp, requête 24)"
  ImageContract class >> current [
    | t c |
    "requête refusée (vat léger : Deployer d'un Browser sur la vue d'un vat) : la dernière
     description lue par l'hôte (lue à la fin du chargement de 99-lisp.st)"
    t := [LispEnvironment primQuery: 24 with: nil] on: Error do: [:e | Current isNil ifTrue: [e pass]. ^Current].
    c := Current.
    (c notNil and: [c text = t]) ifTrue: [^c].
    c := self fromText: t.
    Current := c.
    ^c
  ]
  "description lue (d'une image) : celle du runtime si c'est le même texte"
  ImageContract class >> fromText: aString [
    | c |
    c := Current.
    (c notNil and: [c text = aString]) ifTrue: [^c].
    ^self new setText: aString
  ]
  setText: aString [
    text := aString.
    lines := (aString splitLines reject: [:l | l isEmpty]) collect: [:l | l substrings asArray].
    (lines isEmpty or: [(lines first at: 1) ~= 'contract' or: [lines first size < 2]])
      ifTrue: [^ImageFormatError new signal: 'image: not a contract description'].
    version := Integer readFrom: (lines first at: 2) radix: 10.
    version isNil ifTrue: [^ImageFormatError new signal: 'image: bad contract version'].
    byWord := Dictionary new.
    lines do: [:l | (byWord at: (l at: 1) ifAbsentPut: [OrderedCollection new]) add: l].
    byWord keys do: [:k | byWord at: k put: (byWord at: k) asArray]
  ]
  text [ ^text ]
  version [ ^version ]
  "lignes dont le premier mot est aWord (tableaux de mots)"
  linesAt: aWord [ ^byWord at: aWord ifAbsent: [#()] ]
  "noms des racines du GC, dans l'ordre"
  rootNames [ ^(self linesAt: 'root') collect: [:l | l at: 3] ]
  "racines de l'état d'une exécution (écrites 0, posées par le runtime qui importe)"
  isTransientRoot: aName [ ^(self linesAt: 'root') anySatisfy: [:l | (l at: 3) = aName and: [l size > 3 and: [(l at: 4) = 'transient']]] ]
  "racine sans laquelle le runtime ne marche pas : une image qui ne l'a pas est refusée"
  isRequiredRoot: aName [ ^(self linesAt: 'root') anySatisfy: [:l | (l at: 3) = aName and: [l size > 3 and: [(l at: 4) = 'required']]] ]
  "classe lue à place fixe : #(format champsFixes ivars) ou nil (absente du runtime)"
  layoutOf: aName [
    | l |
    l := (self linesAt: 'class') detect: [:x | (x at: 2) = aName] ifNone: [^nil].
    (l at: 3) = 'absent' ifTrue: [^nil].
    ^{(l at: 3) asInteger. (l at: 4) asInteger. (l copyFrom: 5 to: l size)}
  ]
  "classes que le runtime crée à la genèse et lit à place fixe (lignes class qui ne sont pas absent),
   dans l'ordre du contrat : la seule liste (Deployer runtimeClassNames, épique #203, étape 6)"
  runtimeClassNames [ ^((self linesAt: 'class') reject: [:l | (l at: 3) = 'absent']) collect: [:l | l at: 2] ]
  "une image écrite sous la description aContract s'importe sous celle-ci : mêmes lignes, sauf les
   classes absentes de l'image (« class X absent », image d'une recette réduite : le runtime y a
   tourné sans elles) ; ses classes à elle doivent avoir exactement la forme d'ici"
  accepts: aContract [
    | mine theirs |
    aContract text = text ifTrue: [^true].
    mine := text splitLines. theirs := aContract text splitLines.
    mine size = theirs size ifFalse: [^false].
    mine with: theirs do: [:a :b |
      a = b ifFalse: [| w |
        w := b substrings.
        (w size = 3 and: [(w at: 1) = 'class' and: [(w at: 3) = 'absent' and: [a substrings size > 1
            and: [(a substrings at: 2) = (w at: 2)]]]]) ifFalse: [^false]]].
    ^true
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
  "recette de l'image (ImageRecipe recipeLine), si elle en a une (épique #203)"
  ImageHeader class >> recipeKey [ ^'recipe' ]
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

"Octets d'une image, lus à la demande (positions à partir de 0) : en mémoire, ou dans un fichier par
 pages gardées (READ_AT) ; une image n'est jamais chargée en entier pour être lue"
Object subclass: ImageSource [
  size [ ^self subclassResponsibility ]
  "n octets à partir de pos ; moins (jamais au-delà de la fin)"
  bytesAt: pos size: n [ ^self subclassResponsibility ]
  "mot de 8 octets petit-boutiste à la position pos"
  wordAt: pos [ ^ImageWords wordIn: (self bytesAt: pos size: 8) at: 1 ]
  "lecteur borné sur [pos, pos + n)"
  readerAt: pos size: n [
    (pos < 0 or: [n < 0 or: [pos + n > self size]]) ifTrue: [^ImageFormatError new signal: 'image: truncated'].
    ^ImageBytes on: (self bytesAt: pos size: n)
  ]
  "forgets what is cached (nothing here)"
  release [ ^self ]
  "bytes held in a cache of the source"
  cachedBytes [ ^0 ]
]

ImageSource subclass: ImageStringSource [
  | bytes |
  ImageStringSource class >> on: aString [ ^self new setBytes: aString ]
  setBytes: aString [ bytes := aString ]
  size [ ^bytes size ]
  wordAt: pos [ ^ImageWords wordIn: bytes at: pos + 1 ]
  bytesAt: pos size: n [
    | a b |
    a := pos max: 0. b := pos + n min: bytes size.
    b <= a ifTrue: [^''].
    ^bytes copyFrom: a + 1 to: b
  ]
]

ImageSource subclass: ImageFileSource [
  | path size pages keys |
  "écrits en ligne dans wordAt:"
  ImageFileSource class >> pageSize [ ^65536 ]
  ImageFileSource class >> maxPages [ ^64 ]
  ImageFileSource class >> on: aPath [ ^self new setPath: aPath ]
  setPath: aPath [
    path := aPath. size := ImageFile files size: aPath.
    pages := Array new: ImageFileSource maxPages. keys := Array new: ImageFileSource maxPages
  ]
  path [ ^path ]
  size [ ^size ]
  "forgets the cached pages (up to maxPages * pageSize, 4 MiB): done before reading a section that
   must fit next to the live heap (ImageLoader)"
  release [ pages := Array new: ImageFileSource maxPages. keys := Array new: ImageFileSource maxPages ]
  cachedBytes [ ^pages inject: 0 into: [:n :p | p isNil ifTrue: [n] ifFalse: [n + p size]] ]
  "cache à accès direct (case k \\ maxPages) : lu à chaque mot, il ne passe pas par un Dictionary"
  page: k [
    | i |
    i := k \\ ImageFileSource maxPages + 1.
    (keys at: i) = k ifTrue: [^pages at: i].
    pages at: i put: (ImageFile files read: path at: k * ImageFileSource pageSize size: ImageFileSource pageSize).
    keys at: i put: k.
    ^pages at: i
  ]
  "un appel système lit au plus 16 Mo (READ_AT) : une grande section (le système entier) se lit par
   morceaux"
  ImageFileSource class >> chunkSize [ ^16777216 ]
  bigBytesAt: pos size: n [
    | s p c |
    n <= ImageFileSource chunkSize ifTrue: [^ImageFile files read: path at: pos size: n].
    "lus par morceaux de 1 Mo directement dans la chaîne finale (pas de copie : une section de
     plus de 16 Mo en demanderait le double, plus un morceau de 16 Mo)"
    s := String new: n.
    p := pos.
    [p < (pos + n)] whileTrue: [
      c := ImageFile files read: path at: p size: (1048576 min: pos + n - p).
      c isEmpty ifTrue: [^s copyFrom: 1 to: p - pos].
      s primReplaceFrom: p - pos + 1 to: p - pos + c size with: c startingAt: 1.
      p := p + c size].
    ^s
  ]
  "en ligne (lu pour chaque mot) : la page cherchée dans le cache sans envoi"
  wordAt: pos [
    | off k i |
    off := pos \\ 65536.
    off > 65528 ifTrue: [^super wordAt: pos].
    k := pos // 65536.
    i := k \\ 64 + 1.
    ^ImageWords wordIn: ((keys at: i) = k ifTrue: [pages at: i] ifFalse: [self page: k]) at: off + 1
  ]
  bytesAt: pos size: n [
    | s p end k off take |
    (n >= ImageFileSource pageSize) ifTrue: [^self bigBytesAt: pos size: (n min: size - pos)].
    s := WriteStream on: (String new: n).
    p := pos. end := pos + n min: size.
    [p < end] whileTrue: [
      k := p // ImageFileSource pageSize.
      off := p \\ ImageFileSource pageSize.
      take := (ImageFileSource pageSize - off) min: end - p.
      s nextPutAll: ((self page: k) copyFrom: off + 1 to: off + take).
      p := p + take].
    ^s contents
  ]
]

"Écriture d'une image par blocs de 1 Mio (fichier temporaire, ou chaîne) : chaque bloc est écrit puis
 haché ; la somme finale est le SHA-256 des sommes des blocs (une image n'est jamais tenue entière
 en mémoire pour être écrite ni vérifiée). Un seul tampon d'un bloc, réutilisé : écrire une image
 ne laisse presque rien à collecter (près du maximum du tas, chaque Mio de déchets coûtait des
 collectes complètes). Les octets reçus sont copiés : l'appelant peut réutiliser sa chaîne."
Object subclass: ImageSink [
  | path out buffer pos digests |
  ImageSink class >> blockSize [ ^1048576 ]
  ImageSink class >> toFile: aPath [ ^self new setPath: aPath ]
  ImageSink class >> toString [ ^self new setPath: nil ]
  setPath: aPath [
    path := aPath.
    "in memory, the written blocks are kept and joined once by close: a growing stream needed up to
     three times the image (old buffer, doubled buffer, contents), too much in a child's heap"
    path isNil ifTrue: [out := OrderedCollection new] ifFalse: [ImageFile files write: path with: ''].
    buffer := String new: ImageSink blockSize.
    pos := 0.
    digests := WriteStream on: (String new: 64)
  ]
  nextPutAll: aString [
    | n p k |
    n := aString size. p := 0.
    [p < n] whileTrue: [
      k := n - p min: ImageSink blockSize - pos.
      buffer primReplaceFrom: pos + 1 to: pos + k with: aString startingAt: p + 1.
      pos := pos + k. p := p + k.
      pos = ImageSink blockSize ifTrue: [self flushBlock]]
  ]
  flushBlock [
    | b |
    pos = 0 ifTrue: [^self].
    b := pos = buffer size ifTrue: [buffer] ifFalse: [buffer copyFrom: 1 to: pos].
    digests nextPutAll: (ImageFile digest: b).
    path isNil
      ifTrue: [out add: b. b == buffer ifTrue: [buffer := String new: ImageSink blockSize]]
      ifFalse: [ImageFile files append: path with: b].
    pos := 0
  ]
  "écrit la somme ; rend la chaîne écrite (en mémoire) ou le chemin"
  close [
    | d |
    self flushBlock.
    d := ImageFile digest: digests contents.
    path isNil ifTrue: [out add: d. ^self joined].
    ImageFile files append: path with: d.
    ^path
  ]
  "the blocks written in memory, in one string"
  joined [
    | r p |
    r := String new: (out inject: 0 into: [:n :each | n + each size]).
    p := 0.
    out do: [:each | r primReplaceFrom: p + 1 to: p + each size with: each startingAt: 1. p := p + each size].
    out := nil.
    ^r
  ]
]

"Section produite à l'écriture sans être tenue en mémoire : taille connue d'avance, puis un bloc qui
 écrit exactement autant d'octets dans le puits (ImageSink)"
Object subclass: ImageSectionWriter [
  | size block |
  ImageSectionWriter class >> size: n writer: aBlock [ ^self new setSize: n writer: aBlock ]
  setSize: n writer: aBlock [ size := n. block := aBlock ]
  size [ ^size ]
  writeOn: aSink [ block value: aSink ]
]

Object subclass: ImageFile [
  | header sections source |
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
    ImageRecipe current isNil ifFalse: [h at: ImageHeader recipeKey put: ImageRecipe current recipeLine].
    ^h
  ]
  "--- fichiers : seulement par le service des fichiers du processus (Fs)"
  ImageFile class >> files [ ^Fs ]
  setHeader: aHeader sections: aCollection [ header := aHeader. sections := aCollection ]
  setSource: anImageSource [ source := anImageSource ]
  header [ ^header ]
  "octets de l'image lue (ImageSource), nil pour une image construite en mémoire"
  source [ ^source ]
  "sections : Associations nom → contenu (chaîne, ImageSectionWriter à l'écriture, ou position et
   taille #(pos n) dans la source d'une image lue), dans l'ordre du fichier"
  sections [ ^sections ]
  sectionNames [ ^sections collect: [:a | a key] ]
  includesSection: aName [ ^(sections detect: [:a | a key = aName] ifNone: [nil]) notNil ]
  "contenu entier d'une section (nil si absente)"
  section: aName [
    | v |
    v := (sections detect: [:a | a key = aName] ifNone: [^nil]) value.
    v isString ifTrue: [^v].
    source isNil ifTrue: [^ImageFormatError new signal: 'image: section ' , aName , ' is not in memory'].
    ^source bytesAt: (v at: 1) size: (v at: 2)
  ]
  "#(position taille) d'une section dans la source d'une image lue"
  extentOf: aName [ ^(sections detect: [:a | a key = aName] ifNone: [^nil]) value ]
  section: aName put: aStringOrWriter [
    | a |
    a := sections detect: [:x | x key = aName] ifNone: [nil].
    a isNil ifTrue: [sections add: (Association key: aName value: aStringOrWriter)] ifFalse: [a value: aStringOrWriter].
    ^aStringOrWriter
  ]
  "--- écriture"
  writeOn: aSink [
    | s |
    s := WriteStream on: (String new: 4096).
    s nextPutAll: ImageFile magic.
    header putOn: s.
    ImageBytes u32: sections size on: s.
    aSink nextPutAll: s contents.
    sections do: [:a |
      s := WriteStream on: (String new: 64).
      ImageBytes u16: a key size on: s. s nextPutAll: a key.
      ImageBytes u64: a value size on: s.
      aSink nextPutAll: s contents.
      a value isString ifTrue: [aSink nextPutAll: a value] ifFalse: [a value writeOn: aSink]].
    ^aSink close
  ]
  "octets du fichier (image en mémoire)"
  contents [ ^self writeOn: ImageSink toString ]
  "octets sans la somme (les 32 derniers octets de contents)"
  contentsWithoutDigest [ | c | c := self contents. ^c copyFrom: 1 to: c size - 32 ]
  "SHA-256 (32 octets)"
  ImageFile class >> digest: aString [
    | hex r |
    hex := Sha256 hexDigestOf: aString.
    r := String new: 32.
    1 to: 32 do: [:i |
      r at: i put: (Character value: ((Integer readFrom: (hex copyFrom: i * 2 - 1 to: i * 2) radix: 16) ifNil: [^ImageFormatError new signal: 'image: bad hex digest']))].
    ^r
  ]
  "somme d'une image : SHA-256 des sommes de ses blocs de 1 Mio (lus un à un)"
  ImageFile class >> digestOf: anImageSource size: n [
    | d p |
    d := WriteStream on: (String new: 64).
    p := 0.
    [p < n] whileTrue: [
      d nextPutAll: (self digest: (anImageSource bytesAt: p size: (ImageSink blockSize min: n - p))).
      p := p + ImageSink blockSize].
    ^self digest: d contents
  ]
  "--- lecture"
  ImageFile class >> fromBytes: aString [ ^self fromBytes: aString checked: true ]
  "checked false : somme non vérifiée (fuzz : une image forgée peut avoir une somme juste) ; les
   sections sont lues"
  ImageFile class >> fromBytes: aString checked: aBoolean [
    | f |
    f := self fromSource: (ImageStringSource on: aString) checked: aBoolean.
    f sections do: [:a | a value: (f section: a key)].
    ^f
  ]
  "image lue depuis une source (sections laissées dans la source : #(position taille))"
  ImageFile class >> fromSource: aSource checked: aBoolean [
    | r h n secs name size pos body |
    (aSource size < (8 + 32) or: [(aSource bytesAt: 0 size: 8) ~= self magic])
      ifTrue: [^ImageFormatError new signal: 'image: not a preserved image'].
    body := aSource size - 32.
    (aBoolean and: [(self digestOf: aSource size: body) ~= (aSource bytesAt: body size: 32)])
      ifTrue: [^ImageFormatError new signal: 'image: bad checksum (truncated or corrupt image)'].
    h := self headerIn: aSource limit: body.
    pos := h key.
    r := aSource readerAt: pos size: (4 min: body - pos).
    n := r u32. pos := pos + 4.
    n > (body - pos // 10) ifTrue: [^r truncated].
    secs := OrderedCollection new.
    n timesRepeat: [
      r := aSource readerAt: pos size: (2 min: body - pos).
      size := r u16. pos := pos + 2.
      name := (aSource readerAt: pos size: (size min: body - pos)) next: size. pos := pos + size.
      r := aSource readerAt: pos size: (8 min: body - pos).
      size := r u64. pos := pos + 8.
      size > (body - pos) ifTrue: [^r truncated].
      secs add: (Association key: name value: {pos. size}).
      pos := pos + size].
    pos = body ifFalse: [^ImageFormatError new signal: 'image: trailing bytes'].
    ^(self basicNew setHeader: h value sections: secs) setSource: aSource; yourself
  ]
  "en-tête au début de la source (limite : fin du corps) : position qui le suit → en-tête ; lu par
   morceaux (4 Kio, puis × 4)"
  ImageFile class >> headerIn: aSource limit: limit [
    | want r h b |
    want := 4096 min: limit.
    [b := aSource bytesAt: 0 size: want.
     r := ImageBytes new setBytes: b from: 9 to: b size.
     [h := r header. ^Association key: r position - 1 value: h]
       on: ImageFormatError do: [:e | want >= limit ifTrue: [e pass]. e return: nil].
     want := want * 4 min: limit] repeat
  ]
  "image sur disque, somme vérifiée bloc par bloc ; les sections restent dans le fichier"
  ImageFile class >> read: aPath [ ^self fromSource: (ImageFileSource on: aPath) checked: true ]
  "en-tête seul, sans lire le reste du fichier ni vérifier la somme"
  ImageFile class >> headerOf: aPath [
    | src |
    src := ImageFileSource on: aPath.
    (src size < 8 or: [(src bytesAt: 0 size: 8) ~= self magic])
      ifTrue: [^ImageFormatError new signal: 'image: not a preserved image'].
    ^(self headerIn: src limit: src size) value
  ]
  "écrit l'image ; une image préservée déjà à cette place n'est jamais remplacée (ImageFormatError) ;
   écriture dans un fichier temporaire, par blocs, puis renommage : jamais d'image à moitié écrite"
  writeTo: aPath [
    (ImageFile files exists: aPath) ifTrue: [^ImageFormatError new signal: 'image: ' , aPath , ' exists (a preserved image is never replaced)'].
    ^self writeTo: aPath replacing: false
  ]
  "remplace volontairement le fichier aPath (outil qui écrit une nouvelle version, jamais en silence)"
  writeTo: aPath replacing: aBoolean [
    | tmp |
    (aBoolean not and: [ImageFile files exists: aPath]) ifTrue: [^ImageFormatError new signal: 'image: ' , aPath , ' exists'].
    tmp := aPath , '.tmp'.
    self writeOn: (ImageSink toFile: tmp).
    ImageFile files rename: tmp to: aPath.
    ^aPath
  ]
  printOn: aStream [ aStream nextPutAll: 'ImageFile'; print: self sectionNames asArray ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Character Dictionary Error Fs ImageWords Integer LispEnvironment Object
  ImageRecipe OrderedCollection Platform Sha256 String WriteStream"
