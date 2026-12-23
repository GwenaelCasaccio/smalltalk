"JIT : dépassement d'une multiplication au milieu d'une boucle chaude (erreur et compte exacts)"
SysModule subclass: VmJitOverflow [
  VmJitOverflow class >> f: x [ ^x * x ]
  VmJitOverflow class >> main [
    <lisp: 'main!'>
    | i |
    i := 0.
    [i < 200] whileTrue: [Sys print: (self f: 3037000400 + i). i := i + 1].
    ^0
  ]
]
