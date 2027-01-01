"Smalltalk système, compilateur vers les instructions de la VM (épique #299, étape 3 ;
 st/kernel/99-xsystemcompile.st, docs/smalltalk-systeme.md). Les fonctions compilées sont installées
 dans le runtime et appelées par leur nom (Lisp call:with:, ou depuis le dialecte par SysCompiler evaluate:) : même comportement que
 leur version Lisp (tests différentiels), comptes d'instructions égaux ou meilleurs, contrôle,
 inlining, structures, globales, redéfinition, compilation incrémentale, erreurs. Chaque test installe
 ses propres modules (noms distincts)."
TestCase subclass: SysCompileTest [
  "chaque test analyse, vérifie et compile des modules (de l'ordre de 10^8 instructions pour quelques Ko)"
  SysCompileTest class >> defaultTimeoutMs [ ^60000 ]
  "corps d'une méthode du dialecte, évalué par SysCompiler evaluate: (aucun Lisp compilé)"
  evaluate: aString [ ^SysCompiler evaluate: aString ]
  "instructions de la VM exécutées par 1000 tours de l'instruction e (dialecte), après s"
  count: e setup: s [
    ^self evaluate: '| a e i n0 k | a := Lisp call: ''xmalloc'' with: 8. e := 0. i := 0. k := 0. ' , s , '. n0 := Sys op: 74 p1: 0 l1: 0 p2: 0 l2: 0. [k < 1000] whileTrue: [' , e , '. k := k + 1]. ^(Sys op: 74 p1: 0 l1: 0 p2: 0 l2: 0) - n0'
  ]
  "mnémoniques du code installé d'une fonction (désassembleur du Lisp), sans adresses ni étiquettes"
  mnemonicsOf: aName [
    | text |
    text := (Lisp function: (Lisp functionNamed: aName) index) disassembly.
    ^(((text splitLines copyFrom: 2 to: text splitLines size) reject: [:l | l first = $L]) collect: [:l | | ws | ws := l substrings. ((ws copyFrom: 2 to: ws size) reject: [:w | w first = $L]) inject: '' into: [:a :w | a isEmpty ifTrue: [w] ifFalse: [a , ' ' , w]]]) asArray
  ]
  ctlSource [ ^'SysStruct subclass: SysCtlPt [ | x y | ]
SysModule subclass: SysCtl [
  Count := 0.
  SysCtl class >> max: a with: b [ ^a > b ifTrue: [a] ifFalse: [b] ]
  SysCtl class >> sign: x [ x < 0 ifTrue: [^-1]. x = 0 ifTrue: [^0]. ^1 ]
  "valeurs comme en Lisp : and → 0 ou la valeur du bloc ; or → la première valeur non nulle"
  SysCtl class >> and: a with: b [ ^a and: [b] ]
  SysCtl class >> or: a with: b [ ^a or: [b] ]
  SysCtl class >> sumTo: n [ | s | s := 0. 1 to: n do: [:i | s := s + i]. ^s ]
  SysCtl class >> sumDown: n [ | s | s := 0. n to: 1 by: -2 do: [:i | s := s + i]. ^s ]
  SysCtl class >> times: n [ | s | s := 0. n timesRepeat: [s := s + 3]. ^s ]
  SysCtl class >> collatz: n [
    | k m |
    k := 0. m := n.
    [m > 1] whileTrue: [m := (m rem: 2) = 0 ifTrue: [m quo: 2] ifFalse: [3 * m + 1]. k := k + 1].
    ^k
  ]
  SysCtl class >> doWhile: n [ | k | k := 0. [k := k + 1. k < n] whileTrue. ^k ]
  SysCtl class >> kind: c [ ^c caseOf: {[0] -> [10]. [#(1 2 3)] -> [20]. [7] -> [70]} otherwise: [-1] ]
  SysCtl class >> kindNoDefault: c [ ^c caseOf: {[0] -> [10]. [5] -> [50]} ]
  SysCtl class >> add: a to: b [ ^a + b ifOverflow: [-1] ]
  SysCtl class >> count [ Count := Count + 1. ^Count ]
  SysCtl class >> twice: x [ <inline> ^x * 2 ]
  SysCtl class >> quad: x [ ^self twice: (self twice: x) ]
  SysCtl class >> bump [ <expand> k := k + 1 ]
  SysCtl class >> useBump [ | k | k := 40. self bump. self bump. ^k ]
  SysCtl class >> apply: n [ | f | f := #twice:. ^f value: n ]
  SysCtl class >> text [ ^''abc'' ]
  SysCtl class >> shifts: x [ ^(x << 3) + (x >> 1) + (-16 >>> 60) ]
  SysCtl class >> divs: a by: b [ ^((a quo: b) * 1000) + (a rem: b) ]
  SysCtl class >> nested: n [ | s | s := 0. 1 to: n do: [:i | 1 to: i do: [:j | s := s + j]]. ^s ]
  SysCtl class >> lispSize: c [ ^Lisp call: ''u8-size'' with: c ]
  SysCtl class >> fold [ ^(3 + 4) * 2 - (1 << 4) ]
  SysCtl class >> point [
    | p |
    p := SysCtlPt new.
    SysCtlPt x: p put: 3. SysCtlPt y: p put: 4.
    ^(SysCtlPt x: p) * 10 + (SysCtlPt y: p) + SysCtlPt size
  ]
  SysCtl class >> nothing [ Count := Count ]
]' ]

  "--- les exemples de l'étape 1, contre leur version Lisp (appelée par son nom depuis le dialecte)"
  testUnicodeAgreesWithLisp [
    SysCompiler load: SysExamples unicodeSource named: 'test-unicode'.
    (self expect: (Lisp call: 'SysUnicode>>size:' with: 70000)) to equal: 4.
    "points de code de 37 en 37, et les bornes de chaque longueur"
    (self expect: (self evaluate: '| a b c bad k cs |
      a := Lisp call: ''xmalloc'' with: 8. b := Lisp call: ''xmalloc'' with: 8. cs := Lisp call: ''xmalloc'' with: 128.
      bad := 0. k := 0.
      Memory at: cs put: 0. Memory at: cs + 8 put: 127. Memory at: cs + 16 put: 128. Memory at: cs + 24 put: 2047. Memory at: cs + 32 put: 2048.
      Memory at: cs + 40 put: 55295. Memory at: cs + 48 put: 57344. Memory at: cs + 56 put: 65535. Memory at: cs + 64 put: 65536. Memory at: cs + 72 put: 1114111.
      [k < 30120] whileTrue: [
        c := k < 10 ifTrue: [Memory at: cs + (8 * k)] ifFalse: [37 * (k - 10)].
        Memory at: a put: 0. Memory at: b put: 0.
        Lisp call: ''u8-store!'' with: a with: c. Lisp call: ''SysUnicode>>store:at:'' with: c with: b.
        (Memory at: a) ~= (Memory at: b) ifTrue: [bad := bad + 1].
        (Lisp call: ''u8-decode-raw'' with: a with: 4 with: 0) ~= (Lisp call: ''SysUnicode>>decode:size:at:'' with: b with: 4 with: 0) ifTrue: [bad := bad + 1].
        (Lisp at: ''u8-next'') ~= (Lisp at: ''SysUnicode.Next'') ifTrue: [bad := bad + 1].
        (Lisp call: ''u8-decode-raw'' with: a with: 1 with: 0) ~= (Lisp call: ''SysUnicode>>decode:size:at:'' with: b with: 1 with: 0) ifTrue: [bad := bad + 1].
        (Lisp call: ''u8-size'' with: c) ~= (Lisp call: ''SysUnicode>>size:'' with: c) ifTrue: [bad := bad + 1].
        k := k + 1].
      ^bad')) to equal: 0.
    "séquences invalides : octets au hasard"
    (self expect: (self evaluate: '| a x bad k |
      a := Lisp call: ''xmalloc'' with: 8. x := 12345. bad := 0. k := 0.
      [k < 20000] whileTrue: [
        x := ((x * 1103515245) + 12345) bitAnd: 2147483647.
        Memory at: a put: x.
        (Lisp call: ''u8-decode-raw'' with: a with: 4 with: 0) ~= (Lisp call: ''SysUnicode>>decode:size:at:'' with: a with: 4 with: 0) ifTrue: [bad := bad + 1].
        k := k + 1].
      ^bad')) to equal: 0
  ]
  testUnicodeInstructionCounts [
    SysCompiler load: SysExamples unicodeSource named: 'test-unicode-counts'.
    #(#('Lisp call: ''u8-store!'' with: a with: 233' 'Lisp call: ''SysUnicode>>store:at:'' with: 233 with: a')
      #('Lisp call: ''u8-store!'' with: a with: 70000' 'Lisp call: ''SysUnicode>>store:at:'' with: 70000 with: a')
      #('Lisp call: ''u8-decode-raw'' with: a with: 4 with: 0' 'Lisp call: ''SysUnicode>>decode:size:at:'' with: a with: 4 with: 0')
      #('Lisp call: ''u8-size'' with: 70000' 'Lisp call: ''SysUnicode>>size:'' with: 70000')) do: [:pair |
      (self expect: (self count: (pair at: 2) setup: 'Lisp call: ''u8-store!'' with: a with: 233'))
        to beAtMost: (self count: pair first setup: 'Lisp call: ''u8-store!'' with: a with: 233')]
  ]
  testInterpreterAgreesWithLisp [
    SysCompiler load: SysExamples interpreterSource named: 'test-interp'.
    "chaque entrée du cache, et autant de couples absents ; le couple est lu une fois : mc-probe remet en
     tête une entrée trouvée dans la seconde case (l'entrée e peut changer entre les deux sondes)"
    (self expect: (self evaluate: '| i bad e c s |
      Lisp at: ''SysInterp.McData'' put: (Lisp at: ''mc-data''). Lisp at: ''SysInterp.McEpoch'' put: (Lisp at: ''mc-epoch'').
      i := 0. bad := 0.
      [i < (Lisp at: ''mc-size'')] whileTrue: [
        e := (Lisp at: ''mc-data'') + (i << 5).
        c := Memory at: e. s := Memory at: e + 8.
        (Lisp call: ''mc-probe'' with: c with: s) ~= (Lisp call: ''SysInterp>>probe:selector:'' with: c with: s) ifTrue: [bad := bad + 1].
        (Lisp call: ''mc-probe'' with: i with: i + 8) ~= (Lisp call: ''SysInterp>>probe:selector:'' with: i with: i + 8) ifTrue: [bad := bad + 1].
        i := i + 1].
      ^bad')) to equal: 0.
    #(0 1) do: [:k |
      (self expect: (self evaluate: 'Lisp at: ''SysInterp.IpCtx'' put: ((Lisp at: ''ip-ctx'') as: ''Word''). Lisp at: ''SysInterp.IpSp'' put: (Lisp at: ''ip-sp'').
        ^(Lisp call: ''outer-ctx'' with: ' , k printString , ') = (Lisp call: ''SysInterp>>outerContext:'' with: ' , k printString , ') ifTrue: [0] ifFalse: [1]')) to equal: 0]
  ]
  testInterpreterInstructionCounts [
    | setup |
    SysCompiler load: SysExamples interpreterSource named: 'test-interp-counts'.
    setup := 'Lisp at: ''SysInterp.McData'' put: (Lisp at: ''mc-data''). Lisp at: ''SysInterp.McEpoch'' put: (Lisp at: ''mc-epoch''). Lisp at: ''SysInterp.IpCtx'' put: ((Lisp at: ''ip-ctx'') as: ''Word'').
      [(Memory at: (Lisp at: ''mc-data'') + (i << 5)) = 0] whileTrue: [i := i + 1]. e := (Lisp at: ''mc-data'') + (i << 5)'.
    (self expect: (self count: 'Lisp call: ''SysInterp>>probe:selector:'' with: (Memory at: e) with: (Memory at: e + 8)' setup: setup))
      to beAtMost: (self count: 'Lisp call: ''mc-probe'' with: (Memory at: e) with: (Memory at: e + 8)' setup: setup).
    (self expect: (self count: 'Lisp call: ''SysInterp>>probe:selector:'' with: 8 with: 16' setup: setup)) to beAtMost: (self count: 'Lisp call: ''mc-probe'' with: 8 with: 16' setup: setup).
    (self expect: (self count: 'Lisp call: ''SysInterp>>outerContext:'' with: 3' setup: setup)) to beAtMost: (self count: 'Lisp call: ''outer-ctx'' with: 3' setup: setup)
  ]
  testBarrierStores [
    SysCompiler load: SysExamples barrierSource named: 'test-barrier'.
    "objet factice hors du tas : la barrière ne fait rien (globales du module à 0)"
    (self expect: (self evaluate: '| o | o := Lisp call: ''xmalloc'' with: 64. Lisp call: ''SysBarrier>>store:in:at:'' with: 77 with: o with: 2. ^Memory at: o + 40')) to equal: 77
  ]

  "--- contrôle, opérateurs, inlining, structures"
  testControl [
    SysCompiler load: self ctlSource named: 'test-control'.
    "fonction, arguments (appel par son nom, sans compilation), valeur attendue"
    #(#('SysCtl>>max:with:' #(3 9) 9) #('SysCtl>>sign:' #(-5) -1) #('SysCtl>>sign:' #(0) 0) #('SysCtl>>sign:' #(7) 1)
      #('SysCtl>>and:with:' #(5 6) 6) #('SysCtl>>and:with:' #(0 6) 0) #('SysCtl>>or:with:' #(0 8) 8) #('SysCtl>>or:with:' #(4 8) 4)
      #('SysCtl>>sumTo:' #(10) 55) #('SysCtl>>sumTo:' #(0) 0) #('SysCtl>>sumDown:' #(9) 25) #('SysCtl>>times:' #(4) 12)
      #('SysCtl>>collatz:' #(27) 111) #('SysCtl>>doWhile:' #(5) 5) #('SysCtl>>doWhile:' #(0) 1)
      #('SysCtl>>kind:' #(0) 10) #('SysCtl>>kind:' #(2) 20) #('SysCtl>>kind:' #(7) 70) #('SysCtl>>kind:' #(4) -1)
      #('SysCtl>>kind:' #(5000) -1) #('SysCtl>>kind:' #(-3) -1) #('SysCtl>>kindNoDefault:' #(5) 50) #('SysCtl>>kindNoDefault:' #(3) 0)
      #('SysCtl>>add:to:' #(2 3) 5)
      #('SysCtl>>quad:' #(5) 20) #('SysCtl>>useBump' #() 42) #('SysCtl>>apply:' #(21) 42) #('SysCtl>>shifts:' #(4) 49)
      #('SysCtl>>divs:by:' #(-7 2) -3001) #('SysCtl>>nested:' #(4) 20) #('SysCtl>>lispSize:' #(70000) 4)
      #('SysCtl>>fold' #() -2) #('SysCtl>>point' #() 50) #('SysCtl>>nothing' #() 0)) do: [:c |
      (self expect: (Lisp call: c first with: (c at: 2)) -> c) to equal: (c at: 3) -> c].
    "un mot hors des SmallInteger, la chaîne rendue : par le dialecte"
    (self expect: (self evaluate: '^Lisp call: ''SysCtl>>add:to:'' with: 9223372036854775807 with: 1')) to equal: -1.
    (self expect: (self evaluate: '^Memory u8At: (Lisp call: ''SysCtl>>text'')')) to equal: 97.
    (self expect: (self evaluate: '^Lisp call: ''strlen'' with: (Lisp call: ''SysCtl>>text'')')) to equal: 3
  ]
  testGlobalsAndTheirLispNames [
    SysCompiler load: self ctlSource named: 'test-globals'.
    Lisp call: 'SysCtl>>count'.
    (self expect: (Lisp call: 'SysCtl>>count')) to equal: 2.
    (self expect: (Lisp globalNamed: 'SysCtl.Count') value) to equal: 2.
    (self expect: (Lisp globalNamed: 'SysCtl.Count') notNil) to beTrue
  ]
  "(#713) a temporary of an inlined function is reset to 0 only when a read of it can come first
   (definite assignment): pick: and grow: are inlined in a loop, so without the reset their
   temporary would keep the value of the previous iteration; both:, cond: and cases: assign theirs on
   every path before reading it, so no reset is emitted"
  daSource [ ^'SysModule subclass: SysDa [
  SysDa class >> pick: c [ <inline> | t | c ifTrue: [t := 5]. ^t ]
  SysDa class >> picks [ | s i | s := 0. i := 1. [i <= 4] whileTrue: [s := (s * 10) + (self pick: (i rem: 2)). i := i + 1]. ^s ]
  SysDa class >> grow: n [ <inline> | t k | k := 0. [k < n] whileTrue: [t := t + 1. k := k + 1]. ^t ]
  SysDa class >> grows [ | s i | s := 0. i := 1. [i <= 2] whileTrue: [s := (s * 10) + (self grow: 3). i := i + 1]. ^s ]
  SysDa class >> both: c [ <inline> | t | c ifTrue: [t := 1] ifFalse: [t := 2]. ^t + 1 ]
  SysDa class >> useBoth: c [ ^self both: c ]
  SysDa class >> cond: n [ <inline> | t k | k := n. [t := k * 2. k > 0] whileTrue: [k := k - 1]. ^t ]
  SysDa class >> useCond: n [ ^self cond: n ]
  SysDa class >> cases: c [ <inline> | t | c caseOf: {[0] -> [t := 10]. [1] -> [t := 20]} otherwise: [t := 30]. ^t ]
  SysDa class >> useCases: c [ ^self cases: c ]
]' ]
  "a reset is a push of 0 followed by a store to a slot"
  resetsIn: aName [
    | ms |
    ms := self mnemonicsOf: aName.
    ^(1 to: ms size - 1) count: [:k | (ms at: k) = 'push 0' and: [(ms at: k + 1) startsWith: 'store_local']]
  ]
  testInlinedTemporaryReadFirstIsReset [
    SysCompiler load: self daSource named: 'test-da-1'.
    (self expect: (Lisp call: 'SysDa>>picks')) to equal: 5050.
    (self expect: (Lisp call: 'SysDa>>grows')) to equal: 33
  ]
  testInlinedTemporaryAssignedFirstIsNotReset [
    SysCompiler load: self daSource named: 'test-da-2'.
    (self expect: (#(1 0) collect: [:c | Lisp call: 'SysDa>>useBoth:' with: c])) to equal: #(2 3).
    (self expect: (Lisp call: 'SysDa>>useCond:' with: 3)) to equal: 0.
    (self expect: (#(0 1 2) collect: [:c | Lisp call: 'SysDa>>useCases:' with: c])) to equal: #(10 20 30).
    (self expect: (#('SysDa>>useBoth:' 'SysDa>>useCond:' 'SysDa>>useCases:') collect: [:n | self resetsIn: n])) to equal: #(0 0 0)
  ]
  "(#713) an inlined function whose body ends with ^e, used as a condition, is compiled with e as the
   jump itself: no boolean is pushed and tested again"
  condSource [ ^'SysModule subclass: SysCj [
  SysCj class >> both: a with: b [ <inline> ^a > 3 and: [b > 4] ]
  SysCj class >> either: a with: b [ <inline> | t | t := a + 0. ^t > 3 or: [b > 4] ]
  SysCj class >> neither: a with: b [ <inline> ^(self either: a with: b) not ]
  SysCj class >> useBoth: a with: b [ (self both: a with: b) ifTrue: [^10]. ^20 ]
  SysCj class >> useEither: a with: b [ (self either: a with: b) ifFalse: [^10]. ^20 ]
  SysCj class >> useNeither: a with: b [ ^(self neither: a with: b) ifTrue: [10] ifFalse: [20] ]
  SysCj class >> useOr: a with: b [ ((self both: a with: b) or: [(self either: b with: a) not]) ifTrue: [^10]. ^20 ]
  SysCj class >> count: n [ | k c | k := 0. c := 0. [self both: k with: 5] whileFalse: [k := k + 1. c := c + 7]. ^c + n ]
]' ]
  testInlinedConditionJumpsDirectly [
    | pairs |
    SysCompiler load: self condSource named: 'test-cj'.
    pairs := #(#(0 0) #(0 9) #(9 0) #(9 9)).
    (self expect: (pairs collect: [:p | Lisp call: 'SysCj>>useBoth:with:' with: p])) to equal: #(20 20 20 10).
    (self expect: (pairs collect: [:p | Lisp call: 'SysCj>>useEither:with:' with: p])) to equal: #(10 20 20 20).
    (self expect: (pairs collect: [:p | Lisp call: 'SysCj>>useNeither:with:' with: p])) to equal: #(10 20 20 20).
    (self expect: (pairs collect: [:p | Lisp call: 'SysCj>>useOr:with:' with: p])) to equal: #(10 20 20 10).
    (self expect: (Lisp call: 'SysCj>>count:' with: 1)) to equal: 29.
    (self expect: (#('SysCj>>useBoth:with:' 'SysCj>>useEither:with:' 'SysCj>>useNeither:with:' 'SysCj>>count:') collect: [:n |
      ((self mnemonicsOf: n) select: [:m | m = 'push 0' or: [m = 'push 1']]) size])) to equal: #(0 0 0 3)
  ]
  testConstantsAreFolded [
    SysCompiler load: self ctlSource named: 'test-fold'.
    (self expect: (self mnemonicsOf: 'SysCtl>>fold')) to equal: #('push -2' 'ret 1').
    "inlinée deux fois, sans appel"
    (self expect: ((self mnemonicsOf: 'SysCtl>>quad:') anySatisfy: [:m | m startsWith: 'call'])) to beFalse
  ]
  "les numéros des instructions : le désassembleur du Lisp (vérifié contre Rust) relit le code"
  testOpcodesMatchTheVm [
    SysCompiler load: 'SysModule subclass: SysOps [
  SysOps class >> ops: a with: b [
    | t |
    t := (a - b) * (a quo: b) + (a rem: b) negated.
    t := (t bitAnd: a) bitOr: ((t bitXor: b) << 2 >> 1 >>> 1).
    (a < b or: [a <= b or: [a > b or: [a >= b or: [a = b or: [a ~= b]]]]]) ifTrue: [t := t + 1].
    Memory at: a put: (Memory at: b). Memory u8At: a put: (Memory u8At: b). Memory u16At: a put: (Memory i16At: b).
    Memory u32At: a put: (Memory i32At: b). Memory i8At: a put: (Memory u16At: b) + (Memory u32At: b) + (Memory i8At: b).
    Memory copyTo: a from: b count: 8. Memory fill: a words: 1 with: 0.
    t := t + (Memory compare: a with: b count: 8) + (Memory stringLength: a) + (Memory hash: a count: 8)
      + (Memory in: a count: 8 find: b count: 1) + (Memory at: a compareAndSwap: 0 with: 1) + (Memory at: a atomicSwap: 2)
      + (Memory at: a atomicAdd: 3) + Memory framePointer + Sys clock + (Sys op: 63 p1: 0 l1: 0 p2: 0 l2: 0).
    t := t + (Float truncated: (Float add: (Float fromInteger: a) to: (Float fromInteger: b))).
    ^t isZero not
  ]
]' named: 'test-ops'.
    (self expect: (self mnemonicsOf: 'SysOps>>ops:with:') asArray) to equal: #(
      'alloc 1' 'load_local -2' 'load_local -1' 'sub' 'load_local -2' 'load_local -1' 'div' 'mul' 'load_local -2' 'load_local -1'
      'mod' 'neg' 'add' 'store_local 0' 'load_local 0' 'load_local -2' 'and' 'load_local 0' 'load_local -1' 'xor' 'push 2' 'shl'
      'push 1' 'shr' 'push 1' 'shru' 'or' 'store_local 0' 'load_local -2' 'load_local -1' 'lt' 'jmp_if_true' 'load_local -2'
      'load_local -1' 'lte' 'jmp_if_true' 'load_local -2' 'load_local -1' 'gt' 'jmp_if_true' 'load_local -2' 'load_local -1' 'gte'
      'jmp_if_true' 'load_local -2' 'load_local -1' 'eq' 'jmp_if_true' 'load_local -2' 'load_local -1' 'neq' 'jmp_if_false'
      'load_local 0' 'push 1' 'add' 'store_local 0' 'load_local -2' 'load_local -1' 'load' 'store' 'load_local -2' 'load_local -1'
      'load8' 'store8' 'load_local -2' 'load_local -1' 'load16s' 'store16' 'load_local -2' 'load_local -1' 'load32s' 'store32'
      'load_local -2' 'load_local -1' 'load16' 'load_local -1' 'load32' 'add' 'load_local -1' 'load8s' 'add' 'store8'
      'load_local -2' 'load_local -1' 'push 8' 'mem_copy' 'load_local -2' 'push 1' 'push 0' 'mem_fill' 'load_local 0'
      'load_local -2' 'load_local -1' 'push 8' 'mem_cmp' 'add' 'load_local -2' 'str_len' 'add' 'load_local -2' 'push 8' 'mem_hash'
      'add' 'load_local -2' 'push 8' 'load_local -1' 'push 1' 'mem_find' 'add' 'load_local -2' 'push 0' 'push 1' 'cas' 'add'
      'load_local -2' 'push 2' 'xchg' 'add' 'load_local -2' 'push 3' 'fetch_add' 'add' 'fp' 'add' 'clock' 'add' 'push 0' 'push 0'
      'push 0' 'push 0' 'push 63' 'sys' 'add' 'store_local 0' 'load_local 0' 'load_local -2' 'itof' 'load_local -1' 'itof' 'fadd'
      'ftoi' 'add' 'store_local 0' 'load_local 0' 'push 0' 'eq' 'not' 'ret 1')
  ]

  "--- redéfinition, incrémental"
  "(#704) <opDispatch>: a bytecode with a handler (<op: k>) and no written case gets a case that calls
   it directly (the table still says fallback for every index); the index expression still runs;
   without the pragma the otherwise block dispatches through the table"
  opdSource: name dispatch: aBoolean [
    ^'SysModule subclass: ' , name , ' [
  Table := 0.
  Last := 0.
  Reads := 0.
  ' , name , ' class >> h3 [ <op: 3> Last := 30 ]
  ' , name , ' class >> h5 [ <op: 5> <op: 6> Last := 50 ]
  ' , name , ' class >> fallback [ Last := -1 ]
  ' , name , ' class >> read: x [ Reads := Reads + 1. ^x ]
  ' , name , ' class >> setUp [ | i | Table := Lisp call: ''xmalloc'' with: 64. i := 0. [i < 8] whileTrue: [Memory at: Table + (i * 8) put: #fallback. i := i + 1]. ^0 ]
  ' , name , ' class >> reads [ ^Reads ]
  ' , name , ' class >> run: x [
    ' , (aBoolean ifTrue: ['<opDispatch>'] ifFalse: ['']) , '
    | fn |
    x caseOf: {[0] -> [Last := 0]. [6] -> [Last := 60]} otherwise: [fn := Memory at: Table + ((self read: x) * 8). fn value].
    ^Last
  ]
]'
  ]
  testOpDispatchCallsHandlersDirectly [
    SysCompiler load: (self opdSource: 'SysOpd' dispatch: true) named: 'test-opd'.
    SysCompiler load: (self opdSource: 'SysOpdTable' dispatch: false) named: 'test-opd-table'.
    Lisp call: 'SysOpd>>setUp' with: #().
    Lisp call: 'SysOpdTable>>setUp' with: #().
    (self expect: (#(0 3 4 5 6 7) collect: [:x | Lisp call: 'SysOpd>>run:' with: x])) to equal: #(0 30 -1 50 60 -1).
    (self expect: (Lisp call: 'SysOpd>>reads' with: #())) to equal: 4.
    (self expect: (#(0 3 4 5 6 7) collect: [:x | Lisp call: 'SysOpdTable>>run:' with: x])) to equal: #(0 -1 -1 -1 60 -1).
    (self expect: (Lisp call: 'SysOpdTable>>reads' with: #())) to equal: 4
  ]
  testRedefinitionRedirectsTheOldEntry [
    | old |
    SysCompiler load: 'SysModule subclass: SysRedef [ SysRedef class >> f: x [ ^x + 1 ] ]' named: 'test-redef-1'.
    old := (Lisp functionNamed: 'SysRedef>>f:') entry.
    SysCompiler load: 'SysModule subclass: SysRedef [ SysRedef class >> f: x [ ^x + 100 ] ]' named: 'test-redef-2'.
    (self expect: (Lisp call: 'SysRedef>>f:' with: 1)) to equal: 101.
    "l'ancienne entrée saute à la nouvelle"
    (self expect: (Lisp instructionAt: old)) to equal: {SysCompiler opcodes at: #jump. (Lisp functionNamed: 'SysRedef>>f:') entry. 0}
  ]
  testIncrementalRecompilesOnlyWhatChanged [
    | c u |
    c := SysCompiler new.
    u := c load: 'SysModule subclass: SysIncr [
  N := 5.
  SysIncr class >> a [ ^1 ]
  SysIncr class >> b [ ^self small + N ]
  SysIncr class >> small [ ^10 ]
  SysIncr class >> bump [ N := N + 1. ^N ]
]' named: 'test-incr-1'.
    (self expect: (u compiled collect: [:k | k first]) asArray) to equal: #('SysIncr>>a' 'SysIncr>>b' 'SysIncr>>small' 'SysIncr>>bump').
    Lisp call: 'SysIncr>>bump'.
    u := c load: 'SysModule subclass: SysIncr [
  N := 5.
  SysIncr class >> a [ ^1 ]
  SysIncr class >> b [ ^self small + N ]
  SysIncr class >> small [ ^20 ]
  SysIncr class >> bump [ N := N + 1. ^N ]
]' named: 'test-incr-2'.
    "small a changé, et b qui l'inline ; a et bump gardent leur code, N sa valeur"
    (self expect: (u compiled collect: [:k | k first]) asArray) to equal: #('SysIncr>>b' 'SysIncr>>small').
    (self expect: (Lisp call: 'SysIncr>>b')) to equal: 26.
    (self expect: (Lisp call: 'SysIncr>>a')) to equal: 1
  ]
  testLispSeesTheFunctions [
    | f |
    SysCompiler load: 'SysModule subclass: SysSeen [
  SysSeen class >> f: x with: y [
    | t |
    t := x + y.
    ^t * 2
  ]
]' named: 'test-seen'.
    f := Lisp functionNamed: 'SysSeen>>f:with:'.
    (self expect: f params) to equal: #('x' 'y').
    (self expect: f source) to equal: '  SysSeen class >> f: x with: y [
    | t |
    t := x + y.
    ^t * 2
  ]'
  ]

  "--- erreurs"
  testErrors [
    | e |
    e := [SysCompiler new compile: 'SysModule subclass: SysErr [ SysErr class >> f [ ^Lisp call: ''no-such-function'' ] ]' named: 'e'. nil]
      on: SysCompileError do: [:x | x return: x messageText].
    (self expect: e) to equal: 'fonction Lisp inconnue : no-such-function'.
    e := [SysCompiler new compile: 'SysModule subclass: SysErr [ SysErr class >> f [ ^Lisp call: ''u8-size'' ] ]' named: 'e'. nil]
      on: SysCompileError do: [:x | x return: x messageText].
    (self expect: e) to equal: 'u8-size prend 1 arguments'.
    e := [SysCompiler new compile: 'SysModule subclass: SysErr [ SysErr class >> f [ ^Lisp at: ''fl-nbins'' put: 1 ] ]' named: 'e'. nil]
      on: SysCompileError do: [:x | x return: x messageText].
    "aucun code ne lit fl-nbins comme une constante : l'écrire est permis"
    (self expect: e) to equal: nil.
    e := [SysCompiler new compile: 'SysModule subclass: SysErr [
  SysErr class >> g: x [ <inline> x > 0 ifTrue: [^1]. ^2 ]
  SysErr class >> f [ ^self g: 3 ]
]' named: 'e'. nil] on: SysCompileError do: [:x | x return: x messageText].
    (self expect: e) to equal: 'SysErr g: : <inline> avec un ^ ailleurs qu''à la fin'.
    "un problème de types refuse la compilation"
    e := [SysCompiler new compile: 'SysModule subclass: SysErr [ SysErr class >> f: o [ <arg: #o type: ''Oop''> Lisp call: ''gc-check!''. ^Memory at: o ] ]' named: 'e'. nil]
      on: SysCompileError do: [:x | x return: x messageText].
    (self expect: e) to equal: '1:111: l''objet o est gardé à travers un point sûr (ligne 1 : gc-check!)'
  ]

  "--- lucarne"
  "la lucarne écrite à la main fait ce que dit la grammaire SysPeephole, sur des suites tirées au hasard"
  testPeepholeAgreesWithItsGrammar [
    | pool x c |
    pool := #(#(#push 0) #(#push 1) #(#push 'a') #(#pop) #(#dup) #(#storeLocal 2) #(#loadLocal 1) #(#jump 1) #(#jump 2)
      #(#label 1) #(#label 2) #(#jf 1) #(#jt 2) #(#ret 1) #(#add) #(#pushFn 'f')).
    c := SysCompiler new.
    x := 7.
    300 timesRepeat: [| seq n |
      x := x * 1103515245 + 12345 \\ 2147483648.
      n := x \\ 12 + 1.
      seq := (1 to: n) collect: [:k | x := x * 1103515245 + 12345 \\ 2147483648. pool at: x // 65536 \\ pool size + 1].
      (self expect: (c peephole: seq) asArray -> seq) to equal: (SysPeephole parse: seq) asArray -> seq]
  ]
  testPeephole [
    (self expect: (SysPeephole parse: #(#(#push 1) #(#pop) #(#loadLocal 0) #(#pop) #(#dup) #(#storeLocal 2) #(#pop)
      #(#jump 4) #(#label 4) #(#push 1) #(#jf 5) #(#push 0) #(#jf 6) #(#ret 1) #(#jump 7) #(#label 5))) asArray)
      to equal: #(#(#storeLocal 2) #(#label 4) #(#jump 6) #(#ret 1) #(#label 5))
  ]
  "évaluation dans le dialecte, sans le Lisp ni le service (épique #299, étape 10g) : le corps d'une
   méthode, sa valeur rendue par ^ ; un nom inconnu ou un problème de types est refusé"
  testEvaluate [
    (self expect: (SysCompiler evaluate: '^3 + 4')) to equal: 7.
    (self expect: (SysCompiler evaluate: '| t | t := 5. ^t * t - 1')) to equal: 24.
    (self expect: (SysCompiler evaluate: '^Lisp call: ''heap-verify''')) to equal: 0.
    (self expect: (SysCompiler evaluate: '^' , SmallInteger maxVal printString)) to equal: SmallInteger maxVal.
    (self expect: (SysCompiler evaluate: '^-1')) to equal: -1.
    (self expect: [SysCompiler evaluate: '^x + 1']) to raise: Error.
    "redéfinie à chaque fois : la seconde rend sa propre valeur"
    (self expect: (SysCompiler evaluate: '^1')) to equal: 1.
    (self expect: (SysCompiler evaluate: '^2')) to equal: 2
  ]
  "appel d'une fonction du runtime par son nom, sans compilation (requête 29 du miroir)"
  testCallByName [
    (self expect: (Lisp call: 'heap-verify')) to equal: 0.
    (self expect: (Lisp call: 'int-val' with: #(15))) to equal: 7.
    (self expect: [Lisp call: 'heap-verify' with: #(1)]) to raise: LispError.
    (self expect: [Lisp call: 'pas-une-fonction']) to raise: LispError.
    (self expect: [Lisp call: 'int-val' with: #('x')]) to raise: LispError
  ]
  "écriture d'une globale par son nom, l'ancienne valeur rendue (requête 28) ; une globale pliée,
   lue comme une constante, n'est pas écrite"
  testSwapGlobal [
    | old folded |
    old := Lisp swapGlobal: 'stjit-threshold' with: 123.
    [(self expect: (Lisp globalNamed: 'stjit-threshold') value) to equal: 123.
     (self expect: (Lisp swapGlobal: 'stjit-threshold' with: old)) to equal: 123]
      ensure: [(Lisp globalNamed: 'stjit-threshold') value = 123 ifTrue: [Lisp swapGlobal: 'stjit-threshold' with: old]].
    (self expect: (Lisp globalNamed: 'stjit-threshold') value) to equal: old.
    (self expect: [Lisp swapGlobal: 'pas-une-globale' with: 1]) to raise: LispError.
    folded := Lisp globals detect: [:g | g isFolded] ifNone: [nil].
    folded isNil ifFalse: [(self expect: [Lisp swapGlobal: folded name with: 1]) to raise: LispError]
  ]
]
