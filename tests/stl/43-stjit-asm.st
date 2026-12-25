"JIT des méthodes Smalltalk par l'émetteur direct (SysRtAsm, épique #299, étape 10f) : seuil 1, la
 traduction de chaque méthode est lue, pliée et assemblée dans le runtime puis ajoutée au code par
 CODE_APPEND, sans le service de compilation de la VM ; mêmes résultats que l'interpréteur
 (arithmétique et débordement, comparaisons, blocs et variables englobantes, variables d'instance,
 super, exceptions et ensure:, retours non locaux, collectes, préemption), aucun texte refusé. Le
 job jit de la CI arrête au premier texte refusé (ST_JIT_EMIT=3)"
Object subclass: AsmCell [
  | a b |
  sum: n [ | s | s := 0. 1 to: n do: [:i | s := s + i]. ^s ]
  fib: n [ n < 2 ifTrue: [^n]. ^(self fib: n - 1) + (self fib: n - 2) ]
  mix: x [ ^(x + 1) * 2 - (x // 3) ]
  big [ ^SmallInteger maxVal + 1 ]
  cmp: x with: y [ ^{x < y. x <= y. x > y. x >= y. x = y. x ~= y. x == y} ]
  loop: n [ | i r | i := 0. r := OrderedCollection new. [i < n] whileTrue: [i := i + 1. i odd ifTrue: [r add: i]]. ^r asArray ]
  outer: n [ | k blk | k := 10. blk := [:x | k := k + x. k]. 1 to: n do: [:i | blk value: i]. ^k ]
  ivars: n [ 1 to: n do: [:i | a := i. b := (b ifNil: [0]) + a]. ^b ]
  safe: x [ ^[10 // x] on: ZeroDivide do: [:e | #zero] ]
  ens: log [ ^[log add: #body. 1] ensure: [log add: #ensure] ]
  find: x in: coll [ coll do: [:e | e = x ifTrue: [^e * 2]]. ^nil ]
  alloc: n [ | t | t := 0. 1 to: n do: [:i | t := t + (Array new: 10) size]. ^t ]
  strings: n [ | s | s := WriteStream on: String new. 1 to: n do: [:i | s print: i; nextPut: $,]. ^s contents size ]
  floats: x [ ^(x * 1.5) + (x / 4) ]
  answer [ ^1 ]
]
AsmCell subclass: AsmSub [
  answer [ ^super answer + 41 ]
]

Eval [
  | c log before refused n p old fails |
  old := (Lisp globalNamed: 'stjit-emit') value.
  "(grandes méthodes traduites aussi le temps du test : par défaut, au-delà de 400 octets elles restent à l'interpréteur, #427)"
  Lisp swapGlobal: 'stjit-max-bytes' with: 1500.
  fails := (Lisp globalNamed: 'stjit-failures') value.
  Lisp swapGlobal: 'stjit-threshold' with: 1.
  Lisp swapGlobal: 'stjit-emit' with: 1.
  before := (Lisp globalNamed: 'stjit-compiled') value.
  refused := (Lisp globalNamed: 'stjit-asm-refused') value.
  c := AsmCell new.
  "chaque cas deux fois : la première activation compte, la deuxième passe par le code traduit"
  2 timesRepeat: [(c sum: 1000) printNl].
  2 timesRepeat: [(c fib: 15) printNl].
  2 timesRepeat: [(c mix: 7) printNl. (c mix: -7) printNl].
  2 timesRepeat: [([c big] on: Error do: [:x | x messageText]) printNl].
  2 timesRepeat: [(c cmp: 3 with: 4) printNl. (c cmp: 'a' with: 'b') printNl].
  2 timesRepeat: [(c loop: 10) printNl].
  2 timesRepeat: [(c outer: 4) printNl].
  2 timesRepeat: [(AsmCell new ivars: 5) printNl].
  2 timesRepeat: [(c safe: 0) printNl. (c safe: 5) printNl].
  log := OrderedCollection new.
  2 timesRepeat: [(c ens: log) printNl].
  log asArray printNl.
  2 timesRepeat: [AsmSub new answer printNl].
  2 timesRepeat: [{c find: 3 in: #(1 2 3 4). c find: 9 in: #(1 2)} printNl].
  2 timesRepeat: [(c alloc: 20000) printNl].
  2 timesRepeat: [(c strings: 200) printNl].
  2 timesRepeat: [(c floats: 8) printNl].
  "un processus préempté dans une boucle traduite, puis terminé"
  n := 0.
  p := [[true] whileTrue: [n := n + 1]] forkAt: Processor activePriority - 1.
  [n > 1000] whileFalse: [(Delay forMilliseconds: 1) wait].
  p terminate.
  p isTerminated printNl.
  (((Lisp globalNamed: 'stjit-compiled') value - before) > 15) printNl.
  ((Lisp globalNamed: 'stjit-asm-refused') value - refused) printNl.
  ((Lisp globalNamed: 'stjit-failures') value - fails) printNl.
  Lisp swapGlobal: 'stjit-emit' with: old.
  Lisp swapGlobal: 'stjit-max-bytes' with: 400.
  Lisp swapGlobal: 'stjit-threshold' with: (Lisp globalNamed: 'stjit-default-threshold') value
]
