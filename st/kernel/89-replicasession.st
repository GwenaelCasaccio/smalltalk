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

Object subclass: ReplicatedSession [
  | client replica lock state lastSeq buffer candidates snapKey snapFrom snapGot chunk lastError
    others digestEvery digests divergences sending |
  ReplicatedSession class >> join: aRoom at: anAddress [ ^self on: (ReflectorClient connect: anAddress room: aRoom) ]
  ReplicatedSession class >> on: aReflectorClient [ ^self new setClient: aReflectorClient ]
  "période des empreintes posée avant le premier événement (la même pour tous les participants)"
  ReplicatedSession class >> join: aRoom at: anAddress digestEvery: n [
    ^self new digestEvery: n; setClient: (ReflectorClient connect: anAddress room: aRoom)
  ]
  setClient: aClient [
    client := aClient.
    lock := Semaphore forMutualExclusion.
    buffer := OrderedCollection new.
    chunk := 200000.
    digestEvery isNil ifTrue: [digestEvery := 600].
    digests := Dictionary new.
    divergences := 0.
    lastSeq := client nextSeq - 1.
    "les autres présents, du plus ancien au plus récent"
    others := (client members reject: [:p | p = client id]) asOrderedCollection.
    client members size = 1
      ifTrue: [replica := ReplicaWorld at: client time seed: client time. state := #ready]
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
  "nombre de divergences constatées (chacune suivie d'une reprise)"
  divergences [ ^divergences ]
  "empreintes de la réplique : numéro -> empreinte (les dernières)"
  digests [ ^digests ]
  "--- entrées"
  submit: anInput [ client submit: (Wire encode: {#in. anInput}) ]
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
    k = #direct ifTrue: [^self direct: (e at: 3) from: (e at: 2)].
    (#(#message #tick #arrived #departed) includes: k) ifFalse: [^self].
    k = #arrived ifTrue: [(e at: 4) = client id ifFalse: [others addLast: (e at: 4)]].
    k = #departed ifTrue: [self departed: (e at: 4)].
    state = #joining ifTrue: [^buffer add: e].
    self apply: e
  ]
  "un événement du flot à la réplique (ceux déjà dans l'instantané sont sautés)"
  apply: e [
    | m |
    (e at: 2) <= lastSeq ifTrue: [^self].
    lastSeq := e at: 2.
    e first = #message ifFalse: [replica tick: (e at: 3). ^self checkpoint].
    m := [Wire decode: (e at: 5)] on: WireError do: [:x | nil].
    ((m isKindOf: Array) and: [m size = 2 and: [m first = #in]])
      ifTrue: [replica input: (m at: 2) at: (e at: 3)]
      ifFalse: [replica tick: (e at: 3)].
    "une divergence reprend la réplique : plus d'empreinte à prendre"
    ((m isKindOf: Array) and: [m size = 3 and: [m first = #digest]])
      ifTrue: [(self compare: (m at: 3) at: (m at: 2) from: (e at: 4)) ifFalse: [^self]].
    self checkpoint
  ]
  "après l'événement lastSeq : empreinte si c'est un multiple de la période"
  checkpoint [
    | d |
    (digestEvery > 0 and: [lastSeq \\ digestEvery = 0]) ifFalse: [^self].
    d := replica digest.
    digests at: lastSeq put: d.
    digests keys do: [:k | k < (lastSeq - (8 * digestEvery)) ifTrue: [digests removeKey: k]].
    self post: (Wire encode: {#digest. lastSeq. d})
  ]
  "le lecteur du flot n'attend jamais un envoi : un autre processus envoie (sinon, sous une forte
   charge, il attendrait que le réflecteur lise, le réflecteur qu'il lise, et rien n'avancerait)"
  post: aString [ [client submit: aString] fork ]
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
    self resync.
    ^false
  ]
  "réplique jetée ; instantané demandé aux autres, comme un arrivant"
  resync [
    replica isNil ifFalse: [replica kill. replica := nil].
    digests := Dictionary new.
    buffer := OrderedCollection new.
    state := #joining.
    candidates := others copy.
    self askNext
  ]
  departed: p [
    others remove: p ifAbsent: [nil].
    candidates isNil ifFalse: [candidates remove: p ifAbsent: [nil]].
    (state = #joining and: [snapFrom = p]) ifTrue: [self abandonSnapshot. self askNext]
  ]
  "--- arrivée par instantané"
  askNext [
    candidates isEmpty ifTrue: [^state := #closed].
    snapFrom := candidates removeFirst.
    candidates addLast: snapFrom.
    client send: 'w' to: snapFrom
  ]
  abandonSnapshot [
    snapKey isNil ifFalse: [ReplicaWorld snapshotForget: snapKey].
    snapKey := nil. snapGot := 0
  ]
  direct: aString from: p [
    aString isEmpty ifTrue: [^self].
    aString first = $w ifTrue: [^self sendSnapshotTo: p].
    (aString first = $b and: [state = #joining and: [p = snapFrom]]) ifTrue: [
      self abandonSnapshot.
      ^[(Delay forMilliseconds: 20) wait. lock critical: [state = #joining ifTrue: [self askNext]]] fork].
    (aString first = $s and: [state = #joining and: [p = snapFrom]]) ifTrue: [^self chunk: aString]
  ]
  "l'instantané est pris ici, entre deux événements (au numéro lastSeq) ; ses morceaux partent d'un
   autre processus (le lecteur n'attend pas un envoi), un seul envoi à la fois (sinon : occupé)"
  sendSnapshotTo: p [
    | n seq r |
    (state = #ready and: [sending ~~ true]) ifFalse: [^[client send: 'b' to: p] fork].
    n := replica takeSnapshot.
    seq := lastSeq.
    r := replica.
    sending := true.
    [| off |
     off := 0.
     [[off < n] whileTrue: [| bytes |
       bytes := r snapshotAt: off size: chunk.
       client send: 's' , (ReflectorFrame u64: seq) , (ReflectorFrame u64: off) , (ReflectorFrame u64: n) , bytes to: p.
       off := off + bytes size]]
       ensure: [[r dropSnapshot] on: Error do: [:e | nil]. sending := false]] fork
  ]
  chunk: aString [
    | seq off total |
    aString size >= 25 ifFalse: [^self].
    seq := ReflectorFrame in: aString at: 2 count: 8.
    off := ReflectorFrame in: aString at: 10 count: 8.
    total := ReflectorFrame in: aString at: 18 count: 8.
    off = 0 ifTrue: [self abandonSnapshot. snapKey := ReplicaWorld snapshotNew].
    (snapKey isNil or: [off ~= snapGot]) ifTrue: [^self].
    snapGot := ReplicaWorld snapshotAppend: snapKey data: (aString copyFrom: 26 to: aString size).
    snapGot >= total ifTrue: [self install: seq]
  ]
  install: seq [
    replica := ReplicaWorld fromSnapshot: snapKey.
    snapKey := nil.
    lastSeq := seq.
    digests := Dictionary new.
    state := #ready.
    buffer do: [:e | self apply: e].
    buffer := OrderedCollection new
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Delay Dictionary Error Object OrderedCollection ReflectorClient ReflectorFrame
  ReplicaWorld Semaphore Wire WireError"
