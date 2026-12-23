"caseOf: : table de sauts (instruction JumpTable), clés entières de 0 à 4095, défaut"
SysModule subclass: VmCase [
  Count := 0.
  VmCase class >> kind: c [
    ^c caseOf: {[0] -> [100]. [#(1 2 3)] -> [200]. [7] -> [c + 1000]. [97] -> [97]} otherwise: [-1]
  ]
  VmCase class >> noElse: c [
    ^c caseOf: {[1] -> [11]. [3] -> [33]}
  ]
  VmCase class >> bump: c [
    c caseOf: {[0] -> [Count := Count + 1]. [1] -> [Count := Count + 10]} otherwise: [Count := Count + 100].
    ^Count
  ]
  VmCase class >> big: c [
    ^c caseOf: {[4095] -> [Sys putChar: 42. Sys putChar: 10. 1]} otherwise: [0]
  ]
  VmCase class >> main [
    <lisp: 'main!'>
    | i s |
    i := -2.
    [i < 10] whileTrue: [Sys print: (self kind: i). i := i + 1].
    Sys print: (self kind: 97). Sys print: (self kind: 98). Sys print: (self kind: 4095).
    "valeurs extrêmes : jamais d'erreur, le défaut"
    Sys print: (self kind: -9223372036854775807). Sys print: (self kind: 9223372036854775807).
    Sys print: (self noElse: 1). Sys print: (self noElse: 2). Sys print: (self noElse: 5).
    self bump: 0. self bump: 1. self bump: 9.
    Sys print: Count.
    Sys print: (self big: 4095). Sys print: (self big: 4094).
    s := 0.
    i := 0.
    [i < 3000] whileTrue: [s := s + (self kind: (i rem: 9)). i := i + 1].
    Sys print: s.
    ^0
  ]
]
