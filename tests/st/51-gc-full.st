"avec rt"
"Collecte complète (gc!) : ce qui survit est exactement ce qui est atteignable depuis les racines.
 Vivant ou mort se lit par une cellule faible (vidée, st-nil, quand l'objet meurt). Un objet ancien
 ne bouge plus (marquage et balayage, sans compactage ici) : son adresse se garde en mot à travers
 les collectes ; un jeune se relit par sa racine."
SysModule subclass: RtGcFull [
  RtGcFull class >> setUp [
    Lisp call: 'om-init!' with: 65536.
    ^0
  ]
  "objet enraciné rendu ancien (recopié dans un survivant, puis promu), son adresse"
  RtGcFull class >> aged: r [
    Lisp call: 'gc-minor!'.
    Lisp call: 'gc-minor!'.
    ^(Lisp call: 'root-get' with: r) as: 'Word'
  ]
  RtGcFull class >> weak: w [ ^(Lisp call: 'vec-get' with: (Lisp at: 'weak-cells') with: w) as: 'Word' ]
  RtGcFull class >> alive: w [ ^(self weak: w) ~= ((Lisp at: 'st-nil') as: 'Word') ]
  RtGcFull class >> unroot: r [ ^Lisp call: 'vec-set!' with: (Lisp at: 'st-roots') with: r with: (Lisp at: 'st-nil') ]
  RtGcFull class >> rootOf: r [ ^(Lisp call: 'root-get' with: r) as: 'Word' ]
  RtGcFull class >> at: o i: i [ ^(Lisp call: 'oop-at' with: o with: i) as: 'Word' ]
  RtGcFull class >> testHelpers [
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  "népotisme : un jeune tenu seulement par un ancien mort de l'ensemble mémorisé ; la collecte
   mineure prend l'ensemble mémorisé pour racine, morts compris ; si le marquage partait ensuite des
   survivants supposés vivants, le jeune survivrait à la collecte complète"
  RtGcFull class >> testNepotism [
    | hr h y s w1 w2 wh cleared |
    hr := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 2).
    h := self aged: hr.
    Rt eq: (Lisp call: 'young?' with: h) to: 0.
    self unroot: hr.
    "h est mort ; un jeune y est écrit (barrière : h mémorisé), lui-même porteur d'un second jeune"
    y := Lisp call: 'array-new' with: 1.
    Lisp call: 'oop-at-put!' with: h with: 0 with: y.
    s := Lisp call: 'st-string' with: 'jeune derrière un mort'.
    Lisp call: 'oop-at-put!' with: (self at: h i: 0) with: 0 with: s.
    Rt eq: (Lisp call: 'remembered?' with: h) to: 1.
    w1 := Lisp call: 'weak-new!' with: (self at: h i: 0).
    w2 := Lisp call: 'weak-new!' with: (self at: (self at: h i: 0) i: 0).
    wh := Lisp call: 'weak-new!' with: h.
    cleared := Lisp at: 'weak-cleared'.
    Lisp call: 'gc!'.
    Rt eq: (self alive: wh) to: 0.
    Rt eq: (self alive: w1) to: 0.
    Rt eq: (self alive: w2) to: 0.
    Rt eq: (Lisp at: 'weak-cleared') to: cleared + 3.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  "même chose quand le porteur mort a déjà gardé son jeune à travers une collecte mineure (le jeune
   est dans un espace survivant au moment de la collecte complète)"
  RtGcFull class >> testDeadHolderAfterMinor [
    | hr h s w |
    hr := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 1).
    h := self aged: hr.
    self unroot: hr.
    s := Lisp call: 'st-string' with: 'survivant derrière un mort'.
    Lisp call: 'oop-at-put!' with: h with: 0 with: s.
    w := Lisp call: 'weak-new!' with: (self at: h i: 0).
    Lisp call: 'gc-minor!'.
    Rt eq: (self alive: w) to: 1.
    Rt eq: (Lisp call: 'young?' with: (self weak: w)) to: 1.
    Lisp call: 'gc!'.
    Rt eq: (self alive: w) to: 0.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  "témoin : un porteur ancien vivant garde son jeune, promu par la collecte complète"
  RtGcFull class >> testLiveOldHolder [
    | kr k s w |
    kr := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 1).
    k := self aged: kr.
    s := Lisp call: 'st-string' with: 'jeune derrière un vivant'.
    Lisp call: 'oop-at-put!' with: k with: 0 with: s.
    w := Lisp call: 'weak-new!' with: (self at: k i: 0).
    Lisp call: 'gc!'.
    Rt eq: (self alive: w) to: 1.
    Rt eq: (self weak: w) to: (self at: (self rootOf: kr) i: 0).
    Rt eq: (Lisp call: 'young?' with: (self at: (self rootOf: kr) i: 0)) to: 0.
    Rt eq: (Lisp call: 'st-str=' with: (self at: (self rootOf: kr) i: 0) with: 'jeune derrière un vivant') to: 1.
    "plus rien de jeune : le porteur n'est plus mémorisé"
    Rt eq: (Lisp call: 'remembered?' with: (self rootOf: kr)) to: 0.
    ^0
  ]
  "jeune enraciné directement : gardé, promu ; nursery vide après gc!"
  RtGcFull class >> testRootedYoung [
    | yr w |
    yr := Lisp call: 'root-add!' with: (Lisp call: 'st-string' with: 'racine jeune').
    w := Lisp call: 'weak-new!' with: (Lisp call: 'root-get' with: yr).
    Lisp call: 'gc!'.
    Rt eq: (self alive: w) to: 1.
    Rt eq: (Lisp call: 'young?' with: (self rootOf: yr)) to: 0.
    Rt eq: (self weak: w) to: (self rootOf: yr).
    Rt eq: (Lisp at: 'surv-free') to: (Lisp at: 'surv-from').
    Rt eq: (Lisp at: 'om-free') to: (Lisp at: 'eden-base').
    ^0
  ]
  "cycle mort entre un ancien et un jeune : tout disparaît en une collecte ; le mort libéré rend sa
   place (un bloc libre ou la zone d'allocation la reprend)"
  RtGcFull class >> testDeadCycle [
    | cr old young w6 w7 before dr |
    cr := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 1).
    old := self aged: cr.
    self unroot: cr.
    young := Lisp call: 'array-new' with: 1.
    Lisp call: 'oop-at-put!' with: old with: 0 with: young.
    Lisp call: 'oop-at-put!' with: (self at: old i: 0) with: 0 with: old.
    w6 := Lisp call: 'weak-new!' with: old.
    w7 := Lisp call: 'weak-new!' with: (self at: old i: 0).
    Lisp call: 'gc!'.
    Rt eq: (self alive: w6) to: 0.
    Rt eq: (self alive: w7) to: 0.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    before := Lisp call: 'old-free-bytes'.
    dr := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 40).
    self aged: dr.
    Rt true: (Lisp call: 'old-free-bytes') < before.
    self unroot: dr.
    Lisp call: 'gc!'.
    Rt true: (Lisp call: 'old-free-bytes') >= before.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  RtGcFull class >> main [
    <lisp: 'rt-test!'>
    | k |
    k := Rt requested.
    k < 0 ifTrue: [Sys print: 6. ^0].
    self setUp.
    k caseOf: {
      [0] -> [self testHelpers].
      [1] -> [self testNepotism].
      [2] -> [self testDeadHolderAfterMinor].
      [3] -> [self testLiveOldHolder].
      [4] -> [self testRootedYoung].
      [5] -> [self testDeadCycle]} otherwise: [Sys trap: 7].
    ^0
  ]
]
