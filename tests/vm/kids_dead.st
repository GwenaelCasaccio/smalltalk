"avec kids"
"VM enfants : l'erreur d'un enfant mort se lit (FETCH après VM_STATE)"
SysModule subclass: KidsDead [
  KidsDead class >> main [
    <lisp: 'main!'>
    | b |
    Kids init.
    b := Kids spawn: 0.
    b = 0 ifTrue: [Sys print: (1 quo: 0). ^0].
    [((Kids state: b) bitAnd: 1) = 1] whileTrue: [Sys idle: 1000].
    Sys print: (Kids state: b).
    Sys op: 21 p1: Kids buf l1: 4096 p2: 0 l2: 0.
    ^0
  ]
]
