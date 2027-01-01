"IR SSA (épique #437, étapes 0, 1 et 2 ; st/kernel/85-optimizerssa.st ; versions abaissées liées comme celles de l'optimiseur) : des IR écrites à la main donnent les
 mêmes résultats et les mêmes erreurs que leur méthode d'origine sous l'interpréteur de référence,
 désoptimisation comprise (garde qui échoue, entier qui déborde) ; le vérificateur refuse une IR mal
 formée par une SsaError, jamais par une autre erreur. Épique #455, étape 3 : la traduction native d'une version
 abaissée est écrite en LIR, vérifiée dans la voie 3."
Object subclass: SsaSample [
  sumTo: n [ | s | s := 0. 1 to: n do: [:i | s := s + i]. ^s ]
  factorial: n [ | r | r := 1. 1 to: n do: [:i | r := r * i]. ^r ]
  xOf: a plus: b [ ^a x + b x ]
  five [ ^(2 + 3) < 10 ifTrue: [2 + 3] ifFalse: [nil] ]
  twiceX: a [ ^a x + a x ]
  pick: c [ ^c ifTrue: [7] ifFalse: [7 + 1] ]
]
Object subclass: SsaPt [
  | x y |
  SsaPt class >> x: ax [ ^self new setX: ax ]
  setX: ax [ x := ax ]
  x [ ^x ]
]
"même protocole, autre forme : la garde de classe échoue"
Object subclass: SsaOther [
  x [ ^100 ]
]

Object subclass: SsaWide [
  | items count |
  setUp [ items := OrderedCollection new. #(3 9 4 12 7) do: [:e | items add: e]. count := 0 ]
  sumOf: n [ | s | s := 0. 1 to: n do: [:i | s := s + (i * i)]. ^s ]
  firstAbove: k [ items do: [:e | e > k ifTrue: [^e]]. ^nil ]
  countAbove: k [ | c | c := 0. items do: [:e | e > k ifTrue: [c := c + 1]]. ^c ]
  bump [ count := count + 1. ^count ]
  globalName [ ^Smalltalk class name ]
  choose: x [ ^x ifTrue: [1] ifFalse: [2] ]
  gcd: a with: b [ | x y t | x := a. y := b. [y = 0] whileFalse: [t := x \\ y. x := y. y := t]. ^x ]
  list [ ^OrderedCollection new add: 1; add: 2; yourself ]
  squares [ ^(1 to: 5) collect: [:i | i * i] ]
  describe [ ^'wide' ]
  divide: a by: b [ ^a // b ]
]
SsaWide subclass: SsaWideSub [
  describe [ ^super describe , '!' ]
]

"versions de l'optimiseur traduites en IR (étape 1) : profils des envois tenus pour les traductions"
Eval [ Optimizer profileSends ]
"accesseur envoyé à self dans une boucle (testIrInlinesSelfAccessor) ; une sous-classe qui ajoute un
 champ, une autre qui redéfinit l'accesseur"
Object subclass: SsaSelfBox [
  | v |
  v [ ^v ]
  v: x [ v := x ]
  selfSpin: n [ | s | s := 0. 1 to: n do: [:i | s := s + self v]. ^s ]
]
"méthode héritée par deux sous-classes (testIrCustomBodiesInlineSelfAccessor), une troisième redéfinit
 l'accesseur"
Object subclass: SsaCustomBox [
  | v |
  v [ ^v ]
  v: x [ v := x ]
  selfSpin: n [ | s | s := 0. 1 to: n do: [:i | s := s + self v]. ^s ]
]
SsaCustomBox subclass: SsaCustomWider [
  | z |
]
SsaCustomBox subclass: SsaCustomThird [
]
SsaCustomBox subclass: SsaCustomOther [
  v [ ^100 ]
]
"la même, sans sous-classe : l'accesseur envoyé à self est inliné sans garde (testIrInlinesUnguardedSelfAccessor)"
Object subclass: SsaSelfSolo [
  | v |
  v [ ^v ]
  v: x [ v := x ]
  selfSpin: n [ | s | s := 0. 1 to: n do: [:i | s := s + self v]. ^s ]
]
"setter et accesseur envoyés à self, sans sous-classe (testIrInlinesUnguardedSelfSetter, #478)"
Object subclass: SsaSelfCounter [
  | v |
  v [ ^v ]
  v: x [ v := x ]
  count: n [ 1 to: n do: [:i | self v: self v + 1]. ^v ]
]
SsaSelfBox subclass: SsaSelfBoxWider [
  | z |
]
SsaSelfBox subclass: SsaSelfBoxOther [
  v [ ^100 ]
]
"boîte dont la forme change pendant une boucle optimisée (testIrValidityAfterReshapeInLoop)"
Object subclass: SsaReshapeBox [
  | v |
  v [ ^v ]
  v: x [ v := x ]
  spin: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + p v]. ^s ]
]
Object subclass: SsaOptPoint [
  | x y |
  x [ ^x ] y [ ^y ]
  setX: ax y: ay [ x := ax. y := ay ]
  dot: p [ ^(x * p x) + (y * p y) ]
  norm1 [ | t | t := x abs. t := t + y abs. ^t ]
  bump [ x := x + 1 ]
]
SsaOptPoint subclass: SsaOptPoint3 [
  x [ ^x * 10 ]
]
Object subclass: SsaOptOther [
  x [ ^-1 ]
]
Object subclass: SsaOptBench [
  | hook |
  hook: aBlock [ hook := aBlock ]
  "sortie rare d'un accès indexé et validité hors de portée des envois (#474)"
  arrSum: a [ | s | s := 0. 1 to: a size do: [:k | s := s + (a at: k)]. self hasHook ifTrue: [hook value]. ^s ]
  "a real send for the optimizer to inline (isNil is compiled inline since #659)"
  hasHook [ ^hook notNil ]
  "allocation en ligne (#476)"
  alloc: aClass n: n [ | p | p := aClass new setX: 0 y: 0. 1 to: n do: [:i | p := aClass new setX: p x + 1 y: i]. ^p x + p y ]
  loop: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (p dot: p) + p x]. ^s ]
  moving: p n: n [ | s q | s := 0. q := Array with: p with: 5. 1 to: n do: [:i | Array new: 500. s := s + (q at: 1) x + (q at: 2)]. ^s ]
  entryGuarded: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (p dot: p) + p x]. ^s ]
  poly: c [ | s | s := 0. 1 to: c size do: [:i | s := s + (c at: i) x]. ^s ]
  norms: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + p norm1]. ^s ]
  bumps: p n: n [ 1 to: n do: [:i | p bump]. ^p x ]
  hooked: p n: n [ | s | s := 0. 1 to: n do: [:i | hook value: i. s := s + p x]. ^s ]
  doubling: p n: n [ | i | i := 1. 1 to: n do: [:k | i := i + i. p x]. ^i ]
  "entiers bruts (#464) : somme, produit et différence, comparaisons brut contre étiqueté (<, <=, =)"
  rawMix: p n: n [
    | a c |
    a := 0. c := 0.
    1 to: n do: [:i |
      a := a + (p x * i) - 7.
      a < n ifTrue: [c := c + 1].
      n <= a ifTrue: [c := c + 10].
      i = p x ifTrue: [c := c + 100].
      a = n ifTrue: [c := c + 1000]].
    ^(a * 1000) + c
  ]
  "deux paramètres de boucle échangés à chaque tour : copie parallèle avec un cycle"
  swaps: p n: n [ | a b t | a := 1. b := p x. 1 to: n do: [:i | t := a. a := b. b := t]. ^(a * 1000) + b ]
  "argument lu après des allocations qui collectent (registre relu), comparaison suivie d'un saut"
  "(s < 0.0 : une comparaison par envoi rapide ; SmallInteger < Float prend le chemin lent, son site n'est
   pas un entier attendu ; i < 0 deviendrait ilt)"
  argsAfterGc: p n: n [ | s | s := 0. 1 to: n do: [:i | Array new: 3000. s := s + p x. s < 0.0 ifTrue: [s := 0]]. ^s ]
  "accès indexés (#473)"
  indexed: a at: i put: v [
    | s |
    s := 0.
    1 to: a size do: [:k | s := s + (a at: k) hash].
    a at: i put: v.
    ^{s. a basicAt: i. a basicSize}
  ]
  "méthodes récursives à entiers (#470, Optimizer intLowered:)"
  fib: n [ n < 2 ifTrue: [^n]. ^(self fib: n - 1) + (self fib: n - 2) ]
  tri: n [ n < 1 ifTrue: [^0]. ^n + (self tri: n - 1) ]
  top: n [ n < 1 ifTrue: [^SmallInteger maxVal - 1]. ^(self top: n - 1) + 1 ]
  notRecursive: n [ ^n - 1 < 2 ]
  "même sélecteur envoyé à un autre objet (comme OrderedCollection>>at: à son Array) : pas récursive"
  max: n [ ^(n max: 3) + 1 ]
  "pliage élargi (#465) : sélecteurs spéciaux et min:/max: sur des constantes"
  folds: p n: n [
    | s |
    s := 0.
    1 to: n do: [:i | s := s + (17 \\ 5) + (17 // 5) + (1 bitShift: 4) + (3 max: 9) + (7 bitAnd: 3) + p x].
    ^s
  ]
  "intervalles (#463) : i >= 1 toujours vrai, i > n toujours faux dans la boucle"
  rangeLoop: p n: n [
    | s |
    s := 0.
    1 to: n do: [:i | i >= 1 ifTrue: [s := s + p x] ifFalse: [s := s - 1000]. i > n ifTrue: [s := 0]].
    ^s
  ]
  "sélecteurs spéciaux (size, at:, at:put:, \\, //, bitAnd:, bitOr:, bitXor:, bitShift:, class) dans
   une version abaissée par l'IR : primitive en ligne par le cache du site, envoi quand elle échoue
   (testIrSpecialSendsMatchOriginal)"
  specials: p on: a at: i with: x [
    | r |
    r := OrderedCollection new.
    1 to: 3 do: [:k |
      r add: p x + a size; add: (a at: i); add: (a at: i put: (a at: k)); add: x \\ (k - 1 + p y); add: x // (k + p y);
        add: (x bitAnd: 255); add: (x bitOr: k); add: (x bitXor: k); add: (x bitShift: k); add: a class].
    ^r asArray
  ]
]

TestCase subclass: OptimizerSsaTest [
  | lowering |
  "(l'abaissement par l'IR est coupé par défaut : ces tests l'ouvrent)"
  setUp [ lowering := Optimizer lowersThroughIr: true ]
  tearDown [ Optimizer lowersThroughIr: lowering ]
  "pc de la tête de boucle d'un to:do: (cible du saut arrière) et de l'incrément (PUSH_TEMP i juste
   avant PUSH_LIT 1, SEND_ARITH +, STORE_TEMP, POP, JUMP)"
  loopPcsOf: m [
    | r ins k |
    r := StBytecodeReader on: m.
    ins := r instructions.
    k := 0.
    ins doWithIndex: [:i :j | ((i at: 2) = 20 and: [(i at: 3) < (i at: 1)]) ifTrue: [k := j]].
    ((ins at: k - 5) at: 2) = 5 ifFalse: [^self error: 'disposition inattendue du to:do:'].
    ^Array with: ((ins at: k) at: 3) with: ((ins at: k - 5) at: 1)
  ]
  "IR d'une boucle 1 to: n accumulant par op (13 addition, 15 multiplication) depuis init ; cases
   n acc i limite"
  loopIr: m op: op init: init [
    | b recv n nl nn z one d0 d1 d2 head body exit acc i c acc2 i2 pcs |
    pcs := self loopPcsOf: m.
    b := SsaBuilder for: m.
    recv := b receiver. n := b arg: 1. nl := b const: nil.
    d0 := b deoptFrames: {{m. 0. recv. {n. nl. nl. nl}. #()}}.
    b guardInt: n deopt: d0.
    nn := b unbox: n. z := b intk: init. one := b intk: 1.
    head := b block: #(#int #int). body := b block: #(). exit := b block: #().
    b jump: head with: {z. one}.
    b at: head.
    acc := (b paramsOf: head) at: 1. i := (b paramsOf: head) at: 2.
    c := b ile: i with: nn.
    b branch: c to: body else: exit.
    b at: body.
    d1 := b deoptFrames: {{m. pcs at: 1. recv. {n. acc. i. n}. #()}}.
    acc2 := op = 13 ifTrue: [b iadd: acc with: i deopt: d1] ifFalse: [b imul: acc with: i deopt: d1].
    d2 := b deoptFrames: {{m. pcs at: 2. recv. {n. acc2. i. n}. #()}}.
    i2 := b iadd: i with: one deopt: d2.
    b loopCheck: (b deoptFrames: {{m. pcs at: 1. recv. {n. acc2. i2. n}. #()}}).
    b jump: head with: {acc2. i2}.
    b at: exit.
    b return: (b box: acc).
    ^b code
  ]
  sumIr [ ^self loopIr: SsaSample >> #sumTo: op: 13 init: 0 ]
  factorialIr [ ^self loopIr: SsaSample >> #factorial: op: 15 init: 1 ]
  "a x + b x, champs lus sous garde de classe, addition par un envoi"
  pointIr [
    | m b recv a bb nl d0 ax bx |
    m := SsaSample >> #xOf:plus:.
    b := SsaBuilder for: m.
    recv := b receiver. a := b arg: 1. bb := b arg: 2. nl := b const: nil.
    d0 := b deoptFrames: {{m. 0. recv. {a. bb}. #()}}.
    b guard: a class: SsaPt deopt: d0.
    b guard: bb class: SsaPt deopt: d0.
    ax := b field: 0 of: a. bx := b field: 0 of: bb.
    b return: (b send: #+ to: ax with: {bx} deopt: d0).
    ^b code
  ]
  run: ssa on: rcv with: args [ ssa link. ^[rcv perform: ssa method selector withArguments: args] ensure: [ssa unlink] ]

  testLoopMatchesTheMethod [
    | ssa s |
    ssa := self sumIr.
    s := SsaSample new.
    #(0 1 10 1000) do: [:n | (self expect: (self run: ssa on: s with: {n})) to equal: (s sumTo: n)]
  ]
  "garde d'entier qui échoue : la méthode d'origine reprend au début (limite flottante)"
  testFailedGuardDeoptimizesToTheMethod [
    | s |
    s := SsaSample new.
    (self expect: (self run: self sumIr on: s with: {3.5})) to equal: (s sumTo: 3.5).
    (self expect: (self run: self sumIr on: s with: {3.5})) to equal: 6
  ]
  "une erreur de la méthode d'origine est la même par l'IR (garde, désoptimisation, erreur)"
  testErrorsAreTheMethodErrors [
    | s |
    s := SsaSample new.
    (self expect: [self run: self sumIr on: s with: {'x'}]) to raise: Error.
    (self expect: [s sumTo: 'x']) to raise: Error
  ]
  "débordement au milieu de la boucle : reprise à la tête de boucle avec les valeurs de l'IR, la
   méthode d'origine finit en grands entiers"
  testOverflowDeoptimizesInTheLoop [
    | s |
    s := SsaSample new.
    (self expect: (self run: self factorialIr on: s with: {20})) to equal: (s factorial: 20).
    (self expect: (self run: self factorialIr on: s with: {30})) to equal: (s factorial: 30).
    (self expect: (self run: self factorialIr on: s with: {30}) class == SmallInteger) to beFalse
  ]
  testGuardedFieldsAndSend [
    | s |
    s := SsaSample new.
    (self expect: (self run: self pointIr on: s with: {SsaPt x: 3. SsaPt x: 4})) to equal: 7.
    "garde de classe qui échoue : l'envoi x de la méthode d'origine"
    (self expect: (self run: self pointIr on: s with: {SsaOther new. SsaPt x: 4})) to equal: 104.
    "addition envoyée : même erreur que l'origine"
    (self expect: [self run: self pointIr on: s with: {SsaPt x: nil. SsaPt x: 4}]) to raise: Error
  ]
  testDisassembly [
    | t |
    t := self sumIr disassembly.
    (self expect: (t includesSubstring: 'guardint')) to beTrue.
    (self expect: (t includesSubstring: 'b1(v')) to beTrue
  ]

  "--- traduction générale (étape 2 avancée)"
  "même résultat ou même classe d'erreur, la méthode traduite liée à la place de l'originale"
  same: aClass selector: sel args: args [
    | m ssa o1 o2 r1 r2 |
    m := aClass compiledMethodAt: sel.
    ssa := SsaTranslator translate: m.
    ssa verify.
    o1 := aClass new setUp; yourself. o2 := aClass new setUp; yourself.
    r1 := [o1 perform: sel withArguments: args] on: Error do: [:e | e class].
    ssa link.
    r2 := [[o2 perform: sel withArguments: args] on: Error do: [:e | e class]] ensure: [ssa unlink].
    (self expect: r2 printString) to equal: r1 printString.
    "abaissée en méthode optimisée, liée à la place de l'originale"
    o2 := aClass new setUp; yourself.
    ssa linkLowered.
    r2 := [[o2 perform: sel withArguments: args] on: Error do: [:e | e class]] ensure: [ssa unlink].
    (self expect: r2 printString) to equal: r1 printString
  ]
  "la vérification du runtime pour une version optimisée (celle de linkOptimized:), sans la lier"
  verifyLowered: aMethod [
    | cm old e |
    cm := (SsaTranslator translate: aMethod) lowered.
    old := Lisp swapGlobal: 'vf-allow-optimized' with: 1.
    e := [cm primVerifyIn: aMethod methodClass] ensure: [Lisp swapGlobal: 'vf-allow-optimized' with: old].
    ^e
  ]
  "toutes les méthodes sans primitive de quelques classes du noyau s'abaissent en versions que le
   runtime accepterait"
  testKernelMethodsLowerAndVerify [
    <timeout: 600000>
    | n |
    n := 0.
    {OrderedCollection. Dictionary. String. Interval. StParser. StCompiler. SsaVerifier. SsaTranslator} do: [:c |
      {c. c class} do: [:k | k selectors do: [:sel | | m e |
        m := k compiledMethodAt: sel.
        m primitive = 0 ifTrue: [
          e := [self verifyLowered: m] on: SsaError do: [:x |
            (x messageText startsWith: 'traduction refusée : thisContext') ifTrue: [nil] ifFalse: [x messageText]].
          e isNil ifFalse: [self error: m printString , ' : ' , e].
          n := n + 1]]]].
    (self expect: n > 300) to beTrue
  ]
  "désoptimisation d'une version abaissée à la garde d'un envoi : la boucle reprend dans l'originale"
  testLoweredGuardDeoptimizesIntoTheOrigin [
    | m b ssa r |
    m := SsaSample compiledMethodAt: #sumTo:.
    b := SsaBuilder for: m.
    "garde : l'argument est un entier, sinon reprise au début de la méthode d'origine"
    b guardInt: (b arg: 1) deopt: (b deoptFrames: {{m. 0. b receiver. {b arg: 1. nil. nil. nil}. #()}}).
    b return: (b arg: 1).
    ssa := b code.
    ssa verify.
    ssa linkLowered.
    r := [{SsaSample new sumTo: 7. SsaSample new sumTo: 2.5}] ensure: [ssa unlink].
    (self expect: r first) to equal: 7.
    (self expect: r last) to equal: (SsaSample new sumTo: 2.5)
  ]
  testTranslatedMethodsMatchTheirOrigin [
    self same: SsaWide selector: #sumOf: args: #(10).
    self same: SsaWide selector: #sumOf: args: #(3.5).
    self same: SsaWide selector: #firstAbove: args: #(8).
    self same: SsaWide selector: #firstAbove: args: #(100).
    self same: SsaWide selector: #countAbove: args: #(5).
    self same: SsaWide selector: #bump args: #().
    self same: SsaWide selector: #globalName args: #().
    self same: SsaWide selector: #choose: args: #(true).
    self same: SsaWide selector: #choose: args: #(false).
    self same: SsaWide selector: #choose: args: #(3).
    self same: SsaWide selector: #gcd:with: args: #(84 36).
    self same: SsaWide selector: #list args: #().
    self same: SsaWide selector: #squares args: #().
    self same: SsaWideSub selector: #describe args: #().
    self same: SsaWide selector: #divide:by: args: #(7 0)
  ]
  "toutes les méthodes de quelques classes du noyau se traduisent en une IR que le vérificateur
   accepte (refus permis : thisContext)"
  testKernelMethodsTranslateAndVerify [
    <timeout: 600000>
    | n |
    n := 0.
    {OrderedCollection. Dictionary. String. Interval. StParser. StCompiler. SsaVerifier. SsaTranslator} do: [:c |
      {c. c class} do: [:k | k selectors do: [:sel | | m |
        m := k compiledMethodAt: sel.
        [(SsaTranslator translate: m) verify. n := n + 1]
          on: SsaError do: [:e | (e messageText startsWith: 'traduction refusée : thisContext')
            ifFalse: [self error: m printString , ' : ' , e messageText]]]]].
    (self expect: n > 300) to beTrue
  ]

  "--- refus du vérificateur"
  refused: ssa [ (self expect: [ssa verify]) to raise: SsaError ]
  testRefusesUseBeforeDefinition [
    | m b t f j v |
    m := SsaSample >> #sumTo:.
    b := SsaBuilder for: m.
    t := b block: #(). f := b block: #(). j := b block: #().
    b branch: (b ident: (b receiver) with: (b arg: 1)) to: t else: f.
    b at: t. v := b const: 1. b jump: j with: #().
    b at: f. b jump: j with: #().
    "v n'est défini que d'un côté"
    b at: j. b return: v.
    self refused: b code
  ]
  testRefusesFieldWithoutGuard [
    | m b |
    m := SsaSample >> #xOf:plus:.
    b := SsaBuilder for: m.
    b return: (b field: 0 of: (b arg: 1)).
    self refused: b code
  ]
  testRefusesFieldBeyondTheGuardedClass [
    | m b a d |
    m := SsaSample >> #xOf:plus:.
    b := SsaBuilder for: m.
    a := b arg: 1.
    d := b deoptFrames: {{m. 0. b receiver. {a. a}. #()}}.
    b guard: a class: SsaPt deopt: d.
    b return: (b field: 2 of: a).
    self refused: b code
  ]
  testRefusesUnboxWithoutGuard [
    | m b |
    m := SsaSample >> #sumTo:.
    b := SsaBuilder for: m.
    b return: (b box: (b unbox: (b arg: 1))).
    self refused: b code
  ]
  testRefusesWrongTypes [
    | m b n |
    m := SsaSample >> #sumTo:.
    b := SsaBuilder for: m.
    n := b arg: 1.
    "addition d'objets, sans garde ni déballage"
    b return: (b box: (b iadd: n with: n deopt: (b deoptFrames: {{m. 0. b receiver. {n. n. n. n}. #()}}))).
    self refused: b code
  ]
  "--- étape 1 : versions de l'optimiseur traduites en IR"
  "chauffe la méthode jusqu'à son profil (saute le test sans JIT des méthodes), puis l'IR de la
   version que l'optimiseur en fait"
  irOf: sel warm: aBlock [
    | m n ssa |
    m := SsaOptBench >> sel.
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [aBlock value. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    5 timesRepeat: aBlock.
    Optimizer mirror linkOptimized: nil for: m dependencies: #().
    ssa := SsaTranslator translateVersionOf: m.
    (self expect: ssa notNil) to beTrue.
    ssa verify.
    ^ssa
  ]
  "résultat de l'envoi, IR abaissée puis interprétée liée à la place de l'originale"
  "accès indexés (#473) : size, at:, at:put:, basicAt:, basicSize servis en ligne pour un Array (isize,
   iat, iatput), l'envoi sinon ; mêmes résultats et mêmes erreurs que l'originale (indice hors bornes,
   flottant, grand entier, tableau gelé, autres receveurs)"
  testIrIndexedAccessesMatchOriginal [
    <timeout: 120000>
    | b ssa out text frozen |
    b := SsaOptBench new.
    ssa := self irOf: #indexed:at:put: warm: [b indexed: #(1 2 3) copy at: 2 put: 7].
    out := SsaOptimizer optimize: ssa.
    text := out disassembly.
    #('isize' 'iat' 'iatput') do: [:op | (self expect: (self count: op in: text) > 0) to beTrue].
    "(les littéraux d'une méthode : un Array gelé)"
    frozen := (SsaOptBench >> #indexed:at:put:) literals.
    {{#(1 2 3) copy. 2. 7}. {#(1 2 3) copy. 3. nil}. {#(1 2 3) copy. 0. 1}. {#(1 2 3) copy. 4. 1}.
     {#(1 2 3) copy. 2.0. 1}. {#(1 2 3) copy. SmallInteger maxVal + 1. 1}. {frozen. 1. 9}.
     {'abc' copy. 2. $z}. {(OrderedCollection with: 4 with: 5) . 1. 8}. {#[1 2 3] copy. 3. 250}. {Array new. 1. 1}}
      do: [:c | | run expected |
        run := [[b indexed: (c at: 1) copy at: (c at: 2) put: (c at: 3)] on: Error do: [:e | e class name]].
        (c at: 1) == frozen ifTrue: [run := [[b indexed: frozen at: 1 put: 9] on: Error do: [:e | e class name]]].
        expected := run value.
        (self expect: (self both: out do: run)) to equal: expected]
  ]
  "#474 : un site indexé dont le profil n'a vu que des Array a une sortie rare (deoptuncommon) au lieu de
   l'envoi : la boucle n'a plus d'envoi, et la lecture de la validité, qu'aucun envoi n'atteint (celui
   d'après la boucle ne revient pas dans la boucle), est laissée aux bytecodes. Un receveur d'une autre
   classe délie la version et finit dans l'originale ; mêmes résultats sinon"
  testIrIndexedUncommonTrap [
    <timeout: 120000>
    | b ssa out text m r |
    b := SsaOptBench new.
    m := SsaOptBench >> #arrSum:.
    ssa := self irOf: #arrSum: warm: [b arrSum: #(1 2 3 4)].
    out := SsaOptimizer optimize: ssa.
    text := out disassembly.
    (self expect: (self count: 'deoptuncommon' in: text) > 0) to beTrue.
    (self expect: (self count: 'iat' in: text) > 0) to beTrue.
    "(avant tout unlink : la validité de la version doit être vraie pour être laissée aux bytecodes)"
    out linkLowered.
    [(self expect: (out placement fuses includes: 4)) to beTrue] ensure: [out unlink].
    {#(1 2 3 4). #(). {1. 2.5. 3}. {1. SmallInteger maxVal}} do: [:a |
      (self expect: (self both: out do: [b arrSum: a copy])) to equal: (b arrSum: a copy)].
    out linkLowered.
    r := [b arrSum: (OrderedCollection withAll: #(1 2 3 4))] ensure: [out unlink].
    (self expect: r) to equal: 10.
    (self expect: m optimizedVersion) to beNil.
    out linkLowered.
    r := [b hook: [nil]; arrSum: #(5 6)] ensure: [out unlink. b hook: nil].
    (self expect: r) to equal: 11
  ]
  "allocation en ligne (#476) : new d'une classe que la garde de sa métaclasse fixe devient NEW, le
   bloc de l'envoi pour une autre classe une sortie rare ; mêmes résultats en ligne et par l'envoi, eden
   rempli plusieurs fois (sortie vers l'envoi, collecte) ; une autre classe délie la version"
  testIrInlineAllocation [
    <timeout: 120000>
    | b m ssa out r |
    b := SsaOptBench new.
    m := SsaOptBench >> #alloc:n:.
    ssa := self irOf: #alloc:n: warm: [b alloc: SsaOptPoint n: 3].
    out := SsaOptimizer optimize: ssa.
    (self expect: (self count: ':= new ' in: out disassembly) > 0) to beTrue.
    (self expect: (self count: 'deoptuncommon' in: out disassembly) > 0) to beTrue.
    (self expect: (out dependencies includes: #basicNew)) to beTrue.
    #(0 1 10) do: [:n | (self expect: (self both: out do: [b alloc: SsaOptPoint n: n])) to equal: (b alloc: SsaOptPoint n: n)].
    (self expect: (self both: out do: [b alloc: SsaOptPoint n: 60000])) to equal: 120000.
    out linkLowered.
    r := [b alloc: SsaOptPoint3 n: 2] ensure: [out unlink].
    (self expect: r) to equal: (b alloc: SsaOptPoint3 n: 2).
    (self expect: m optimizedVersion) to beNil
  ]
  "méthode récursive à entiers (#470) : refusée par l'optimiseur (rien à inliner), traduite par l'IR
   avec ses opérations entières et liée ; mêmes résultats, débordement vers les grands entiers par
   l'envoi ; un argument flottant fait échouer la garde d'entier (désoptimisation, version déliée) ; une
   méthode non récursive n'est pas prise"
  testIntLoweredRecursiveMethods [
    <timeout: 120000>
    | b m |
    b := SsaOptBench new.
    #(#fib: #tri: #top: #notRecursive: #max:) do: [:sel | | k |
      m := SsaOptBench >> sel.
      Optimizer mirror linkOptimized: nil for: m dependencies: #().
      k := 0.
      [m sendProfile isNil and: [k < 20000]] whileTrue: [b perform: sel with: 6. k := k + 1].
      m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé']].
    m := SsaOptBench >> #fib:.
    (self expect: (Optimizer intLowered: m) notNil) to beTrue.
    (self expect: (Optimizer hasIntOps: (SsaOptimizer optimize: (SsaTranslator translate: m)))) to beTrue.
    (self expect: ((0 to: 20) collect: [:n | b fib: n]) last) to equal: 6765.
    (self expect: (b fib: 1)) to equal: 1.
    (self expect: m optimizedVersion notNil) to beTrue.
    m := SsaOptBench >> #tri:.
    (self expect: (Optimizer intLowered: m) notNil) to beTrue.
    (self expect: (b tri: 100)) to equal: 5050.
    (self expect: (b tri: 3.0)) to equal: 6.0.
    m := SsaOptBench >> #top:.
    (self expect: (Optimizer intLowered: m) notNil) to beTrue.
    (self expect: (b top: 3)) to equal: SmallInteger maxVal + 2.
    (self expect: (b top: 0)) to equal: SmallInteger maxVal - 1.
    (self expect: (Optimizer intLowered: SsaOptBench >> #notRecursive:)) to beNil.
    (self expect: (Optimizer intLowered: SsaOptBench >> #max:)) to beNil.
    (self expect: (Optimizer isRecursive: SsaOptBench >> #max:)) to beFalse.
    (self expect: (Optimizer isRecursive: SsaOptBench >> #fib:)) to beTrue
  ]
  "pliage élargi (#465) : \\, //, bitShift:, max:, bitAnd: sur des constantes pliés, chaque sélecteur
   redéfinissable noté dans les dépendances ; une méthode max: installée ailleurs délie la version"
  testIrFoldsSpecialSelectorsWithDependencies [
    <timeout: 120000>
    | b ssa out m |
    b := SsaOptBench new.
    m := SsaOptBench >> #folds:n:.
    ssa := self irOf: #folds:n: warm: [b folds: (self pt: 3 y: 4) n: 5].
    out := SsaOptimizer optimize: ssa.
    (self expect: (self count: 'send' in: out disassembly)) to equal: 0.
    #(#\\ #// #bitShift: #max: #bitAnd:) do: [:sel | (self expect: (out dependencies includes: sel)) to beTrue].
    (self expect: (out dependencies includes: #+)) to beFalse.
    (self expect: (self both: out do: [b folds: (self pt: 3 y: 4) n: 5])) to equal: 5 * (2 + 3 + 16 + 9 + 3 + 3).
    out linkLowered.
    (self expect: m optimizedVersion notNil) to beTrue.
    [SsaOptPoint compile: 'max: x [ ^x ]'.
     (self expect: m optimizedVersion) to beNil]
      ensure: [SsaOptPoint removeSelector: #max:]
  ]
  "intervalles des entiers (#463) : dans 1 to: n do:, le compteur est au moins 1 et au plus n ; les
   deux tests décidés deviennent des sauts, les blocs morts disparaissent ; mêmes résultats"
  testIrRangesDecideLoopTests [
    <timeout: 120000>
    | b ssa out before after |
    b := SsaOptBench new.
    ssa := self irOf: #rangeLoop:n: warm: [b rangeLoop: (self pt: 3 y: 4) n: 9].
    before := (SsaOptimizer optimize: ssa passes: (SsaOptimizer passes reject: [:x | x == #narrowRanges])) disassembly.
    out := SsaOptimizer optimize: ssa.
    after := out disassembly.
    (self expect: (self count: 'branch' in: after) + 2) to equal: (self count: 'branch' in: before).
    #(0 1 9 100) do: [:n |
      (self expect: (self both: out do: [b rangeLoop: (self pt: 3 y: 4) n: n])) to equal: 3 * n]
  ]
  count: aString in: aText [ ^(aText splitLines select: [:l | l includesSubstring: aString]) size ]
  "envois des sélecteurs spéciaux dans la traduction native de l'IR : mêmes résultats et mêmes erreurs
   que la version en bytecodes, pour des receveurs qui passent par la primitive en ligne (SmallInteger,
   Array, String, ByteArray) et d'autres où elle échoue (grand entier, flottant, indice hors bornes,
   diviseur nul) ; le cache du site change de classe d'un cas à l'autre"
  testIrSpecialSendsMatchOriginal [
    <timeout: 120000>
    | b ssa out cases |
    b := SsaOptBench new.
    ssa := self irOf: #specials:on:at:with: warm: [b specials: (self pt: 1 y: 1) on: #(1 2 3) copy at: 2 with: 300].
    out := SsaOptimizer optimize: ssa.
    cases := {{1. #(1 2 3). 2. 300}. {1. #(1 2 3). 3. -77}. {1. 'abc'. 1. 5}. {1. #[7 8 9]. 2. SmallInteger maxVal}.
      {1. #(1 2 3). 2. SmallInteger maxVal + 1}. {1. #(1 2 3). 2. SmallInteger minVal}. {1. #(1 2 3). 2. 2.5}.
      {1. #(1 2 3). 4. 1}. {0. #(1 2 3). 1. 9}. {1. #(4 5 6). 0. 9}}.
    cases do: [:c | | run expected |
      run := [[b specials: (self pt: 1 y: (c at: 1)) on: (c at: 2) copy at: (c at: 3) with: (c at: 4)] on: Error do: [:e | e class name]].
      expected := run value.
      (self expect: (self both: out do: run)) to equal: expected]
  ]
  both: ssa do: aBlock [
    | r1 r2 |
    ssa linkLowered.
    r1 := aBlock ensure: [ssa unlink].
    ssa link.
    r2 := aBlock ensure: [ssa unlink].
    (self expect: r2) to equal: r1.
    ^r1
  ]
  pt: ax y: ay [ ^SsaOptPoint new setX: ax y: ay; yourself ]
  "versions (inlining, gardes, gardes d'entrée, corps par classe, débordement d'entier) traduites,
   vérifiées, abaissées : mêmes résultats que l'originale, et le runtime accepte la version abaissée"
  testOptimizedVersionsTranslateAndMatch [
    <timeout: 120000>
    | b p c |
    b := SsaOptBench new. p := self pt: 3 y: 4.
    c := {self pt: 1 y: 2. SsaOptPoint3 new setX: 2 y: 3; yourself. self pt: 4 y: 0}.
    {{#loop:n:. [b loop: p n: 5]. [b loop: p n: 500]}.
     {#poly:. [b poly: c]. [b poly: c , {SsaOptOther new}]}.
     {#norms:n:. [b norms: (self pt: -3 y: 4) n: 3]. [b norms: (self pt: -3 y: 4) n: 10]}.
     {#bumps:n:. [b bumps: (self pt: 0 y: 0) n: 3]. [b bumps: (self pt: 0 y: 0) n: 1000]}.
     {#doubling:n:. [b doubling: p n: 3]. [b doubling: p n: 70]}} do: [:e | | ssa expected cm old err |
      ssa := self irOf: (e at: 1) warm: (e at: 2).
      (self expect: ssa layout ~~ ssa method) to beTrue.
      (self expect: ssa method) to beIdenticalTo: SsaOptBench >> (e at: 1).
      expected := (e at: 3) value.
      (self expect: (self both: ssa do: (e at: 3))) to equal: expected.
      cm := ssa lowered.
      old := Lisp swapGlobal: 'vf-allow-optimized' with: 1.
      err := [cm primVerifyIn: SsaOptBench] ensure: [Lisp swapGlobal: 'vf-allow-optimized' with: old].
      (self expect: err) to beNil]
  ]
  "garde d'entrée (DEOPTUNCOMMON) qui échoue : la version est déliée et l'activation finit dans
   l'originale, IR abaissée comme interprétée"
  testEntryGuardFailureUnlinksAndFinishesInTheOriginal [
    <timeout: 120000>
    | b p q ssa m |
    b := SsaOptBench new. p := self pt: 3 y: 4. q := SsaOptPoint3 new setX: 3 y: 4; yourself.
    m := SsaOptBench >> #entryGuarded:n:.
    ssa := self irOf: #entryGuarded:n: warm: [b entryGuarded: p n: 5].
    (self expect: (ssa blocks anySatisfy: [:k | k terminator op = 35])) to beTrue.
    ssa linkLowered.
    (self expect: (b entryGuarded: p n: 10)) to equal: 280.
    (self expect: (b entryGuarded: q n: 10)) to equal: 10 * ((3 * 30) + (4 * 4) + 30).
    (self expect: m optimizedVersion) to beNil.
    ssa link.
    (self expect: (b entryGuarded: q n: 10)) to equal: 10 * ((3 * 30) + (4 * 4) + 30).
    (self expect: m optimizedVersion) to beNil
  ]
  "un envoi qui reste redéfinit l'appelée inlinée au milieu de la boucle : la version liée avec les
   dépendances de l'optimiseur est défaite, la lecture de validité au saut arrière désoptimise"
  testRedefinitionDuringALoopIsSeenAfterTheSend [
    <timeout: 120000>
    | b p ssa |
    b := SsaOptBench new. p := self pt: 2 y: 0.
    b hook: [:i | nil].
    ssa := self irOf: #hooked:n: warm: [b hooked: p n: 3].
    (self expect: ssa dependencies notEmpty) to beTrue.
    b hook: [:i | i = 5 ifTrue: [SsaOptPoint compile: 'x [ ^x + 100 ]']].
    [ssa linkLowered.
     (self expect: (b hooked: p n: 10)) to equal: (4 * 2) + (6 * 102).
     (self expect: (SsaOptBench >> #hooked:n:) optimizedVersion) to beNil.
     SsaOptPoint compile: 'x [ ^x ]'.
     ssa link.
     (self expect: (b hooked: p n: 10)) to equal: (4 * 2) + (6 * 102).
     (self expect: (SsaOptBench >> #hooked:n:) optimizedVersion) to beNil]
      ensure: [SsaOptPoint compile: 'x [ ^x ]'. ssa unlink]
  ]
  "ISCLASS suivi d'un BRANCH : garde sur l'arête vers un bloc qui n'a pas d'autre prédécesseur"
  isClassIr: twoPreds [
    | m b a c t f d |
    m := SsaSample >> #xOf:plus:.
    b := SsaBuilder for: m.
    a := b arg: 1.
    c := b isClass: a class: SsaPt.
    t := b block: #(). f := b block: #().
    b branch: c to: t else: f.
    b at: f.
    twoPreds ifTrue: [b jump: t with: #()] ifFalse: [
      d := b deoptFrames: {{m. 0. b receiver. {a. b arg: 2}. #()}}.
      b deopt: d].
    b at: t. b return: (b field: 0 of: a).
    ^b code
  ]
  testIsClassBranchGuardsItsTrueEdge [
    | ok |
    ok := self isClassIr: false.
    ok verify.
    (self expect: (self run: ok on: SsaSample new with: {SsaPt x: 4. SsaPt x: 1})) to equal: 4.
    (self expect: (self run: ok on: SsaSample new with: {SsaOther new. SsaPt x: 1})) to equal: 101.
    self refused: (self isClassIr: true)
  ]
  "étape 3 : la version abaissée porte le texte VM de son IR ; la liaison l'assemble (traduction de la
   version posée) et la version liée donne les mêmes résultats, boucles longues comprises"
  testSsaMethodIsTranslatedAtLink [
    <timeout: 120000>
    | b p |
    b := SsaOptBench new. p := self pt: 3 y: 4.
    {{#loop:n:. [b loop: p n: 5]. [b loop: p n: 3000]}.
     {#bumps:n:. [b bumps: (self pt: 0 y: 0) n: 3]. [b bumps: (self pt: 0 y: 0) n: 3000]}.
     {#doubling:n:. [b doubling: p n: 3]. [b doubling: p n: 70]}} do: [:e | | ssa expected low j |
      ssa := self irOf: (e at: 1) warm: (e at: 2).
      expected := (e at: 3) value.
      low := ssa lowered.
      (self expect: low literals last ssaMethod) to beIdenticalTo: ssa.
      Optimizer mirror linkOptimized: low for: ssa method dependencies: ssa dependencies.
      "(irOf:warm: saute le test sans JIT des méthodes : la traduction est posée)"
      [j := low instVarAt: 12.
       (self expect: (j isInteger and: [j < -1])) to beTrue.
       (self expect: (e at: 3) value) to equal: expected] ensure: [ssa unlink]]
  ]
  "étape 2c : une méthode sans boucle trop grande pour le JIT de l'étage 2 (#427) est mise dans la file
   de l'optimiseur par le runtime ; sans profil, elle est traduite par l'IR et liée, même résultat,
   débordements compris"
  testStraightMethodTooBigForTheJitGoesThroughIr [
    <timeout: 120000>
    | m n src b r0 r1 wasRunning |
    b := SsaOptBench new.
    n := 0.
    [(SsaOptBench >> #loop:n:) sendProfile isNil and: [n < 30000]] whileTrue: [b loop: (self pt: 1 y: 1) n: 2. n := n + 1].
    (SsaOptBench >> #loop:n:) sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    n := 30.
    [src := WriteStream on: String new.
     src nextPutAll: 'straight: x [ | s | s := x'.
     1 to: n do: [:k | src nextPutAll: '. s := s + (x max: '; print: k; nextPutAll: ')'].
     src nextPutAll: '. ^s ]'.
     SsaOptBench compile: src contents.
     m := SsaOptBench >> #straight:.
     m bytecodes size <= 420] whileTrue: [n := n + 5].
    [| big |
     (self expect: m bytecodes size <= 600) to beTrue.
     "résultats attendus calculés sans la méthode ; l'optimiseur tourne avant son premier appel : au seuil 1
      du JIT (variante de la CI), ce premier appel est le refus de l'étage 2 qui la confie à l'optimiseur,
      une seule fois et seulement s'il tourne"
     big := SmallInteger maxVal - 3.
     r0 := (1 to: n) inject: 5 into: [:s :k | s + (5 max: k)].
     r1 := (1 to: n) inject: big into: [:s :k | s + (big max: k)].
     wasRunning := Optimizer isRunning.
     wasRunning ifFalse: [Optimizer startFromRuntime: 1].
     "the runtime's queue emptied first: at threshold 1 it keeps the hot translations of the tests
      before, which the optimizer lowered one by one ahead of this method; whether it came to it
      within the calls below depended on the rhythm (ST_RHYTHM=11 with the CI variant)"
     self dropOptimizerQueue.
     (self expect: (b straight: 5)) to equal: r0.
     [n := 0.
      [m optimizedVersion isNil and: [n < 20000]] whileTrue: [
        b straight: 5. n := n + 1.
        (n \\ 500) = 0 ifTrue: [(Delay forMilliseconds: 1) wait]].
      (self expect: m optimizedVersion notNil) to beTrue.
      (self expect: (Deoptimizer mapOf: m optimizedVersion) ssaMethod notNil) to beTrue.
      (self expect: (Optimizer stats at: #plain) > 0) to beTrue.
      (self expect: (b straight: 5)) to equal: r0.
      (self expect: (b straight: SmallInteger maxVal - 3)) to equal: r1]
       ensure: [wasRunning ifFalse: [Optimizer stop]]]
      ensure: [SsaOptBench removeSelector: #straight:]
  ]
  "plus de 256 envois : la traduction de l'IR n'a de cache en ligne que pour les 256 premiers, comme
   celle des bytecodes (au-delà, un cache écrivait hors de stjit-arena quand la zone de la traduction en
   touchait la fin : défaut qui allait et venait avec la disposition du code)"
  testQueueLowersThroughIrOnlyAVersionThatStaysHot [
    "abaissement en deux temps (#440) : une méthode de la file du runtime reçoit d'abord la version de
     l'optimiseur, sans l'IR, notée en attente ; la version, encore chaude (le runtime la remet dans la
     file après opt-countdown de ses activations), est alors abaissée par l'IR et liée à sa place"
    "Timeout: in a CI shard (optimizerssa.st#k/3), earlier tests leave about 77 hot kernel translations
     that the optimizer (priority 7) handles before this method; the loop then ran 541 iterations in 57
     virtual seconds, against about 906 in 0.4 s alone. The ~906 iterations at that starved rate need about
     100 virtual seconds, so 300 s leaves a 3x margin (120 s was exceeded). The loops' own bounds
     (100000 and 400000 iterations) are far above that and need no change."
    <timeout: 300000>
    | b p m r0 v wasRunning n |
    b := SsaOptBench new. p := self pt: 3 y: 4.
    m := SsaOptBench >> #entryGuarded:n:.
    Optimizer mirror linkOptimized: nil for: m dependencies: #().
    r0 := b entryGuarded: p n: 100.
    wasRunning := Optimizer isRunning.
    wasRunning ifFalse: [Optimizer startFromRuntime: 1].
    "la file du runtime vidée : au seuil 1 (variantes de la CI), elle garde les traductions chaudes des
     tests d'avant, que l'optimiseur abaisse une à une (jusqu'à quelques secondes chacune) avant d'arriver
     à celle-ci ; le délai du test était dépassé ou la méthode jamais optimisée, selon le rythme"
    self dropOptimizerQueue.
    [n := 0.
     [m optimizedVersion isNil and: [n < 100000]] whileTrue: [
       b entryGuarded: p n: 10. n := n + 1. (n \\ 500) = 0 ifTrue: [(Delay forMilliseconds: 1) wait]].
     m optimizedVersion isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
     v := m optimizedVersion.
     (self expect: (Deoptimizer mapOf: v) ssaMethod isNil) to beTrue.
     n := 0.
     [m optimizedVersion == v and: [n < 400000]] whileTrue: [
       b entryGuarded: p n: 10. n := n + 1. (n \\ 500) = 0 ifTrue: [(Delay forMilliseconds: 1) wait]].
     (self expect: (Deoptimizer mapOf: m optimizedVersion) ssaMethod notNil) to beTrue.
     (self expect: (Optimizer events anySatisfy: [:e | e kind == #lowered and: [e method == m]])) to beTrue.
     "la version abaissée a sa propre validité : lier à la place de v passe celle de v à false, qui
      était aussi la sienne (désoptimisée à chaque tour de boucle, collect: emballé, #441)"
     (self expect: (self validityOf: m optimizedVersion for: m) value) to beTrue.
     (self expect: (self validityOf: v for: m) value) to beFalse.
     (self expect: (b entryGuarded: p n: 100)) to equal: r0]
      ensure: [
        Optimizer mirror linkOptimized: nil for: m dependencies: #().
        wasRunning ifFalse: [Optimizer stop]]
  ]
  dropOptimizerQueue [ | k | k := 0. [k < 100000 and: [(Optimizer control: nil) notNil]] whileTrue: [k := k + 1] ]
  validityOf: aVersion for: aMethod [ ^aVersion literals detect: [:x | x class == Association and: [x key == aMethod]] ]
  testIrTranslationSurvivesMinorCollectionsAfterItsExits [
    "une sortie de la traduction rend la main à l'interpréteur sur un envoi ou un bloc (ici la fermeture,
     que l'IR ne fait pas) dont le gc-check! fait une collecte mineure : ctx-cache! réarmait le piège du
     JIT avant la lecture des opérandes, lus alors dans le piège (255 255 : sélecteur et nombre
     d'arguments absurdes, bad bytecode, bad address, doesNotUnderstand ou malloc qui tourne, #440)"
    <timeout: 120000>
    | b m ssa low expected j |
    b := SsaOptBench new.
    SsaOptBench compile: 'allocs: n [ | s a k | s := 0. 1 to: n do: [:i | a := Array new: 40. k := [:x | x + i]. s := s + (k value: a size)]. ^s ]'.
    m := SsaOptBench >> #allocs:.
    [expected := b allocs: 2000.
     ssa := SsaTranslator translate: m.
     ssa setDependencies: #().
     ssa verify.
     low := ssa lowered.
     Optimizer mirror linkOptimized: low for: m dependencies: #().
     j := low instVarAt: 12.
     (self expect: (j isInteger and: [j < -1])) to beTrue.
     (self expect: ((1 to: 40) inject: 0 into: [:acc :k | (b allocs: 2000) = expected ifTrue: [acc] ifFalse: [acc + 1]])) to equal: 0]
      ensure: [Optimizer mirror linkOptimized: nil for: m dependencies: #(). SsaOptBench removeSelector: #allocs:]
  ]
  testIrTranslationWithMoreThan256Sends [
    <timeout: 120000>
    | src m b ssa low expected j |
    b := SsaOptBench new.
    src := WriteStream on: String new.
    src nextPutAll: 'many: x [ | s | s := 0'.
    1 to: 270 do: [:k | src nextPutAll: '. s := s + (x max: '; print: k \\ 7; nextPutAll: ')'].
    src nextPutAll: '. ^s ]'.
    SsaOptBench compile: src contents.
    m := SsaOptBench >> #many:.
    [expected := (1 to: 9) collect: [:x | b many: x].
     ssa := SsaTranslator translate: m.
     ssa setDependencies: #().
     ssa verify.
     low := ssa lowered.
     Optimizer mirror linkOptimized: low for: m dependencies: #().
     j := low instVarAt: 12.
     (self expect: (j isInteger and: [j < -1])) to beTrue.
     (self expect: ((1 to: 9) collect: [:x | b many: x])) to equal: expected]
      ensure: [Optimizer mirror linkOptimized: nil for: m dependencies: #(). SsaOptBench removeSelector: #many:]
  ]
  "épique #455, étape 3 : l'abaissement natif écrit la LIR ; dans la voie 3 (stjit-emit à 3), chaque
   traduction passe par le vérificateur de la LIR (un refus arrête tout : trap 9). Versions de
   l'optimiseur (boucle, champs gardés, envois, débordement) traduites, mêmes résultats"
  testIrTranslationsAreVerifiedLir [
    <timeout: 120000>
    | b p old |
    b := SsaOptBench new. p := self pt: 3 y: 4.
    old := Lisp swapGlobal: 'stjit-emit' with: 3.
    [{{#loop:n:. [b loop: p n: 5]. [b loop: p n: 500]}.
      {#bumps:n:. [b bumps: (self pt: 0 y: 0) n: 3]. [b bumps: (self pt: 0 y: 0) n: 1000]}.
      {#doubling:n:. [b doubling: p n: 3]. [b doubling: p n: 70]}} do: [:e | | ssa expected low j |
        ssa := self irOf: (e at: 1) warm: (e at: 2).
        expected := (e at: 3) value.
        low := ssa lowered.
        Optimizer mirror linkOptimized: low for: ssa method dependencies: #().
        j := low instVarAt: 12.
        [(self expect: (j isInteger and: [j < -1])) to beTrue.
         (self expect: (e at: 3) value) to equal: expected]
          ensure: [Optimizer mirror linkOptimized: nil for: ssa method dependencies: #()]]]
      ensure: [Lisp swapGlobal: 'stjit-emit' with: old]
  ]
  "épique #467, étape 3 : comparaisons et tobool fusionnés avec leur branch, arguments gardés en
   registres et relus après une collecte ; LIR vérifiée (voie 3)"
  testIrLoweringFusesBranchesAndKeepsArgs [
    <timeout: 120000>
    | b old ssa low |
    b := SsaOptBench new.
    old := Lisp swapGlobal: 'stjit-emit' with: 3.
    [ssa := self irOf: #argsAfterGc:n: warm: [b argsAfterGc: (self pt: 3 y: 4) n: 5].
     ssa := SsaOptimizer optimize: ssa.
     low := ssa lowered.
     (self expect: (ssa placement fuses includes: 1)) to beTrue.
     (self expect: (ssa placement fuses includes: 3)) to beTrue.
     Optimizer mirror linkOptimized: low for: ssa method dependencies: #().
     [(self expect: ((low instVarAt: 12) isInteger and: [(low instVarAt: 12) < -1])) to beTrue.
      (self expect: (b argsAfterGc: (self pt: 3 y: 4) n: 300)) to equal: 900.
      (self expect: (b argsAfterGc: (self pt: 3 y: 4) n: 0)) to equal: 0]
       ensure: [Optimizer mirror linkOptimized: nil for: ssa method dependencies: #()]]
      ensure: [Lisp swapGlobal: 'stjit-emit' with: old]
  ]
  "five à la main : 2 + 3 < 10, branche, saut avec argument vers le retour ; tout se plie (épique
   #467, étape 1)"
  fiveIr [
    | m b recv d0 c2 c3 t c ten yes no dead ret |
    m := SsaSample >> #five.
    b := SsaBuilder for: m.
    recv := b receiver.
    d0 := b deoptFrames: {{m. 0. recv. #(). #()}}.
    c2 := b intk: 2. c3 := b intk: 3. ten := b intk: 10. dead := b intk: 99.
    t := b iadd: c2 with: c3 deopt: d0.
    c := b ilt: t with: ten.
    yes := b block: #(). no := b block: #(). ret := b block: #(#int).
    b branch: c to: yes else: no.
    b at: yes.
    b jump: ret with: {t}.
    b at: ret.
    b return: (b box: ((b paramsOf: ret) at: 1)).
    b at: no.
    b return: (b const: nil).
    ^b code
  ]
  "épique #467, étape 1 : pliage, branche connue, bloc inatteignable et valeur morte retirés"
  testIrFoldsConstants [
    | ssa out |
    ssa := self fiveIr.
    out := SsaOptimizer new setSsa: ssa; run: #(#fold).
    (self expect: out blocks size) to equal: 1.
    (self expect: (out disassembly includesSubstring: 'iadd')) to beFalse.
    (self expect: (out disassembly includesSubstring: 'branch')) to beFalse.
    (self expect: out code size < ssa code size) to beTrue.
    (self expect: (self run: out on: SsaSample new with: #())) to equal: 5
  ]
  "les IR écrites à la main gardent leurs résultats et leurs désoptimisations (garde qui échoue,
   débordement, autre classe) après les passes"
  testIrPassesKeepHandWrittenResults [
    | s sum fact pt |
    s := SsaSample new.
    sum := SsaOptimizer optimize: self sumIr.
    fact := SsaOptimizer optimize: self factorialIr.
    pt := SsaOptimizer optimize: self pointIr.
    #(0 1 10 1000) do: [:n | (self expect: (self run: sum on: s with: {n})) to equal: (s sumTo: n)].
    (self expect: (self run: sum on: s with: {3.5})) to equal: (s sumTo: 3.5).
    (self expect: (self run: fact on: s with: {30})) to equal: (s factorial: 30).
    (self expect: (self run: pt on: s with: {SsaPt x: 3. SsaPt x: 4})) to equal: 7.
    (self expect: (self run: pt on: s with: {SsaOther new. SsaPt x: 4})) to equal: 104
  ]
  "les versions de l'optimiseur, optimisées puis abaissées et liées : mêmes résultats"
  testIrPassesKeepVersionResults [
    <timeout: 120000>
    | b p |
    b := SsaOptBench new. p := self pt: 3 y: 4.
    {{#loop:n:. [b loop: p n: 5]. [b loop: p n: 500]}.
     {#bumps:n:. [b bumps: (self pt: 0 y: 0) n: 3]. [b bumps: (self pt: 0 y: 0) n: 1000]}.
     {#doubling:n:. [b doubling: p n: 3]. [b doubling: p n: 70]}} do: [:e | | ssa out expected |
      ssa := self irOf: (e at: 1) warm: (e at: 2).
      expected := (e at: 3) value.
      out := SsaOptimizer optimize: ssa.
      (self expect: (self both: out do: (e at: 3))) to equal: expected]
  ]
  "entiers prouvés : i + i dans une boucle devient iadd sur un paramètre entier ; le débordement
   désoptimise et refait l'envoi ; après une désoptimisation, l'interpréteur continue la boucle avec un
   grand entier sans rentrer dans la version par l'entrée de la tête de boucle (qui relirait i comme un
   entier)"
  testIrPromotesProvenIntegers [
    <timeout: 120000>
    | b p ssa out text r1 r2 |
    b := SsaOptBench new. p := self pt: 3 y: 4.
    ssa := self irOf: #doubling:n: warm: [b doubling: p n: 3].
    out := SsaOptimizer optimize: ssa.
    text := out disassembly.
    (self expect: (text includesSubstring: 'iadd')) to beTrue.
    (self expect: (text includesSubstring: ':int')) to beTrue.
    r1 := OrderedCollection new. r2 := OrderedCollection new.
    out linkLowered.
    [#(10 61 62 63 64 70) do: [:n | r1 add: (b doubling: p n: n)]] ensure: [out unlink].
    out link.
    [#(10 61 62 63 64 70) do: [:n | r2 add: (b doubling: p n: n)]] ensure: [out unlink].
    (self expect: r1 asArray) to equal: (#(10 61 62 63 64 70) collect: [:n | 1 bitShift: n]).
    (self expect: r2 asArray) to equal: r1 asArray
  ]
  "entiers bruts dans le code natif (#464) : mêmes résultats que l'originale (calculés avant la
   liaison) pour des valeurs négatives, des égalités aux bornes des comparaisons mixtes, et des sommes
   et produits qui dépassent SmallInteger maxVal (désoptimisation, grand entier exact)"
  testIrRawIntegersMatchOriginal [
    <timeout: 120000>
    | b ssa out cases |
    b := SsaOptBench new.
    ssa := self irOf: #rawMix:n: warm: [b rawMix: (self pt: 3 y: 4) n: 9].
    out := SsaOptimizer optimize: ssa.
    cases := {{self pt: 3 y: 4. 9}. {self pt: 3 y: 4. 0}. {self pt: 2 y: 0. 4}. {self pt: -5 y: 0. 30}. {self pt: 0 y: 0. 7}.
      {self pt: SmallInteger maxVal // 3 y: 0. 5}. {self pt: SmallInteger maxVal y: 0. 2}. {self pt: SmallInteger minVal // 2 y: 0. 3}}.
    cases do: [:c | | expected |
      expected := b rawMix: (c at: 1) n: (c at: 2).
      (self expect: (self both: out do: [b rawMix: (c at: 1) n: (c at: 2)])) to equal: expected]
  ]
  "paramètres de bloc morts (cases des envois inlinés, que la boucle ne fait que passer d'un tour à
   l'autre) retirés avec leurs arguments : la tête de la boucle de loop:n: ne garde que s et i ; mêmes
   résultats que l'originale"
  testIrPrunesDeadBlockParams [
    <timeout: 120000>
    | b p ssa out params |
    b := SsaOptBench new. p := self pt: 3 y: 4.
    ssa := self irOf: #loop:n: warm: [b loop: p n: 5].
    out := SsaOptimizer optimize: ssa.
    params := out blocks inject: 0 into: [:a :k | a + k params size].
    (self expect: params) to equal: 2.
    (self expect: (self both: out do: [b loop: p n: 500])) to equal: (b loop: p n: 500).
    (self expect: (self both: out do: [b loop: p n: 0])) to equal: 0
  ]
  "arguments de saut qui s'échangent (a et b) : la copie parallèle rompt le cycle par un temporaire ;
   version abaissée et IR interprétée donnent le résultat de l'originale"
  testIrLoweringSwapsJumpArguments [
    <timeout: 120000>
    | b p ssa out expected |
    b := SsaOptBench new. p := self pt: 3 y: 4.
    ssa := self irOf: #swaps:n: warm: [b swaps: p n: 4].
    expected := b swaps: p n: 9.
    out := SsaOptimizer optimize: ssa.
    (self expect: (self both: out do: [b swaps: p n: 9])) to equal: expected.
    (self expect: (self both: out do: [b swaps: p n: 0])) to equal: 1003
  ]
  "accesseur envoyé à self inliné : le champ du receveur se lit sans garde de classe (indice dans les
   champs de la classe de la méthode, que toute sous-classe garde au même endroit) ; mêmes résultats
   pour la classe, une sous-classe qui ajoute un champ, une sous-classe qui redéfinit l'accesseur"
  testIrInlinesSelfAccessor [
    <timeout: 120000>
    | m box n ssa out |
    m := SsaSelfBox >> #selfSpin:.
    box := SsaSelfBox new v: 3; yourself.
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [box selfSpin: 4. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    5 timesRepeat: [box selfSpin: 4].
    Optimizer mirror linkOptimized: nil for: m dependencies: #().
    ssa := SsaTranslator translateVersionOf: m.
    (self expect: ssa notNil) to beTrue.
    ssa verify.
    out := SsaOptimizer optimize: ssa.
    (self expect: (out disassembly includesSubstring: 'field 0 0')) to beTrue.
    (self expect: (self both: out do: [box selfSpin: 1000])) to equal: 3000.
    (self expect: (self both: out do: [(SsaSelfBoxWider new v: 5; yourself) selfSpin: 1000])) to equal: 5000.
    (self expect: (self both: out do: [(SsaSelfBoxOther new v: 5; yourself) selfSpin: 10])) to equal: 1000
  ]
  "corps par classe de self (méthode héritée, envois à self qui ont vu deux sous-classes) : la garde en
   tête choisit le corps, dont l'accesseur inliné lit le champ ; mêmes résultats pour les deux classes
   et pour une sous-classe qui redéfinit l'accesseur"
  testIrCustomBodiesInlineSelfAccessor [
    <timeout: 120000>
    | m a w n ssa out |
    m := SsaCustomBox >> #selfSpin:.
    a := SsaCustomThird new v: 3; yourself.
    w := SsaCustomWider new v: 4; yourself.
    Optimizer mirror linkOptimized: nil for: m dependencies: #().
    n := 0.
    [n < 3000] whileTrue: [a selfSpin: 4. w selfSpin: 4. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    Optimizer mirror linkOptimized: nil for: m dependencies: #().
    ssa := SsaTranslator translateVersionOf: m.
    (self expect: ssa notNil) to beTrue.
    ssa verify.
    out := SsaOptimizer optimize: ssa.
    (self expect: (self both: out do: [a selfSpin: 100])) to equal: 300.
    (self expect: (self both: out do: [w selfSpin: 100])) to equal: 400.
    (self expect: (self both: out do: [(SsaCustomOther new v: 5; yourself) selfSpin: 10])) to equal: 1000
  ]
  "accesseur envoyé à self inliné sans garde (aucune sous-classe ne le redéfinit) : le juge admet la
   lecture du champ du receveur ; mêmes résultats ; une redéfinition dans une sous-classe créée ensuite
   délie la version (dépendance au sélecteur)"
  testIrInlinesUnguardedSelfAccessor [
    <timeout: 120000>
    | m box n ssa out sub |
    m := SsaSelfSolo >> #selfSpin:.
    box := SsaSelfSolo new v: 3; yourself.
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [box selfSpin: 4. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    5 timesRepeat: [box selfSpin: 4].
    Optimizer mirror linkOptimized: nil for: m dependencies: #().
    ssa := SsaTranslator translateVersionOf: m.
    (self expect: ssa notNil) to beTrue.
    ssa verify.
    (self expect: (ssa disassembly includesSubstring: 'isclass 0')) to beFalse.
    out := SsaOptimizer optimize: ssa.
    (self expect: (self both: out do: [box selfSpin: 1000])) to equal: 3000.
    out linkLowered.
    sub := SsaSelfSolo subclass: #SsaSelfSoloSub.
    sub compile: 'v [ ^100 ]'.
    (self expect: m optimizedVersion) to beNil.
    (self expect: ((sub new v: 5; yourself) selfSpin: 10)) to equal: 1000
  ]
  "setter envoyé à self inliné sans garde (#478) : le juge admet l'écriture du champ du receveur ; mêmes
   résultats ; une sous-classe qui ajoute un champ ; une redéfinition du setter dans une sous-classe créée
   ensuite délie la version"
  testIrInlinesUnguardedSelfSetter [
    <timeout: 120000>
    | m box n ssa out sub |
    m := SsaSelfCounter >> #count:.
    box := SsaSelfCounter new v: 0; yourself.
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [box count: 4. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    5 timesRepeat: [box count: 4].
    Optimizer mirror linkOptimized: nil for: m dependencies: #().
    ssa := SsaTranslator translateVersionOf: m.
    (self expect: ssa notNil) to beTrue.
    ssa verify.
    (self expect: (ssa disassembly includesSubstring: 'setfield 0 0')) to beTrue.
    (self expect: (ssa disassembly includesSubstring: 'isclass 0')) to beFalse.
    out := SsaOptimizer optimize: ssa.
    box v: 0.
    (self expect: (self both: out do: [box v: 0. box count: 1000])) to equal: 1000.
    out linkLowered.
    sub := SsaSelfCounter subclass: #SsaSelfCounterSub.
    sub compile: 'v: x [ super v: x * 2 ]'.
    (self expect: m optimizedVersion) to beNil.
    (self expect: ((sub new v: 1; yourself) count: 2)) to equal: 14
  ]
  "version sans envoi : son contrôle de validité est laissé aux bytecodes (marque 4 du placement). Un
   changement de forme fait par un autre processus pendant la boucle délie la version ; l'activation
   reprend dans l'interpréteur (code natif mort), dont le contrôle désoptimise : résultat exact"
  testIrValidityAfterReshapeInLoop [
    <timeout: 120000>
    | m box n ssa out done reshaped during r |
    m := SsaReshapeBox >> #spin:n:.
    box := SsaReshapeBox new v: 3; yourself.
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [box spin: box n: 4. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    5 timesRepeat: [box spin: box n: 4].
    Optimizer mirror linkOptimized: nil for: m dependencies: #().
    ssa := SsaTranslator translateVersionOf: m.
    out := SsaOptimizer optimize: ssa.
    done := Semaphore new.
    reshaped := false.
    [[(Delay forMilliseconds: 20) wait.
      SsaReshapeBox instanceVariableNames: 'w v'.
      reshaped := true] ensure: [done signal]] forkAt: Processor activePriority + 1.
    out linkLowered.
    (self expect: (out placement fuses includes: 4)) to beTrue.
    [r := box spin: box n: 400000. during := reshaped] ensure: [out unlink. done wait. SsaReshapeBox instanceVariableNames: 'v'].
    (self expect: during) to beTrue.
    (self expect: m optimizedVersion) to beNil.
    (self expect: r) to equal: 1200000
  ]
  "sortie des invariants (#462) : la garde d'entier de n, testée à chaque tour, posée une fois à
   l'entrée avec l'état d'entrée ; un n qui n'est pas un entier désoptimise dès l'entrée, même résultat"
  testIrHoistsEntryGuards [
    <timeout: 120000>
    | b p ssa out expected r1 r2 |
    b := SsaOptBench new. p := self pt: 3 y: 4.
    ssa := self irOf: #doubling:n: warm: [b doubling: p n: 3].
    expected := {b doubling: p n: 40. b doubling: p n: 70. b doubling: p n: 5.0}.
    out := SsaOptimizer optimize: ssa.
    (self expect: ((out blocks copyFrom: 2 to: out blocks size) allSatisfy: [:k | (k instrs anySatisfy: [:i | i op = 8]) not])) to beTrue.
    (self expect: (out blocks first instrs anySatisfy: [:i | i op = 8])) to beTrue.
    out linkLowered.
    r1 := [{b doubling: p n: 40. b doubling: p n: 70. b doubling: p n: 5.0}] ensure: [out unlink].
    out link.
    r2 := [{b doubling: p n: 40. b doubling: p n: 70. b doubling: p n: 5.0}] ensure: [out unlink].
    (self expect: r1) to equal: expected.
    (self expect: r2) to equal: expected
  ]
  "a x + a x : la garde et la lecture du champ en double (épique #467, étape 2)"
  twiceIr [
    | m b recv a d0 f1 f2 |
    m := SsaSample >> #twiceX:.
    b := SsaBuilder for: m.
    recv := b receiver. a := b arg: 1.
    d0 := b deoptFrames: {{m. 0. recv. {a}. #()}}.
    b guard: a class: SsaPt deopt: d0.
    f1 := b field: 0 of: a.
    b guard: a class: SsaPt deopt: d0.
    f2 := b field: 0 of: a.
    b return: (b send: #+ to: f1 with: {f2} deopt: d0).
    ^b code
  ]
  "losange : la même constante dans les deux branches ; aucune ne prend la valeur de l'autre (la table
   des valeurs d'un bloc n'est pas partagée par ses frères)"
  testIrNumberingKeepsSiblingsApart [
    | m b recv c d0 yes no out |
    m := SsaSample >> #pick:.
    b := SsaBuilder for: m.
    recv := b receiver. c := b arg: 1.
    d0 := b deoptFrames: {{m. 0. recv. {c}. #()}}.
    yes := b block: #(). no := b block: #().
    b branch: (b toBool: c deopt: d0) to: yes else: no.
    b at: yes.
    b return: (b box: (b intk: 7)).
    b at: no.
    b return: (b box: (b iadd: (b intk: 7) with: (b intk: 1) deopt: d0)).
    out := SsaOptimizer new setSsa: b code; run: #(#numberValues).
    (self expect: (self run: out on: SsaSample new with: {true})) to equal: 7.
    (self expect: (self run: out on: SsaSample new with: {false})) to equal: 8
  ]
  testIrNumbersCommonValues [
    | ssa out |
    ssa := self twiceIr.
    out := SsaOptimizer new setSsa: ssa; run: #(#numberValues #fold).
    (self expect: ((out disassembly lines select: [:l | l = 'field']) size)) to equal: 1.
    (self expect: ((out disassembly lines select: [:l | l = 'guardclass']) size)) to equal: 1.
    (self expect: (self run: out on: SsaSample new with: {SsaPt x: 21})) to equal: 42.
    (self expect: (self run: out on: SsaSample new with: {SsaOther new})) to equal: 200
  ]
  "épique #467, étape 0 : sans passe, une IR rechargée puis réécrite (SsaOptimizer) a les mêmes octets,
   les mêmes littéraux (identité) et les mêmes états"
  testIrOptimizerRoundTripIsIdentity [
    <timeout: 120000>
    | b p |
    b := SsaOptBench new. p := self pt: 3 y: 4.
    {{#loop:n:. [b loop: p n: 5]}. {#bumps:n:. [b bumps: (self pt: 0 y: 0) n: 3]}. {#doubling:n:. [b doubling: p n: 3]}} do: [:e | | ssa out |
      ssa := self irOf: (e at: 1) warm: (e at: 2).
      out := SsaOptimizer optimize: ssa passes: #().
      (self expect: out code) to equal: ssa code.
      (self expect: out literals size) to equal: ssa literals size.
      (self expect: ((1 to: ssa literals size) allSatisfy: [:k | (out literals at: k) == (ssa literals at: k)])) to beTrue.
      (self expect: out deopts size) to equal: ssa deopts size]
  ]
  "épique #455, étape 6 : une collecte qui déplace les objets pendant un envoi (allocation de la
   boucle) ne fait plus sortir la traduction ; contexte, receveur et valeurs vivantes sont relus de
   leurs cases, même résultat que l'interpréteur"
  testIrTranslationSurvivesMovingCollections [
    <timeout: 120000>
    | b p old ssa expected low moves |
    b := SsaOptBench new. p := self pt: 3 y: 4.
    old := Lisp swapGlobal: 'stjit-emit' with: 3.
    [ssa := self irOf: #moving:n: warm: [b moving: p n: 5].
     expected := 3000 * 8.
     low := ssa lowered.
     Optimizer mirror linkOptimized: low for: ssa method dependencies: #().
     [moves := (Lisp globalNamed: 'gc-moves') value.
      (self expect: ((low instVarAt: 12) isInteger and: [(low instVarAt: 12) < -1])) to beTrue.
      (self expect: (b moving: p n: 3000)) to equal: expected.
      (self expect: (Lisp globalNamed: 'gc-moves') value > moves) to beTrue]
       ensure: [Optimizer mirror linkOptimized: nil for: ssa method dependencies: #()]]
      ensure: [Lisp swapGlobal: 'stjit-emit' with: old]
  ]
  "étape 5 : une version abaissée gardée pour l'image (rememberForImage) est liée telle quelle au
   démarrage (reoptimizeRemembered), sans réoptimiser"
  testImageIrIsRelinkedWithoutReoptimizing [
    <timeout: 120000>
    | b p m v expected before |
    b := SsaOptBench new. p := self pt: 3 y: 4.
    m := SsaOptBench >> #doubling:n:.
    v := self optimized: m warm: [b doubling: p n: 3].
    [expected := b doubling: p n: 70.
     Optimizer remember: {m}.
     (self expect: (Optimizer remembered includes: m)) to beTrue.
     "comme après le chargement d'une image : la version n'est plus liée"
     Optimizer mirror linkOptimized: nil for: m dependencies: #().
     before := Optimizer stats at: #relinked.
     (self expect: Optimizer reoptimizeRemembered) to equal: 1.
     (self expect: m optimizedVersion) to beIdenticalTo: v.
     (self expect: (Optimizer stats at: #relinked)) to equal: before + 1.
     (self expect: (b doubling: p n: 70)) to equal: expected]
      ensure: [Optimizer mirror linkOptimized: nil for: m dependencies: #()]
  ]
  "étape 5 : une IR forgée dans l'image (octets coupés, SsaMethod d'une autre méthode) est refusée ; la
   méthode est réoptimisée d'après ses profils, même résultat"
  testForgedImageIrIsRefusedAndReoptimized [
    <timeout: 120000>
    | b p |
    b := SsaOptBench new. p := self pt: 3 y: 4.
    "(une méthode par forgerie : l'optimiseur n'optimise pas une méthode plus de MaxOptimizations fois)"
    {{#loop:n:. [b loop: p n: 5]. [b loop: p n: 300].
       [:s | s instVarAt: 2 put: ((s instVarAt: 2) copyFrom: 1 to: (s instVarAt: 2) size - 1)]}.
     {#bumps:n:. [b bumps: (self pt: 0 y: 0) n: 3]. [b bumps: (self pt: 0 y: 0) n: 300].
       [:s | s instVarAt: 1 put: SsaOptBench >> #loop:n:]}} do: [:e | | m v forged before expected |
      m := SsaOptBench >> (e at: 1).
      v := self optimized: m warm: (e at: 2).
      [expected := (e at: 3) value.
       forged := (Deoptimizer mapOf: v) ssaMethod shallowCopy.
       (e at: 4) value: forged.
       (Deoptimizer mapOf: v) setSsaMethod: forged.
       Optimizer remember: {m}.
       Optimizer mirror linkOptimized: nil for: m dependencies: #().
       before := Optimizer stats at: #relinked.
       Optimizer reoptimizeRemembered.
       (self expect: (Optimizer stats at: #relinked)) to equal: before.
       (self expect: m optimizedVersion notNil) to beTrue.
       (self expect: m optimizedVersion == v) to beFalse.
       (self expect: (e at: 3) value) to equal: expected]
        ensure: [Optimizer mirror linkOptimized: nil for: m dependencies: #()]]
  ]
  "version de m par l'optimiseur, abaissée par l'IR, liée"
  optimized: m warm: aBlock [
    | n v |
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [aBlock value. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    5 timesRepeat: aBlock.
    Optimizer mirror linkOptimized: nil for: m dependencies: #().
    v := Optimizer optimize: m.
    (self expect: v notNil) to beTrue.
    (self expect: (Deoptimizer mapOf: v) ssaMethod notNil) to beTrue.
    ^v
  ]
  "une SsaMethod forgée (case hors du cadre, octets coupés, littéral absent de la version, valeur hors
   de la numérotation) est refusée par le runtime avant toute émission : la version garde la
   traduction ordinaire de ses octets, même résultat"
  testForgedSsaMethodIsRefusedAtLink [
    <timeout: 120000>
    | b p ssa expected forgeries |
    b := SsaOptBench new. p := self pt: 3 y: 4.
    ssa := self irOf: #loop:n: warm: [b loop: p n: 5].
    expected := b loop: p n: 300.
    forgeries := {
      [:s :pl | pl instVarAt: 2 put: ((pl instVarAt: 2) collect: [:x | x max: (pl instVarAt: 1) + 100])].
      [:s :pl | s instVarAt: 2 put: ((s instVarAt: 2) copyFrom: 1 to: (s instVarAt: 2) size - 1)].
      [:s :pl | pl instVarAt: 10 put: ((pl instVarAt: 10) collect: [:x | x max: 10000])].
      [:s :pl | pl instVarAt: 3 put: ((pl instVarAt: 3) collect: [:x | x + 100000])].
      [:s :pl | s instVarAt: 9 put: 42]}.
    ssa unlink.
    forgeries do: [:f | | low forged pl |
      low := ssa lowered.
      forged := ssa shallowCopy.
      pl := ssa placement shallowCopy.
      forged instVarAt: 9 put: pl.
      f value: forged value: pl.
      low literals last setSsaMethod: forged.
      Optimizer mirror linkOptimized: low for: ssa method dependencies: ssa dependencies.
      [| j |
       j := low instVarAt: 12.
       (self expect: (j isInteger and: [j < -1])) to beFalse.
       (self expect: (b loop: p n: 300)) to equal: expected] ensure: [ssa unlink]]
  ]
  "références d'état : case de l'activation, objet recréé, fermeture, cadre englobant"
  refState: aRef [
    | m b d |
    m := SsaSample >> #xOf:plus:.
    b := SsaBuilder for: m.
    d := b deoptFrames: {{m. 0. b receiver. {aRef. b arg: 2}. #()}}.
    b deopt: d.
    ^b code
  ]
  testStateReferences [
    (SsaVerifier on: (self refState: #(#aslot 1))) verify.
    (SsaVerifier on: (self refState: {#object. 1. SsaPt. {#(#aslot 0). #(#aslot 1)}})) verify.
    self refused: (self refState: #(#aslot 2)).
    self refused: (self refState: {#object. 1. SsaPt. {#(#aslot 0)}}).
    self refused: (self refState: {#closure. SsaSample >> #sumTo:. 0}).
    self refused: (self refState: #(#bogus 1)).
    self refused: (self refState: 12345)
  ]
  testRefusesOuterFrameIndex [
    | m b d |
    m := SsaSample >> #xOf:plus:.
    b := SsaBuilder for: m.
    d := b deoptFrames: {{m. 0. b receiver. {b arg: 1. b arg: 2}. #(). 0}}.
    b deopt: d.
    self refused: b code
  ]
  testRefusesJumpArgumentCount [
    | m b h |
    m := SsaSample >> #sumTo:.
    b := SsaBuilder for: m.
    h := b block: #(#obj).
    b jump: h with: #().
    b at: h. b return: ((b paramsOf: h) at: 1).
    self refused: b code
  ]
  "cadre dont la pile n'a pas la profondeur que le vérificateur des bytecodes calcule au pc"
  testRefusesDeoptFrameDepth [
    | m b n d |
    m := SsaSample >> #sumTo:.
    b := SsaBuilder for: m.
    n := b arg: 1.
    d := b deoptFrames: {{m. 0. b receiver. {n. n. n. n}. {n}}}.
    b deopt: d.
    self refused: b code
  ]
  testRefusesMalformedBytes [
    | ok c |
    ok := self sumIr.
    c := ok code.
    self refused: (SsaMethod method: ok method code: (c copyFrom: 1 to: c size - 1) literals: ok literals deopts: ok deopts).
    self refused: (SsaMethod method: ok method code: c , #[0] literals: ok literals deopts: ok deopts).
    self refused: (SsaMethod method: ok method code: (c copy at: 2 put: 9; yourself) literals: ok literals deopts: ok deopts).
    self refused: (SsaMethod method: ok method code: c literals: #() deopts: ok deopts).
    self refused: (SsaMethod method: ok method code: c literals: ok literals deopts: #()).
    self refused: (SsaMethod method: ok method code: #[] literals: ok literals deopts: ok deopts)
  ]
  "octets changés au hasard (graine fixe) : vérifiés ou refusés par une SsaError, rien d'autre ; une IR
   qui passe le vérificateur s'exécute ou désoptimise sans erreur du runtime"
  testMutatedBytesAreRefusedCleanly [
    | ok seed other |
    ok := self sumIr.
    seed := 12345.
    other := 0.
    300 timesRepeat: [| c k |
      c := ok code copy.
      1 to: 3 do: [:x |
        seed := (seed * 1103515245 + 12345) \\ 2147483648.
        k := seed \\ c size + 1.
        seed := (seed * 1103515245 + 12345) \\ 2147483648.
        c at: k put: seed \\ 256].
      [[(SsaMethod method: ok method code: c literals: ok literals deopts: ok deopts) verify]
        on: SsaError do: [:e | nil]]
          on: Error do: [:e | other := other + 1]].
    (self expect: other) to equal: 0
  ]
]
