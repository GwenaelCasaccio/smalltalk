"avec kids"
"VM enfants : parent, enfant (site 0), petit-enfant (site 1) ; le petit-enfant calcule, l'enfant
 ajoute 1 et transmet (son print reste dans sa VM)"
SysModule subclass: KidsNested [
  KidsNested class >> main [
    <lisp: 'main!'>
    | id g |
    Kids init.
    id := Kids spawn: 0.
    id = 0
      ifTrue: [
        g := Kids spawn: 1.
        g = 0
          ifTrue: [Kids sendInt: 0 value: 6 * 7]
          ifFalse: [Sys print: g. Kids sendInt: 0 value: 1 + (Kids recvInt: g)]]
      ifFalse: [Sys print: (Kids recvInt: id)].
    ^0
  ]
]
