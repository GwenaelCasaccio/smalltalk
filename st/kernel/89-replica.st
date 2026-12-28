"VM répliquées à la Croquet (plan Croquet, étape 2 ; docs/journal/croquet.md) : un conteneur
 répliqué fait exactement la même chose sur chaque participant, pourvu qu'il reçoive les mêmes
 entrées, dans le même ordre, à la même heure.

 - ReplicaWorld (chez l'hôte) : un VmWorld copié du modèle des conteneurs en mode réplique
   (VM_SPAWN from=… clock=T nospawn) : son heure ne vient que des entrées (REPLICA_CLOCK), figée
   entre deux (rien n'y dépend de la vitesse du code) ; un délai n'y échoit qu'avec l'heure d'une
   entrée ou d'un top ; un message du parent n'y est vu que quand rien n'y tourne (à l'Idle), quel
   que soit le moment où il est arrivé ; pas de fichiers, de réseau ni de conteneurs.
     r := ReplicaWorld at: 1000000 seed: 42.     (heure en µs, graine de l'aléa)
     r load: 'Object subclass: Compteur [ … ]' at: t.
     r model: 'Compteur' at: t.                  (Replica model := Compteur new)
     r input: #(#ajoute 5) at: t.                (Replica model replicaInput: #(#ajoute 5))
     r tick: t.                                  (l'heure avance : les délais échus se réveillent)
     r outputs.                                  (ce que la réplique a publié : Replica publish:)
     r digest.                                   (empreinte de sa mémoire, demandée comme une entrée)
   Dans la réplique, ses méthodes de classe servent les messages (ReplicaWorld serve : un à la
   fois, chacun lu après l'Idle).
 - Replica (pour le code du modèle, dans la réplique) : le modèle, l'heure (Replica now, µs),
   l'aléa amorcé (Replica random : ReplicaRandom), le numéro de l'entrée (Replica seq), la
   publication vers la vue (Replica publish: valeur copiable par Wire). La vue ne lit jamais la
   réplique : elle reçoit ce qu'elle publie.
 - ReplicaRandom : générateur déterministe (xorshift128 sur des mots de 32 bits), amorcé par la
   session.

 Le code d'une entrée ne doit pas attendre (wait, Delay) : il revient tout de suite ; un calcul
 long ou une animation tourne dans un processus à part (fork), qui peut attendre un Delay."

Object subclass: ReplicaRandom [
  | a b c d |
  ReplicaRandom class >> seed: anInteger [ ^self new seed: anInteger ]
  "quatre mots de 32 bits tirés de la graine (jamais tous nuls)"
  seed: anInteger [
    | x next |
    x := anInteger abs \\ 4294967296.
    next := [x := (x * 1103515245 + 12345) \\ 2147483648. x * 2 + (x bitShift: -30) bitAnd: 4294967295].
    a := next value. b := next value. c := next value. d := next value.
    (a bitOr: (b bitOr: (c bitOr: d))) = 0 ifTrue: [a := 1].
    1 to: 8 do: [:i | self nextWord]
  ]
  "32 bits"
  nextWord [
    | t |
    t := a bitXor: ((a bitShift: 11) bitAnd: 4294967295).
    a := b. b := c. c := d.
    d := (d bitXor: (d bitShift: -19)) bitXor: (t bitXor: (t bitShift: -8)).
    ^d
  ]
  "flottant dans [0, 1) (53 bits)"
  next [ ^((self nextWord bitShift: -5) * 67108864 + (self nextWord bitShift: -6)) / 9007199254740992.0 ]
  "entier dans [low, high]"
  between: low and: high [ ^low + ((self nextWord * 4294967296 + self nextWord) \\ (high - low + 1)) ]
]

"état d'une réplique, dans la réplique (tenu par le canal du parent : VmChannel>>replica)"
Object subclass: ReplicaState [
  | model random seq |
  model [ ^model ]
  model: anObject [ model := anObject ]
  random [ ^random ifNil: [random := ReplicaRandom seed: 0] ]
  random: aReplicaRandom [ random := aReplicaRandom ]
  seq [ ^seq ifNil: [0] ]
  next [ seq := self seq + 1 ]
]

VmWorld subclass: ReplicaWorld [
  | outbox digests readLock |

  "--- chez l'hôte : copie du modèle des conteneurs, réplique à l'heure us (µs), aléa amorcé"
  ReplicaWorld class >> at: us seed: seed [
    self template isNil ifTrue: [^WorldError signal: 'pas de modèle de conteneur (VmWorld makeTemplate)'].
    ^(self cloneOf: self template options: 'clock=' , us printString , ' nospawn ' , self replicaPlacement) startReplica: seed at: us
  ]
  "les répliques vont où est le modèle (la page : file déterministe, Platform>>templatePlacement) :
   un instantané ne se prend pas d'un enfant d'un Web Worker"
  ReplicaWorld class >> replicaPlacement [ ^self template placement == #det ifTrue: ['det'] ifFalse: [''] ]
  "--- instantanés (étape 4) : une réplique reprise de l'instantané d'un autre participant,
   reçu par morceaux (snapshotNew, snapshotAppend:data:, fromSnapshot:)"
  ReplicaWorld class >> snapshotNew [ ^self primVmOp: 93 args: 'new' ]
  "taille reçue, ou WorldError (trop gros : oublié)"
  ReplicaWorld class >> snapshotAppend: k data: aString [
    | r |
    r := self primVmOp: 93 args: 'append ' , k printString data: aString.
    r < 0 ifTrue: [^WorldError signal: 'instantané refusé (' , r printString , ')'].
    ^r
  ]
  ReplicaWorld class >> snapshotForget: k [ ^self primVmOp: 93 args: 'forget ' , k printString ]
  "la réplique reprise de l'instantané reçu k (scellée, sans enfants) ; WorldError s'il n'est pas
   celui d'une réplique de ce programme"
  ReplicaWorld class >> fromSnapshot: k [
    ^(self spawn: 'snap=' , k printString , ' nospawn ' , self replicaPlacement , self baseOption) resumeReplica
  ]
  "--- instantanés en delta : seulement ce qui diffère du modèle des conteneurs, dont une
   réplique est la copie (quelques centaines de pages au lieu de toute la mémoire du système) ; ils
   ne se reprennent qu'avec un modèle de même empreinte (même programme, modèle fait au même point)"
  ReplicaWorld class >> baseOption [ ^self template isNil ifTrue: [''] ifFalse: [' base=' , self template id printString] ]
  "empreinte du modèle comme base (32 octets), ou nil (pas de modèle, ou il ne peut pas servir)"
  ReplicaWorld class >> baseFingerprint [
    | r |
    self template isNil ifTrue: [^nil].
    r := self primVmOp: 93 args: 'fp ' , self template id printString.
    ^(r isString and: [r size = 32]) ifTrue: [r] ifFalse: [nil]
  ]
  resumeReplica [ self initReader ]
  "ce que la réplique envoie est lu sous un verrou et trié : réponses aux empreintes d'un côté,
   publications de l'autre (la vue et la session lisent depuis des processus différents)"
  initReader [ outbox := OrderedCollection new. digests := OrderedCollection new. readLock := Semaphore forMutualExclusion ]
  "instantané de cette réplique, au repos (après tous les messages envoyés) : sa taille ; à lire
   par snapshotAt:size:, à rendre par dropSnapshot"
  "(en delta par rapport au modèle s'il y en a un : à reprendre là où est le même modèle ; complet
    s'il ne peut pas servir de base)"
  takeSnapshot [ ^self takeSnapshotWith: self class baseOption ]
  "instantané complet, repris par n'importe quelle VM du même programme (session gardée sur disque)"
  takeFullSnapshot [ ^self takeSnapshotWith: '' ]
  takeSnapshotWith: options [
    | r k |
    k := 0.
    [(r := self class primVmOp: 93 args: 'take ' , self id printString , options) = -11 and: [k < 100000]]
      whileTrue: [k := k + 1. (Delay forMilliseconds: 1) wait].
    r < 0 ifTrue: [^WorldError signal: 'instantané impossible (' , r printString , ')'].
    ^r
  ]
  snapshotAt: offset size: n [ ^self class primVmOp: 93 args: 'read ' , self id printString , ' ' , offset printString , ' ' , n printString ]
  dropSnapshot [ ^self class primVmOp: 93 args: 'drop ' , self id printString ]
  startReplica: seed at: us [
    self initReader.
    self setting: #(#replica).
    self input: {#seed. seed} at: us
  ]
  send: anArray [ self channel send: (Wire encode: anArray) ]
  input: payload at: us [ self send: {#in. us. payload} ]
  tick: us [ self send: {#tick. us} ]
  load: aString at: us [ self input: {#load. aString} at: us ]
  model: aClassName at: us [ self input: {#model. aClassName} at: us ]
  eval: aString at: us [ self input: {#eval. aString} at: us ]
  "un message reçu (au plus ms ; 0 : sans attendre), trié ; faux s'il n'y en avait pas"
  pullTimeoutMs: ms [
    | m v |
    m := ms = 0 ifTrue: [self channel tryReceive] ifFalse: [self channel receiveTimeoutMs: ms].
    m isNil ifTrue: [^false].
    v := (Wire decode: m) last.
    ((v isKindOf: Array) and: [v size = 2 and: [v first = #digest]])
      ifTrue: [digests add: (v at: 2)]
      ifFalse: [outbox add: v].
    ^true
  ]
  "ce que la réplique a publié depuis le dernier appel (sans attendre)"
  outputs [
    ^readLock critical: [| r |
      [self pullTimeoutMs: 0] whileTrue.
      r := outbox asArray.
      outbox := OrderedCollection new.
      r]
  ]
  "la prochaine publication (au plus ms), ou nil"
  nextOutputTimeoutMs: ms [
    | end |
    end := Delay millisecondClock + ms.
    [readLock critical: [
      outbox isEmpty ifTrue: [self pullTimeoutMs: 0].
      outbox isEmpty ifFalse: [^outbox removeFirst]].
     Delay millisecondClock < end] whileTrue: [
      readLock critical: [self pullTimeoutMs: ((end - Delay millisecondClock min: 20) max: 1)]].
    ^nil
  ]
  "empreinte de la mémoire de la réplique, demandée comme une entrée (toutes les répliques doivent
   la demander au même endroit du flot) ; les publications reçues entre-temps restent pour outputs"
  digest [
    | end |
    end := Delay millisecondClock + 60000.
    self send: #(#digest).
    [readLock critical: [
      digests isEmpty ifTrue: [self pullTimeoutMs: 0].
      digests isEmpty ifFalse: [^digests removeFirst]].
     Delay millisecondClock < end] whileTrue: [
      readLock critical: [self pullTimeoutMs: 20]].
    ^WorldError signal: 'empreinte : pas de réponse de la réplique'
  ]

  "--- dans la réplique"
  ReplicaWorld class >> state [
    | link |
    link := self parentLink.
    ^link replica ifNil: [link replica: ReplicaState new. link replica]
  ]
  ReplicaWorld class >> model [ ^self state model ]
  ReplicaWorld class >> model: anObject [ self state model: anObject ]
  ReplicaWorld class >> random [ ^self state random ]
  ReplicaWorld class >> seq [ ^self state seq ]
  "vers la vue (le parent) : une valeur copiable par Wire, sinon son printString"
  ReplicaWorld class >> publish: anObject [
    self parentLink send: ([Wire encode: {#out. anObject}] on: Error do: [:e | Wire encode: {#out. anObject printString}])
  ]
  "boucle de service : la VM ne rend un message du parent qu'après l'avoir vu à l'Idle (quand rien
   ne tourne), un seul à la fois"
  ReplicaWorld class >> serve [
    | m |
    [true] whileTrue: [
      m := self parentLink receive.
      m isString ifTrue: [
        [self handleMessage: (Wire decode: m)] on: Error do: [:e |
          self publish: {#error. e class name. e messageText ifNil: ['']}]]]
  ]
  ReplicaWorld class >> handleMessage: msg [
    | kind |
    ((msg isKindOf: Array) and: [msg notEmpty]) ifFalse: [^self publish: #(#error 'message invalide' '')].
    kind := msg first.
    kind = #tick ifTrue: [^self replicaClock: (msg at: 2)].
    kind = #digest ifTrue: [^self publish: {#digest. self memoryDigest}].
    kind = #in ifFalse: [^self publish: {#error. 'message inconnu'. kind printString}].
    self replicaClock: (msg at: 2).
    self state next.
    self input: (msg at: 3)
  ]
  "une entrée : #(#seed n), #(#load source), #(#eval source), #(#model NomDeClasse) (comme les
   demandes d'un conteneur : VmWorld class >> handle:), sinon pour le modèle"
  ReplicaWorld class >> input: payload [
    | kind r |
    ((payload isKindOf: Array) and: [payload notEmpty]) ifFalse: [^self deliver: payload].
    kind := payload first.
    kind = #seed ifTrue: [^self state random: (ReplicaRandom seed: (payload at: 2))].
    (kind = #load or: [kind = #eval or: [kind = #model]]) ifFalse: [^self deliver: payload].
    r := self handle: (kind = #model ifTrue: [{#at. payload at: 2}] ifFalse: [payload]).
    r first = #error ifTrue: [^self publish: {#error. kind. r at: 2}].
    kind = #model ifTrue: [^self model: (r at: 2) new].
    kind = #eval ifTrue: [^self publish: {#result. r at: 3}]
  ]
  ReplicaWorld class >> deliver: payload [
    self model isNil ifTrue: [^self publish: #(#error 'pas de modèle' '')].
    self model replicaInput: payload
  ]
]

"pour le code du modèle, dans la réplique"
Object subclass: Replica [
  Replica class >> model [ ^ReplicaWorld model ]
  "heure de la réplique (µs) : celle de la dernière entrée (figée jusqu'à la suivante)"
  Replica class >> now [ ^Delay clock ]
  Replica class >> random [ ^ReplicaWorld random ]
  "numéro de la dernière entrée traitée"
  Replica class >> seq [ ^ReplicaWorld seq ]
  Replica class >> publish: anObject [ ^ReplicaWorld publish: anObject ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Delay Error Object OrderedCollection Semaphore VmWorld Wire WorldError"
