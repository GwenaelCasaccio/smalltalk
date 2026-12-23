"avec kids"
"Groupe de fils : 200 enfants (site 0), chacun garé jusqu'à sa demande k, rendent la somme de 0 à
 k - 1"
SysModule subclass: PoolMany [
  PoolMany class >> main [
    <lisp: 'main!'>
    | n ids i child id k s j t |
    Kids init.
    n := 200.
    ids := Kids free.
    i := 0.
    child := false.
    [i < n] whileTrue: [
      id := Kids spawn: 0.
      id = 0 ifTrue: [child := true. i := n] ifFalse: [Memory at: ids + (8 * i) put: id. i := i + 1]].
    child ifTrue: [
      k := Kids recvInt: 0.
      s := 0.
      j := 0.
      [j < k] whileTrue: [s := s + j. j := j + 1].
      Kids sendInt: 0 value: s.
      ^0].
    j := 0.
    [j < n] whileTrue: [Kids sendInt: (Memory at: ids + (8 * j)) value: 1000 + j. j := j + 1].
    t := 0.
    j := 0.
    [j < n] whileTrue: [t := t + (Kids recvInt: (Memory at: ids + (8 * j))). j := j + 1].
    Sys print: t.
    ^0
  ]
]
