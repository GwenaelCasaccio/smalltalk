"Opération atomique sur une adresse non alignée : erreur de la VM"
SysModule subclass: VmErrAtomicAlign [
  VmErrAtomicAlign class >> main [
    <lisp: 'main!'>
    | p |
    p := Memory heapBase.
    Sys print: (Memory at: p atomicAdd: 1).
    Sys print: (Memory at: p + 4 atomicAdd: 1).
    Sys print: 2.
    ^0
  ]
]
