"une erreur non rattrapée dans un processus qui n'est pas le principal ne termine que lui : message
 et pile au Transcript, blocs ensure: exécutés ; les autres processus continuent"
Eval [
  | done log p q |
  Processor timeSlice: 0.
  log := OrderedCollection new.
  done := Semaphore new.
  p := [[1 to: 3 do: [:i | log add: i. Processor yield]] ensure: [done signal]] fork.
  q := [[log add: #avant. 3 printN. log add: #jamais] ensure: [log add: #deroule. done signal]] fork.
  done wait. done wait.
  log printNl.
  q isTerminated printNl.
  p isTerminated printNl.
  "ZeroDivide (non reprenable), dans un processus nommé"
  q := [1 / 0. log add: #jamais] newProcess.
  q name: 'calcul'.
  [q resume] value.
  [q isTerminated] whileFalse: [Processor yield].
  (log includes: #jamais) printNl.
  "le débogueur du créateur n'est pas hérité"
  Processor activeProcess environment at: #debugger put: 42.
  [(Processor activeProcess environment includesKey: #debugger) printNl. done signal] fork.
  done wait.
  Processor activeProcess environment removeKey: #debugger.
  'fin' printNl
]

"bureau : l'erreur va au débogueur (simulé ici), qui ne revient que pour abandonner ; le processus
 se termine sans rien écrire au Transcript"
Debugger class extend [
  canDebug [ ^true ]
  handle: anException [ Smalltalk at: #ForkErrorSeen put: anException messageText. ^#abandon ]
]
Eval [
  | done |
  done := Semaphore new.
  [[nil foo] ensure: [done signal]] fork.
  done wait.
  (Smalltalk at: #ForkErrorSeen) printNl
]
