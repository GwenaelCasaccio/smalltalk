"JIT : tranches de 1000 instructions pendant une boucle chaude, interruptions permises ; le handler
 compte les tranches, le même compte qu'à l'interpréteur"
SysModule subclass: VmJitTicks [
  Ticks := 0.
  VmJitTicks class >> onTick: n [
    Ticks := Ticks + 1.
    ^0
  ]
  VmJitTicks class >> main [
    <lisp: 'main!'>
    | s i |
    Sys handler: #onTick: at: 30.
    Sys quantum: 1000.
    Sys enableInterrupts.
    s := 0.
    i := 0.
    [i < 50000] whileTrue: [s := s + i. i := i + 1].
    Sys disableInterrupts.
    Sys print: s.
    Sys print: Ticks.
    ^0
  ]
]
