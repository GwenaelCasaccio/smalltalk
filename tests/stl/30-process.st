Eval [
  | log sem p q mutex count done |
  "ordre exact des changements de processus (yield, signal, terminate) : sans tranches de temps"
  Processor timeSlice: 0.
  log := OrderedCollection new.
  [log add: 1. Processor yield. log add: 3] fork.
  log add: 2.
  Processor yield.
  log add: 4.
  Processor yield.
  log printNl.

  "priorité : préemption immédiate"
  log := OrderedCollection new.
  [log add: #high] forkAt: 5.
  log add: #main.
  log printNl.

  "sémaphores"
  sem := Semaphore new.
  log := OrderedCollection new.
  [log add: #waiting. sem wait. log add: #woken] fork.
  Processor yield.
  log add: #signalling.
  sem signal.
  log printNl.
  Processor yield.
  log printNl.

  "signaux comptés"
  sem := Semaphore new.
  sem signal; signal.
  sem wait; wait.
  #counted printNl.

  "exclusion mutuelle et producteur/consommateur"
  mutex := Semaphore forMutualExclusion.
  count := 0.
  done := Semaphore new.
  1 to: 3 do: [:i |
    [1 to: 10 do: [:k | mutex critical: [count := count + 1. Processor yield]]. done signal] fork].
  3 timesRepeat: [done wait].
  count printNl.

  "états"
  p := [Processor yield] newProcess.
  p isSuspended printNl.
  p resume.
  p isReady printNl.
  Processor yield.
  Processor yield.
  p isTerminated printNl.
  q := [1 to: 100 do: [:i | Processor yield]] fork.
  q terminate.
  q isTerminated printNl.
  Processor activeProcess priority printNl.
  q := [[true] whileTrue: [Processor yield]] fork.
  q suspend.
  q isSuspended printNl.
  q terminate
]
