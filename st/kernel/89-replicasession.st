"Session répliquée (plan Croquet, étape 4 ; docs/journal/croquet.md) : chaque participant a sa
 réplique (ReplicaWorld) du même modèle, nourrie par le flot d'une salle du réflecteur
 (ReflectorClient : natif, ou la page par le relais, adresse 'reflector:').

   s := ReplicatedSession join: 'salle' at: 'reflector:'.      (ou on: unReflectorClient)
   s load: 'Object subclass: Compteur [ … replicaInput: m [ … ] ]'.  s model: 'Compteur'.
   s submit: #(#ajoute 5).                       (une entrée : dans toutes les répliques)
   s outputs.  s nextOutputTimeoutMs: 1000.      (ce que la réplique a publié : Replica publish:)
   s close.

 Le premier participant d'une salle crée la réplique (copie du modèle des conteneurs, heure de
 l'accueil). Les suivants ne partent pas d'une mémoire commune (chaque hôte a la sienne) : ils
 reprennent l'instantané de la réplique d'un participant déjà là. L'arrivant demande l'instantané
 (envoi direct #want) au plus ancien présent ; celui-ci, entre deux événements du flot, prend
 l'instantané de sa réplique au repos et l'envoie par morceaux (envois directs), avec le numéro
 du dernier événement appliqué ; l'arrivant garde le flot reçu depuis son arrivée, reprend
 l'instantané, puis applique les événements suivants. Un participant qui n'a pas encore sa
 réplique répond #busy : l'arrivant demande au suivant (puis recommence au premier).

 Flot : une entrée (message, Wire de {#in. entrée}) va à la réplique à l'heure du réflecteur ;
 un top, une arrivée, un départ font seulement avancer l'heure. Envois directs : $w (demande),
 $b (occupé), $s numéro début total octets (morceau de l'instantané, compressé par la VM).

 Empreintes périodiques (étape 5) : après chaque événement dont le numéro est un multiple de
 digestEvery (600 par défaut, 0 : jamais), chaque participant demande l'empreinte de sa réplique
 (au même point du flot partout) et la met dans le flot (Wire de {#digest. numéro. empreinte} :
 la réplique n'y voit qu'un top). La référence est le plus ancien présent : un participant dont
 l'empreinte diffère de la sienne a divergé (divergences, lastError) ; il jette sa réplique et
 reprend l'instantané d'un autre, comme un arrivant."

"présence d'un participant (outils réseau, #148) : application, curseur (ligne et colonne, à
 partir de 0), sélection {ligne. colonne. ligne. colonne} ou nil, élément choisi (chemin d'indices,
 plan partagé) ou nil. Venue d'un pair : vérifiée et bornée (fromWire: rend nil sinon) ; une
 valeur forgée ne fait que s'afficher mal"
Object subclass: SessionPresence [
  | app row col selection path |
  SessionPresence class >> maxBytes [ ^1024 ]
  SessionPresence class >> maxIndex [ ^1000000 ]
  SessionPresence class >> app: aString row: r col: c selection: sel path: aPath [
    ^self new setApp: aString row: r col: c selection: sel path: aPath
  ]
  SessionPresence class >> app: aString row: r col: c [ ^self app: aString row: r col: c selection: nil path: nil ]
  SessionPresence class >> app: aString path: aPath [ ^self app: aString row: 0 col: 0 selection: nil path: aPath ]
  setApp: aString row: r col: c selection: sel path: aPath [ app := aString. row := r. col := c. selection := sel. path := aPath ]
  app [ ^app ]
  row [ ^row ]
  col [ ^col ]
  selection [ ^selection ]
  path [ ^path ]
  wire [ ^{#p. app. row. col. selection. path} ]
  sameAs: other [ ^other wire = self wire ]
  "nil si m n'est pas une présence bien formée et bornée"
  SessionPresence class >> fromWire: m [
    | ok idx |
    idx := [:x | x isInteger and: [x between: 0 and: self maxIndex]].
    ((m isKindOf: Array) and: [m size = 6 and: [m first = #p]]) ifFalse: [^nil].
    ((m at: 2) isString and: [(m at: 2) size <= 32]) ifFalse: [^nil].
    ((idx value: (m at: 3)) and: [idx value: (m at: 4)]) ifFalse: [^nil].
    ok := (m at: 5) isNil or: [((m at: 5) isKindOf: Array) and: [(m at: 5) size = 4 and: [(m at: 5) allSatisfy: idx]]].
    ok ifFalse: [^nil].
    ok := (m at: 6) isNil or: [((m at: 6) isKindOf: Array) and: [(m at: 6) size <= 32 and: [(m at: 6) allSatisfy: idx]]].
    ok ifFalse: [^nil].
    ^self app: (m at: 2) asString row: (m at: 3) col: (m at: 4) selection: (m at: 5) path: (m at: 6)
  ]
  "couleur d'un participant (la même chez tous : d'après son numéro)"
  SessionPresence class >> colors [ ^#(#red #green #yellow #blue #magenta #cyan) ]
  SessionPresence class >> colorOf: id [ ^self colors at: id \\ self colors size + 1 ]
  SessionPresence class >> colorIndexOf: id [ ^id \\ self colors size + 1 ]
  printOn: aStream [
    aStream nextPutAll: 'présence '; nextPutAll: app; nextPutAll: ' '; print: row; nextPut: $:; print: col.
    selection isNil ifFalse: [aStream nextPutAll: ' sélection '; print: selection].
    path isNil ifFalse: [aStream nextPutAll: ' élément '; print: path]
  ]
]

Object subclass: ReplicatedSession [
  | client replica lock state lastSeq buffer candidates snapKey snapFrom snapGot chunk lastError
    others digestEvery digests divergences sending key asks initial readyAt room peerDigests resyncs events lastTime recorder
    presence myPresence presenceBlocks |
  "aRoom : 'salle', ou 'salle#secret' (étape 9) : tout ce qui passe par le réflecteur est alors
   chiffré par une clé tirée du secret (le réflecteur ne voit que le nom de la salle)"
  ReplicatedSession class >> join: aRoom at: anAddress [ ^self join: aRoom at: anAddress digestEvery: nil ]
  ReplicatedSession class >> on: aReflectorClient [ ^self new setClient: aReflectorClient ]
  "période des empreintes posée avant le premier événement (la même pour tous les participants)"
  ReplicatedSession class >> join: aRoom at: anAddress digestEvery: n [
    | i name s |
    i := aRoom indexOf: $#.
    name := i = 0 ifTrue: [aRoom] ifFalse: [aRoom copyFrom: 1 to: i - 1].
    s := self new.
    n isNil ifFalse: [s digestEvery: n].
    i = 0 ifFalse: [s key: (Crypto keyFor: (aRoom copyFrom: i + 1 to: aRoom size) room: name)].
    s room: name.
    ^s setClient: (ReflectorClient connect: anAddress room: name)
  ]
  "persistance (étape 9) : la salle reprend la session gardée aString (savedData, gardé où l'on
   veut : fichier, base objet) si ce participant y arrive le premier ; sinon il arrive comme
   d'habitude (l'état est celui des présents). WorldError si aString n'est pas une session lisible
   (autre clé, altérée)"
  ReplicatedSession class >> resume: aRoom at: anAddress data: aString [
    | i name s |
    i := aRoom indexOf: $#.
    name := i = 0 ifTrue: [aRoom] ifFalse: [aRoom copyFrom: 1 to: i - 1].
    s := self new.
    i = 0 ifFalse: [s key: (Crypto keyFor: (aRoom copyFrom: i + 1 to: aRoom size) room: name)].
    s initial: aString.
    s room: name.
    ^s setClient: (ReflectorClient connect: anAddress room: name)
  ]
  initial: aString [
    | d |
    (aString isString and: [aString size > 16]) ifFalse: [^WorldError signal: 'session gardée illisible'].
    "chiffrée par morceaux (croquet-session2) : gardée scellée, chaque morceau ouvert en la versant"
    (key notNil and: [(self sealedChunksIn: aString) notNil]) ifTrue: [^initial := aString].
    d := self open: aString.
    (d notNil and: [(d copyFrom: 1 to: 16) = 'croquet-session1']) ifFalse: [
      ^WorldError signal: 'session gardée illisible'].
    "en-tête compris : versé à la VM par morceaux (pas de seconde copie de plusieurs Mo)"
    initial := d
  ]
  "l'instantané gardé, versé à la VM : son numéro ; en clair (croquet-session1) après ses 16 octets
   d'en-tête, sinon chaque morceau scellé ouvert à son tour (croquet-session2)"
  initialSnapshot [
    | k off full |
    k := ReplicaWorld snapshotNew.
    (initial copyFrom: 1 to: 16) = 'croquet-session1' ifTrue: [
      off := 17.
      [off <= initial size] whileTrue: [| e |
        e := off + 1048575 min: initial size.
        ReplicaWorld snapshotAppend: k data: (initial copyFrom: off to: e).
        off := e + 1].
      ^k].
    full := self sealedChunkSize.
    off := 1.
    [off <= initial size] whileTrue: [| p |
      p := self open: (initial copyFrom: off to: (off + full - 1 min: initial size)).
      ReplicaWorld snapshotAppend: k data: (p copyFrom: 33 to: p size).
      off := off + full].
    ^k
  ]
  "--- session gardée chiffrée (croquet-session2) : l'instantané coupé en morceaux de savedChunk
   octets, chacun scellé à part avec un en-tête de 32 octets (croquet-session2, son numéro, leur
   nombre : un morceau déplacé, retiré ou ajouté ne s'ouvre pas à sa place) ; ni le clair entier
   ni une seconde copie de la session en mémoire, à l'écriture comme à la reprise (sceller d'un
   bloc tenait deux copies de 19 Mo : tas des harnais plein sous le JIT). Morceaux sous 64 Ko :
   ils restent dans la jeune génération"
  savedChunk [ ^32768 ]
  "taille d'un morceau scellé plein (le dernier peut être plus court)"
  sealedChunkSize [ ^self savedChunk + 32 + ((self seal: 'x') size - 1) ]
  chunkDigits: n [ | t | t := n printString. ^(String new: 8 - t size withAll: $0) , t ]
  "nombre de morceaux d'une session gardée croquet-session2 dont chacun s'ouvre à sa place, nil sinon"
  sealedChunksIn: aString [
    | full off k count |
    full := self sealedChunkSize.
    off := 1.
    k := 0.
    [off <= aString size] whileTrue: [| p |
      p := self open: (aString copyFrom: off to: (off + full - 1 min: aString size)).
      (p notNil and: [p size >= 32 and: [(p copyFrom: 1 to: 16) = 'croquet-session2'
        and: [(p copyFrom: 17 to: 24) = (self chunkDigits: k)
        and: [count isNil or: [(p copyFrom: 25 to: 32) = count]]]]]) ifFalse: [^nil].
      count := p copyFrom: 25 to: 32.
      off := off + full.
      k := k + 1].
    ^(count notNil and: [count = (self chunkDigits: k)]) ifTrue: [k] ifFalse: [nil]
  ]
  "l'état de la réplique à garder : instantané compressé ; scellé par la clé de la salle s'il y en a
   une, par morceaux (Fs write: chemin with: session savedData)"
  savedData [
    | n r |
    lock critical: [
      state = #ready ifFalse: [^WorldError signal: 'pas de réplique à garder'].
      "(complet : repris par un autre processus, dont le modèle n'est pas le même)"
      n := replica takeFullSnapshot.
      r := replica].
    ^[key isNil ifTrue: [self plainSaved: r size: n] ifFalse: [self sealedSaved: r size: n]]
      ensure: [r dropSnapshot]
  ]
  "(un instantané fait des Mo : une seule chaîne de la taille exacte, remplie par morceaux, sans
    flux qui double ni copie de son contenu)"
  plainSaved: r size: n [
    | buf off |
    buf := String new: 16 + n.
    buf primReplaceFrom: 1 to: 16 with: 'croquet-session1' startingAt: 1.
    off := 0.
    [off < n] whileTrue: [| bytes |
      "(morceaux de 16 Ko : plus gros, ils vont droit dans l'ancien tas et s'y accumulent jusqu'à
       la fin du marquage, en plus de la session : tas plein sous le JIT dans les harnais)"
      bytes := r snapshotAt: off size: 16384.
      buf primReplaceFrom: 17 + off to: 16 + off + bytes size with: bytes startingAt: 1.
      off := off + bytes size].
    ^buf
  ]
  sealedSaved: r size: n [
    | count out off pos k |
    count := (n + self savedChunk - 1) quo: self savedChunk.
    count := count max: 1.
    out := String new: n + (count * (self sealedChunkSize - self savedChunk)).
    off := 0.
    pos := 1.
    k := 0.
    [k < count] whileTrue: [| bytes sealed |
      bytes := r snapshotAt: off size: self savedChunk.
      sealed := self seal: 'croquet-session2' , (self chunkDigits: k) , (self chunkDigits: count) , bytes.
      out primReplaceFrom: pos to: pos + sealed size - 1 with: sealed startingAt: 1.
      pos := pos + sealed size.
      off := off + bytes size.
      k := k + 1].
    ^out
  ]
  "clé de la salle (hexadécimal, 32 octets), posée avant setClient: ; nil : rien de chiffré"
  key: aHex [ key := aHex ]
  isEncrypted [ ^key notNil ]
  "ce qui part et ce qui arrive ; un message qu'on ne peut pas ouvrir (autre clé, altéré) : nil,
   le même pour tous ceux qui ont la clé (un top pour la réplique)"
  seal: aString [ ^key isNil ifTrue: [aString] ifFalse: [Crypto seal: aString key: key] ]
  open: aString [ ^key isNil ifTrue: [aString] ifFalse: [Crypto open: aString key: key] ]
  setClient: aClient [
    NetWatch register: self.
    client := aClient.
    lock := Semaphore forMutualExclusion.
    buffer := OrderedCollection new.
    "morceaux de l'instantané : assez petits pour que leurs copies (lecture, trame, chiffrement,
     cadrage) meurent dans la nursery ; à 200 Ko, celles qu'une collecte mineure trouvait vivantes
     débordaient des survivants (256 Ko dans la page) et mouraient dans l'ancien tas : sous un tas
     de page presque plein, le GC passait pour emballé (wasm/session-smoke.mjs) ; pas 32 Ko : sous
     la variante à petits pas du GC (ST_GC_STEP=200 ST_GC_YOUNG=65536), l'arrivée par instantané
     dépassait 30 s virtuelles et les sessions répliquées des tests ne finissaient plus"
    chunk := 65536.
    digestEvery isNil ifTrue: [digestEvery := 600].
    digests := Dictionary new.
    divergences := 0.
    peerDigests := Dictionary new. resyncs := 0. events := 0. lastTime := client time.
    lastSeq := client nextSeq - 1.
    "les autres présents, du plus ancien au plus récent"
    others := (client members reject: [:p | p = client id]) asOrderedCollection.
    client members size = 1
      ifTrue: [self becomeFirst: client time]
      ifFalse: [
        state := #joining.
        candidates := others copy.
        self askNext].
    "chaque événement traité par le lecteur du flot lui-même, dans l'ordre : ce qui n'est pas encore
     lu attend dans le système (un instantané de plusieurs Mo ne s'entasse pas dans le tas)"
    client onEvent: [:e | lock critical: [self event: e]]
  ]
  "#joining (en attente de l'instantané), #ready, #closed"
  state [ ^state ]
  isReady [ ^state = #ready ]
  client [ ^client ]
  replica [ ^replica ]
  "numéro du dernier événement du flot appliqué à la réplique"
  lastSeq [ ^lastSeq ]
  "taille des morceaux de l'instantané (octets)"
  chunkSize: n [ chunk := n ]
  "période des empreintes, en événements du flot (0 : aucune ; la même pour tous les participants)"
  digestEvery: n [ digestEvery := n ]
  digestEvery [ ^digestEvery ]
  "nombre de divergences constatées (chacune suivie d'une reprise)"
  divergences [ ^divergences ]
  "âge de la réplique en ms (depuis sa création ou la reprise de son instantané ; outils réseau,
   #140), nil sans réplique"
  replicaAgeMs [ ^readyAt isNil ifTrue: [nil] ifFalse: [Delay millisecondClock - readyAt] ]
  "empreintes de la réplique : numéro -> empreinte (les dernières)"
  digests [ ^digests ]
  "--- pour les outils (outils réseau, #145)"
  "nom de la salle (nil pour une session faite par on:)"
  room [ ^room ]
  room: aString [ room := aString ]
  "empreintes des autres participants : numéro du participant -> (numéro du flot -> empreinte), les
   8 dernières de chacun"
  peerDigests [ ^peerDigests ]
  "reprises de la réplique (après une divergence)"
  resyncs [ ^resyncs ]
  "événements du flot reçus (débit), heure du réflecteur du dernier (µs)"
  eventCount [ ^events ]
  reflectorTime [ ^lastTime ]
  "les participants présents, du plus ancien au plus récent (celui-ci compris)"
  participants [ ^(others asArray , (Array with: client id)) asSortedCollection asArray ]
  "comparaison des empreintes tout de suite : une entrée du flot ({#check}, un top pour la réplique)
   après laquelle chaque participant prend l'empreinte de sa réplique, au même point du flot"
  checkNow [ self post: (Wire encode: #(#check)) ]
  "--- enregistrement du flot (outils réseau, #147 : voyage dans le temps)"
  "commence à enregistrer : instantané de la réplique au repos (au numéro du flot où il est pris),
   puis chaque événement appliqué, jusqu'à maxEvents (au-delà : l'enregistrement s'arrête, plein)"
  startRecording: maxEvents [
    | n buf off rec |
    lock critical: [
      state = #ready ifFalse: [^WorldError signal: 'pas de réplique à enregistrer'].
      n := replica takeSnapshot.
      [buf := String new: n.
       off := 0.
       [off < n] whileTrue: [| bytes |
         bytes := replica snapshotAt: off size: 16384.
         buf primReplaceFrom: 1 + off to: off + bytes size with: bytes startingAt: 1.
         off := off + bytes size]]
        ensure: [replica dropSnapshot].
      rec := SessionRecording snapshot: buf seq: lastSeq time: lastTime max: maxEvents.
      rec room: room participant: client id.
      recorder := rec].
    ^rec
  ]
  "le dernier enregistrement (en cours ou arrêté), ou nil"
  recording [ ^recorder ]
  isRecording [ ^recorder notNil and: [recorder isStopped not] ]
  "arrête d'enregistrer : l'enregistrement (gardé, recording le rend encore)"
  stopRecording [
    recorder isNil ifFalse: [recorder stop: 'arrêté'].
    ^recorder
  ]
  "--- entrées"
  submit: anInput [ client submit: (self seal: (Wire encode: {#in. anInput})) ]
  load: aString [ self submit: {#load. aString} ]
  model: aClassName [ self submit: {#model. aClassName} ]
  eval: aString [ self submit: {#eval. aString} ]
  "--- sorties de la réplique"
  outputs [ ^replica isNil ifTrue: [#()] ifFalse: [replica outputs] ]
  "la prochaine publication (au plus ms), nil sinon ; sans réplique (en attente de l'instantané),
   attend ms quand même : un lecteur en boucle ne tourne pas à vide"
  nextOutputTimeoutMs: ms [
    | r |
    r := replica.
    r isNil ifTrue: [(Delay forMilliseconds: ms) wait. ^nil].
    ^r nextOutputTimeoutMs: ms
  ]
  "attend d'avoir la réplique (au plus ms) ; vrai si elle est là"
  waitReadyMs: ms [
    | k |
    k := 0.
    [state = #joining and: [k < ms]] whileTrue: [(Delay forMilliseconds: 10) wait. k := k + 10].
    ^state = #ready
  ]
  close [
    client close.
    replica isNil ifFalse: [replica kill].
    state := #closed
  ]

  "--- le flot, un événement à la fois (processus du lecteur, sous lock)"
  event: e [
    e first = #end ifTrue: [^state := #closed].
    [self handle: e] on: Error do: [:x | lastError := x messageText]
  ]
  "dernière erreur du traitement du flot (nil : aucune)"
  lastError [ ^lastError ]
  handle: e [
    | k |
    k := e first.
    k = #direct ifTrue: [^(self open: (e at: 3)) ifNotNil: [:d | self direct: d from: (e at: 2)]].
    (#(#message #tick #arrived #departed) includes: k) ifFalse: [^self].
    k = #arrived ifTrue: [(e at: 4) = client id ifFalse: [
      others addLast: (e at: 4).
      "l'arrivant n'a pas la présence des autres : la nôtre lui est envoyée"
      myPresence isNil ifFalse: [self sendPresenceTo: (e at: 4)]]].
    k = #departed ifTrue: [self departed: (e at: 4)].
    events := events + 1.
    lastTime := e at: 3.
    state = #joining ifTrue: [^buffer add: e].
    self apply: e
  ]
  "un événement du flot à la réplique (ceux déjà dans l'instantané sont sautés)"
  apply: e [
    | m b in |
    (e at: 2) <= lastSeq ifTrue: [^self].
    lastSeq := e at: 2.
    e first = #message ifFalse: [
      recorder isNil ifFalse: [recorder note: lastSeq at: (e at: 3) input: nil].
      replica tick: (e at: 3). ^self checkpoint].
    b := self open: (e at: 5).
    m := b ifNotNil: [:x | [Wire decode: x] on: WireError do: [:err | nil]].
    in := (m isKindOf: Array) and: [m size = 2 and: [m first = #in]].
    "enregistrement (voyage dans le temps) : les octets Wire de l'entrée, relus au rejeu"
    recorder isNil ifFalse: [recorder note: lastSeq at: (e at: 3) input: (in ifTrue: [b] ifFalse: [nil])].
    in
      ifTrue: [replica input: (m at: 2) at: (e at: 3)]
      ifFalse: [replica tick: (e at: 3)].
    "une divergence reprend la réplique : plus d'empreinte à prendre"
    ((m isKindOf: Array) and: [m size = 3 and: [m first = #digest]]) ifTrue: [
      self note: (m at: 3) at: (m at: 2) from: (e at: 4).
      (self compare: (m at: 3) at: (m at: 2) from: (e at: 4)) ifFalse: [^self]].
    ((m isKindOf: Array) and: [m size = 1 and: [m first = #check]]) ifTrue: [^self digestNow].
    self checkpoint
  ]
  "empreinte d'un autre participant (outils) : les 8 dernières de chacun"
  note: d at: k from: p [
    | t |
    (p = client id or: [(k isKindOf: Integer) not]) ifTrue: [^self].
    t := peerDigests at: p ifAbsent: [peerDigests at: p put: Dictionary new].
    t at: k put: d.
    t size > 8 ifTrue: [t removeKey: (t keys inject: k into: [:a :b | a min: b])]
  ]
  "après l'événement lastSeq : empreinte si c'est un multiple de la période"
  checkpoint [
    (digestEvery > 0 and: [lastSeq \\ digestEvery = 0]) ifFalse: [^self].
    self digestNow
  ]
  "empreinte de la réplique après l'événement lastSeq, gardée et mise dans le flot (les 8 dernières
   périodes ; sans période, les 8 dernières)"
  digestNow [
    | d |
    d := replica digest.
    digests at: lastSeq put: d.
    digestEvery > 0
      ifTrue: [digests keys do: [:k | k < (lastSeq - (8 * digestEvery)) ifTrue: [digests removeKey: k]]]
      ifFalse: [[digests size > 8] whileTrue: [digests removeKey: (digests keys inject: lastSeq into: [:a :b | a min: b])]].
    self post: (Wire encode: {#digest. lastSeq. d})
  ]
  "le lecteur du flot n'attend jamais un envoi : un autre processus envoie (sinon, sous une forte
   charge, il attendrait que le réflecteur lise, le réflecteur qu'il lise, et rien n'avancerait)"
  post: aString [ [client submit: (self seal: aString)] fork ]
  send: aString to: p [ client send: (self seal: aString) to: p ]
  "empreinte d du participant p au numéro k : comparée à la nôtre si p est la référence (le plus
   ancien présent, les numéros croissant avec l'arrivée ; la référence ne se compare à personne) ;
   faux après une divergence (la réplique est alors reprise)"
  compare: d at: k from: p [
    | mine |
    (others notEmpty and: [others first = p and: [p < client id]]) ifFalse: [^true].
    mine := digests at: k ifAbsent: [^true].
    mine = d ifTrue: [^true].
    divergences := divergences + 1.
    lastError := 'divergence au numéro ' , k printString.
    NetWatch notify: #divergence source: self detail: k.
    self resync.
    ^false
  ]
  "réplique jetée ; instantané demandé aux autres, comme un arrivant"
  resync [
    resyncs := resyncs + 1.
    "la réplique est jetée : l'enregistrement s'arrête (son instantané ne vaut plus)"
    recorder isNil ifFalse: [recorder stop: 'réplique reprise'].
    replica isNil ifFalse: [replica kill. replica := nil].
    digests := Dictionary new.
    buffer := OrderedCollection new.
    state := #joining.
    candidates := others copy.
    self askNext
  ]
  "premier de la salle (à l'accueil, ou tous les autres partis pendant l'attente d'un instantané) :
   la réplique créée à l'heure us (ou reprise de la session gardée), puis le flot gardé depuis
   l'arrivée"
  becomeFirst: us [
    replica := initial isNil
      ifTrue: [ReplicaWorld at: us seed: us]
      ifFalse: [ReplicaWorld fromSnapshot: self initialSnapshot].
    "la session gardée ne sert qu'une fois"
    initial := nil.
    self abandonSnapshot.
    digests := Dictionary new.
    state := #ready.
    readyAt := Delay millisecondClock.
    buffer do: [:e | self apply: e].
    buffer := OrderedCollection new
  ]
  departed: p [
    others remove: p ifAbsent: [nil].
    peerDigests removeKey: p ifAbsent: [nil].
    (presence notNil and: [(presence removeKey: p ifAbsent: [nil]) notNil]) ifTrue: [self presenceChanged: p].
    candidates isNil ifFalse: [candidates remove: p ifAbsent: [nil]].
    "réplique à l'heure du premier événement gardé (jamais après ceux qu'elle va recevoir)"
    (state = #joining and: [others isEmpty])
      ifTrue: [^self becomeFirst: (buffer isEmpty ifTrue: [client time] ifFalse: [buffer first at: 3])].
    (state = #joining and: [snapFrom = p]) ifTrue: [self abandonSnapshot. self askNext]
  ]
  "--- présence (outils réseau, #148) : état de vue d'un participant (où est son curseur, ce qu'il a
   choisi), envoyé directement à chacun, jamais dans le flot : il n'entre pas dans la réplique, ne
   compte pas dans les empreintes et ne peut pas faire diverger. Ce qu'un pair envoie est vérifié
   (SessionPresence fromWire:) et borné ; une présence mal formée est ignorée"
  "publie la présence de ce participant : SessionPresence app: … row: … col: … selection: …"
  publishPresence: aPresence [
    | data |
    (myPresence notNil and: [myPresence sameAs: aPresence]) ifTrue: [^self].
    myPresence := aPresence.
    data := 'v' , (Wire encode: aPresence wire).
    others asArray do: [:p | [self send: data to: p] on: Error do: [:e | nil]]
  ]
  myPresence [ ^myPresence ]
  sendPresenceTo: p [ [self send: 'v' , (Wire encode: myPresence wire) to: p] fork ]
  "présence des autres : participant → SessionPresence"
  presence [ ^presence isNil ifTrue: [Dictionary new] ifFalse: [presence copy] ]
  "aBlock reçoit le numéro d'un participant dont la présence a changé (processus du lecteur)"
  onPresence: aBlock [ presenceBlocks isNil ifTrue: [presenceBlocks := OrderedCollection new]. presenceBlocks add: aBlock ]
  presence: aString from: p [
    | m v |
    (others includes: p) ifFalse: [^self].
    aString size > SessionPresence maxBytes ifTrue: [^self].
    m := [Wire decode: aString from: 2] on: Error do: [:e | ^self].
    v := SessionPresence fromWire: m.
    v isNil ifTrue: [^self].
    presence isNil ifTrue: [presence := Dictionary new].
    presence at: p put: v.
    self presenceChanged: p
  ]
  presenceChanged: p [
    presenceBlocks isNil ifFalse: [presenceBlocks do: [:b | [b value: p] on: Error do: [:e | nil]]]
  ]

  "--- arrivée par instantané"
  "demande l'instantané au candidat suivant ; sans réponse en 10 s (un présent qui n'a pas la clé
   ne lit pas la demande), au suivant"
  askNext [
    | mine |
    candidates isEmpty ifTrue: [^state := #closed].
    snapFrom := candidates removeFirst.
    candidates addLast: snapFrom.
    asks := (asks ifNil: [0]) + 1.
    mine := asks.
    "(avec l'empreinte de notre modèle : un pair de même modèle envoie un instantané en delta)"
    self send: 'w' , (ReplicaWorld baseFingerprint ifNil: ['']) to: snapFrom.
    [(Delay forMilliseconds: 10000) wait.
     lock critical: [(state = #joining and: [asks = mine and: [snapKey isNil]]) ifTrue: [self askNext]]] fork
  ]
  abandonSnapshot [
    snapKey isNil ifFalse: [ReplicaWorld snapshotForget: snapKey].
    snapKey := nil. snapGot := 0
  ]
  direct: aString from: p [
    aString isEmpty ifTrue: [^self].
    aString first = $v ifTrue: [^self presence: aString from: p].
    aString first = $w ifTrue: [^self sendSnapshotTo: p want: (aString copyFrom: 2 to: aString size)].
    (aString first = $b and: [state = #joining and: [p = snapFrom]]) ifTrue: [
      self abandonSnapshot.
      ^[(Delay forMilliseconds: 20) wait. lock critical: [state = #joining ifTrue: [self askNext]]] fork].
    "un morceau du pair qui envoie, ou le premier d'un pair demandé avant (sans morceau en 10 s,
     la demande était passée au suivant : ses morceaux étaient ignorés, et chaque tour redemandait un
     instantané à l'envoyeur lent, sans fin)"
    (aString first = $s and: [state = #joining and: [p = snapFrom or: [snapKey isNil]]]) ifTrue: [^self chunk: aString from: p]
  ]
  "l'instantané est pris ici, entre deux événements (au numéro lastSeq) ; ses morceaux partent d'un
   autre processus (le lecteur n'attend pas un envoi), un seul envoi à la fois (sinon : occupé)"
  sendSnapshotTo: p [ ^self sendSnapshotTo: p want: '' ]
  "want : l'empreinte du modèle du demandeur (32 octets, ou vide : pair plus ancien) ; la même que celle
   du nôtre, l'instantané part en delta (quelques centaines de Ko au lieu de 18 Mo), sinon complet"
  sendSnapshotTo: p want: aString [
    | n seq r |
    (state = #ready and: [sending ~~ true]) ifFalse: [^[self send: 'b' to: p] fork].
    n := (aString size = 32 and: [aString = ReplicaWorld baseFingerprint])
      ifTrue: [replica takeSnapshot]
      ifFalse: [replica takeFullSnapshot].
    seq := lastSeq.
    r := replica.
    sending := true.
    [| off |
     off := 0.
     [[off < n] whileTrue: [| bytes |
       bytes := r snapshotAt: off size: chunk.
       self send: 's' , (ReflectorFrame u64: seq) , (ReflectorFrame u64: off) , (ReflectorFrame u64: n) , bytes to: p.
       off := off + bytes size]]
       ensure: [[r dropSnapshot] on: Error do: [:e | nil]. sending := false]] fork
  ]
  chunk: aString from: p [
    | seq off total |
    aString size >= 25 ifFalse: [^self].
    seq := ReflectorFrame in: aString at: 2 count: 8.
    off := ReflectorFrame in: aString at: 10 count: 8.
    total := ReflectorFrame in: aString at: 18 count: 8.
    (p ~= snapFrom and: [off ~= 0]) ifTrue: [^self].
    off = 0 ifTrue: [self abandonSnapshot. snapFrom := p. snapKey := ReplicaWorld snapshotNew].
    (snapKey isNil or: [off ~= snapGot]) ifTrue: [^self].
    snapGot := ReplicaWorld snapshotAppend: snapKey data: (aString copyFrom: 26 to: aString size).
    snapGot >= total ifTrue: [self install: seq]
  ]
  install: seq [
    initial := nil.
    replica := ReplicaWorld fromSnapshot: snapKey.
    snapKey := nil.
    lastSeq := seq.
    digests := Dictionary new.
    state := #ready.
    readyAt := Delay millisecondClock.
    buffer do: [:e | self apply: e].
    buffer := OrderedCollection new
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Crypto Delay Dictionary Error Integer NetWatch Object OrderedCollection ReflectorClient ReflectorFrame
  ReplicaWorld Semaphore SessionRecording String Wire WireError WorldError"
