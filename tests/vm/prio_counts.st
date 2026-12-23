"avec kids"
"Priorités : deux enfants (sites 0 et 1) font chacun un travail (éléments 8 et 9) pendant que le
 parent attend (élément 10, en µs), puis rendent leur compte : 0 compter jusqu'à la demande ;
 1 compter jusqu'à une échéance de sa propre horloge ; 2 ne rien faire ; 3 dormir 200 ms puis
 compter ; 4 compter avec un enfant (site 2), les deux comptes ; 5 compter avec 20 enfants (site 2)"
SysModule subclass: PrioCounts [
  PrioCounts class >> timed [
    | c end |
    c := 0.
    end := Sys clock + 100000.
    [Sys clock < end] whileTrue: [c := c + 1].
    Kids recvInt: 0.
    ^Kids sendInt: 0 value: c
  ]
  PrioCounts class >> family [
    | g c |
    g := Kids spawn: 2.
    g = 0 ifTrue: [^Kids countUntilAsked].
    c := 0.
    [(Kids recv: 0) < 0] whileTrue: [c := c + 1].
    Kids sendInt: g value: 0.
    ^Kids sendInt: 0 value: c + (Kids recvInt: g)
  ]
  PrioCounts class >> family20 [
    | ids i k child c j t |
    ids := Kids free.
    i := 0.
    child := false.
    [i < 20] whileTrue: [
      k := Kids spawn: 2.
      k = 0 ifTrue: [child := true. i := 20] ifFalse: [Memory at: ids + (8 * i) put: k. i := i + 1]].
    child ifTrue: [^Kids countUntilAsked].
    c := 0.
    [(Kids recv: 0) < 0] whileTrue: [c := c + 1].
    j := 0.
    [j < 20] whileTrue: [Kids sendInt: (Memory at: ids + (8 * j)) value: 0. j := j + 1].
    t := 0.
    j := 0.
    [j < 20] whileTrue: [t := t + (Kids recvInt: (Memory at: ids + (8 * j))). j := j + 1].
    ^Kids sendInt: 0 value: c + t
  ]
  PrioCounts class >> work: k [
    k caseOf: {
      [0] -> [Kids countUntilAsked].
      [1] -> [self timed].
      [2] -> [Kids recvInt: 0. Kids sendInt: 0 value: 0].
      [3] -> [Sys idle: 200000. Kids countUntilAsked].
      [4] -> [self family].
      [5] -> [self family20]} otherwise: [Sys trap: 7].
    ^0
  ]
  PrioCounts class >> main [
    <lisp: 'main!'>
    | a b |
    Kids init.
    a := Kids spawn: 0.
    a = 0 ifTrue: [^self work: (Kids param: 8 or: 0)].
    b := Kids spawn: 1.
    b = 0 ifTrue: [^self work: (Kids param: 9 or: 0)].
    Sys idle: (Kids param: 10 or: 0).
    Kids sendInt: a value: 0.
    Kids sendInt: b value: 0.
    Sys print: (Kids recvInt: a).
    Sys print: (Kids recvInt: b).
    ^0
  ]
]
