"Flottants de la VM : opérations, comparaisons, conversions, fonctions mathématiques, texte"
SysModule subclass: VmFloat [
  Buf := 0.
  VmFloat class >> show: f [
    | n i |
    n := Float print: f into: Buf.
    i := 0.
    [i < n] whileTrue: [Sys putChar: (Memory u8At: Buf + i). i := i + 1].
    Sys putChar: 10.
    ^0
  ]
  VmFloat class >> fl: n [ ^Float fromInteger: n ]
  VmFloat class >> harmonic: n [
    | s i |
    s := self fl: 0.
    i := 1.
    [i <= n] whileTrue: [s := Float add: s to: (Float divide: (self fl: 1) by: (self fl: i)). i := i + 1].
    ^s
  ]
  VmFloat class >> main [
    <lisp: 'main!'>
    | half nan |
    Buf := Memory heapBase.
    half := Float divide: (self fl: 1) by: (self fl: 2).
    self show: (Float add: (self fl: 1) to: half).
    self show: (Float subtract: (self fl: 3) from: half).
    self show: (Float multiply: (self fl: 3) by: half).
    self show: (Float divide: (self fl: 1) by: (self fl: 3)).
    self show: (Float divide: (self fl: 1) by: (self fl: 0)).
    nan := Float divide: (self fl: 0) by: (self fl: 0).
    self show: (Float negated: nan).
    self show: (Float negated: (self fl: 0)).
    Sys print: (Float less: half than: (self fl: 1)).
    Sys print: (Float lessOrEqual: (self fl: 1) than: (self fl: 1)).
    Sys print: (Float equal: half to: half).
    Sys print: (Float equal: nan to: nan).
    Sys print: (Float truncated: (self fl: -7)).
    Sys print: (Float truncated: (Float divide: (self fl: 22) by: (self fl: 7))).
    self show: (Float math: 0 of: (self fl: 2)).
    self show: (Float math: 10 of: (Float negated: half)).
    self show: (Float math: 12 of: (Float add: (self fl: 2) to: half)).
    self show: (Float binary: 0 of: (self fl: 2) and: (self fl: 62)).
    self show: (Float binary: 2 of: (self fl: 7) and: (self fl: 3)).
    self show: (self harmonic: 1000).
    Memory u8At: Buf put: 49. Memory u8At: Buf + 1 put: 46. Memory u8At: Buf + 2 put: 50. Memory u8At: Buf + 3 put: 53.
    self show: (Float read: Buf count: 4).
    Sys print: (Float read: Buf count: 2) = -1.
    ^0
  ]
]
