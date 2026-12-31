"JIT des méthodes Smalltalk (st/31-stjit.lisp) : seuil 1, chaque méthode est traduite en code de la
 VM dès sa deuxième activation ; mêmes résultats que l'interpréteur : arithmétique (chemin rapide,
 débordement, repli par envoi), comparaisons fusionnées avec les sauts, blocs et variables
 englobantes, variables d'instance et globales, super, cascades, exceptions et ensure:, retours
 non locaux, pile
 d'appels et lignes du débogueur, processus préemptés dans une boucle compilée, collectes pendant
 le code compilé, méthode redéfinie"
Object subclass: JitCell [
  | a b |
  a [ ^a ]
  a: x [ a := x ]
  sum: n [ | s | s := 0. 1 to: n do: [:i | s := s + i]. ^s ]
  fib: n [ n < 2 ifTrue: [^n]. ^(self fib: n - 1) + (self fib: n - 2) ]
  mix: x [ ^(x + 1) * 2 - (x // 3) ]
  big [ ^SmallInteger maxVal + 1 ]
  cmp: x with: y [ ^{x < y. x <= y. x > y. x >= y. x = y. x ~= y. x == y} ]
  loop: n [ | i r | i := 0. r := OrderedCollection new. [i < n] whileTrue: [i := i + 1. i odd ifTrue: [r add: i]]. ^r asArray ]
  outer: n [ | k blk | k := 10. blk := [:x | k := k + x. k]. 1 to: n do: [:i | blk value: i]. ^k ]
  ivars: n [ 1 to: n do: [:i | a := i. b := (b ifNil: [0]) + a]. ^b ]
  cascade [ ^OrderedCollection new add: 1; add: 2; yourself ]
  safe: x [ ^[10 // x] on: ZeroDivide do: [:e | #zero] ]
  ens: log [ ^[log add: #body. 1] ensure: [log add: #ensure] ]
  fail: n [
    n = 0 ifTrue: [^self error: 'profond'].
    ^self fail: n - 1
  ]
  alloc: n [ | t | t := 0. 1 to: n do: [:i | t := t + (Array new: 10) size]. ^t ]
  answer [ ^1 ]
  find: x in: coll [ coll do: [:e | e = x ifTrue: [^e * 2]]. ^nil ]
  nlrEnsure: log [ [#(1 2) do: [:e | ^e]] ensure: [log add: #nlr]. ^0 ]
  escaper [ ^[:v | ^v] ]
]
Object subclass: JitNum [
  + y [ ^100 ]
  // y [ ^7 ]
]
JitCell subclass: JitSub [
  answer [ ^super answer + 41 ]
  mix: x [ ^(super mix: x) + 1000 ]
]
Object subclass: JitGet [
  | v |
  v [ ^v ]
  setV: x [ v := x ]
]
Object subclass: JitNotGet [
  v [ ^#calcul ]
]
SmallInteger extend [ v [ ^self negated ] ]
JitCell extend [
  readAll: arr [ | out | out := OrderedCollection new. arr do: [:o | out add: o v]. ^out asArray ]
]

Eval [
  | c log before f p n e frames g g2 fails |
  "(refus comptés pendant le test seulement : au chargement, une grande méthode sans boucle reste à l'interpréteur, #427)"
  fails := (Lisp globalNamed: 'stjit-failures') value.
  Lisp swapGlobal: 'stjit-threshold' with: 1.
  before := (Lisp globalNamed: 'stjit-compiled') value.
  c := JitCell new.
  "chaque cas deux fois : la première activation compte, la deuxième passe par le code compilé"
  2 timesRepeat: [(c sum: 1000) printNl].
  2 timesRepeat: [(c fib: 15) printNl].
  2 timesRepeat: [(c mix: 7) printNl. (c mix: -7) printNl].
  2 timesRepeat: [([c big] on: Error do: [:x | x messageText]) printNl].
  2 timesRepeat: [(c cmp: 3 with: 4) printNl. (c cmp: 'a' with: 'b') printNl. (c cmp: 5 with: 5) printNl. {c == c. c == 3} printNl].
  "opérandes qui ne sont pas des SmallIntegers : envoi normal"
  2 timesRepeat: [(c mix: JitNum new) printNl].
  2 timesRepeat: [(c loop: 10) printNl].
  2 timesRepeat: [(c outer: 4) printNl].
  2 timesRepeat: [(JitCell new ivars: 5) printNl].
  2 timesRepeat: [c cascade printNl].
  2 timesRepeat: [(c safe: 0) printNl. (c safe: 5) printNl].
  log := OrderedCollection new.
  2 timesRepeat: [(c ens: log) printNl].
  log asArray printNl.
  2 timesRepeat: [JitSub new answer printNl. (JitSub new mix: 7) printNl].
  "retours non locaux depuis le code compilé : direct, à travers ensure:, maison morte reprise"
  log := OrderedCollection new.
  3 timesRepeat: [{c find: 3 in: #(1 2 3 4). c find: 9 in: #(1 2). c nlrEnsure: log.
    [c escaper value: 5] on: BlockCannotReturn do: [:x | x resume: #repris]} printNl].
  log asArray printNl.
  "pile d'appels : lignes exactes depuis le code compilé"
  2 timesRepeat: [
    frames := [c fail: 3. nil] on: Error do: [:x | x debugFrames].
    ((frames first: 4) collect: [:fr | fr label , ':' , fr currentLine printString]) printNl].
  "collectes pendant le code compilé"
  2 timesRepeat: [(c alloc: 20000) printNl].
  "un processus préempté dans une boucle compilée, puis terminé"
  n := 0.
  p := [[true] whileTrue: [n := n + 1]] forkAt: Processor activePriority - 1.
  [n > 1000] whileFalse: [(Delay forMilliseconds: 1) wait].
  p terminate.
  p isTerminated printNl.
  "méthode redéfinie : la nouvelle (pas encore compilée) répond"
  2 timesRepeat: [c answer printNl].
  JitCell compile: 'answer [ ^2 ]'.
  2 timesRepeat: [c answer printNl].
  "accesseurs lus sur place par le code traduit (cache en ligne sur une méthode ^ivar) : site
   polymorphe (accesseur, méthode ordinaire, SmallInteger), accesseur redéfini, objet transféré"
  g := JitGet new setV: 7.
  3 timesRepeat: [(c readAll: {g. g. JitNotGet new. 5. g. g}) printNl].
  JitGet compile: 'v [ ^v * 10 ]'.
  2 timesRepeat: [(c readAll: {g. g}) printNl].
  JitGet compile: 'v [ ^v ]'.
  2 timesRepeat: [(c readAll: {g. g}) printNl].
  g2 := JitGet new setV: 8.
  g becomeForward: g2.
  2 timesRepeat: [(c readAll: {g. g}) printNl].
  (((Lisp globalNamed: 'stjit-compiled') value - before) > 15) printNl.
  "(this Eval's own refusal is not counted: its inlined timesRepeat: loops make it a candidate, and its
   bytes are above stjit-max-bytes; a refused method keeps 0 in jitState)"
  ((Lisp globalNamed: 'stjit-failures') value - fails - ((thisContext method instVarAt: 12) == 0 ifTrue: [1] ifFalse: [0])) printNl.
  Lisp swapGlobal: 'stjit-threshold' with: (Lisp globalNamed: 'stjit-default-threshold') value
]
