"Interruptions : handlers, drapeau IF (coupé au démarrage), valeur de retour jetée, vecteur sans
 handler laissé en attente, retrait ; tranches de temps (quantum, vecteur 30), horloge et attente"
SysModule subclass: VmInterrupts [
  Count := 0.
  Ticks := 0.
  VmInterrupts class >> onIrq: n [
    Count := Count + 1.
    Sys print: n.
    ^12345
  ]
  VmInterrupts class >> onTick: n [
    Ticks := Ticks + 1.
    ^0
  ]
  VmInterrupts class >> sumTo: n [
    | s i |
    s := 0.
    i := 1.
    [i <= n] whileTrue: [
      i = 3 ifTrue: [Sys raise: 5].
      Sys enableInterrupts. Sys disableInterrupts.
      s := s + i.
      i := i + 1].
    ^s
  ]
  VmInterrupts class >> work: n [
    | s i |
    s := 0.
    i := 0.
    [i < n] whileTrue: [Sys enableInterrupts. Sys disableInterrupts. s := s + i. i := i + 1].
    ^s
  ]
  VmInterrupts class >> main [
    <lisp: 'main!'>
    | before t0 |
    Sys handler: #onIrq: at: 5.
    Sys raise: 5.
    Sys print: 100.
    Sys enableInterrupts.
    Sys print: 200.
    Sys disableInterrupts.
    Sys raise: 7.
    Sys handler: #onIrq: at: 7.
    Sys print: 300.
    Sys enableInterrupts.
    Sys disableInterrupts.
    Sys print: 1000 + (self sumTo: 5).
    Sys handler: -1 at: 5.
    Sys raise: 5.
    Sys enableInterrupts. Sys disableInterrupts.
    Sys print: Count.
    "tranches"
    Sys handler: #onTick: at: 30.
    Sys quantum: 1000.
    Sys print: (self work: 10000).
    Sys print: Ticks > 10.
    Sys quantum: 0.
    before := Ticks.
    self work: 10000.
    Sys print: Ticks = before.
    "horloge et attente : 3000 µs écoulées, raison 0 (délai)"
    t0 := Sys clock.
    Sys print: (Sys idle: 3000).
    Sys print: Sys clock - t0 >= 3000.
    ^0
  ]
]
