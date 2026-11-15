"terminate par déroulement : ensure:/ifCurtailed: exécutés, critical: libéré, Delay retiré"

Eval [
  | log s m p q started |
  "ordre exact des changements de processus (yield, signal, terminate) : sans tranches de temps"
  Processor timeSlice: 0.
  log := OrderedCollection new.
  s := Semaphore new.

  "processus en attente d'un sémaphore"
  p := [[s wait. log add: #notReached] ensure: [log add: #ensureP]] fork.
  Processor yield.
  p terminate.
  log asArray printNl.
  p isTerminated printNl.
  p terminate.

  "un processus qui se termine lui-même"
  q := [[Processor activeProcess terminate. log add: #notReached] ensure: [log add: #ensureQ]] fork.
  Processor yield.
  log asArray printNl.

  "processus moins prioritaire en pleine boucle (préempté par le réveil du principal)"
  started := false.
  p := [[started := true. [true] whileTrue: []] ifCurtailed: [log add: #curtailed]] forkAt: 3.
  "attendre qu'il soit dans sa boucle (sa mise en route, avec la traduction de méthodes chaudes,
   peut prendre plus d'une milliseconde de temps virtuel)"
  [started] whileFalse: [(Delay forMilliseconds: 1) wait].
  p terminate.
  log last printNl.

  "critical: rend le sémaphore quand le processus est terminé"
  m := Semaphore forMutualExclusion.
  p := [m critical: [s wait]] fork.
  Processor yield.
  p terminate.
  (m critical: [#libre]) printNl.

  "Delay en attente : retiré de la file"
  p := [(Delay forSeconds: 100) wait] fork.
  Processor yield.
  DelayQueue size printNl.
  p terminate.
  DelayQueue size printNl.

  "critical: et exception"
  ([m critical: [1 / 0]] on: ZeroDivide do: [:e | #erreur]) printNl.
  (m critical: [#encoreLibre]) printNl.

  "le processus principal ne se termine pas"
  ([Processor activeProcess terminate] on: Error do: [:e | e messageText]) printNl
]
