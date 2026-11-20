"Conteneurs en VM (plan des conteneurs en VM, étape 4) : un VmWorld est une VM enfant, copie exacte
 du système au moment de sa création (fork de la VM, st/58-vmworld.lisp, prims 272-277), qui tourne
 à part : par tranches dans cette VM (placement green, déterministe) ou seule dans son fil système
 (placement natif, en parallèle). Rien n'est partagé : ils échangent des messages (Wire). Le
 parent ne bloque jamais sur lui : seul le processus qui attend une réponse attend.

   w := VmWorld new.                        (ou VmWorld native, VmWorld spawn: 'native limit=…')
   w evaluate: '3 + 4'.                     → 7 (valeur copiée, ou son printString)
   w evaluate: '…' timeoutMs: 500.          → WorldError si la réponse n'est pas arrivée (tué)
   r := w evaluateLater: '…'.  r value      (VmReply : isReady, value)
   w output                                 (sortie du Transcript de la dernière évaluation)
   w kill.  w isAlive.  w state

 Dans l'enfant, seul le processus qui l'a créé continue (les autres sont oubliés) : il sert les
 demandes du parent (VmWorld class>>serveParent) jusqu'à sa destruction. Options de création :
 native, limit=N (instructions au plus ; au-delà l'enfant meurt), nospawn, nonative (capacités
 retirées à l'enfant et à ses descendants). Imbrication : un VmWorld peut créer ses VmWorld."

Error subclass: WorldError [ ]

Object subclass: VmWorld [
  | id sem lock lastOutput placement |
  "dans un enfant : le lien vers le parent (objet qui attend ses messages)"
  ParentLink := nil.

  VmWorld class >> new [ ^self spawn: '' ]
  VmWorld class >> native [ ^self spawn: 'native' ]
  VmWorld class >> spawn: options [
    | r w |
    w := self basicNew.
    r := self primSpawn: options.
    r isNil ifTrue: [^WorldError signal: 'conteneur impossible (options, capacité retirée, ou depuis un monde)'].
    r = 0 ifTrue: [self serveParent].
    ^w setId: r placement: ((options indexOfSubstring: 'native') > 0 ifTrue: [#native] ifFalse: [#green])
  ]
  VmWorld class >> isChild [ ^ParentLink notNil ]

  "--- primitives (st/58-vmworld.lisp)"
  VmWorld class >> primSpawn: options [ <primitive: 272> ^nil ]
  VmWorld class >> primSend: n bytes: aString [ <primitive: 273> ^-22 ]
  VmWorld class >> primReceive: n [ <primitive: 274> ^-22 ]
  VmWorld class >> primState: n [ <primitive: 275> ^-3 ]
  VmWorld class >> primKill: n [ <primitive: 276> ^-3 ]
  VmWorld class >> primFailure: n [ <primitive: 277> ^nil ]

  "--- côté enfant : boucle de service (ne rend jamais la main)"
  VmWorld class >> serveParent [
    | req reply |
    ParentLink := VmChannel id: 0.
    Delay resetAfterCopy.
    [true] whileTrue: [
      req := [Wire decode: ParentLink receive] on: Error do: [:e | nil].
      reply := self handle: req.
      ParentLink send: (self encodeReply: reply)]
  ]
  VmWorld class >> handle: req [
    | out value err |
    ((req isKindOf: Array) and: [req size = 2 and: [req first = #eval]]) ifFalse: [^{#error. 'demande invalide'. ''}].
    err := nil.
    out := Transcript capture: [
      value := [Compiler evaluate: (req at: 2)] on: Error do: [:e | err := e messageText. nil]].
    err notNil ifTrue: [^{#error. err. out}].
    ^{#ok. value. ([value printString] on: Error do: [:e | 'an object']). out}
  ]
  "une seule fois : une valeur que Wire ne sait pas copier devient nil (le parent garde son printString)"
  VmWorld class >> encodeReply: reply [
    ^[Wire encode: reply] on: Error do: [:e |
      [Wire encode: (reply copy at: 2 put: nil; yourself)] on: Error do: [:e2 | Wire encode: {#error. e2 messageText. ''}]]
  ]

  "--- côté parent"
  setId: n placement: p [ id := n. placement := p. lock := Semaphore forMutualExclusion. lastOutput := '' ]
  id [ ^id ]
  placement [ ^placement ]
  channel [ ^VmChannel id: id ]
  state [
    | b |
    b := VmWorld primState: id.
    b < 0 ifTrue: [^#gone].
    (b bitAnd: 8) ~= 0 ifTrue: [^#dead].
    (b bitAnd: 4) ~= 0 ifTrue: [^#done].
    (b bitAnd: 2) ~= 0 ifTrue: [^#waiting].
    ^#running
  ]
  isAlive [ ^((VmWorld primState: id) bitAnd: 1) ~= 0 ]
  deathReason [ ^VmWorld primFailure: id ]
  kill [ VmWorld primKill: id ]
  output [ ^lastOutput ]
  printOn: aStream [ aStream nextPutAll: 'a VmWorld '; print: id; nextPutAll: ' ('; nextPutAll: placement; nextPutAll: ', '; nextPutAll: self state; nextPutAll: ')' ]

  "évaluation : une à la fois par conteneur (les autres processus attendent leur tour)"
  evaluate: aString [ ^self evaluate: aString timeoutMs: nil ]
  evaluate: aString timeoutMs: ms [
    | r |
    r := lock critical: [
      self channel send: (Wire encode: {#eval. aString}).
      self channel receiveTimeoutMs: ms].
    r isNil ifTrue: [
      ms notNil ifTrue: [self kill. ^WorldError signal: 'temps dépassé (' , ms printString , ' ms) : conteneur détruit'].
      ^WorldError signal: 'conteneur mort : ' , (self deathReason ifNil: ['détruit'])].
    ^self finish: (Wire decode: r)
  ]
  finish: reply [
    reply first = #error ifTrue: [lastOutput := reply at: 3. ^WorldError signal: (reply at: 2)].
    lastOutput := reply at: 4.
    "valeur non copiable (nil) : son printString"
    ((reply at: 2) isNil and: [(reply at: 3) ~= 'nil']) ifTrue: [^reply at: 3].
    ^reply at: 2
  ]
  "évaluation dans un processus à part : la réponse arrive dans un VmReply"
  evaluateLater: aString [
    | r |
    r := VmReply new.
    [r resolve: [self evaluate: aString]] fork.
    ^r
  ]
]

"un sens de communication avec une VM enfant (id ≥ 1) ou avec le parent (id = 0) : le
 processus qui attend est réveillé par le vecteur 19 (Job handleEvents → wake)"
Object subclass: VmChannel [
  | id sem |
  VmChannel class >> id: n [ ^self new setId: n ]
  setId: n [ id := n. sem := Semaphore new ]
  send: aString [
    | r |
    r := VmWorld primSend: id bytes: aString.
    r < 0 ifTrue: [^WorldError signal: 'envoi impossible : conteneur fini ou inconnu'].
    ^aString
  ]
  "message reçu, ou nil s'il n'y en a pas (ou plus : conteneur fini)"
  tryReceive [
    | r |
    r := VmWorld primReceive: id.
    ^r isString ifTrue: [r] ifFalse: [nil]
  ]
  receive [ ^self receiveTimeoutMs: nil ]
  "nil si le temps est dépassé ou si le conteneur n'est plus vivant (sans message en attente)"
  receiveTimeoutMs: ms [
    | m end |
    end := ms isNil ifTrue: [nil] ifFalse: [Delay millisecondClock + ms].
    [Job addWaiter: self.
     (m := self tryReceive) notNil
       or: [(id > 0 and: [((VmWorld primState: id) bitAnd: 1) = 0])
       or: [end notNil and: [Delay millisecondClock >= end]]]]
      whileFalse: [end isNil ifTrue: [sem wait] ifFalse: [sem waitTimeoutMs: (end - Delay millisecondClock max: 1)]].
    Job removeWaiter: self.
    ^m
  ]
  wake [ sem signal ]
]

"réponse à venir d'une évaluation (evaluateLater:)"
Object subclass: VmReply [
  | done value error sem |
  init [ sem := Semaphore new. done := false ]
  VmReply class >> new [ ^self basicNew init ]
  resolve: aBlock [
    [value := aBlock value] on: Error do: [:e | error := e messageText].
    done := true.
    sem signal
  ]
  isReady [ ^done ]
  value [
    done ifFalse: [sem wait. sem signal].
    error notNil ifTrue: [^WorldError signal: error].
    ^value
  ]
]

Delay class extend [
  "copie de la VM (VmWorld) : les échéances des processus oubliés ne servent plus"
  resetAfterCopy [ DelayQueue := OrderedCollection new. self primSchedule: nil ]
]
