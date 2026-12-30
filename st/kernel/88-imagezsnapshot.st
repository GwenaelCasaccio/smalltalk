"Migration des images préservées, étape 9 (épique #70, ticket #80) : snapshots et versions du
 contenu, en Smalltalk.

 Un magasin (ImageSnapshotStore, un répertoire) garde des snapshots immuables rangés en arbre :
 - pages/xx/HASH : pages de 4 Kio de l'image, rangées une fois sous leur SHA-256 (adressage par
   contenu), et blobs (index des pages d'un snapshot, empreintes de ses classes) rangés de même ;
 - snapshots/ID : manifeste texte d'un snapshot (filiation, nom, description, date, session,
   méta-informations lues sans démarrer l'image, somme de l'image, hash de son index et de ses
   classes) ; ID = début du SHA-256 du manifeste ;
 - tags/NOM : étiquette mobile vers un snapshot ;
 - work/ : fichiers de passage (export pour l'import, migration), retirés après usage.

 L'image est coupée en morceaux aux limites de ses sections (la section des objets commence toujours
 une page), chaque morceau en pages de 4 Kio. Deux snapshots proches partagent la plupart de leurs
 pages parce que le système vivant est écrit en plaçant ses objets comme dans le snapshot parent
 (ImageWriter snapshotTo:like:, ImageLayout) ; une migration (ImageEditor) garde ses objets en place.
 Revenir à un snapshot (open) ne le change pas : le snapshot suivant du système en est un enfant."

"place des objets d'une image : oid et adresse de chacun, dans l'ordre ; table oid -> rang
 (adressage ouvert, un seul tableau : le système entier a plus de 200 000 objets)"
Object subclass: ImageLayout [
  | oids addrs end maxOid table mask src pos n count i chunk cbase |
  "section des objets [pos, pos + n) d'une source (ImageSource), count objets annoncés"
  ImageLayout class >> of: aSource at: pos size: n count: count [ ^self new scan: aSource at: pos size: n count: count ]
  "placement donné (ImageWriter>>writtenLayout)"
  ImageLayout class >> oids: anArray addresses: addrArray end: e [ ^self new setOids: anArray addresses: addrArray end: e ]
  setOids: anArray addresses: addrArray end: e [
    oids := anArray. addrs := addrArray. end := e.
    maxOid := 0.
    oids do: [:o | maxOid := maxOid max: o].
    self buildTable
  ]
  "les en-têtes sont lus dans des blocs d'1 Mio de la section (une lecture de la source par bloc, pas
   par mot : la source d'un magasin cherche morceau et page à chaque lecture)"
  scan: aSource at: aPos size: aSize count: aCount [
    | a |
    src := aSource. pos := aPos. n := aSize. count := aCount.
    (count isInteger and: [count >= 0 and: [count <= (n // 24)]]) ifFalse: [^ImageFormatError new signal: 'image: bad object count in the layout'].
    oids := Array new: count. addrs := Array new: count.
    a := 0. i := 0. maxOid := 0. cbase := 0. chunk := ''.
    [a < n] whileTrue: [a := self scanObjectAt: a].
    i = count ifFalse: [^ImageFormatError new signal: 'image: objects do not match the layout'].
    end := ImageWriter base + a.
    src := nil. chunk := nil.
    self buildTable
  ]
  "un objet (méthode appelée pour chacun : le JIT la compile ; une boucle écrite dans scan:, appelée
   une fois, resterait interprétée) ; rend la position de l'objet suivant"
  scanObjectAt: a [
    | m k w off |
    (a + 24 > n or: [i >= count]) ifTrue: [^ImageFormatError new signal: 'image: objects do not match the layout'].
    a + 24 > (cbase + chunk size) ifTrue: [
      cbase := a.
      chunk := src bytesAt: pos + a size: (1048576 min: n - a).
      chunk size < 24 ifTrue: [^ImageFormatError new signal: 'image: truncated object in the layout']].
    off := a - cbase.
    m := chunk word64At: off + 17.
    k := m // 256.
    w := 24 + (8 * (m \\ 4 = 1 ifTrue: [k + 7 // 8] ifFalse: [k])).
    a + w > n ifTrue: [^ImageFormatError new signal: 'image: truncated object in the layout'].
    i := i + 1.
    oids at: i put: (chunk word64At: off + 9). addrs at: i put: ImageWriter base + a.
    maxOid := maxOid max: (oids at: i).
    ^a + w
  ]
  buildTable [
    | cap h |
    "open addressing filled to at most three quarters: a twice-as-big table (load under a half) was one
     8 MB array for a 300,000-object system, the largest block a snapshot asks of a full heap"
    cap := 16.
    [cap * 3 < (oids size * 4)] whileTrue: [cap := cap * 2].
    table := Array new: cap.
    mask := cap - 1.
    1 to: oids size do: [:r | self insert: r]
  ]
  insert: r [
    | h |
    h := (oids at: r) * 40503 bitAnd: mask.
    [(table at: h + 1) isNil] whileFalse: [h := h + 1 bitAnd: mask].
    table at: h + 1 put: r
  ]
  "rang de l'objet d'oid donné, nil s'il n'y est pas"
  rankOfOid: oid [
    | h r |
    h := oid * 40503 bitAnd: mask.
    [(r := table at: h + 1) isNil] whileFalse: [
      (oids at: r) = oid ifTrue: [^r].
      h := h + 1 bitAnd: mask].
    ^nil
  ]
  size [ ^oids size ]
  oidAt: i [ ^oids at: i ]
  addressAt: i [ ^addrs at: i ]
  bytesAt: i [ ^(i = addrs size ifTrue: [end] ifFalse: [addrs at: i + 1]) - (addrs at: i) ]
  end [ ^end ]
  maxOid [ ^maxOid ]
]

"octets d'une image rangée dans un magasin : morceaux #(longueur hashes) bout à bout"
ImageSource subclass: ImageStoreSource [
  | store pieces starts size cache tail |
  "les morceaux, puis la somme de l'image (32 octets, à la fin du fichier)"
  ImageStoreSource class >> store: aStore pieces: anArray digest: aString [ ^self new setStore: aStore pieces: anArray tail: aString ]
  setStore: aStore pieces: anArray tail: aString [
    | p |
    store := aStore. pieces := anArray. cache := Dictionary new. tail := aString.
    starts := Array new: pieces size.
    p := 0.
    1 to: pieces size do: [:i | starts at: i put: p. p := p + ((pieces at: i) at: 1)].
    size := p
  ]
  "taille sans la somme (les morceaux)"
  bodySize [ ^size ]
  size [ ^size + tail size ]
  pieces [ ^pieces ]
  "position du morceau i dans l'image"
  startOf: i [ ^starts at: i ]
  page: h [
    ^cache at: h ifAbsent: [
      cache size >= 64 ifTrue: [cache := Dictionary new].
      cache at: h put: (store validPageAt: h)]
  ]
  "les octets sont copiés de chaque page (4096 octets : ImageSnapshotStore pageSize) dans le résultat,
   sans flot ni copie intermédiaire"
  bytesAt: pos size: n [
    | s p e i off k take pg o d |
    p := pos max: 0. e := pos + n min: size.
    pos + n > size ifTrue: [
      e <= p ifTrue: [e := p].
      ^(self bytesAt: p size: e - p) , (tail copyFrom: ((pos max: size) - size + 1) to: (pos + n - size min: tail size))].
    s := String new: (e - p max: 0).
    d := 0.
    i := 1.
    [p < e] whileTrue: [
      [i < pieces size and: [(starts at: i + 1) <= p]] whileTrue: [i := i + 1].
      off := p - (starts at: i).
      k := off // 4096.
      o := off \\ 4096.
      pg := self page: (((pieces at: i) at: 2) at: k + 1).
      take := (pg size - o) min: e - p.
      take <= 0 ifTrue: [^ImageFormatError new signal: 'image: short page in the store'].
      s primReplaceFrom: d + 1 to: d + take with: pg startingAt: o + 1.
      d := d + take.
      p := p + take].
    ^s
  ]
  wordAt: pos [
    | i off k pg o |
    pos + 8 > size ifTrue: [^super wordAt: pos].
    i := 1.
    [i < pieces size and: [(starts at: i + 1) <= pos]] whileTrue: [i := i + 1].
    off := pos - (starts at: i).
    k := off // ImageSnapshotStore pageSize.
    o := off \\ ImageSnapshotStore pageSize.
    (o + 8 <= ImageSnapshotStore pageSize and: [k < ((pieces at: i) at: 2) size]) ifFalse: [^super wordAt: pos].
    pg := self page: (((pieces at: i) at: 2) at: k + 1).
    o + 8 <= pg size ifFalse: [^super wordAt: pos].
    ^ImageWords wordIn: pg at: o + 1
  ]
  "écrit les octets dans un puits (ImageSink), page par page"
  writeOn: aSink [
    pieces do: [:pc | (pc at: 2) do: [:h | aSink nextPutAll: (store validPageAt: h)]]
  ]
]

"manifeste d'un snapshot : texte canonique, ID = 16 premiers chiffres de son SHA-256"
Object subclass: ImageSnapshot [
  | parent name description date session digest index classes size meta id |
  ImageSnapshot class >> magicLine [ ^'stsnapshot 1' ]
  ImageSnapshot class >> new [ ^self basicNew setMeta ]
  setMeta [ meta := OrderedCollection new. name := ''. description := '' ]
  "--- texte : une ligne par champ, valeurs échappées (\\ \n \r)"
  ImageSnapshot class >> escape: aString [
    | s |
    s := WriteStream on: (String new: aString size).
    aString do: [:c |
      c = $\ ifTrue: [s nextPutAll: '\\'] ifFalse: [
      c value = 10 ifTrue: [s nextPutAll: '\n'] ifFalse: [
      c value = 13 ifTrue: [s nextPutAll: '\r'] ifFalse: [s nextPut: c]]]].
    ^s contents
  ]
  ImageSnapshot class >> unescape: aString [
    | s i c |
    s := WriteStream on: (String new: aString size).
    i := 1.
    [i <= aString size] whileTrue: [
      c := aString at: i.
      c = $\
        ifTrue: [
          i = aString size ifTrue: [^ImageFormatError new signal: 'snapshot: bad escape'].
          i := i + 1.
          c := aString at: i.
          c = $\ ifTrue: [s nextPut: $\] ifFalse: [
          c = $n ifTrue: [s nextPut: (Character value: 10)] ifFalse: [
          c = $r ifTrue: [s nextPut: (Character value: 13)] ifFalse: [^ImageFormatError new signal: 'snapshot: bad escape']]]]
        ifFalse: [s nextPut: c].
      i := i + 1].
    ^s contents
  ]
  "chiffres minuscules lus par basicAt: dans une boucle en ligne (une page d'un snapshot du système
   en vérifie des milliers : un bloc et deux envois par caractère coûtaient des dizaines de secondes)"
  ImageSnapshot class >> isHex: aString size: n [
    | b |
    (aString isString and: [aString size = n]) ifFalse: [^false].
    1 to: n do: [:i |
      b := aString basicAt: i.
      ((b >= 48 and: [b <= 57]) or: [b >= 97 and: [b <= 102]]) ifFalse: [^false]].
    ^true
  ]
  ImageSnapshot class >> isId: aString [ ^self isHex: aString size: 16 ]
  ImageSnapshot class >> isHash: aString [ ^self isHex: aString size: 64 ]
  "manifeste lu (texte non fiable) ; anId : nom du fichier, vérifié contre le contenu (nil : non vérifié)"
  ImageSnapshot class >> fromText: aString id: anId [
    | lines r |
    lines := aString splitLines.
    (lines isEmpty or: [lines first ~= self magicLine]) ifTrue: [^ImageFormatError new signal: 'snapshot: not a snapshot manifest'].
    r := self new.
    (lines copyFrom: 2 to: lines size) do: [:l | l isEmpty ifFalse: [r readLine: l]].
    r check.
    (anId notNil and: [r id ~= anId]) ifTrue: [^ImageFormatError new signal: 'snapshot: manifest ' , anId , ' does not match its contents'].
    ^r
  ]
  readLine: l [
    | sp k v sp2 |
    sp := l indexOf: $ .
    sp = 0 ifTrue: [^ImageFormatError new signal: 'snapshot: bad line'].
    k := l copyFrom: 1 to: sp - 1.
    v := l copyFrom: sp + 1 to: l size.
    k = 'meta' ifTrue: [
      sp2 := v indexOf: $ .
      sp2 < 2 ifTrue: [^ImageFormatError new signal: 'snapshot: bad meta line'].
      ^meta add: (Association key: (v copyFrom: 1 to: sp2 - 1) value: (self class unescape: (v copyFrom: sp2 + 1 to: v size)))].
    k = 'parent' ifTrue: [^parent := v = '-' ifTrue: [nil] ifFalse: [v]].
    k = 'name' ifTrue: [^name := self class unescape: v].
    k = 'description' ifTrue: [^description := self class unescape: v].
    k = 'date' ifTrue: [^date := v = '-' ifTrue: [nil] ifFalse: [self integer: v]].
    k = 'session' ifTrue: [^session := v = '-' ifTrue: [nil] ifFalse: [self class unescape: v]].
    k = 'digest' ifTrue: [^digest := v].
    k = 'index' ifTrue: [^index := v].
    k = 'classes' ifTrue: [^classes := v = '-' ifTrue: [nil] ifFalse: [v]].
    k = 'size' ifTrue: [^size := self integer: v].
    ^ImageFormatError new signal: 'snapshot: unknown field ' , k
  ]
  integer: v [
    (v notEmpty and: [v size < 19 and: [v allSatisfy: [:c | c isDigit]]]) ifFalse: [^ImageFormatError new signal: 'snapshot: bad number'].
    ^Integer readFrom: v radix: 10
  ]
  check [
    (digest notNil and: [ImageSnapshot isHash: digest]) ifFalse: [^ImageFormatError new signal: 'snapshot: bad digest'].
    (index notNil and: [ImageSnapshot isHash: index]) ifFalse: [^ImageFormatError new signal: 'snapshot: bad index'].
    (classes isNil or: [ImageSnapshot isHash: classes]) ifFalse: [^ImageFormatError new signal: 'snapshot: bad classes'].
    (parent isNil or: [ImageSnapshot isId: parent]) ifFalse: [^ImageFormatError new signal: 'snapshot: bad parent'].
    size isNil ifTrue: [^ImageFormatError new signal: 'snapshot: no size'].
    meta do: [:a | (a key allSatisfy: [:c | c > $  and: [c value < 127]]) ifFalse: [^ImageFormatError new signal: 'snapshot: bad meta key']]
  ]
  text [
    | s |
    s := WriteStream on: (String new: 1024).
    s nextPutAll: ImageSnapshot magicLine; nl.
    s nextPutAll: 'parent '; nextPutAll: (parent ifNil: ['-']); nl.
    s nextPutAll: 'name '; nextPutAll: (ImageSnapshot escape: name); nl.
    s nextPutAll: 'description '; nextPutAll: (ImageSnapshot escape: description); nl.
    s nextPutAll: 'date '; nextPutAll: (date ifNil: ['-'] ifNotNil: [:d | d printString]); nl.
    s nextPutAll: 'session '; nextPutAll: (session ifNil: ['-'] ifNotNil: [:x | ImageSnapshot escape: x]); nl.
    s nextPutAll: 'digest '; nextPutAll: digest; nl.
    s nextPutAll: 'index '; nextPutAll: index; nl.
    s nextPutAll: 'classes '; nextPutAll: (classes ifNil: ['-']); nl.
    s nextPutAll: 'size '; print: size; nl.
    meta do: [:a | s nextPutAll: 'meta '; nextPutAll: a key; space; nextPutAll: (ImageSnapshot escape: a value); nl].
    ^s contents
  ]
  id [ ^id ifNil: [id := (Sha256 hexDigestOf: self text) copyFrom: 1 to: 16] ]
  "--- champs (fixés avant que l'ID soit demandé)"
  parent [ ^parent ]
  parent: anId [ parent := anId. id := nil ]
  name [ ^name ]
  name: aString [ name := aString. id := nil ]
  description [ ^description ]
  description: aString [ description := aString. id := nil ]
  date [ ^date ]
  date: n [ date := n. id := nil ]
  session [ ^session ]
  session: aString [ session := aString. id := nil ]
  digest [ ^digest ]
  digest: aHex [ digest := aHex. id := nil ]
  index [ ^index ]
  index: aHash [ index := aHash. id := nil ]
  classes [ ^classes ]
  classes: aHash [ classes := aHash. id := nil ]
  size [ ^size ]
  size: n [ size := n. id := nil ]
  meta [ ^meta ]
  metaAt: aKey [ ^(meta detect: [:a | a key = aKey] ifNone: [^nil]) value ]
  metaAt: aKey put: aString [ meta add: (Association key: aKey value: aString). id := nil ]
  dateString [
    | m |
    date isNil ifTrue: [^'-'].
    m := date \\ 86400 // 60.
    ^(Date fromDays: date // 86400) isoString , ' ' , (m // 60 printPaddedWith: $0 to: 2) , ':' , (m \\ 60 printPaddedWith: $0 to: 2)
  ]
  printOn: aStream [ aStream nextPutAll: 'snapshot '; nextPutAll: self id ]
]

"le magasin des snapshots (un répertoire, voir le commentaire du fichier)"
"Empreintes des classes calculées sur les classes vivantes (celles qu'un ImageWriter vient d'écrire) :
 le même texte que ImageSnapshotStore>>classesTextOf: sur l'image écrite, lu champ par champ comme les
 miroirs le lisent (ImageClassMirror, ImageMethodMirror), sans message aux objets lus"
Object subclass: ImageLiveClasses [
  | store raw formatIndex nameIndex superIndex ivarsIndex methodsIndex thisIndex sourceIndex bytecodesIndex |
  ImageLiveClasses class >> store: aStore [ ^self new setStore: aStore ]
  setStore: aStore [
    | c l |
    store := aStore.
    raw := LiveObjectMirror on: nil.
    c := ImageContract current.
    formatIndex := (c classField: 'format') + 1.
    nameIndex := (c classField: 'name') + 1.
    superIndex := (c classField: 'superclass') + 1.
    ivarsIndex := (c classField: 'ivars') + 1.
    methodsIndex := (c classField: 'methods') + 1.
    thisIndex := (c classField: 'this') + 1.
    l := c layoutOf: 'CompiledMethod'.
    l isNil ifTrue: [^ImageFormatError new signal: 'image: no layout for CompiledMethod'].
    l := l at: 3.
    sourceIndex := l indexOf: 'source'.
    bytecodesIndex := l indexOf: 'bytecodes'
  ]
  classesTextOf: classes [ ^store classesTextOfLines: (classes collect: [:x | self classLineOf: x]) ]
  "même texte que classLineOf: d'un miroir"
  classLineOf: x [
    | s sup iv |
    s := WriteStream on: (String new: 4096).
    s nextPutAll: (self nameOf: x); nl.
    sup := self field: superIndex of: x.
    (self isClass: sup) ifTrue: [s nextPutAll: (self nameOf: sup)]. s nl.
    iv := self field: ivarsIndex of: x.
    iv isNil ifFalse: [1 to: (self sizeOf: iv) do: [:i | s nextPutAll: (self text: (self field: i of: iv)); space]]. s nl.
    self methodsOf: x on: s.
    self methodsOf: (raw primClassOf: x) on: s.
    ^(self nameOf: x) , ' ' , ((Sha256 hexDigestOf: s contents) copyFrom: 1 to: 16)
  ]
  methodsOf: x on: s [
    | d pairs k v src |
    d := self field: methodsIndex of: x.
    d isNil ifTrue: [^self].
    pairs := OrderedCollection new.
    1 to: (self sizeOf: d) by: 2 do: [:i |
      k := self field: i of: d.
      k isNil ifFalse: [pairs add: (Association key: (self text: k) value: (self field: i + 1 of: d))]].
    pairs := pairs asArray.
    pairs sort: [:a :b | a key <= b key].
    pairs do: [:p |
      s nextPutAll: p key; nl.
      v := p value.
      (raw primClassOf: v) == CompiledMethod ifTrue: [
        src := self field: sourceIndex of: v.
        (self isBytes: src)
          ifTrue: [s nextPutAll: (self text: src)]
          ifFalse: [s nextPutAll: (store hex: (self text: (self field: bytecodesIndex of: v)))]].
      s nl]
  ]
  "nom comme ImageClassMirror>>name"
  nameOf: x [
    | n |
    (raw primClassOf: x) == Metaclass ifTrue: [
      n := self field: thisIndex of: x.
      ^((self isClass: n) and: [((raw primClassOf: n) == Metaclass) not]) ifTrue: [(self nameOf: n) , ' class'] ifFalse: ['? class']].
    n := self field: nameIndex of: x.
    ^n isNil ifTrue: ['?'] ifFalse: [self text: n]
  ]
  "une classe ou une métaclasse (ImageHeap>>isClassAt:)"
  isClass: x [ | c | c := raw primClassOf: x. ^c == Metaclass or: [(raw primClassOf: c) == Metaclass] ]
  "objet d'octets (ni immédiat, ni nil, true, false : leur classe n'est pas de format 1)"
  isBytes: x [ ^(raw primInstVarAt: formatIndex of: (raw primClassOf: x)) = 1 ]
  "champ i comme ImageObjectMirror>>at: (champs nommés, puis indexés)"
  field: i of: o [ | n | n := raw primInstSizeOf: o. ^i <= n ifTrue: [raw primInstVarAt: i of: o] ifFalse: [raw primBasicAt: i - n of: o] ]
  sizeOf: o [ ^(raw primInstSizeOf: o) + (raw primBasicSizeOf: o) ]
  "texte d'un objet d'octets (ImageObjectMirror>>asString)"
  text: x [
    | c r |
    c := raw primClassOf: x.
    (c == String or: [c == Symbol]) ifTrue: [^x].
    (self isBytes: x) ifFalse: [^ImageFormatError new signal: 'image: not a bytes object'].
    r := String new: (raw primBasicSizeOf: x).
    r primReplaceFrom: 1 to: r size with: x startingAt: 1.
    ^r
  ]
]

Object subclass: ImageSnapshotStore [
  | dir pageCache |
  "#(répertoire ID) : le snapshot dont vient le système en cours (ouvert ou pris en dernier), nil"
  "#(répertoire ID) du snapshot courant ; après un snapshot du système fait ici, aussi son placement
   (ImageLayout donné par son écrivain : le snapshot suivant, son enfant, se place comme lui sans
   relire son image), retiré avant chaque écriture (jamais dans une image)"
  Current := nil.
  ImageSnapshotStore class >> sharedVariables [ ^#(#Current) ]
  ImageSnapshotStore class >> pageSize [ ^4096 ]
  ImageSnapshotStore class >> fs [ ^ImageFile files ]
  ImageSnapshotStore class >> on: aDir [ ^self new setDir: aDir ]
  "magasin par défaut : $ST_IMAGE_STORE, sinon ~/.st/images"
  ImageSnapshotStore class >> defaultDir [
    | e |
    e := self fs getenv: 'ST_IMAGE_STORE'.
    ^(e isNil or: [e isEmpty]) ifTrue: [self fs expand: '~/.st/images'] ifFalse: [e]
  ]
  ImageSnapshotStore class >> current [ ^Current ]
  ImageSnapshotStore class >> current: anArrayOrNil [ Current := anArrayOrNil ]
  "le placement gardé n'est jamais écrit dans une image (ImageWriter>>snapshotDuring:)"
  ImageSnapshotStore class >> forgetSystemLayout [ (Current notNil and: [Current size > 2]) ifTrue: [Current := Current copyFrom: 1 to: 2] ]
  "dans le monde importé par open : le snapshot ouvert devient le parent du suivant, le fichier de
   passage est retiré, puis le texte donné est évalué"
  ImageSnapshotStore class >> opened: anId in: aDir file: aPath then: aString [
    Current := {aDir. anId}.
    (self fs exists: aPath) ifTrue: [self fs unlink: aPath].
    "l'évaluation du premier démarrage (les migrations différées sont déjà faites : rien à refaire)"
    ^ImageLoader installed: aString
  ]
  setDir: aDir [
    dir := aDir.
    pageCache := Dictionary new.
    self mkdirs: dir.
    #('pages' 'snapshots' 'tags' 'work') do: [:d | self mkdirs: dir , '/' , d]
  ]
  dir [ ^dir ]
  fs [ ^ImageSnapshotStore fs ]
  mkdirs: aPath [
    | p |
    (self fs isDirectory: aPath) ifTrue: [^self].
    p := self fs dirname: aPath.
    (p notEmpty and: [p ~= aPath]) ifTrue: [self mkdirs: p].
    (self fs isDirectory: aPath) ifFalse: [self fs mkdir: aPath]
  ]
  currentId [
    | id |
    (Current isNil or: [(Current at: 1) ~= dir]) ifTrue: [^nil].
    id := Current at: 2.
    ^(self fs exists: self snapshotsDir , '/' , id) ifTrue: [id] ifFalse: [nil]
  ]
  snapshotsDir [ ^dir , '/snapshots' ]
  tagsDir [ ^dir , '/tags' ]
  workPath: aName [ ^dir , '/work/' , aName ]
  "--- pages et blobs adressés par contenu"
  pagePath: h [ ^dir , '/pages/' , (h copyFrom: 1 to: 2) , '/' , h ]
  "range les octets sous leur hash (une seule fois) ; rend #(hash neuf?)"
  put: aString [
    | h p tmp |
    h := Sha256 hexDigestOf: aString.
    p := self pagePath: h.
    (self fs exists: p) ifTrue: [^{h. false}].
    self mkdirs: (self fs dirname: p).
    tmp := p , '.tmp'.
    self fs write: tmp with: aString.
    self fs rename: tmp to: p.
    ^{h. true}
  ]
  "page ou blob rangé (non fiable : sa taille est bornée par le fichier, son hash vérifié)"
  pageAt: h [
    (ImageSnapshot isHash: h) ifFalse: [^ImageFormatError new signal: 'snapshot: bad page hash'].
    ^self validPageAt: h
  ]
  "page d'un hash déjà vérifié (celles d'un index lu par indexFromText:) : une seule lecture, un
   fichier absent est l'erreur de la lecture (exists: puis read: calculaient deux fois le chemin et
   faisaient deux appels système)"
  validPageAt: h [
    | b |
    b := [self fs read: (self pagePath: h)] on: FileError do: [:e | e return: nil].
    b isNil ifTrue: [^ImageFormatError new signal: 'snapshot: missing page ' , h].
    (Sha256 hexDigestOf: b) = h ifFalse: [^ImageFormatError new signal: 'snapshot: corrupt page ' , h].
    ^b
  ]
  "--- snapshots"
  ids [ ^((self fs names: self snapshotsDir) select: [:n | ImageSnapshot isId: n]) asArray sort ]
  snapshots [ ^self ids collect: [:i | self snapshotAt: i] ]
  snapshotAt: anId [
    | p |
    (ImageSnapshot isId: anId) ifFalse: [^ImageFormatError new signal: 'snapshot: bad id'].
    p := self snapshotsDir , '/' , anId.
    (self fs exists: p) ifFalse: [^ImageFormatError new signal: 'snapshot: no snapshot ' , anId].
    ^ImageSnapshot fromText: (self fs read: p) id: anId
  ]
  "étiquette, ID entier ou début d'ID (4 chiffres au moins), sinon nom : sans ambiguïté"
  resolve: aRef [
    | t c |
    (self isTagName: aRef) ifTrue: [
      t := self tagsDir , '/' , aRef.
      (self fs exists: t) ifTrue: [^(self fs read: t) trimSeparators]].
    c := (aRef size >= 4 and: [aRef size <= 16 and: [aRef allSatisfy: [:x | x isDigit or: [x >= $a and: [x <= $f]]]]])
      ifTrue: [self ids select: [:i | i startsWith: aRef]]
      ifFalse: [#()].
    c isEmpty ifTrue: [c := (self snapshots select: [:s | s name = aRef]) collect: [:s | s id]].
    c isEmpty ifTrue: [^ImageFormatError new signal: 'snapshot: unknown snapshot ' , aRef].
    c size > 1 ifTrue: [^ImageFormatError new signal: 'snapshot: ambiguous snapshot ' , aRef].
    ^c first
  ]
  isTagName: aString [
    ^aString notEmpty and: [aString size <= 64 and: [(aString first = $.) not and: [
      aString allSatisfy: [:c | c isLetter or: [c isDigit or: ['._-' includes: c]]]]]]
  ]
  tags [
    | d |
    d := Dictionary new.
    ((self fs names: self tagsDir) select: [:n | self isTagName: n]) do: [:n | d at: n put: (self fs read: self tagsDir , '/' , n) trimSeparators].
    ^d
  ]
  tagsOf: anId [ ^((self tags keys select: [:k | (self tags at: k) = anId]) asArray) sort ]
  tag: anId as: aName [
    (self isTagName: aName) ifFalse: [^ImageFormatError new signal: 'snapshot: bad tag name ' , aName].
    (ImageSnapshot isId: aName) ifTrue: [^ImageFormatError new signal: 'snapshot: a tag cannot look like an id'].
    self snapshotAt: anId.
    self fs write: self tagsDir , '/' , aName with: anId.
    ^aName
  ]
  childrenOf: anId [ ^(self snapshots select: [:s | s parent = anId]) collect: [:s | s id] ]
  "--- index des pages et empreintes des classes"
  indexOf: aSnapshot [ ^ImageSnapshotStore indexFromText: (self pageAt: aSnapshot index) ]
  "index d'un snapshot (texte non fiable) : #(#(longueur hashes) …)"
  ImageSnapshotStore class >> indexFromText: aString [
    | lines r w n |
    lines := aString splitLines.
    (lines isEmpty or: [lines first ~= 'stindex 1']) ifTrue: [^ImageFormatError new signal: 'snapshot: bad index'].
    r := OrderedCollection new.
    (lines copyFrom: 2 to: lines size) do: [:l |
      w := l substrings.
      (w size >= 2 and: [(w at: 1) = 'piece']) ifFalse: [^ImageFormatError new signal: 'snapshot: bad index line'].
      n := ImageSnapshot new integer: (w at: 2).
      (w size - 2) = (n + ImageSnapshotStore pageSize - 1 // ImageSnapshotStore pageSize)
        ifFalse: [^ImageFormatError new signal: 'snapshot: bad index line'].
      (w copyFrom: 3 to: w size) do: [:h | (ImageSnapshot isHash: h) ifFalse: [^ImageFormatError new signal: 'snapshot: bad index line']].
      r add: {n. (w copyFrom: 3 to: w size) asArray}].
    ^r asArray
  ]
  sourceOf: aSnapshot [ ^ImageStoreSource store: self pieces: (self indexOf: aSnapshot) digest: (self bytesOfHex: aSnapshot digest) ]
  bytesOfHex: aHex [
    | r |
    r := String new: aHex size // 2.
    1 to: r size do: [:i |
      r at: i put: (Character value: ((Integer readFrom: (aHex copyFrom: i * 2 - 1 to: i * 2) radix: 16) ifNil: [^ImageFormatError new signal: 'image: bad hex digest']))].
    ^r
  ]
  classesOf: aSnapshot [
    | d w ls |
    d := Dictionary new.
    aSnapshot classes isNil ifTrue: [^d].
    ls := (self pageAt: aSnapshot classes) splitLines.
    (ls first = 'stclasses 1') ifFalse: [^ImageFormatError new signal: 'snapshot: bad classes'].
    (ls copyFrom: 2 to: ls size) do: [:l |
      w := l substrings.
      w size = 2 ifFalse: [^ImageFormatError new signal: 'snapshot: bad classes line'].
      d at: (w at: 1) put: (w at: 2)].
    ^d
  ]
  "--- ranger une image : morceaux (chaîne, ou #(source position taille)), méta-informations"
  "rend #(snapshot pages pagesNeuves)"
  addPieces: pieces digest: aHex snapshot: s [
    | idx total fresh n h |
    idx := WriteStream on: (String new: 65536).
    idx nextPutAll: 'stindex 1'; nl.
    total := 0. fresh := 0. n := 0.
    pieces do: [:pc |
      | len |
      len := pc isString ifTrue: [pc size] ifFalse: [pc at: 3].
      idx nextPutAll: 'piece '; print: len.
      0 to: len - 1 by: ImageSnapshotStore pageSize do: [:off |
        | b |
        b := pc isString
          ifTrue: [pc copyFrom: off + 1 to: (off + ImageSnapshotStore pageSize min: len)]
          ifFalse: [(pc at: 1) bytesAt: (pc at: 2) + off size: (ImageSnapshotStore pageSize min: len - off)].
        h := self put: b.
        idx space; nextPutAll: (h at: 1).
        total := total + 1.
        (h at: 2) ifTrue: [fresh := fresh + 1]].
      n := n + len.
      idx nl].
    s index: ((self put: idx contents) at: 1).
    s digest: aHex.
    s size: n + 32.
    self fs write: self snapshotsDir , '/' , s id with: s text.
    ^{s. total. fresh}
  ]
  "morceaux d'une image lue (ImageFile depuis une source) : aux limites de ses sections"
  piecesOf: anImageFile [
    | src body r prev |
    src := anImageFile source.
    body := src size - 32.
    r := OrderedCollection new.
    prev := 0.
    anImageFile sections do: [:a |
      | pos n |
      pos := a value at: 1. n := a value at: 2.
      r add: {src. prev. pos - prev}.
      r add: {src. pos. n}.
      prev := pos + n].
    r add: {src. prev. body - prev}.
    ^r
  ]
  hex: aString [
    | s d |
    d := '0123456789abcdef'.
    s := WriteStream on: (String new: aString size * 2).
    aString do: [:c | s nextPut: (d at: c value // 16 + 1); nextPut: (d at: c value \\ 16 + 1)].
    ^s contents
  ]
  "méta-informations lues dans l'image (sans la démarrer) : en-tête, puis classes, processus,
   migrations ; empreintes des classes rangées à part"
  describe: anImageFile in: s [ ^self describe: anImageFile in: s live: nil ]
  "live : nil, ou #(texte des classes, nombre de processus) calculés sur le système vivant au moment
   où il a été écrit (snapshotSystemNamed:description:) : l'image n'est pas relue pour eux"
  describe: anImageFile in: s live: live [
    | heap j text |
    anImageFile header fields do: [:a | a key = ImageHeader contractTextKey ifFalse: [s metaAt: 'image.' , a key put: a value]].
    s metaAt: 'heap-bytes' put: ((anImageFile sections detect: [:a | a key = 'objects'] ifNone: [nil])
      ifNil: ['0'] ifNotNil: [:a | (a value at: 2) printString]).
    heap := ImageHeap on: anImageFile contract: (anImageFile header contract ifNil: [ImageContract current]).
    text := live isNil ifTrue: [self classesTextOf: heap] ifFalse: [live at: 1].
    s metaAt: 'classes' put: (text splitLines size - 1) printString.
    "une image sans classe Process (image construite) : aucun processus"
    s metaAt: 'processes' put: (live notNil
      ifTrue: [(live at: 2) printString]
      ifFalse: [([heap rootNamed: 'cls-process'] on: ImageFormatError do: [:e | e return: 0]) = 0
        ifTrue: ['0']
        ifFalse: [(ImageInspector new setHeap: heap) processes size printString]]).
    j := ImageJournal of: anImageFile.
    s metaAt: 'migrations' put: j migrationCount printString.
    s classes: ((self put: text) at: 1)
  ]
  "empreinte de chaque classe : nom, superclasse, variables, méthodes (source, ou bytecodes) de la
   classe et de sa métaclasse"
  classesTextOf: heap [ ^self classesTextOfLines: (heap classes collect: [:c | self classLineOf: c]) ]
  "ligne d'une classe de l'image (miroir) : nom et début de l'empreinte"
  classLineOf: c [
    | s |
    s := WriteStream on: (String new: 4096).
    s nextPutAll: c name; nl.
    (c superclass isKindOf: ImageClassMirror) ifTrue: [s nextPutAll: c superclass name]. s nl.
    c instVarNames do: [:v | s nextPutAll: v; space]. s nl.
    self methodsOf: c on: s.
    (c metaclass isKindOf: ImageClassMirror) ifTrue: [self methodsOf: c metaclass on: s].
    ^c name , ' ' , ((Sha256 hexDigestOf: s contents) copyFrom: 1 to: 16)
  ]
  classesTextOfLines: lines [
    | s |
    s := WriteStream on: (String new: lines size * 32).
    s nextPutAll: 'stclasses 1'; nl.
    (lines asArray sort) do: [:l | s nextPutAll: l; nl].
    ^s contents
  ]
  methodsOf: c on: s [
    | pairs src |
    pairs := c methodPairs asArray.
    pairs sort: [:a :b | a key <= b key].
    pairs do: [:p |
      s nextPutAll: p key; nl.
      src := (p value isKindOf: ImageMethodMirror) ifTrue: [p value source] ifFalse: [nil].
      src isNil
        ifTrue: [(p value isKindOf: ImageMethodMirror) ifTrue: [s nextPutAll: (self hex: p value bytecodes asString)]]
        ifFalse: [s nextPutAll: src].
      s nl]
  ]
  "range un fichier image comme snapshot (parent donné ou nil) ; rend #(snapshot pages neuves)"
  addFile: aPath parent: aParentId name: aName description: aText [ ^self addFile: aPath parent: aParentId name: aName description: aText meta: #() ]
  addFile: aPath parent: aParentId name: aName description: aText meta: pairs [
    ^self addFile: aPath parent: aParentId name: aName description: aText meta: pairs live: nil
  ]
  addFile: aPath parent: aParentId name: aName description: aText meta: pairs live: live [
    | f s |
    f := ImageFile fromSource: (ImageFileSource on: aPath) checked: true.
    s := ImageSnapshot new.
    s parent: aParentId; name: (aName ifNil: ['']); description: (aText ifNil: ['']).
    s date: ([self fs localSeconds] on: Error do: [:e | e return: nil]).
    s session: ([ImageSession current id] on: Error do: [:e | e return: nil]).
    pairs do: [:a | s metaAt: a key put: a value].
    self describe: f in: s live: live.
    ^self addPieces: (self piecesOf: f) digest: (self hex: (f source bytesAt: f source size - 32 size: 32)) snapshot: s
  ]
  "--- le système vivant : écrit en plaçant ses objets comme dans son snapshot parent"
  layoutOf: anId [
    | s src f obj |
    s := self snapshotAt: anId.
    src := self sourceOf: s.
    f := ImageFile fromSource: src checked: false.
    obj := (f sections detect: [:a | a key = 'objects'] ifNone: [^nil]) value.
    ^ImageLayout of: src at: (obj at: 1) size: (obj at: 2) count: (f header integerAt: 'objects')
  ]
  "les empreintes des classes et le nombre de processus se calculent sur le système vivant, juste
   après l'écriture et toujours à la priorité la plus haute (rien n'a changé entre les deux) : même
   texte que classesTextOf: sur l'image écrite, sans la relire (vérifié par 88-imagesnapshot.st)"
  snapshotSystemNamed: aName description: aText [
    | parent tmp r w live lay |
    parent := self currentId.
    tmp := self workPath: 'system.stimage'.
    (self fs exists: tmp) ifTrue: [self fs unlink: tmp].
    w := ImageWriter new layout: (parent isNil ifTrue: [nil] ifFalse: [self systemLayoutOf: parent]).
    w snapshotDuring: [:f |
      f writeTo: tmp.
      live := {(ImageLiveClasses store: self) classesTextOf: w writtenClasses. w writtenProcessCount}].
    "placement noté par l'écriture ; l'écrivain (tables de plusieurs Mo) est lâché avant de ranger
     l'image : près du maximum du tas, il faisait faire des collectes complètes à addFile:"
    lay := w writtenLayout.
    w := nil.
    r := [self addFile: tmp parent: parent name: aName description: aText meta: #() live: live]
      ensure: [(self fs exists: tmp) ifTrue: [self fs unlink: tmp]].
    Current := {dir. (r at: 1) id. lay}.
    ^r
  ]
  "placement du snapshot anId : celui que son écrivain a donné s'il vient d'être fait ici, sinon relu"
  systemLayoutOf: anId [
    (Current notNil and: [Current size > 2 and: [(Current at: 1) = dir and: [(Current at: 2) = anId]]]) ifTrue: [^Current at: 3].
    ^self layoutOf: anId
  ]
  "--- sortie : l'image telle qu'elle a été rangée (somme vérifiée)"
  exportImage: anId to: aPath [
    | s src out d k |
    s := self snapshotAt: anId.
    src := self sourceOf: s.
    src size = s size ifFalse: [^ImageFormatError new signal: 'snapshot: index and size disagree'].
    (self fs exists: aPath) ifTrue: [^ImageFormatError new signal: 'image: ' , aPath , ' exists'].
    out := aPath , '.tmp'.
    k := ImageSink toFile: out.
    src writeOn: k.
    k close.
    d := ImageFileSource on: out.
    (self hex: (d bytesAt: d size - 32 size: 32)) = s digest ifFalse: [
      self fs unlink: out.
      ^ImageFormatError new signal: 'snapshot: ' , anId , ' does not give back its image (corrupt store)'].
    self fs rename: out to: aPath.
    ^aPath
  ]
  "fichier à partager : l'image avec, à la fin de son en-tête, le manifeste et les empreintes des
   classes (snapshot-manifest, snapshot-classes) ; import: en refait le même snapshot"
  export: anId to: aPath [
    | s tmp f |
    s := self snapshotAt: anId.
    tmp := self workPath: anId , '.export'.
    (self fs exists: tmp) ifTrue: [self fs unlink: tmp].
    self exportImage: anId to: tmp.
    [f := ImageFile fromSource: (ImageFileSource on: tmp) checked: true.
     f header at: 'snapshot-manifest' put: s text.
     f header at: 'snapshot-classes' put: (s classes ifNil: [''] ifNotNil: [:h | self pageAt: h]).
     self copy: f to: aPath]
      ensure: [(self fs exists: tmp) ifTrue: [self fs unlink: tmp]].
    ^aPath
  ]
  import: aPath [
    | f h m c s tmp r |
    f := ImageFile fromSource: (ImageFileSource on: aPath) checked: true.
    h := f header.
    (h keys size >= 2 and: [(h keys copyFrom: h keys size - 1 to: h keys size) asArray = #('snapshot-manifest' 'snapshot-classes')])
      ifFalse: [^ImageFormatError new signal: 'snapshot: ' , aPath , ' is not an exported snapshot'].
    m := ImageSnapshot fromText: (h at: 'snapshot-manifest') id: nil.
    c := h at: 'snapshot-classes'.
    "le parent peut manquer (fichier autonome) : le snapshot garde son ID et paraît comme une racine"
    h fields removeLast; removeLast.
    tmp := self workPath: m id , '.import'.
    (self fs exists: tmp) ifTrue: [self fs unlink: tmp].
    [self copy: f to: tmp.
     f := ImageFile fromSource: (ImageFileSource on: tmp) checked: true.
     (self hex: (f source bytesAt: f source size - 32 size: 32)) = m digest
       ifFalse: [^ImageFormatError new signal: 'snapshot: the image of ' , aPath , ' does not match its manifest'].
     c isEmpty
       ifFalse: [(Sha256 hexDigestOf: c) = m classes ifFalse: [^ImageFormatError new signal: 'snapshot: the classes of ' , aPath , ' do not match its manifest'].
         self put: c].
     s := ImageSnapshot fromText: m text id: nil.
     r := self addPieces: (self piecesOf: f) digest: m digest snapshot: s.
     (r at: 1) id = m id ifFalse: [^ImageFormatError new signal: 'snapshot: imported snapshot differs']]
      ensure: [(self fs exists: tmp) ifTrue: [self fs unlink: tmp]].
    ^r
  ]
  "copie octet pour octet des sections d'une image lue, sous son en-tête (changé ou non)"
  copy: anImageFile to: aPath [
    | src g |
    src := anImageFile source.
    g := ImageFile basicNew setHeader: anImageFile header sections: (anImageFile sections collect: [:a |
      | pos n |
      pos := a value at: 1. n := a value at: 2.
      Association key: a key value: (ImageSectionWriter size: n writer: [:sink |
        0 to: n - 1 by: ImageSink blockSize do: [:off | sink nextPutAll: (src bytesAt: pos + off size: (ImageSink blockSize min: n - off))]])]).
    ^g writeTo: aPath
  ]
  "--- migration : un enfant du snapshot, migré par la chaîne complète (ImageMigrationChain)"
  migrate: anId changelog: aChangelogOrNil description: aText [
    | a b report r |
    a := self workPath: anId , '.from'. b := self workPath: anId , '.to'.
    {a. b} do: [:p | (self fs exists: p) ifTrue: [self fs unlink: p]].
    ^[self exportImage: anId to: a.
      report := (ImageMigrationChain new changelog: aChangelogOrNil; migrate: a to: b) asArray.
      r := self addFile: b parent: anId name: (self snapshotAt: anId) name
        description: (aText ifNil: ['migrated from ' , anId])
        meta: {Association key: 'migrated-from' value: anId. Association key: 'migration' value: (report inject: '' into: [:x :l | x isEmpty ifTrue: [l] ifFalse: [x , ' ; ' , l]])}.
      {r at: 1. r at: 2. r at: 3. report}]
      ensure: [{a. b. a , '.journal'. b , '.journal'. b , '.part0'} do: [:p | (self fs exists: p) ifTrue: [self fs unlink: p]]]
  ]
  "--- suppression explicite (jamais automatique) : une feuille seulement, ses étiquettes avec elle ;
   ses pages restent jusqu'à prune"
  delete: anId [
    | t |
    self snapshotAt: anId.
    (self childrenOf: anId) isEmpty ifFalse: [^ImageFormatError new signal: 'snapshot: ' , anId , ' has children (delete them first)'].
    t := self tags.
    t keysAndValuesDo: [:k :v | v = anId ifTrue: [self fs unlink: self tagsDir , '/' , k]].
    self fs unlink: self snapshotsDir , '/' , anId.
    ^anId
  ]
  "pages et blobs que plus aucun snapshot ne désigne : retirés ; rend #(retirés gardés)"
  prune [
    | keep gone kept |
    keep := Set new.
    self snapshots do: [:s |
      keep add: s index.
      s classes isNil ifFalse: [keep add: s classes].
      (self indexOf: s) do: [:pc | keep addAll: (pc at: 2)]].
    gone := 0. kept := 0.
    (self fs names: dir , '/pages') do: [:d |
      | p |
      p := dir , '/pages/' , d.
      (self fs isDirectory: p) ifTrue: [
        (self fs names: p) do: [:n |
          (keep includes: n) ifTrue: [kept := kept + 1] ifFalse: [self fs unlink: p , '/' , n. gone := gone + 1]]]].
    (self fs names: dir , '/work') do: [:n | self fs unlink: (self workPath: n)].
    ^{gone. kept}
  ]
  pageCount [
    | n |
    n := 0.
    (self fs names: dir , '/pages') do: [:d | | p | p := dir , '/pages/' , d. (self fs isDirectory: p) ifTrue: [n := n + (self fs names: p) size]].
    ^n
  ]
  "--- différences de contenu : classes (empreintes) et méta-informations"
  diff: a with: b [
    | sa sb ca cb r keys |
    sa := self snapshotAt: a. sb := self snapshotAt: b.
    r := OrderedCollection new.
    keys := OrderedCollection new.
    sa meta do: [:x | (keys includes: x key) ifFalse: [keys add: x key]].
    sb meta do: [:x | (keys includes: x key) ifFalse: [keys add: x key]].
    keys do: [:k | (sa metaAt: k) = (sb metaAt: k) ifFalse: [
      r add: 'meta ' , k , ': ' , ((sa metaAt: k) ifNil: ['-']) , ' -> ' , ((sb metaAt: k) ifNil: ['-'])]].
    ca := self classesOf: sa. cb := self classesOf: sb.
    (ca keys asArray sort) do: [:k |
      (cb includesKey: k) ifFalse: [r add: '- ' , k] ifTrue: [(ca at: k) = (cb at: k) ifFalse: [r add: '~ ' , k]]].
    (cb keys asArray sort) do: [:k | (ca includesKey: k) ifFalse: [r add: '+ ' , k]].
    ^r
  ]
  "--- affichage : arbre (enfants sous leur parent, par date puis ID)"
  treeLines [
    | all kids roots out tags |
    all := self snapshots.
    tags := self tags.
    kids := Dictionary new.
    roots := OrderedCollection new.
    all do: [:s | (s parent notNil and: [all anySatisfy: [:x | x id = s parent]])
      ifTrue: [(kids at: s parent ifAbsent: [kids at: s parent put: OrderedCollection new]) add: s]
      ifFalse: [roots add: s]].
    out := OrderedCollection new.
    self tree: roots depth: 0 kids: kids tags: tags into: out.
    ^out
  ]
  tree: snaps depth: d kids: kids tags: tags into: out [
    | sorted |
    sorted := snaps asArray sort: [:a :b | (a date ifNil: [0]) < (b date ifNil: [0]) or: [(a date ifNil: [0]) = (b date ifNil: [0]) and: [a id <= b id]]].
    sorted do: [:s |
      | t l |
      t := ((tags keys select: [:k | (tags at: k) = s id]) asArray) sort.
      l := WriteStream on: String new.
      d timesRepeat: [l nextPutAll: '  '].
      l nextPutAll: s id; space; nextPutAll: s dateString.
      s name isEmpty ifFalse: [l space; nextPutAll: s name].
      t isEmpty ifFalse: [l nextPutAll: ' ['. t do: [:x | l nextPutAll: x] separatedBy: [l space]. l nextPut: $]].
      s description isEmpty ifFalse: [l nextPutAll: ' - '; nextPutAll: (s description copyFrom: 1 to: (s description size min: 60))].
      out add: l contents.
      self tree: (kids at: s id ifAbsent: [#()]) depth: d + 1 kids: kids tags: tags into: out]
  ]
  infoLines: anId [
    | s out |
    s := self snapshotAt: anId.
    out := OrderedCollection new.
    out add: 'id: ' , s id.
    out add: 'parent: ' , (s parent ifNil: ['-']).
    out add: 'children: ' , ((self childrenOf: s id) inject: '' into: [:a :c | a isEmpty ifTrue: [c] ifFalse: [a , ' ' , c]]).
    out add: 'name: ' , s name.
    out add: 'description: ' , s description.
    out add: 'date: ' , s dateString.
    out add: 'session: ' , (s session ifNil: ['-']).
    out add: 'tags: ' , ((self tagsOf: s id) inject: '' into: [:a :c | a isEmpty ifTrue: [c] ifFalse: [a , ' ' , c]]).
    out add: 'size: ' , s size printString.
    out add: 'digest: ' , s digest.
    s meta do: [:a | out add: a key , ': ' , a value].
    ^out
  ]
]

"commandes du magasin, dans `st image …` (ImageCommand, 88-imagezcommand.st)"
ImageCommand extend [
  store: args [
    ^ImageSnapshotStore on: ((self option: '--store' in: args) ifNil: [ImageSnapshotStore defaultDir])
  ]
  "un argument qui nomme un fichier est une image, sinon un snapshot du magasin"
  isFile: aString [ ^ImageSnapshotStore fs exists: aString ]
  list: args [ (self store: args) treeLines do: [:l | self say: l] ]
  snapshot: args [
    | st p r |
    st := self store: args.
    p := self positional: args.
    r := p isEmpty
      ifTrue: [st snapshotSystemNamed: (self option: '--name' in: args) description: (self option: '-m' in: args)]
      ifFalse: [st addFile: p first
        parent: ((self option: '--parent' in: args) ifNotNil: [:x | st resolve: x])
        name: (self option: '--name' in: args) description: (self option: '-m' in: args)].
    self say: 'snapshot ' , (r at: 1) id , ' parent ' , ((r at: 1) parent ifNil: ['-']) , ' pages ' , (r at: 2) printString , ' new ' , (r at: 3) printString
  ]
  snapInfo: args [ | st | st := self store: args. (st infoLines: (st resolve: (self positional: args) first)) do: [:l | self say: l] ]
  open: args [
    | st p id path |
    st := self store: args.
    p := self positional: args.
    p size = 1 ifFalse: [^self fail: self class usage].
    id := st resolve: p first.
    path := st workPath: 'open-' , id , '.stimage'.
    (ImageSnapshotStore fs exists: path) ifTrue: [ImageSnapshotStore fs unlink: path].
    st exportImage: id to: path.
    ImageLoader install: path thenEvaluate: 'ImageSnapshotStore opened: ' , (self literal: id) , ' in: ' , (self literal: st dir) , ' file: ' , (self literal: path) ,
      ' then: ' , (self literal: ((self option: '--eval' in: args) ifNil: ['true']))
  ]
  "littéral Smalltalk d'une chaîne (apostrophes doublées)"
  literal: aString [
    | s |
    s := WriteStream on: (String new: aString size + 2).
    s nextPut: $'.
    aString do: [:c | c = $' ifTrue: [s nextPut: $']. s nextPut: c].
    s nextPut: $'.
    ^s contents
  ]
  diff: args [
    | st p |
    st := self store: args.
    p := self positional: args.
    p size = 2 ifFalse: [^self fail: self class usage].
    (st diff: (st resolve: (p at: 1)) with: (st resolve: (p at: 2))) do: [:l | self say: l]
  ]
  tag: args [
    | st p |
    st := self store: args.
    p := self positional: args.
    p size = 2 ifFalse: [^self fail: self class usage].
    st tag: (st resolve: (p at: 1)) as: (p at: 2).
    self say: 'tag ' , (p at: 2) , ' -> ' , (st resolve: (p at: 2))
  ]
  snapMigrate: args [
    | st r |
    st := self store: args.
    r := st migrate: (st resolve: (self positional: args) first)
      changelog: ((self option: '--changelog' in: args) ifNotNil: [:f | ImageChangelog fromText: (ImageSnapshotStore fs read: f)])
      description: (self option: '-m' in: args).
    (r at: 4) do: [:l | self say: l].
    self say: 'snapshot ' , (r at: 1) id , ' parent ' , (r at: 1) parent , ' pages ' , (r at: 2) printString , ' new ' , (r at: 3) printString
  ]
  export: args [
    | st p o |
    st := self store: args.
    p := self positional: args.
    o := self option: '-o' in: args.
    (p size = 1 and: [o notNil]) ifFalse: [^self fail: self class usage].
    st export: (st resolve: p first) to: o.
    self say: 'exported ' , o
  ]
  import: args [
    | st p r |
    st := self store: args.
    p := self positional: args.
    p size = 1 ifFalse: [^self fail: self class usage].
    r := st import: p first.
    self say: 'snapshot ' , (r at: 1) id , ' pages ' , (r at: 2) printString , ' new ' , (r at: 3) printString
  ]
  delete: args [
    | st p |
    st := self store: args.
    p := self positional: args.
    p size = 1 ifFalse: [^self fail: self class usage].
    self say: 'deleted ' , (st delete: (st resolve: p first))
  ]
  prune: args [
    | r |
    r := (self store: args) prune.
    self say: 'pruned ' , (r at: 1) printString , ' pages, kept ' , (r at: 2) printString
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Character CompiledMethod Date Dictionary Error FileError ImageChangelog ImageClassMirror ImageCommand ImageContract ImageFile ImageFileSource ImageFormatError ImageHeader ImageHeap ImageInspector ImageJournal ImageLoader ImageMethodMirror ImageMigrationChain ImageSectionWriter ImageSession ImageSink ImageSource ImageWords ImageWriter Integer LiveObjectMirror Metaclass Object OrderedCollection Set Sha256 String Symbol WriteStream"
