"Fonctions en valeur : adresse d'une fonction (#nom:), appels indirects (CallIndirect)"
SysModule subclass: VmHigher [
  VmHigher class >> square: x [ ^x * x ]
  VmHigher class >> negate: x [ ^x negated ]
  VmHigher class >> add: a to: b [ ^a + b ]
  VmHigher class >> map: f on: a count: n [
    | i |
    i := 0.
    [i < n] whileTrue: [Memory at: a + (8 * i) put: (f value: (Memory at: a + (8 * i))). i := i + 1].
    ^0
  ]
  VmHigher class >> printArray: a count: n [
    | i |
    i := 0.
    [i < n] whileTrue: [Sys print: (Memory at: a + (8 * i)). i := i + 1].
    ^0
  ]
  VmHigher class >> fold: f on: a count: n from: x [
    | i acc |
    i := 0.
    acc := x.
    [i < n] whileTrue: [acc := f value: acc value: (Memory at: a + (8 * i)). i := i + 1].
    ^acc
  ]
  VmHigher class >> main [
    <lisp: 'main!'>
    | a f k |
    a := Memory heapBase.
    Memory at: a put: 1. Memory at: a + 8 put: 2. Memory at: a + 16 put: 3. Memory at: a + 24 put: 4.
    self map: #square: on: a count: 4.
    self printArray: a count: 4.
    self map: #negate: on: a count: 4.
    self printArray: a count: 4.
    Sys print: (self fold: #add:to: on: a count: 4 from: 100).
    "boucle chaude d'appels indirects"
    f := #square:.
    k := 0.
    1 to: 3000 do: [:i | k := k + (f value: (i rem: 10))].
    Sys print: k.
    ^0
  ]
]
