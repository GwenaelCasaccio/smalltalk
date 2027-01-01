"Process>>signal: (exception levée dans un autre processus) et SharedQueue"

"the items of a SharedQueue that wake a process when one is added (as an interrupt would, while
 nextPut: holds the queue)"
OrderedCollection subclass: QueueItemsWaking [
  | wake |
  wake: aSemaphore [ wake := aSemaphore ]
  addLast: x [ | r | r := super addLast: x. wake signal. ^r ]
]

Eval [
  | log s p q r total done |
  "ordre exact des changements de processus (yield, signal, terminate) : sans tranches de temps"
  Processor timeSlice: 0.
  log := OrderedCollection new.
  s := Semaphore new.

  "processus en attente d'un sémaphore : il rattrape l'exception et se termine"
  p := [[s wait. log add: #nonAtteint] on: UserInterrupt do: [:e | log add: #interrompu]] fork.
  Processor yield.
  p signal: UserInterrupt new.
  Processor yield.
  log asArray printNl.
  p isTerminated printNl.

  "resume : le processus continue là où il était"
  r := 0.
  p := [[1 to: 5 do: [:i | r := r + i. Processor yield]]
          on: UserInterrupt do: [:e | log add: #reprise. e resume: nil]] fork.
  Processor yield.
  p signal: UserInterrupt new.
  [p isTerminated] whileFalse: [Processor yield].
  r printNl.
  log last printNl.

  "les blocs ensure: du processus s'exécutent quand l'exception le déroule"
  p := [[[s wait] ensure: [log add: #ensure]] on: Error do: [:e | log add: e messageText]] fork.
  Processor yield.
  p signal: (Error new messageText: 'stop').
  Processor yield.
  (log copyFrom: log size - 1 to: log size) asArray printNl.

  "processus suspendu : l'exception est levée à sa reprise"
  p := [[s wait] on: Error do: [:e | log add: e messageText]] fork.
  Processor yield.
  p suspend.
  p signal: (Error new messageText: 'plus tard').
  log last printNl.
  p resume.
  Processor yield.
  log last printNl.

  "le processus actif : levée immédiate"
  ([Processor activeProcess signal: (Error new messageText: 'ici')] on: Error do: [:e | e messageText]) printNl.

  "SharedQueue"
  q := SharedQueue new.
  [1 to: 5 do: [:i | q nextPut: i]] fork.
  r := OrderedCollection new.
  1 to: 5 do: [:i | r add: q next].
  r asArray printNl.
  q tryNext printNl.
  q nextPut: #x.
  q size printNl.
  q tryNext printNl.
  q isEmpty printNl.

  "consommateur bloqué puis réveillé"
  [log add: q next] fork.
  Processor yield.
  q nextPut: #tard.
  Processor yield.
  log last printNl.

  "producteurs et consommateur concurrents, avec des tranches de temps"
  Processor timeSlice: 20000.
  total := 0.
  done := Semaphore new.
  [1 to: 100 do: [:i | q nextPut: i]. done signal] fork.
  [1 to: 100 do: [:i | q nextPut: i]. done signal] fork.
  [1 to: 200 do: [:i | total := total + q next]. done signal] fork.
  1 to: 3 do: [:i | done wait].
  Processor timeSlice: 0.
  total printNl.
  q isEmpty printNl
]

"a poller above the producer, woken while nextPut: holds the queue (a card's line in the e1000
 driver, #679): it runs once the producer lets go, and the element it sees is one it can take
 (it found the queue not empty but tryNext nil, and spun, when the signal came after the mask)"
Eval [
  | q items wake seen |
  Processor timeSlice: 0.
  q := SharedQueue new.
  wake := Semaphore new.
  items := QueueItemsWaking new.
  items wake: wake.
  q instVarAt: 1 put: items.
  [wake wait. seen := {q size. q tryNext}] forkAt: Processor userSchedulingPriority + 1.
  q nextPut: #frame.
  seen printNl.
  q isEmpty printNl
]
