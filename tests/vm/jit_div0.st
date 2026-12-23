"JIT : division par zéro atteinte dans une boucle"
SysModule subclass: VmJitDiv0 [
  VmJitDiv0 class >> f: x [ ^100 quo: x ]
  VmJitDiv0 class >> main [
    <lisp: 'main!'>
    | i |
    i := 5.
    [i >= 0] whileTrue: [Sys print: (self f: i). i := i - 1].
    ^0
  ]
]
