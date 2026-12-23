"avec kids"
"VM enfants : vingt niveaux ; le niveau n crée le suivant au site n rem 4 et ajoute 1 à ce qu'il
 reçoit"
SysModule subclass: KidsLevels [
  KidsLevels class >> level: n [
    | id |
    n = 0 ifTrue: [^0].
    id := Kids spawn: (n rem: 4).
    id = 0 ifTrue: [Kids sendInt: 0 value: (self level: n - 1). ^0].
    ^1 + (Kids recvInt: id)
  ]
  KidsLevels class >> main [
    <lisp: 'main!'>
    | r |
    Kids init.
    r := self level: 20.
    r ~= 0 ifTrue: [Sys print: r].
    ^0
  ]
]
