"Exécuteur : attend 40 ms puis écrit l'heure (µs depuis le démarrage de la VM)"
SysModule subclass: VmExecSleeper [
  VmExecSleeper class >> main [
    <lisp: 'main!'>
    Sys idle: 40000.
    Sys print: Sys clock.
    ^0
  ]
]
