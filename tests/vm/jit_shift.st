"JIT : décalage de 64 bits ou plus (InvalidShift)"
SysModule subclass: VmJitShift [
  VmJitShift class >> f: n [ ^1 << n ]
  VmJitShift class >> main [
    <lisp: 'main!'>
    | i |
    i := 60.
    [i < 70] whileTrue: [Sys print: (self f: i). i := i + 1].
    ^0
  ]
]
