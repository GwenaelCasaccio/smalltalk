"avec kids"
"VM enfants : A (site 0) crée B (site 1) qui boucle ; A prévient le parent puis attend ; le parent
 tue A : tout le sous-arbre s'arrête"
SysModule subclass: KidsMiddle [
  KidsMiddle class >> main [
    <lisp: 'main!'>
    | id g |
    Kids init.
    id := Kids spawn: 0.
    id = 0 ifFalse: [
      Sys print: (Kids recvInt: id).
      Sys print: (Kids kill: id).
      Sys print: (Kids state: id).
      ^0].
    g := Kids spawn: 1.
    g = 0 ifTrue: [[true] whileTrue: [0]. ^0].
    Kids sendInt: 0 value: g.
    [true] whileTrue: [Kids pause: -1].
    ^0
  ]
]
