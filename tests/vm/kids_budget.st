"avec kids"
"VM enfants : un budget (VM_BUDGET, 81) met l'enfant en pause exactement, il reprend et rend la
 même somme ; budget accepté (0), en pause et vivant (33), rien reçu (-11), puis la somme"
SysModule subclass: KidsBudget [
  KidsBudget class >> waitWhile: mask is: v id: id [
    | tries |
    tries := 0.
    [((Kids state: id) bitAnd: mask) = v and: [tries < 30000]] whileTrue: [Kids pause: 1000. tries := tries + 1].
    ^0
  ]
  KidsBudget class >> main [
    <lisp: 'main!'>
    | id s i |
    Kids init.
    id := Kids spawn: 0.
    id = 0 ifTrue: [
      Kids recvInt: 0.
      s := 0.
      i := 0.
      [i < 100000] whileTrue: [s := s + i. i := i + 1].
      Kids pause: 100000.
      Kids sendInt: 0 value: s.
      ^0].
    Sys idle: 100000.
    Sys print: (Kids op: 81 id: id then: '5000').
    Kids sendInt: id value: 1.
    self waitWhile: 33 is: 1 id: id.
    Sys print: ((Kids state: id) bitAnd: 33).
    ((Kids state: id) bitAnd: 33) = 33 ifTrue: [
      Sys print: (Kids recv: id).
      Kids op: 81 id: id then: '-'.
      self waitWhile: 17 is: 1 id: id.
      ((Kids state: id) bitAnd: 16) = 16
        ifTrue: [Sys print: (Kids recvInt: id)]
        ifFalse: [Sys print: (Kids state: id)]].
    ^0
  ]
]
