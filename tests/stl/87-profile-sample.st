"Profileur, échantillonnage (primitives 267-270) : arbre d'appels relevé tous les N instructions"
Object subclass: PFib [
  fib: n [ n < 2 ifTrue: [^n]. ^(self fib: n - 1) + (self fib: n - 2) ]
  loop: k [ | s | s := 0. 1 to: k do: [:i | s := s + (i \\ 7)]. ^s ]
]
Object subclass: ProfRaw [
  ProfRaw class >> primStart: p [ ^self primStart: p counts: false ]
  ProfRaw class >> primStart: p counts: c [ <primitive: 267> ^self error: 'start' ]
  ProfRaw class >> primStop [ <primitive: 268> ^self error: 'stop' ]
  ProfRaw class >> primData [ <primitive: 269> ^nil ]
  ProfRaw class >> primIsOn [ <primitive: 270> ^false ]
]
Eval [ | d objs nodes w byKey names key tot |
  ProfRaw primIsOn printNl.
  ProfRaw primStart: 1000.
  ProfRaw primIsOn printNl.
  (PFib new fib: 18) printNl.
  (PFib new loop: 3000) printNl.
  ProfRaw primStop.
  ProfRaw primIsOn printNl.
  d := ProfRaw primData.
  objs := d at: 1. nodes := d at: 2.
  "échantillons et poids total"
  ((d at: 3) > 100) printNl.
  ((d at: 4) > ((d at: 3) * 900)) printNl.
  (d at: 5) printNl.
  "poids propre par fonction (feuilles de clé 0, rangées sous leur parent)"
  byKey := Dictionary new. tot := 0.
  1 to: nodes size by: 6 do: [:i |
    (nodes at: i) = 0 ifTrue: [
      key := nodes at: ((nodes at: i + 2) * 6) + 1.
      byKey at: key put: (byKey at: key ifAbsent: [0]) + (nodes at: i + 3).
      tot := tot + (nodes at: i + 3)]].
  (tot = (d at: 4)) printNl.
  names := Dictionary new.
  byKey keysAndValuesDo: [:k :v | | o |
    o := k > 0 ifTrue: [objs at: k] ifFalse: [nil].
    (o isKindOf: CompiledMethod) ifTrue: [names at: o selector put: v]].
  "fib domine, loop: est vu, ses lignes sont relevées"
  ((names at: #fib: ifAbsent: [0]) > (tot // 2)) printNl.
  ((names at: #loop: ifAbsent: [0]) > 0) printNl.
  "chaque nœud a un parent valide, la racine en tête"
  ((nodes at: 1) = -9) printNl.
  ((1 to: nodes size // 6) allSatisfy: [:k | k = 1 or: [((nodes at: (k - 1) * 6 + 3) between: 0 and: k - 2)]]) printNl.
  "les lignes de fib: sont relevées (corps sur la ligne 1 de la méthode)"
  ((1 to: nodes size by: 6) anySatisfy: [:i | (nodes at: i) = 0 and: [(nodes at: i + 1) = 1]]) printNl ]
