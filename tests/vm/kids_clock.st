"avec kids"
"VM enfants : horloge virtuelle partagée par l'arbre ; l'enfant attend 50 ms, le temps saute ;
 l'élément 8 à 1 : écrit l'heure reçue au lieu des comparaisons"
SysModule subclass: KidsClock [
  KidsClock class >> main [
    <lisp: 'main!'>
    | id t |
    Kids init.
    id := Kids spawn: 0.
    id = 0
      ifTrue: [Sys idle: 50000. Kids sendInt: 0 value: Sys clock]
      ifFalse: [
        t := Kids recvInt: id.
        (Kids param: 8 or: 0) = 1
          ifTrue: [Sys print: t]
          ifFalse: [Sys print: t >= 50000. Sys print: Sys clock - t < 1000]].
    ^0
  ]
]
