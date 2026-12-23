"avec kids"
"VM enfants : trois niveaux (sites 0, 1, 2) ; le dernier calcule, chacun ajoute 1 en transmettant"
SysModule subclass: KidsChain3 [
  KidsChain3 class >> main [
    <lisp: 'main!'>
    | id g h |
    Kids init.
    id := Kids spawn: 0.
    id = 0 ifFalse: [Sys print: (Kids recvInt: id). ^0].
    g := Kids spawn: 1.
    g = 0 ifFalse: [Kids sendInt: 0 value: 1 + (Kids recvInt: g). ^0].
    h := Kids spawn: 2.
    h = 0 ifTrue: [Kids sendInt: 0 value: 40] ifFalse: [Kids sendInt: 0 value: 1 + (Kids recvInt: h)].
    ^0
  ]
]
