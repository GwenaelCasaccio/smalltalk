"avec kids"
"Groupe de fils : A (site 0) reste dans une tranche sans fin (chaque instruction compare deux zones
 jamais écrites : début à l'élément 8, taille à l'élément 9, depuis le début du tas) ; B ne répond
 que si un fil de relève prend le relais"
SysModule subclass: PoolStuck [
  PoolStuck class >> main [
    <lisp: 'main!'>
    | a b from n |
    Kids init.
    from := Memory heapBase + (Kids param: 8 or: 0).
    n := Kids param: 9 or: 0.
    a := Kids spawn: 0.
    a = 0 ifTrue: [[true] whileTrue: [Memory compare: from with: from + n count: n]. ^0].
    b := Kids spawn: 0.
    b = 0 ifTrue: [Kids sendInt: 0 value: 1 + (Kids recvInt: 0). ^0].
    Kids sendInt: b value: 41.
    Sys print: (Kids recvInt: b before: 20000000).
    Sys print: (Kids state: a).
    ^0
  ]
]
