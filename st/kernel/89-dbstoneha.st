"Base objet serveur, étape 9 (#293) : réplication, secours à chaud, restauration à un instant.

 DbStandby on: rép following: facette    secours : copie du journal du coordinateur, trame par
                                         trame, au même emplacement (segment, position) que chez
                                         lui ; un répertoire vide part du premier commit
 standby pull                            rattrape (rend le nombre de commits reçus)
 standby start / stop                    suit en continu (processus, toutes les interval ms)
 standby db                              lectures à chaud (sessions de la base du secours)
 standby promote                         devient le coordinateur (DbStone) : les clients s'y
                                         rattachent par db reconnect: (DbStoneLog access: refuse
                                         un coordinateur à qui manquent des commits déjà vus)
 ObjectDB restore: rép to: dest commit: c | tag: nom | time: secondes
                                         copie de la base telle qu'au commit c (ou à l'étiquette,
                                         ou au dernier commit d'avant l'heure) ; pas avant
                                         restorableFrom (dernier commit quand le GC a rendu un
                                         segment : les versions relogées sont avant lui)

 Les trames sont celles du coordinateur, octet pour octet (marque, somme, numéro qui suit
 vérifiés à l'ajout) : les emplacements des versions sont les mêmes des deux côtés, ceux que les
 clients ont en cache restent bons après une bascule. Droits : seuls l'administrateur et le
 groupe 'replication' lisent les trames brutes (tout le contenu). Après un compactage hors ligne
 (compact:, commits renumérotés) ou un segment rendu que le secours n'a pas encore lu, le secours
 repart d'une copie (ObjectDB backup:to: ou un répertoire vide). Le secours ne doit pas recevoir
 de commits à lui avant promote : la trame suivante du coordinateur serait refusée."

ObjectDB extend [
  "--- restauration à un instant"
  restorablePath [ ^dir , '/restorable' ]
  "premier commit auquel la base peut être restaurée"
  restorableFrom [
    | t |
    (Fs exists: self restorablePath) ifFalse: [^0].
    t := (Fs read: self restorablePath) trimSeparators.
    ^(t notEmpty and: [t allSatisfy: [:ch | ch isDigit]]) ifTrue: [t asInteger ifNil: [0]] ifFalse: [0]
  ]
  noteRestorableFrom: h [
    | t |
    h <= self restorableFrom ifTrue: [^self].
    t := self restorablePath , '.tmp'.
    Fs write: t with: h printString.
    Fs fsync: t.
    Fs rename: t to: self restorablePath.
    Fs fsync: dir
  ]
]

ObjectDB class extend [
  restore: aDirectory to: aDestination commit: c [ ^self restore: aDirectory to: aDestination at: [:v | c] ]
  restore: aDirectory to: aDestination tag: aName [
    ^self restore: aDirectory to: aDestination at: [:v | v tags at: aName ifAbsent: [^DbError signal: 'db: unknown tag ' , aName printString]]
  ]
  "dernier commit validé au plus tard à l'heure t (secondes, horloge des trames)"
  restore: aDirectory to: aDestination time: t [
    ^self restore: aDirectory to: aDestination at: [:v | | c |
      c := 0.
      v log readFramesDo: [:f | (f meta ~= 'gc-move' and: [f time <= t]) ifTrue: [c := f commit]].
      c]
  ]
  "aBlock : le commit voulu, d'après la vue v de la base (sous le verrou d'écriture)"
  restore: aDirectory to: aDestination at: aBlock [
    | p d v r |
    p := Fs absolute: aDirectory.
    d := Fs absolute: aDestination.
    (Fs isDirectory: p) ifFalse: [^DbError signal: 'db: no database in ' , p].
    (Fs exists: d) ifTrue: [^DbError signal: 'db: restore destination exists: ' , d].
    v := self newOn: p readOnly: true shared: true.
    r := DbReport title: 'restauration de ' , p , ' dans ' , d.
    [v log writeLocked: [| c |
      c := aBlock value: v.
      (c isInteger and: [c >= 0 and: [c <= v log lastCommit]]) ifFalse: [^DbError signal: 'db: no commit ' , c printString].
      c < v restorableFrom ifTrue: [^DbError signal: 'db: commit ' , c printString , ' is before the retention horizon (' , v restorableFrom printString , ')'].
      self copyLogOf: v upTo: c to: d into: r]] ensure: [v close].
    ^r
  ]
  "segments jusqu'à la fin du commit c (le dernier coupé là), sans les points de reprise (ils
   peuvent désigner la suite) ; étiquettes d'avant c, utilisateurs et droits"
  copyLogOf: v upTo: c to: d into: r [
    | gen dgen last end bytes tags w |
    gen := v generationDirectory.
    last := 1. end := DbLog header size.
    c > 0 ifTrue: [v log readFramesDo: [:f | f commit = c ifTrue: [last := f segment. end := f position + f size]]].
    Fs mkdir: d.
    Fs fsync: (DbLog parentOf: d).
    dgen := d.
    gen = v directory ifFalse: [
      dgen := d , '/' , (Fs basename: gen).
      Fs mkdir: dgen.
      Fs fsync: d].
    bytes := 0.
    1 to: last do: [:s | | n |
      n := DbLog segmentName: s.
      bytes := bytes + (self copyFile: gen , '/' , n to: dgen , '/' , n limit: (s = last ifTrue: [end] ifFalse: [nil]))].
    Fs fsync: dgen.
    gen = v directory ifFalse: [
      Fs write: d , '/CURRENT' with: (Fs basename: gen).
      Fs fsync: d , '/CURRENT'.
      Fs fsync: d].
    #('security' 'policies.log') do: [:n |
      (Fs exists: v directory , '/' , n) ifTrue: [bytes := bytes + (self copyFile: v directory , '/' , n to: d , '/' , n limit: nil)]].
    tags := OrderedCollection new.
    v tags keysAndValuesDo: [:k :x | x <= c ifTrue: [tags add: k -> x]].
    tags isEmpty ifFalse: [
      w := WriteStream on: String new.
      tags do: [:a | w nextPutAll: a value printString; nextPut: $ ; nextPutAll: a key; nextPut: (Character value: 10)].
      Fs write: d , '/tags' with: w contents.
      Fs fsync: d , '/tags'].
    Fs fsync: d.
    r stat: 'commit' put: c.
    r stat: 'segments' put: last.
    r stat: 'octets' put: bytes
  ]
  "copie par morceaux de 4 Mo, synchronisée, des n premiers octets (nil : tout)"
  copyFile: src to: dst limit: n [
    | size pos |
    size := Fs size: src.
    n isNil ifFalse: [size := size min: n].
    Fs write: dst with: ''.
    pos := 0.
    [pos < size] whileTrue: [| chunk |
      chunk := Fs read: src at: pos size: (4194304 min: size - pos).
      Fs append: dst with: chunk.
      pos := pos + chunk size].
    Fs fsync: dst.
    ^size
  ]
]

DbStone extend [
  "trames brutes après la position {segment. position. commit} d'un secours : {dernier commit.
   trames} ; au plus 4 Mo"
  replicateFrom: aPosition for: aClient [
    | u |
    u := self userOf: aClient.
    (u isNil or: [u groups includes: 'replication']) ifFalse: [^DbError signal: 'db: replication denied'].
    (aPosition isArray and: [aPosition size = 3 and: [aPosition allSatisfy: [:x | x isInteger and: [x >= 0]]]])
      ifFalse: [^DbError signal: 'db: bad request'].
    ^mutex critical: [
      self checkOpen.
      db critical: [
        {db lastCommit. db log rawFramesFrom: (aPosition at: 1) position: (aPosition at: 2) after: (aPosition at: 3) limit: 4194304}]]
  ]
]

DbStoneAccess extend [
  replicateFrom: aPosition [ ^stone replicateFrom: aPosition for: client ]
]

Object subclass: DbStandby [
  | dir writer access process running interval lastError received db promoted |
  DbStandby class >> on: aDirectory following: anAccess [ ^self new setDir: aDirectory access: anAccess ]
  setDir: aDirectory access: anAccess [
    dir := Fs absolute: aDirectory.
    access := anAccess.
    interval := 200.
    received := 0.
    (Fs exists: dir) ifFalse: [Fs mkdir: dir. Fs fsync: (DbLog parentOf: dir)].
    writer := DbLog open: (ObjectDB generationDirOf: dir) lockPath: dir , '/lock' after: nil
  ]
  directory [ ^dir ]
  lastCommit [ ^writer isNil ifTrue: [promoted] ifFalse: [writer lastCommit] ]
  received [ ^received ]
  lastError [ ^lastError ]
  interval: ms [ interval := ms ]
  isRunning [ ^running == true ]
  "où le secours en est : {segment. position. commit}"
  position [ ^{writer segments size. writer endSize. writer lastCommit} ]
  call: aBlock [
    | r |
    r := [aBlock value: access] on: BrokenPromise do: [:e | ^self failed: e].
    (Promise isPromise: r) ifTrue: [r := [r wait] on: BrokenPromise do: [:e | ^self failed: e]].
    ^r
  ]
  failed: aBrokenPromise [
    | why |
    why := [aBrokenPromise reason messageText] on: Error do: [:e | aBrokenPromise messageText].
    why isString ifFalse: [why := why printString].
    ^DbError signal: ((why startsWith: 'db: ') ifTrue: [why] ifFalse: ['db: coordinator: ' , why])
  ]
  "rattrape le coordinateur ; rend le nombre de commits reçus"
  pull [
    | n r |
    writer isNil ifTrue: [^DbError signal: 'db: standby was promoted'].
    n := 0.
    [r := self call: [:a | a replicateFrom: self position].
     (r isArray and: [r size = 2 and: [(r at: 1) isInteger and: [(r at: 2) isArray]]])
       ifFalse: [^DbError signal: 'db: bad answer from the coordinator'].
     (r at: 2) isEmpty ifFalse: [
       Fs withLock: writer lockPath exclusive: true do: [
         (r at: 2) do: [:e |
           (e isArray and: [e size = 3 and: [(e at: 1) isInteger and: [(e at: 2) isInteger and: [(e at: 3) isString]]]])
             ifFalse: [^DbError signal: 'db: bad answer from the coordinator'].
           writer appendRaw: (e at: 3) segment: (e at: 1) position: (e at: 2).
           n := n + 1]]].
     writer lastCommit < (r at: 1) and: [(r at: 2) notEmpty]] whileTrue.
    received := received + n.
    ^n
  ]
  "suit le coordinateur dans un processus ; une panne est notée (lastError) et réessayée"
  start [
    running == true ifTrue: [^self].
    running := true.
    process := [
      [running] whileTrue: [| n |
        n := [self pull] on: DbError do: [:e | lastError := e messageText. 0].
        n = 0 ifTrue: [(Delay forMilliseconds: interval) wait]]] newProcess.
    process name: 'secours ' , dir.
    process resume
  ]
  stop [ running := false. process := nil ]
  "lectures à chaud (la base du répertoire, qui relit les trames ajoutées à chaque transaction)"
  db [ ^(db isNil or: [db isClosed]) ifTrue: [db := ObjectDB open: dir] ifFalse: [db] ]
  "devient le coordinateur : ce qui reste à lire est lu si le coordinateur répond encore"
  promote [
    | stone |
    self stop.
    [self pull] on: DbError do: [:e | lastError := e messageText].
    promoted := writer lastCommit.
    writer := nil.
    access := nil.
    stone := DbStone on: dir.
    ^stone
  ]
  printOn: aStream [ aStream nextPutAll: 'DbStandby('; nextPutAll: dir; nextPutAll: ', commit '; print: self lastCommit; nextPut: $) ]
]
"requires: Array BrokenPromise Character DbError DbLog DbReport DbStone DbStoneAccess Delay Error Fs Object ObjectDB OrderedCollection Promise
  String WriteStream"
