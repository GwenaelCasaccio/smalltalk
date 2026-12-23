"avec kids"
"VM enfants : budget d'instructions (options du site 0) : l'enfant qui boucle meurt (8)"
SysModule subclass: KidsLimit [
  KidsLimit class >> main [
    <lisp: 'main!'>
    | id |
    Kids init.
    id := Kids spawn: 0.
    id = 0 ifTrue: [[true] whileTrue: [0]. ^0].
    [((Kids state: id) bitAnd: 1) = 1] whileTrue: [Sys idle: 1000].
    Sys print: (Kids state: id).
    ^0
  ]
]
