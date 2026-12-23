"avec kids"
"VM enfants : messages dans les deux sens, 100 allers-retours (l'enfant double)"
SysModule subclass: KidsPingpong [
  KidsPingpong class >> main [
    <lisp: 'main!'>
    | id v i s |
    Kids init.
    id := Kids spawn: 0.
    id = 0
      ifTrue: [
        v := Kids recvInt: 0.
        [v >= 0] whileTrue: [Kids sendInt: 0 value: 2 * v. v := Kids recvInt: 0]]
      ifFalse: [
        i := 0.
        s := 0.
        [i < 100] whileTrue: [Kids sendInt: id value: i. s := s + (Kids recvInt: id). i := i + 1].
        Kids sendInt: id value: -1.
        Sys print: s].
    ^0
  ]
]
