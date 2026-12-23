"avec kids"
"VM enfants : un enfant qui boucle sans fin se tue (vivant 1, tué 0, inconnu -3)"
SysModule subclass: KidsLoopkill [
  KidsLoopkill class >> main [
    <lisp: 'main!'>
    | a |
    Kids init.
    a := Kids spawn: 0.
    a = 0 ifTrue: [[true] whileTrue: [0]. ^0].
    Sys idle: 20000.
    Sys print: ((Kids state: a) bitAnd: 1).
    Sys print: (Kids kill: a).
    Sys print: (Kids state: a).
    ^0
  ]
]
