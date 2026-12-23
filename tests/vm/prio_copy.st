"avec kids"
"Priorités : une copie garde la priorité de sa source, ou celle qu'on lui donne"
SysModule subclass: PrioCopy [
  PrioCopy class >> main [
    <lisp: 'main!'>
    | a c d |
    Kids init.
    a := Kids spawnWith: 'priority=7'.
    a = 0 ifTrue: [Kids recvInt: 0. ^0].
    [((Kids op: 79 text: '1') bitAnd: 2) = 0] whileTrue: [Sys idle: 1000].
    c := Kids spawnWith: 'from=1'.
    d := Kids spawnWith: 'from=1 priority=3'.
    Sys print: (Kids priority: c).
    Sys print: (Kids priority: d).
    Sys print: (Kids spawnWith: 'from=1 priority=10').
    Kids op: 80 text: '1'.
    Kids op: 80 text: '2'.
    Kids op: 80 text: '3'.
    ^0
  ]
]
