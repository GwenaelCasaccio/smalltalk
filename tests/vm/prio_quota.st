"avec kids"
"Quota de VM d'un sous-arbre (maxvms=N, VM_MAXVMS 87) : 3 créés puis EAGAIN ; vus de l'enfant,
 3 descendants, pas le droit de changer sa limite ; le parent lit et change la limite ; la racine
 compte A et ses 3 enfants"
SysModule subclass: PrioQuota [
  PrioQuota class >> main [
    <lisp: 'main!'>
    | a i r ok fail |
    Kids init.
    a := Kids spawnWith: 'maxvms=3'.
    a = 0 ifTrue: [
      i := 0.
      ok := 0.
      fail := 0.
      [i < 5] whileTrue: [
        r := Kids spawnWith: 'det'.
        r = 0
          ifTrue: [Kids recvInt: 0. i := 99]
          ifFalse: [r > 0 ifTrue: [ok := ok + 1] ifFalse: [fail := r]. i := i + 1]].
      i < 99 ifTrue: [
        Kids sendInt: 0 value: ok.
        Kids sendInt: 0 value: fail.
        Kids sendInt: 0 value: (Kids op: 87 text: '0').
        Kids sendInt: 0 value: (Kids op: 87 text: '0 9').
        Kids recvInt: 0].
      ^0].
    Sys print: (Kids recvInt: a).
    Sys print: (Kids recvInt: a).
    Sys print: (Kids recvInt: a).
    Sys print: (Kids recvInt: a).
    Sys print: (Kids op: 87 text: '1').
    Sys print: (Kids op: 87 text: '1 5').
    Sys print: (Kids op: 87 text: '1 -').
    Sys print: (Kids op: 87 text: '1 4').
    Sys print: (Kids op: 87 text: '9').
    Sys print: (Kids op: 87 text: '1 x').
    Sys print: (Kids op: 87 text: '0').
    Sys print: (Kids spawnWith: 'maxvms=x').
    ^0
  ]
]
