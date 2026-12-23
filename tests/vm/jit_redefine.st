"Code chaud remplacé à l'exécution (CODE_APPEND, CODE_PATCH : le code natif est jeté) : sq: est
 chaude, puis son entrée est redirigée vers du code ajouté. Éléments de démarrage, faits par le
 test : 0 et 2 les deux nouvelles versions (instructions encodées, 24 octets chacune, placées à la
 fin du code), 1 et 3 le saut à écrire à l'entrée de sq: pour chacune"
SysModule subclass: VmJitRedefine [
  Buf := 0.
  Len := 0.
  "(jamais inlinée : son entrée est redirigée)"
  VmJitRedefine class >> sq: x [
    <noinline>
    ^x * x
  ]
  VmJitRedefine class >> total: n [
    | s i |
    s := 0.
    i := 0.
    [i < n] whileTrue: [s := s + (self sq: i). i := i + 1].
    ^s
  ]
  "élément de démarrage k dans Buf (sa longueur dans Len)"
  VmJitRedefine class >> item: k [
    Memory u8At: Buf put: $0 + k.
    Len := Sys op: 60 p1: Buf l1: 1 p2: 0 l2: 0.
    Sys op: 21 p1: Buf l1: Len p2: 0 l2: 0.
    ^Len
  ]
  "décimal de n en texte à l'adresse t ; sa longueur"
  VmJitRedefine class >> decimal: n at: t [
    | k m d |
    m := n.
    d := 1.
    [m >= 10] whileTrue: [m := m quo: 10. d := d + 1].
    m := n.
    k := d.
    [k > 0] whileTrue: [k := k - 1. Memory u8At: t + k put: $0 + (m rem: 10). m := m quo: 10].
    ^d
  ]
  VmJitRedefine class >> redefine: k [
    | t n |
    self item: k.
    Sys op: 64 p1: Buf l1: Len p2: 0 l2: 0.
    self item: k + 1.
    t := Buf + 256.
    n := self decimal: #sq: at: t.
    ^Sys op: 65 p1: t l1: n p2: Buf l2: Len
  ]
  VmJitRedefine class >> main [
    <lisp: 'main!'>
    Buf := Memory heapBase.
    Sys print: (self total: 3000).
    Sys print: (self redefine: 0).
    Sys print: (self total: 3000).
    Sys print: (self redefine: 2).
    Sys print: (self total: 10).
    ^0
  ]
]
