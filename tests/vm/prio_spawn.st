"avec kids"
"Priorités : donnée au fork, changée par le parent seulement (VM_PRIORITY, 86) ; EINVAL 22,
 ESRCH 3, EPERM 1"
SysModule subclass: PrioSpawn [
  PrioSpawn class >> main [
    <lisp: 'main!'>
    | a d |
    Kids init.
    a := Kids spawnWith: 'priority=7'.
    a = 0 ifTrue: [
      Kids sendInt: 0 value: (Kids priority: 0).
      Kids sendInt: 0 value: (Kids op: 86 text: '0 3').
      ^0].
    Sys print: (Kids recvInt: a).
    Sys print: (Kids recvInt: a).
    Sys print: (Kids priority: a).
    Sys print: (Kids op: 86 text: '1 2').
    Sys print: (Kids priority: a).
    Sys print: (Kids op: 86 text: '1 0').
    Sys print: (Kids op: 86 text: '1 10').
    Sys print: (Kids op: 86 text: '1 x').
    Sys print: (Kids op: 86 text: '9 5').
    Sys print: (Kids op: 86 text: '1099511627776').
    Sys print: (Kids priority: 0).
    Sys print: (Kids spawnWith: 'priority=0').
    Sys print: (Kids spawnWith: 'priority=12').
    d := Kids spawnWith: ''.
    d = 0 ifTrue: [Kids sendInt: 0 value: 0. ^0].
    Sys print: (Kids priority: d).
    Kids recvInt: d.
    ^0
  ]
]
