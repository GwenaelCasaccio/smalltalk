"Exécuteur : boucle chaude de 200 000 appels ; le code natif rend la main à chaque tranche"
SysModule subclass: VmExecLoop [
  VmExecLoop class >> f: x [
    <noinline>
    ^x + 1
  ]
  VmExecLoop class >> main [
    <lisp: 'main!'>
    | s i |
    s := 0.
    i := 0.
    [i < 200000] whileTrue: [s := self f: s. i := i + 1].
    Sys print: s.
    ^0
  ]
]
