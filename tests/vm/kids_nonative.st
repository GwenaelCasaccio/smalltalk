"avec kids"
"VM enfants : nonative (site 0) vaut pour les descendants : le petit-enfant (site 1) essaie un
 fork natif (site 2)"
SysModule subclass: KidsNonative [
  KidsNonative class >> main [
    <lisp: 'main!'>
    | id g |
    Kids init.
    id := Kids spawn: 0.
    id = 0 ifFalse: [Sys print: (Kids recvInt: id). ^0].
    g := Kids spawn: 1.
    g = 0 ifTrue: [Kids sendInt: 0 value: (Kids spawn: 2)] ifFalse: [Kids sendInt: 0 value: (Kids recvInt: g)].
    ^0
  ]
]
