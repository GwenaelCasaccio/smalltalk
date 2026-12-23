"avec kids"
"Quota de VM : petits-enfants comptés ; une place rendue quand une VM est détruite"
SysModule subclass: PrioQuota2 [
  PrioQuota2 class >> main [
    <lisp: 'main!'>
    | b g h k |
    Kids init.
    b := Kids spawnWith: 'maxvms=2'.
    b = 0 ifFalse: [
      Sys print: (Kids recvInt: b).
      Sys print: (Kids recvInt: b).
      Sys print: (Kids recvInt: b).
      Sys print: (Kids recvInt: b).
      ^0].
    g := Kids spawnWith: 'det'.
    g = 0 ifTrue: [
      h := Kids spawnWith: 'det'.
      h = 0 ifTrue: [Kids recvInt: 0. ^0].
      Kids sendInt: 0 value: (Kids spawnWith: 'det').
      Kids recvInt: 0.
      ^0].
    Kids sendInt: 0 value: (Kids recvInt: g).
    Kids sendInt: 0 value: (Kids spawnWith: 'det').
    Kids kill: g.
    Kids sendInt: 0 value: (Kids op: 87 text: '0').
    k := Kids spawnWith: 'det'.
    k = 0 ifTrue: [^0].
    Kids sendInt: 0 value: k > 0.
    Kids recvInt: 0.
    ^0
  ]
]
