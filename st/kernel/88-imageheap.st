"Graphe d'objets d'une image préservée (épique #70, étape 2 ; docs/journal/migration-image.md).

 ImageWriter écrit le graphe vivant, depuis les racines du runtime nommées par le contrat, dans la
 section 'objects' : les objets à la suite, chacun dans la disposition du contrat ([classe][oid]
 [méta][champs], mots de 8 octets petit-boutistes), à partir de l'adresse 'base' de l'en-tête ;
 un pointeur est l'adresse de l'objet désigné dans l'image, un SmallInteger ou un SmallFloat64 son
 codage immédiat. Section 'roots' : un mot par racine, dans l'ordre du contrat (0 : racine vide ou
 transitoire, posée par le runtime qui importe). Le processus qui écrit y est terminé (champ ctx nil,
 état 5) : il n'emporte pas sa propre pile, qui change pendant l'écriture. Rien du système vivant
 n'est touché : les objets sont lus par réflexion (instVarAt:, basicAt:, identityHash).

 ImageHeap lit ce graphe hors ligne, sans l'exécuter, guidé par le contrat gardé dans l'image : les
 objets de l'image ne sont jamais des objets de l'hôte, tout passe par des miroirs (ImageObjectMirror
 et ses sous-classes) ; seuls les immédiats, nil, true et false sont rendus comme valeurs. Octets non
 fiables : chaque adresse et chaque taille est vérifiée (ImageFormatError)."

"Codage des mots : immédiats du contrat (SmallInteger : 2n + 1 ; SmallFloat64 : codage Spur 64 bits)"
Object subclass: ImageWords [
  ImageWords class >> two64 [ ^18446744073709551616 ]
  ImageWords class >> two63 [ ^9223372036854775808 ]
  ImageWords class >> two53 [ ^9007199254740992 ]
  ImageWords class >> two52 [ ^4503599627370496 ]
  ImageWords class >> smallInteger: n [ ^n >= 0 ifTrue: [n * 2 + 1] ifFalse: [self two64 + (n * 2) + 1] ]
  ImageWords class >> isSmallInteger: w [ ^w odd ]
  ImageWords class >> isFloat: w [ ^(w bitAnd: 7) = 2 ]
  ImageWords class >> isPointer: w [ ^(w bitAnd: 7) = 0 ]
  ImageWords class >> smallIntegerValue: w [ ^w < self two63 ifTrue: [w // 2] ifFalse: [(w - self two64) // 2] ]
  "bits IEEE 754 d'un flottant (sans primitive : par puissances de deux, exactes)"
  ImageWords class >> bitsOf: x [
    | sign a e m |
    x isNaN ifTrue: [^9221120237041090560].
    sign := (x < 0 or: [x = 0 and: [x printString first = $-]]) ifTrue: [self two63] ifFalse: [0].
    x isInfinite ifTrue: [^sign + (2047 * self two52)].
    x = 0 ifTrue: [^sign].
    a := x abs. e := 0.
    [a >= 2.0] whileTrue: [a := a / 2.0. e := e + 1].
    [a < 1.0 and: [e > -1022]] whileTrue: [a := a * 2.0. e := e - 1].
    a < 1.0 ifTrue: [
      "sous-normal : mantisse = |x| × 2^1074"
      m := x abs.
      1074 timesRepeat: [m := m * 2.0].
      ^sign + m truncated].
    ^sign + ((e + 1023) * self two52) + ((a - 1.0) * 4503599627370496.0) truncated
  ]
  ImageWords class >> floatFromBits: w [
    | sign e m v |
    sign := w >= self two63.
    e := (w // self two52) \\ 2048.
    m := w \\ self two52.
    e = 2047 ifTrue: [m = 0 ifFalse: [^Float nan]. ^sign ifTrue: [Float negativeInfinity] ifFalse: [Float infinity]].
    e = 0
      ifTrue: [v := m asFloat. 1074 timesRepeat: [v := v / 2.0]]
      ifFalse: [
        v := m asFloat / 4503599627370496.0 + 1.0.
        e > 1023 ifTrue: [(e - 1023) timesRepeat: [v := v * 2.0]].
        e < 1023 ifTrue: [(1023 - e) timesRepeat: [v := v / 2.0]]].
    ^sign ifTrue: [v negated] ifFalse: [v]
  ]
  "mot immédiat d'un SmallFloat64 (bits IEEE w ; exposant dans la plage des immédiats)"
  ImageWords class >> immediateFloat: w [
    | rot |
    rot := (w * 2 \\ self two64) + (w // self two63).
    (w * 2 \\ self two64) = 0 ifTrue: [^(rot * 8 + 2) \\ self two64].
    ^(((rot // self two53) - 896) * self two53 + (rot \\ self two53)) * 8 + 2 \\ self two64
  ]
  ImageWords class >> floatOfImmediate: v [
    | r rot |
    r := v // 8.
    r <= 1 ifTrue: [^self floatFromBits: r * self two63].
    rot := ((r // self two53) + 896) * self two53 + (r \\ self two53).
    ^self floatFromBits: (rot // 2) + (rot \\ 2 * self two63)
  ]
  ImageWords class >> put: w on: s [ ImageBytes u64: w on: s ]
  "mot (0 ≤ w < 2^64) lu à la position i (à partir de 1) d'une chaîne d'octets, petit-boutiste
   (primitive, sans rien allouer sauf un grand entier pour un mot ≥ 2^62)"
  ImageWords class >> wordIn: aString at: i [ ^aString word64At: i ]
]

"Tampon d'écriture de mots (petit-boutistes) ; les octets d'un objet d'octets en une copie"
Object subclass: ImageWordBuffer [
  | sink buffer pos |
  ImageWordBuffer class >> on: aSink [ ^self new setSink: aSink ]
  ImageWordBuffer class >> size [ ^65536 ]
  "un seul tampon, réutilisé (le puits copie ce qu'il reçoit : ImageSink, un flux)"
  ImageWordBuffer class >> zeros [ ^#[0 0 0 0 0 0 0 0] ]
  setSink: aSink [ sink := aSink. buffer := String new: ImageWordBuffer size. pos := 0 ]
  "tampon et position, pour un écrivain qui y range ses mots lui-même (ImageWriter>>write:on:)"
  buffer [ ^buffer ]
  pos [ ^pos ]
  pos: n [ pos := n ]
  "8 octets petit-boutistes écrits d'un coup (primitive) ; un mot négatif est pris modulo 2^64"
  putWord: w [
    "65536 : ImageWordBuffer size, écrit en ligne (un envoi de moins par mot)"
    pos > 65528 ifTrue: [self flush].
    buffer word64At: pos + 1 put: (w < 0 ifTrue: [ImageWords two64 + w] ifFalse: [w]).
    pos := pos + 8
  ]
  "n octets de l'objet d'octets x, puis des zéros jusqu'au mot"
  putBytesOf: x size: n [
    | p k |
    p := 0.
    [p < n] whileTrue: [
      pos = ImageWordBuffer size ifTrue: [self flush].
      k := n - p min: ImageWordBuffer size - pos.
      buffer primReplaceFrom: pos + 1 to: pos + k with: x startingAt: p + 1.
      pos := pos + k. p := p + k].
    "zéros jusqu'au mot (un objet commence sur un mot, le tampon fait un nombre entier de mots : le
     bourrage ne déborde jamais)"
    k := n \\ 8.
    k = 0 ifFalse: [
      buffer primReplaceFrom: pos + 1 to: pos + 8 - k with: ImageWordBuffer zeros startingAt: 1.
      pos := pos + 8 - k]
  ]
  flush [
    pos = 0 ifTrue: [^self].
    sink nextPutAll: (pos = buffer size ifTrue: [buffer] ifFalse: [buffer copyFrom: 1 to: pos]).
    pos := 0
  ]
]

"Table objet → adresse, à adressage ouvert sur l'identityHash (l'oid, unique) : bien moins coûteuse
 qu'un IdentityDictionary pour des centaines de milliers d'objets ; n'importe quel objet peut être une
 clé (la marque des cases vides des dictionnaires aussi)"
Object subclass: ImageAddressTable [
  | keys values count hasher mask |
  ImageAddressTable class >> new [ ^self basicNew setCapacity: 65536 ]
  "hachage d'identité lu par la primitive, sans message à l'objet (un mandataire, 81-proxy.st)"
  "capacité : une puissance de 2 (masque)"
  setCapacity: n [ keys := Array new: n. values := Array new: n. count := 0. mask := n - 1. hasher := ProxyHandler new ]
  size [ ^count ]
  "case (à partir de 1) de x, ou la case vide où il irait ; oids consécutifs dispersés par le
   multiplicateur (sinon de longues grappes pour le sondage linéaire), un masque plutôt que des
   divisions (lu pour chaque mot écrit)"
  slotOf: x [
    | i |
    i := ((hasher identityHashOf: x) bitAnd: 1073741823) * 40503 bitAnd: mask.
    [((values at: i + 1) isNil or: [(keys at: i + 1) == x])] whileFalse: [i := i + 1 bitAnd: mask].
    ^i + 1
  ]
  "en ligne (lu pour chaque mot écrit) : slotOf: sans l'envoi"
  at: x [
    | i v |
    i := ((hasher identityHashOf: x) bitAnd: 1073741823) * 40503 bitAnd: mask.
    [(v := values at: i + 1) isNil ifTrue: [^nil]. (keys at: i + 1) == x] whileFalse: [i := i + 1 bitAnd: mask].
    ^v
  ]
  "range v sous x s'il n'y est pas : true ; sinon false, sans rien changer (une seule recherche)"
  add: x ifAbsent: v [
    | i |
    count * 4 >= (keys size * 3) ifTrue: [self grow].
    i := ((hasher identityHashOf: x) bitAnd: 1073741823) * 40503 bitAnd: mask.
    [(values at: i + 1) isNil] whileFalse: [
      (keys at: i + 1) == x ifTrue: [^false].
      i := i + 1 bitAnd: mask].
    count := count + 1.
    keys at: i + 1 put: x.
    values at: i + 1 put: v.
    ^true
  ]
  hashOf: x [ ^hasher identityHashOf: x ]
  "tableaux et masque, pour une recherche écrite en ligne (ImageWriter>>write:on:, table qui ne change plus)"
  keys [ ^keys ]
  values [ ^values ]
  mask [ ^mask ]
  hasher [ ^hasher ]
  at: x put: v [
    | i |
    count * 4 >= (keys size * 3) ifTrue: [self grow].
    i := self slotOf: x.
    (values at: i) isNil ifTrue: [count := count + 1].
    keys at: i put: x.
    values at: i put: v.
    ^v
  ]
  "les clés sont distinctes : chacune va dans la première case vide de sa suite, sans comparaison ;
   par 2, rempli aux trois quarts (le système entier, 264 000 objets, tient dans 2^19 cases : 8 Mo de
   moins qu'un agrandissement par 4, où tout l'écrivain tenait à peine dans le tas des harnais)"
  grow [
    | ok ov c j x |
    ok := keys. ov := values. c := count.
    self setCapacity: keys size * 2.
    count := c.
    1 to: ok size do: [:i |
      (ov at: i) isNil ifFalse: [
        x := ok at: i.
        j := ((hasher identityHashOf: x) bitAnd: 1073741823) * 40503 bitAnd: mask.
        [(values at: j + 1) isNil] whileFalse: [j := j + 1 bitAnd: mask].
        keys at: j + 1 put: x.
        values at: j + 1 put: (ov at: i)]]
  ]
]

Object subclass: ImageWriter [
  | contract addresses order next roots excluded processClass ctxIndex stateIndex counterIndexes formatIndex weakRefs layout placed extra fresh raw classes processCount nilWord tkeys tvals tmask thasher woids waddrs wi wa |
  "adresse du premier objet dans l'image (un pointeur n'est jamais 0)"
  ImageWriter class >> base [ ^4096 ]
  "image préservée du système vivant"
  ImageWriter class >> snapshot [ ^self new snapshot ]
  "image du système vivant écrite dans un fichier : parcours et écriture sans que d'autres processus
   tournent entre eux (l'optimiseur, un minuteur, une application changeraient des objets déjà
   parcourus, ou en ajouteraient : la commande `st image save`)"
  ImageWriter class >> snapshotTo: aPath [ ^self new snapshotDuring: [:f | f writeTo: aPath] ]
  "même chose, les objets placés comme dans une image parente (ImageLayout, nil : dans l'ordre du
   parcours) : deux images proches ont alors presque toutes leurs pages en commun (snapshots)"
  ImageWriter class >> snapshotTo: aPath like: aLayoutOrNil [ ^self new layout: aLayoutOrNil; snapshotDuring: [:f | f writeTo: aPath] ]
  layout: anImageLayoutOrNil [ layout := anImageLayoutOrNil ]
  "le parcours se fait à la priorité la plus haute : aucun autre processus ne change le système
   entre la découverte des objets et leur écriture (les octets sont écrits plus tard, par la section,
   elle aussi à la priorité la plus haute ; les processus qui tournent entre les deux ne doivent
   changer aucun objet : sinon snapshotTo:)"
  snapshot [ ^self snapshotDuring: [:f | f] ]
  "aBlock reçoit l'image et s'exécute à la priorité la plus haute"
  snapshotDuring: aBlock [
    | old |
    "méthodes optimisées et leurs profils, pour le démarrage à chaud (les liens ne sont pas gardés)"
    Optimizer rememberForImage.
    "le placement du dernier snapshot du système (gros, propre à cette session) n'est pas écrit"
    ImageSnapshotStore forgetSystemLayout.
    excluded := self processor activeProcess.
    "son environnement et son répertoire courant sont notés à la première demande (Fs, un chemin
     relatif) : avant le parcours, sinon ils apparaîtraient pendant l'écriture"
    ImageFile files cwdOrNil.
    old := excluded priority.
    excluded priority: self processor highestPriority.
    ^[aBlock value: self primSnapshot] ensure: [excluded priority: old]
  ]
  "l'ordonnanceur (seul service nommé ici)"
  processor [ ^Processor ]
  primSnapshot [
    | f objects rootBytes |
    contract := ImageContract current.
    self collect.
    rootBytes := WriteStream on: (String new: roots size * 8).
    roots do: [:r | ImageWords put: (r == 0 ifTrue: [0] ifFalse: [self wordOf: r value]) on: rootBytes].
    f := ImageFile new.
    f header at: 'base' put: ImageWriter base printString.
    layout isNil ifFalse: [self relayout].
    f header at: 'objects' put: (placed isNil ifTrue: [order size] ifFalse: [placed size + extra size]) printString.
    objects := ImageSectionWriter size: next - ImageWriter base writer: [:sink | self writeObjectsAtTopPriorityOn: sink].
    f section: 'objects' put: objects.
    f section: 'roots' put: rootBytes contents.
    f section: 'weak' put: self weakSection.
    ^f
  ]
  "--- parcours : adresses dans l'ordre de la découverte (en largeur)"
  collect [
    | lisp i |
    lisp := LispEnvironment runtime.
    addresses := ImageAddressTable new.
    "lectures sans message à l'objet : la classe réelle, la taille, le hachage (un mandataire répondrait
     par son gestionnaire)"
    raw := LiveObjectMirror on: nil.
    order := OrderedCollection new: 65536.
    formatIndex := (contract classField: 'format') + 1.
    processClass := Process.
    weakRefs := OrderedCollection new.
    classes := OrderedCollection new.
    processCount := 0.
    ctxIndex := (processClass allInstVarNames indexOf: 'ctx').
    stateIndex := (processClass allInstVarNames indexOf: 'state').
    "compteurs d'une exécution (octets alloués, travail du GC) : écrits à 0, sinon deux constructions
     de la même recette donnaient des images différentes (rythme du GC ; épique #203, étape 7)"
    counterIndexes := (#('allocated' 'gcWork') collect: [:n | processClass allInstVarNames indexOf: n]) reject: [:k | k = 0].
    next := ImageWriter base.
    roots := contract rootNames collect: [:name | | g |
      (contract isTransientRoot: name)
        ifTrue: [0]
        ifFalse: [
          g := lisp globalNamed: name.
          (g isNil or: [g value = 0]) ifTrue: [0] ifFalse: [Association key: name value: g object]]].
    roots do: [:r | r == 0 ifFalse: [self enqueue: r value]].
    "nil (la racine 0) est rangé : les champs nil ne sont plus envoyés à enqueue: (le plus courant)"
    self enqueue: nil.
    i := 1.
    [i <= order size] whileTrue: [self enqueueChildrenOf: (order at: i). i := i + 1]
  ]
  "enfants d'un objet : une méthode à part (appelée pour chaque objet, le JIT la compile ; une boucle
   écrite dans collect, appelée une fois, resterait interprétée)"
  enqueueChildrenOf: o [
    | c v ni n cv |
    c := raw primClassOf: o.
    self enqueue: c.
    c == WeakRef ifTrue: [weakRefs add: o].
    "classes (instances d'une métaclasse) et processus écrits : les méta-informations d'un snapshot
     se calculent sur eux, sans relire l'image (ImageLiveClasses)"
    (raw primClassOf: c) == Metaclass ifTrue: [classes add: o].
    c == processClass ifTrue: [processCount := processCount + 1].
    (raw primInstVarAt: formatIndex of: c) = 0 ifFalse: [^self].
    (o == excluded or: [c == Proxy]) ifTrue: [
      1 to: (self instSizeOf: o) do: [:k | self enqueue: (self field: k of: o)].
      1 to: (raw primBasicSizeOf: o) do: [:k | self enqueue: (raw primBasicAt: k of: o)].
      ^self].
    "champs nommés puis indexés en une boucle, sans envoi pour nil, un immédiat ou un objet déjà
     rangé : seul un objet neuf passe par enqueued:class:"
    ni := raw primInstSizeOf: o.
    n := ni + (raw primBasicSizeOf: o).
    1 to: n do: [:k |
      v := k <= ni ifTrue: [raw primInstVarAt: k of: o] ifFalse: [raw primBasicAt: k - ni of: o].
      v == nil ifFalse: [
        cv := raw primClassOf: v.
        (cv == SmallInteger or: [cv == SmallFloat64]) ifFalse: [
          (addresses add: v ifAbsent: next) ifTrue: [self enqueued: v class: cv]]]]
  ]
  "cellules des WeakRef écrites : paires (rang de la cellule, cible) ; une cible que l'image ne
   contient pas (tenue seulement par des WeakRef) est morte (0)"
  weakSection [
    | s cell target |
    s := WriteStream on: (String new: weakRefs size * 16).
    weakRefs do: [:w |
      cell := w instVarAt: 1.
      (cell isKindOf: SmallInteger) ifTrue: [
        target := WeakRef primGet: cell.
        ImageWords put: cell on: s.
        ImageWords put: (target isNil
          ifTrue: [0]
          ifFalse: [(self isImmediate: target) ifTrue: [self wordOf: target] ifFalse: [(self addressOf: target) ifNil: [0]]]) on: s]].
    ^s contents
  ]
  "classes écrites (instances d'une métaclasse), nombre de processus écrits"
  writtenClasses [ ^classes ]
  writtenProcessCount [ ^processCount ]
  "placement des objets écrits (oid et adresse de chacun, dans l'ordre des adresses) : le même que
   ImageLayout lit dans l'image écrite (bourrages compris), sans la relire"
  "(noté par l'écriture elle-même, qui parcourt les objets dans l'ordre des adresses)"
  writtenLayout [
    (woids notNil and: [wi = woids size and: [wa = next]]) ifFalse: [^ImageFormatError new signal: 'image: no layout written'].
    ^ImageLayout oids: woids addresses: waddrs end: wa
  ]
  isImmediate: x [ | c | c := raw primClassOf: x. ^c == SmallInteger or: [c == SmallFloat64] ]
  "adresse déjà donnée à x, ou nil"
  addressOf: x [ ^addresses at: x ]
  enqueue: x [
    | c |
    c := raw primClassOf: x.
    (c == SmallInteger or: [c == SmallFloat64]) ifTrue: [^self].
    "une seule recherche : rangé s'il est neuf (une erreur ensuite abandonne l'écriture entière)"
    (addresses add: x ifAbsent: next) ifFalse: [^self].
    self enqueued: x class: c
  ]
  "x vient d'être rangé dans la table (à l'adresse next) : refusé s'il ne peut pas être écrit, sinon
   mis dans l'ordre"
  enqueued: x class: c [
    (c == Proxy and: [(Proxy handlerOf: x) == DbStubHandler default])
      ifTrue: [^ImageFormatError new signal: 'image: a database stub cannot be written (close the database first)'].
    c == MembraneRef ifTrue: [^ImageFormatError new signal: 'image: a membrane reference cannot be written'].
    order add: x.
    next := next + 24 + (8 * (self wordsOf: x))
  ]
  "format de l'objet (0 pointeurs, 1 octets, 2 mots), d'après sa classe"
  "lu dans la classe à chaque fois : deux envois, moins qu'une table de hachage par classe"
  formatOf: x [ ^raw primInstVarAt: formatIndex of: (raw primClassOf: x) ]
  wordsOf: x [
    | f |
    f := self formatOf: x.
    f = 1 ifTrue: [^(raw primBasicSizeOf: x) + 7 // 8].
    f = 2 ifTrue: [^raw primBasicSizeOf: x].
    ^(self instSizeOf: x) + (raw primBasicSizeOf: x)
  ]
  "nombre d'octets (format 1), de mots (2) ou de champs (0) : la taille du méta"
  sizeOf: x [ | f | f := self formatOf: x. ^f = 0 ifTrue: [(self instSizeOf: x) + (raw primBasicSizeOf: x)] ifFalse: [raw primBasicSizeOf: x] ]
  childrenOf: x do: aBlock [
    | n |
    aBlock value: (raw primClassOf: x).
    (self formatOf: x) = 0 ifFalse: [^self].
    n := self instSizeOf: x.
    1 to: n do: [:i | aBlock value: (self field: i of: x)].
    1 to: (raw primBasicSizeOf: x) do: [:i | aBlock value: (raw primBasicAt: i of: x)]
  ]
  "champs nommés : ceux d'un mandataire (cible, gestionnaire, déballage) sans lui envoyer de message"
  instSizeOf: x [ ^raw primInstSizeOf: x ]
  "champ nommé i : le processus qui écrit est terminé, sans pile"
  field: i of: x [
    x == excluded ifTrue: [i = ctxIndex ifTrue: [^nil]. i = stateIndex ifTrue: [^5]].
    ((counterIndexes includes: i) and: [(raw primClassOf: x) == processClass]) ifTrue: [^0].
    "un mandataire : ses champs tels quels, sans message"
    (raw primClassOf: x) == Proxy ifTrue: [^Proxy field: i of: x].
    ^raw primInstVarAt: i of: x
  ]
  "--- mots"
  wordOf: v [
    | c |
    c := raw primClassOf: v.
    c == SmallInteger ifTrue: [^v >= 0 ifTrue: [v * 2 + 1] ifFalse: [ImageWords smallInteger: v]].
    c == SmallFloat64 ifTrue: [^ImageWords immediateFloat: (ImageWords bitsOf: v)].
    ^(addresses at: v) ifNil: [ImageFormatError new signal: 'image: the system changed during the snapshot (a ' , c name , ' appeared)']
  ]
  metaOf: x [ | c | c := raw primClassOf: x. ^self metaOf: x class: c format: (raw primInstVarAt: formatIndex of: c) ]
  metaOf: x class: c format: f [
    | m |
    m := (f = 0 ifTrue: [(self instSizeOf: x) + (raw primBasicSizeOf: x)] ifFalse: [raw primBasicSizeOf: x]) * 256 + f.
    (raw primIsReadOnly: x) ifTrue: [m := m + 8].
    "une classe (isClass) : instance d'une métaclasse ; lu sans message à l'objet (un mandataire ou un
     cœur sans superclasse répondrait pour lui-même)"
    (raw primClassOf: c) == Metaclass ifTrue: [m := m + 4].
    c == Context ifTrue: [m := m + 128].
    (c == CompiledMethod and: [x isVatCode]) ifTrue: [m := m + 128].
    ^m
  ]
  writeObjectsAtTopPriorityOn: aSink [
    | p old |
    p := self processor activeProcess.
    old := p priority.
    p priority: self processor highestPriority.
    [self writeObjectsOn: aSink] ensure: [p priority: old]
  ]
  writeObjectsOn: aSink [
    | b x |
    b := ImageWordBuffer on: aSink.
    nilWord := self wordOf: nil.
    "la table des adresses ne change plus : ses tableaux, lus en ligne pour chaque champ"
    tkeys := addresses keys. tvals := addresses values. tmask := addresses mask. thasher := addresses hasher.
    "placement écrit (writtenLayout) : oid et adresse de chaque objet, dans l'ordre"
    woids := Array new: (placed isNil ifTrue: [order size] ifFalse: [placed size + extra size]).
    waddrs := Array new: woids size.
    wi := 0. wa := ImageWriter base.
    placed isNil ifTrue: [order do: [:o | self write: o on: b]. ^b flush].
    1 to: placed size do: [:r |
      x := placed at: r.
      x isNil ifTrue: [self writeFiller: r on: b] ifFalse: [self write: x on: b]].
    extra do: [:o | self write: o on: b].
    b flush
  ]
  "--- placement comme dans une image parente : un objet de même oid et de même taille garde
   l'adresse qu'il avait, les autres vont à la fin ; la place d'un objet disparu devient un ByteArray
   de même taille (son oid s'il est mort, un oid neuf si l'objet a changé de taille), que plus rien
   ne désigne (rendu par la première collecte après l'import)"
  relayout [
    | top resized o i pv po pp ps |
    placed := Array new: layout size.
    resized := OrderedCollection new.
    extra := OrderedCollection new.
    top := 0.
    "la table des adresses a déjà tous les objets : ses tableaux ne changent plus"
    tkeys := addresses keys. tvals := addresses values. tmask := addresses mask. thasher := addresses hasher.
    "la taille d'un objet : l'écart entre son adresse provisoire (donnée au parcours, dans l'ordre) et
     celle du suivant ; chaque objet est donc placé au tour d'après, avec la case de la table trouvée
     à son tour"
    po := nil.
    1 to: order size do: [:k |
      o := order at: k.
      i := self slotOf: o.
      pv := tvals at: i + 1.
      po isNil ifFalse: [top := top max: (self place: po bytes: pv - pp slot: ps resized: resized)].
      po := o. pp := pv. ps := i].
    po isNil ifFalse: [top := top max: (self place: po bytes: next - pp slot: ps resized: resized)].
    next := layout end.
    extra do: [:o | addresses at: o put: next. next := next + 24 + (8 * (self wordsOf: o))].
    top := top max: layout maxOid.
    fresh := Dictionary new.
    resized do: [:i | top := top + 1. fresh at: i put: top]
  ]
  "case (0…) de l'objet o, qui est dans la table des adresses (relayout)"
  slotOf: o [
    | i |
    i := ((thasher identityHashOf: o) bitAnd: 1073741823) * 40503 bitAnd: tmask.
    [(tkeys at: i + 1) == o] whileFalse: [i := i + 1 bitAnd: tmask].
    ^i
  ]
  "place de l'objet o, de b octets, à la case i de la table des adresses (méthode appelée pour
   chacun : le JIT la compile) ; rend son oid"
  place: o bytes: b slot: i resized: resized [
    | h r |
    h := thasher identityHashOf: o.
    r := layout rankOfOid: h.
    (r notNil and: [(placed at: r) isNil and: [(layout bytesAt: r) = b]])
      ifTrue: [
        placed at: r put: o.
        tvals at: i + 1 put: (layout addressAt: r)]
      ifFalse: [
        r isNil ifFalse: [resized add: r].
        extra add: o].
    ^h
  ]
  writeFiller: r on: b [
    | n oid |
    n := (layout bytesAt: r) - 24.
    oid := fresh at: r ifAbsent: [layout oidAt: r].
    wi := wi + 1. woids at: wi put: oid. waddrs at: wi put: wa. wa := wa + 24 + n.
    b putWord: (self wordOf: ByteArray).
    b putWord: oid.
    b putWord: n * 256 + 1.
    1 to: n // 8 do: [:i | b putWord: 0]
  ]
  "classe et format lus une seule fois (un envoi coûte des centaines d'instructions de la VM)"
  write: x on: b [
    | f c v ni n buf p w cv i h |
    c := raw primClassOf: x.
    f := raw primInstVarAt: formatIndex of: c.
    h := addresses hashOf: x.
    wi := wi + 1. woids at: wi put: h. waddrs at: wi put: wa. wa := wa + 24 + (8 * (self wordsOf: x)).
    b putWord: (self wordOf: c).
    b putWord: h.
    b putWord: (self metaOf: x class: c format: f).
    f = 0 ifTrue: [
      "champs lus directement (sauf les processus et un mandataire : field:of:), nil en ligne"
      (x == excluded or: [c == Proxy or: [c == processClass]]) ifTrue: [
        1 to: (self instSizeOf: x) do: [:k | b putWord: (self wordOf: (self field: k of: x))].
        1 to: (raw primBasicSizeOf: x) do: [:k | b putWord: (self wordOf: (raw primBasicAt: k of: x))].
        ^self].
      "champs nommés puis indexés en une boucle ; le mot de chacun calculé en ligne (nil, petit entier,
       adresse lue dans la table) et rangé dans le tampon sans envoi (wordOf: et putWord: coûtaient
       deux envois de plus par mot) ; un objet absent de la table : l'erreur de wordOf:"
      ni := raw primInstSizeOf: x.
      n := ni + (raw primBasicSizeOf: x).
      buf := b buffer. p := b pos.
      1 to: n do: [:k |
        v := k <= ni ifTrue: [raw primInstVarAt: k of: x] ifFalse: [raw primBasicAt: k - ni of: x].
        v == nil
          ifTrue: [w := nilWord]
          ifFalse: [
            cv := raw primClassOf: v.
            cv == SmallInteger
              ifTrue: [w := v * 2 + 1]
              ifFalse: [
                cv == SmallFloat64
                  ifTrue: [w := self wordOf: v]
                  ifFalse: [
                    i := ((thasher identityHashOf: v) bitAnd: 1073741823) * 40503 bitAnd: tmask.
                    "(== et pas ~~ : une clé peut être un mandataire, à qui ~~ serait envoyé)"
                    [(w := tvals at: i + 1) notNil and: [((tkeys at: i + 1) == v) not]] whileTrue: [i := i + 1 bitAnd: tmask].
                    w isNil ifTrue: [w := self wordOf: v]]]].
        w < 0 ifTrue: [w := ImageWords two64 + w].
        p > 65528 ifTrue: [b pos: p. b flush. p := 0].
        buf word64At: p + 1 put: w.
        p := p + 8].
      b pos: p.
      ^self].
    f = 2 ifTrue: [
      c == BoxedFloat64
        ifTrue: [b putWord: (ImageWords bitsOf: x)]
        ifFalse: [1 to: x basicSize do: [:i | | w | w := x basicAt: i. b putWord: (w < 0 ifTrue: [ImageWords two64 + w] ifFalse: [w])]].
      ^self].
    b putBytesOf: x size: x basicSize
  ]
]

"Lecture hors ligne du graphe d'une image (ImageFile lue) : mots par adresse, objets dans l'ordre
 des adresses, miroirs"
Object subclass: ImageHeap [
  | image contract source start size base roots nilAddr trueAddr falseAddr metaclassAddr layouts addrs classAddrs mirrorRoots |
  ImageHeap class >> on: anImageFile [ ^self new setImage: anImageFile contract: anImageFile header contract ]
  "contrat déjà lu (le même texte que celui de l'en-tête : plusieurs images d'une même version)"
  ImageHeap class >> on: anImageFile contract: anImageContract [ ^self new setImage: anImageFile contract: anImageContract ]
  ImageHeap class >> read: aPath [ ^self on: (ImageFile read: aPath) ]
  setImage: anImageFile contract: anImageContract [
    | ext r |
    image := anImageFile.
    contract := anImageContract.
    contract isNil ifTrue: [^ImageFormatError new signal: 'image: no contract description'].
    "la disposition est décrite par le contrat de l'image : toute version jusqu'à celle du runtime se lit"
    (contract version between: 0 and: ImageContract current version) ifFalse: [^ImageFormatError new signal: 'image: unknown contract ' , contract version printString].
    source := image source ifNil: [ImageStringSource on: ''].
    ext := image extentOf: 'objects'.
    ext isNil ifTrue: [^ImageFormatError new signal: 'image: no objects section'].
    ext isString ifTrue: [source := ImageStringSource on: ext. ext := {0. ext size}].
    start := ext at: 1. size := ext at: 2.
    base := image header integerAt: 'base'.
    (base < 8 or: [base \\ 8 ~= 0]) ifTrue: [^ImageFormatError new signal: 'image: bad base address'].
    r := image section: 'roots'.
    (r isNil or: [r size ~= (contract rootNames size * 8)]) ifTrue: [^ImageFormatError new signal: 'image: bad roots section'].
    r := ImageBytes on: r.
    roots := Dictionary new.
    contract rootNames do: [:n | roots at: n put: r u64].
    nilAddr := self rootNamed: 'st-nil'.
    trueAddr := self rootNamed: 'st-true'.
    falseAddr := self rootNamed: 'st-false'.
    metaclassAddr := self rootNamed: 'cls-metaclass'.
    {nilAddr. trueAddr. falseAddr. metaclassAddr} do: [:a | self checkObject: a].
    layouts := Dictionary new
  ]
  image [ ^image ]
  contract [ ^contract ]
  base [ ^base ]
  limit [ ^base + size ]
  "mot d'une racine (0 : vide)"
  rootNamed: aName [ ^roots at: aName ifAbsent: [^ImageFormatError new signal: 'image: no root ' , aName] ]
  "--- mots et en-têtes"
  isAddress: w [ ^(w bitAnd: 7) = 0 and: [w >= base and: [w + 24 <= self limit]] ]
  checkObject: a [
    (self isAddress: a) ifFalse: [^ImageFormatError new signal: 'image: bad object address ' , a printString].
    a + 24 + (8 * (self slotWordsAt: a)) > self limit ifTrue: [^ImageFormatError new signal: 'image: object past the end at ' , a printString].
    ^a
  ]
  wordAt: a [
    ((a bitAnd: 7) = 0 and: [a >= base and: [a + 8 <= (base + size)]]) ifFalse: [^ImageFormatError new signal: 'image: bad address ' , a printString].
    ^source wordAt: start + a - base
  ]
  classAddressAt: a [ ^self wordAt: a ]
  oidAt: a [ ^self wordAt: a + 8 ]
  metaAt: a [ ^self wordAt: a + 16 ]
  formatAt: a [ ^(self metaAt: a) \\ 4 ]
  sizeAt: a [ ^(self metaAt: a) // 256 ]
  "mots des champs (octets arrondis pour le format 1)"
  slotWordsAt: a [ | m | m := self metaAt: a. ^m \\ 4 = 1 ifTrue: [m // 256 + 7 // 8] ifFalse: [m // 256] ]
  slotWordAt: a index: i [ ^self wordAt: a + 16 + (8 * i) ]
  "octets d'un objet de format 1"
  bytesAt: a [
    | n |
    self checkObject: a.
    n := self sizeAt: a.
    ^source bytesAt: start + a - base + 24 size: n
  ]
  "n octets de la section à partir de l'adresse a (en-tête compris)"
  bytesFrom: a size: n [
    (a < base or: [n < 0 or: [a + n > self limit]]) ifTrue: [^ImageFormatError new signal: 'image: bad range at ' , a printString].
    ^source bytesAt: start + a - base size: n
  ]
  "taille de la section des objets, en octets"
  byteSize [ ^size ]
  "cellules des WeakRef : paires #(rang mot) de la section weak (absente : aucune)"
  weakPairs [
    | w r |
    w := image section: 'weak'.
    w isNil ifTrue: [^#()].
    w size \\ 16 = 0 ifFalse: [^ImageFormatError new signal: 'image: bad weak section'].
    r := ImageBytes on: w.
    ^(1 to: w size // 16) collect: [:i | {r u64. r u64}]
  ]
  "adresse suivante dans l'ordre du fichier"
  after: a [ ^a + 24 + (8 * (self slotWordsAt: a)) ]
  "index des objets, fait une fois : adresses dans l'ordre et adresse de la classe de chacun"
  "un objet de l'index : méthode à part (appelée pour chaque objet, le JIT la compile) ; le méta lu
   une fois (checkObject: et after: le relisent chacun) ; rend l'adresse suivante"
  index: a limit: lim into: as and: cs [
    | m n |
    ((a bitAnd: 7) = 0 and: [a + 24 <= lim]) ifFalse: [^ImageFormatError new signal: 'image: bad object address ' , a printString].
    m := self metaAt: a.
    n := m \\ 4 = 1 ifTrue: [m // 256 + 7 // 8] ifFalse: [m // 256].
    a + 24 + (8 * n) > lim ifTrue: [^ImageFormatError new signal: 'image: object past the end at ' , a printString].
    as add: a. cs add: (self classAddressAt: a).
    ^a + 24 + (8 * n)
  ]
  index [
    | a as cs lim |
    addrs isNil ifFalse: [^self].
    as := OrderedCollection new: 65536. cs := OrderedCollection new: 65536.
    a := base. lim := self limit.
    [a < lim] whileTrue: [a := self index: a limit: lim into: as and: cs].
    addrs := as asArray. classAddrs := cs asArray
  ]
  objectAddressesDo: aBlock [ self index. addrs do: aBlock ]
  objectCount [ self index. ^addrs size ]
  "rang d'un objet dans l'index (recherche par dichotomie), 0 s'il n'y a pas d'objet à cette adresse"
  rankOf: a [
    | lo hi m x |
    self index.
    lo := 1. hi := addrs size.
    [lo <= hi] whileTrue: [
      m := lo + hi // 2. x := addrs at: m.
      x = a ifTrue: [^m].
      x < a ifTrue: [lo := m + 1] ifFalse: [hi := m - 1]].
    ^0
  ]
  "adresse de la classe de l'objet de rang i"
  classAddressOfRank: i [ ^classAddrs at: i ]
  "--- valeurs"
  valueOf: w [
    (ImageWords isSmallInteger: w) ifTrue: [^ImageWords smallIntegerValue: w].
    (ImageWords isFloat: w) ifTrue: [^ImageWords floatOfImmediate: w].
    (w bitAnd: 7) = 0 ifFalse: [^ImageFormatError new signal: 'image: bad word ' , w printString].
    w = nilAddr ifTrue: [^nil].
    w = trueAddr ifTrue: [^true].
    w = falseAddr ifTrue: [^false].
    ^self mirrorAt: w
  ]
  isClassAt: a [ | c | c := self classAddressAt: a. ^(self isAddress: c) and: [c = metaclassAddr or: [(self classAddressAt: c) = metaclassAddr]] ]
  isMetaclassAt: a [ ^(self classAddressAt: a) = metaclassAddr ]
  mirrorAt: a [
    | c |
    self checkObject: a.
    (self isClassAt: a) ifTrue: [^ImageClassMirror heap: self address: a].
    c := self classAddressAt: a.
    c = (self mirrorRoot: 1) ifTrue: [^ImageMethodMirror heap: self address: a].
    c = (self mirrorRoot: 2) ifTrue: [^ImageContextMirror heap: self address: a].
    c = (self mirrorRoot: 3) ifTrue: [^ImageProcessMirror heap: self address: a].
    ^ImageObjectMirror heap: self address: a
  ]
  "racines des classes à miroir propre, cherchées une fois par leur nom (pas à chaque miroir) ; une
   absente : l'erreur de rootNamed:"
  mirrorRoot: k [
    | names r |
    names := #('cls-method' 'cls-context' 'cls-process').
    mirrorRoots isNil ifTrue: [mirrorRoots := names collect: [:n | roots at: n ifAbsent: [nil]]].
    r := mirrorRoots at: k.
    ^r ifNil: [self rootNamed: (names at: k)]
  ]
  "rang (1…) du champ nommé dans les instances d'une classe du contrat"
  indexOf: aField in: aClassName [
    | l i |
    l := layouts at: aClassName ifAbsent: [layouts at: aClassName put: (contract layoutOf: aClassName)].
    l isNil ifTrue: [^ImageFormatError new signal: 'image: no layout for ' , aClassName].
    i := (l at: 3) indexOf: aField.
    i = 0 ifTrue: [^ImageFormatError new signal: 'image: no field ' , aField , ' in ' , aClassName].
    ^i
  ]
  "--- classes et instances"
  "classes (pas les métaclasses) : objets dont la classe est une métaclasse"
  classes [
    | r metas |
    self index.
    "adresses des métaclasses dans une table (une recherche par objet, pas une dichotomie)"
    metas := ImageAddressTable new.
    1 to: addrs size do: [:i | (classAddrs at: i) = metaclassAddr ifTrue: [metas add: (addrs at: i) ifAbsent: true]].
    r := OrderedCollection new.
    1 to: addrs size do: [:i |
      (metas at: (classAddrs at: i)) isNil ifFalse: [r add: (ImageClassMirror heap: self address: (addrs at: i))]].
    ^r
  ]
  classNamed: aString [ ^self classes detect: [:c | c name = aString] ifNone: [nil] ]
  instanceCountOf: aClassMirror [
    | n c |
    self index.
    n := 0. c := aClassMirror address.
    classAddrs do: [:x | x = c ifTrue: [n := n + 1]].
    ^n
  ]
  instancesOf: aClassMirror [
    | r c |
    self index.
    r := OrderedCollection new. c := aClassMirror address.
    1 to: addrs size do: [:i | (classAddrs at: i) = c ifTrue: [r add: (self mirrorAt: (addrs at: i))]].
    ^r
  ]
  "processus de l'image (le processus qui l'a écrite y est terminé)"
  processes [ ^self instancesOf: (self mirrorAt: (self rootNamed: 'cls-process')) ]
  printOn: aStream [ aStream nextPutAll: 'ImageHeap('; print: size; nextPutAll: ' bytes)' ]
]

"Miroir d'un objet d'une image : rien n'est un objet de l'hôte (sauf immédiats, nil, true, false)"
Object subclass: ImageObjectMirror [
  | heap address meta |
  ImageObjectMirror class >> heap: aHeap address: a [ ^self new setHeap: aHeap address: a ]
  setHeap: aHeap address: a [ heap := aHeap. address := a ]
  heap [ ^heap ]
  address [ ^address ]
  classMirror [ ^heap mirrorAt: (heap classAddressAt: address) ]
  className [ ^self classMirror name ]
  oid [ ^heap oidAt: address ]
  "méta lu une fois (le tas lu ne change pas) : chaque champ lu le demande"
  meta [ ^meta ifNil: [meta := heap metaAt: address] ]
  format [ ^self meta \\ 4 ]
  "champs (format 0), mots (2) ou octets (1)"
  size [ ^self meta // 256 ]
  isFrozen [ ^(self meta // 8) odd ]
  isBytes [ ^self format = 1 ]
  "champ i (à partir de 1), décodé"
  at: i [
    | m f |
    m := self meta. f := m \\ 4.
    (f = 1 or: [i < 1 or: [i > (m // 256)]]) ifTrue: [^ImageFormatError new signal: 'image: bad field index ' , i printString].
    ^f = 2 ifTrue: [heap slotWordAt: address index: i] ifFalse: [heap valueOf: (heap slotWordAt: address index: i)]
  ]
  wordAt: i [ ^heap slotWordAt: address index: i ]
  bytes [ self isBytes ifFalse: [^ImageFormatError new signal: 'image: not a bytes object']. ^heap bytesAt: address ]
  "texte d'une chaîne ou d'un symbole de l'image"
  asString [ ^self bytes ]
  = other [ ^other class == self class and: [other heap == heap and: [other address = address]] ]
  hash [ ^address hash ]
  printOn: aStream [ aStream nextPutAll: 'a mirror on a '; nextPutAll: self className; nextPutAll: ' @'; print: address ]
]

ImageObjectMirror subclass: ImageClassMirror [
  field: aName [ ^self at: (heap contract classField: aName) + 1 ]
  isMeta [ ^heap isMetaclassAt: address ]
  "nom (le nom d'une métaclasse : celui de sa classe suivi de ' class')"
  name [
    | n |
    self isMeta ifTrue: [
      n := self field: 'this'.
      "image forgée : la classe d'une métaclasse doit être une classe (pas de récursion sans fin)"
      ^((n isKindOf: ImageClassMirror) and: [n isMeta not]) ifTrue: [n name , ' class'] ifFalse: ['? class']].
    n := self field: 'name'.
    ^n isNil ifTrue: ['?'] ifFalse: [n asString]
  ]
  superclass [ ^self field: 'superclass' ]
  instanceFormat [ ^self field: 'format' ]
  instanceFixed [ ^self field: 'fixed' ]
  instVarNames [ | a | a := self field: 'ivars'. ^a isNil ifTrue: [#()] ifFalse: [(1 to: a size) collect: [:i | (a at: i) asString]] ]
  "classe de la métaclasse (classe désignée par une métaclasse)"
  metaclass [ ^self classMirror ]
  "Associations sélecteur (texte) → miroir de méthode"
  methodPairs [
    | d r s |
    d := self field: 'methods'.
    r := OrderedCollection new.
    d isNil ifTrue: [^r].
    1 to: d size by: 2 do: [:i |
      s := d at: i.
      s isNil ifFalse: [r add: (Association key: s asString value: (d at: i + 1))]].
    ^r
  ]
  selectors [ ^(self methodPairs collect: [:a | a key]) asArray sort ]
  methodAt: aSelector [ ^(self methodPairs detect: [:a | a key = aSelector] ifNone: [^nil]) value ]
  printOn: aStream [ aStream nextPutAll: 'image class '; nextPutAll: self name ]
]

ImageObjectMirror subclass: ImageMethodMirror [
  field: aName [ ^self at: (heap indexOf: aName in: 'CompiledMethod') ]
  selector [ | s | s := self field: 'selector'. ^s isNil ifTrue: [nil] ifFalse: [s asString] ]
  methodClass [ ^self field: 'methodClass' ]
  numArgs [ ^self field: 'numArgs' ]
  numTemps [ ^self field: 'numTemps' ]
  primitive [ ^self field: 'primitive' ]
  literals [ | a | a := self field: 'literals'. ^a isNil ifTrue: [#()] ifFalse: [(1 to: a size) collect: [:i | a at: i]] ]
  bytecodes [ ^(self field: 'bytecodes') bytes ]
  source [ | s | s := self field: 'source'. ^((s isKindOf: ImageObjectMirror) and: [s isBytes]) ifTrue: [s asString] ifFalse: [nil] ]
  printOn: aStream [
    | c |
    c := self methodClass.
    aStream nextPutAll: (c isNil ifTrue: ['?'] ifFalse: [c name]); nextPutAll: '>>'; nextPutAll: (self selector ifNil: ['?'])
  ]
]

ImageObjectMirror subclass: ImageContextMirror [
  field: aName [ ^self at: (heap indexOf: aName in: 'Context') ]
  sender [ ^self field: 'sender' ]
  method [ ^self field: 'method' ]
  pc [ ^self field: 'pc' ]
  printOn: aStream [ aStream nextPutAll: 'image context '; print: self method ]
]

ImageObjectMirror subclass: ImageProcessMirror [
  field: aName [ ^self at: (heap indexOf: aName in: 'Process') ]
  priority [ ^self field: 'priority' ]
  state [ ^self field: 'state' ]
  isTerminated [ ^self state = 5 ]
  name [ | n | n := self field: 'name'. ^(n isKindOf: ImageObjectMirror) ifTrue: [n asString] ifFalse: [n] ]
  "contexte suspendu, puis ses appelants"
  contexts [
    | r c |
    r := OrderedCollection new.
    c := self field: 'ctx'.
    [c isNil or: [r size > 10000]] whileFalse: [r add: c. c := c sender].
    ^r
  ]
  printOn: aStream [ aStream nextPutAll: 'image process '; print: self name; nextPutAll: ' priority '; print: self priority; nextPutAll: ' state '; print: self state ]
]

"Commandes d'inspection d'une image, sans l'exécuter (textes)"
Object subclass: ImageInspector [
  | heap |
  ImageInspector class >> on: anImageFile [ ^self new setHeap: (ImageHeap on: anImageFile) ]
  ImageInspector class >> read: aPath [ ^self on: (ImageFile read: aPath) ]
  setHeap: aHeap [ heap := aHeap ]
  heap [ ^heap ]
  classNames [ ^(heap classes collect: [:c | c name]) asArray sort ]
  instanceCountOf: aClassName [ | c | c := heap classNamed: aClassName. ^c isNil ifTrue: [0] ifFalse: [heap instanceCountOf: c] ]
  processes [ ^heap processes reject: [:p | p isTerminated] ]
  "source d'une méthode, 'Classe>>sélecteur' ou 'Classe class>>sélecteur'"
  methodSource: aString [
    | i cn sel c m |
    i := aString indexOfSubstring: '>>'.
    i = 0 ifTrue: [^nil].
    cn := aString copyFrom: 1 to: i - 1.
    sel := aString copyFrom: i + 2 to: aString size.
    (cn endsWith: ' class')
      ifTrue: [c := heap classNamed: (cn copyFrom: 1 to: cn size - 6). c isNil ifFalse: [c := c metaclass]]
      ifFalse: [c := heap classNamed: cn].
    c isNil ifTrue: [^nil].
    m := c methodAt: sel.
    ^m isNil ifTrue: [nil] ifFalse: [m source]
  ]
  "résumé : en-tête, objets, classes, processus"
  report [
    | s |
    s := WriteStream on: String new.
    heap image header fields do: [:a | (a key = ImageHeader contractTextKey or: [a key = 'objects']) ifFalse: [s nextPutAll: a key; nextPutAll: ': '; nextPutAll: a value; nl]].
    s nextPutAll: 'objects: '; print: heap objectCount; nl.
    s nextPutAll: 'classes: '; print: heap classes size; nl.
    self processes do: [:p | s nextPutAll: 'process: '; print: p name; nextPutAll: ' priority '; print: p priority; nextPutAll: ' state '; print: p state; nl].
    ^s contents
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association BoxedFloat64 ByteArray CompiledMethod Context DbStubHandler Dictionary
  Float ImageBytes ImageContract ImageFile ImageFormatError ImageHeader ImageLayout
  ImageSectionWriter ImageSnapshotStore ImageStringSource LispEnvironment LiveObjectMirror
  MembraneRef Metaclass Object Optimizer OrderedCollection Process Processor Proxy ProxyHandler
  SmallFloat64 SmallInteger String WeakRef WriteStream"
