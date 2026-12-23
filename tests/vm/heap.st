"Disposition mémoire vue par le programme : tas, réserve des globales, pointeur de cadre"
SysModule subclass: VmHeap [
  G := 7.
  VmHeap class >> depth [ ^Memory framePointer ]
  VmHeap class >> main [
    <lisp: 'main!'>
    Sys print: Memory heapEnd - Memory heapBase.
    Sys print: Memory spareEnd - Memory spareBase.
    Sys print: Memory heapBase > Memory spareEnd.
    Sys print: self depth > 0.
    Sys print: G.
    ^0
  ]
]
