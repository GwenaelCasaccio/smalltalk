"Instantanés (src/vm/snapshot.rs) : pile, cadres, tas et sorties en cours au moment de la coupure"
SysModule subclass: VmSnapFib [
  VmSnapFib class >> fib: n [
    n < 2 ifTrue: [^n].
    ^(self fib: n - 1) + (self fib: n - 2)
  ]
  VmSnapFib class >> main [
    <lisp: 'main!'>
    | v i |
    v := Memory heapBase.
    i := 0.
    [i < 8] whileTrue: [Memory at: v + (8 * i) put: (self fib: i + 10). i := i + 1].
    i := 0.
    [i < 8] whileTrue: [Sys print: (Memory at: v + (8 * i)). i := i + 1].
    ^0
  ]
]
