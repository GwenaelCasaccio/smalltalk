"avec kids"
"VM enfants : enfant fini sans rien envoyer ; le parent attend sans échéance : 2 (vecteur 19, fin
 de l'enfant), puis 3 (rien ne peut plus arriver)"
SysModule subclass: KidsAlone [
  KidsAlone class >> main [
    <lisp: 'main!'>
    | id |
    Kids init.
    id := Kids spawn: 0.
    id = 0 ifTrue: [^0].
    Sys print: (Sys idle: -1).
    Sys enableInterrupts.
    Sys disableInterrupts.
    Sys print: (Sys idle: -1).
    ^0
  ]
]
