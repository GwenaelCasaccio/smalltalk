"Exécuteur : le handler du vecteur 30 compte les tranches de la VM ; une tranche de l'exécuteur
 (run_slice) ne doit ni en ajouter, ni en perdre, ni les décaler"
SysModule subclass: VmExecTicks [
  Ticks := 0.
  VmExecTicks class >> onTick: n [
    Ticks := Ticks + 1.
    ^0
  ]
  VmExecTicks class >> main [
    <lisp: 'main!'>
    | s i |
    Sys handler: #onTick: at: 30.
    Sys quantum: 1000.
    Sys enableInterrupts.
    s := 0.
    i := 0.
    [i < 30000] whileTrue: [s := s + (Ticks * i). i := i + 1].
    Sys disableInterrupts.
    Sys print: s.
    Sys print: Ticks.
    ^0
  ]
]
