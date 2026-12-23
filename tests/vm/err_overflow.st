"Dépassement d'une addition sans repli : erreur de la VM (Overflow)"
SysModule subclass: VmErrOverflow [
  VmErrOverflow class >> succ: n [ ^n + 1 ]
  VmErrOverflow class >> main [
    <lisp: 'main!'>
    Sys print: (self succ: 41).
    Sys print: (self succ: 9223372036854775807).
    ^0
  ]
]
