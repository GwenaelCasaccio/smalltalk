"avec kids"
"VM enfants : l'enfant calcule longtemps ; le parent ne l'attend pas, il compte ses propres tours"
SysModule subclass: KidsBusy [
  KidsBusy class >> main [
    <lisp: 'main!'>
    | id s i n |
    Kids init.
    id := Kids spawn: 0.
    id = 0
      ifTrue: [
        s := 0.
        i := 0.
        [i < 300000] whileTrue: [s := s + i. i := i + 1].
        Kids sendInt: 0 value: s]
      ifFalse: [
        n := 0.
        [(Kids recv: id) < 0] whileTrue: [n := n + 1].
        Sys print: (Memory u8At: Kids buf).
        Sys print: n > 1000].
    ^0
  ]
]
