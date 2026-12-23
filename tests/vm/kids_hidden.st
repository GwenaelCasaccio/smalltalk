"avec kids"
"VM enfants : les instructions retirées du temps virtuel (CLOCK_HIDE, 89 ; élément 8 : 1 caché)
 ne comptent pas dans la limite du site 0 : réponse 7, sinon l'enfant meurt (8)"
SysModule subclass: KidsHidden [
  KidsHidden class >> main [
    <lisp: 'main!'>
    | id i |
    Kids init.
    id := Kids spawn: 0.
    id = 0
      ifTrue: [
        Sys op: 89 p1: 0 l1: (Kids param: 8 or: 0) p2: 0 l2: 0.
        i := 0.
        [i < 100000] whileTrue: [i := i + 1].
        Sys op: 89 p1: 0 l1: 0 p2: 0 l2: 0.
        Kids sendInt: 0 value: 7]
      ifFalse: [
        [((Kids state: id) bitAnd: 1) = 1 and: [((Kids state: id) bitAnd: 16) = 0]] whileTrue: [Sys idle: 1000].
        ((Kids state: id) bitAnd: 16) = 16
          ifTrue: [Sys print: (Kids recvInt: id)]
          ifFalse: [Sys print: (Kids state: id)]].
    ^0
  ]
]
