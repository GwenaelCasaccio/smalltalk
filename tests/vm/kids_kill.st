"avec kids"
"VM enfants : a (site 0) boucle, b (site 1) meurt d'une division par zéro ; a vivant (1), tué (0),
 inconnu (-3) ; b mort en erreur (8), envoi refusé (-3)"
SysModule subclass: KidsKill [
  KidsKill class >> main [
    <lisp: 'main!'>
    | a b |
    Kids init.
    a := Kids spawn: 0.
    a = 0 ifTrue: [[true] whileTrue: [0]. ^0].
    b := Kids spawn: 1.
    b = 0 ifTrue: [Sys print: (1 quo: 0). ^0].
    Sys idle: 1000.
    Sys print: (Kids state: a).
    Sys print: (Kids kill: a).
    Sys print: (Kids state: a).
    [((Kids state: b) bitAnd: 1) = 1] whileTrue: [Sys idle: 1000].
    Sys print: (Kids state: b).
    Sys print: (Kids send: b at: 0 count: 0).
    ^0
  ]
]
