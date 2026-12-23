"Exécuteur : somme de i * k pour i de 0 à 4999, k donné par l'élément de démarrage 0 (décimal)"
SysModule subclass: VmExecScaled [
  VmExecScaled class >> item: k into: buf [
    | n |
    Memory u8At: buf put: $0 + k.
    n := Sys op: 60 p1: buf l1: 1 p2: 0 l2: 0.
    n > 0 ifTrue: [Sys op: 21 p1: buf l1: n p2: 0 l2: 0].
    ^n
  ]
  VmExecScaled class >> decimalAt: buf count: n [
    | v i |
    v := 0.
    i := 0.
    [i < n] whileTrue: [v := v * 10 + ((Memory u8At: buf + i) - $0). i := i + 1].
    ^v
  ]
  VmExecScaled class >> main [
    <lisp: 'main!'>
    | buf k s i |
    buf := Memory heapBase.
    k := self decimalAt: buf count: (self item: 0 into: buf).
    s := 0.
    i := 0.
    [i < 5000] whileTrue: [s := s + (i * k). i := i + 1].
    Sys print: s.
    ^0
  ]
]
