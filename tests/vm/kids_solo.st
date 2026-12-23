"avec kids"
"VM enfants : le parent crée l'enfant puis ne tourne plus ; l'enfant calcule et finit seul"
SysModule subclass: KidsSolo [
  KidsSolo class >> main [
    <lisp: 'main!'>
    | id s i |
    Kids init.
    id := Kids spawn: 0.
    id = 0
      ifTrue: [
        s := 0.
        i := 0.
        [i < 200000] whileTrue: [s := s + i. i := i + 1].
        Kids sendInt: 0 value: s]
      ifFalse: [Sys print: (Kids state: id). Sys print: (Kids recvInt: id)].
    ^0
  ]
]
