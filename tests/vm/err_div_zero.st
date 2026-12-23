"Division par zéro : erreur de la VM (DivByZero), après la sortie déjà faite"
SysModule subclass: VmErrDivZero [
  VmErrDivZero class >> div: a by: b [ ^a quo: b ]
  VmErrDivZero class >> main [
    <lisp: 'main!'>
    Sys print: 1.
    Sys print: (self div: 1 by: 0).
    Sys print: 2.
    ^0
  ]
]
