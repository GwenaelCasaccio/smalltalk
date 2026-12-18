"Base objet, étape 3 : journal (en Smalltalk). Une base est un répertoire ; le journal y est une
 suite de segments log-000001, log-000002… écrits seulement à la fin.

 Segment : en-tête 'ODBLOG1' + saut de ligne (8 octets), puis des trames de commit.
 Trame : 'ODBC', longueur du contenu (4 octets, gros-boutiste), contenu, SHA-256 du contenu (32 octets).
 Contenu : varint n° de commit (1, 2, 3… sans trou), varint heure (secondes UTC), formes nouvelles
 (varint nombre ; chacune : varint n°, nom, varint nombre de champs, noms, varint format), versions
 d'objets (varint nombre ; chacune : varint oid, varint commit de la version précédente (0 = nouvel
 objet), varint taille, octets du DbCodec), méta (varint taille, octets ; données libres).
 Chaîne = varint taille + octets.

 Écriture d'un commit : trame ajoutée au dernier segment (nouveau segment au-delà de segmentLimit :
 en-tête, fsync du segment et du répertoire avant la première trame), puis fsync du segment : le
 commit est durable quand append: rend la main. Ajouts sous le verrou exclusif du fichier lock ; un
 journal allongé par un autre processus depuis l'ouverture est refusé (DbError) jusqu'à l'étape
 multi-processus.

 Reprise (open:) : relecture de tous les segments ; une trame incomplète ou de somme fausse à la fin
 du dernier segment est une écriture interrompue par une coupure : le segment est coupé juste avant
 (TRUNCATE + fsync). Ailleurs (segment qui n'est pas le dernier, trame valide plus loin, numéros de
 commit qui se suivent mal, en-tête faux) : DbError « corrupt log », rien n'est modifié.

 Segment rendu par le GC de la base (89-dbgc.st, #290) : en-tête, 'ODBGONE', puis le premier et le
 dernier commit qu'il contenait (uint32 chacun) ; ses trames n'existent plus (versions mortes,
 remplacées avant l'horizon, ou relogées plus loin), la numérotation reprend après lui. Une version
 qui y était rangée est absente (isGone:)."

"chemins du journal : déjà absolus et normalisés (sans absolute:, qui coûtait la moitié d'une lecture)"
Fs class extend [
  readAbs: p at: pos size: n [
    | r |
    r := self primSys: 44 a: p b: pos printString , ' ' , n printString.
    r < 0 ifTrue: [^FileError code: 0 - r path: p].
    ^self primFetch
  ]
  sizeAbs: p [ | r | r := self primSys: 4 a: p b: nil. r < 0 ifTrue: [^FileError code: 0 - r path: p]. ^r ]
]

"tampon d'écriture d'octets"
Object subclass: DbWriter [
  | buf n |
  DbWriter class >> new [ ^self basicNew setSize: 256 ]
  setSize: k [ buf := String new: k. n := 0 ]
  size [ ^n ]
  contents [ ^buf copyFrom: 1 to: n ]
  room: k [
    | b |
    n + k <= buf size ifTrue: [^self].
    b := String new: (buf size * 2 max: n + k + 64).
    b primReplaceFrom: 1 to: n with: buf startingAt: 1.
    buf := b
  ]
  byte: b [ self room: 1. n := n + 1. buf basicAt: n put: b ]
  varint: anInteger [
    | v |
    v := anInteger.
    [v >= 128] whileTrue: [self byte: (v bitAnd: 127) + 128. v := v bitShift: -7].
    self byte: v
  ]
  raw: aString [
    | k |
    k := aString size.
    self room: k.
    buf primReplaceFrom: n + 1 to: n + k with: aString startingAt: 1.
    n := n + k
  ]
  string: aString [ self varint: aString size. self raw: aString ]
  uint32: v [ #(-24 -16 -8 0) do: [:s | self byte: ((v bitShift: s) bitAnd: 255)] ]
]

"lecture d'octets ; toute lecture hors des données : DbError"
Object subclass: DbReader [
  | data pos limit |
  DbReader class >> on: aString [ ^self new setData: aString ]
  setData: aString [ data := aString. pos := 1. limit := aString size ]
  position [ ^pos ]
  atEnd [ ^pos > limit ]
  fail [ ^DbError signal: 'db: bad frame' ]
  byte [
    | b |
    pos > limit ifTrue: [^self fail].
    b := data basicAt: pos.
    pos := pos + 1.
    ^b
  ]
  varint [
    | v b shift |
    v := 0. shift := 0.
    [b := self byte.
     (shift >= 56 and: [shift > 56 or: [b > 63]]) ifTrue: [^self fail].
     v := v bitOr: ((b bitAnd: 127) bitShift: shift).
     shift := shift + 7.
     b >= 128] whileTrue.
    ^v
  ]
  raw: k [
    | s |
    (k < 0 or: [pos + k - 1 > limit]) ifTrue: [^self fail].
    s := data copyFrom: pos to: pos + k - 1.
    pos := pos + k.
    ^s
  ]
  string [ ^self raw: self varint ]
  uint32 [ | v | v := 0. 4 timesRepeat: [v := v * 256 + self byte]. ^v ]
]

"une version d'objet dans le journal : oid, commit de la version précédente, emplacement des octets"
Object subclass: DbLogRecord [
  | oid prev segment offset size bytes commit moved |
  DbLogRecord class >> oid: o prev: p bytes: b [ ^self new setOid: o prev: p bytes: b ]
  "version d'un point de reprise (sans ses octets)"
  DbLogRecord class >> oid: o prev: p segment: s offset: off size: n commit: c [
    ^(self new setOid: o prev: p bytes: nil) setSize: n; segment: s offset: off; commit: c; yourself
  ]
  setOid: o prev: p bytes: b [ oid := o. prev := p. bytes := b. size := b isNil ifTrue: [0] ifFalse: [b size] ]
  setSize: n [ size := n ]
  oid [ ^oid ]
  prev [ ^prev ]
  bytes [ ^bytes ]
  size [ ^size ]
  segment [ ^segment ]
  "position (à partir de 0) du premier octet de l'enregistrement dans le segment"
  offset [ ^offset ]
  segment: s offset: o [ segment := s. offset := o ]
  forgetBytes [ bytes := nil ]
  "version relogée par le GC de la base (même contenu que la précédente : pas un conflit)"
  isMoved [ ^moved == true ]
  beMoved [ moved := true ]
  "objet rendu par le GC de la base (version vide)"
  isFreed [ ^size = 0 ]
  "commit qui a écrit cette version"
  commit [ ^commit ]
  commit: n [ commit := n ]
  printOn: aStream [ aStream nextPutAll: 'DbLogRecord(oid '; print: oid; nextPutAll: ' prev '; print: prev; nextPut: $) ]
]

"un commit : à écrire (commit: nil) ou relu du journal"
Object subclass: DbFrame [
  | commit time infos records meta segment position size |
  DbFrame class >> new [ ^self basicNew init ]
  init [ infos := #(). records := OrderedCollection new. meta := '' ]
  commit [ ^commit ]
  commit: n [ commit := n ]
  time [ ^time ]
  time: t [ time := t ]
  "formes (DbClassInfo) apparues dans ce commit"
  infos [ ^infos ]
  infos: aCollection [ infos := aCollection asArray ]
  records [ ^records ]
  add: aRecord [ ^records add: aRecord ]
  addOid: oid prev: prev bytes: aString [ ^self add: (DbLogRecord oid: oid prev: prev bytes: aString) ]
  meta [ ^meta ]
  meta: aString [ meta := aString ]
  segment [ ^segment ]
  position [ ^position ]
  "taille de la trame entière (en-tête et somme comprises)"
  size [ ^size ]
  segment: s position: p size: n [ segment := s. position := p. size := n ]
  "contenu de la trame ; note la position (dans le contenu) des octets de chaque version"
  payload [
    | w at |
    w := DbWriter new.
    w varint: commit; varint: time.
    w varint: infos size.
    infos do: [:i |
      w varint: i id; string: i className; varint: i fieldNames size.
      i fieldNames do: [:f | w string: f].
      w varint: i format].
    w varint: records size.
    at := OrderedCollection new.
    records do: [:r |
      w varint: r oid; varint: r prev; varint: r size.
      at add: w size.
      w raw: r bytes].
    w string: meta.
    ^w contents -> at
  ]
  readPayload: aString keepBytes: keep [
    | r k fields rec |
    r := DbReader on: aString.
    commit := r varint. time := r varint.
    k := r varint.
    k > aString size ifTrue: [^r fail].
    infos := OrderedCollection new.
    k timesRepeat: [| id name f |
      id := r varint. name := r string.
      f := r varint.
      f > aString size ifTrue: [r fail].
      fields := OrderedCollection new.
      f timesRepeat: [fields add: r string].
      infos add: (DbClassInfo id: id className: name fieldNames: fields asArray format: r varint)].
    infos := infos asArray.
    k := r varint.
    k > aString size ifTrue: [^r fail].
    records := OrderedCollection new.
    k timesRepeat: [| oid prev n at |
      oid := r varint. prev := r varint. n := r varint.
      at := r position.
      rec := DbLogRecord oid: oid prev: prev bytes: (r raw: n).
      rec segment: nil offset: at - 1.
      keep ifFalse: [rec forgetBytes].
      records add: rec].
    meta := r string.
    r atEnd ifFalse: [^r fail]
  ]
  printOn: aStream [ aStream nextPutAll: 'DbFrame('; print: commit; nextPutAll: ', '; print: records size; nextPutAll: ' records)' ]
]

Object subclass: DbLog [
  | dir segments lastCommit endSize sync segmentLimit keepBytes listener lockFile start paths gone |
  Header := nil.
  MaxFrame := 8388608.
  DbLog class >> header [ ^Header ifNil: [Header := 'ODBLOG1' , (String with: (Character value: 10))] ]
  DbLog class >> magic [ ^'ODBC' ]
  DbLog class >> goneMark [ ^'ODBGONE' ]
  DbLog class >> maxFrame [ ^MaxFrame ]
  DbLog class >> segmentName: n [
    | s |
    s := n printString.
    ^'log-' , (String new: (6 - s size max: 0) withAll: $0) , s
  ]
  "ouvre (crée si besoin) le journal du répertoire, après reprise"
  DbLog class >> open: aDirectory [ ^self new setDir: aDirectory; recover; yourself ]
  "journal du répertoire aDirectory, verrou lockPath ; start = point de reprise {segment. position.
   commit} (étape 11) : ce qui le précède est tenu pour bon, seule la suite est relue ; nil, ou un
   point qui ne correspond pas au journal : tout est relu (usedStart = nil)"
  DbLog class >> open: aDirectory lockPath: lockPath after: start [
    ^self new setDir: aDirectory; lockFile: lockPath; start: start; recover; yourself
  ]
  "idem ; chaque trame relue par la reprise (après le point de reprise) est passée à aBlock, qui
   reste le destinataire des trames lues par catchUp : le journal n'est lu qu'une fois"
  DbLog class >> open: aDirectory lockPath: lockPath after: start listener: aBlock [
    ^self new setDir: aDirectory; lockFile: lockPath; start: start; listener: aBlock; recover; yourself
  ]
  "répertoire parent d'un chemin absolu"
  DbLog class >> parentOf: p [
    | i |
    i := p size.
    [i > 1 and: [(p at: i) ~= $/]] whileTrue: [i := i - 1].
    ^i <= 1 ifTrue: ['/'] ifFalse: [p copyFrom: 1 to: i - 1]
  ]
  "SHA-256 brut (32 octets)"
  DbLog class >> sha256: aString [ ^(Crypto sha256: aString) hexToBytes ]
  lockFile: aPath [ lockFile := aPath ]
  start: aPoint [ start := aPoint ]
  "point de reprise utilisé à l'ouverture, ou nil"
  usedStart [ ^start ]
  setDir: aDirectory [
    dir := Fs absolute: aDirectory.
    sync := true.
    segmentLimit := 67108864.
    keepBytes := true
  ]
  directory [ ^dir ]
  lastCommit [ ^lastCommit ]
  segments [ ^segments ]
  "taille du dernier segment (prochaine trame)"
  endSize [ ^endSize ]
  segmentLimit [ ^segmentLimit ]
  segmentLimit: n [ segmentLimit := n ]
  "tests : sans fsync, une coupure garde ce que MemFs veut bien"
  sync: aBoolean [ sync := aBoolean ]
  "chemin du segment n, gardé pour les 256 premiers (chaque lecture d'objet le demande ; dir ne
   change pas)"
  pathOf: n [
    | p |
    (n isInteger and: [n >= 1 and: [n <= 256]]) ifFalse: [^dir , '/' , (DbLog segmentName: n)].
    paths isNil ifTrue: [paths := Array new: 256].
    (p := paths at: n) isNil ifTrue: [paths at: n put: (p := dir , '/' , (DbLog segmentName: n))].
    ^p
  ]
  lockPath [ ^lockFile ifNil: [dir , '/lock'] ]
  fsync: p [ sync ifTrue: [Fs fsync: p] ]
  corrupt: msg [ ^DbError signal: 'db: corrupt log: ' , msg ]
  "segments rendus par le GC"
  isGone: s [ ^gone notNil and: [gone includes: s] ]
  goneSegments [ ^gone isNil ifTrue: [#()] ifFalse: [gone asArray] ]
  "{premier commit. dernier commit} d'un segment rendu (lu sur le disque), ou nil"
  goneRangeOf: s [
    | p h |
    p := self pathOf: s.
    (Fs sizeAbs: p) = (DbLog header size + 15) ifFalse: [^nil].
    h := Fs readAbs: p at: DbLog header size size: 15.
    (h copyFrom: 1 to: 7) = DbLog goneMark ifFalse: [^nil].
    ^{(DbReader on: (h copyFrom: 8 to: 11)) uint32. (DbReader on: (h copyFrom: 12 to: 15)) uint32}
  ]
  noteGone: s [ (gone ifNil: [gone := Set new]) add: s ]
  "remplace le segment s (pas le dernier) par sa marque : premier et dernier commit qu'il avait
   (écrit à côté, fsync, renommé, fsync du répertoire)"
  retire: s first: c1 last: c2 [
    | p t w |
    s >= segments size ifTrue: [^DbError signal: 'db: the last segment is never retired'].
    p := self pathOf: s.
    t := p , '.gone'.
    w := DbWriter new.
    w raw: DbLog header; raw: DbLog goneMark; uint32: c1; uint32: c2.
    Fs write: t with: w contents.
    self fsync: t.
    Fs rename: t to: p.
    self fsync: dir.
    self noteGone: s.
  ]

  "--- réplication (89-dbstoneha.st)"
  "ajoute une trame reçue du coordinateur, au même emplacement que chez lui (segment s, position
   pos) : vérifiée (marque, somme, contenu, numéro qui suit) ; durable au retour"
  appendRaw: bytes segment: s position: pos [
    | n body f p |
    (bytes isString and: [bytes size >= 40]) ifFalse: [^DbError signal: 'db: bad replicated frame'].
    (bytes copyFrom: 1 to: 4) = DbLog magic ifFalse: [^DbError signal: 'db: bad replicated frame'].
    n := (DbReader on: (bytes copyFrom: 5 to: 8)) uint32.
    (n <= MaxFrame and: [bytes size = (n + 40)]) ifFalse: [^DbError signal: 'db: bad replicated frame'].
    body := bytes copyFrom: 9 to: n + 8.
    (DbLog sha256: body) = (bytes copyFrom: n + 9 to: n + 40) ifFalse: [^DbError signal: 'db: bad replicated frame'].
    f := DbFrame new.
    f readPayload: body keepBytes: false.
    f commit = (lastCommit + 1) ifFalse: [^DbError signal: 'db: replicated commit ' , f commit printString , ' after ' , lastCommit printString].
    (s = (segments size + 1) and: [pos = DbLog header size]) ifTrue: [self newSegment].
    (s = segments size and: [pos = endSize]) ifFalse: [^DbError signal: 'db: standby out of step (segment ' , s printString , ' position ' , pos printString , ')'].
    p := self pathOf: s.
    Fs append: p with: bytes.
    self fsync: p.
    endSize := pos + bytes size.
    lastCommit := f commit.
    ^f commit
  ]

  "--- reprise"
  "reprise sous le verrou exclusif : un autre processus peut être en train d'écrire une trame,
   qu'une coupure prendrait pour une fin déchirée"
  recover [
    (Fs exists: dir) ifFalse: [
      [Fs mkdir: dir] on: FileError do: [:e | (Fs isDirectory: dir) ifFalse: [e pass]].
      self fsync: (DbLog parentOf: dir)].
    Fs withLock: self lockPath exclusive: true do: [self recoverLocked]
  ]
  recoverLocked [
    | names last |
    names := (Fs names: dir) select: [:n | n size = 10 and: [n startsWith: 'log-']].
    segments := (names collect: [:n | (n copyFrom: 5 to: 10) asInteger]) asArray.
    segments sort: [:a :b | a <= b].
    1 to: segments size do: [:i | (segments at: i) = i ifFalse: [^self corrupt: 'missing segment ' , i printString]].
    lastCommit := 0.
    segments isEmpty ifTrue: [start := nil. ^self newSegment].
    last := segments last.
    "segments rendus par le GC (relus même quand le point de reprise les passe)"
    gone := nil.
    1 to: last - 1 do: [:k | (self goneRangeOf: k) isNil ifFalse: [self noteGone: k]].
    "point de reprise : son segment existe et contient sa position"
    (start notNil and: [(start at: 1) <= last and: [(Fs sizeAbs: (self pathOf: (start at: 1))) >= (start at: 2)]])
      ifFalse: [start := nil].
    start isNil ifTrue: [^segments do: [:s | self scanSegment: s last: s = last from: DbLog header size do: listener]].
    lastCommit := start at: 3.
    (start at: 1) to: last do: [:s |
      self scanSegment: s last: s = last from: (s = (start at: 1) ifTrue: [start at: 2] ifFalse: [DbLog header size]) do: listener]
  ]
  newSegment [
    | n p |
    n := segments size + 1.
    p := self pathOf: n.
    Fs write: p with: DbLog header.
    self fsync: p.
    self fsync: dir.
    segments := segments , {n}.
    endSize := DbLog header size
  ]
  "parcourt les trames du segment s ; dans le dernier, une fin déchirée est coupée"
  scanSegment: s last: isLast from: startPos do: aBlock [
    | p size pos f |
    p := self pathOf: s.
    size := Fs sizeAbs: p.
    (startPos = DbLog header size and: [size < DbLog header size]) ifTrue: [
      isLast ifFalse: [^self corrupt: 'short segment ' , s printString].
      "en-tête déchiré : segment réécrit vide"
      Fs write: p with: DbLog header.
      self fsync: p.
      ^endSize := DbLog header size].
    (Fs readAbs: p at: 0 size: DbLog header size) = DbLog header ifFalse: [^self corrupt: 'bad header in segment ' , s printString].
    (isLast not and: [self skipGone: s]) ifTrue: [^endSize := size].
    pos := startPos.
    [pos < size] whileTrue: [
      f := self frameAt: pos in: s size: size.
      f isNil ifTrue: [
        isLast ifFalse: [^self corrupt: 'bad frame in segment ' , s printString , ' at ' , pos printString].
        (self validFrameAfter: pos in: s size: size) ifTrue: [^self corrupt: 'bad frame before valid ones in segment ' , s printString].
        Fs truncate: p to: pos.
        self fsync: p.
        ^endSize := pos].
      f commit = (lastCommit + 1) ifFalse: [^self corrupt: 'commit ' , f commit printString , ' after ' , lastCommit printString].
      lastCommit := f commit.
      aBlock isNil ifFalse: [aBlock value: f].
      pos := pos + f size].
    endSize := size
  ]
  "segment rendu : ses commits sont passés sans trames (true), sinon false"
  skipGone: s [
    | r |
    r := self goneRangeOf: s.
    r isNil ifTrue: [^false].
    (lastCommit = 0 or: [(r at: 1) = (lastCommit + 1)]) ifFalse: [^self corrupt: 'retired segment ' , s printString , ' after commit ' , lastCommit printString].
    lastCommit := r at: 2.
    self noteGone: s.
    ^true
  ]
  "trame valide à la position pos du segment s (fichier de size octets), ou nil"
  frameAt: pos in: s size: size [ ^self frameAt: pos in: s size: size keep: keepBytes ]
  frameAt: pos in: s size: size keep: keep [
    | p h n body f sum ok |
    pos + 8 > size ifTrue: [^nil].
    p := self pathOf: s.
    h := Fs readAbs: p at: pos size: 8.
    (h copyFrom: 1 to: 4) = DbLog magic ifFalse: [^nil].
    n := (DbReader on: (h copyFrom: 5 to: 8)) uint32.
    (n > MaxFrame or: [pos + 8 + n + 32 > size]) ifTrue: [^nil].
    body := Fs readAbs: p at: pos + 8 size: n + 32.
    sum := body copyFrom: n + 1 to: n + 32.
    body := body copyFrom: 1 to: n.
    (DbLog sha256: body) = sum ifFalse: [^nil].
    f := DbFrame new.
    ([f readPayload: body keepBytes: keep. true] on: DbError do: [:e | false]) ifFalse: [^nil].
    f records do: [:r | r segment: s offset: pos + 8 + r offset. r commit: f commit].
    f segment: s position: pos size: n + 40.
    ^f
  ]
  "une trame valide (de numéro supérieur au dernier commit) commence-t-elle après pos ?"
  validFrameAfter: pos in: s size: size [
    | p at chunk i f |
    p := self pathOf: s.
    at := pos + 1.
    [at < size] whileTrue: [
      chunk := Fs readAbs: p at: at size: (1048576 min: size - at).
      i := chunk indexOfSubstring: DbLog magic startingAt: 1.
      [i > 0] whileTrue: [
        f := self frameAt: at + i - 1 in: s size: size.
        (f notNil and: [f commit > lastCommit]) ifTrue: [^true].
        i := chunk indexOfSubstring: DbLog magic startingAt: i + 1].
      "chevauchement : une marque coupée entre deux morceaux"
      at := at + chunk size - 3 max: at + 1.
      chunk size < 1048576 ifTrue: [at := size]].
    ^false
  ]

  "--- lecture"
  "chaque commit, dans l'ordre, depuis le début"
  framesDo: aBlock [ self framesFrom: 1 do: aBlock ]
  "chaque commit à partir du segment s (sans les octets des versions : keepBytes: false)"
  framesFrom: s do: aBlock [ self framesFrom: s position: DbLog header size after: 0 do: aBlock ]
  "chaque commit à partir de la position pos du segment s, le précédent étant le commit c"
  framesFrom: s position: pos after: c do: aBlock [
    | saved |
    saved := lastCommit.
    lastCommit := c.
    [s to: segments size do: [:i | self scanReadOnly: i from: (i = s ifTrue: [pos] ifFalse: [DbLog header size]) do: aBlock]]
      ensure: [lastCommit := saved]
  ]
  scanReadOnly: s from: startPos do: aBlock [
    | p size pos f |
    (s < segments size and: [self skipGone: s]) ifTrue: [^self].
    p := self pathOf: s.
    size := s = segments size ifTrue: [endSize] ifFalse: [Fs sizeAbs: p].
    pos := startPos.
    [pos < size] whileTrue: [
      f := self frameAt: pos in: s size: size.
      f isNil ifTrue: [^self corrupt: 'bad frame in segment ' , s printString , ' at ' , pos printString].
      lastCommit = 0 ifFalse: [f commit = (lastCommit + 1) ifFalse: [^self corrupt: 'commit order']].
      lastCommit := f commit.
      aBlock value: f.
      pos := pos + f size]
  ]
  "trames brutes depuis la position pos du segment s, la précédente étant le commit c : {segment.
   position. octets} (réplication, 89-dbstoneha.st) ; au plus n octets (une trame au moins), sans
   l'état du journal"
  rawFramesFrom: s position: pos after: c limit: n [
    | r total cur seg at size |
    r := OrderedCollection new. total := 0. cur := c. seg := s. at := pos.
    (seg >= 1 and: [seg <= segments size]) ifFalse: [^DbError signal: 'db: standby out of step (segment ' , s printString , ')'].
    [seg <= segments size] whileTrue: [
      (self isGone: seg) ifTrue: [^DbError signal: 'db: standby too far behind (segment ' , seg printString , ' was retired)'].
      size := seg = segments size ifTrue: [endSize] ifFalse: [Fs sizeAbs: (self pathOf: seg)].
      [at < size] whileTrue: [| f |
        f := self frameAt: at in: seg size: size keep: false.
        "le journal est bon (relu à l'ouverture) : c'est la position du secours qui ne l'est pas"
        f isNil ifTrue: [^DbError signal: 'db: standby out of step (segment ' , seg printString , ' position ' , at printString , ')'].
        f commit = (cur + 1) ifFalse: [^DbError signal: 'db: standby out of step (commit ' , f commit printString , ' after ' , cur printString , ')'].
        (r notEmpty and: [total + f size > n]) ifTrue: [^r asArray].
        r add: {seg. at. Fs readAbs: (self pathOf: seg) at: at size: f size}.
        total := total + f size.
        cur := f commit.
        at := at + f size].
      seg := seg + 1.
      at := DbLog header size].
    ^r asArray
  ]
  "toutes les trames encore dans le journal (segments rendus sautés), sans leurs octets ni l'état
   du journal (audit : 89-dbstonesec.st)"
  readFramesDo: aBlock [
    | last end |
    last := segments size.
    end := endSize.
    1 to: last do: [:s |
      (self isGone: s) ifFalse: [| p size pos f |
        p := self pathOf: s.
        size := s = last ifTrue: [end] ifFalse: [Fs sizeAbs: p].
        pos := DbLog header size.
        [pos < size] whileTrue: [
          f := self frameAt: pos in: s size: size keep: false.
          f isNil ifTrue: [^self corrupt: 'bad frame in segment ' , s printString , ' at ' , pos printString].
          aBlock value: f.
          pos := pos + f size]]]
  ]
  "trames du segment s, qui n'est pas le dernier, sans leurs octets (GC de la base : sans toucher à
   l'état du journal, que les commits continuent d'utiliser)"
  framesIn: s do: aBlock [
    | p size pos f prev |
    ((self isGone: s) or: [s >= segments size]) ifTrue: [^self].
    p := self pathOf: s.
    size := Fs sizeAbs: p.
    pos := DbLog header size.
    prev := nil.
    [pos < size] whileTrue: [
      f := self frameAt: pos in: s size: size keep: false.
      f isNil ifTrue: [^self corrupt: 'bad frame in segment ' , s printString , ' at ' , pos printString].
      (prev isNil or: [f commit = (prev + 1)]) ifFalse: [^self corrupt: 'commit order'].
      prev := f commit.
      aBlock value: f.
      pos := pos + f size]
  ]
  keepBytes: aBoolean [ keepBytes := aBoolean ]
  "octets d'une version relue (emplacement d'un DbLogRecord)"
  bytesOf: aRecord [
    (gone notNil and: [gone includes: aRecord segment]) ifTrue: [^DbError signal: 'db: version collected (oid ' , aRecord oid printString , ')'].
    ^Fs readAbs: (self pathOf: aRecord segment) at: aRecord offset size: aRecord size
  ]

  "--- plusieurs processus (étape 8)"
  "bloc appelé avec chaque trame lue par catchUp (commits des autres processus)"
  listener: aBlock [ listener := aBlock ]
  "lit les trames ajoutées depuis (par d'autres processus), sans verrou : s'arrête à une trame
   incomplète (en cours d'écriture, ou déchirée par la mort de son auteur) ; suit les nouveaux
   segments ; rend le nombre de trames lues"
  catchUp [
    | n s p size f more |
    n := 0.
    more := true.
    [more] whileTrue: [
      s := segments last.
      p := self pathOf: s.
      size := Fs sizeAbs: p.
      [endSize < size and: [(f := self frameAt: endSize in: s size: size) notNil]] whileTrue: [
        f commit = (lastCommit + 1) ifFalse: [^self corrupt: 'commit ' , f commit printString , ' after ' , lastCommit printString].
        lastCommit := f commit.
        endSize := endSize + f size.
        n := n + 1.
        listener isNil ifFalse: [listener value: f]].
      more := endSize >= size and: [self nextSegmentReady].
      more ifTrue: [
        segments := segments , {s + 1}.
        endSize := DbLog header size]].
    ^n
  ]
  "le segment suivant existe-t-il avec son en-tête ?"
  nextSegmentReady [
    | p |
    p := self pathOf: segments size + 1.
    (Fs exists: p) ifFalse: [^false].
    (Fs sizeAbs: p) < DbLog header size ifTrue: [^false].
    ^(Fs readAbs: p at: 0 size: DbLog header size) = DbLog header
  ]
  "aBlock sous le verrou exclusif, journal rattrapé et fin déchirée (auteur mort) coupée"
  writeLocked: aBlock [
    ^Fs withLock: self lockPath exclusive: true do: [
      self catchUp.
      self cutTornTail.
      aBlock value]
  ]
  "verrou exclusif du journal tenu au-delà d'un bloc (bail du coordinateur, 89-dbstone.st) : rendu
   par release"
  holdLock [ ^Fs lock: self lockPath exclusive: true timeoutMs: 10000 ]
  cutTornTail [
    | p s size |
    s := segments last.
    p := self pathOf: s.
    size := Fs sizeAbs: p.
    size = endSize ifTrue: [^self].
    (self validFrameAfter: endSize in: s size: size) ifTrue: [^self corrupt: 'bad frame before valid ones in segment ' , s printString].
    Fs truncate: p to: endSize.
    self fsync: p
  ]

  "--- écriture"
  "écrit le commit (numéro et heure attribués) ; durable au retour ; rend la trame placée"
  append: aFrame [ ^self writeLocked: [self appendLocked: aFrame] ]
  "sous writeLocked: (journal rattrapé)"
  appendLocked: aFrame [
    | pl body w at p pos |
    p := self pathOf: segments last.
    aFrame commit: lastCommit + 1.
    aFrame time isNil ifTrue: [aFrame time: (Fs wallClock at: 1)].
    pl := aFrame payload.
    body := pl key.
    body size > MaxFrame ifTrue: [^DbError signal: 'db: commit too large'].
    (endSize > DbLog header size and: [endSize + body size + 40 > segmentLimit]) ifTrue: [
      self newSegment.
      p := self pathOf: segments last].
    w := DbWriter new.
    w raw: DbLog magic; uint32: body size; raw: body; raw: (DbLog sha256: body).
    pos := endSize.
    Fs append: p with: w contents.
    self fsync: p.
    at := pl value.
    aFrame records doWithIndex: [:r :i | r segment: segments last offset: pos + 8 + (at at: i). r commit: aFrame commit].
    aFrame segment: segments last position: pos size: w size.
    endSize := pos + w size.
    lastCommit := aFrame commit.
    ^aFrame
  ]
  printOn: aStream [ aStream nextPutAll: 'DbLog('; nextPutAll: dir; nextPutAll: ', commit '; print: lastCommit; nextPut: $) ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Crypto DbClassInfo DbError FileError Fs Object OrderedCollection Set String"
