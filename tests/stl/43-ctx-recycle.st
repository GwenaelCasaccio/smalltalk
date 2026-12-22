"Recyclage des contextes (st/30-interp.lisp, ctx-alloc / ctx-recycle!) : un contexte revenu sans
 s'être échappé est réutilisé par l'activation suivante de même taille ; un contexte visible de
 Smalltalk (thisContext et ses appelants, outer d'une closure, contextes d'un processus suspendu)
 ne l'est jamais. Ici : contextes gardés puis relus après beaucoup d'autres activations, closures
 évaluées après le retour de leur méthode, exceptions à travers les cadres, processus, et les
 mêmes avec le JIT des méthodes (seuil 1)"
Object subclass: RcProbe [
  | kept |
  "chaîne relue pendant que ses cadres vivent, après 10 000 activations (un contexte revenu perd
   son sender : do-return!)"
  deep: n [ n = 0 ifTrue: [^self chainAfterNoise: self primContext]. ^self deep: n - 1 ]
  chainAfterNoise: c0 [
    | c chain |
    self noise: 10000.
    chain := OrderedCollection new.
    c := c0.
    [c notNil and: [chain size < 8]] whileTrue: [chain add: c method selector. c := c sender].
    ^chain asArray
  ]
  "contexte rendu par sa méthode (revenu) puis relu : méthode, receveur, temporaire"
  here: x [ | t | t := x * 3. ^self primContext ]
  noise: n [ | s | s := 0. 1 to: n do: [:i | s := s + (self twice: i)]. ^s ]
  twice: x [ | t | t := x * 2. ^t ]
  counter [ | n | n := 0. ^[n := n + 1] ]
  adder: k [ ^[:x | x + k] ]
  fail: n [ n = 0 ifTrue: [^1 / 0]. ^(self fail: n - 1) + 1 ]
  safe: n [ ^[self fail: n] on: ZeroDivide do: [:e | e return: n negated] ]
  ens: log [ [log add: #in. self fail: 2] ensure: [log add: #out] ]
]
Eval [
  | p c chain b1 b2 r log sem proc frames |
  2 timesRepeat: [
    p := RcProbe new.
    "thisContext gardé, puis 10 000 activations : la chaîne des appelants est intacte"
    (p deep: 5) printNl.
    c := p here: 7.
    p noise: 10000.
    {c method selector. c receiver == p. c tempAt: 2} printNl.
    "closures évaluées après le retour de leur méthode et d'autres activations"
    b1 := p counter. b2 := p adder: 100.
    p noise: 10000.
    {b1 value. b1 value. b1 value. b2 value: 5} printNl.
    "exceptions à travers les cadres, ensure:"
    {p safe: 3. p safe: 7} printNl.
    log := OrderedCollection new.
    [p ens: log] on: ZeroDivide do: [:e | log add: #caught].
    log asArray printNl.
    "processus suspendu : ses cadres restent lisibles pendant que d'autres activations tournent"
    sem := Semaphore new.
    proc := [p twice: (sem wait; yourself) hash] fork.
    Processor yield.
    frames := OrderedCollection new.
    c := proc frameContext.
    p noise: 5000.
    [c notNil and: [frames size < 3]] whileTrue: [frames add: c label. c := c sender].
    frames asArray printNl.
    sem signal.
    Processor yield.
    "après le premier tour, chaque méthode est traduite dès sa deuxième activation"
    Lisp swapGlobal: 'stjit-threshold' with: 1].
  Lisp swapGlobal: 'stjit-threshold' with: (Lisp globalNamed: 'stjit-default-threshold') value.
  "le tas est cohérent"
  Smalltalk gc.
  (Lisp call: 'heap-verify') printNl
]
