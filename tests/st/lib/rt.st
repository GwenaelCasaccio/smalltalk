"Bibliothèque des tests du runtime (tests/st, épique #299, étape 10i-3d) : mise devant un test dont
 la première ligne est avec rt entre guillemets doubles. Un écart écrit les deux valeurs (Sys print:)
 puis arrête la VM (trap 7) : le harnais montre la sortie et la pile d'appels."
SysModule subclass: Rt [
  "a = b"
  Rt class >> eq: a to: b [
    a = b ifFalse: [Sys print: a. Sys print: b. Sys trap: 7].
    ^0
  ]
  "a ~= b"
  Rt class >> ne: a to: b [
    a = b ifTrue: [Sys print: a. Sys trap: 7].
    ^0
  ]
  "même objet"
  Rt class >> same: a as: b [
    <args: #('Oop' 'Oop')>
    a = b ifFalse: [Sys print: (a as: 'Word'). Sys print: (b as: 'Word'). Sys trap: 7].
    ^0
  ]
  "objets différents"
  Rt class >> differ: a from: b [
    <args: #('Oop' 'Oop')>
    a = b ifTrue: [Sys print: (a as: 'Word'). Sys trap: 7].
    ^0
  ]
  "c vrai (non nul)"
  Rt class >> true: c [
    c = 0 ifTrue: [Sys trap: 7].
    ^0
  ]
  "c faux (nul)"
  Rt class >> false: c [
    c = 0 ifFalse: [Sys print: c. Sys trap: 7].
    ^0
  ]
  "numéro du test demandé (élément de démarrage 0, en décimal), ou -1 : le lanceur demande alors le
   nombre de tests"
  Rt class >> requested [
    | buf n v i |
    buf := Memory spareBase.
    Memory u8At: buf put: $0.
    n := Sys op: 60 p1: buf l1: 1 p2: 0 l2: 0.
    n < 0 ifTrue: [^-1].
    Sys op: 21 p1: buf l1: n p2: 0 l2: 0.
    v := 0.
    i := 0.
    [i < n] whileTrue: [v := v * 10 + ((Memory u8At: buf + i) - $0). i := i + 1].
    ^v
  ]
]
