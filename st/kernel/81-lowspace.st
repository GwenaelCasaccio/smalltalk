"Noyau : alerte de mémoire basse (plan mémoire, étape 4). Après chaque cycle du GC, le runtime
 rapporte l'occupé de l'ancien tas à sa taille maximale (Smalltalk gcStats, #heapOccupancy) ; un
 seuil franchi en montant (niveau 1 : 75 %, 2 : 90 %) signale le sémaphore du veilleur ; redescendu
 sous 60 %, l'alerte est réarmée. Niveau 3, emballement : le tas à son maximum, et deux cycles de suite
 où le GC a pris au moins la moitié des instructions pour moins de 10 % rendus. Niveau 4 : la
 réserve de secours (la fin de la réservation du tas, que la croissance ordinaire ne prend pas) vient
 d'être entamée, juste avant le tas plein ; elle donne au code qui réagit la place de le faire. LowSpaceWatcher start (sessions interactives : REPL, bureau) : un
 processus de haute priorité attend ce sémaphore et prévient ses abonnés (when:, le bureau affiche
 une notification) ou, sans abonné, le Transcript. Aux niveaux 2 à 4, le processus qui a le plus alloué
 depuis l'alerte précédente reçoit une LowSpaceError (dans un vat léger : une VatQuotaError, son tour
 échoue), avant que le tas plein n'arrête la VM ; interrupting: false pour seulement prévenir. À
 chaque alerte, le veilleur vide d'abord les caches qui se refont à la demande (releaseCaches) ;
 s'il y en avait, il n'interrompt personne cette fois."

Error subclass: LowSpaceError [
  description [ ^'low space' ]
  isResumable [ ^true ]
]

Object subclass: LowSpaceWatcher [
  | proc sem handlers seen interrupting |
  "le veilleur de la VM (un seul tas : partagé par tous les domaines)"
  Current := nil.
  LowSpaceWatcher class >> sharedVariables [ ^#(#Current) ]
  LowSpaceWatcher class >> current [ ^Current ifNil: [Current := self basicNew init] ]
  "les services nommés, chacun par une seule méthode (cliquet de l'inventaire)"
  LowSpaceWatcher class >> gc: aSemaphoreOrCode [ ^Smalltalk primGcStep: aSemaphoreOrCode ]
  LowSpaceWatcher class >> stats [ ^Smalltalk gcStats ]
  LowSpaceWatcher class >> userPriority [ ^Processor userInterruptPriority ]
  LowSpaceWatcher class >> report: aString [ Transcript showCr: aString ]
  "caches que la mémoire basse vide d'abord (ils se remplissent de nouveau à la demande) : ceux du
   rendu natif, ≈ 4 Mo emportés par l'image de la page, dont le tas fait 32 Mo ; vrai s'il y avait
   quelque chose à rendre"
  LowSpaceWatcher class >> releaseCaches [
    | had |
    had := Color caches kinds notEmpty.
    Color caches flushAll.
    ^had
  ]

  "lance le veilleur (une seule fois) ; rend son processus"
  LowSpaceWatcher class >> start [ ^self current start ]
  LowSpaceWatcher class >> stop [ ^self current stop ]
  LowSpaceWatcher class >> isRunning [ ^self current isRunning ]
  "copie de la VM (conteneur) : l'alerte de l'hôte n'est pas la sienne (le runtime l'a oubliée)"
  LowSpaceWatcher class >> resetAfterCopy [ Current := nil ]
  "aBlock [:level :percent | ] appelé à chaque alerte, dans le processus du veilleur"
  LowSpaceWatcher class >> when: aBlock [ ^self current when: aBlock ]
  LowSpaceWatcher class >> remove: aBlock [ ^self current remove: aBlock ]
  "aux niveaux 2 (90 %), 3 (GC emballé) et 4 (réserve entamée), le processus qui alloue le plus est-il interrompu ? (vrai
   par défaut)"
  LowSpaceWatcher class >> interrupting [ ^self current interrupting ]
  LowSpaceWatcher class >> interrupting: aBoolean [ ^self current interrupting: aBoolean ]
  "niveau et occupé (en % du maximum) du dernier cycle"
  LowSpaceWatcher class >> level [ ^self stats at: #lowSpaceLevel ]
  LowSpaceWatcher class >> occupancy [ ^self stats at: #heapOccupancy ]
  LowSpaceWatcher class >> messageFor: pct level: level [
    level >= 4 ifTrue: [^'Mémoire épuisée : réserve de secours entamée (' , pct printString , ' % occupé), libérez de la place'].
    level >= 3 ifTrue: [^'GC emballé : tas à son maximum (' , pct printString , ' % occupé), le GC prend le plus gros du temps pour presque rien'].
    ^'Mémoire basse : ' , pct printString , ' % du tas maximal occupé'
  ]

  init [ handlers := OrderedCollection new. interrupting := true ]
  start [
    proc isNil ifFalse: [^proc].
    sem := Semaphore new.
    seen := self allocationSnapshot.
    self class gc: sem.
    "au-dessus du compositeur du bureau (6) : l'alerte passe même quand l'interface est occupée"
    proc := [[true] whileTrue: [sem wait. self alert]] newProcess.
    proc name: 'mémoire basse'.
    proc priority: self class userPriority + 2.
    proc resume.
    "alerte déjà donnée avant le veilleur (image de la page : le tas est déjà à plus de 75 %) : elle ne
     revient qu'une fois l'occupé redescendu sous 60 %, les caches se vident donc tout de suite"
    self class level > 0 ifTrue: [self class releaseCaches].
    ^proc
  ]
  stop [
    self class gc: -4.
    proc isNil ifFalse: [proc terminate].
    proc := nil. sem := nil. seen := nil
  ]
  isRunning [ ^proc notNil ]
  when: aBlock [ handlers add: aBlock. ^aBlock ]
  remove: aBlock [ handlers remove: aBlock ifAbsent: [nil] ]
  interrupting [ ^interrupting ]
  interrupting: aBoolean [ interrupting := aBoolean ]

  alert [
    | stats level pct freed |
    stats := self class stats.
    level := stats at: #lowSpaceLevel.
    pct := stats at: #heapOccupancy.
    level = 0 ifTrue: [^self].
    freed := self class releaseCaches.
    handlers isEmpty
      ifTrue: [self class report: (self class messageFor: pct level: level)]
      ifFalse: [handlers copy do: [:h | [h value: level value: pct] on: Error do: [:e | nil]]].
    "des caches viennent d'être rendus : le cycle suivant le montrera, personne n'est interrompu"
    (level >= 2 and: [interrupting and: [freed not]]) ifTrue: [self interruptAllocator: pct level: level].
    seen := self allocationSnapshot
  ]
  "octets alloués par chaque processus vivant (Process>>allocatedBytes, cumulés)"
  allocationSnapshot [
    | d |
    d := IdentityDictionary new.
    Process allProcesses do: [:p | d at: p put: p allocatedBytes].
    ^d
  ]
  "processus qui a le plus alloué depuis l'alerte précédente, parmi ceux des applications et des
   calculs (pas le veilleur, le compositeur du bureau ni les processus du système, au-dessus de
   userInterruptPriority) ; nil s'il n'y en a pas"
  topAllocator [
    | best most top |
    most := 0.
    top := self class userPriority.
    Process allProcesses do: [:p | | n |
      (p ~~ proc and: [p isTerminated not and: [p priority between: 1 and: top]]) ifTrue: [
        n := p allocatedBytes - (seen isNil ifTrue: [0] ifFalse: [seen at: p ifAbsent: [0]]).
        n > most ifTrue: [most := n. best := p]]].
    ^best
  ]
  interruptAllocator: pct level: level [
    | p text |
    p := self topAllocator.
    p isNil ifTrue: [^nil].
    text := self class messageFor: pct level: level.
    p vat isNil
      ifTrue: [p signal: (LowSpaceError new messageText: text; yourself)]
      ifFalse: [p signal: (VatQuotaError new messageText: text; yourself)].
    ^p
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Color Error IdentityDictionary Object OrderedCollection Process Processor Semaphore Smalltalk Transcript
  VatQuotaError"
