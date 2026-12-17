"Base objet serveur, étape 6 (#290) : GC de la base en ligne, rétention de l'historique, nettoyage
 du journal par segments.

 GC (collectGarbage) :
 - marquage, sans verrou, à l'instantané S (le dernier commit au départ) : objets atteignables
   depuis la racine (oid 1) dans les versions visibles à S ; pendant ce temps les commits
   continuent, leurs oids sont notés (gcWritten) et l'instantané S est gardé (oldestSnapshot) ;
 - balayage, sous le verrou des commits, court : candidats = objets non atteints dont la dernière
   version est d'avant S ; ceux que désigne une version écrite depuis S (et ce qu'ils désignent)
   sont gardés ; rien n'est rendu si une session a encore un instantané d'avant S (elle pourrait
   tenir un candidat) ; les autres sont rendus par un commit de versions vides (méta 'gc'), par
   lots, le verrou rendu entre deux lots. Un objet rendu encore tenu en mémoire par une session
   et rangé de nouveau est réécrit à son commit (resurrect:) ; un stub d'un objet rendu : DbError.

 Nettoyage du journal (dans le même appel, ou compactLog) : les segments se rendent dans l'ordre,
 du plus ancien, jamais le dernier. Un segment se rend quand aucune de ses versions n'est plus
 visible à l'horizon H (min du plus ancien instantané, du dernier commit moins la rétention en
 commits, des étiquettes) ni plus récente que la rétention en secondes ; une version qui est encore
 la dernière de son objet est d'abord relogée (commit 'gc-move', même contenu : pas un conflit pour
 les sessions qui l'ont lue) et le segment se rend à un passage suivant, quand H a dépassé ce
 commit. Avant de rendre : point de reprise (après le segment), puis la place du segment est rendue
 processus Unix sur la base) : sinon le nettoyage est sauté (rapport).

 Au coordinateur (DbStone collectGarbage) : même chose, chaque passage sous verrou hors d'un bail
 d'écriture, les commits du GC servis aux clients comme les autres."

"rapport d'un GC"
Object subclass: DbGcReport [
  | snapshot reached candidates kept freed waited moved retired bytesBefore bytesAfter markMs lockMs skipped reachedSet
    scanned |
  reachedSet [ ^reachedSet ] reachedSet: aSet [ reachedSet := aSet ]
  "oid -> dernier commit dont les versions ont été regardées par gcRescue:"
  scanned [ ^scanned ifNil: [scanned := Dictionary new] ]
  snapshot [ ^snapshot ] snapshot: n [ snapshot := n ]
  reached [ ^reached ] reached: n [ reached := n ]
  candidates [ ^candidates ] candidates: n [ candidates := n ]
  "candidats gardés parce qu'une version écrite pendant le marquage les désigne"
  kept [ ^kept ] kept: n [ kept := n ]
  freed [ ^freed ifNil: [0] ] freed: n [ freed := n ]
  "rien rendu : une session a un instantané d'avant le marquage"
  waited [ ^waited == true ] waited: aBoolean [ waited := aBoolean ]
  moved [ ^moved ifNil: [0] ] moved: n [ moved := n ]
  retired [ ^retired ifNil: [#()] ] retired: anArray [ retired := anArray ]
  bytesBefore [ ^bytesBefore ] bytesBefore: n [ bytesBefore := n ]
  bytesAfter [ ^bytesAfter ] bytesAfter: n [ bytesAfter := n ]
  markMs [ ^markMs ] markMs: n [ markMs := n ]
  "plus longue tenue du verrou des commits (ms)"
  lockMs [ ^lockMs ifNil: [0] ] lockMs: n [ lockMs := self lockMs max: n ]
  "raison d'un nettoyage du journal sauté, ou nil"
  skipped [ ^skipped ] skipped: aString [ skipped := aString ]
  printOn: aStream [
    aStream nextPutAll: 'DbGcReport(reached '; print: reached;
      nextPutAll: ' freed '; print: self freed;
      nextPutAll: ' moved '; print: self moved;
      nextPutAll: ' retired '; print: self retired size; nextPut: $)
  ]
]

"rétention de l'historique : versions gardées au-delà de ce que les sessions lisent"
Object subclass: DbRetention [
  | commits seconds |
  "les N derniers commits restent lisibles (restauration à un instant, étape 9)"
  commits [ ^commits ifNil: [0] ]
  commits: n [ commits := n ]
  "les versions plus récentes que tant de secondes restent"
  seconds [ ^seconds ]
  seconds: n [ seconds := n ]
]

ObjectDB extend [
  retention [ ^retention ifNil: [retention := DbRetention new] ]

  "--- étiquettes : versions nommées, gardées (fichier tags : « commit nom » par ligne)"
  tagsPath [ ^dir , '/tags' ]
  tags [
    | d |
    d := Dictionary new.
    stone isNil ifFalse: [^d].
    (Fs exists: self tagsPath) ifFalse: [^d].
    (Fs read: self tagsPath) splitLines do: [:l | | i |
      i := l indexOf: $ .
      i > 1 ifTrue: [d at: (l copyFrom: i + 1 to: l size) put: (l copyFrom: 1 to: i - 1) asInteger]].
    ^d
  ]
  "nomme le dernier commit ; rend son numéro"
  tag: aName [
    | d |
    (aName isString and: [aName notEmpty and: [(aName includes: (Character value: 10)) not]]) ifFalse: [^DbError signal: 'db: bad tag name'].
    stone isNil ifFalse: [^DbError signal: 'db: tags are kept by the coordinator'].
    ^self critical: [
      d := self tags.
      d at: aName put: log lastCommit.
      self writeTags: d.
      log lastCommit]
  ]
  untag: aName [
    | d |
    ^self critical: [d := self tags. d removeKey: aName ifAbsent: [nil]. self writeTags: d. d size]
  ]
  writeTags: aDictionary [
    | w t |
    w := WriteStream on: String new.
    (aDictionary keys asSortedCollection: [:a :b | a <= b]) do: [:k |
      w nextPutAll: (aDictionary at: k) printString; nextPut: $ ; nextPutAll: k; nextPut: (Character value: 10)].
    t := self tagsPath , '.tmp'.
    Fs write: t with: w contents.
    Fs fsync: t.
    Fs rename: t to: self tagsPath.
    Fs fsync: dir
  ]
  "horizon : aucune version qui n'est plus visible à H ne sert encore"
  gcHorizon [
    | h |
    h := self oldestSnapshot.
    h := h min: log lastCommit - self retention commits.
    self tags do: [:c | h := h min: c].
    ^h
  ]

  "--- GC"
  "GC complet : rend les objets inatteignables puis nettoie le journal ; rend un DbGcReport"
  collectGarbage [ ^self collectGarbageLocking: [:aBlock | self critical: [log writeLocked: aBlock]] ]
  "idem, chaque passage sous le verrou que donne aLocker (coordinateur : hors d'un bail)"
  collectGarbageLocking: aLocker [
    | report |
    stone isNil ifFalse: [^DbError signal: 'db: the garbage collector runs at the coordinator'].
    readOnly ifTrue: [^DbError signal: 'db: read-only database'].
    report := DbGcReport new.
    report bytesBefore: self logBytes.
    self gcMark: report locking: aLocker.
    self gcSweep: report locking: aLocker.
    self compactLog: report locking: aLocker.
    report bytesAfter: self logBytes.
    ^report
  ]
  logBytes [ ^ObjectDB logBytesIn: log directory ]
  "objets qui existent (sans ceux que le GC a rendus)"
  liveCount [ | n | n := 0. self latestRecordsDo: [:oid :r | n := n + 1]. ^n ]
  "aBlock sous le verrou, durée notée"
  gcLocked: aBlock with: aLocker report: aReport [
    | t r |
    r := aLocker value: [
      t := Delay clock.
      [aBlock value] ensure: [aReport lockMs: Delay clock - t // 1000.]].
    ^r
  ]
  gcMark: aReport locking: aLocker [
    | s t seen queue codec |
    self gcLocked: [
      gcSnapshot := log lastCommit.
      gcWritten := Set new] with: aLocker report: aReport.
    s := gcSnapshot.
    aReport snapshot: s.
    t := Delay clock.
    codec := DbCodec on: schema.
    seen := Set new.
    queue := OrderedCollection new.
    queue add: 1.
    [[queue isEmpty] whileFalse: [| oid r |
       oid := queue removeFirst.
       (seen includes: oid) ifFalse: [
         r := self recordFor: oid at: s.
         (r notNil and: [r isFreed not]) ifTrue: [
           seen add: oid.
           (codec refsIn: (self bytesOf: r)) do: [:x | (seen includes: x) ifFalse: [queue add: x]]]]]]
      ifCurtailed: [gcSnapshot := nil. gcWritten := nil].
    aReport reached: seen size; reachedSet: seen; markMs: Delay clock - t // 1000.
    ^seen
  ]
  gcSweep: aReport locking: aLocker [
    | s seen cands |
    s := gcSnapshot.
    seen := aReport reachedSet.
    aReport reachedSet: nil.
    "candidats : dernière version d'avant S, non atteints ; les pages, puis les oids du delta (relevés
     sous le verrou, regardés sans lui : un objet écrit depuis est dans gcWritten), sans verrou"
    cands := Dictionary new.
    [| keys |
     pages keysAndValuesDo: [:oid :r | (r commit <= s and: [r isFreed not and: [(seen includes: oid) not]]) ifTrue: [cands at: oid put: r commit]].
     keys := self gcLocked: [delta keys] with: aLocker report: aReport.
     keys do: [:oid | | r |
       r := Smalltalk withoutInterrupts: [self latestRecord: oid].
       (r notNil and: [r commit <= s and: [r isFreed not and: [(seen includes: oid) not]]])
         ifTrue: [cands at: oid put: r commit]
         ifFalse: [cands removeKey: oid ifAbsent: [nil]]].
     aReport candidates: cands size.
     self gcLocked: [
       gcSnapshot := nil.
       "une session d'avant S pourrait tenir un candidat"
       self oldestSnapshot < s ifTrue: [aReport waited: true. cands := Dictionary new]] with: aLocker report: aReport.
     aReport freed: 0.
     "par lots, le verrou rendu entre deux (chaque lot regarde d'abord les commits d'entre-temps)"
     self gcFree: cands report: aReport locking: aLocker]
      ensure: [gcSnapshot := nil. gcWritten := nil]
  ]
  "candidats désignés par une version écrite depuis S (et ce qu'ils désignent) : gardés"
  gcRescue: cands since: s report: aReport [
    | codec queue n w |
    codec := DbCodec on: schema.
    queue := OrderedCollection new.
    n := cands size.
    w := gcWritten.
    gcWritten := Set new.
    w do: [:oid | | l from |
      cands removeKey: oid ifAbsent: [nil].
      "(versions déjà regardées à un lot précédent : pas relues)"
      from := aReport scanned at: oid ifAbsent: [s].
      l := delta at: oid ifAbsent: [nil].
      l isNil
        ifTrue: [| r | r := self latestRecord: oid. (r notNil and: [r isFreed not and: [r commit > from]]) ifTrue: [queue addAll: (codec refsIn: (self bytesOf: r))]]
        ifFalse: [l do: [:r | (r commit > from and: [r isFreed not]) ifTrue: [queue addAll: (codec refsIn: (self bytesOf: r))]]].
      aReport scanned at: oid put: log lastCommit].
    [queue isEmpty] whileFalse: [| oid r |
      oid := queue removeFirst.
      (cands includesKey: oid) ifTrue: [
        cands removeKey: oid.
        r := self latestRecord: oid.
        (r notNil and: [r isFreed not]) ifTrue: [queue addAll: (codec refsIn: (self bytesOf: r))]]].
    aReport kept: (aReport kept ifNil: [0]) + (n - cands size)
  ]
  "versions vides pour les candidats (oid -> commit de leur dernière version), par lots de 256 ;
   sous le verrou, aucune lecture de l'index : tout objet écrit depuis S est dans gcWritten, et
   gcRescue: l'a déjà retiré des candidats"
  gcFree: cands report: aReport locking: aLocker [
    | oids i |
    oids := cands keys asSortedCollection asArray.
    i := 1.
    [i <= oids size] whileTrue: [| j |
      j := i + 255 min: oids size.
      self gcLocked: [| f |
        self gcRescue: cands since: aReport snapshot report: aReport.
        f := DbFrame new.
        f meta: 'gc'.
        i to: j do: [:k | | oid |
          oid := oids at: k.
          (cands includesKey: oid) ifTrue: [f addOid: oid prev: (cands at: oid) bytes: '']].
        f records isEmpty ifFalse: [
          log appendLocked: f.
          "(pas de point de reprise sous le verrou du GC : le prochain commit l'écrira)"
          self noteFrame: f.
          aReport freed: aReport freed + f records size]] with: aLocker report: aReport.
      i := j + 1]
  ]

  "--- nettoyage du journal"
  compactLog [ | r | r := DbGcReport new. ^self compactLog: r locking: [:aBlock | self critical: [log writeLocked: aBlock]] ]
  compactLog: aReport locking: aLocker [
    | s more moved r |
    more := true.
    moved := nil.
    [more] whileTrue: [
      s := (1 to: log segments size - 1) detect: [:k | (log isGone: k) not] ifNone: [nil].
      r := s isNil ifTrue: [false] ifFalse: [self gcSegment: s report: aReport locking: aLocker].
      "relogé : le segment est repris une fois (sans session plus ancienne, il se rend aussitôt)"
      more := r == true or: [r == #moved and: [moved ~= s]].
      moved := r == #moved ifTrue: [s] ifFalse: [nil]].
    ^aReport
  ]
  "rend le segment s s'il peut l'être (true), reloge ses versions encore vivantes (#moved), ou
   false"
  gcSegment: s report: aReport locking: aLocker [
    | h old frames moving blocked c1 c2 done |
    h := self gcHorizon.
    old := self retention seconds isNil ifTrue: [nil] ifFalse: [(Fs wallClock at: 1) - self retention seconds].
    frames := OrderedCollection new.
    log framesIn: s do: [:f | frames add: f].
    frames isEmpty ifTrue: [^false].
    c1 := frames first commit. c2 := frames last commit.
    "commits plus récents que l'horizon ou que la rétention : on s'arrête là"
    (c2 > h or: [old notNil and: [(frames detect: [:f | f time > old] ifNone: [nil]) notNil]]) ifTrue: [^false].
    moving := OrderedCollection new.
    blocked := false.
    frames do: [:f | f records do: [:r | | v last |
      last := self latestRecord: r oid.
      (last notNil and: [last segment = s and: [last offset = r offset]])
        ifTrue: [r isFreed ifFalse: [moving add: r]]
        ifFalse: [
          v := self recordFor: r oid at: h.
          "visible à l'horizon : encore lue ; inconnue : prudence"
          (v notNil and: [v commit > r commit]) ifFalse: [
            (last notNil and: [last commit <= h and: [last commit > r commit]]) ifFalse: [blocked := true]]]]].
    blocked ifTrue: [^false].
    moving isEmpty ifFalse: [self gcMove: moving report: aReport locking: aLocker. ^#moved].
    "rendu : les formes déclarées dans le segment le sont de nouveau plus loin (une relecture
     complète du journal doit les trouver), point de reprise (il ne doit rien lire dans le
     segment), puis la marque"
    done := self gcLocked: [
      (self exclusiveDo: [| infos |
        infos := OrderedCollection new.
        frames do: [:f | infos addAll: f infos].
        infos isEmpty ifFalse: [| f |
          f := DbFrame new.
          f meta: 'gc-move'.
          f infos: (infos collect: [:i | schema infoAt: i id]).
          log appendLocked: f.
          self noteFrame: f].
        self writeCheckpoint.
        "restauration à un instant (89-dbstoneha.st) : plus possible avant ce commit (les
         versions relogées depuis le segment sont dans des trames d'avant lui)"
        self noteRestorableFrom: log lastCommit.
        log retire: s first: c1 last: c2]) ifFalse: [aReport skipped: 'database used by another process'. false] ifTrue: [true]]
      with: aLocker report: aReport.
    done ifTrue: [aReport retired: aReport retired , {s}].
    ^done
  ]
  "nouvelles versions, même contenu, pour les dernières versions d'un segment à rendre"
  gcMove: records report: aReport locking: aLocker [
    | i |
    i := 1.
    [i <= records size] whileTrue: [| f sz |
      self gcLocked: [
        f := DbFrame new.
        f meta: 'gc-move'.
        sz := 0.
        [i <= records size and: [sz < 1048576]] whileTrue: [| r last |
          r := records at: i.
          last := self latestRecord: r oid.
          (last notNil and: [last segment = r segment and: [last offset = r offset]]) ifTrue: [| b |
            b := log bytesOf: r.
            f addOid: r oid prev: r commit bytes: b.
            sz := sz + b size].
          i := i + 1].
        f records isEmpty ifFalse: [
          log appendLocked: f.
          "(pas de point de reprise sous le verrou du GC : le prochain commit l'écrira)"
          self noteFrame: f.
          aReport moved: aReport moved + f records size]] with: aLocker report: aReport]
  ]
  "aBlock avec l'accès exclusif aux fichiers de la base (aucun autre processus Unix) ; false sinon"
  exclusiveDo: aBlock [
    | x |
    users isNil
      ifTrue: [
        x := Fs tryLock: dir , '/users' exclusive: true.
        x isNil ifTrue: [^false].
        [aBlock value] ensure: [x release].
        ^true].
    users release.
    x := Fs tryLock: dir , '/users' exclusive: true.
    ^[x isNil
       ifTrue: [false]
       ifFalse: [[aBlock value] ensure: [x release]. true]]
      ensure: [users := Fs lock: dir , '/users' exclusive: false timeoutMs: 10000]
  ]
  "r (dernière version, plus récente que le commit v) n'est-elle qu'un relogement de la version v ?"
  movedSince: v record: r [
    | p |
    r isMoved ifFalse: [^false].
    r prev = v ifTrue: [^true].
    p := self recordFor: r oid at: r prev.
    ^p notNil and: [p commit = r prev and: [p ~~ r and: [self movedSince: v record: p]]]
  ]
]

DbSession extend [
  "objet rendu par le GC de la base mais encore tenu par cette session : sa version en mémoire est
   réécrite (il redevient atteignable par ce commit) ; un stub n'a pas de contenu : DbError"
  resurrect: x oid: o work: work [
    x dbIsStub ifTrue: [^DbError signal: 'db: reference to a collected object (oid ' , o printString , ')'].
    (work includes: o) ifFalse: [work add: o].
    touched add: o
  ]
]

"requires: Array Character DbCodec DbError DbFrame DbSession Delay Dictionary Fs Object ObjectDB OrderedCollection Set Smalltalk
  String WriteStream"


