"Trap (assertion) : le programme s'arrête avec son numéro"
SysModule subclass: VmErrTrap [
  VmErrTrap class >> check: x [
    x > 0 ifFalse: [Sys trap: 7].
    ^0
  ]
  VmErrTrap class >> main [
    <lisp: 'main!'>
    self check: 1.
    Sys print: 5.
    self check: 0.
    Sys print: 6.
    ^0
  ]
]
