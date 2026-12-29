"Désoptimisation (épique du JIT adaptatif, étape 4 ; st/kernel/85-optimizer.st, st/32-optimized.lisp).
 Oracle : pour chaque méthode d'exemple et chaque instruction atteinte, une version optimisée qui
 désoptimise juste avant cette instruction (cadre identique) rend le même résultat que l'originale ;
 cadres inlinés reconstruits ; activation arrêtée dans un envoi désoptimisée par le parcours de la
 pile ; refus des cadres invalides."
Object subclass: DeoptSample [
  | a b |
  arith: n [ | s | s := 0. 1 to: n do: [:i | s := s + (i * i)]. ^s ]
  cond: x [ ^x > 3 ifTrue: [x * 2] ifFalse: [x - 1] ]
  helper: x [ ^x + 1 ]
  helper: x with: y [ ^x * 10 + y ]
  nested: x [ a := 5. ^self helper: (x + (self helper: x)) with: a ]
  blocky [ | sum blk | sum := 0. blk := [:x | sum := sum + x]. 1 to: 5 do: [:i | blk value: i]. ^sum ]
  cascade [ ^(OrderedCollection new add: 1; add: 2; yourself) asArray ]
  boom [ ^1 / 0 ]
  guarded [ | r | r := [self boom] on: ZeroDivide do: [:e | -1]. ^r + 10 ]
  ensured [ | log | log := OrderedCollection new. [log add: 1] ensure: [log add: 2]. log add: 3. ^log asArray ]
  nonLocal: c [ c do: [:x | x > 2 ifTrue: [^x]]. ^0 ]
  ivars [ a := 3. b := a + 4. ^a * b ]
  yielding [ | s | s := 0. 1 to: 3 do: [:i | Processor yield. s := s + i]. ^s ]
  inner: y [ | t | t := y * 2. b := self primContext sender. ^t + 3 ]
  outer: x [ ^(self inner: x) + 1 ]
  probe [ ^Deoptimizer deoptimizeActiveStack ]
  suspended [ | r | r := self probe. ^r + 1 ]
  refuse: aBlock [ ^StructureMirror system deoptimize: self primContext above: nil frames: (aBlock value: self primContext) ]
  b [ ^b ]
]

TestCase subclass: DeoptimizationTest [
  | links lock |
  DeoptimizationTest class >> defaultTimeoutMs [ ^300000 ]
  "links : rempli aussi par les processus de testOracleWithPreemptedProcesses (exclusion mutuelle)"
  setUp [ links := OrderedCollection new. lock := Semaphore forMutualExclusion ]
  tearDown [ links do: [:m | StructureMirror system linkOptimized: nil for: m dependencies: #()] ]
  deopts [ ^(Lisp globalNamed: 'opt-deopts') value ]
  "copie de m avec, avant l'instruction à p, PUSH_CONTEXT PUSH_LIT point SEND #deoptimize: RETURN_TOP"
  optimized: m deoptAt: p point: aPoint [
    | code out lits cm seq |
    code := m bytecodes.
    lits := (m literals ifNil: [#()]) , (Array with: aPoint with: #deoptimize:).
    seq := {32. 4. lits size - 2. 15. lits size - 1. 1. 17}.
    out := OrderedCollection new.
    (StBytecodeReader on: m) instructions do: [:i | | pc op t |
      pc := i at: 1. op := i at: 2.
      pc = p ifTrue: [out addAll: seq].
      out add: op.
      (op between: 20 and: 22)
        ifTrue: [t := i at: 3. t > p ifTrue: [t := t + seq size]. out add: (t bitAnd: 255); add: (t bitShift: -8)]
        ifFalse: [pc + 1 to: pc + ((StBytecodeReader on: m) lengthOf: op) - 1 do: [:k | out add: (code at: k + 1)]]].
    cm := CompiledMethod basicNew.
    cm instVarAt: 1 put: m numArgs.
    cm instVarAt: 2 put: m numTemps.
    cm instVarAt: 3 put: m stackSize + 2.
    cm instVarAt: 4 put: lits.
    cm instVarAt: 5 put: (ByteArray withAll: out).
    cm instVarAt: 6 put: m selector.
    cm instVarAt: 7 put: m methodClass.
    cm instVarAt: 8 put: 0.
    cm instVarAt: 11 put: (m instVarAt: 11).
    ^cm
  ]
  link: opt for: m [
    lock critical: [links add: m].
    StructureMirror system linkOptimized: opt for: m dependencies: #()
  ]
  unlink: m [ StructureMirror system linkOptimized: nil for: m dependencies: #() ]
  "désoptimisation à chaque instruction atteinte de sel ; rend le nombre de points essayés"
  oracle: sel args: args [ ^self oracle: sel args: args counting: true ]
  "counting false : d'autres processus désoptimisent en même temps (le compte est global)"
  oracle: sel args: args counting: counting [
    | m expected reader n total |
    m := DeoptSample >> sel.
    expected := (DeoptSample new perform: sel withArguments: args) printString.
    reader := StBytecodeReader on: m.
    n := 0. total := self deopts.
    reader reachablePcs do: [:p | | point before got |
      point := DeoptPoint frames: (Array with: (DeoptFrame identity: m pc: p depth: (reader depthAt: p))).
      self link: (self optimized: m deoptAt: p point: point) for: m.
      before := self deopts.
      got := (DeoptSample new perform: sel withArguments: args) printString.
      self unlink: m.
      got = expected ifFalse: [self fail: sel , ' désoptimisée au pc ' , p printString , ' : ' , got , ' au lieu de ' , expected].
      "un point sur une branche que cet appel ne prend pas ne désoptimise pas ; un point atteint
       désoptimise ou lève une erreur (Deoptimizer class>>resume:at: ne revient pas)"
      (counting and: [self deopts > (before + 1)]) ifTrue: [self fail: sel , ' : plusieurs désoptimisations au pc ' , p printString].
      n := n + 1].
    (counting and: [self deopts - total < (n // 2)]) ifTrue: [self fail: sel , ' : trop peu de désoptimisations'].
    ^n
  ]
  testReaderDepthsMatchTheVerifier [
    | r |
    r := StBytecodeReader on: DeoptSample >> #nested:.
    (self expect: (r depthAt: 0)) to equal: 0.
    "le RETURN_SELF final ajouté par le compilateur n'est pas atteint"
    (self expect: (r reachablePcs size)) to equal: r instructions size - 1.
    (self expect: (r depthAt: (r instructions last at: 1))) to beNil.
    "RETURN_TOP : la valeur rendue sur la pile"
    (self expect: (r depthAt: ((r instructions detect: [:i | (i at: 2) = 17]) at: 1))) to equal: 1
  ]
  testOracleArithmeticAndControl [
    (self expect: (self oracle: #arith: args: #(6)) > 10) to beTrue.
    self oracle: #cond: args: #(5).
    self oracle: #cond: args: #(1).
    self oracle: #ivars args: #()
  ]
  testOracleWithPendingStackValues [
    self oracle: #nested: args: #(4).
    self oracle: #cascade args: #()
  ]
  "les closures créées avant la désoptimisation gardent le contexte (repris en place) pour englobant"
  testOracleWithBlocksAndNonLocalReturn [
    self oracle: #blocky args: #().
    self oracle: #nonLocal: args: #(#(1 2 3 4)).
    self oracle: #nonLocal: args: #(#(1 2))
  ]
  testOracleWithExceptionsAndEnsure [
    self oracle: #guarded args: #().
    self oracle: #ensured args: #()
  ]
  "deux processus qui se cèdent la main autour des points de désoptimisation"
  testOracleWithPreemptedProcesses [
    | done results |
    done := Semaphore new.
    results := OrderedCollection new.
    1 to: 2 do: [:k | [[results add: (self oracle: #yielding args: #() counting: false)] ensure: [done signal]] forkAt: Processor activePriority].
    done wait. done wait.
    (self expect: results asArray) to equal: (Array with: results first with: results first)
  ]
  "outer: avec inner: inlinée, désoptimisée au milieu du corps d'inner: : deux cadres reconstruits"
  testInlinedFramesAreRebuilt [
    | outer inner s rOuter rInner resumeOuter resumeInner point opt o |
    outer := DeoptSample >> #outer:.
    inner := DeoptSample >> #inner:.
    rOuter := StBytecodeReader on: outer.
    rInner := StBytecodeReader on: inner.
    resumeOuter := ((rOuter instructions detect: [:i | (i at: 2) = 15]) at: 1) + 3.
    resumeInner := ((rInner instructions detect: [:i | (i at: 2) = 13]) at: 1) + 1.
    point := DeoptPoint frames: (Array
      with: (DeoptFrame method: outer pc: resumeOuter receiver: #self slots: #(#(#slot 0)) stack: #())
      with: (DeoptFrame method: inner pc: resumeInner receiver: #self slots: #(#(#slot 1) #(#slot 2)) stack: #())).
    "y' := x. t' := y' * 2. puis désoptimisation"
    s := StAssembler nargs: 1.
    s ntemps: 2.
    s op: 5 x: 0 y: 0. s op: 9 x: 1 y: 0. s op: 13 x: 0 y: 0.
    s op: 5 x: 1 y: 0. s op: 4 x: (s literal: 2) y: 0. s op: 26 x: (s literal: #*) y: 8.
    s op: 9 x: 2 y: 0. s op: 13 x: 0 y: 0.
    s op: 32 x: 0 y: 0. s op: 4 x: (s literal: point) y: 0. s op: 15 x: (s literal: #deoptimize:) y: 1.
    s op: 17 x: 0 y: 0.
    opt := s finishSelector: #outer: class: DeoptSample.
    self link: opt for: outer.
    o := DeoptSample new.
    (self expect: (o outer: 10)) to equal: 24.
    "l'appelant vu depuis inner: (reprise) est le cadre d'outer: reconstruit, arrêté dans l'envoi"
    (self expect: o b method) to beIdenticalTo: outer.
    (self expect: o b pc) to equal: resumeOuter.
    (self expect: o b receiver) to beIdenticalTo: o
  ]
  "une activation optimisée arrêtée dans un envoi : désoptimisée par le parcours de la pile, elle
   continue dans le code d'origine au retour"
  testSuspendedActivationIsDeoptimizedByTheStackWalk [
    | m r map opt o resume |
    m := DeoptSample >> #suspended.
    r := StBytecodeReader on: m.
    resume := ((r instructions detect: [:i | (i at: 2) = 15]) at: 1) + 3.
    map := DeoptMap new.
    map at: resume put: (DeoptPoint frames: (Array with: (DeoptFrame method: m pc: resume receiver: #self
      slots: #(#(#slot 0)) stack: #()))).
    opt := (StCompiler compile: 'suspended [ | r | r := self probe. ^r + 100 ]' in: DeoptSample install: false) copy.
    opt instVarAt: 4 put: (opt literals , (Array with: map)).
    self link: opt for: m.
    o := DeoptSample new.
    "probe rend 1 (une activation désoptimisée) ; l'originale ajoute 1"
    (self expect: o suspended) to equal: 2.
    "sans carte pour ce pc : rien n'est désoptimisé"
    self unlink: m.
    opt := (StCompiler compile: 'suspended [ | r | r := self probe. ^r + 100 ]' in: DeoptSample install: false) copy.
    opt instVarAt: 4 put: (opt literals , (Array with: DeoptMap new)).
    self link: opt for: m.
    (self expect: o suspended) to equal: 100
  ]
  refused: aBlock [ ^[DeoptSample new refuse: aBlock. false] on: StructureError do: [:e | true] ]
  frameFor: c pc: pc stack: stk [ ^{c method. pc. c receiver. Array new: c method numArgs + c method numTemps. stk} ]
  "le piège d'une garde (Context>>deoptimizeUncommon) cherche la carte et le point avant de délier la
   version : ce chemin ne passe aucun bloc à une méthode générique, qu'une version optimisée prendrait
   (do: des littéraux, at:ifAbsent: d'un Dictionary). Sinon, une version de do: dont la garde échoue
   pour ce bloc retombait dans le piège sans fin : récursion dans le code traduit, sans point
   d'interruption (plusieurs Navigateurs au bureau natif, plus de reprise de la main)"
  testUncommonTrapPathPassesNoBlock [
    {Deoptimizer class >> #mapOf:. DeoptMap >> #pointAt:. DeoptMap >> #indexOfPc:. Context >> #deoptimizeUncommon} do: [:m |
      (self expect: (m literals anySatisfy: [:l | l isKindOf: CompiledMethod])) to beFalse]
  ]
  testDeoptMapPointsByPc [
    | map m |
    map := DeoptMap new.
    (self expect: (map pointAt: 4)) to beNil.
    map at: 4 put: #a; at: 9 put: #b; at: 4 put: #c.
    (self expect: (map pointAt: 4)) to equal: #c.
    (self expect: (map pointAt: 9)) to equal: #b.
    (self expect: (map pointAt: 5)) to beNil.
    (self expect: map points size) to equal: 2.
    m := DeoptSample >> #helper:.
    (self expect: (Deoptimizer mapOf: m)) to beNil
  ]
  testInvalidFramesAreRefused [
    | ops m dead |
    m := DeoptSample >> #refuse:.
    ops := (StBytecodeReader on: m) instructions.
    "pc au milieu d'une instruction"
    (self expect: (self refused: [:c | Array with: (self frameFor: c pc: 1 stack: #())])) to beTrue.
    "pile de la mauvaise profondeur"
    (self expect: (self refused: [:c | Array with: (self frameFor: c pc: 0 stack: #(1))])) to beTrue.
    "cases au mauvais nombre"
    (self expect: (self refused: [:c | Array with: {m. 0. c receiver. #(). #()}])) to beTrue.
    "premier cadre d'une autre méthode"
    (self expect: (self refused: [:c | Array with: {DeoptSample >> #ivars. 0. c receiver. #(). #()}])) to beTrue.
    "cadre intérieur d'un receveur qui n'est pas une instance de sa classe"
    (self expect: (self refused: [:c | Array with: (self frameFor: c pc: 0 stack: #())
      with: {DeoptSample >> #ivars. 0. 3. #(). #()}])) to beTrue.
    "méthode non vérifiée"
    (self expect: (self refused: [:c | Array with: (self frameFor: c pc: 0 stack: #())
      with: {self optimized: DeoptSample >> #ivars deoptAt: 0 point: nil. 0. c receiver. #(). #()}])) to beTrue.
    "contexte qui n'est plus dans la chaîne active"
    [DeoptSample new refuse: [:c | dead := c. #()]] on: StructureError do: [:e | nil].
    (self expect: ([StructureMirror system deoptimize: dead above: nil frames: {self frameFor: dead pc: 0 stack: #()}]
      on: StructureError do: [:e | true])) to beTrue.
    "miroir atténué"
    (self expect: ([(StructureMirror system attenuateTo: {DeoptSample}) deoptimize: thisContext above: nil frames: #()]
      on: StructureError do: [:e | true])) to beTrue
  ]
]
