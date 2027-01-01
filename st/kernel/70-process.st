"Noyau : processus, sémaphores, Processor"

Object subclass: Process [
  | ctx priority state name seq sem main mask env sysResult onTerminated vat allocated allocBudget gcWork port |
  "le processus actif (sans nommer Processor là où l'on n'a besoin que de lui)"
  Process class >> active [ ^Processor activeProcess ]
  "résultat de longueur variable du dernier appel système (Fs primFetch) : posé par un port qui a
   fait l'appel ailleurs (88-rpcprims.st)"
  sysResult: aString [ sysResult := aString ]
  "variables propres au processus (redirection du Transcript, répertoire courant, statut…) ;
   un processus créé par newProcess hérite d'une copie de celles de son créateur"
  environment [ ^env ifNil: [env := Dictionary new] ]
  inheritEnvironmentFrom: aProcess [
    | d |
    d := Dictionary new.
    aProcess environment keysAndValuesDo: [:k :v | d at: k put: v].
    env := d
  ]
  "le vat auquel appartient le processus (nil = l'hôte) : hérité de son créateur, en lecture seule"
  "budget d'allocation (quotas des vats légers) : octets alloués depuis la dernière attente (à jour
   pour le processus actif), budget (nil = aucun ; hérité à la création, posé par l'hôte)"
  allocatedBytes [ <primitive: #processAllocatedBytes> ^0 ]
  allocBudget [ ^allocBudget ]
  "travail du GC fait par ce processus (instructions virtuelles : collectes et travail incrémental
   payés à ses points sûrs et dans ses allocations ; écrit par le runtime, en lecture seule)"
  gcInstructions [ ^gcWork ifNil: [0] ]
  primAllocBudget: n [ <primitive: #processAllocBudget> ^self error: 'the allocation budget is set by the host' ]
  vat [ ^vat ]
  "pose le vat d'un processus neuf (jamais lancé) ; seulement depuis l'hôte (prim 309)"
  primSetVat: aVat [ <primitive: #processSetVat> ^self error: 'cannot set the vat of this process' ]
  priority [ ^priority ]
  priority: n [ <primitive: #processPriority> ^self error: 'bad priority' ]
  name [ ^name ]
  name: aString [ name := aString ]
  resume [ <primitive: #processResume> ^self error: 'cannot resume' ]
  suspend [ <primitive: #processSuspend> ^self error: 'cannot suspend' ]
  "terminaison immédiate, sans exécuter les blocs ensure: (voir terminate, 80-exception)"
  primTerminate [ <primitive: #processTerminate> ^self error: 'cannot terminate' ]
  primPrepareTermination [ <primitive: #processPrepareTermination> ^self error: 'cannot terminate' ]
  isMain [ ^main = 1 ]
  isReady [ ^state = 1 ]
  isRunning [ ^state = 2 ]
  isWaiting [ ^state = 3 ]
  isSuspended [ ^state = 4 ]
  isTerminated [ ^state = 5 ]
  status [
    ^#(#ready #running #waiting #suspended #terminated) at: state
  ]
  printOn: aStream [ aStream nextPutAll: 'a Process(' ; print: self status; nextPut: $) ]
]

BlockClosure extend [
  "le nouveau processus hérite de l'environnement et de la priorité de son créateur ; créé par un
   processus de l'interface du bureau (variable #interface), il naît à userSchedulingPriority :
   un calcul lancé par [ … ] fork ne prend pas le processeur à l'interface (forkAt: pour
   demander une priorité)"
  newProcess [
    | me p |
    me := Processor activeProcess.
    "processus d'un vat léger : refusé si le vat est arrêté ou à son quota de processus, noté
     sinon (88-vat.st : admitProcess, noteProcess:, stop)"
    me vat isNil ifFalse: [me vat admitProcess].
    p := self primNewProcess.
    me vat isNil ifFalse: [me vat noteProcess: p].
    p inheritEnvironmentFrom: me.
    "le débogueur d'un processus lui est propre (il désigne le processus débogué)"
    p environment removeKey: #debugger ifAbsent: [nil].
    (p environment at: #interface ifAbsent: [nil]) == true ifTrue: [
      p environment removeKey: #interface.
      p priority: Processor userSchedulingPriority].
    ^p
  ]
  primNewProcess [ <primitive: #blockClosureNewProcess> ^self error: 'a process block takes no argument' ]
  fork [ ^self newProcess resume; yourself ]
  forkAt: aPriority [ | p | p := self newProcess. p priority: aPriority. p resume. ^p ]
]

Object subclass: Semaphore [
  | signals |
  Semaphore class >> new [ ^self basicNew setSignals: 0 ]
  Semaphore class >> forMutualExclusion [ ^self basicNew setSignals: 1 ]
  setSignals: n [ signals := n ]
  signal [ <primitive: #semaphoreSignal> ^self error: 'cannot signal' ]
  wait [ <primitive: #semaphoreWait> ^self error: 'cannot wait' ]
  "le sémaphore est rendu même si aBlock se termine par une exception ou un terminate"
  critical: aBlock [
    self wait.
    ^aBlock ensure: [self signal]
  ]
  "prend un signal s'il y en a un, sans attendre ; vrai si pris"
  tryWait [ ^Smalltalk withoutInterrupts: [signals > 0 ifTrue: [signals := signals - 1. true] ifFalse: [false]] ]
  printOn: aStream [ aStream nextPutAll: 'a Semaphore' ]
]

"file partagée entre processus : nextPut: n'attend jamais, next attend un élément. Les éléments
 sont pris et déposés changements de processus masqués (primAtomicMask:, sans bloc ni ensure: :
 addLast: et removeFirst d'une file non vide ne peuvent pas échouer) ; le sémaphore compte les
 éléments"
Object subclass: SharedQueue [
  | items available |
  SharedQueue class >> new [ ^self basicNew init ]
  init [ items := OrderedCollection new. available := Semaphore new ]
  "The element and its signal under the same mask: a process switch due meanwhile (a process
   above woken by an interrupt) happens once both are there. Signalled after the mask, a poller
   above the producer could find the queue not empty while tryNext answers nil, and never let
   the producer signal (the e1000 driver spinning on its stack's frames to send, #679)"
  nextPut: x [
    | m |
    m := self primAtomicMask: true.
    items addLast: x.
    available signal.
    self primAtomicMask: m.
    ^x
  ]
  next [ available wait. ^self takeFirst ]
  takeFirst [
    | m x |
    m := self primAtomicMask: true.
    x := items removeFirst.
    self primAtomicMask: m.
    ^x
  ]
  "le premier élément, ou nil sans attendre"
  tryNext [ available tryWait ifFalse: [^nil]. ^self takeFirst ]
  size [ ^items size ]
  isEmpty [ ^self size = 0 ]
  printOn: aStream [ aStream nextPutAll: 'a SharedQueue('; print: self size; nextPut: $) ]
]

Object subclass: ProcessScheduler [
  yield [ <primitive: #processSchedulerYield> ^self ]
  "tranches de temps : n instructions de la VM (≈ 100 000 par ms), 0 = aucune ; renvoie l'ancienne"
  timeSlice: n [ <primitive: #processSchedulerTimeSlice> ^self error: 'bad time slice' ]
  timeSlice [ | n | n := self timeSlice: 0. self timeSlice: n. ^n ]
  defaultTimeSlice [ ^1000000 ]
  "boucle du processus idle (créé par le runtime)"
  primIdle [ <primitive: #processSchedulerIdle> ^self ]
  activeProcess [ <primitive: #processSchedulerActiveProcess> ^nil ]
  mainProcess [ <primitive: #processSchedulerMainProcess> ^nil ]
  activePriority [ ^self activeProcess priority ]
  lowestPriority [ ^1 ]
  userBackgroundPriority [ ^3 ]
  userSchedulingPriority [ ^4 ]
  userInterruptPriority [ ^5 ]
  highestPriority [ ^9 ]
  printOn: aStream [ aStream nextPutAll: 'Processor' ]
]

SystemDictionary extend [
  "vrai dans un conteneur (World)"
  isInContainer [ <primitive: #systemDictionaryIsInContainer> ^false ]
  "mémoire Lisp (malloc, jamais rendue) : #(octets utilisés octets libres)"
  lispMemory [ <primitive: #systemDictionaryLispMemory> ^#(0 0 0 0) ]
  "mémoire hors des objets : #lispUsed #lispFree (mémoire Lisp ; #lispFreeLists : la part des libres
   rendue par free, réutilisable mais déjà touchée), #codeInstructions
   (code de la VM, code ajouté compris), #heapBytes #liveBytes (tas Smalltalk, Smalltalk gcStats) ;
   #heapMaxBytes (taille maximale de l'ancien tas), #heapOccupancy (% du maximum occupé après le
   dernier cycle), #lowSpaceLevel (alerte de mémoire basse : 0, 1 75 %, 2 90 %, 3 GC emballé, 4
   réserve de secours entamée ; LowSpaceWatcher), #lowSpaceSpareBytes (réserve gardée),
   #gcInstructions (travail du GC fait par l'allocation)"
  memoryReport [
    | m g d |
    m := self lispMemory.
    g := self gcStats.
    d := Dictionary new.
    d at: #lispUsed put: (m at: 1); at: #lispFree put: (m at: 2); at: #codeInstructions put: (m at: 3); at: #lispFreeLists put: (m at: 4).
    #(#heapBytes #liveBytes #heapMaxBytes #heapOccupancy #lowSpaceLevel #lowSpaceSpareBytes #gcInstructions)
      do: [:k | d at: k put: (g at: k ifAbsent: [0])].
    ^d
  ]
]

Eval [
  Processor := ProcessScheduler basicNew.
  "tranches de temps actives par défaut : les processus de même priorité se partagent le temps"
  "pas de tranches de temps dans un conteneur (primitive refusée : il tourne par budget)"
  Smalltalk isInContainer ifFalse: [Processor timeSlice: Processor defaultTimeSlice]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: BlockClosure Dictionary Object OrderedCollection Processor Smalltalk SystemDictionary"
