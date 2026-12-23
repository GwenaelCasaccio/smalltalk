"JIT : trap dans une boucle sans fin"
SysModule subclass: VmJitTrap [
  VmJitTrap class >> f: n [
    n < 50 ifFalse: [Sys trap: 3].
    ^n
  ]
  VmJitTrap class >> main [
    <lisp: 'main!'>
    | i |
    i := 0.
    [true] whileTrue: [self f: i. i := i + 1].
    ^0
  ]
]
