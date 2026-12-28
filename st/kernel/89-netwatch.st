"Outils réseau 0 (épique #149, #140) : ce que lisent les outils graphiques de la distribution (nœuds,
 superviseurs, réseau simulé : 89-vatnode.st) et des sessions répliquées (89-replicasession.st,
 89-reflector.st), sans rien coûter quand aucun outil n'est ouvert.

 - NetWatch subscribe: unOutil : l'outil reçoit netEvent: (un NetEvent) à chaque changement :
   #peerUp, #peerDown (pair perdu, détail : la raison), #childRestarted, #childDied (enfant non
   relancé), #supervisorDied, #divergence (session : numéro du flot). L'abonnement est faible (un
   outil mort est oublié) ; NetWatch unsubscribe: unOutil. Sans abonné, notify: ne fait qu'un test.
   netEvent: est appelé dans le processus qui a vu le changement (lecteur d'un canal, tour d'un vat,
   lecteur du flot d'une session), parfois sous un verrou : il doit seulement noter ou poster vers
   le processus de l'outil (desktop defer:), jamais attendre.
 - Inventaire (NetWatch nodes, supervisors, sessions, reflectors, simNetworks) : les objets de cette
   VM, inscrits à leur création et tenus faiblement (pas de parcours du tas).
 - Compteurs, lus par les outils : NodePeer>>stats (messages et octets dans chaque sens, questions
   en attente), Supervisor>>history (relances datées et leur cause), ReflectorRoom>>messageCount,
   byteCount, directCount, ReplicatedSession>>replicaAgeMs.

 Un outil ne lit que les objets de sa VM ; ce qui vient d'un pair a déjà passé ses formats vérifiés
 (Wire, trames du réflecteur)."

Object subclass: NetEvent [
  | kind source detail time |
  NetEvent class >> kind: aSymbol source: anObject detail: x [ ^self new setKind: aSymbol source: anObject detail: x ]
  setKind: aSymbol source: anObject detail: x [ kind := aSymbol. source := anObject. detail := x. time := Delay millisecondClock ]
  kind [ ^kind ]
  source [ ^source ]
  detail [ ^detail ]
  "horloge (Delay millisecondClock) du changement"
  time [ ^time ]
  printOn: aStream [ aStream nextPutAll: 'NetEvent('; print: kind; space; print: detail; nextPut: $) ]
]

"les abonnés : un Array de WeakRef remplacé en entier à chaque changement (lu sans verrou), nil
 sans abonné"
Object subclass: NetWatchHub [
  | subscribers lock objects |
  init [ lock := Semaphore forMutualExclusion ]
  NetWatchHub class >> new [ ^super new init ]
  subscribers [ ^subscribers ]
  "(sous le verrou) les références dont l'abonné vit encore"
  liveRefs [ ^subscribers isNil ifTrue: [#()] ifFalse: [subscribers select: [:r | r value notNil]] ]
  setLive: refs [ subscribers := refs isEmpty ifTrue: [nil] ifFalse: [refs] ]
  add: anObject [ lock critical: [self setLive: (self liveRefs reject: [:r | r value == anObject]) , (Array with: (WeakRef on: anObject))] ]
  remove: anObject [ lock critical: [self setLive: (self liveRefs reject: [:r | r value == anObject])] ]
  prune [ lock critical: [self setLive: self liveRefs] ]
  liveCount [ ^lock critical: [self liveRefs size] ]
  "inventaire : références faibles vers les objets inscrits à leur création"
  register: anObject [ lock critical: [(objects ifNil: [objects := OrderedCollection new]) addLast: (WeakRef on: anObject)] ]
  objects [
    ^lock critical: [| live |
      objects isNil
        ifTrue: [#()]
        ifFalse: [
          "les cellules des morts rendues (WeakRef>>release : réutilisées)"
          objects do: [:r | r value isNil ifTrue: [r release]].
          objects := objects select: [:r | r value notNil].
          live := objects collect: [:r | r value].
          (live reject: [:o | o isNil]) asArray]]
  ]
]

Object subclass: NetWatch [
  Hub := NetWatchHub new.
  NetWatch class >> sharedVariables [ ^#(#Hub) ]
  NetWatch class >> subscribe: anObject [ Hub add: anObject. ^anObject ]
  NetWatch class >> unsubscribe: anObject [ Hub remove: anObject ]
  NetWatch class >> hasSubscribers [ ^Hub subscribers notNil ]
  "abonnés vivants"
  NetWatch class >> subscriberCount [ ^Hub liveCount ]
  NetWatch class >> notify: aSymbol source: anObject detail: x [
    | subs e dead |
    subs := Hub subscribers.
    subs isNil ifTrue: [^self].
    e := NetEvent kind: aSymbol source: anObject detail: x.
    dead := false.
    subs do: [:r | | o |
      o := r value.
      o isNil
        ifTrue: [dead := true]
        ifFalse: [[o netEvent: e] on: Error do: [:err | nil]]].
    dead ifTrue: [Hub prune]
  ]
  "--- inventaire : les objets inscrits à leur création (Node named:, Supervisor strategy:…,
   ReplicatedSession, Reflector new, SimNetwork new), tenus faiblement ; pas de parcours du tas
   (un outil relu chaque seconde affamerait les battements de cœur des nœuds)"
  NetWatch class >> register: anObject [ Hub register: anObject. ^anObject ]
  NetWatch class >> registered: aClass [ ^Hub objects select: [:o | o isKindOf: aClass] ]
  NetWatch class >> nodes [ ^self sorted: (self registered: Node) by: [:n | n name] ]
  NetWatch class >> supervisors [ ^self registered: Supervisor ]
  NetWatch class >> sessions [ ^self registered: ReplicatedSession ]
  NetWatch class >> reflectors [ ^self registered: Reflector ]
  NetWatch class >> simNetworks [ ^self registered: SimNetwork ]
  NetWatch class >> sorted: aCollection by: aBlock [ ^aCollection asArray sort: [:a :b | (aBlock value: a) <= (aBlock value: b)]; yourself ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Delay Error Node Object OrderedCollection Reflector ReplicatedSession Semaphore SimNetwork Supervisor WeakRef"
