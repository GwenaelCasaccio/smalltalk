"Addition atomique qui dépasse : erreur de la VM (Overflow)"
SysModule subclass: VmErrAtomicOverflow [
  VmErrAtomicOverflow class >> main [
    <lisp: 'main!'>
    | p |
    p := Memory heapBase.
    Memory at: p put: 9223372036854775807.
    Sys print: (Memory at: p atomicAdd: 1).
    ^0
  ]
]
