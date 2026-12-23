"avec kids"
"VM enfants : l'enfant est une copie (X vaut 1 avant le fork), avec sa propre mémoire ; numéro,
 message 42, X du parent inchangé, enfant fini (4)"
SysModule subclass: KidsCopy [
  X := 1.
  KidsCopy class >> main [
    <lisp: 'main!'>
    | id |
    Kids init.
    id := Kids spawn: 0.
    id = 0
      ifTrue: [X := X + 41. Kids sendInt: 0 value: X]
      ifFalse: [
        Sys print: id.
        Sys print: (Kids recvInt: id).
        Sys print: X.
        Kids pause: -1.
        Sys print: (Kids state: id)].
    ^0
  ]
]
