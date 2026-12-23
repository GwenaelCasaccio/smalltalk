"Exécuteur : une attente (30 ms) gare la VM sans bloquer le fil"
SysModule subclass: VmExecWait [
  VmExecWait class >> main [
    <lisp: 'main!'>
    Sys print: 1.
    Sys print: (Sys idle: 30000).
    Sys print: 7.
    ^0
  ]
]
