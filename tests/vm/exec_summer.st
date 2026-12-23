"Exécuteur : calcule peu (somme de 0 à 19 999) puis écrit l'heure"
SysModule subclass: VmExecSummer [
  VmExecSummer class >> main [
    <lisp: 'main!'>
    | s i |
    s := 0.
    i := 0.
    [i < 20000] whileTrue: [s := s + i. i := i + 1].
    Sys print: s.
    Sys print: Sys clock.
    ^0
  ]
]
