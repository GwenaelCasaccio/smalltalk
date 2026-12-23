"avec kids"
"Priorités : 2000 allers-retours de messages entre le parent et son enfant (site 0)"
SysModule subclass: PrioRoundtrip [
  PrioRoundtrip class >> main [
    <lisp: 'main!'>
    | a v i s |
    Kids init.
    a := Kids spawn: 0.
    a = 0 ifTrue: [
      v := Kids recvInt: 0.
      [v >= 0] whileTrue: [Kids sendInt: 0 value: v + 1. v := Kids recvInt: 0].
      ^0].
    i := 0.
    s := 0.
    [i < 2000] whileTrue: [Kids sendInt: a value: i. s := s + (Kids recvInt: a). i := i + 1].
    Kids sendInt: a value: -1.
    Sys print: s.
    ^0
  ]
]
