Eval [
  | log n |
  "ensure: : normal, avec return:, avec exception imbriquée"
  log := OrderedCollection new.
  ([log add: 1. 5] ensure: [log add: 2]) printNl.
  ([[log add: 3. Error signal: 'x'. log add: 4] ensure: [log add: 5]] on: Error do: [:e | log add: 6. 7]) printNl.
  log printNl.

  "ifCurtailed:"
  log := OrderedCollection new.
  [[Error signal. 1] ifCurtailed: [log add: #curtailed]] on: Error do: [:e | nil].
  [10] ifCurtailed: [log add: #no].
  log printNl.

  "retry"
  n := 0.
  ([n := n + 1. n < 4 ifTrue: [Error signal: 'again']. n] on: Error do: [:e | e retry]) printNl.

  "handlers imbriqués, pass et outer"
  ([[Error signal: 'in'. 1] on: Error do: [:e | e pass]] on: Error do: [:e | e messageText , '!']) printNl.
  ([[Warning signal: 'w'. 1] on: Warning do: [:e | e outer. 2]] on: Warning do: [:e | e resume: 0]) printNl.
  ([[Error signal: 'in'. 1] on: ZeroDivide do: [:e | 0]] on: Error do: [:e | 99]) printNl.

  "signal depuis un handler : traité par le handler englobant"
  ([[Error signal: 'one'] on: Error do: [:e | Error signal: 'two']] on: Error do: [:e | e messageText]) printNl.

  "le handler est désactivé pendant son exécution"
  ([[Error signal: 'one'] on: Error do: [:e | 1 // 0]] on: ZeroDivide do: [:e | #outerZero]) printNl.

  "exceptions et processus"
  log := OrderedCollection new.
  [[Error signal: 'p'] on: Error do: [:e | log add: e messageText]] fork.
  "attendre le processus (avec les tranches de temps, un seul yield ne suffit pas toujours)"
  [log isEmpty] whileTrue: [Processor yield].
  log printNl.

  "signal sans handler dans une valeur de retour de Warning"
  (Warning signal: 'careful') printNl.
  'done' printNl
]
